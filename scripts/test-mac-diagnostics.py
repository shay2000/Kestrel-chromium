#!/usr/bin/env python3
"""Exercise Quick and Stop through the packaged app on a disposable hosted Mac."""
import argparse
import json
import math
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import sys
import time
import uuid


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def reports(folder):
    return set(folder.glob("Kestrel-Diagnostics-*.json"))


def validate(path, expected):
    """Do not copy the report, its path, or any diagnostic text into CI evidence."""
    name = re.fullmatch(r"Kestrel-Diagnostics-([0-9a-fA-F-]{36})\.json", path.name)
    require(name and str(uuid.UUID(name[1])) == name[1].lower(), "Invalid report filename")
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and 0 < info.st_size <= 16 * 1024 * 1024,
            "Expected a bounded regular report")
    data = json.loads(path.read_bytes())
    require(isinstance(data, dict) and type(data.get("schemaVersion")) is int
            and data["schemaVersion"] == 1, "Unexpected report version")
    require(data.get("mode") == "quick" and data.get("outcome") == expected,
            "Unexpected Quick outcome")
    duration = data.get("durationSeconds")
    require(type(duration) in (float, int) and math.isfinite(duration) and duration >= 0,
            "Invalid report duration")
    checks, samples = data.get("checks"), data.get("powerSamples")
    require(isinstance(checks, list) and isinstance(samples, list), "Missing checks or power samples")
    require(all(isinstance(data.get(key), dict) for key in ("display", "powerSummary", "trace")),
            "Missing diagnostics fields")
    require(type(data["display"].get("reduceMotion")) is bool, "Missing Reduce Motion state")
    require(data["powerSummary"].get("sampleCount") == len(samples), "Power sample count mismatch")
    elapsed = 0
    for sample in samples:
        value = sample.get("elapsed") if isinstance(sample, dict) else None
        require(type(value) in (float, int) and math.isfinite(value) and value >= elapsed,
                "Invalid power sample sequence")
        elapsed = value
    statuses = {}
    for check in checks:
        require(isinstance(check, dict) and all(isinstance(check.get(key), str) and check[key].strip()
                for key in ("id", "status", "detail")), "Invalid diagnostic check")
        require(check["id"] not in statuses, "Duplicate diagnostic check")
        require(check["status"] in {"recorded", "unavailable", "incomplete", "attention"},
                "Unexpected check status")
        statuses[check["id"]] = check["status"]
    known = ("display", "power", "panels", "tabs", "battery", "browser")
    if expected == "completed":
        require(duration > 0 and samples and checks, "Empty completed diagnostics")
        require(all(key in statuses for key in known), "Missing Quick check")
        for key in ("display", "browser", "panels"):
            if key == "panels" and data["display"].get("reduceMotion") is True:
                continue
            require(statuses[key] == "recorded", "Quick did not record " + key)
    return {"outcome": expected, "checks": len(checks), "powerSamples": len(samples),
            "status": {key: statuses[key] for key in known if key in statuses}}


def wait_for(test, description, seconds=15):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        try:
            result = test()
            if result:
                return result
        except subprocess.CalledProcessError:
            # Accessibility may not have the window yet during launch.
            pass
        time.sleep(0.3)
    raise RuntimeError("Timed out waiting for " + description)


def command(*args, timeout=15):
    return subprocess.run(args, capture_output=True, check=True, timeout=timeout, text=True)


def exercise(app, helper, out, result):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == "com.shayprasad.Kestrel", "Expected Kestrel")
    executable = app / "Contents/MacOS" / info["CFBundleExecutable"]
    command("codesign", "--verify", "--deep", "--strict", app, timeout=60)
    signature = command("codesign", "--display", "--verbose=4", app).stderr
    require("Signature=adhoc" in signature or "(adhoc)" in signature, "Expected ad hoc review bundle")
    downloads = Path.home() / "Downloads"
    require(downloads.is_dir() and not downloads.is_symlink(), "Missing disposable Downloads directory")
    original = reports(downloads)
    process = subprocess.Popen([executable, "--kestrel-desktop-audit", "--use-mock-keychain",
                                "--kestrel-profile=" + str(uuid.uuid4()).upper()],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    pid = str(process.pid)
    window_id = None
    generated = []

    def ax(*action):
        require(process.poll() is None, "Kestrel exited unexpectedly")
        return json.loads(command(helper, pid, *action).stdout)

    def screenshot(stage):
        # Never fall back to the desktop. Capture only the newly opened panel.
        require(window_id in ax("benchmark-window"), "Diagnostics window disappeared")
        command("screencapture", "-x", "-o", "-l", str(window_id), out / (stage + ".png"))

    def ready(label):
        return ax("enabled", label)["enabled"]

    def run_case(expected, label):
        result["stage"] = expected
        before = reports(downloads)
        wait_for(lambda: ready(label), label)
        ax("pointer", label)
        wait_for(lambda: ready("Stop"), "running diagnostics")
        if expected == "stopped":
            ax("pointer", "Stop")
        wait_for(lambda: ready("Run Again") and ready("Show in Finder") and reports(downloads) - before,
                 "local report", 100)
        added = reports(downloads) - before
        require(len(added) == 1, "Expected one new report per run")
        path = added.pop()
        generated.append(path)
        screenshot(expected)
        result["runs"].append(validate(path, expected))
        return path

    try:
        result["stage"] = "launch"
        wait_for(lambda: ax("benchmark-window"), "ordinary browser window", 45)
        identity = command(helper, pid, "benchmark-identity").stdout.strip()
        require(Path(identity).resolve() == app, "Unexpected browser process")
        initial = set(ax("benchmark-window"))
        result["stage"] = "menu"
        action = ax("menu_click_path", "Debug|Mac Diagnostics…")
        require(action.get("clicked") and action.get("method") == "nativePointer",
                "Native diagnostics menu was unavailable")
        wait_for(lambda: ready("Run"), "default Run button")
        windows = set(ax("benchmark-window")) - initial
        require(len(windows) == 1 and any(row.get("AXRole") == "AXWindow"
                and row.get("AXTitle") == "Mac Diagnostics" for row in ax("dump")),
                "Expected a separate Mac Diagnostics window")
        window_id = windows.pop()
        screenshot("ready")
        require(reports(downloads) == original, "Opening diagnostics saved a report before Run")
        completed = run_case("completed", "Run")
        previous = completed.read_bytes()
        stopped = run_case("stopped", "Run Again")
        require(reports(downloads) - original == {completed, stopped}
                and completed.read_bytes() == previous, "Stop changed the first report")
        require(process.poll() is None, "Kestrel quit before the audit finished")
        result["stage"] = "quit"
    finally:
        try:
            if process.poll() is None:
                ax("native-keycode", "12", "command")
                require(process.wait(timeout=25) == 0, "Kestrel quit abnormally")
        finally:
            # Never kill another Kestrel process on the runner.
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
            for path in generated:
                if not path.is_symlink():
                    path.unlink(missing_ok=True)
    require(process.returncode == 0, "Kestrel quit abnormally")
    result["passed"] = True


def main():
    parser = argparse.ArgumentParser()
    for arg in ("app", "helper", "out"):
        parser.add_argument("--" + arg, type=Path, required=True)
    args = parser.parse_args()
    if sys.platform != "darwin" or os.getenv("RUNNER_ENVIRONMENT") != "github-hosted":
        parser.error("Run only on a disposable hosted Mac")
    args.out.mkdir(parents=True, exist_ok=True)
    result = {"passed": False, "stage": "preflight", "runs": []}
    try:
        exercise(args.app.resolve(strict=True), args.helper.resolve(strict=True), args.out, result)
    except RuntimeError as error:
        result["error"] = str(error)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        result["error"] = type(error).__name__
    summary = json.dumps(result, indent=2)
    (args.out / "result.json").write_text(summary + "\n", encoding="utf-8")
    print(summary)
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
