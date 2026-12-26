#!/usr/bin/env python3
"""Interleave Kestrel and Ardia trials on one disposable macOS desktop."""

import argparse
import http.server
import json
import os
from pathlib import Path
import plistlib
import socketserver
import statistics
import tempfile
import subprocess
import threading
import time
import urllib.parse


def run(*args):
    return subprocess.run(args, text=True, capture_output=True, check=True, timeout=30).stdout.strip()


def wait_for(probe, description, timeout=20):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = probe()
        if value:
            return value
        time.sleep(0.03)
    raise RuntimeError(f"Timed out waiting for {description}")


def process_tree(root):
    parents = {int(pid): int(parent) for pid, parent in
               (row.split() for row in run("ps", "-axo", "pid=,ppid=").splitlines())}
    tree = {root}
    while True:
        children = {pid for pid, parent in parents.items() if parent in tree}
        if children <= tree:
            return tree - {root}
        tree.update(children)


def idle(pid, probe, seconds, settle=8):
    def snapshot():
        return json.loads(probe("benchmark-rusage", *map(str, sorted(process_tree(pid)))))

    time.sleep(settle)
    first = snapshot()
    start = time.monotonic()
    time.sleep(seconds)
    last = snapshot()
    elapsed = time.monotonic() - start
    result = resource_delta(pid, first, last, elapsed)
    # Classify only helper processes that survived the interval. Never log
    # command lines, which can include paths or site data.
    children = sorted((first.keys() & last.keys()) - {str(pid)})
    if children:
        rows = run("ps", "-ww", "-p", ",".join(children), "-o", "pid=,args=")
        result.update(helper_metrics(first, last, elapsed, rows))
    return result


def helper_metrics(first, last, elapsed, rows):
    groups = {"renderer": [], "gpu-process": []}
    for line in rows.splitlines():
        fields = line.split()
        if not fields:
            continue
        pid = fields[0]
        if pid not in first or pid not in last or first[pid]["start"] != last[pid]["start"]:
            continue
        for role in groups:
            if "--type=" + role in fields:
                groups[role].append(pid)
                break
    metrics = {}
    for role, pids in groups.items():
        key = role.replace("-", "_")
        metrics[key + "_count"] = len(pids)
        cpu = sum(last[p]["cpu_ns"] - first[p]["cpu_ns"] for p in pids)
        metrics[key + "_cpu_pct"] = round(100 * cpu / elapsed / 1e9, 3) if pids else None
    return metrics


def resource_delta(pid, first, last, elapsed):
    main = str(pid)
    matched = [p for p in first.keys() & last.keys() if first[p]["start"] == last[p]["start"]]
    if main not in matched or elapsed <= 0:
        raise RuntimeError("Browser exited, restarted or its counters were unavailable")

    def delta(field, processes=matched):
        differences = [last[p][field] - first[p][field] for p in processes]
        if any(value < 0 for value in differences):
            raise RuntimeError("Counter regressed: " + field)
        return sum(differences)

    # On virtual Macs energy counters may stay at zero. Do not turn
    # unsupported telemetry into a claim that the browser used no power.
    energy = delta("energy_nj")
    stable = len(first) == len(last) == len(matched)
    return {
        "elapsed_s": round(elapsed, 3),
        "main_cpu_pct": round(100 * delta("cpu_ns", [main]) / elapsed / 1e9, 3),
        "tree_cpu_pct": round(100 * delta("cpu_ns") / elapsed / 1e9, 3),
        "main_wakeups_per_sec": round(delta("wakeups", [main]) / elapsed, 2),
        "tree_wakeups_per_sec": round(delta("wakeups") / elapsed, 2),
        "tree_cpu_energy_nj": energy if stable and energy else None,
        "tree_cpu_power_mw": round(energy / elapsed / 1e6, 3) if stable and energy else None,
        "tree_read_bytes": delta("read_bytes"),
        "tree_written_bytes": delta("written_bytes"),
        "tree_footprint_mib": round(sum(row["footprint"] for row in last.values()) / 1024 ** 2, 1),
        "tree_processes_before": len(first),
        "tree_processes_after": len(last),
        "tree_processes_matched": len(matched),
    }


class LoopbackServer(http.server.ThreadingHTTPServer):
    def server_bind(self):
        # Skip HTTPServer's reverse DNS; the fixture only uses loopback.
        socketserver.TCPServer.server_bind(self)
        self.server_name = "localhost"
        self.server_port = self.server_address[1]


class Fixture(http.server.BaseHTTPRequestHandler):
    visible = {}

    def log_message(self, *_args):
        pass

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        token = urllib.parse.parse_qs(url.query).get("id", [""])[0]
        if not token or not token.replace("-", "").isalnum():
            self.send_error(404)
            return
        if url.path == "/visible":
            self.visible[token] = time.monotonic()
            self.send_response(204)
            self.end_headers()
        elif url.path == "/page":
            target = json.dumps("/visible?id=" + token)
            body = f"""<!doctype html>
<meta charset="utf-8"><title>Browser benchmark {token}</title>
<meta name="color-scheme" content="light dark">
<style>body {{ font: 20px system-ui; margin: 3rem }} main {{ max-width: 40rem }}</style>
<main><h1>Browser benchmark {token}</h1><p>Local fixture for native browser trials.</p>
<label>Editable note <input></label></main>
<script>
function report() {{
  if (document.visibilityState === 'visible') {{
    requestAnimationFrame(() => requestAnimationFrame(() => fetch({target}, {{cache:'no-store'}})));
  }}
}}
addEventListener('pageshow', report);
addEventListener('focus', report);
document.addEventListener('visibilitychange', report);
</script>""".encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)


def menu_census(pid, out):
    process = f'tell application "System Events" to tell (first application process whose unix id is {pid})'
    headings = run("osascript", "-e", process + """
set encodedRows to ""
repeat with oneItem in menu bar items of menu bar 1
    set encodedRows to encodedRows & (name of oneItem as text) & (ASCII character 30)
end repeat
return encodedRows
end tell
""").split("\x1e")
    results = {}
    for name in filter(None, headings):
        menu = "menu bar item " + json.dumps(name, ensure_ascii=False) + " of menu bar 1"
        try:
            rows = run("osascript", "-e", process + f'''
click {menu}
delay 0.20
set encodedRows to ""
repeat with oneItem in menu items of menu 1 of {menu}
    set encodedRows to encodedRows & (name of oneItem as text) & (ASCII character 30)
end repeat
return encodedRows
end tell
''')
            results[name] = [row for row in rows.split("\x1e") if row]
            capture(out / ("menu-" + name.replace("/", "-") + ".png"))
        except subprocess.SubprocessError as error:
            results[name] = {"error": getattr(error, "stderr", "") or str(error)}
        finally:
            run("osascript", "-e", 'tell application "System Events" to key code 53')
    (out / "menus.json").write_text(json.dumps(results, indent=2, ensure_ascii=False))


def capture(path):
    run("screencapture", "-x", str(path))


def appearance_screenshots(out, probe):
    # Capture both appearances after measurement so switching system theme
    # never affects the sampled launch or idle cost.
    prefix = 'tell application "System Events" to tell appearance preferences to '
    original = run("osascript", "-e", prefix + "get dark mode")
    try:
        for dark in ("false", "true"):
            run("osascript", "-e", prefix + "set dark mode to " + dark)
            time.sleep(0.8)
            capture(out / ("page-dark.png" if dark == "true" else "page-light.png"))
    finally:
        run("osascript", "-e", prefix + "set dark mode to " + original)
    probe("resize", "780,620")
    time.sleep(0.5)
    capture(out / "page-narrow.png")


def trial(name, app, index, port, helper, output, profiles, idle_seconds):
    out = output / f"{index}-{name}"
    out.mkdir()
    metadata = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    executable = metadata["CFBundleExecutable"]
    result = {"browser": name, "round": index, "bundle_version": metadata.get("CFBundleShortVersionString")}
    pid = None

    def probe_pid():
        found = subprocess.run(["pgrep", "-x", executable], text=True, capture_output=True)
        return int(found.stdout.splitlines()[0]) if found.returncode == 0 else None

    def probe(operation, *args):
        return run(str(helper), str(pid), operation, *args)

    def window_ids():
        return json.loads(probe("benchmark-window"))

    def key(code, flags=""):
        probe("native-keycode", str(code), *([flags] if flags else []))

    def page_visible(token, since):
        return wait_for(lambda: (timestamp := Fixture.visible.get(token, 0)) > since and timestamp,
                        f"visible local page {token}")

    try:
        if probe_pid():
            raise RuntimeError(f"{executable} was already running")
        if name == "ardia":
            # Match the release benchmark's throwaway, onboarding-completed data.
            profile = profiles / f"ardia-{index}"
            profile.mkdir()
            (profile / "onboarding.json").write_text('{"version":1,"completedAt":1}')
            run("launchctl", "setenv", "ARDIA_DATA_DIR", str(profile))
        start = time.monotonic()
        try:
            # Both ad-hoc signed Kestrel bundles share this runner's profile.
            # Chromium's test-only keychain flag prevents ACL prompts when
            # switching signatures. These runs never use personal profiles.
            flags = ("--args", "--use-mock-keychain") if name != "ardia" else ()
            run("open", "-na", str(app), *flags)
            pid = wait_for(probe_pid, "browser process")
        finally:
            if name == "ardia":
                run("launchctl", "unsetenv", "ARDIA_DATA_DIR")
        wait_for(window_ids, "first visible window")
        result["launch_to_window_ms"] = round(1000 * (time.monotonic() - start), 1)
        if Path(probe("benchmark-identity")) != app.resolve():
            raise RuntimeError(f"LaunchServices chose a different copy of {executable}")
        if index == 1:
            capture(out / "launch.png")
        first = f"{name}-{index}-first"
        start = time.monotonic()
        run("open", "-a", str(app), f"http://127.0.0.1:{port}/page?id={first}")
        result["open_url_to_visible_ms"] = round(1000 * (page_visible(first, start) - start), 1)
        result["one_page_idle"] = idle(pid, probe, idle_seconds)
        if index == 1:
            capture(out / "page.png")

        for tab in range(1, 6):
            token = f"{name}-{index}-tab{tab}"
            key(17, "command")
            subprocess.run(["pbcopy"], input=f"http://127.0.0.1:{port}/page?id={token}",
                           text=True, check=True, timeout=5)
            key(9, "command")
            key(36)
            page_visible(token, 0)
        result["six_pages_idle"] = idle(pid, probe, idle_seconds)
        if index == 1:
            capture(out / "six-pages.png")

        # The fixture records visibility in the HTTP server, even if it
        # happens before the input driver has returned.
        previous = f"{name}-{index}-tab4"
        start = time.monotonic()
        if name == "ardia":
            key(33, "command,shift")
        else:
            key(123, "command,control,option")
        result["switch_to_visible_ms"] = round(1000 * (page_visible(previous, start) - start), 1)

        initial = window_ids()
        start = time.monotonic()
        key(45, "command")
        wait_for(lambda: set(window_ids()) - set(initial), "new document window")
        result["new_window_ms"] = round(1000 * (time.monotonic() - start), 1)
        if index == 1:
            capture(out / "new-window.png")
            key(13, "command")
            try:
                appearance_screenshots(out, probe)
            except subprocess.SubprocessError as error:
                result["appearance_error"] = getattr(error, "stderr", "") or str(error)
    except (RuntimeError, subprocess.SubprocessError, ValueError) as error:
        result["error"] = getattr(error, "stderr", "") or str(error)
        capture(out / "failure.png")
    finally:
        if pid is not None and probe_pid() == pid:
            if index == 1 and name == "ardia":
                try:
                    menu_census(pid, out)
                except subprocess.SubprocessError as error:
                    result["menu_error"] = getattr(error, "stderr", "") or str(error)
            try:
                key(12, "command")
                wait_for(lambda: probe_pid() != pid, "normal application quit", timeout=10)
            except (RuntimeError, subprocess.SubprocessError) as error:
                result["quit_error"] = str(error)
                subprocess.run(["sample", str(pid), "1", "1", "-file", str(out / "quit-sample.txt")],
                               capture_output=True, timeout=10, check=False)
                subprocess.run(["kill", "-TERM", str(pid)], check=False)
                wait_for(lambda: probe_pid() != pid, "application exit")
        (out / "result.json").write_text(json.dumps(result, indent=2))
    print(json.dumps(result), flush=True)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("ardia", type=Path)
    parser.add_argument("--rounds", type=int, choices=range(1, 6), default=3)
    parser.add_argument("--idle-seconds", type=int, choices=range(5, 31), default=12)
    args = parser.parse_args()
    if os.environ.get("CI") != "true":
        parser.error("This probe requires a disposable CI desktop")
    args.out.mkdir(parents=True, exist_ok=True)
    helper = args.out / "macos-accessibility"
    run("swiftc", str(Path(__file__).with_name("macos-accessibility.swift")), "-o", str(helper))
    apps = [("baseline", args.baseline), ("candidate", args.candidate), ("ardia", args.ardia)]
    results = []
    with tempfile.TemporaryDirectory(prefix="kestrel-browser-bench-", dir="/tmp") as profiles, \
            LoopbackServer(("127.0.0.1", 0), Fixture) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        for index in range(args.rounds):
            for name, app in apps[index % len(apps):] + apps[:index % len(apps)]:
                results.append(trial(name, app, index + 1, server.server_port, helper, args.out, Path(profiles), args.idle_seconds))
        server.shutdown()
    medians = {}
    for name, _ in apps:
        rows = [row for row in results if row["browser"] == name]
        flat = []
        for row in rows:
            flat.append({
                **{key: value for key, value in row.items() if key.endswith("_ms")},
                **{f"{section}.{key}": value for section in ("one_page_idle", "six_pages_idle")
                   for key, value in row.get(section, {}).items()},
            })
        medians[name] = {
            key: {"median": statistics.median(values), "samples": len(values)}
            for key in sorted({key for row in flat for key in row})
            if (values := [row[key] for row in flat if row.get(key) is not None])
        }
    (args.out / "summary.json").write_text(json.dumps({"medians": medians, "trials": results}, indent=2))
    helper.unlink()
    print(json.dumps(medians, indent=2))
    return any("error" in row or "quit_error" in row or "menu_error" in row for row in results)


if __name__ == "__main__":
    raise SystemExit(main())
