#!/usr/bin/env python3
"""Exercise Quick, Stop, Cancel, Incognito and Full in the packaged app on a disposable hosted Mac."""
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


def verify_discard(folder, before, saved):
    require(reports(folder) == before, "Discard changed the set of reports")
    for path, data in saved.items():
        require(not path.is_symlink() and path.read_bytes() == data, "Discard changed a saved report")


def validate(path, expected, *, mode="quick", tab_sample=False):
    """Do not copy the report, its path, or any diagnostic text into CI evidence."""
    name = re.fullmatch(r"Kestrel-Diagnostics-([0-9a-fA-F-]{36})\.json", path.name)
    require(name and str(uuid.UUID(name[1])) == name[1].lower(), "Invalid report filename")
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and 0 < info.st_size <= 16 * 1024 * 1024,
            "Expected a bounded regular report")
    data = json.loads(path.read_bytes())
    require(isinstance(data, dict) and type(data.get("schemaVersion")) is int
            and data["schemaVersion"] == 1, "Unexpected report version")
    require(data.get("mode") == mode and data.get("outcome") == expected, "Unexpected run outcome")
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
    known = ("display", "power", "panels", "tabs", "battery", "browser", "webRTC")
    if mode == "full":
        require(120 <= duration < 900 and data.get("batteryStartSeconds") == 120,
                "Did not reach the separate battery phase")
        require(any(s["elapsed"] >= 120 for s in samples) and any(s["elapsed"] < 120 for s in samples)
                and "transitions" in statuses, "Missing guided power readings")
        require(data["powerSummary"].get("battery") is None and statuses.get("battery") == "incomplete",
                "Power estimate from insufficient data")
        require(statuses.get("browser") == "recorded", "Missing Full browser timings")
    if expected == "completed":
        require(duration > 0 and samples and checks, "Empty completed diagnostics")
        require(all(key in statuses for key in known), "Missing Quick check")
        for key in ("display", "browser", "panels"):
            if key == "panels" and data["display"].get("reduceMotion") is True:
                continue
            require(statuses[key] == "recorded", "Quick did not record " + key)
    selections = data["trace"].get("selections", [])
    require(isinstance(selections, list), "Invalid tab timing list")
    fields = {"kind", "offsetMS", "createStartMS", "createEndMS", "requestMS", "loadingMS", "readyMS", "failedMS", "reuseMS"}
    for sample in selections:
        require(isinstance(sample, dict) and sample.keys() <= fields and sample.get("kind") in ("cold", "warm"),
                "Unexpected tab timing fields")
        for field, value in sample.items():
            if field != "kind":
                require(type(value) in (int, float) and math.isfinite(value) and value >= 0,
                        "Invalid tab timing")
    if tab_sample:
        require(statuses.get("tabs") == "recorded" and any(
            ("createEndMS" if sample["kind"] == "cold" else "reuseMS") in sample for sample in selections),
            "Missing ordinary tab timing")
    return {"mode": mode, "outcome": expected, "checks": len(checks), "powerSamples": len(samples),
            "tabSelections": len(selections),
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

    def menu(path):
        action = ax("menu_click_path", path)
        require(action.get("clicked") and action.get("method") == "nativePointer",
                "Native menu item was unavailable: " + path)

    def start(label):
        wait_for(lambda: ready(label), label)
        ax("pointer", label)
        wait_for(lambda: ready("Stop") and ready("Cancel"), "running diagnostics")

    def ordinary_window():
        # Command-grave cycles the app's two windows. Confirm the original
        # browser is in front before sending an ordinary document command.
        def in_front():
            # A CEF page can also have its own new child window in front.
            windows = ax("benchmark-window")
            return window_id in windows and windows[0] != window_id and initial.intersection(windows)
        ax("native-keycode", "50", "command")
        wait_for(in_front, "front browser window", 5)

    def run_case(expected, label, mode="quick"):
        stage = "full" if mode == "full" else expected
        result["stage"] = stage
        before = reports(downloads)
        start(label)
        if expected == "completed":
            time.sleep(5)
            screenshot("running")
        if mode == "full":
            time.sleep(29)
            require(ready("Stop"), "Full stopped at the end of Quick")
            screenshot("guide")
            time.sleep(95)
            require(ready("Stop"), "Full stopped at the end of the guide")
            screenshot("battery")
            ax("pointer", "Stop")
        elif expected == "stopped":
            # Downloads creates a new ordinary tab, without contacting a site.
            ordinary_window()
            menu("Navigate|Downloads…")
            time.sleep(1)
            menu("Debug|Mac Diagnostics…")
            wait_for(lambda: ready("Stop"), "return to active run")
            ax("pointer", "Stop")
        wait_for(lambda: ready("Run Again") and ready("Show in Finder") and reports(downloads) - before,
                 "local report", 100)
        added = reports(downloads) - before
        require(len(added) == 1, "Expected one new report per run")
        path = added.pop()
        generated.append(path)
        screenshot(stage)
        require(stat.S_IMODE(path.lstat().st_mode) == 0o600, "Report permissions are too broad")
        payload = json.loads(path.read_bytes())
        require(payload.get("revision") and payload["revision"] == info.get("KestrelRevision")
                and payload.get("chromium") and payload["chromium"] == info.get("KestrelChromiumVersion"),
                "Missing build identity")
        if mode == "full":
            require(payload["display"].get("browserFullScreen") is True, "Full lost its source display context")
        probe = payload["browser"]
        result[stage + "Probe"] = {key: len(probe[key]) for key in ("creationMS", "probeReadyMS", "switchMS")}
        try:
            result["runs"].append(validate(path, expected, mode=mode))
        except RuntimeError as error:
            # Still check Cancel and Incognito when a timing assertion fails.
            result.setdefault("validationErrors", []).append(str(error))
        return path

    try:
        result["stage"] = "launch"
        wait_for(lambda: ax("benchmark-window"), "ordinary browser window", 45)
        identity = command(helper, pid, "benchmark-identity").stdout.strip()
        require(Path(identity).resolve() == app, "Unexpected browser process")
        initial = set(ax("benchmark-window"))
        result["stage"] = "menu"
        menu("Debug|Mac Diagnostics…")
        wait_for(lambda: ready("Run"), "default Run button")
        windows = set(ax("benchmark-window")) - initial
        require(len(windows) == 1 and any(row.get("AXRole") == "AXWindow"
                and row.get("AXTitle") == "Mac Diagnostics" for row in ax("dump")),
                "Expected a separate Mac Diagnostics window")
        window_id = windows.pop()
        screenshot("ready")
        require(any("Full · 32 min" in (row.get("AXTitle"), row.get("AXDescription"), row.get("AXValue"))
                    for row in ax("dump")), "Missing Full duration option")
        result["fullOption"] = True
        require(reports(downloads) == original, "Opening diagnostics saved a report before Run")
        completed = run_case("completed", "Run")
        previous = completed.read_bytes()
        stopped = run_case("stopped", "Run Again")
        require(reports(downloads) - original == {completed, stopped}
                and completed.read_bytes() == previous, "Stop changed the first report")
        saved = {completed: previous, stopped: stopped.read_bytes()}
        before = reports(downloads)
        result["stage"] = "cancel"
        start("Run Again")
        ax("pointer", "Cancel")
        wait_for(lambda: ready("Run") and not ready("Show in Finder") and not ready("Save As…"),
                 "clean panel after Cancel")
        verify_discard(downloads, before, saved)
        result["cancelDiscarded"] = True

        result["stage"] = "incognito"
        start("Run")
        deadline = time.monotonic() + 27  # Wait past the original 25-second Quick deadline.
        ordinary_window()
        require(window_id in ax("benchmark-window"), "Panel closed before Incognito")
        menu("File|New Private Window")
        wait_for(lambda: ax("count", "New Incognito Tab")["count"] > 0, "new private window")
        wait_for(lambda: window_id not in ax("benchmark-window"), "privacy cancellation")
        verify_discard(downloads, before, saved)
        # Do not take screenshots or read any content in the private window.
        ax("native-keycode", "13", "command")
        wait_for(lambda: ax("count", "New Incognito Tab")["count"] == 0, "private window closure")
        result["stage"] = "full screen"
        ax("set-document-fullscreen", "on")
        wait_for(lambda: ax("document-fullscreen-state")["coversDisplay"], "full-screen document")
        time.sleep(1)
        full_windows = set(ax("benchmark-window"))
        # menu_select reveals an autohiding macOS menu bar in a full-screen Space.
        action = ax("menu_select", "Debug|Mac Diagnostics…")
        require(action.get("method") == "nativePointer", "Cannot open diagnostics in full screen")
        wait_for(lambda: ready("Run") and not ready("Show in Finder") and not ready("Save As…"),
                 "clean panel after Incognito")
        reopened = set(ax("benchmark-window")) - full_windows
        require(len(reopened) == 1, "Expected one new panel over the full-screen browser")
        window_id = reopened.pop()
        result["fullScreen"] = True
        while time.monotonic() < deadline:
            require(reports(downloads) == before, "Delayed report after discard")
            time.sleep(0.5)
        verify_discard(downloads, before, saved)
        result["incognitoDiscarded"] = True
        result["stage"] = "select full"
        ax("pointer", "Full · 32 min")
        run_case("stopped", "Run", mode="full")
        result["fullBatteryPhase"] = True
        # Check this independently after the privacy cases, even if a timing was missing.
        result["stage"] = "tab timing"
        validate(stopped, "stopped", tab_sample=True)
        require(process.poll() is None, "Kestrel quit before the audit finished")
        result["stage"] = "report validation"
        require(not result.get("validationErrors"), "Report validation failed")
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
