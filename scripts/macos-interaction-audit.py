#!/usr/bin/env python3
"""Check motion and the local extension install journey on a disposable Mac."""
import argparse
import http.server
import json
import math
import statistics
import os
from pathlib import Path
import plistlib
import subprocess
import threading
import time
import uuid
import zipfile
from urllib.parse import parse_qs, urlsplit


def timing_stats(values):
    if not values:
        return {"count": 0}
    ordered = sorted(values)
    return {"count": len(values), "median_ms": statistics.median(ordered),
            "p95_ms": ordered[math.ceil(0.95 * len(ordered)) - 1], "worst_ms": ordered[-1]}


def panel_summary(samples):
    gaps, resize, periods = [], [], []
    missing = 0
    for events in samples:
        traces = [e["delivery"] for e in events if "delivery" in e]
        resize.extend(e["duration_ms"] for e in events if "duration_ms" in e)
        if len(traces) != 1 or " periods_ms=" not in traces[0]:
            missing += 1
            continue
        raw, reference = traces[0].split("gaps_ms=")[1].split(" periods_ms=")
        intervals, targets = json.loads(raw), json.loads(reference)
        if not intervals or len(intervals) != len(targets) or min(targets) <= 0:
            missing += 1
            continue
        gaps.extend(intervals)
        periods.extend(targets)
    return {"transitions": len(samples), "missing_traces": missing,
            "callback": timing_stats(gaps), "target_period": timing_stats(periods),
            "over_two_periods": sum(g > 2 * p for g, p in zip(gaps, periods)),
            "native_resize": timing_stats(resize)}


def run(*args):
    return subprocess.run(args, capture_output=True, text=True, check=True, timeout=90).stdout.strip()


def verify_action_pixels(badge, pixels):
    expected = {"A": ("blue", "red"), "B": ("orange", "green")}[badge]
    if any(pixels[colour] < 12 for colour in expected):
        raise RuntimeError(f"Missing rendered icon or badge on {badge}: {pixels}")


def verify_toolbar_position(action, assistant):
    gap = assistant["x"] - (action["x"] + action["width"])
    centre = lambda frame: frame["y"] + frame["height"] / 2
    if not 0 <= gap <= 16 or abs(centre(action) - centre(assistant)) > 3:
        raise RuntimeError(f"Extension must sit immediately left of Assistant: {action}, {assistant}")
    return gap


def verify_worker_wake(before, after):
    if not before or not after or before == after:
        raise RuntimeError("A fresh extension worker was not observed after idle")


def verify_lifecycles(retired, events):
    """Only check pages opened after worker startup, when listeners are installed."""
    for tab, window in retired.items():
        history = [(kind, owner) for kind, target, owner in events if target == tab]
        expected = [(kind, window) for kind in ("created", "activated", "loading", "complete", "removed")]
        if history != expected:
            raise RuntimeError(f"Unexpected native lifecycle for tab {tab} in window {window}: {history}")


def verify_popup(page, reports, retired):
    """Compare a fresh Chrome query to the original worker report, never the URL."""
    if len(reports) != 1 or reports[0].get("kind") != "popup":
        raise RuntimeError("Expected one popup callback without a page reload")
    current = reports[0].copy()
    live = current.pop("live", [])
    events = current.pop("events", [])
    if current != dict(page, kind="popup") or page["tabId"] not in live:
        raise RuntimeError("Popup reached the wrong native tab or window")
    if set(retired).intersection(live):
        raise RuntimeError("Closed tab still queryable")
    if any(kind == "removed" and tab == page["tabId"] for kind, tab, _ in events):
        raise RuntimeError("Popup reached an already removed native tab")
    return current, live, events


class Fixture(http.server.BaseHTTPRequestHandler):
    actions = []

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        if self.path != "/action" or not 0 < length <= 8192:
            self.send_error(400)
            return
        Fixture.actions.append(json.loads(self.rfile.read(length)))
        self.send_response(204)
        self.end_headers()

    blocked_requests = 0
    control_requests = 0
    preview_requests = 0
    offline = True

    def do_GET(self):
        if self.path == "/audit-blocked":
            Fixture.blocked_requests += 1
        if self.path == "/audit-control":
            Fixture.control_requests += 1
        page = b"""<!doctype html><meta charset="utf-8"><title>Kestrel Motion Fixture</title>
<style>body{margin:0;background:#e8f2f8;color:#173447;font:22px system-ui}
header{padding:28px;background:#c7e0ed}main{padding:28px}input{font:inherit}</style>
<header>Kestrel Motion Fixture</header>
<main><h1>Local browser check</h1><label>Editable note <input></label></main>"""
        if self.path in ("/rail", "/popup"):
            title = b"Rail destination" if self.path == "/rail" else b"Popup destination"
            page = page.replace(b"Kestrel Motion Fixture", title).replace(b"Local browser check", title)
        if self.path == "/second":
            page += b"""<style>input{position:fixed;top:34vh;left:10%;height:25vh;width:80%}</style>
<script>document.querySelector('input').oninput = event => {
  if (event.target.value === "kk") document.querySelector('header').textContent = "Typing preserved";
};</script>"""
        if self.path == "/recovery":
            if Fixture.offline:
                self.close_connection = True
                return
            page = page.replace(b"Local browser check", b"Server recovered")
        if self.path == "/preview":
            Fixture.preview_requests += 1
            page = page.replace(b"Local browser check", b"Preview document")
        if self.path == "/isolation":
            page = page.replace(b"Local browser check", b"Window isolation")
            page += b"""<script>setTimeout(() => {
                if (!document.querySelector('[data-audit-injected]')) {
                    document.querySelector('main').append("No fixture injected");
                }
            }, 2000);</script>"""
        if self.path == "/outside":
            page = page.replace(b"Local browser check", b"Outside permission scope")
            page += b"""<script>setTimeout(() => {
                if (!document.querySelector('main h2')) {
                    document.querySelector('main').append("Page unchanged");
                }
            }, 1800);</script>"""
        if self.path == "/denied":
            page += b"""<script>
            async function attempt(kind) {
                try {
                    const stream = await navigator.mediaDevices.getUserMedia({[kind]:true});
                    stream.getTracks().forEach(t => t.stop());
                    return "Unexpected access";
                } catch (e) {
                    const name = kind === "video" ? "camera" : "microphone";
                    const state = await navigator.permissions.query({name});
                    return kind + (e.name === "NotAllowedError" ? " denied" :
                        state.state === "denied" ? " denied by policy " + e.name : " " + e.name);
                }
            }
            (async () => {
                const video = await attempt("video");
                const audio = await attempt("audio");
                document.querySelector("main").textContent = video + " and " + audio;
            })();
            </script>"""
        self.send_response(200)
        if self.path == "/denied":
            self.send_header("Permissions-Policy", "camera=(), microphone=()")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(page)))
        self.end_headers()
        self.wfile.write(page)

    def log_message(self, *_args):
        pass


class Audit:
    def __init__(self, app, out, helper, recorder, ocr, url):
        self.app, self.out, self.helper, self.recorder = app, out, helper, recorder
        self.ocr, self.url = ocr, url
        self.pid = None
        self.events = []

    def record(self, label, **event):
        row = {"check": label, **event}
        self.events.append(row)
        (self.out / "events.json").write_text(json.dumps(self.events, indent=2))
        print(json.dumps(row), flush=True)

    def wait(self, predicate, label, timeout=12):
        start = time.monotonic()
        last_error = None
        while time.monotonic() - start < timeout:
            try:
                if predicate():
                    self.record(label, observed_ms=round(1000 * (time.monotonic() - start)))
                    return
            except subprocess.CalledProcessError as error:
                last_error = error.stderr
            time.sleep(0.12)
        raise RuntimeError(f"{label} was not observed. {last_error or ''}")

    def process_id(self):
        processes = subprocess.run(["pgrep", "-x", "Kestrel"], text=True, capture_output=True)
        return processes.stdout.splitlines()[0] if processes.returncode == 0 else None

    def launch(self, profile=None, *, accessibility=False):
        if self.process_id():
            raise RuntimeError("The disposable Kestrel process was already running")
        flags = [] if os.environ.get("KESTREL_LAPTOP") == "true" else ["--kestrel-motion-audit"]
        if accessibility:
            flags.append("--force-renderer-accessibility")
        if profile is not None:
            flags.append("--kestrel-profile=" + str(profile).upper())
        self.panel_log = self.out.parent / ("panel-" + self.out.name + ".log")
        run("open", "-na", str(self.app), "--stderr", str(self.panel_log), "--args", "--use-mock-keychain", *flags, "--use-fake-device-for-media-stream")
        self.record("standard motion requested" if flags else "using system motion settings")
        self.wait(self.process_id, "application started")
        self.pid = self.process_id()
        self.wait(lambda: Path(run(str(self.helper), self.pid, "benchmark-identity")) == self.app.resolve(),
                  "expected application bundle launched")
        self.wait(lambda: self.probe("benchmark-window"), "document window appeared")

    def probe(self, action, *args):
        return json.loads(run(str(self.helper), self.pid, action, *args))

    def key(self, code, modifiers=None):
        self.probe("native-keycode", str(code), *([modifiers] if modifiers else []))

    def count(self, label):
        return self.probe("count", label)["count"]

    def enabled(self, label):
        return self.probe("enabled", label)["enabled"]

    def click(self, label):
        self.probe("pointer", label)

    def snapshot(self, name, *words):
        path = self.out / (name + ".png")
        run("screencapture", "-xm", str(path))
        if words:
            run(str(self.ocr), str(path), *words)
        return path

    def quit(self):
        self.key(12, "command")
        self.wait(lambda: not self.process_id(), "application quit normally")

    def open_fixture(self):
        run("open", "-a", str(self.app), self.url)
        self.wait(lambda: any(self.url in value for value in self.probe("fields", "Address bar")),
                  "local fixture address visible", timeout=20)
        self.wait(lambda: self.has_text("Local browser check"), "fixture rendered", timeout=20)

    def has_text(self, *words):
        try:
            self.snapshot("readback", *words)
        except subprocess.CalledProcessError:
            return False
        return True

    def measure_motion(self, label, action, visible, sidebar):
        offset = self.panel_log.stat().st_size if self.panel_log.exists() else 0
        began = time.monotonic()
        action()
        if sidebar:
            # Avoid a synchronous AX tree walk on the app's main thread
            # during the interval under measurement.
            time.sleep(0.65)
            if self.panel_log.exists():
                with self.panel_log.open("rb") as stream:
                    stream.seek(offset)
                    for line in stream.read().decode(errors="replace").splitlines():
                        if line.startswith("KESTREL_PANEL resize_ms="):
                            self.record(label + " native resize", duration_ms=float(line.split("=")[1]))
                        elif line.startswith("KESTREL_PANEL "):
                            self.record(label + " display link", delivery=line)
        self.wait(visible, label + " reached its expected state")
        self.record(label, verification_elapsed_ms=round((time.monotonic() - began) * 1000))

    def motion(self, name, action, visible, capture=True):
        # Sidebar transitions run once with the recorder and once without it
        # so display-link and native resize traces can be compared directly.
        label = name if capture else name + "-no-capture"
        if not capture:
            if "-sidebar-" not in name:
                raise ValueError(f"Uncaptured paired motion is limited to sidebar transitions: {name}")
            time.sleep(0.5)
            self.measure_motion(label, action, visible, sidebar=True)
            return
        path = self.out / name
        path.mkdir()
        self.snapshot(name + "-before")
        with (path / "capture.log").open("w") as log:
            recorder = subprocess.Popen([str(self.recorder), str(path)], stdout=log, stderr=log)
            try:
                self.wait(lambda: (path / "ready").exists() or recorder.poll() is not None, "capture initialised")
                if recorder.poll() is not None:
                    raise RuntimeError(f"ScreenCaptureKit did not start. See {name}/capture.log")
                time.sleep(0.5)
                self.measure_motion(label, action, visible, sidebar="-sidebar-" in name)
            finally:
                try:
                    result = recorder.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    recorder.terminate()
                    recorder.wait(timeout=5)
                    raise
            if result != 0:
                raise RuntimeError(f"Screen capture failed for {name}")
        times = json.loads((path / "timestamps.json").read_text())
        if len(times) < 2:
            raise RuntimeError(f"ScreenCaptureKit captured fewer than two frames for {name}")
        self.record(name + " capture", frames=len(times), span_ms=round((times[-1] - times[0]) * 1000))
        self.snapshot(name + "-settled")

    def test_laptop(self):
        display = self.probe("laptop-display")
        self.record("macOS display", **display)
        self.open_fixture()
        errors = []
        for width, height in [(700, 552), (1512, 982), (1728, 1117)]:
            prefix = f"laptop-{width}"
            self.probe("resize", f"{width},{height}")
            time.sleep(1)
            actual = self.probe("window-bounds")
            self.record(prefix, **actual)
            if (actual["width"], actual["height"]) != (width, height):
                errors.append(f"requested {width}x{height}, received {actual}")
            self.snapshot(prefix + "-page", "Local browser check")
            for label, code, control in [("search", 17, "Attach a file or tab"), ("assistant", 14, "Assistant message")]:
                self.key(code, "command")
                self.wait(lambda: self.count(control) == 1, label + " visible")
                time.sleep(0.6)
                self.snapshot(prefix + "-" + label)
                layout = self.probe("layout")
                (self.out / (prefix + "-" + label + ".json")).write_text(json.dumps(layout, indent=2))
                for expected in (control, "New tab", "Resize tab sidebar"):
                    matches = [row for row in layout if expected in (row["AXDescription"], row["AXTitle"])]
                    if not any(row.get("insideMainWindow") and row.get("onscreen") for row in matches):
                        errors.append(prefix + " clipped " + expected)
                if code == 17:
                    self.key(53)
                else:
                    self.key(14, "command")
                self.wait(lambda: self.count(control) == 0, label + " dismissed")
                time.sleep(0.35)
        self.key(17, "command")
        self.wait(lambda: self.count("Attach a file or tab") == 1, "wide split search opened")
        self.probe("native-key", self.url + "popup")
        self.key(124, "command")
        divider = "Resize split panes"
        self.wait(lambda: self.count(divider) == 1 and self.has_text("Local browser check", "Popup destination"),
                  "large split rendered both documents", timeout=20)
        x, y = self.center(divider)
        self.drag((x, y), (x + 110, y))
        self.wait(lambda: self.center(divider)[0] > x + 40, "wide divider moved")
        self.snapshot("laptop-split", "Local browser check", "Popup destination")
        self.key(43, "command")
        self.wait(lambda: self.has_text("Kestrel Settings", "General"), "laptop settings open")
        self.snapshot("laptop-settings")
        self.click("Dark")
        time.sleep(1)
        self.snapshot("laptop-dark-settings", "Colour scheme")
        self.key(13, "command")
        time.sleep(0.8)
        self.snapshot("laptop-dark-split", "Local browser check", "Popup destination")
        # Closing the last document leaves the application alive. Open a
        # fresh window (not Undo Close) and check its actual sidebar tiles.
        self.probe("close-document")
        self.wait(lambda: not self.probe("benchmark-window"), "last browser window closed")
        self.key(45, "command")
        self.wait(lambda: self.probe("benchmark-window"), "new document in same process")
        self.wait(lambda: self.count("Pinned tab: YouTube") and self.count("Pinned tab: Gmail"),
                  "saved pins returned in a fresh window")
        self.snapshot("laptop-pins-reopened")
        if errors:
            raise RuntimeError(str(errors))

    def warm_sidebar_cycles(self):
        # Keep the first paired runs separate. No recorder or AX walks during motion.
        for panel, key, modifiers, field, initially_open in (
                ("tab", 1, "command,control", "New tab", True),
                ("assistant", 14, "command", "Assistant message", False)):
            samples = {"show": [], "hide": []}
            for cycle in range(10):
                for opened in (not initially_open, initially_open):
                    direction = "show" if opened else "hide"
                    start = len(self.events)
                    self.motion(f"{panel}-sidebar-{direction}-warm-{cycle + 1}",
                                lambda: self.key(key, modifiers),
                                lambda: self.count(field) == int(opened), capture=False)
                    samples[direction].append(self.events[start:])
            for direction, runs in samples.items():
                self.record(f"{panel}-sidebar-{direction} warm summary", **panel_summary(runs))

    def test_motion(self):
        self.open_fixture()
        self.wait(lambda: self.count("New tab") == 1, "tab sidebar visible before test")
        # Paired sidebar runs execute the same shortcut with and without the
        # recorder. The captured run comes first for the tab hide and the
        # Assistant show, and second for the other two transitions.
        self.motion("tab-sidebar-hide", lambda: self.key(1, "command,control"),
                    lambda: self.count("New tab") == 0)
        self.motion("tab-sidebar-show", lambda: self.key(1, "command,control"),
                    lambda: self.count("New tab") == 1, capture=False)
        self.motion("tab-sidebar-hide", lambda: self.key(1, "command,control"),
                    lambda: self.count("New tab") == 0, capture=False)
        self.motion("tab-sidebar-show", lambda: self.key(1, "command,control"),
                    lambda: self.count("New tab") == 1)
        self.motion("new-tab-search-show", lambda: self.key(17, "command"),
                    lambda: self.count("Attach a file or tab") == 1)
        self.snapshot("floating-search-visible", "Search or ask anything")
        self.probe("native-key", "Kestrel overlay input")
        self.wait(lambda: self.has_text("Kestrel overlay input"), "typed text reached the visible native search field")
        self.snapshot("floating-search-typed", "Kestrel overlay input")
        self.key(0, "command")
        self.key(51)
        self.motion("new-tab-search-dismiss", lambda: self.key(53),
                    lambda: self.count("Attach a file or tab") == 0)
        self.motion("assistant-sidebar-show", lambda: self.key(14, "command"),
                    lambda: self.count("Assistant message") == 1)
        try:
            self.wait(lambda: self.probe("focused", "Assistant message")["focused"],
                      "assistant field takes keyboard focus after sliding in")
            self.probe("native-key", "Meadow draft")
            self.wait(lambda: "Meadow draft" in self.probe("fields", "Assistant message"),
                      "assistant accepts an unsent draft without another click")
            self.snapshot("assistant-focused", "Meadow draft")
            self.key(0, "command")
            self.key(51)
        except Exception:
            if self.count("Assistant message") == 1:
                self.key(14, "command")
                self.wait(lambda: self.count("Assistant message") == 0, "assistant sidebar closed after failure")
            raise
        self.motion("assistant-sidebar-hide", lambda: self.key(14, "command"),
                    lambda: self.count("Assistant message") == 0, capture=False)
        self.motion("assistant-sidebar-show", lambda: self.key(14, "command"),
                    lambda: self.count("Assistant message") == 1, capture=False)
        self.motion("assistant-sidebar-hide", lambda: self.key(14, "command"),
                    lambda: self.count("Assistant message") == 0)
        self.warm_sidebar_cycles()
        self.snapshot("motion-final", "Local browser check")

    def center(self, label):
        for node in self.probe("layout"):
            if label in (node["AXDescription"], node["AXTitle"]) and node.get("frame"):
                f = node["frame"]
                return (f["x"] + f["width"] / 2, f["y"] + f["height"] / 2)
        raise RuntimeError("Missing drag target " + label)

    def drag(self, start, end):
        self.probe("drag", ",".join(map(str, (*start, *end))))

    def test_pins(self):
        first, second = "Pinned tab: YouTube", "Pinned tab: Gmail"
        for name, a, b in [("pin-reorder", first, second), ("pin-restore", second, first)]:
            start, end = self.center(a), self.center(b)
            self.record(name + " targets", start=start, end=end)
            if start == end:
                raise RuntimeError("Pinned tiles share a target")
            def swapped():
                return all(abs(value - expected) <= 2
                           for value, expected in zip((*self.center(a), *self.center(b)), (*end, *start)))
            self.motion(name, lambda: self.drag(start, end), swapped)
            self.record(name + " placement", before=[start, end], after=[self.center(a), self.center(b)])
        self.snapshot("pins-page-retained", "Local browser check")

    def test_search(self):
        # Read the actual button position before interacting, including when
        # the active page lives in a separate Chromium window.
        def address_button():
            return next((node["AXDescription"] for node in self.probe("layout")
                         if node["AXRole"] == "AXButton" and node["AXDescription"].startswith("Address bar, ")), None)
        self.wait(address_button, "formatted address button visible")
        address = self.probe("pointer", address_button())
        pin = self.center("Pinned tab: YouTube")
        if address["y"] >= pin[1] or address["x"] >= self.center("Resize tab sidebar")[0]:
            raise RuntimeError("Address button is not above the pinned grid")
        self.record("rail address clicked", address=address, pin=pin)
        self.wait(lambda: self.probe("focused", "Address bar")["focused"], "rail editor focused")
        self.key(0, "command")
        self.probe("native-key", self.url + "rail")
        self.snapshot("search-rail-editing")
        self.key(36)
        self.wait(lambda: self.has_text("Rail destination"), "rail address loaded local page")
        self.key(17, "command")
        self.wait(lambda: self.count("Attach a file or tab") == 1, "popup reopened")
        self.probe("native-key", self.url + "popup")
        self.snapshot("search-popup-editing")
        self.key(36)
        self.wait(lambda: self.count("Attach a file or tab") == 0 and self.has_text("Popup destination"),
                  "popup submitted to a new page")
        self.snapshot("search-popup-result")
        # Keep the remaining search checks independent of drag failures.
        try:
            self.test_regular_drag()
            drag_failure = None
        except (RuntimeError, subprocess.SubprocessError) as error:
            drag_failure = str(error)
            self.snapshot("tab-drag-failure")
            (self.out / "tab-layout.json").write_text(json.dumps(self.probe("layout"), indent=2))
        self.key(13, "command")
        self.wait(lambda: self.has_text("Rail destination"), "closing popup tab restores previous page")
        self.key(37, "command,control")
        self.wait(lambda: self.probe("focused", "Address bar")["focused"], "control command L refocused address")
        self.key(0, "command")
        query = "kestrel bird habitat"
        self.probe("native-key", query)
        self.snapshot("search-plain-query")
        self.key(36)
        def routed():
            for value in self.probe("fields", "Address bar"):
                url = urlsplit(value)
                if url.hostname == "www.google.com" and parse_qs(url.query).get("q") == [query]:
                    return True
            return False
        self.wait(routed, "plain text routed to default search engine with exact query")
        self.snapshot("search-engine-navigation")
        if drag_failure:
            raise RuntimeError(drag_failure)

    def test_split(self, check=None):
        self.key(17, "command")
        self.wait(lambda: self.count("Attach a file or tab") == 1, "split search opened")
        self.probe("native-key", self.url + "popup")
        self.key(124, "command")
        divider = "Resize split panes"
        self.wait(lambda: self.count(divider) == 1 and self.has_text("Origin active", "Popup active"),
                  "extension rendered in both split pages", timeout=20)
        self.snapshot("split-open")
        if check:
            check("split-open")
        x, y = self.center(divider)
        self.drag((x, y), (x + 75, y))
        self.wait(lambda: self.center(divider)[0] > x + 25, "drag changed split widths")
        self.snapshot("split-resized", "Origin active", "Popup active")
        self.probe("menu_select", "Tabs|Equal Split Widths")
        self.wait(lambda: abs(self.center(divider)[0] - x) < 3, "equal widths restored")
        self.snapshot("split-equal")
        self.probe("menu_select", "Tabs|Separate Split View")
        self.wait(lambda: self.count(divider) == 0 and self.has_text("Popup active"),
                  "separation kept selected page")
        self.snapshot("split-separated")
        if check:
            check("split-separated")
        self.key(13, "command")
        self.wait(lambda: self.has_text("Origin active"), "closing separated page restored original")

    def test_preview(self, check=None):
        self.open_fixture()
        for attempt in ("dismiss", "promote"):
            self.key(17, "command")
            self.wait(lambda: self.count("Attach a file or tab") == 1, "preview search opened")
            self.probe("native-key", self.url + "preview")
            self.wait(lambda: self.count("Preview webpage") == 1, "preview action exposed")
            self.snapshot("preview-choice")
            self.click("Preview webpage")
            self.wait(lambda: self.has_text("Preview document", "Open in Tab", "Preview active"),
                      "live preview and extension rendered")
            self.snapshot("preview-" + attempt)
            if check:
                check("preview-" + attempt)
            if attempt == "dismiss":
                self.key(53)
                self.wait(lambda: self.has_text("Local browser check", "Origin active")
                          and self.count("Open in Tab") == 0, "Escape restored the source")
            else:
                self.probe("pointer-preview-note", "Editable note", str(self.out / "preview-promote.png"))
                self.probe("native-key", "Field journal")
                self.wait(lambda: self.has_text("Field journal"), "preview accepted typing")
                self.snapshot("preview-typed")
                if check:
                    check("preview-focused")
                self.click("Open in Tab")
                self.wait(lambda: self.count("Open in Tab") == 0 and
                          any(self.url + "preview" in v for v in self.probe("fields", "Address bar"))
                          and self.has_text("Preview document", "Preview active", "Field journal"),
                          "preview promoted to a full tab")
                self.snapshot("preview-full")
                if check:
                    check("preview-full")
                if Fixture.preview_requests != 2:
                    raise RuntimeError(f"Two previews fetched the page {Fixture.preview_requests} times")
                self.record("no reload on promotion", requests=Fixture.preview_requests)
                self.key(13, "command")
                self.wait(lambda: self.has_text("Local browser check", "Origin active"),
                          "closing promoted tab returned to source")

    def test_dashboard_preview(self):
        self.click("New tab")
        self.wait(lambda: self.count("Attach a file or tab") == 1, "blank dashboard open")
        self.probe("native-key", self.url + "popup")
        self.wait(lambda: self.count("Preview webpage") == 1, "dashboard preview offered")
        self.click("Preview webpage")
        self.wait(lambda: self.has_text("Popup active", "Open in Tab"), "dashboard preview rendered")
        self.snapshot("dashboard-preview")
        self.key(36, "command")
        self.wait(lambda: self.count("Open in Tab") == 0 and self.has_text("Popup active")
                  and any(self.url + "popup" in v for v in self.probe("fields", "Address bar")),
                  "command Return promoted the preview")
        self.key(13, "command")
        self.wait(lambda: self.count("Attach a file or tab") == 1, "blank dashboard restored")

    def test_site_scope(self):
        # Same server, different hostname. The extension only matches 127.0.0.1.
        self.live_page(self.url.replace("127.0.0.1", "localhost") + "outside",
                       "scope", "Outside permission scope", "Page unchanged")
        if self.has_text("Origin active"):
            raise RuntimeError("The extension modified a page outside its host match")
        self.key(13, "command")
        self.wait(lambda: self.has_text("Origin active"), "extension still active on permitted host")

    def test_live_pages(self):
        self.live_page("https://en.wikipedia.org/wiki/Kestrel", "wiki", "falcon", "kestrel")

    def test_documentation(self):
        self.live_page("https://developer.mozilla.org/en-US/docs/Web/CSS", "mdn",
                       "Cascading Style Sheets", "CSS")

    def live_page(self, url, name, *words):
        self.key(17, "command")
        self.wait(lambda: self.count("Attach a file or tab") == 1, "live popup opened")
        self.probe("native-key", url)
        self.key(36)
        if name == "wiki":
            self.wait(lambda: self.has_text("Wikipedia") or self.has_text(*words),
                      "Wikipedia loaded", timeout=25)
            # The donation panel may arrive after the first article paint.
            time.sleep(3)
            for step in range(6):
                if self.has_text(*words):
                    time.sleep(0.6)
                    if self.has_text(*words):
                        self.snapshot("live-" + name, *words)
                        return
                # Seasonal fundraising banners can occupy the first viewport.
                # Scroll the article without interacting with the donation form.
                self.snapshot(f"wiki-scroll-{step}")
                self.probe("scroll-article")
        self.wait(lambda: self.has_text(*words), name + " rendered body text", timeout=25)
        self.snapshot("live-" + name, *words)

    def inspect_results(self):
        # Do not mistake the typed query in browser chrome for a search result.
        try:
            self.wait(lambda: any(self.has_text("kestrel", word) for word in
                                  ("grassland", "falcon", "nesting", "farmland", "open areas", "meadows")),
                      "live Google results contain relevant body text", timeout=18)
        finally:
            self.snapshot("live-google")

    def test_regular_drag(self):
        def rail_rows():
            seam = self.center("Resize tab sidebar")[0]
            return {label: (f["x"] + f["width"] / 2, f["y"] + f["height"] / 2)
                    for node in self.probe("layout") if (f := node.get("frame"))
                    and f["x"] + f["width"] <= seam and f["height"] >= 24
                    for label in (node["AXDescription"], node["AXTitle"])
                    if label in ("Rail destination", "Popup destination")}

        self.wait(lambda: len(rail_rows()) == 2, "both web tabs visible in the rail")
        a, b = "Rail destination", "Popup destination"
        initial = rail_rows()
        def reversed_order():
            rows = rail_rows()
            return len(rows) == 2 and abs(rows[a][1] - initial[b][1]) <= 2 and abs(rows[b][1] - initial[a][1]) <= 2
        self.motion("tabs-drag-reorder", lambda: self.drag(initial[a], initial[b]), reversed_order)
        self.record("regular tab swap", before=initial, after=rail_rows())
        self.snapshot("selected-page-after-drag", "Popup destination")

    def test_resize(self):
        label = "Resize tab sidebar"
        origin = self.center(label)
        for name, offset in [("expand", 100), ("shrink", 0)]:
            start = self.center(label)
            end = (origin[0] + offset, origin[1])
            self.motion("rail-" + name, lambda: self.drag(start, end),
                        lambda: abs(self.center(label)[0] - end[0]) <= 2)
            self.record(name + " placement", start=start, expected=end, actual=self.center(label))
        window = self.probe("window_frame")
        start = self.center(label)
        limit = window["x"] + 360
        self.motion("rail-limit", lambda: self.drag(start, (limit + 70, start[1])),
                    lambda: abs(self.center(label)[0] - limit) <= 2)
        self.drag(self.center(label), origin)
        self.wait(lambda: abs(self.center(label)[0] - origin[0]) <= 2, "rail restored")
        self.snapshot("resize-page-retained", "Local browser check")

    def test_assistant_drag(self):
        label = "Resize assistant sidebar"
        self.key(14, "command")
        self.wait(lambda: self.count(label) == 1, "assistant handle visible")
        try:
            time.sleep(0.6)
            origin = self.center(label)
            for name, offset in [("expand", -50), ("restore", 0)]:
                start = self.center(label)
                end = (origin[0] + offset, origin[1])
                self.motion("assistant-drag-" + name, lambda: self.drag(start, end),
                            lambda: abs(self.center(label)[0] - end[0]) <= 2)
                self.record("assistant " + name, start=start, expected=end, actual=self.center(label))
        finally:
            self.key(14, "command")
        self.wait(lambda: self.count(label) == 0, "assistant closed after resize")
        self.snapshot("assistant-drag-page-retained", "Local browser check")

    def package(self):
        path = self.out.parent / "kestrel-audit-extension.zip"
        manifest = {
            "manifest_version": 3, "name": "__MSG_title__", "default_locale": "en", "version": "1.0.0",
            "optional_host_permissions": ["https://optional.example/*"],
            "permissions": ["storage", "scripting", "declarativeNetRequestWithHostAccess"],
            "host_permissions": ["http://127.0.0.1/*"],
            "background": {"service_worker": "worker.js"},
            "action": {"default_popup": "popup.html"},
            "commands": {"_execute_action": {"suggested_key": {"default": "Ctrl+Shift+K"}}},
            "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["content.js"]}],
        }
        if os.environ.get("KESTREL_SIGNED_IMPORT") == "true":
            manifest["permissions"].append("nativeMessaging")
        with zipfile.ZipFile(path, "w") as package:
            package.writestr("__MACOSX/Audit/._manifest.json", "Finder metadata")
            package.writestr(".DS_Store", "Finder metadata")
            package.writestr("Audit/_locales/en/messages.json", json.dumps({"title": {"message": "Kestrel Local Import Audit"}}))
            package.writestr("Audit/manifest.json", json.dumps(manifest))
            assets = Path(__file__).parent / "fixtures/action"
            package.write(assets / "popup.js", "Audit/popup.js")
            package.write(assets / "probe.js", "Audit/probe.js")
            package.writestr("Audit/popup.html", '<body style="width:220px;font:20px system-ui">Opening<script src="popup.js"></script>')
            package.writestr("Audit/worker.js", """
importScripts("probe.js");
const workerID = crypto.randomUUID();
chrome.runtime.onMessage.addListener((message, sender, reply) => {
    if (!sender.tab || sender.id !== chrome.runtime.id) return false;
    if (message === "wake") {
        chrome.storage.local.get("importAudit").then(saved => reply({
            workerID, persisted: saved.importAudit === true
        }));
        return true;
    }
    if (message !== "probe") return false;
    (async () => {
        if (chrome.runtime.getManifest().permissions.includes("nativeMessaging")) {
            const answer = await chrome.runtime.sendNativeMessage("org.kestrel.audit", {check:"kestrel-mv3"});
            if (answer?.ok !== "kestrel-mv3") throw Error("Unexpected companion response");
        }
        const tab = await chrome.tabs.get(sender.tab.id);
        const win = await chrome.windows.get(tab.windowId);
        if (win.id !== sender.tab.windowId) throw Error("window");
        const action = await actionProbe(tab, sender.url);
        await chrome.storage.local.set({importAudit:true});
        if (!(await chrome.storage.local.get("importAudit")).importAudit) throw Error("storage");
        const [result] = await chrome.scripting.executeScript({
            target: {tabId: tab.id}, func: () => location.origin
        });
        if (result.result !== new URL(sender.url).origin) throw Error("scripting");
        await chrome.declarativeNetRequest.updateSessionRules({
            removeRuleIds: [1],
            addRules: [{id:1, action:{type:"block"}, condition:{
                urlFilter:"|" + result.result + "/audit-blocked|", resourceTypes:["xmlhttprequest"]
            }}]
        });
        if (new URL(sender.url).pathname.startsWith("/version-")) {
            action.version = chrome.runtime.getManifest().version;
            action.addedHost = await chrome.permissions.contains({origins:["http://localhost/*"]});
            action.check = new URL(sender.url).pathname;
        }
        return action;
    })().then(reply, error => reply(error.message));
    return true;
});
""")
            package.writestr("Audit/content.js", """
(async () => {
    document.documentElement.dataset.auditInjected = "true";
    const marker = document.createElement('h2');
    try {
        const result = await chrome.runtime.sendMessage("probe");
        if (!result?.badge) throw Error(result);
        const report = (kind, data = {}) => fetch("/action", {
            method:"POST", body:JSON.stringify({...result,kind,...data})
        });
        chrome.runtime.onMessage.addListener((message, sender, reply) => {
            if (sender.id !== chrome.runtime.id || message.popup !== result.badge) return false;
            const {tabId, windowId, live, events} = message;
            if (tabId !== result.tabId || windowId !== result.windowId) return false;
            marker.textContent = marker.textContent.split(" · ")[0] + " · Selected " + result.badge;
            chrome.runtime.sendMessage("wake").then(worker =>
                report("popup", {tabId, windowId, live, events, worker})
            ).then(() => reply(result.badge));
            return true;
        });
        await report("ready");
        await fetch("/audit-control", {cache:"no-store"});
        const blocked = await fetch("/audit-blocked", {cache:"no-store"}).then(()=>false, ()=>true);
        if (!blocked) throw Error("rule inactive");
        marker.textContent = location.pathname === '/popup' ? 'Popup active' :
            location.pathname === '/preview' ? 'Preview active' : 'Origin active';
    } catch (error) { marker.textContent = "Probe failed " + error.message; }
    document.querySelector('main')?.append(marker);
})();
""")
        return path

    def choose_package(self, path, browser=False):
        self.click("Choose file…" if browser else "Import WebExtension…")
        self.wait(lambda: self.count("Open") == 1, "native package picker opened")
        self.key(5, "command,shift")
        self.wait(lambda: self.probe("focused_text")["count"] > 0, "Go to Folder field focused")
        self.probe("native-key", str(path))
        self.key(36)
        self.wait(lambda: self.enabled("Open"), "fixture file selected")
        self.click("Open")
        action = "Import selected" if browser else "Approve Import"
        self.wait(lambda: self.count(action) == 1, "permission review opened")

    def test_transfer(self):
        path = self.out.parent / "review.json"
        contents = json.dumps({"kestrelLinks": 1, "bookmarks": [{"url": "https://example.org/forest"}] * 2,
                               "pins": [{"url": "https://example.org/trees"}]})
        path.write_text(contents)
        self.key(43, "command")
        self.wait(lambda: self.has_text("Kestrel Settings", "General"), "Settings open")
        if not self.has_text("Choose file"):
            self.probe("scroll-article")
        self.wait(lambda: self.has_text("Choose file"), "file review visible")
        self.choose_package(path, True)
        self.snapshot("migration-preview", "Review import", "duplicates")
        if self.enabled("Import selected"):
            raise RuntimeError("Selection already enabled")
        self.click("Cancel")
        self.wait(lambda: self.count("Import selected") == 0, "review cancelled")
        self.choose_package(path, True)
        self.click("Bookmarks · 1 new · 1 duplicate")
        self.click("Pins · 1 new · 0 duplicates")
        self.wait(lambda: self.enabled("Import selected"), "selected import enabled")
        self.click("Import selected")
        self.wait(lambda: self.count("Undo last import") == 1, "receipt available")
        self.probe("click", "Undo last import")
        self.wait(lambda: self.count("Undo last import") == 0, "receipt cleared")
        if path.read_text() != contents:
            raise RuntimeError("Source changed")
        self.key(13, "command")

    def test_denial(self):
        run("open", "-a", str(self.app), self.url + "denied")
        def check():
            if self.has_text("video denied", "audio denied"):
                return True
            index = len(list(self.out.glob("prompt-*.png")))
            pending = self.out / "possible-prompt.png"
            if self.probe("deny-test-device", str(pending))["dismissed"]:
                pending.rename(self.out / f"prompt-{index}.png")
                self.record("Chose Don't Allow for device access")
            return False
        self.wait(check, "both devices denied", timeout=35)
        self.snapshot("device-denial")

    def test_recovery(self):
        Fixture.offline = True
        run("open", "-a", str(self.app), self.url + "recovery")
        self.wait(lambda: self.has_text("Try Again", "page could not be loaded"), "failed navigation recovery visible", timeout=22)
        capture = self.snapshot("offline-retry")
        Fixture.offline = False
        self.probe("pointer-retry", "Try Again", str(capture))
        self.wait(lambda: self.has_text("Server recovered") and not self.has_text("Try Again"),
                  "same URL succeeded after retry")
        self.snapshot("recovered")

    def test_disabled(self):
        self.key(43, "command")
        self.wait(lambda: self.has_text("Kestrel Settings", "Extensions"), "open settings after relaunch")
        if not self.has_text("Allow WebExtension imports"):
            image = self.snapshot("extensions-reopen")
            self.probe("pointer-settings-category", "Extensions", str(image))
        self.wait(lambda: self.count("Disable") == 1, "disable available")
        self.probe("click", "Disable")
        self.wait(lambda: self.count("Enable") == 1, "disabled in settings")
        self.probe("scroll-article")
        self.snapshot("disabled-extension")
        self.quit()
        self.launch()
        self.open_fixture()
        self.wait(lambda: self.count("Pinned tab: YouTube") and self.count("Pinned tab: Gmail"),
                  "pinned tiles returned after full restart")
        time.sleep(2)
        self.snapshot("disabled-after-restart", "Local browser check")
        if self.has_text("Origin active"):
            raise RuntimeError("Disabled content script was still active after restart")

        if os.environ.get("KESTREL_SIGNED_IMPORT") == "true":
            if self.count(self.toolbar_label):
                raise RuntimeError("Disabled action remained pinned on restart")
            self.test_uninstall()

    def test_uninstall(self):
        self.probe("menu_select", "Extensions|Extension Settings and Imports…")
        self.wait(lambda: self.count("Enable") == 1 and self.count("Remove") == 1,
                  "only disabled fixture available for removal")
        self.probe("click", "Remove")
        self.wait(lambda: self.count("Remove") == 0 and self.count("Enable") == 0, "removed import")
        self.snapshot("removed-extension")
        self.quit()
        Fixture.actions.clear()
        self.launch()
        run("open", "-a", str(self.app), self.url + "isolation")
        self.wait(lambda: self.has_text("Window isolation", "No fixture injected"),
                  "no injection after uninstall")
        self.probe("fixture-click")
        self.key(40, "command,shift")
        time.sleep(2)
        self.snapshot("removed-restart", "Window isolation", "No fixture injected")
        menu = self.probe("menu_open_path", "Extensions")
        self.probe("menu_cancel")
        if any(row["title"] == "Kestrel Local Import Audit" for row in menu["rows"]) or Fixture.actions:
            raise RuntimeError("Uninstalled action still listed or active")
        self.check_installed_versions([])
        self.record("MV3 uninstall passed", callbacks=len(Fixture.actions), listed=False)

    def check_installed_versions(self, expected):
        root = Path.home() / "Library/Application Support/Kestrel/ChromiumExtensions"
        versions = []
        for path in root.glob("*/manifest.json"):
            manifest = json.loads(path.read_text())
            if manifest.get("name") == "__MSG_title__" and (path.parent / "probe.js").is_file():
                versions.append(manifest["version"])
        self.record("Managed signed fixture versions", versions=sorted(versions))
        if sorted(versions) != expected:
            raise RuntimeError("Unexpected installed fixture versions")

    def test_import(self):
        path = self.package()
        signed = os.environ.get("KESTREL_SIGNED_IMPORT") == "true"
        if signed:
            expected = run("python3", str(Path(__file__).with_name("sign-audit-extension.py")), str(path))
            path = path.with_suffix(".crx")
            self.record("Disposable signed fixture", expected_id=expected)
            if os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
                raise RuntimeError("Native messaging audit requires a disposable hosted runner")
            directory = Path.home() / "Library/Application Support/com.shayprasad.Kestrel/CefSwift/NativeMessagingHosts"
            directory.mkdir(parents=True, exist_ok=True)
            companion = self.out.parent / "native-message-fixture"
            companion.write_bytes(Path(__file__).with_name("native-message-fixture.py").read_bytes())
            companion.chmod(0o700)
            with (directory / "org.kestrel.audit.json").open("x") as registration:
                json.dump({"name":"org.kestrel.audit", "type":"stdio", "path":str(companion.resolve()),
                           "description":"Kestrel test only", "allowed_origins":[f"chrome-extension://{expected}/"]},
                          registration)
        self.probe("menu_select", "Extensions|Extension Settings and Imports…")
        self.wait(lambda: self.has_text("Allow WebExtension imports"), "Extensions settings opened")
        self.snapshot("import-entry", "Import WebExtension")
        if self.enabled("Import WebExtension…"):
            raise RuntimeError("Import was enabled before the user opted in")
        self.click("Allow WebExtension imports")
        self.wait(lambda: self.enabled("Import WebExtension…"), "user enabled local imports")
        self.choose_package(path)
        if signed:
            self.snapshot("signed-review", "Signed extension ID", "CRX3")
        self.snapshot("import-review", "Kestrel Local Import Audit", "storage", "optional.example")
        if self.enabled("Approve Import"):
            raise RuntimeError("Import approval was enabled without required permissions")
        self.click("Cancel")
        self.wait(lambda: self.count("Approve Import") == 0, "cancelling closes the permission review")
        self.snapshot("import-cancel", "Discarded Kestrel Local Import Audit")
        self.choose_package(path)
        self.approve_package(signed)
        self.quit()
        self.launch()
        self.open_fixture()
        self.wait(lambda: self.count("Pinned tab: YouTube") and self.count("Pinned tab: Gmail"),
                  "pinned tiles returned after full restart")
        self.wait(lambda: self.has_text("Origin active"), "imported extension used its storage permission and ran after restart")
        if not Fixture.control_requests or Fixture.blocked_requests:
            raise RuntimeError("Expected the control request alone to reach the fixture")
        self.record("MV3 worker, messaging, tab, window, storage, scripting and network filtering passed")
        if signed:
            self.record("Signed MV3 worker reached its origin-restricted native companion")
        self.snapshot("import-active", "Origin active")
        if os.environ.get("KESTREL_MIGRATION_ONLY") == "true":
            self.test_action_tabs(expected if signed else None)

            if signed:
                self.test_signed_update(path.with_suffix(".update.crx"), expected)

    def approve_package(self, signed, update=False):
        self.probe("scroll-article")
        self.click("declarativeNetRequestWithHostAccess")
        if signed:
            self.click("nativeMessaging")
        self.click("scripting")
        self.click("storage")
        if self.enabled("Approve Import"):
            raise RuntimeError("Import approval became enabled without the required site access")
        self.click("http://127.0.0.1/*")
        if update:
            if self.enabled("Approve Import"):
                raise RuntimeError("Update did not require the additional host")
            self.click("http://localhost/*")
        self.wait(lambda: self.enabled("Approve Import"), "individual permission and site selection enabled approval")
        self.snapshot("update-ready" if update else "import-ready", "Approve Import")
        self.click("Approve Import")
        self.wait(lambda: self.has_text("Approved Kestrel Local Import Audit", "Restart Kestrel"), "approval and restart requirement visible")
        self.snapshot("update-approved" if update else "import-approved", "Approved Kestrel Local Import Audit", "Restart Kestrel")

    def test_signed_update(self, path, expected):
        for approve in (False, True):
            stage = "approved" if approve else "cancelled"
            self.probe("menu_select", "Extensions|Extension Settings and Imports…")
            self.wait(lambda: self.enabled("Import WebExtension…"), "imports available for update")
            self.choose_package(path)
            self.wait(lambda: self.has_text("Replaces version", "Added", "localhost"), "permission delta visible")
            self.snapshot("review-" + stage)
            if approve:
                self.approve_package(True, update=True)
            else:
                self.click("Cancel")
                self.wait(lambda: self.count("Approve Import") == 0, "update cancelled")
            self.check_installed_versions(["1.0.0", "2.0.0"] if approve else ["1.0.0"])
            self.quit()
            self.launch()
            check = "/version-" + stage
            run("open", "-a", str(self.app), self.url.rstrip("/") + check)
            self.wait(lambda: self.has_text("Origin active"), "extension active after update " + stage)
            self.check_installed_versions(["2.0.0"] if approve else ["1.0.0"])
            reports = [row for row in Fixture.actions if row.get("check") == check]
            self.record("MV3 update observed", stage=stage, reports=reports)
            if (len(reports) != 1 or reports[0]["id"] != expected or not reports[0]["previous"]
                    or reports[0]["version"] != ("2.0.0" if approve else "1.0.0")
                    or reports[0]["addedHost"] is not approve):
                raise RuntimeError("Unexpected identity, state or host access after update " + stage)
        self.wait(lambda: self.count(self.toolbar_label) == 1, "pinned action persisted across update")
        self.record("MV3 signed update passed")

    def test_action_isolation(self, extension_id, popup):
        address = self.url + "isolation"
        start = len(Fixture.actions)
        self.probe("menu_click_path", "File|New Private Window")
        time.sleep(1)
        self.probe("native-key", address)
        self.key(36)
        self.wait(lambda: self.has_text("Window isolation", "No fixture injected"),
                  "private document loaded without content script")
        self.probe("fixture-click")
        self.key(40, "command,shift")
        time.sleep(2)
        self.snapshot("action-private", "Window isolation", "No fixture injected")
        if Fixture.actions[start:]:
            raise RuntimeError("Extension responded while the private window was active")
        self.key(13, "command")
        self.wait(lambda: self.has_text("Local browser check", "Origin active"), "ordinary page restored")
        run("open", "-a", str(self.app), address)
        self.wait(lambda: self.has_text("Window isolation", "Origin active"), "ordinary injection control")
        reports = Fixture.actions[start:]
        if len(reports) != 1 or reports[0]["id"] != extension_id or reports[0]["kind"] != "ready":
            raise RuntimeError("Expected the same extension only in the ordinary window")
        popup(reports[0], stage="ordinary-control")
        self.record("MV3 private and ordinary isolation passed")
        return reports[0]

    def test_signed_profiles(self, extension_id, popup):
        address = self.url + "isolation"
        self.quit()
        Fixture.actions.clear()
        profile = uuid.uuid4()
        self.launch(profile)
        try:
            run("open", "-a", str(self.app), address)
            self.wait(lambda: self.has_text("Window isolation", "No fixture injected"),
                      "second profile loaded the same page without injection")
            root = Path.home() / "Library/Application Support/com.shayprasad.Kestrel/Profiles"
            self.wait(lambda: (root / str(profile).upper() / "CefSwift/Default").is_dir(),
                      "independent Chromium profile created")
            self.probe("fixture-click")
            self.key(40, "command,shift")
            time.sleep(2)
            self.snapshot("action-secondary", "Window isolation", "No fixture injected")
            menu = self.probe("menu_open_path", "Extensions")
            self.probe("menu_cancel")
            if any(row["title"] == "Kestrel Local Import Audit" for row in menu["rows"]):
                raise RuntimeError("Personal extension listed in the secondary profile")
            if Fixture.actions:
                raise RuntimeError("Personal extension responded in the secondary profile")
        finally:
            self.quit()
            self.launch()
        self.open_fixture()
        self.wait(lambda: self.has_text("Origin active"), "personal worker restored")
        start = len(Fixture.actions)
        run("open", "-a", str(self.app), address)
        self.wait(lambda: self.has_text("Window isolation", "Origin active"), "personal profile control")
        reports = Fixture.actions[start:]
        if (len(reports) != 1 or reports[0]["kind"] != "ready" or
                reports[0]["id"] != extension_id or not reports[0]["previous"]):
            raise RuntimeError("Personal extension or its saved state changed across profiles")
        popup(reports[0], stage="personal-return")
        self.record("MV3 signed profile isolation passed")

    toolbar_label = "Open Kestrel Local Import Audit toolbar extension"

    def pin_audit_action(self, stage="badge-list"):
        self.probe("menu_select", "Extensions|Show Extensions")
        time.sleep(1)
        self.snapshot(stage)
        self.wait(lambda: self.count("Pin Kestrel Local Import Audit") == 1, "native pin available")
        self.click("Pin Kestrel Local Import Audit")
        time.sleep(1)
        self.key(53)
        self.wait(lambda: self.count(self.toolbar_label) == 1, "pinned toolbar shortcut visible")

    def unpin_audit_action(self):
        self.probe("menu_select", "Extensions|Show Extensions")
        label = "Unpin Kestrel Local Import Audit"
        self.wait(lambda: self.count(label) == 1, "native unpin available")
        self.click(label)
        time.sleep(1)
        self.key(53)
        self.wait(lambda: self.count(self.toolbar_label) == 0, "unpinned action left toolbar")
        self.snapshot("unpinned-toolbar")

    def placement_fullscreen(self, enabled):
        self.probe("set-document-fullscreen" if enabled else "exit-document-fullscreen",
                   "on" if enabled else "off")
        time.sleep(2)
        def settled():
            state = self.probe("document-fullscreen-state")
            return state["full"] == enabled and state["coversDisplay"] == enabled
        self.wait(settled, "placement window settled")
        self.record("placement window", **self.probe("document-fullscreen-state"))

    def capture_badge(self, stage, page):
        # The worker's API result cannot by itself prove the toolbar rendered it.
        time.sleep(1)
        layout = [row for row in self.probe("layout") if row.get("onscreen") and row.get("insideMainWindow")]
        rows = [row for row in layout if self.toolbar_label in (row["AXTitle"], row["AXDescription"])]
        assistants = [row for row in layout if {"Show assistant sidebar", "Hide assistant sidebar"}
                      .intersection((row["AXTitle"], row["AXDescription"]))]
        path = self.snapshot("badge-" + stage)
        if len(rows) != 1:
            raise RuntimeError("Expected one visible pinned action at " + stage)
        if len(assistants) != 1:
            raise RuntimeError(f"Expected one Assistant button, found {len(assistants)}")
        assistant = assistants[0]["frame"]
        gap = verify_toolbar_position(rows[0]["frame"], assistant)
        self.record("MV3 toolbar placement", stage=stage, assistant=assistant, gap=gap)
        frame = rows[0]["frame"]
        pixels = self.probe("action-pixels", str(path), *(str(frame[k]) for k in ("x", "y", "width", "height")))
        self.record("MV3 artwork", stage=stage, pixels=pixels)
        verify_action_pixels(page["badge"], pixels)
        value = rows[0]["AXValue"]
        self.record("MV3 toolbar badge", stage=stage, expected=page["badge"], tab=page["tabId"],
                    value=value, frame=rows[0]["frame"])
        if value and value != page["badge"]:
            raise RuntimeError("Toolbar exposed a stale badge at " + stage)

    def test_remapped_action(self, popup, ready):
        # Exercise Chromium's own editor on the signed fixture. Never write
        # Chromium preference files or assume the manifest suggestion is active.
        self.quit()
        Fixture.actions.clear()
        self.launch(accessibility=True)
        self.probe("menu_select", "Extensions|Extension Keyboard Shortcuts…")
        self.wait(lambda: self.has_text("Kestrel Local Import Audit"), "shortcut editor opened")
        self.snapshot("shortcut-before")
        self.click("Edit shortcut Activate the extension for Kestrel Local Import Audit")
        time.sleep(0.5)
        self.key(38, "command,shift")  # J
        time.sleep(1)
        self.snapshot("shortcut-after")
        for stage in ("live", "restarted"):
            if stage == "restarted":
                self.quit()
                Fixture.actions.clear()
                self.launch()
            self.open_fixture()
            self.wait(lambda: ready("A"), "remap target ready")
            if ready("A").get("shortcut") != "⇧⌘J":
                raise RuntimeError("Chromium did not report the new shortcut: " + str(ready("A")))
            self.key(37, "command,control")
            self.wait(lambda: self.probe("focused", "Address bar")["focused"], "remap field focused")
            start = len(Fixture.actions)
            self.key(40, "command,shift")
            time.sleep(1)
            if len(Fixture.actions) != start or not self.probe("focused", "Address bar")["focused"]:
                raise RuntimeError("Old shortcut still active after remap: " + stage)
            popup(ready("A"), shortcut=True, keycode=38, stage="remap-" + stage)
            run("open", "-a", str(self.app), self.url + "second")
            self.wait(lambda: ready("B"), "remapped editor target ready")
            self.probe("fixture-click")
            self.key(40)
            start = len(Fixture.actions)
            self.key(40, "command,shift")
            time.sleep(1)
            if len(Fixture.actions) != start:
                raise RuntimeError("Old shortcut still active in the page editor")
            popup(ready("B"), shortcut=True, keycode=38, stage="remap-editor-" + stage)
            self.key(40)
            self.wait(lambda: self.has_text("Typing preserved"), "remapped editor retained input")
            self.record("MV3 custom shortcut passed", stage=stage)

    def test_action_tabs(self, expected):
        def ready(badge):
            return next((row for row in reversed(Fixture.actions)
                         if row["kind"] == "ready" and row["badge"] == badge), None)

        retired = {}
        workers = {}

        def retire(page):
            retired[page["tabId"]] = page["windowId"]

        def popup(page, shortcut=False, stage="action", toolbar=False, unpinned=False, keycode=40):
            start = len(Fixture.actions)
            if toolbar:
                self.click(self.toolbar_label)
            elif shortcut:
                self.key(keycode, "command,shift")
            else:
                # A worker can start before the installed catalogue refreshes.
                # Retry only the pre-click lookup, never a dispatched action.
                for attempt in range(5):
                    try:
                        self.probe("menu_select", "Extensions|Kestrel Local Import Audit")
                        break
                    except subprocess.CalledProcessError as error:
                        if attempt == 4 or "Cannot select menu item:" not in (error.stderr or ""):
                            raise
                        self.key(53)
                        time.sleep(1)
            self.wait(lambda: len(Fixture.actions) > start, "popup contacted page " + page["badge"], timeout=6)
            # Wait through a catalogue refresh while the native menu popup is visible.
            time.sleep(2.5 if unpinned else 0.5)
            if unpinned:
                self.snapshot("menu-" + stage)
                if self.count(self.toolbar_label):
                    raise RuntimeError("Menu popup repinned a hidden toolbar action")
            observed = [row.copy() for row in Fixture.actions[start:]]
            worker = observed[0].pop("worker", None) if observed else None
            try:
                current, live, events = verify_popup(page, observed, retired)
            except RuntimeError:
                self.record("MV3 popup mismatch", stage=stage, expected=page, observed=observed)
                raise
            if not worker or not worker.get("workerID") or worker.get("persisted") is not True:
                raise RuntimeError("Popup failed to wake a worker with saved extension settings")
            workers[stage] = worker["workerID"]
            self.record("MV3 popup target", stage=stage, active=current, live=live, events=events,
                        worker=worker)
            self.snapshot(f"popup-{page['badge']}-{start}", "Active page " + page["badge"])
            self.key(53)
            return events

        first = ready("A")
        if not first or (expected and first["id"] != expected):
            raise RuntimeError("Missing worker identity or wrong signed ID")
        if expected:
            self.pin_audit_action()
            self.capture_badge("first", first)
        run("open", "-a", str(self.app), self.url + "second")
        self.wait(lambda: ready("B"), "per-tab action badge B")
        second = ready("B")
        if second["tabId"] == first["tabId"] or first["id"] != second["id"]:
            raise RuntimeError("Native extension tab identities collided")
        self.record("MV3 badge readback and icon updates", first=first, second=second)
        if expected:
            self.capture_badge("second", second)
        popup(second, toolbar=bool(expected), stage="pinned-click" if expected else "action")
        self.probe("fixture-click")
        self.key(40)
        errors = []
        try:
            popup(second, shortcut=True)
        except RuntimeError as error:
            self.snapshot("editable-shortcut-failure")
            errors.append("editable shortcut: " + str(error))
        self.key(40)
        if not self.has_text("Typing preserved"):
            errors.append("missing editor text after action")
        self.key(123, "command,control,option")
        self.wait(lambda: self.url in self.probe("fields", "Address bar"), "original action tab")
        if expected:
            self.capture_badge("return", first)
            try:
                self.placement_fullscreen(True)
                self.capture_badge("fullscreen", first)
            finally:
                self.placement_fullscreen(False)
            self.unpin_audit_action()
        popup(first, unpinned=bool(expected), stage="after-unpin" if expected else "action")
        self.key(37, "command,control")
        self.wait(lambda: self.probe("focused", "Address bar")["focused"], "editing before action")
        try:
            popup(first, shortcut=True)
        except RuntimeError as error:
            self.snapshot("address-shortcut-failure")
            self.record("Address shortcut failed", detail=str(error))
            errors.append("address shortcut: " + str(error))
        self.quit()
        Fixture.actions.clear()
        self.launch()
        self.open_fixture()
        self.wait(lambda: ready("A"), "worker restored")
        if not ready("A")["previous"] or ready("A")["id"] != first["id"]:
            raise RuntimeError("Lost worker storage or extension identity across restart")
        self.record("MV3 action and worker persistence passed")
        self.wait(lambda: self.has_text("Origin active"), "restored content script")
        original = ready("A")
        if expected:
            if self.count(self.toolbar_label):
                raise RuntimeError("Restart repinned the toolbar action")
            self.wait(lambda: self.count("Show assistant sidebar") == 1, "document toolbar ready")
            try:
                menu = self.probe("menu_open_path", "Extensions")
                self.snapshot("unpinned-menu-bar")
                entries = [row for row in menu["rows"] if row["title"] == "Kestrel Local Import Audit"]
                if len(entries) != 1 or not entries[0]["enabled"]:
                    raise RuntimeError("Missing or duplicate unpinned menu action")
            finally:
                self.probe("menu_cancel")
            popup(original, stage="unpinned-restart", unpinned=True)
            self.record("MV3 unpinned menu persistence passed")
            # Keep the original disable-after-pin check meaningful.
            self.pin_audit_action(stage="repin-list")
            self.capture_badge("repinned", original)
        self.key(45, "command")
        time.sleep(1)
        run("open", "-a", str(self.app), self.url)
        self.wait(lambda: ready("A")["tabId"] != original["tabId"], "second window at same URL")
        other = ready("A")
        if other["windowId"] == original["windowId"]:
            raise RuntimeError("Second document reused the first native window identity")
        popup(other, stage="before-move")
        for number in (1, 2):
            menu = "Tabs|Move Tab to Window"
            if not self.probe("menu_click_path", f"{menu}|Window {number}")["clicked"]:
                raise RuntimeError("Move destination disabled")
            # Both documents display the same URL. Only the other window can
            # be offered as a destination by the newly active Kestrel window.
            try:
                choices = self.probe("menu_open_path", menu)["rows"]
                if [row["title"] for row in choices if row["enabled"]] != [f"Window {3-number}"]:
                    raise RuntimeError("The receiving window did not become active")
            finally:
                self.probe("menu_cancel")
            self.wait(lambda: self.url in self.probe("fields", "Address bar"), "transferred page")
            popup(other, stage=f"moved-to-{number}")
        self.probe("close-document")
        retire(other)
        self.wait(lambda: self.url in self.probe("fields", "Address bar"), "initial window restored")
        popup(original, stage="window-closed")
        self.record("MV3 same-URL windows passed", original=original, other=other)

        start = len(Fixture.actions)
        self.probe("menu_select", "File|Reopen Closed Window")
        self.wait(lambda: len(Fixture.actions) > start, "reopened document content script")
        self.wait(lambda: self.has_text("Origin active"), "reopened document rendered")
        restored = Fixture.actions[start:]
        if (len(restored) != 1 or restored[0]["kind"] != "ready" or restored[0]["id"] != first["id"]
                or restored[0]["tabId"] in (other["tabId"], original["tabId"])
                or restored[0]["windowId"] in (other["windowId"], original["windowId"])):
            raise RuntimeError("Reopening reused a stale target or replayed a popup")
        popup(restored[0], stage="reopened")
        self.probe("close-document")
        retire(restored[0])
        self.wait(lambda: self.url in self.probe("fields", "Address bar"), "source after second close")
        popup(original, stage="reopened-closed")
        self.record("MV3 window reopen passed")

        def created(badge, since):
            rows = [r for r in Fixture.actions[since:] if r["kind"] == "ready" and r["badge"] == badge]
            if len(rows) != 1 or rows[0]["tabId"] in retired or rows[0]["id"] != first["id"]:
                raise RuntimeError(f"Expected one fresh {badge} document")
            return rows[0]

        start = len(Fixture.actions)

        def split(stage):
            pane = created("S", start)
            popup(pane, stage=stage)
            if stage == "split-open":
                self.probe("menu_select", "Tabs|Focus Next Pane")
                popup(original, stage="split-source")
                self.probe("menu_select", "Tabs|Focus Next Pane")
                popup(pane, stage="split-return")

        self.test_split(split)
        retire(created("S", start))
        popup(original, stage="split-closed")

        start = len(Fixture.actions)

        def preview(stage):
            nonlocal start
            if stage == "preview-dismiss":
                retire(created("P", start))
                start = len(Fixture.actions)
            elif stage in ("preview-focused", "preview-full"):
                popup(created("P", start), shortcut=stage == "preview-focused", stage=stage)

        self.test_preview(preview)
        retire(created("P", start))
        events = popup(ready("A"), stage="promoted-closed")
        verify_lifecycles(retired, events)
        self.record("MV3 split, preview, move and close passed", closed=retired)
        control = self.test_action_isolation(first["id"], popup)
        if expected:
            # No heartbeat, DevTools connection or extension polling during idle.
            self.record("MV3 idle started")
            time.sleep(45)
            popup(control, stage="after-idle")
            verify_worker_wake(workers["ordinary-control"], workers["after-idle"])
            self.record("MV3 idle worker restart passed")
            # Chrome IDs are scoped to one running browser.
            retired.clear()
            self.test_signed_profiles(expected, popup)
            self.test_remapped_action(popup, ready)
        if errors:
            raise RuntimeError("; ".join(errors))
        self.record("MV3 editor and address shortcuts passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("helper", type=Path)
    parser.add_argument("recorder", type=Path)
    parser.add_argument("ocr", type=Path)
    args = parser.parse_args()
    if os.environ.get("CI") != "true":
        parser.error("Run this on a disposable CI desktop")
    args.out.mkdir(parents=True, exist_ok=True)
    from loopback_fixture import LoopbackServer
    with LoopbackServer(("127.0.0.1", 0), Fixture) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        audit = Audit(args.app, args.out, args.helper, args.recorder, args.ocr,
                      f"http://127.0.0.1:{server.server_port}/")
        failures = []
        audit.launch()
        checks = [("motion", audit.test_motion), ("pins", audit.test_pins),
                                ("resize", audit.test_resize), ("assistant-drag", audit.test_assistant_drag),
                                ("search", audit.test_search), ("google", audit.inspect_results),
                                ("migration", audit.test_transfer), ("local-import", audit.test_import), ("split", audit.test_split),
                                ("site-scope", audit.test_site_scope), ("wiki", audit.test_live_pages), ("mdn", audit.test_documentation),
                                ("preview", audit.test_preview), ("dashboard-preview", audit.test_dashboard_preview),
                                ("recovery", audit.test_recovery), ("denial", audit.test_denial)]
        if os.environ.get("KESTREL_MIGRATION_ONLY") == "true":
            audit.open_fixture()
            checks = [("migration", audit.test_transfer), ("local-import", audit.test_import),
                      ("disabled", audit.test_disabled), ("recovery", audit.test_recovery), ("denial", audit.test_denial)]
        if os.environ.get("KESTREL_LAPTOP") == "true":
            checks = [("laptop", audit.test_laptop)]
        for name, operation in checks:
            try:
                operation()
            except (subprocess.SubprocessError, RuntimeError, ValueError) as error:
                detail = getattr(error, "stderr", "") or str(error)
                failures.append({"phase": name, "error": detail})
                if name == "migration":
                    if audit.process_id() == audit.pid:
                        audit.snapshot("migration-failure")
                        (args.out / "migration-ax.json").write_text(json.dumps(audit.probe("dump"), indent=2))
                        audit.key(53)
                        audit.quit()
                        audit.launch()
                        audit.open_fixture()
                        continue
                audit.record(name + " failed", error=detail)
                audit.snapshot(name + "-failure")
                (args.out / (name + "-ax.json")).write_text(json.dumps(audit.probe("dump"), indent=2))
        if audit.process_id() == audit.pid:
            audit.quit()
        (args.out / "result.json").write_text(json.dumps({"passed": not failures, "failures": failures}, indent=2))
        return bool(failures)


if __name__ == "__main__":
    raise SystemExit(main())
