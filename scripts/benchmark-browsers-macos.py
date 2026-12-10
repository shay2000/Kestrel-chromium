#!/usr/bin/env python3
"""Interleave Kestrel and Ardia trials on one disposable macOS desktop."""

import argparse
import http.server
import json
import os
from pathlib import Path
import plistlib
import statistics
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


def processes():
    result = {}
    for row in run("ps", "-axo", "pid=,ppid=,time=,rss=").splitlines():
        pid, parent, cpu_time, rss = row.split()
        cpu = 0
        for component in cpu_time.split(":"):
            cpu = cpu * 60 + float(component)
        result[int(pid)] = (int(parent), cpu, int(rss))
    return result


def process_tree(root, snapshot):
    tree = {root}
    while True:
        children = {pid for pid, (parent, _, _) in snapshot.items() if parent in tree}
        if children <= tree:
            return {pid: snapshot[pid] for pid in tree if pid in snapshot}
        tree.update(children)


def idle(pid, seconds):
    time.sleep(3)
    first = process_tree(pid, processes())
    start = time.monotonic()
    time.sleep(seconds)
    last = process_tree(pid, processes())
    elapsed = time.monotonic() - start
    if pid not in first or pid not in last:
        raise RuntimeError("Browser exited during idle sample")
    cpu = sum(last[p][1] - first[p][1] for p in first.keys() & last.keys())
    return {
        "main_cpu_pct": round(100 * (last[pid][1] - first[pid][1]) / elapsed, 3),
        "tree_cpu_pct": round(100 * cpu / elapsed, 3),
        "tree_rss_mib": round(sum(row[2] for row in last.values()) / 1024, 1),
        "tree_processes_before": len(first),
        "tree_processes_after": len(last),
    }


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
set names to ""
repeat with row in menu bar items of menu bar 1
    set names to names & (name of row as text) & ASCII character 30
end repeat
return names
end tell
""").split("\x1e")
    results = {}
    for name in filter(None, headings):
        menu = "menu bar item " + json.dumps(name, ensure_ascii=False) + " of menu bar 1"
        try:
            rows = run("osascript", "-e", process + f'''
click {menu}
delay 0.20
set names to ""
repeat with row in menu items of menu 1 of {menu}
    set names to names & (name of row as text) & ASCII character 30
end repeat
return names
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


def trial(name, app, index, port, helper, output, idle_seconds):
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
        start = time.monotonic()
        run("open", "-na", str(app))
        pid = wait_for(probe_pid, "browser process")
        wait_for(window_ids, "first visible window")
        result["launch_to_window_ms"] = round(1000 * (time.monotonic() - start), 1)
        if index == 1:
            capture(out / "launch.png")
        first = f"{name}-{index}-first"
        start = time.monotonic()
        run("open", "-a", str(app), f"http://localhost:{port}/page?id={first}")
        result["open_url_to_visible_ms"] = round(1000 * (page_visible(first, start) - start), 1)
        result["one_page_idle"] = idle(pid, idle_seconds)
        if index == 1:
            capture(out / "page.png")

        for tab in range(1, 6):
            token = f"{name}-{index}-tab{tab}"
            key(17, "command")
            if name != "ardia":
                key(37, "command,control")
            probe("native-key", f"http://localhost:{port}/page?id={token}")
            key(36)
            page_visible(token, 0)
        result["six_pages_idle"] = idle(pid, idle_seconds)
        if index == 1:
            capture(out / "six-pages.png")

        # The fixture records visibility in the HTTP server, even if it
        # happens before the input driver has returned.
        previous = f"{name}-{index}-tab4"
        start = time.monotonic()
        if name == "ardia":
            key(48, "control,shift")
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
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        for index in range(args.rounds):
            for name, app in apps[index % len(apps):] + apps[:index % len(apps)]:
                results.append(trial(name, app, index + 1, server.server_port, helper, args.out, args.idle_seconds))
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
            if (values := [row[key] for row in flat if key in row])
        }
    (args.out / "summary.json").write_text(json.dumps({"medians": medians, "trials": results}, indent=2))
    helper.unlink()
    print(json.dumps(medians, indent=2))
    return any("error" in row or "quit_error" in row for row in results)


if __name__ == "__main__":
    raise SystemExit(main())
