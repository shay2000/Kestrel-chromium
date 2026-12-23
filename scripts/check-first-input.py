"""Hosted Mac only. Check the visible blank tab before any external URL opens."""
import json
from pathlib import Path
import subprocess
import sys
import time


helper, pid, app, directory = sys.argv[1:5]


def probe(*args):
    return subprocess.check_output([helper, pid, *args], text=True, timeout=10).strip()


def rows():
    nodes = [n for n in json.loads(probe("layout")) if "New Tab" in (n["AXTitle"], n["AXDescription"])]

    # Only the selected row is exposed as a button.
    return {n["frame"]["y"] for n in nodes if n.get("frame") and n["AXRole"] in ("AXButton", "AXStaticText")}


def check_text(marker):
    probe("native-key", marker)
    for _ in range(20):
        fields = json.loads(probe("fields", "Address bar"))
        if marker in fields:
            print("first_input_passed", marker, flush=True)
            probe("native-keycode", "0", "command")
            probe("native-keycode", "51")
            return
        time.sleep(0.1)
    raise RuntimeError("Missing native input in New Tab for " + marker)


def check_page():
    """Navigate via the real field and edit a page without renderer automation."""
    from http.server import BaseHTTPRequestHandler
    from threading import Event, Thread
    from loopback_fixture import LoopbackServer

    signals = {path: Event() for path in ("/ready", "/text", "/date")}

    class Page(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path in signals:
                signals[self.path].set()
            if self.path != "/":
                self.send_response(204)
                self.end_headers()
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.end_headers()
            self.wfile.write(b"""<!doctype html><title>Input check</title>
                <input id="entry" style="width:95vw;height:60vh">
                <input id="day" type="date" value="2026-01-01">
                <script>
                document.querySelector('#entry').oninput = e => {
                    if (e.target.value === 'test text') fetch('/text');
                };
                document.querySelector('#day').oninput = e => {
                    if (e.target.value && e.target.value !== '2026-01-01') fetch('/date');
                };
                fetch('/ready');
                </script>""")

    def expect(path):
        if not signals[path].wait(12):
            raise RuntimeError("No loopback input confirmation for " + path)
        print("page_input_passed", path, flush=True)

    with LoopbackServer(("127.0.0.1", 0), Page) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            probe("native-key", f"http://127.0.0.1:{server.server_port}/")
            probe("native-keycode", "36")
            expect("/ready")
            time.sleep(1)
            probe("fixture-click")
            probe("native-key", "test text")
            expect("/text")
            probe("native-keycode", "48")
            # Enter 02 into the first segment of the date via native number keys.
            probe("native-keycode", "29")
            probe("native-keycode", "19")
            expect("/date")
        finally:
            server.shutdown()


if Path(probe("benchmark-identity")).resolve() != Path(app).resolve():
    raise RuntimeError("Expected the smoke test bundle")
try:
    if not json.loads(probe("count", "New tab"))["count"] or len(rows()) != 1:
        raise RuntimeError("Expected a New Tab control and one blank tab row")
    check_text("2026-12-23")
    probe("native-keycode", "17", "command")
    time.sleep(0.35)
    check_text("kt-493782-z")
    if sys.argv[5:] == ["--windows"]:
        probe("native-keycode", "48")
        time.sleep(0.4)
        before = rows()
        probe("pointer", "New tab")
        time.sleep(0.7)
        if len(rows()) != len(before) + 1:
            raise RuntimeError("New tab button did not create a second row")
        check_text("ks-708123-z")
        probe("close-document")
        time.sleep(1)
        probe("native-keycode", "45", "command")
        time.sleep(2)
        check_text("kw-271903-z")
        # Give the bookmark shelf keyboard focus, then ask for a new search.
        probe("native-keycode", "48")
        time.sleep(0.4)
        if json.loads(probe("focused", "Address bar"))["focused"]:
            raise RuntimeError("Tab did not leave search")
        probe("native-keycode", "17", "command")
        time.sleep(0.4)
        check_text("kb-184275-z")
        check_page()
        probe("native-keycode", "12", "command")
except Exception:
    subprocess.run(["screencapture", "-x", directory + "/first-input-failure.png"])
    Path(directory, "first-input-layout.json").write_text(probe("layout"))
    raise
