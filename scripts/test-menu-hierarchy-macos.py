#!/usr/bin/env python3
"""Recursively inspect and activate native browser menus on a disposable Mac."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import time
import uuid


def run(argv, timeout=30, input_text=None):
    completed = subprocess.run(argv, check=False, capture_output=True, text=True,
                               timeout=timeout, input=input_text)
    if completed.returncode:
        detail = completed.stderr.strip() or completed.stdout.strip() or "no command output"
        raise RuntimeError(f"command exited {completed.returncode}: {detail}")
    return completed.stdout.strip()


def check_private_marker(bundle, marker):
    """Scan only the disposable runner's Kestrel files after shutdown."""
    import mmap
    if os.getenv("RUNNER_ENVIRONMENT") != "github-hosted" or bundle != "com.shayprasad.Kestrel":
        raise RuntimeError("Expected the disposable hosted Kestrel app")
    library = Path.home() / "Library"
    roots = (library / "Application Support" / bundle, library / "Caches" / bundle,
             library / "Saved Application State" / (bundle + ".savedState"),
             library / "Logs" / bundle, library / "Logs/Kestrel_debug.log",
             library / "Preferences" / (bundle + ".plist"))
    needles = [marker.encode(codec) for codec in ("utf8", "utf-16le", "utf-16be")]
    count = 0
    for root in roots:
        if root.is_symlink():
            continue
        for path in (root.rglob("*") if root.is_dir() else [root]):
            if marker in path.name:
                raise RuntimeError("Private marker found in a Kestrel filename")
            if path.is_symlink() or not path.is_file() or not path.stat().st_size:
                continue
            with path.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
                if any(data.find(needle) >= 0 for needle in needles):
                    raise RuntimeError("Private marker found in a Kestrel file")
            count += 1
    if not count:
        raise RuntimeError("Missing disposable profile files")
    return count


def capture_screenshot(path, quality=72):
    """Keep a readable native capture without inflating the CI artifact."""
    image = Path(path).with_suffix(".jpg")
    temporary = image.with_name(image.stem + ".compressed.jpg")
    command = ["screencapture", "-x", "-t", "jpg"]
    display_file = os.environ.get("KESTREL_SCREENSHOT_DISPLAY_FILE")
    if display_file and Path(display_file).is_file():
        index = Path(display_file).read_text().strip()
        if index:
            command.append(f"-D{index}")
    run([*command, str(image)])
    expected = os.environ.get("KESTREL_SCREENSHOT_MIN_SIZE")
    if expected:
        minimum_width, minimum_height = (int(part) for part in expected.split("x"))
        probe = run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(image)])
        width = int(re.search(r"pixelWidth: (\d+)", probe).group(1))
        height = int(re.search(r"pixelHeight: (\d+)", probe).group(1))
        if width < minimum_width or height < minimum_height:
            raise RuntimeError(
                f"screenshot {image.name} is {width}x{height}, below {minimum_width}x{minimum_height}")
    run(["sips", "-s", "formatOptions", str(quality), str(image), "--out", str(temporary)])
    os.replace(temporary, image)
    return image


def record(out, events, action, **data):
    row = {"action": action, "time": round(time.time(), 3), **data}
    events.append(row)
    (out / "events.json").write_text(json.dumps(events, indent=2, ensure_ascii=False))
    print(json.dumps(row, ensure_ascii=False), flush=True)


def seed_kestrel(app, out, shelf_base=None, *, shelf_count=12):
    bundle_id = run(["/usr/libexec/PlistBuddy", "-c", "Print :CFBundleIdentifier",
                     str(app / "Contents/Info.plist")])
    reference_offset = 978307200
    now = time.time() - reference_offset
    conversations = []
    for index in range(12):
        conversations.append({
            "id": str(uuid.uuid4()),
            "title": f"Synthetic menu conversation {index + 1:02d}",
            "messages": [{"id": str(uuid.uuid4()), "role": "user", "text": f"Disposable menu entry {index + 1}."}],
            "sourceGroups": [],
            "updatedAt": now - index,
        })
    conversations[0]["title"] = "Recent synthetic conversation title intentionally long enough to verify menu ellipsis and clipping"
    settings = {
        "menuBarVisible": True,
        "allowsUnpackedImports": False,
        "toolbarActionsVisible": True,
        "sidebarActionsVisible": True,
        "sidebarActionIDs": None,
    }
    missing = str(out / "MissingPackage")
    missing_import = {
        "kestrel.chromium.approved-extension-paths.v1": [missing],
        "kestrel.extensions.approvedNames.v1": {missing: "Meadow Tools"},
        "kestrel.browser.bookmarks.v1": json.dumps([{
            "id": str(uuid.uuid4()), "title": "Mountain trails", "urlString": "https://example.org/trails",
            "tags": ["Maps", "Hiking"],
        }]).encode(),
    } if os.getenv("KESTREL_PANELS_ONLY") == "true" else {}
    if shelf_base:
        missing_import["kestrel.browser.bookmarks.v1"] = json.dumps([
            {"id": str(uuid.uuid4()), "title": f"Overflow Bookmark {i:03d}",
             "urlString": f"{shelf_base}/bookmark/{i}"} for i in range(1, shelf_count + 1)
        ]).encode()
    fixture = out / "synthetic-menu-preferences.plist"
    fixture.write_bytes(plistlib.dumps({
        "kestrel.assistant.conversations.v1": json.dumps(conversations, ensure_ascii=False).encode(),
        "kestrel.extensions.settings.v1": json.dumps(settings).encode(),
        **missing_import,
    }))
    run(["swift", str(Path(__file__).resolve().parent / "seed-macos-preferences.swift"),
         bundle_id, str(fixture)], timeout=120)
    return bundle_id


def menu_titles(pid):
    body = f'''tell application "System Events" to tell (first application process whose unix id is {pid})
set encodedRows to ""
repeat with oneItem in menu bar items of menu bar 1
    try
        set encodedRows to encodedRows & (name of oneItem as text) & (ASCII character 30)
    end try
end repeat
return encodedRows
end tell'''
    raw = run(["osascript", "-e", body])
    return [name for name in raw.split("\x1e") if name]


def process_id(executable):
    found = subprocess.run(["pgrep", "-x", executable], text=True, capture_output=True)
    return int(found.stdout.splitlines()[0]) if found.returncode == 0 and found.stdout.strip() else None


def helper_call(helper, pid, operation, *args, timeout=20):
    output = run([str(helper), str(pid), operation, *map(str, args)], timeout=timeout)
    return json.loads(output) if output else {}


def path_token(row):
    # The helper suffix disambiguates repeated item names such as AutoFill.
    return row["title"] if row["occurrence"] == 0 else f'{row["title"]}@@{row["occurrence"]}'


def filename_for(path):
    raw = "-".join(f'{index:02d}-{label["title"] if isinstance(label, dict) else label}'
                   for index, label in enumerate(path))
    safe = "".join(ch.lower() if ch.isalnum() else "-" for ch in raw)
    while "--" in safe:
        safe = safe.replace("--", "-")
    return safe.strip("-")[:160] or "root"


def row_occurrences(rows):
    seen = {}
    result = []
    for row in rows:
        title = row.get("title", "")
        occurrence = seen.get(title, 0)
        seen[title] = occurrence + 1
        result.append({**row, "occurrence": occurrence})
    return result


def displayed_rows(rows):
    # AppKit may return alternate NSMenuItems in AXChildren even though they
    # share the same frame and are hidden from the visible menu. Keep hidden
    # accessibility nodes in the raw helper output, but never click or measure
    # them as if they were on screen.
    visible = []
    omitted = []
    occupied_frames = set()
    for row in rows:
        if row.get("hidden") or row.get("visible") is False:
            omitted.append({**row, "omissionReason": "AX marks this menu row hidden"})
            continue
        frame = row.get("frame")
        if frame:
            key = tuple(round(float(frame[part]), 2) for part in ("x", "y", "width", "height"))
            if key in occupied_frames:
                omitted.append({**row, "omissionReason": "a visible alternate occupies the same menu-row frame"})
                continue
            occupied_frames.add(key)
        visible.append(row)
    return visible, omitted


def spacing_metrics(rows):
    positioned = [row for row in rows if row.get("frame") and row.get("title") not in ("", "missing value")]
    heights = [float(row["frame"]["height"]) for row in positioned]
    sorted_rows = sorted(positioned, key=lambda row: row["frame"]["y"])
    gaps = []
    for previous, current in zip(sorted_rows, sorted_rows[1:]):
        previous_bottom = previous["frame"]["y"] + previous["frame"]["height"]
        gaps.append(round(current["frame"]["y"] - previous_bottom, 2))
    if not heights:
        return {"positionedRows": 0, "heightMedian": None, "heightMin": None,
                "heightMax": None, "gapMedian": None, "gapMin": None, "gapMax": None}
    return {
        "positionedRows": len(heights),
        "heightMedian": round(sorted(heights)[len(heights) // 2], 2),
        "heightMin": round(min(heights), 2),
        "heightMax": round(max(heights), 2),
        "gapMedian": round(sorted(gaps)[len(gaps) // 2], 2) if gaps else None,
        "gapMin": round(min(gaps), 2) if gaps else None,
        "gapMax": round(max(gaps), 2) if gaps else None,
    }


class MenuAudit:
    def __init__(self, app, out, helper, engine, ocr_helper=None):
        self.app = app
        self.out = out
        self.helper = helper
        self.ocr_helper = ocr_helper
        self.engine = engine
        self.executable = plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleExecutable"]
        self.events = []
        self.menus = []
        self.menu_by_key = {}
        self.errors = []
        self.pid = None
        self.action_results = []
        self.submenu_results = []
        self.skipped_actions = []
        self.omitted_menu_rows = []
        self.disposable_profile = None
        self.preopened_chat_title = None

    def wait(self, predicate, description, timeout=20):
        deadline = time.monotonic() + timeout
        last = None
        while time.monotonic() < deadline:
            try:
                last = predicate()
                if last:
                    return last
            except Exception:
                pass
            time.sleep(0.1)
        raise RuntimeError(f"Timed out waiting for {description}; last value: {last}")

    def key(self, keycode, modifiers=None):
        args = ["native-keycode", str(keycode)]
        if modifiers:
            args.append(modifiers)
        return helper_call(self.helper, self.pid, *args)

    def activate(self):
        # Reuse the running app rather than driving System Events; this keeps
        # the harness independent of Apple Events automation consent.
        run(["open", "-a", str(self.app)])

    def cancel_menus(self):
        if self.pid and process_id(self.executable):
            subprocess.run([str(self.helper), str(self.pid), "menu_cancel"], capture_output=True, text=True)

    def ensure_window(self):
        if not process_id(self.executable):
            raise RuntimeError("application process exited during a menu action")
        self.activate()
        try:
            windows = helper_call(self.helper, self.pid, "benchmark-window")
            if windows:
                return
        except Exception:
            pass
        self.key(45, "command")  # A fresh browser window after window/close commands.
        self.wait(lambda: helper_call(self.helper, self.pid, "benchmark-window"), "browser window after menu action")

    def start(self, extra_args=(), stderr_path=None):
        if process_id(self.executable):
            subprocess.run(["pkill", "-TERM", "-x", self.executable], capture_output=True)
            time.sleep(0.4)
        if self.engine == "ardia":
            profile = Path(tempfile.mkdtemp(prefix="kestrel-ardia-menu-audit-"))
            self.disposable_profile = profile
            (profile / "onboarding.json").write_text('{"version":1,"completedAt":1}')
            run(["launchctl", "setenv", "ARDIA_DATA_DIR", str(profile)])
            try:
                run(["open", "-n", "-a", str(self.app)])
                self.pid = self.wait(lambda: process_id(self.executable), "Ardia process")
            finally:
                subprocess.run(["launchctl", "unsetenv", "ARDIA_DATA_DIR"], capture_output=True)
        else:
            command = ["open", "-n", "-a", str(self.app)]
            if stderr_path is not None:
                command += ["--stderr", str(stderr_path)]
            command += ["--args", "--kestrel-desktop-audit", "--use-mock-keychain", *extra_args]
            run(command)
            self.pid = self.wait(lambda: process_id(self.executable), "Kestrel process")
        self.wait(lambda: helper_call(self.helper, self.pid, "benchmark-window"), "first browser window", timeout=45)
        self.activate()
        record(self.out, self.events, "application_started", engine=self.engine, pid=self.pid, executable=self.executable)

    def close(self):
        if process_id(self.executable):
            subprocess.run(["pkill", "-TERM", "-x", self.executable], capture_output=True)
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline and process_id(self.executable):
                time.sleep(0.1)
        if self.disposable_profile:
            shutil.rmtree(self.disposable_profile, ignore_errors=True)
            self.disposable_profile = None

    def capture_layouts(self):
        screenshots = self.out / "screens"
        screenshots.mkdir(exist_ok=True)
        rows = []
        for label, dimensions in [("narrow-780x620", "780,620"), ("medium-900x700", "900,700"), ("wide-max", "1200,800")]:
            frame = helper_call(self.helper, self.pid, "resize", dimensions)
            time.sleep(0.4)
            actual = helper_call(self.helper, self.pid, "window_frame")
            layout = helper_call(self.helper, self.pid, "layout")
            image = capture_screenshot(screenshots / f"{self.engine}-browser-{label}.jpg", quality=82)
            write_json(screenshots / f"{self.engine}-browser-{label}.json", layout)
            interactive = [node for node in layout if node.get("AXRole") in {
                "AXButton", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton"
            } and node.get("AXEnabled") == "1"]
            no_frame = [node for node in interactive if not node.get("frame")]
            zero_size = [node for node in interactive if node.get("frame") and (
                node["frame"]["width"] <= 0 or node["frame"]["height"] <= 0
            )]
            outside = [node for node in interactive if node.get("insideMainWindow") is False]
            offscreen = [node for node in interactive if node.get("onscreen") is False]
            role_sizes = {}
            for node in interactive:
                if not node.get("frame"):
                    continue
                role_sizes.setdefault(node.get("AXRole", "unknown"), []).append(
                    [node["frame"]["width"], node["frame"]["height"]]
                )
            size_consistency = {}
            for role, sizes in role_sizes.items():
                widths = [value[0] for value in sizes]
                heights = [value[1] for value in sizes]
                size_consistency[role] = {
                    "count": len(sizes), "minWidth": round(min(widths), 2),
                    "maxWidth": round(max(widths), 2), "minHeight": round(min(heights), 2),
                    "maxHeight": round(max(heights), 2),
                }
            summary = {
                "label": label, "requested": dimensions, "setFrame": frame, "actualFrame": actual,
                "screenshot": str(image), "accessibleNodeCount": len(layout),
                "enabledInteractiveCount": len(interactive), "interactiveWithoutFrame": len(no_frame),
                "interactiveWithZeroSize": len(zero_size),
                "interactiveOutsideMainWindow": len(outside), "interactiveOffscreen": len(offscreen),
                "sizeConsistencyByRole": size_consistency,
                "browserControls": [node for node in layout if node.get("AXRole") in {
                    "AXToolbar", "AXTextField", "AXPopUpButton", "AXMenuButton"
                }],
            }
            rows.append(summary)
            record(self.out, self.events, "layout_capture", engine=self.engine, **summary)
        write_json(self.out / "layout-summary.json", rows)
        return rows

    def capture_clients(self):
        # Exercise the native menu without registering a client or copying credentials.
        for index, client in enumerate(["Tencent WorkBuddy", "Kilo Code", "Claude Code",
                                        "Claude Desktop", "Cursor", "VS Code", "Gemini CLI",
                                        "OpenCode", "Other HTTP client"], 1):
            try:
                helper_call(self.helper, self.pid, "pointer", "MCP client")
                time.sleep(0.35)
                if index == 1:
                    capture_screenshot(self.out / "screens/kestrel-settings-picker.jpg", quality=88)
                self.key(125)
                self.key(36)
                time.sleep(0.45)
                image = capture_screenshot(self.out / f"screens/kestrel-settings-client-{index}.jpg", quality=88)
                if self.ocr_helper:
                    run([str(self.ocr_helper), str(image), client], timeout=30)
                record(self.out, self.events, "client_selected", client=client)
            except Exception as error:
                self.key(53)
                self.errors.append(f"Client selection failed for {client}: {error}")
                break

    def capture_settings_control(self, name, expected, *, menu=False):
        helper_call(self.helper, self.pid, "pointer", name)
        try:
            time.sleep(0.55)
            image = capture_screenshot(self.out / "screens" / f"kestrel-settings-{filename_for([name])}.jpg", quality=88)
            if self.ocr_helper:
                run([str(self.ocr_helper), str(image), expected], timeout=30)
        finally:
            if menu:
                self.key(53)
        record(self.out, self.events, "settings_control_clicked", name=name)

    def check_settings_controls(self, category):
        try:
            if category == "General":
                self.capture_settings_control("Default search engine", "DuckDuckGo", menu=True)
                try:
                    self.capture_settings_control("Dark", "Colour scheme")
                finally:
                    self.capture_settings_control("System", "Connections")
                helper_call(self.helper, self.pid, "scroll-article")
                for enabled in (True, False):
                    helper_call(self.helper, self.pid, "pointer", "Restore web tabs on launch")
                    time.sleep(0.45)
                    state = "enabled" if enabled else "disabled"
                    capture_screenshot(self.out / f"screens/kestrel-settings-restoration-{state}.jpg", quality=88)
                    controls = helper_call(self.helper, self.pid, "layout")
                    if not any(row.get("AXDescription") == "Restore web tabs on launch"
                               and row.get("AXValue") == str(int(enabled)) for row in controls):
                        raise RuntimeError(f"Session switch did not reach {state}")
                helper_call(self.helper, self.pid, "scroll-article")
                time.sleep(0.5)
                labels = ["When switching tabs", "When switching windows or apps"]
                for index, expected in [(0, ["1", "0"]), (1, ["1", "1"]), (0, ["0", "1"]), (1, ["0", "0"])]:
                    helper_call(self.helper, self.pid, "pointer", labels[index])
                    time.sleep(0.4)
                    layout = helper_call(self.helper, self.pid, "layout")
                    values = {row.get("AXDescription"): row.get("AXValue") for row in layout}
                    capture_screenshot(self.out / f"screens/kestrel-settings-pip-{''.join(expected)}.jpg", quality=88)
                    if [values.get(key) for key in labels] != expected:
                        raise RuntimeError(f"Independent PiP switches did not reach {expected}")
                if os.getenv("KESTREL_PANELS_ONLY") == "true":
                    def reveal(label):
                        for _ in range(4):
                            rows = helper_call(self.helper, self.pid, "layout")
                            if any(row.get("AXDescription") == label and row.get("onscreen") and
                                   row.get("insideMainWindow") for row in rows):
                                return
                            helper_call(self.helper, self.pid, "scroll-article")
                            time.sleep(0.35)
                        raise RuntimeError(f"Missing bookmark control {label}")
                    reveal("Manage bookmarks")
                    helper_call(self.helper, self.pid, "pointer", "Manage bookmarks")
                    time.sleep(0.5)
                    reveal("Edit Mountain trails")
                    try:
                        self.capture_settings_control("Edit Mountain trails", "Edit bookmark")
                        image = capture_screenshot(self.out / "screens/kestrel-settings-bookmark-edit.jpg", quality=92)
                        run([str(self.ocr_helper), str(image), "Mountain trails", "Maps", "Save", "Cancel"], timeout=30)
                    finally:
                        self.key(53)
                    time.sleep(0.5)
                    reveal("Export bookmarks…")
                    try:
                        helper_call(self.helper, self.pid, "pointer", "Export bookmarks…")
                        def save_panel():
                            image = capture_screenshot(self.out / "screens/kestrel-settings-bookmark-save.jpg", quality=92)
                            return subprocess.run([str(self.ocr_helper), str(image), "unencrypted", "Save", "Cancel"],
                                                  capture_output=True, timeout=10).returncode == 0
                        self.wait(save_panel, "native bookmark save panel and plaintext warning", timeout=12)
                    finally:
                        self.key(53)
                    time.sleep(0.5)
                    for _ in range(4):
                        helper_call(self.helper, self.pid, "scroll-article")
                    time.sleep(0.6)
                    capture_screenshot(self.out / "screens/kestrel-settings-power-card.jpg", quality=88)
                    helper_call(self.helper, self.pid, "pointer", "Power mode")
                    time.sleep(0.4)
                    capture_screenshot(self.out / "screens/kestrel-settings-power-menu.jpg", quality=88)
                    self.key(53)
            elif category == "Assistant":
                self.capture_settings_control("Assistant provider", "WorkBuddy", menu=True)
                self.capture_settings_control("Connection details", "Executable")
            elif category == "Privacy":
                self.capture_settings_control("Privacy details", "hidden form values")
            elif category == "Extensions":
                if os.getenv("KESTREL_PANELS_ONLY") == "true":
                    for _ in range(4):
                        rows = helper_call(self.helper, self.pid, "layout")
                        if any(row.get("AXDescription") == "Forget" and row.get("onscreen") and
                               row.get("insideMainWindow") for row in rows):
                            break
                        helper_call(self.helper, self.pid, "scroll-article")
                    image = capture_screenshot(self.out / "screens/kestrel-settings-unavailable.jpg", quality=90)
                    run([str(self.ocr_helper), str(image), "Meadow Tools", "Forget"], timeout=30)
                    helper_call(self.helper, self.pid, "pointer", "Forget")
                    time.sleep(0.6)
                    if helper_call(self.helper, self.pid, "count", "Forget")["count"]:
                        raise RuntimeError("Unavailable extension remained after Forget")
                # Installed action rows can push this disclosure below the fold.
                label = "Compatibility and permissions"
                for _ in range(3):
                    rows = helper_call(self.helper, self.pid, "layout")
                    if any(row.get("AXDescription") == label and row.get("insideMainWindow")
                           and row.get("onscreen") for row in rows):
                        break
                    helper_call(self.helper, self.pid, "scroll-article")
                self.capture_settings_control(label, "Imports are staged")
                if os.getenv("KESTREL_PANELS_ONLY") == "true":
                    self.capture_settings_control(label, "Background workers")
                    self.capture_settings_control("Background workers and desktop apps", "Native messaging")
            elif category == "Connections":
                self.capture_settings_control("Start server", "Stop server")
                try:
                    self.capture_settings_control("Test server", "Kestrel is responding")
                    self.capture_settings_control("Manual Codex setup", "Copy CLI command")
                finally:
                    self.capture_settings_control("Stop server", "Start server")
        except Exception as error:
            self.errors.append(f"Settings control failure on {category}: {error}")

    def capture_settings(self, focused=False):
        if self.engine != "kestrel":
            return []
        opened = False
        errors = []
        for title in ["Settings…", "Settings...", "Settings"]:
            try:
                helper_call(self.helper, self.pid, "menu_click_path", "|".join(["Kestrel", title]))
                opened = True
                break
            except Exception as error:
                errors.append(f"{title}: {error}")
        if not opened:
            self.errors.append("Settings did not open from the Kestrel menu: " + "; ".join(errors))
            return []
        time.sleep(0.8)
        categories = ["General", "About me", "Shortcuts", "Assistant", "Privacy", "Connections", "Extensions"]
        page_text = {
            "General": "Appearance, search and bookmarks",
            "About me": "Personalisation and delivery details, saved on this Mac",
            "Shortcuts": "Choose your keys for browser actions",
            "Assistant": "Choose and configure your assistant",
            "Privacy": "Page context and passkey access",
            "Connections": "Web search and coding agents",
            "Extensions": "Manage WebExtension support",
        }
        result = []
        for category in categories:
            before = capture_screenshot(self.out / "settings-current.jpg", quality=78)
            try:
                point = helper_call(self.helper, self.pid, "pointer-settings-category", category, before)
                image_path = self.out / "screens" / f"kestrel-settings-{filename_for([category])}.jpg"
                screenshot_verification = None
                for screenshot_attempt in range(4):
                    time.sleep(0.4)
                    image = capture_screenshot(image_path, quality=82)
                    if self.ocr_helper is None:
                        break
                    try:
                        screenshot_verification = run(
                            [str(self.ocr_helper), str(image), page_text[category]], timeout=30
                        )
                        break
                    except Exception as error:
                        if screenshot_attempt == 3:
                            raise RuntimeError(
                                f"Settings screenshot did not show {category} after four captures: {error}"
                            ) from error
                layout = helper_call(self.helper, self.pid, "layout")
                write_json(image.with_suffix(".json"), layout)
                result.append({"category": category, "clicked": True, "pointer": point,
                               "screenshot": str(image), "expectedScreenshotText": page_text[category],
                               "screenshotVerification": screenshot_verification,
                               "accessibleNodeCount": len(layout)})
                record(self.out, self.events, "settings_category_clicked", **result[-1])
                if focused:
                    self.check_settings_controls(category)
                if category == "Connections":
                    self.capture_clients()
            except Exception as error:
                result.append({"category": category, "clicked": False, "error": str(error)})
                self.errors.append(f"Settings category did not open: {category}")
                record(self.out, self.events, "settings_category_failed", category=category, error=str(error))
        self.key(13, "command")  # Close the Settings window only.
        time.sleep(0.2)
        return result

    def open_menu(self, path, screenshot):
        encoded = "|".join([path[0], *[path_token(row) for row in path[1:]]])
        result = helper_call(self.helper, self.pid, "menu_open_path", encoded)
        capture_screenshot(screenshot, quality=78)
        return result

    def crawl_menu(self, top, parents=None, depth=0):
        parents = parents or []
        path_rows = [top, *parents]
        token_path = [top, *[path_token(row) for row in parents]]
        key = tuple(token_path)
        if key in self.menu_by_key:
            return
        if depth > 8:
            self.errors.append(f"submenu nesting exceeded limit: {key}")
            return
        image = self.out / "menus" / f"{filename_for(path_rows)}.jpg"
        image.parent.mkdir(exist_ok=True)
        try:
            payload = self.open_menu(path_rows, image)
            raw_rows = row_occurrences(payload.get("rows", []))
            rows, omitted = displayed_rows(raw_rows)
            if not rows:
                raise RuntimeError("menu opened with no AXMenuItem rows")
        except Exception as error:
            self.errors.append(f"Menu could not be opened: {key}: {error}")
            self.cancel_menus()
            record(self.out, self.events, "menu_open_failed", path=key, error=str(error))
            return
        spacing = spacing_metrics(rows)
        display_path = [top, *[row["title"] for row in parents]]
        menu_result = {"path": display_path, "tokenPath": token_path,
                       "screenshot": str(image.with_suffix(".jpg")), "rows": rows, "omittedRows": omitted, "spacing": spacing}
        self.menus.append(menu_result)
        self.menu_by_key[key] = menu_result
        self.omitted_menu_rows.extend({"path": [*display_path, row["title"]], "reason": row["omissionReason"]}
                                      for row in omitted)
        record(self.out, self.events, "menu_opened", path=key, rowCount=len(rows), spacing=spacing,
               screenshot=str(image), rows=rows)
        self.cancel_menus()
        for row in rows:
            if row.get("hasSubmenu"):
                self.crawl_menu(top, [*parents, row], depth + 1)

    def inventory(self):
        headings = menu_titles(self.pid)
        record(self.out, self.events, "menu_headings", engine=self.engine, headings=headings)
        for heading in headings:
            self.crawl_menu(heading)
        total_rows = sum(len(menu["rows"]) for menu in self.menus)
        submenu_count = sum(1 for menu in self.menus if len(menu["path"]) > 1)
        write_json(self.out / "menu-inventory.json", self.menus)
        record(self.out, self.events, "menu_inventory_complete", headings=len(headings),
               menusOpened=len(self.menus), submenusOpened=submenu_count, rowsEnumerated=total_rows)

    def click_path(self, menu, row):
        return "|".join([*menu["tokenPath"], path_token(row)])

    def click_dynamic_chat(self, row):
        """Re-find seeded chats after earlier selections move them between groups."""
        target = row["title"]
        root = helper_call(self.helper, self.pid, "menu_open_path", "Assistant")
        groups, _ = displayed_rows(row_occurrences(root.get("rows", [])))
        for group in groups:
            if not group.get("hasSubmenu") or not group.get("enabled"):
                continue
            group_path = ["Assistant", path_token(group)]
            try:
                payload = helper_call(
                    self.helper, self.pid, "menu_open_path", "|".join(group_path)
                )
            except Exception:
                continue
            candidates, _ = displayed_rows(row_occurrences(payload.get("rows", [])))
            match = next((candidate for candidate in candidates if candidate.get("title") == target), None)
            if not match:
                continue
            encoded = "|".join([*group_path, path_token(match)])
            result = helper_call(self.helper, self.pid, "menu_click_path", encoded, timeout=25)
            result["resolvedPath"] = ["Assistant", group["title"], match["title"]]
            return result
        raise RuntimeError(f"Dynamic chat item became unavailable after earlier menu actions: {target}")

    def click_leaf(self, menu, row, final=False):
        dynamic = self.engine == "kestrel" and menu["path"][0] == "Assistant" and len(menu["path"]) > 1
        encoded = self.click_path(menu, row)
        for attempt in range(3):
            try:
                if dynamic:
                    return self.click_dynamic_chat(row)
                return helper_call(self.helper, self.pid, "menu_click_path", encoded, timeout=25)
            except Exception as error:
                if attempt == 2 or not any(reason in str(error) for reason in (
                    "Menu element has no visible frame:", "Hover did not open submenu:"
                )):
                    raise
                # AppKit can briefly omit an AX frame while a submenu is
                # tracking. Reopen the path after cancellation and retry.
                self.cancel_menus()
                self.ensure_window()
                time.sleep(0.25)

    def click_submenus(self):
        for menu in self.menus:
            for row in menu["rows"]:
                if not row.get("hasSubmenu"):
                    continue
                path = [*menu["path"], row["title"]]
                if not row.get("enabled"):
                    self.skipped_actions.append({"path": path, "reason": "submenu disabled by the app"})
                    continue
                try:
                    result = helper_call(self.helper, self.pid, "menu_click_path", self.click_path(menu, row), timeout=25)
                    self.cancel_menus()
                    if not result.get("submenuOpened"):
                        raise RuntimeError("click did not expose the submenu")
                    self.submenu_results.append({"path": path, "clicked": True,
                                                 "submenuRowCount": len(result.get("submenuRows", []))})
                    record(self.out, self.events, "submenu_clicked", path=path,
                           submenuRowCount=len(result.get("submenuRows", [])), pointer=result)
                except Exception as error:
                    self.submenu_results.append({"path": path, "clicked": False, "error": str(error)})
                    self.errors.append(f"Could not open submenu by clicking {path}: {error}")
                    record(self.out, self.events, "submenu_click_failed", path=path, error=str(error))
                    self.cancel_menus()

    def activate_all(self):
        # Open a saved synthetic chat first so Clear Conversation has a real,
        # disposable target in the Kestrel command menu.
        if self.engine == "kestrel":
            recent = self.menu_by_key.get(("Assistant", "Recent Chats"))
            if recent:
                sample = next((row for row in recent["rows"] if row.get("enabled")), None)
                if sample:
                    try:
                        pointer = self.click_leaf(recent, sample)
                        self.preopened_chat_title = sample["title"]
                        seeded_path = pointer.get("resolvedPath", ["Assistant", "Recent Chats", sample["title"]])
                        self.action_results.append({"path": seeded_path, "clicked": True,
                                                    "seededForTest": True, "expectedQuit": False,
                                                    "pointer": pointer})
                        record(self.out, self.events, "menu_leaf_clicked", path=seeded_path,
                               clicked=True, seededForTest=True, pointer=pointer)
                        self.cancel_menus()
                        time.sleep(0.2)
                        record(self.out, self.events, "seeded_chat_opened_for_menu_actions", title=sample["title"])
                    except Exception as error:
                        self.errors.append(f"Could not open a synthetic chat before menu clicks: {error}")

        self.click_submenus()

        actions = []
        for menu in self.menus:
            for row in menu["rows"]:
                if row.get("hasSubmenu") or row.get("title") in ("", "missing value"):
                    continue
                if (self.preopened_chat_title and menu["path"][0] == "Assistant"
                        and len(menu["path"]) > 1 and row["title"] == self.preopened_chat_title):
                    # This exact dynamic row was already clicked to seed a
                    # safe target for Clear Conversation above.
                    continue
                if not row.get("enabled"):
                    self.skipped_actions.append({"path": [*menu["path"], row["title"]], "reason": "menu item disabled by the app"})
                    continue
                actions.append((menu, row))
        def action_order(item):
            menu, row = item
            title = row["title"].lower()
            path = menu["path"]
            joined = " ".join([*path, row["title"]]).lower()
            quitting = "quit" in title
            # Test profile pinning before a profile move can change that row,
            # then exercise nested leaves before root actions that alter the
            # active window or hide the menu bar.
            if path == ["Assistant"] and row["title"] == "New Chat":
                # Leave all stored chat rows available for the dynamic-menu
                # checks before creating one more conversation.
                side_effect_order = 3
            elif self.engine == "kestrel" and path[0] in {"Navigate", "Tabs", "Window"} and not any(
                word in title for word in ("close", "minimize", "zoom", "full screen", "new window")
            ):
                # Test document commands before panel and app visibility changes.
                side_effect_order = 0
            elif self.engine == "kestrel" and (
                path[0] in {"Edit", "Help"} or title.startswith(("hide ", "about ", "check for updates"))
            ):
                side_effect_order = 4
            elif "move to pinned" in title:
                side_effect_order = 0
            elif path[0] == "Window" and ("new tab" in title or " — " in title or " – " in title):
                # Select the existing disposable window before commands such
                # as Close Window or New Window replace its menu entry.
                side_effect_order = -1
            elif any(token in joined for token in (
                "enter full screen", "full screen tile", "new window", "minimize", "zoom", "close window"
            )):
                side_effect_order = 3
            else:
                side_effect_order = 1
            chat_number = re.search(r"conversation\s+(\d+)", title)
            # Visit recent synthetic chats in their displayed order so early
            # items are activated before later selections move them between
            # the Recent and Earlier groups. click_dynamic_chat re-resolves
            # each remaining title across those groups after every action.
            chat_order = int(chat_number.group(1)) if chat_number and path[0] == "Assistant" else 0
            return (
                quitting,
                0 if path[0] == "Assistant" else 1,
                side_effect_order,
                -len(path),
                path,
                chat_order,
                row.get("index", 0),
            )

        actions.sort(key=action_order)
        for action_index, (menu, row) in enumerate(actions, start=1):
            top = menu["path"][0]
            title = row["title"]
            if any(part in {"Services", "Share"} for part in menu["path"]):
                self.skipped_actions.append({"path": [*menu["path"], title],
                                             "reason": "macOS service/share handoff; submenu itself was tested"})
                continue
            if top == "Apple":
                self.skipped_actions.append({"path": [*menu["path"], title], "reason": "macOS system menu; not a browser action"})
                continue
            lowered = title.lower()
            external_handoff = title == "Open Page in WebKit" or any(token in lowered for token in (
                "report a problem", "send feedback", "contact support", "visit website", "online help"
            ))
            if external_handoff:
                self.skipped_actions.append({"path": [*menu["path"], title], "reason": "hands off to another app or external support destination"})
                continue
            is_quit = "quit" in title.lower() and top in {"Kestrel", "Ardia"}
            try:
                result = self.click_leaf(menu, row, final=is_quit)
                if result.get("enabled") is False or result.get("clicked") is False:
                    reason = result.get("reason", "menu item became disabled before activation")
                    self.skipped_actions.append({"path": [*menu["path"], title], "reason": reason})
                    record(self.out, self.events, "menu_leaf_not_enabled_at_click", path=[*menu["path"], title],
                           reason=reason, pointer=result)
                    self.cancel_menus()
                    self.ensure_window()
                    continue
                clicked_path = result.get("resolvedPath", [*menu["path"], title])
                if is_quit:
                    stopped = self.wait(lambda: process_id(self.executable) is None, "application quit from its menu", timeout=8)
                    outcome = {"clicked": True, "expectedQuit": True, "processStopped": bool(stopped), "pointer": result}
                else:
                    time.sleep(0.25)
                    if not process_id(self.executable):
                        raise RuntimeError("application quit unexpectedly")
                    try:
                        state_after_click = helper_call(self.helper, self.pid, "benchmark-window")
                    except Exception as state_error:
                        state_after_click = {"inspectionError": str(state_error)}
                    subprocess.run([str(self.helper), str(self.pid), "native-keycode", "53"], capture_output=True)
                    self.cancel_menus()
                    if self.engine == "kestrel" and title == "New Private Window":
                        self.key(13, "command")
                        time.sleep(0.6)
                    if "enter full screen" in title.lower():
                        # The native menu bar auto-hides in full screen. Exit
                        # immediately so remaining menu paths stay testable.
                        self.key(3, "command,control")
                        time.sleep(0.35)
                    self.ensure_window()
                    outcome = {"clicked": True, "expectedQuit": False, "processAlive": True,
                               "visibleWindowsAfterClick": state_after_click, "pointer": result}
                self.action_results.append({"path": clicked_path, **outcome})
                record(self.out, self.events, "menu_leaf_clicked", path=clicked_path, **outcome)
            except Exception as error:
                if (
                    "Expected occurrence 0 of item " in str(error) and "found 0" in str(error)
                ) or "Dynamic chat item became unavailable" in str(error):
                    self.skipped_actions.append({
                        "path": [*menu["path"], title],
                        "reason": "menu item disappeared after an earlier action changed the disposable tab or window list",
                    })
                    record(self.out, self.events, "menu_leaf_unavailable_after_state_change",
                           path=[*menu["path"], title], error=str(error))
                    self.cancel_menus()
                    self.ensure_window()
                    continue
                self.action_results.append({"path": [*menu["path"], title], "clicked": False, "error": str(error)})
                self.errors.append(f"Could not click menu item {[*menu['path'], title]}: {error}")
                record(self.out, self.events, "menu_leaf_click_failed", path=[*menu["path"], title], error=str(error))
                self.cancel_menus()
                if process_id(self.executable):
                    try:
                        self.ensure_window()
                    except Exception:
                        pass
            if is_quit:
                break

    def session_checks(self):
        """Exercise actual relaunch, duplicate cleanup and persistence on a fresh CI Mac."""
        from session_snapshot import compare_sessions

        self.close()
        prefs = str(Path(__file__).resolve().parent / "seed-macos-preferences.swift")
        bundle = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
        pages = [{"id": str(uuid.uuid4()).upper(), "address": "https://example.org/"} for _ in range(3)]
        archive = {"pages": pages, "selected": pages[0]["id"], "sidebar": True, "pairs": []}
        fixture = self.out / "synthetic-session.plist"
        fixture.write_bytes(plistlib.dumps({"kestrel.tabs.restoreOnLaunch": True,
                                           "kestrel.tabs.session.v1": json.dumps(archive).encode()}))
        run(["swift", prefs, bundle, str(fixture)], timeout=60)

        def export_session():
            exported = self.out / "session-export.plist"
            exported.unlink(missing_ok=True)
            run(["swift", prefs, bundle, "--export", str(exported)], timeout=60)
            values = plistlib.loads(exported.read_bytes())
            if "kestrel.tabs.session.v1" not in values:
                raise RuntimeError("Session export has no kestrel.tabs.session.v1 key")
            return json.loads(values["kestrel.tabs.session.v1"])

        def expect_session(count):
            # Wait for the intended edit to reach disk instead of accepting a
            # stale export. A missing key or a timed-out count is a failure.
            deadline = time.monotonic() + 15
            saved = None
            observed = None
            while time.monotonic() < deadline:
                saved = export_session()
                observed = len(saved.get("pages", []))
                if observed == count:
                    return saved
                time.sleep(0.4)
            raise RuntimeError(f"Expected {count} saved pages, got {observed}")

        def screen(stage):
            time.sleep(0.7)
            return capture_screenshot(self.out / f"screens/kestrel-settings-session-{stage}.jpg", quality=88)

        self.start()
        time.sleep(2)
        screen("restored")
        helper_call(self.helper, self.pid, "menu_click_path", "Tabs|Clean Up Tabs…")
        review = screen("cleanup")
        run([str(self.ocr_helper), str(review), "Duplicates", "Select all"], timeout=30)
        helper_call(self.helper, self.pid, "pointer", "Select all")
        time.sleep(0.4)
        helper_call(self.helper, self.pid, "pointer", "Close selected (2)")
        screen("cleaned")
        expect_session(1)
        helper_call(self.helper, self.pid, "menu_click_path", "Tabs|Undo Cleanup")
        screen("undo")
        saved_before_clean = expect_session(3)
        self.key(12, "command")
        self.wait(lambda: process_id(self.executable) is None, "clean quit")
        self.start()
        screen("clean-relaunch")
        restored_after_clean = expect_session(3)
        # The fixture uses one address three times, so only page IDs can
        # prove the same pages came back. Never seed between quit and verify.
        compare_sessions(saved_before_clean, restored_after_clean)
        # Kill only this disposable app process, after changing the session.
        helper_call(self.helper, self.pid, "menu_click_path", "File|Close Tab")
        screen("before-termination")
        saved_before_crash = expect_session(2)
        if process_id(self.executable) != self.pid:
            raise RuntimeError("Lost the disposable browser process")
        os.kill(self.pid, 9)
        self.wait(lambda: process_id(self.executable) is None, "forced exit")
        self.start()
        screen("crash-relaunch")
        restored_after_crash = expect_session(2)
        compare_sessions(saved_before_crash, restored_after_crash)
        record(self.out, self.events, "session_recovery_passed", restored=2)
        record(self.out, self.events, "session_identity_passed", clean_count=3, crash_count=2)

        # Open a new destination with a full opt-in session. The 201st
        # eligible page must displace a background tab, not the user's focus.
        self.close()
        pages = [{"id": str(uuid.uuid4()).upper(), "address": f"https://example.org/archive/{i}"}
                 for i in range(200)]
        archive = {"pages": pages, "selected": pages[0]["id"], "sidebar": True, "pairs": []}
        fixture.write_bytes(plistlib.dumps({"kestrel.tabs.restoreOnLaunch": True,
                                           "kestrel.tabs.session.v1": json.dumps(archive).encode()}))
        run(["swift", prefs, bundle, str(fixture)], timeout=60)
        self.start()
        run(["open", "-a", str(self.app), "https://example.com/"])
        time.sleep(3)
        self.key(12, "command")
        self.wait(lambda: process_id(self.executable) is None, "quit after reaching the session limit")
        self.start()
        screen("full-relaunch")
        saved = expect_session(200)
        if saved["pages"][-1]["id"] != saved["selected"] or saved["pages"][-1]["address"].rstrip("/") != "https://example.com":
            raise RuntimeError("Session lost the selected page at the restore limit")
        record(self.out, self.events, "full_session_recovery_passed", restored=200)

    def mixed_session_checks(self):
        """Restore a mixed session, then prove private state stays out of it."""
        from loopback_fixture import LoopbackServer
        from session_snapshot import compare_pin_archives, compare_sessions
        import http.server
        import sqlite3
        import threading

        marker = "kestrel-r2-" + uuid.uuid4().hex[:12]
        pin_id = "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA"
        group_id = "BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB"
        group_left = "CCCCCCCC-CCCC-4CCC-8CCC-CCCCCCCCCCCC"
        group_right = "DDDDDDDD-DDDD-4DDD-8DDD-DDDDDDDDDDDD"
        split_left = "EEEEEEEE-EEEE-4EEE-8EEE-EEEEEEEEEEEE"
        split_right = "FFFFFFFF-FFFF-4FFF-8FFF-FFFFFFFFFFFF"
        group = {"id": group_id, "name": "R2 group", "collapsed": False}
        archive = {
            "pages": [
                {"id": group_left, "address": "https://example.com/r2/group-a", "group": group},
                {"id": group_right, "address": "https://example.com/r2/group-b", "group": group},
                {"id": split_left, "address": "https://example.edu/r2/left"},
                {"id": split_right, "address": "https://example.net/r2/right"},
            ],
            "selected": split_right,
            "pairs": [{"left": split_left, "right": split_right, "fraction": 0.63,
                       "stacked": False, "third": None}],
            "sidebar": True,
        }
        pins = [{"page": {"id": pin_id, "title": "Pinned example",
                          "urlString": "https://example.org/r2/pin", "faviconURL": None},
                 "customTitle": None}]
        bundle = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
        prefs = str(Path(__file__).resolve().parent / "seed-macos-preferences.swift")
        fixture = self.out / "mixed-session.plist"
        fixture.write_bytes(plistlib.dumps({
            "kestrel.tabs.restoreOnLaunch": True,
            "kestrel.tabs.session.v1": json.dumps(archive).encode(),
            "Kestrel.tabs.pinned.v1": json.dumps(pins).encode(),
        }))

        self.close()
        run(["swift", prefs, bundle, str(fixture)], timeout=60)

        def snapshot(stage):
            exported = self.out / f"mixed-{stage}.plist"
            exported.unlink(missing_ok=True)
            run(["swift", prefs, bundle, "--export", str(exported)], timeout=60)
            values = plistlib.loads(exported.read_bytes())
            for key in ("kestrel.tabs.session.v1", "Kestrel.tabs.pinned.v1"):
                if key not in values:
                    raise RuntimeError("Mixed export has no " + key)
            return (json.loads(values["kestrel.tabs.session.v1"]),
                    json.loads(values["Kestrel.tabs.pinned.v1"]))

        def expect_snapshot(stage, expected=None, count=4):
            deadline = time.monotonic() + 15
            saved = None
            observed = None
            while time.monotonic() < deadline:
                saved, pins_saved = snapshot(stage)
                observed = len(saved.get("pages", []))
                if observed == count:
                    if expected is None:
                        return saved, pins_saved
                    try:
                        compare_sessions(expected, saved)
                        return saved, pins_saved
                    except Exception:
                        pass
                time.sleep(0.4)
            raise RuntimeError(f"Expected {count} settled mixed pages, got {observed}")

        def screen(stage):
            time.sleep(0.9)
            return capture_screenshot(self.out / f"screens/kestrel-settings-mixed-{stage}.jpg", quality=88)

        def visible_panes():
            # Page titles replace the seeded host names after navigation, so
            # match the stable pane prefix rather than an exact tab label.
            deadline = time.monotonic() + 8
            while True:
                panes = {"Left pane": [], "Right pane": []}
                for row in helper_call(self.helper, self.pid, "layout"):
                    label = row.get("AXTitle") or row.get("AXDescription") or ""
                    for side in panes:
                        if (label.startswith(side + ": ") and row.get("onscreen")
                                and row.get("insideMainWindow") and row.get("frame")):
                            panes[side].append(row)
                left, right = panes["Left pane"], panes["Right pane"]
                restored = (
                    len(left) == 1 and len(right) == 1
                    and left[0]["frame"]["x"] < right[0]["frame"]["x"]
                    and right[0].get("AXSelected") == "1"
                    and left[0].get("AXSelected") != "1"
                )
                if restored:
                    return
                if time.monotonic() >= deadline:
                    raise RuntimeError(
                        f"Restored split panes or selection missing: "
                        f"left={len(left)}, right={len(right)}, "
                        f"leftSelected={bool(left) and left[0].get('AXSelected') == '1'}, "
                        f"rightSelected={bool(right) and right[0].get('AXSelected') == '1'}"
                    )
                time.sleep(0.4)

        # First replay the ordinary session unchanged. This is the control.
        self.start()
        time.sleep(1.5)
        visible_panes()
        screen("ordinary-restored")
        baseline, baseline_pins = expect_snapshot("ordinary")
        self.key(12, "command")
        self.wait(lambda: process_id(self.executable) is None, "clean quit before mixed replay")
        self.start()
        time.sleep(1.5)
        visible_panes()
        screen("ordinary-relaunch")
        reloaded, reloaded_pins = expect_snapshot("ordinary-relaunch")
        compare_sessions(baseline, reloaded)
        compare_pin_archives(baseline_pins, reloaded_pins)
        record(self.out, self.events, "mixed_ordinary_passed", pages=4, pins=1, divider=0.63)

        visits = []
        partial_started = threading.Event()
        release_transfer = threading.Event()
        total = 1024 * 1024
        download_name = "kestrel-mixed-" + uuid.uuid4().hex + ".bin"

        class MixedFixture(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/state/"):
                    visits.append(self.path)
                    self.send_response(204)
                    self.end_headers()
                    return
                if self.path.startswith("/private/"):
                    visits.append(self.path)
                    self.send_response(200)
                    self.send_header("Content-Type", "text/html; charset=utf-8")
                    self.end_headers()
                    self.wfile.write(b"""<title>Private marker</title><h1>Private marker</h1>
                        <script>
                        const token = location.pathname.split('/').pop();
                        const clean = !localStorage.getItem('test') && !document.cookie.includes('crash=');
                        localStorage.setItem('test', token);
                        document.cookie = 'crash=' + token + '; Max-Age=600; Path=/';
                        if (localStorage.getItem('test') === token && document.cookie.includes(token))
                            fetch('/state/' + token + '/' + clean);
                        </script>""")
                    return
                if self.path == "/partial.bin":
                    self.send_response(200)
                    self.send_header("Content-Type", "application/octet-stream")
                    self.send_header("Content-Disposition", f'attachment; filename="{download_name}"')
                    self.send_header("Content-Length", str(total))
                    self.end_headers()
                    self.wfile.write(b"p" * 16384)
                    self.wfile.flush()
                    partial_started.set()
                    release_transfer.wait(timeout=90)
                    self.close_connection = True
                    return
                self.send_response(404)
                self.end_headers()

        with LoopbackServer(("127.0.0.1", 0), MixedFixture) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            base = f"http://127.0.0.1:{server.server_port}"
            try:
                run(["open", "-a", str(self.app), base + "/partial.bin"])
                self.wait(partial_started.is_set, "partial transfer", timeout=25)
                # The loopback download can leave a transient tab selected.
                # Settle the ordinary split before opening the private window.
                try:
                    visible_panes()
                except RuntimeError:
                    addresses = helper_call(self.helper, self.pid, "fields", "Address bar")
                    if not any("127.0.0.1" in str(value) for value in addresses):
                        raise
                    self.key(13, "command")
                    time.sleep(0.6)
                    visible_panes()
                flushed, flushed_pins = expect_snapshot("before-crash", reloaded)
                compare_pin_archives(reloaded_pins, flushed_pins)
                screen("before-crash")
                helper_call(self.helper, self.pid, "menu_click_path", "File|New Private Window")
                time.sleep(1)
                helper_call(self.helper, self.pid, "native-key", base + "/private/" + marker)
                self.key(36)
                self.wait(lambda: "/state/" + marker + "/true" in visits, "private storage seeded", timeout=25)
                screen("private")
                precrash, precrash_pins = expect_snapshot("pre-crash", reloaded)
                compare_pin_archives(reloaded_pins, precrash_pins)
                if process_id(self.executable) != self.pid:
                    raise RuntimeError("Lost the disposable browser process before mixed termination")
                os.kill(self.pid, 9)
                self.wait(lambda: process_id(self.executable) is None, "forced exit from mixed session")
                self.start()
                time.sleep(1.5)
                visible_panes()
                screen("after-crash")
                restored, restored_pins = expect_snapshot("after-crash", reloaded)
                compare_pin_archives(reloaded_pins, restored_pins)
                if visits.count("/private/" + marker) != 1:
                    raise RuntimeError("Private page was restored after termination")
                helper_call(self.helper, self.pid, "menu_click_path", "File|New Private Window")
                time.sleep(1)
                helper_call(self.helper, self.pid, "native-key", base + "/private/restarted")
                self.key(36)
                self.wait(lambda: "/state/restarted/true" in visits, "fresh private storage after crash")
                self.key(13, "command")
                time.sleep(0.8)
                self.key(12, "command")
                self.wait(lambda: process_id(self.executable) is None, "clean exit before history inspection")
                history = Path.home() / "Library/Application Support" / bundle / "CefSwift/Default/History"
                if not history.exists():
                    raise RuntimeError("Missing history database; cannot prove private absence")
                with sqlite3.connect(history.as_uri() + "?mode=ro", uri=True) as db:
                    urls = [url for url, in db.execute("SELECT url FROM urls")]
                if not any("/r2/" in url for url in urls):
                    raise RuntimeError("Ordinary mixed pages left no history")
                if any(marker in url for url in urls):
                    raise RuntimeError("Private marker reached ordinary history")
                exported = self.out / "mixed-after-shutdown.plist"
                run(["swift", prefs, bundle, "--export", str(exported)], timeout=60)
                stored = plistlib.loads(exported.read_bytes())
                if "kestrel.tabs.session.v1" not in stored:
                    raise RuntimeError("Failed export cannot prove private absence")
                for key, value in stored.items():
                    if marker in str(value):
                        raise RuntimeError("Private marker persisted in " + key)
                if os.getenv("RUNNER_ENVIRONMENT") == "github-hosted":
                    record(self.out, self.events, "incognito_crash_passed",
                           files_checked=check_private_marker(bundle, marker))
                partial = Path.home() / "Downloads" / download_name
                if partial.exists() and partial.stat().st_size >= total:
                    raise RuntimeError("Partial transfer was reported complete")
                record(self.out, self.events, "mixed_session_passed",
                       ordinary_pages=4, pins=1, private_marker_absent=True, partial_complete=False)
            finally:
                release_transfer.set()
                server.shutdown()

    def journal_checks(self):
        from everyday_fixture import journal, DRAFT

        def probe(action, *args):
            return helper_call(self.helper, self.pid, action, *args)

        def capture(stage, heading):
            def painted():
                image = capture_screenshot(self.out / f"screens/kestrel-settings-journal-{stage}.jpg", quality=92)
                return subprocess.run([str(self.ocr_helper), str(image), heading], capture_output=True,
                                      timeout=12).returncode == 0
            self.wait(painted, heading, timeout=12)

        with journal() as (base, visits):
            try:
                run(["open", "-a", str(self.app), base + "/start"])
                self.wait(lambda: base + "/editor" in probe("fields", "Address bar"), "redirect destination")
                if not probe("document-fullscreen-state")["full"]:
                    probe("set-fullscreen", "on")
                self.wait(lambda: probe("document-fullscreen-state")["coversDisplay"], "journal native full screen")
                time.sleep(1)
                capture("editor", "Field journal")
                probe("fixture-click")
                # Use the disposable runner clipboard for exact Unicode input.
                run(["pbcopy"], input_text=DRAFT)
                self.key(9, "command")
                saved = "/event/Draft%20saved"
                empty = "/event/Empty%20editor"
                self.wait(lambda: saved in visits, "Unicode paste")
                before = visits.count(empty)
                self.key(6, "command")
                self.wait(lambda: visits.count(empty) > before, "undo paste")
                self.key(9, "command")
                capture("draft", "Draft saved")
                self.key(36)
                capture("review", "Review the journal")
                before = visits.count(saved)
                self.wait(lambda: probe("enabled", "Go back")["enabled"], "Back enabled")
                self.key(33, "command")
                self.wait(lambda: visits.count(saved) > before, "restored mixed-script draft")
                capture("back", "Draft saved")
                self.wait(lambda: probe("enabled", "Go forward")["enabled"], "Forward enabled")
                self.key(30, "command")
                capture("forward", "Review the journal")
                probe("fixture-click")
                capture("received", "Journal received")
                self.key(125, "command")
                capture("end", "End of field notes")
                if any(visits.count(path) != 1 for path in ("/start", "/via", "POST")):
                    raise RuntimeError("Duplicate navigation or submission")
                record(self.out, self.events, "journal_passed", posts=1)
            finally:
                record(self.out, self.events, "journal_visits", visits=visits)
                if probe("document-fullscreen-state")["full"]:
                    probe("exit-document-fullscreen", "off")
                    self.wait(lambda: not probe("document-fullscreen-state")["coversDisplay"], "desktop restored")
                    time.sleep(1)

    def upload_checks(self):
        from everyday_fixture import journal, UPLOAD_NAME, UPLOAD_BYTES, PAIR

        def probe(action, *args):
            return helper_call(self.helper, self.pid, action, *args)

        with journal() as (base, visits), tempfile.TemporaryDirectory() as directory:
            selected = Path(directory) / UPLOAD_NAME
            selected.write_bytes(UPLOAD_BYTES)
            (Path(directory) / "Unselected.txt").write_text("Leave this file alone")
            run(["open", "-a", str(self.app), base + "/attachment"])
            self.wait(lambda: base + "/attachment" in probe("fields", "Address bar"), "attachment URL")
            time.sleep(1)
            for cancel in (True, False):
                probe("fixture-click")
                self.wait(lambda: probe("count", "Open")["count"] == 1, "native upload panel")
                if cancel:
                    self.key(53)
                    self.wait(lambda: "cancelled" in visits, "picker cancellation")
                    if "upload" in visits or "unexpected upload" in visits:
                        raise RuntimeError("Cancelling sent attachment data")
                    continue
                self.key(5, "command,shift")
                self.wait(lambda: probe("focused_text")["count"], "Go to Folder field")
                probe("native-key", str(selected))
                self.key(36)
                self.wait(lambda: probe("enabled", "Open")["enabled"], "synthetic file selected")
                probe("pointer", "Open")
                self.wait(lambda: "upload" in visits, "synthetic attachment bytes")
            time.sleep(0.6)
            image = capture_screenshot(self.out / "screens/kestrel-settings-upload.jpg", quality=92)
            run([str(self.ocr_helper), str(image), "Attachment received"])
            if visits.count("upload") != 1 or "unexpected upload" in visits:
                raise RuntimeError("Unexpected attachment request")
            record(self.out, self.events, "upload_passed", submitted=1, cancelled=1)

            # Select all only inside a new directory containing the synthetic pair.
            pair = Path(directory) / "pair"
            pair.mkdir()
            for name, data in PAIR.items():
                (pair / name).write_bytes(data)
            run(["open", "-a", str(self.app), base + "/attachments"])
            self.wait(lambda: base + "/attachments" in probe("fields", "Address bar"), "multi-file page")
            time.sleep(1)
            probe("fixture-click")
            self.wait(lambda: probe("count", "Open")["count"] == 1, "multi-file panel")
            self.key(5, "command,shift")
            self.wait(lambda: probe("focused_text")["count"], "pair location field")
            probe("native-key", str(pair / next(iter(PAIR))))
            self.key(36)
            self.wait(lambda: probe("enabled", "Open")["enabled"], "first item in pair selected")
            time.sleep(0.5)
            self.key(0, "command")
            time.sleep(0.4)
            probe("pointer", "Open")
            self.wait(lambda: "pair/1" in visits, "second attachment received")
            time.sleep(0.6)
            image = capture_screenshot(self.out / "screens/kestrel-settings-upload-pair.jpg", quality=92)
            run([str(self.ocr_helper), str(image), "Both attachments received"])
            if any(visits.count(name) != 1 for name in ("upload", "pair/0", "pair/1", "cancelled")) or "unexpected upload" in visits:
                raise RuntimeError("Unexpected attachment or cancellation count")
            record(self.out, self.events, "upload_pair_passed", submitted=2)

    def download_checks(self):
        from loopback_fixture import LoopbackServer
        from download_fixture import DownloadFixture, payload, LARGE_PATH, LARGE_SIZE, INTERRUPT_AT
        import hashlib
        import threading

        folder = Path.home() / "Downloads"
        existing = set(folder.glob("kestrel-*.txt"))

        def verify(path, stage):
            stem = "kestrel-" + DownloadFixture.names[path]
            files = [f for f in folder.glob(stem + "*.txt") if f not in existing
                     and not f.is_symlink() and f.is_file()]
            count = 2 if stage == "relaunch" and stem == "kestrel-shelf" else 1
            data = payload(path)
            expected = hashlib.sha256(data).hexdigest()
            matches = [f for f in files if f.stat().st_size == len(data)
                       and hashlib.sha256(f.read_bytes()).hexdigest() == expected]
            if len(files) != count or len(matches) != 1:
                raise RuntimeError(f"{stage}: {len(files)} files and {len(matches)} exact matches for {path}")
            record(self.out, self.events, "download_verified", path=path, stage=stage, sha256=expected)
            return matches[0]

        def check_retry(path, expected_count):
            len_expected = len(payload(path))
            self.wait(lambda: any(row["path"] == path and not row["interrupted"]
                                  and row["written"] == len_expected for row in server.requests),
                      "retry delivered the full response", timeout=20)
            # Retiring the temporary download tab can dismiss its toolbar popover.
            # Reopen only the shelf, never issue a second retry.
            time.sleep(1)
            if not helper_call(self.helper, self.pid, "count", "Clear finished")["count"]:
                helper_call(self.helper, self.pid, "pointer", "Recent downloads")
            self.wait(lambda: helper_call(self.helper, self.pid, "count", "Reveal")["count"] >= expected_count,
                      "completed downloads after retry")
            verify(path, "after-retry")

        def capture(stage, expected):
            time.sleep(0.7)
            image = capture_screenshot(self.out / f"screens/kestrel-settings-transfer-{stage}.jpg", quality=88)
            # Static text is in AXValue. Button names can use AXTitle or
            # AXDescription. Vision may miss the small secondary status line.
            rows = helper_call(self.helper, self.pid, "layout")
            if not any(row.get("onscreen") and expected in (
                    row.get("AXValue"), row.get("AXTitle"), row.get("AXDescription")) for row in rows):
                run([str(self.ocr_helper), str(image), expected], timeout=30)

        def recover_large(server):
            # Start before the other transfers, so no earlier retry control
            # can be mistaken for this fixture in Chromium's download manager.
            url = f"http://127.0.0.1:{server.server_port}" + LARGE_PATH
            run(["open", "-a", str(self.app), url])
            self.wait(lambda: any(row["path"] == LARGE_PATH and row["interrupted"] and
                                  row["written"] == INTERRUPT_AT for row in server.requests),
                      "large transfer interrupted after known prefix")
            time.sleep(4)
            helper_call(self.helper, self.pid, "pointer", "Recent downloads")
            capture("large-interrupted", "Retry")
            self.key(53)
            self.key(12, "command")
            self.wait(lambda: process_id(self.executable) is None, "quit with interrupted transfer")
            boundary = len(server.requests)
            if any(row["start"] + row["written"] > INTERRUPT_AT for row in server.requests[:boundary]):
                raise RuntimeError("Large transfer advanced past the cutoff before restart")

            server.allow_retry.set()
            self.start(extra_args=("--force-renderer-accessibility",))
            helper_call(self.helper, self.pid, "menu_click_path", "Navigate|Downloads…")
            time.sleep(2.5)
            image = self.out / "screens/kestrel-settings-transfer-large-history.jpg"
            capture_screenshot(image, quality=92)
            action = "automatic"
            if not server.requests[boundary:]:
                rows = helper_call(self.helper, self.pid, "layout")
                visible = [row for row in rows if row.get("onscreen")]
                known = any("kestrel-large.txt" in row.get(field, "")
                            for row in visible for field in ("AXValue", "AXTitle", "AXDescription"))
                buttons = [label for label in ("Resume", "Retry")
                           if any(row.get("AXRole") == "AXButton" and row.get("AXEnabled") == "1"
                                  and label in (row.get("AXTitle"), row.get("AXDescription"))
                                  for row in visible)]
                if known and len(buttons) == 1:
                    action = buttons[0]
                    helper_call(self.helper, self.pid, "pointer", action)
                elif not server.requests[boundary:]:
                    # Chromium can discard an interrupted transfer on quit.
                    # Only repeat this explicit loopback GET, never arbitrary history.
                    action = "fresh-GET"
                    run(["open", "-a", str(self.app), url])

            def completed():
                return any(f not in existing and not f.is_symlink() and f.is_file()
                           and f.stat().st_size == LARGE_SIZE for f in folder.glob("kestrel-large*.txt"))

            self.wait(completed, "large transfer recovered after restart", timeout=40)
            time.sleep(0.8)
            file = verify(LARGE_PATH, "recovered")
            rows = [row for row in server.requests[boundary:] if row["path"] == LARGE_PATH]
            if not rows or any(row["interrupted"] for row in rows):
                raise RuntimeError("No successful large transfer after restart")
            first = rows[0]
            if first["status"] == 206 and first["start"] > 0:
                if first["start"] > INTERRUPT_AT or not first["requested"]:
                    raise RuntimeError("Invalid range after restart")
                mode = "range-resume" if all(row["start"] > 0 for row in rows) else "range-then-retry"
            elif first["start"] == 0:
                mode = "retry-from-zero"
            else:
                raise RuntimeError("Unexpected transfer after restart")
            if "com.apple.quarantine" not in run(["/usr/bin/xattr", str(file)]).splitlines():
                raise RuntimeError("Recovered file lacks the quarantine marker")
            record(self.out, self.events, "download_restart_passed", cutoff=INTERRUPT_AT,
                   size=LARGE_SIZE, recovery_action=action, mode=mode, requests=rows, quarantine=True)
            server.allow_retry.clear()
            # Keep the ordinary shelf and picker tests on their original launch flags.
            self.key(12, "command")
            self.wait(lambda: process_id(self.executable) is None, "quit after recovery")
            self.start()

        with LoopbackServer(("127.0.0.1", 0), DownloadFixture) as server:
            server.delay = 0.09
            server.allow_retry = threading.Event()
            server.requests = []
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                self.activate()
                if os.getenv("KESTREL_EVERYDAY_ONLY") == "true":
                    recover_large(server)
                run(["open", "-a", str(self.app), f"http://127.0.0.1:{server.server_port}/sample.txt"])
                time.sleep(2)
                helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                capture("progress", "Pause")
                helper_call(self.helper, self.pid, "pointer", "Pause")
                capture("paused", "Resume")
                helper_call(self.helper, self.pid, "pointer", "Resume")
                self.wait(lambda: helper_call(self.helper, self.pid, "count", "Reveal")["count"],
                          "completed shelf row", timeout=35)
                capture("completed", "Reveal")
                original = verify("/sample.txt", "pause-resume")
                quarantine = "com.apple.quarantine" in run(["/usr/bin/xattr", str(original)]).splitlines()
                record(self.out, self.events, "download_quarantine", present=quarantine)
                self.key(53)
                receiver = self.out / "file-receiver"
                run(["swiftc", str(Path(__file__).with_name("macos-file-drop.swift")), "-o", str(receiver)], timeout=60)
                with subprocess.Popen([str(receiver)], stdout=subprocess.PIPE, text=True) as drop:
                    time.sleep(1)
                    try:
                        # Launching a helper can dismiss a transient SwiftUI popover.
                        # Establish the destination first, then open the source.
                        self.activate()
                        if not helper_call(self.helper, self.pid, "count", "Reveal")["count"]:
                            helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                        capture("before-drag", "Reveal")
                        helper_call(self.helper, self.pid, "drop-file")
                        message, _ = drop.communicate(timeout=6)
                        if "received" not in message:
                            self.errors.append("No file URL received by the external app")
                    except Exception as error:
                        self.errors.append(f"External file drag: {error}")
                    finally:
                        if drop.poll() is None:
                            drop.terminate()
                if not helper_call(self.helper, self.pid, "count", "Reveal")["count"]:
                    helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                    time.sleep(0.6)
                helper_call(self.helper, self.pid, "pointer", "Reveal")
                time.sleep(1.5)
                capture_screenshot(self.out / "screens/kestrel-settings-transfer-finder.jpg", quality=88)
                self.activate()
                self.key(53)
                # Move only the byte-verified fixture. Never replace another file.
                parked = folder / (".kestrel-held-" + uuid.uuid4().hex)
                os.link(original, parked)
                original.unlink()
                try:
                    helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                    capture("moved", "File unavailable")
                    if helper_call(self.helper, self.pid, "count", "Reveal")["count"]:
                        raise RuntimeError("Missing file still offers Reveal")
                    self.key(53)
                finally:
                    os.link(parked, original)
                    parked.unlink()
                if ("com.apple.quarantine" in run(["/usr/bin/xattr", str(original)]).splitlines()) != quarantine:
                    raise RuntimeError("Quarantine state changed during shelf actions")
                verify("/sample.txt", "returned")
                run(["open", "-a", str(self.app), f"http://127.0.0.1:{server.server_port}/cancel.txt"])
                time.sleep(2)
                helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                capture("second", "Pause")
                helper_call(self.helper, self.pid, "pointer", "Clear finished")
                capture("active-after-clear", "Cancel")
                helper_call(self.helper, self.pid, "pointer", "Cancel")
                capture("cancelled", "Cancelled")
                helper_call(self.helper, self.pid, "pointer", "Clear finished")
                capture("cleared", "No downloads this session")
                self.key(53)
                base = f"http://127.0.0.1:{server.server_port}"
                for path in ["/parallel.txt", "/retry.txt"]:
                    run(["open", "-a", str(self.app), base + path])
                    time.sleep(0.5)
                time.sleep(4)
                helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                capture("parallel", "Reveal")
                capture("interruption", "Retry")
                server.allow_retry.set()
                helper_call(self.helper, self.pid, "pointer", "Retry")
                check_retry("/retry.txt", 2)
                capture("retried", "Reveal")
                self.key(53)
                # Change the representation while the transfer is interrupted.
                # This server ignores Range and must replace every old byte.
                server.allow_retry.clear()
                run(["open", "-a", str(self.app), base + "/changed.txt"])
                time.sleep(4)
                helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                capture("changed-interrupted", "Retry")
                server.allow_retry.set()
                helper_call(self.helper, self.pid, "pointer", "Retry")
                check_retry("/changed.txt", 3)
                versions = [row for row in server.requests if row["path"] == "/changed.txt"]
                if (not any(r["interrupted"] for r in versions) or versions[-1]["interrupted"]
                        or versions[-1]["status"] != 200 or versions[-1]["start"] != 0):
                    raise RuntimeError("Missing interrupted and replacement responses")
                self.key(53)
                run(["open", "-a", str(self.app), base + "/duplicate.txt"])
                # Chromium reserves a zero-byte destination before the download
                # completes. Quitting on filename creation cancels that transfer.
                duplicate = payload("/duplicate.txt")
                def duplicate_finished():
                    targets = set(folder.glob("kestrel-shelf*.txt")) - existing - {original}
                    return len(targets) == 1 and any(
                        not f.is_symlink() and f.is_file() and f.stat().st_size == len(duplicate)
                        and f.read_bytes() == duplicate for f in targets)
                self.wait(duplicate_finished, "complete duplicate at a distinct destination")
                self.key(12, "command")
                self.wait(lambda: process_id(self.executable) is None, "quit after completed downloads")
                self.start()
                time.sleep(1)
                helper_call(self.helper, self.pid, "pointer", "Recent downloads")
                capture("fresh-shelf", "No downloads this session")
                self.key(53)
                helper_call(self.helper, self.pid, "menu_click_path", "Navigate|Downloads…")
                time.sleep(2.5)
                capture("history", "kestrel-retry.txt")
                if verify("/sample.txt", "relaunch") != original:
                    raise RuntimeError("The duplicate transfer replaced the original file")
                for path in ("/duplicate.txt", "/parallel.txt", "/retry.txt", "/changed.txt"):
                    verify(path, "relaunch")
                if set(folder.glob("kestrel-cancel*.txt")) - existing:
                    raise RuntimeError("Cancelled transfer produced a completed file")
            finally:
                server.shutdown()
                record(self.out, self.events, "download_requests", requests=server.requests)

    def media_checks(self):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading
        events = []
        cold = {}
        import base64
        fixtures = Path(__file__).parent / "fixtures"
        video = (fixtures / "automatic-video.html").read_bytes().replace(
            b"KESTREL_CLIP", base64.b64encode((fixtures / "kestrel.webm").read_bytes()))

        class Player(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/event/"):
                    parts = self.path.split("?", 1)[0].split("/")[2:]
                    if len(parts) == 2:
                        case, name = parts
                        cold.setdefault(case, []).append(
                            {"event": name, "t_ms": round(time.monotonic() * 1000, 1)})
                    elif parts:
                        events.append(parts[-1])
                content = video if self.path.startswith("/video") else b"<title>Other page</title><h1>Other page</h1>"
                if self.path == "/seek":
                    content = b"""<title>Seek test</title><audio controls preload="auto"></audio>
                    <script>
                    const player = document.querySelector('audio');
                    player.onseeked = () => fetch('/event/position-' + Math.round(player.currentTime));
                    player.oncanplay = () => fetch('/event/seek-ready');
                    fetch('/silence.wav').then(r => r.blob()).then(data => player.src = URL.createObjectURL(data));
                    </script>"""
                if self.path == "/silence.wav":
                    import io, wave
                    audio = io.BytesIO()
                    with wave.open(audio, "wb") as wav:
                        wav.setparams((1, 2, 8000, 0, "NONE", ""))
                        wav.writeframes(bytes(30 * 8000 * 2))
                    self.send_response(200)
                    self.send_header("Content-Type", "audio/wav")
                    self.end_headers()
                    self.wfile.write(audio.getvalue())
                    return
                if self.path == "/embed":
                    content = b'<iframe src="/video?child" style="position:fixed;inset:0;width:100vw;height:100vh;border:0"></iframe>'
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write(content)

        def screen(name):
            time.sleep(1.3)
            capture_screenshot(self.out / f"screens/kestrel-settings-video-{name}.jpg", quality=88)

        bundle = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
        fixture = self.out / "video.plist"
        report = {}
        with LoopbackServer(("127.0.0.1", 0), Player) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            base = f"http://127.0.0.1:{server.server_port}"

            def open_path(path):
                run(["open", "-a", str(self.app), base + path])

            def command(path):
                helper_call(self.helper, self.pid, "menu_click_path", path)

            def start_video(path):
                events.clear()
                open_path(path)
                self.wait(lambda: "ready" in events, "video ready")
                helper_call(self.helper, self.pid, "fixture-click")
                self.wait(lambda: "playing" in events, "video starts")
                if path == "/video":
                    # Playback can begin before the first two-second probe,
                    # especially while a cold Chromium process is starting.
                    self.wait(lambda: any("Playing audio" in row["AXValue"] and
                                          "Kestrel video" in (row["AXDescription"] + row["AXTitle"])
                                          for row in helper_call(self.helper, self.pid, "layout")),
                              "browser detected playback on the video tab", timeout=12)
                else:
                    time.sleep(2.4)

            def check(stage, expected):
                screen(prefix + stage)
                actual = [e for e in events if e.endswith("pictureinpicture")]
                report[prefix + stage] = list(events)
                if actual != expected:
                    self.errors.append(f"{prefix}{stage}: expected {expected}, saw {actual}")

            def cold_events(case_id):
                return list(cold.get(case_id, []))

            def cold_wait(case_id, predicate, description, timeout=15, interval=0.01):
                deadline = time.monotonic() + timeout
                while time.monotonic() < deadline:
                    if predicate(cold_events(case_id)):
                        return
                    time.sleep(interval)
                raise RuntimeError(f"Timed out waiting for {description}")

            def pip_events(case_id):
                return [row["event"] for row in cold_events(case_id)
                        if row["event"].endswith("pictureinpicture")]

            def parse_trace(path):
                if not path.exists():
                    return [], []
                raw = path.read_text(errors="replace")
                lines = [line for line in raw.splitlines() if line.startswith("KESTREL_MEDIA ")]
                rows = []
                for line in lines:
                    fields = {}
                    for token in line.split()[1:]:
                        if "=" in token:
                            key, value = token.split("=", 1)
                            fields[key] = value
                    rows.append(fields)
                return lines, rows

            def trace_time(row):
                try:
                    return float(row.get("t_ms", ""))
                except ValueError:
                    return None

            def run_cold_case(tab, window, repeat=1, repeats=1):
                attempts = []
                for attempt in range(1, 3):
                    self.close()
                    case_id = f"cold-{int(tab)}{int(window)}-{attempt}-{uuid.uuid4().hex[:6]}"
                    trace_path = self.out / f"video-trace-{case_id}.log"
                    fixture.write_bytes(plistlib.dumps({"kestrel.tabs.restoreOnLaunch": True,
                        "kestrel.tabs.session.v1": b"", "kestrel.video.tab": tab, "kestrel.video.window": window}))
                    run(["swift", str(Path(__file__).with_name("seed-macos-preferences.swift")), bundle, str(fixture)])
                    self.start(stderr_path=trace_path)
                    order = ["tab", "window"] if (tab or not window) else ["window", "tab"]
                    open_path(f"/video?case={case_id}")
                    cold_wait(case_id, lambda rows: any(r["event"] == "ready" for r in rows), "cold video ready")
                    helper_call(self.helper, self.pid, "fixture-click")
                    cold_wait(case_id, lambda rows: any(r["event"] == "first-playing" for r in rows),
                              "first playing event", interval=0.005)
                    trigger_ms = next(r["t_ms"] for r in cold_events(case_id) if r["event"] == "first-playing")
                    switch_sent = {}
                    # Switch immediately: no screenshot or accessibility query
                    # may run between the first playing event and this command.
                    if order[0] == "tab":
                        switch_sent["tab"] = round(time.monotonic() * 1000, 1)
                        open_path("/second")
                        switch_sent["tab_complete"] = round(time.monotonic() * 1000, 1)
                    else:
                        switch_sent["window"] = round(time.monotonic() * 1000, 1)
                        run(["open", "-a", "Finder", str(self.out)])
                        switch_sent["window_complete"] = round(time.monotonic() * 1000, 1)
                    cumulative = []
                    stages = []

                    def wait_for(expected, timeout=5.0):
                        deadline = time.monotonic() + timeout
                        while time.monotonic() < deadline:
                            actual = pip_events(case_id)
                            if actual == expected or actual != expected[:len(actual)]:
                                return
                            time.sleep(0.02)

                    def record(name, expected, shot=True):
                        actual = pip_events(case_id)
                        stages.append({"stage": name, "expected": list(expected), "actual": actual})
                        if actual != expected:
                            self.errors.append(f"{case_id} {name}: expected {expected}, saw {actual}")
                        if shot:
                            screen(f"{case_id}-{name}")

                    def tab_round():
                        nonlocal cumulative
                        cumulative += [enter] if tab else []
                        if tab:
                            wait_for(cumulative)
                            record("tab", cumulative, shot=False)
                            # Fast return: leave as soon as entry is observed.
                            command("File|Close Tab")
                            cumulative.append(leave)
                            wait_for(cumulative)
                            record("tab-return", cumulative)
                        else:
                            time.sleep(2.6)
                            record("tab", cumulative)
                            command("File|Close Tab")
                            time.sleep(2.6)
                            record("tab-return", cumulative)

                    def window_round():
                        nonlocal cumulative
                        cumulative += [enter] if window else []
                        if window:
                            wait_for(cumulative)
                            record("window", cumulative, shot=False)
                            # Fast return: reactivate as soon as entry is observed.
                            self.activate()
                            cumulative.append(leave)
                            wait_for(cumulative)
                            record("window-return", cumulative)
                        else:
                            time.sleep(2.6)
                            record("window", cumulative)
                            self.activate()
                            time.sleep(2.6)
                            record("window-return", cumulative)

                    if order[0] == "tab":
                        tab_round()
                        run(["open", "-a", "Finder", str(self.out)])
                        window_round()
                    else:
                        window_round()
                        open_path("/second")
                        tab_round()
                    case_events = [row["event"] for row in cold_events(case_id)]
                    if tab or window:
                        transitions = sum(1 for name in case_events if name in (enter, leave))
                        if case_events.count("captions-showing") < transitions or "captions-disabled" in case_events:
                            self.errors.append(f"{case_id}: caption state changed during automatic PiP")
                    trace_lines, trace_rows = parse_trace(trace_path)
                    page_hidden = [r["t_ms"] for r in cold_events(case_id)
                                   if r["event"] == "hidden" and r["t_ms"] >= trigger_ms - 1]
                    app_focus = []
                    probe_times = []
                    for row in trace_rows:
                        t = trace_time(row)
                        if t is None or t < trigger_ms - 1:
                            continue
                        if row.get("event") == "selectionChanged":
                            app_focus.append(t)
                        elif row.get("event") == "documentActivityChanged" and row.get("visible") == "0":
                            app_focus.append(t)
                        elif row.get("event") in ("sampleMedia", "requestAutomaticVideo") \
                                and row.get("result") == "probe_begin":
                            probe_times.append(t)
                    focus_loss_ms = min(app_focus) if app_focus else (min(page_hidden) if page_hidden else None)
                    first_probe_ms = min(probe_times) if probe_times else None
                    late = (first_probe_ms is not None and focus_loss_ms is not None
                            and focus_loss_ms > first_probe_ms)
                    attempts.append({
                        "case": case_id,
                        "attempt": attempt,
                        "repeat": repeat,
                        "tab": tab,
                        "window": window,
                        "events": [row["event"] for row in cold_events(case_id)],
                        "timeline": cold_events(case_id),
                        "stages": stages,
                        "trigger_ms": trigger_ms,
                        "switch_sent_ms": switch_sent,
                        "page_hidden_ms": min(page_hidden) if page_hidden else None,
                        "app_focus_loss_ms": min(app_focus) if app_focus else None,
                        "focus_loss_ms": focus_loss_ms,
                        "focus_loss_after_trigger_ms": round(focus_loss_ms - trigger_ms, 1)
                            if focus_loss_ms is not None else None,
                        "first_probe_ms": first_probe_ms,
                        "probe_after_trigger_ms": round(first_probe_ms - trigger_ms, 1)
                            if first_probe_ms is not None else None,
                        "late": late,
                        "trace": trace_lines,
                    })
                    if not late or attempt == 2:
                        break
                key = f"cold-{int(tab)}{int(window)}" if repeats == 1 else f"r{repeat}-cold-{int(tab)}{int(window)}"
                report[key] = {
                    "tab": tab,
                    "window": window,
                    "repeat": repeat,
                    "late": attempts[-1]["late"],
                    "attempts": attempts,
                }

            enter, leave = "enterpictureinpicture", "leavepictureinpicture"
            repeats = max(1, int(os.getenv("KESTREL_MEDIA_REPEATS", "1")))
            try:
                for repeat in range(1, repeats + 1):
                    repeat_prefix = "" if repeats == 1 else f"r{repeat}-"
                    for tab, window in [(True, True), (True, False), (False, True), (False, False)]:
                        self.close()
                        prefix = repeat_prefix + ("" if tab and window else f"{int(tab)}{int(window)}-")
                        fixture.write_bytes(plistlib.dumps({"kestrel.tabs.restoreOnLaunch": True,
                            "kestrel.tabs.session.v1": b"", "kestrel.video.tab": tab, "kestrel.video.window": window}))
                        run(["swift", str(Path(__file__).with_name("seed-macos-preferences.swift")), bundle, str(fixture)])
                        self.start(stderr_path=self.out / f"video-trace-settled-{prefix or 'default'}.log")
                        start_video("/video")
                        if not tab and not window:
                            pauses = events.count("pause")
                            command("Navigate|Playback|Play or Pause")
                            self.wait(lambda: events.count("pause") > pauses, "pause from menu")
                            count = events.count("playing")
                            command("Navigate|Playback|Play or Pause")
                            self.wait(lambda: events.count("playing") > count, "resume from menu")
                        screen(prefix + "playing")
                        open_path("/second")
                        check("tab", [enter] if tab else [])
                        if not tab and not window:
                            command("Tabs|Sleep Inactive Tabs")
                            time.sleep(2)
                        command("File|Close Tab")
                        pair = [enter, leave] if tab else []
                        check("return", pair)
                        if not tab and not window and ("frozen" in events or events.count("ready") != 1):
                            self.errors.append("Playing tab froze or reloaded during Sleep Inactive Tabs")
                        run(["open", "-a", "Finder", str(self.out)])
                        check("window", pair + ([enter] if window else []))
                        self.activate()
                        expected = pair + ([enter, leave] if window else [])
                        check("active", expected)
                        if tab and window:
                            if events.count("captions-showing") < 4 or "captions-disabled" in events:
                                self.errors.append("video: caption state changed during automatic PiP")
                            helper_call(self.helper, self.pid, "fixture-click")
                            self.wait(lambda: events[-1:] == ["pause"], "user pauses video")
                            open_path("/paused")
                            check("paused", expected)
                            start_video("/video?manual")
                            helper_call(self.helper, self.pid, "fixture-click")
                            self.wait(lambda: enter in events, "page-managed video")
                            open_path("/manual-other")
                            check("manual-away", [enter])
                            command("File|Close Tab")
                            check("manual-return", [enter])
                            helper_call(self.helper, self.pid, "fixture-click")
                            self.wait(lambda: leave in events, "page closes its own player")
                            command("Tabs|Move Tab to Left Split")
                            time.sleep(1)
                            command("Tabs|Next Tab")
                            check("split", [enter, leave])
                            command("Tabs|Separate Split View")
                            start_video("/embed")
                            open_path("/away-from-embedded")
                            check("embedded", [])
                    # Cold-start replay: switch on the first playing event in a
                    # fresh process per preference pair, with case-tagged events.
                    for tab, window in [(True, True), (True, False), (False, True), (False, False)]:
                        run_cold_case(tab, window, repeat, repeats)
                # Use a fixed-duration local clip so that exact seeks are
                # independent of the short looping MediaRecorder fixture.
                events.clear()
                open_path("/seek")
                self.wait(lambda: "seek-ready" in events, "seekable audio")
                time.sleep(2.5)
                for label, position in [("Forward", 10), ("Back", 0)]:
                    command(f"Navigate|Playback|{label} 10 Seconds")
                    self.wait(lambda: f"position-{position}" in events, label + " seek")
                    screen("seek-" + label)
                report["seek"] = list(events)
                start_video("/video?fullscreen")
                self.wait(lambda: "inline" in events, "return from fullscreen")
                report["fullscreen"] = list(events)
                if "fullscreen" not in events or enter in events:
                    self.errors.append("Unexpected fullscreen events " + str(events))
            finally:
                write_json(self.out / "video-events.json", report)
                server.shutdown()

    def upgrade_checks(self):
        """Verify four launches of the checksum-verified preview and candidate."""
        from session_snapshot import compare_sessions

        previous = os.environ.get("KESTREL_UPGRADE_FROM")
        if not previous:
            record(self.out, self.events, "upgrade_checks_skipped", reason="no verified preview")
            return
        preview = Path(previous)
        if not (preview / "Contents/Info.plist").is_file():
            raise RuntimeError("Missing verified preview bundle")
        current = self.app
        prefs = str(Path(__file__).with_name("seed-macos-preferences.swift"))
        bundle = plistlib.loads((current / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
        profile_suite = bundle + ".profile.12121212-1212-4212-8212-121212121212"
        pin_id = str(uuid.uuid4()).upper()
        page_id = str(uuid.uuid4()).upper()
        pin = {"page": {"id": pin_id, "title": "Upgrade", "urlString": "https://example.com/"}}
        page = {"id": page_id, "address": "https://example.org/"}
        session = {"pages": [page], "selected": page_id, "sidebar": True, "pairs": []}
        original_bookmark = {"id": str(uuid.uuid4()), "title": "Original bookmark",
                             "urlString": "https://example.org/original"}
        profile_bookmark = {"id": str(uuid.uuid4()), "title": "Separate profile bookmark",
                            "urlString": "https://example.net/profile"}
        edited_bookmark = {**original_bookmark, "title": "Edited bookmark"}
        unsupported = b'{"future":true}'

        def bundle_info(path):
            info = plistlib.loads((path / "Contents/Info.plist").read_bytes())
            if info["CFBundleIdentifier"] != bundle or info["CFBundleExecutable"] != self.executable:
                raise RuntimeError("Incompatible preview identity")
            return info["CFBundleShortVersionString"]

        baseline_version = bundle_info(preview)
        candidate_version = bundle_info(current)
        record(self.out, self.events, "upgrade_baseline_identified", path=str(preview.resolve()),
               bundle=bundle, version=baseline_version, candidate=candidate_version)

        def seed(values, suite=bundle):
            fixture = self.out / ("upgrade-profile.plist" if suite != bundle else "upgrade.plist")
            fixture.write_bytes(plistlib.dumps(values))
            run(["swift", prefs, suite, str(fixture)], timeout=60)

        def exported(suite=bundle):
            path = self.out / ("upgrade-profile-export.plist" if suite != bundle else "upgrade-export.plist")
            path.unlink(missing_ok=True)
            run(["swift", prefs, suite, "--export", str(path)], timeout=60)
            return plistlib.loads(path.read_bytes())

        def bookmarks(values):
            return json.loads(values["kestrel.browser.bookmarks.v1"])

        def check_stage(stage, restore, edited, values):
            saved_pins = json.loads(values["Kestrel.tabs.pinned.v1"])
            if saved_pins != [pin]:
                raise RuntimeError(f"{stage} lost or changed the original shortcut")
            expected_bookmark = edited_bookmark if edited else original_bookmark
            if bookmarks(values) != [expected_bookmark]:
                raise RuntimeError(f"{stage} lost the expected bookmark")
            if values.get("kestrel.future.unsupported.v1") != unsupported:
                raise RuntimeError(f"{stage} discarded unsupported data")
            if bool(values.get("kestrel.tabs.restoreOnLaunch", False)) != restore:
                raise RuntimeError(f"{stage} changed the restoration preference")
            if stage in ("upgrade", "rollback", "return") and not values.get("kestrel.video.window"):
                raise RuntimeError(f"{stage} lost the media preference")
            if restore and stage != "baseline":
                saved = json.loads(values["kestrel.tabs.session.v1"])
                compare_sessions(session, saved)
            elif not restore and values.get("kestrel.tabs.session.v1") not in (None, b""):
                raise RuntimeError(f"{stage} saved a session while restoration was disabled")
            other = exported(profile_suite)
            if bookmarks(other) != [profile_bookmark]:
                raise RuntimeError(f"{stage} changed the separate profile bookmark")

        try:
            for restore in (True, False):
                label = "restore" if restore else "optout"
                self.close()
                baseline = {"Kestrel.tabs.pinned.v1": json.dumps([pin]).encode(),
                            "kestrel.browser.bookmarks.v1": json.dumps([original_bookmark]).encode(),
                            "kestrel.tabs.restoreOnLaunch": restore,
                            "kestrel.future.unsupported.v1": unsupported}
                # The seed helper merges keys, so the opt-out pass must overwrite
                # the session archived by the preceding restore-mode pass.
                baseline["kestrel.tabs.session.v1"] = (json.dumps(session).encode()
                                                       if restore else b"")
                seed(baseline)
                seed({"kestrel.browser.bookmarks.v1": json.dumps([profile_bookmark]).encode()}, profile_suite)
                check_stage("baseline", restore, False, exported())
                for stage, path in [("baseline", preview), ("upgrade", current),
                                    ("rollback", preview), ("return", current)]:
                    self.app = path
                    version = bundle_info(path)
                    if stage == "upgrade":
                        check_stage("before-edit", restore, False, exported())
                        seed({"kestrel.browser.bookmarks.v1": json.dumps([edited_bookmark]).encode()})
                    if stage == "upgrade" and restore:
                        seed({"kestrel.tabs.session.v1": json.dumps(session).encode(),
                              "kestrel.video.window": True})
                    elif stage == "upgrade":
                        seed({"kestrel.video.window": True})
                    self.start()
                    time.sleep(2)
                    process = run(["ps", "-p", str(self.pid), "-o", "command="])
                    if str(path.resolve()) not in process:
                        raise RuntimeError(f"{label}/{stage} started a different bundle")
                    capture_screenshot(
                        self.out / f"screens/kestrel-settings-upgrade-{label}-{stage}.jpg", quality=88)
                    self.key(12, "command")
                    self.wait(lambda: process_id(self.executable) is None, f"{label}/{stage} quit")
                    check_stage(stage, restore, stage in ("upgrade", "rollback", "return"), exported())
                    record(self.out, self.events, "upgrade_stage_passed", mode=label, stage=stage,
                           version=version, bundle=str(path.resolve()))
                record(self.out, self.events, f"upgrade_{label}_passed", stages=4,
                       pin_id=pin_id, bookmark_id=original_bookmark["id"])
        finally:
            self.app = current
        record(self.out, self.events, "upgrade_rehearsal_passed", modes=2, stages=8)

    def audio_checks(self):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading
        played = []
        page = (Path(__file__).parent / "fixtures/tab-audio.html").read_bytes()

        class Audio(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/played/"):
                    played.append(self.path.split("/")[-1])
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write(page)

        def screen(name):
            time.sleep(1)
            capture_screenshot(self.out / f"screens/kestrel-settings-audio-{name}.jpg", quality=88)

        def check_status(stage, music):
            # AX can expose the same SwiftUI value through multiple owners.
            # Check each named tab in one snapshot, including the selected pin.
            expected = {"Music": {music}, "Pinned tab: Radio": {"Playing audio"}}
            for _ in range(8):
                states = {name: set() for name in expected}
                for row in helper_call(self.helper, self.pid, "layout"):
                    for name in expected:
                        if name in (row["AXDescription"], row["AXTitle"]) and row["AXValue"] in ("Playing audio", "Muted"):
                            states[name].add(row["AXValue"])
                if states == expected:
                    return
                time.sleep(0.25)
            self.errors.append(f"Audio {stage} expected {expected}, found {states}")

        self.close()
        bundle = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
        with LoopbackServer(("127.0.0.1", 0), Audio) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                base = f"http://127.0.0.1:{server.server_port}"
                fixture = self.out / "audio.plist"
                pins = [{"page": {"id": str(uuid.uuid4()), "title": "Radio", "urlString": base + "/Radio"}}]
                fixture.write_bytes(plistlib.dumps({"Kestrel.tabs.pinned.v1": json.dumps(pins).encode(),
                                                   "kestrel.tabs.session.v1": b""}))
                run(["swift", str(Path(__file__).with_name("seed-macos-preferences.swift")), bundle, str(fixture)])
                self.start()
                run(["open", "-a", str(self.app), base + "/Music"])
                time.sleep(1.6)
                helper_call(self.helper, self.pid, "fixture-click")
                self.wait(lambda: "Music" in played, "ordinary tab playback")
                time.sleep(2.4)
                screen("ordinary")
                helper_call(self.helper, self.pid, "pointer", "Pinned tab: Radio")
                time.sleep(1)
                screen("pin")
                helper_call(self.helper, self.pid, "fixture-click")
                self.wait(lambda: "Radio" in played, "pinned playback")
                time.sleep(2.4)
                screen("two")
                check_status("two", "Playing audio")
                helper_call(self.helper, self.pid, "toggle-audio", "Music")
                screen("muted")
                check_status("muted", "Muted")
                helper_call(self.helper, self.pid, "toggle-audio", "Music")
                screen("restored")
                check_status("restored", "Playing audio")
            finally:
                server.shutdown()

    def draft_checks(self):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading
        visits = []

        class Draft(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                visits.append(self.path)
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write(b"""<title>Writing</title>
                <textarea style="width:98vw;height:90vh">Draft</textarea>
                <script>
                const field=document.querySelector('textarea')
                field.onclick=()=>{
                  field.value='Marigold draft'
                  window.onbeforeunload=e=>{e.preventDefault();e.returnValue=''}
                  fetch('/edit')
                }
                </script>""")

        self.close()
        self.start()
        with LoopbackServer(("127.0.0.1", 0), Draft) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                for i in range(3):
                    run(["open", "-a", str(self.app), f"http://127.0.0.1:{server.server_port}/draft"])
                    time.sleep(1.6)
                    if i == 0:
                        helper_call(self.helper, self.pid, "fixture-click")
                        self.wait(lambda: "/edit" in visits, "edit draft")
                helper_call(self.helper, self.pid, "menu_click_path", "Tabs|Clean Up Tabs…")
                time.sleep(0.8)
                helper_call(self.helper, self.pid, "pointer", "Select all")
                time.sleep(0.5)
                helper_call(self.helper, self.pid, "pointer", "Close selected (2)")
                time.sleep(1.2)
                image = capture_screenshot(self.out / "screens/kestrel-settings-stay.jpg", quality=88)
                run([str(self.ocr_helper), str(image), "Stay"])
                helper_call(self.helper, self.pid, "choose-stay", str(image))
                time.sleep(1)
                image = capture_screenshot(self.out / "screens/kestrel-settings-draft.jpg", quality=88)
                run([str(self.ocr_helper), str(image), "Marigold draft"])
            finally:
                server.shutdown()
                if process_id(self.executable) == self.pid:
                    run(["kill", "-KILL", str(self.pid)])
                    self.wait(lambda: process_id(self.executable) is None, "discard test-only draft")

    def window_checks(self):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading

        class Document(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                title = "Marigold" if self.path == "/one" else "Bluebird"
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write(f"<title>{title}</title><h1>{title}</h1>".encode())

        def screen(stage, expected):
            time.sleep(1.6)
            image = capture_screenshot(self.out / f"screens/kestrel-settings-windows-{stage}.jpg", quality=88)
            run([str(self.ocr_helper), str(image), expected], timeout=30)

        self.close()
        self.start()
        with LoopbackServer(("127.0.0.1", 0), Document) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                base = f"http://127.0.0.1:{server.server_port}"
                run(["open", "-a", str(self.app), base + "/one"])
                screen("first", "Marigold")
                helper_call(self.helper, self.pid, "menu_click_path", "Tabs|Move Tab to Left Split")
                time.sleep(1)
                self.key(45, "command")
                time.sleep(1)
                run(["open", "-a", str(self.app), base + "/two"])
                screen("second", "Bluebird")
                helper_call(self.helper, self.pid, "close-document")
                screen("remaining", "Marigold")
                helper_call(self.helper, self.pid, "menu_click_path", "File|Reopen Closed Window")
                screen("reopened", "Bluebird")
            finally:
                server.shutdown()

    def power_mode_checks(self):
        """Drive native menu items, then count page callbacks without a UI overlay."""
        from loopback_fixture import LoopbackServer
        import http.server
        import threading
        import statistics
        rates = []
        events = []
        medians = {}

        class Page(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/event/"):
                    events.append(self.path[7:])
                    self.send_response(204)
                    self.end_headers()
                    return
                if self.path in ("/form", "/idle"):
                    name = self.path[1:]
                    self.send_response(200)
                    self.send_header("Content-Type", "text/html")
                    self.end_headers()
                    form = "<textarea>Protected draft</textarea>" if name == "form" else ""
                    self.wfile.write(f"""<title>Test {name}</title><h1>Test {name}</h1>{form}
                    <script>
                    let frozen = 0;
                    document.addEventListener('freeze', () => frozen++);
                    document.addEventListener('resume', () => fetch('/event/{name}-resume-' + frozen));
                    fetch('/event/{name}-ready');
                    </script>""".encode())
                    return
                if self.path.startswith("/frames/"):
                    rates.append(float(self.path.rsplit("/", 1)[1]))
                    self.send_response(204)
                    self.end_headers()
                    return
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write(b"""<!doctype html><title>Power modes</title>
                <style>body{background:#e7eff6;font:24px system-ui;color:#15374f;margin:10%;min-height:300vh}
                div{background:#228878;height:60px;width:60px;border-radius:50%}</style>
                <h1>Frame cadence</h1><div></div><p></p><script>
                let resetting=false;
                addEventListener('scrollend', () => {
                  if (scrollY>0 && !resetting) {
                    resetting=true;
                    scrollTo(0,0);
                  } else if (scrollY===0 && resetting) {
                    resetting=false;
                    fetch('/event/scroll-returned');
                  }
                });
                let start, n=0;
                function tick(t) {
                  if(start===undefined) start=t;
                  document.querySelector('div').style.transform='translateX('+(t%2000)/5+'px)';
                  if(t-start>=1000) {
                    const rate=(1000*n/(t-start)).toFixed(1);
                    document.querySelector('p').textContent=rate+' frames per second';
                    fetch('/frames/'+rate,{cache:'no-store'});
                    n=0; start=t;
                  }
                  ++n; requestAnimationFrame(tick);
                }
                requestAnimationFrame(tick);
                </script>""")

        def helper(*args):
            return helper_call(self.helper, self.pid, *args)

        def measure(choice):
            self.wait(lambda: len(rates) >= 7, "seven visible frame samples for " + choice)
            samples = rates[-5:]
            medians[choice] = statistics.median(samples)
            record(self.out, self.events, "power_mode_frames", choice=choice, samples=samples,
                   median=statistics.median(samples))
            capture_screenshot(self.out / f"screens/kestrel-settings-mode-{choice}.jpg", quality=88)

        def observed(choice):
            lines = trace.read_text(errors="replace").splitlines()
            return next((line for line in reversed(lines) if line.startswith("KESTREL_POWER choice=" + choice + " ")), None)

        def select(choice, label):
            helper("menu_click_path", "Tabs|Power Mode|" + label)
            line = self.wait(lambda: observed(choice), "native mode " + choice)
            record(self.out, self.events, "power_choice", state=line)
            if choice != "automatic" and "effective=" + choice + " " not in line:
                raise RuntimeError("Power override did not take effect")
            rates.clear()
            measure(choice)
            if choice in ("pluggedIn", "battery", "ultra"):
                self.power_sample("animation-" + choice)
                check_wheel(choice)

        def check_wheel(choice):
            # Native pixel scroll through the browser, outside the timed sample.
            before = events.count("scroll-returned")
            helper("scroll-article")
            self.wait(lambda: events.count("scroll-returned") > before, "wheel and return " + choice)
            record(self.out, self.events, "power_wheel_passed", choice=choice)

        self.close()
        trace = self.out / "modes.log"
        self.start(stderr_path=trace)
        with LoopbackServer(("127.0.0.1", 0), Page) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                url = f"http://127.0.0.1:{server.server_port}/"
                run(["open", "-a", str(self.app), url])
                measure("initial")
                select("pluggedIn", "Plugged In")
                select("battery", "Battery")
                select("ultra", "Ultra Low Power")
                self.close()
                trace = self.out / "modes-restored.log"
                self.start(stderr_path=trace)
                line = self.wait(lambda: observed("ultra"), "restored Ultra Low Power preference")
                record(self.out, self.events, "power_restored", state=line)
                rates.clear()
                run(["open", "-a", str(self.app), url])
                measure("restored")
                # Verify automatic freezing against a real clock. A form and
                # the foreground page must remain active, and the idle tab
                # must wake in the same JavaScript heap.
                for name in ("form", "idle"):
                    run(["open", "-a", str(self.app), url + name])
                    self.wait(lambda: name + "-ready" in events, name + " loaded")
                rates.clear()
                run(["open", "-a", str(self.app), url + "foreground"])
                self.wait(lambda: len(rates) > 1, "foreground animation")
                helper("set-document-fullscreen", "on")
                time.sleep(2)
                self.activate()
                self.wait(lambda: helper("document-fullscreen-state")["coversDisplay"], "Ultra full screen")
                rates.clear()
                measure("ultra-fullscreen")
                check_wheel("ultra-fullscreen")

                def tab_sleeping(name):
                    matches = [row for row in helper("layout")
                               if "Test " + name in (row["AXTitle"], row["AXDescription"])]
                    if not matches:
                        raise RuntimeError("Missing tab " + name)
                    return any("Sleeping" in row["AXValue"] for row in matches)

                time.sleep(100)
                self.wait(lambda: tab_sleeping("idle"), "automatic Ultra sleep", timeout=70)
                if tab_sleeping("form"):
                    raise RuntimeError("Ultra froze an editable page")
                capture_screenshot(self.out / "screens/kestrel-settings-mode-sleep.jpg", quality=88)
                self.key(123, "command,control,option")
                self.wait(lambda: "idle-resume-1" in events, "same heap after automatic sleep")
                if events.count("idle-ready") != 1:
                    raise RuntimeError("Ultra reloaded the sleeping tab")
                record(self.out, self.events, "power_auto_sleep_passed")
                self.key(124, "command,control,option")
                helper("exit-document-fullscreen", "off")
                time.sleep(2)
                select("automatic", "Automatic")
                if medians["pluggedIn"] > 40:
                    if any(medians[key] > 32 for key in ("ultra", "restored", "ultra-fullscreen")):
                        raise RuntimeError("Ultra page exceeded 30 fps tolerance")
                    if "effective=pluggedIn" in observed("automatic") and medians["automatic"] <= 40:
                        raise RuntimeError("Page refresh rate did not recover on AC")
                record(self.out, self.events, "power_mode_controls_passed")
            finally:
                server.shutdown()

    def power_sample(self, stage):
        import runpy
        sample = runpy.run_path(str(Path(__file__).with_name("benchmark-browsers-macos.py")))["idle"]
        def probe(operation, *args):
            return run([str(self.helper), str(self.pid), operation, *args])
        values = [sample(self.pid, probe, 10, settle=settle) for settle in (5, 0)]
        record(self.out, self.events, "power_sample", stage=stage, samples=values)
        write_json(self.out / f"screens/kestrel-settings-power-{stage}.json", values)
        return values

    def power_checks(self):
        from loopback_fixture import LoopbackServer
        import base64
        import http.server
        import threading
        fixtures = Path(__file__).parent / "fixtures"
        page = (fixtures / "power.html").read_bytes().replace(
            b"KESTREL_CLIP", base64.b64encode((fixtures / "kestrel.webm").read_bytes()))
        events = []

        class Site(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/event/"):
                    events.append((self.path[7:], time.monotonic()))
                self.send_response(200 if self.path == "/" else 204)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                if self.path == "/":
                    self.wfile.write(page)

        def helper(operation, *args):
            return helper_call(self.helper, self.pid, operation, *args)

        def fullscreen():
            state = helper("document-fullscreen-state")
            return state if state["full"] and state["coversDisplay"] else None

        def measure(stage, active=False):
            if not fullscreen():
                raise RuntimeError("Lost full screen during " + stage)
            capture_screenshot(self.out / f"screens/kestrel-settings-power-{stage}.jpg", quality=88)
            start = time.monotonic()
            samples = self.power_sample(stage)
            if stage == "scroll" and any(not x["renderer_count"] or not x["gpu_process_count"] for x in samples):
                raise RuntimeError("Missing renderer or GPU process during scrolling")
            if active:
                # Only scrolling animation frames and presented video frames
                # can emit these signals. Check both timed intervals.
                end = time.monotonic()
                for sample in reversed(samples):
                    begin = end - sample["elapsed_s"]
                    if sum(name == stage and begin <= t <= end for name, t in events) < 5:
                        raise RuntimeError("Insufficient frame progress during " + stage)
                    end = begin
            record(self.out, self.events, "power_stage_passed", stage=stage, seconds=time.monotonic()-start)

        self.close()
        self.start()
        source = run(["pmset", "-g", "batt"])
        record(self.out, self.events, "power_host", model=run(["sysctl", "-n", "hw.model"]),
               battery="InternalBattery" in source, external="AC Power" in source)
        with LoopbackServer(("127.0.0.1", 0), Site) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                run(["open", "-a", str(self.app), f"http://127.0.0.1:{server.server_port}/"])
                self.wait(lambda: events, "power page ready")
                time.sleep(2)
                helper("set-document-fullscreen", "on")
                time.sleep(2)
                self.activate()
                record(self.out, self.events, "power_display", **self.wait(fullscreen, "full-screen document"))
                # Let browser startup helpers exit before comparing the same
                # stationary page with Assistant closed, open and closed again.
                time.sleep(20)
                measure("static")
                self.key(14, "command")
                self.wait(lambda: helper("count", "Resize assistant sidebar")["count"] == 1, "Assistant visible")
                measure("assistant")
                self.key(14, "command")
                self.wait(lambda: helper("count", "Resize assistant sidebar")["count"] == 0, "Assistant hidden")
                measure("assistant-closed")
                for stage in ("scroll", "video", "paused"):
                    helper("fixture-click")
                    self.wait(lambda: any(name == stage for name, _ in events), stage)
                    measure(stage, stage != "paused")
                    if stage == "scroll" and os.getenv("GITHUB_ACTIONS") == "true":
                        # Profile separately so sampling overhead stays out of CPU measurements.
                        path = self.out / "screens/kestrel-settings-scroll-profile.txt"
                        run(["sample", str(self.pid), "5", "10", "-file", str(path)], timeout=30)
            finally:
                server.shutdown()
                if fullscreen():
                    helper("exit-document-fullscreen", "off")
                    self.wait(lambda: not helper("document-fullscreen-state")["coversDisplay"],
                              "power window leaves full screen")
                    time.sleep(2)

    def sleep_checks(self):
        # Reverse the original control-first replay, including sample deadlines.
        self.sleep_trial(control=False)
        if os.getenv("KESTREL_POWER_ONLY") == "true":
            self.sleep_trial(control=True)

    def sleep_trial(self, *, control):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading
        events = []
        ticks, frozen = [], []
        report = {"events": events, "control": control, "background": {}, "frozen": frozen,
                  "trialStartedAt": time.time()}
        prefix = "control-" if control else ""

        class Page(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                if not self.path.startswith("/iced/") or not self.path[6:].isdigit():
                    self.send_error(400)
                    return
                frozen.append(self.path[6:])
                self.send_response(204)
                self.end_headers()

            def do_GET(self):
                if self.path.startswith("/tick/"):
                    ticks.append((time.monotonic(), self.path[6:]))
                    self.send_response(204)
                    self.end_headers()
                    return
                if self.path.startswith("/event/"):
                    events.append(self.path[7:])
                    self.send_response(204)
                    self.end_headers()
                    return
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write(b"""<title>Sleep check</title><h1>Sleep check</h1>
                <script>
                const id = location.pathname.slice(1);
                let state = 0;
                // A small, deterministic periodic task on the 30 background
                // pages. Count successful tasks independently of load/resume.
                if (/^(?:[0-9]|[12][0-9])$/.test(id)) setInterval(() => {
                    if (document.hidden) fetch('/tick/'+id, {cache:'no-store'});
                }, 5000);
                fetch('/event/load-'+id);
                document.addEventListener('freeze',()=>{ state++; navigator.sendBeacon('/iced/'+id); });
                document.addEventListener('resume',()=>fetch('/event/resumed-'+id+'-'+state));
                </script>""")

        def rss():
            rows = subprocess.check_output(["ps", "-axo", "rss=,comm="], text=True)
            return sum(int(line.split()[0]) for line in rows.splitlines()
                       if "Kestrel" in line and ".app/" in line)

        self.close()
        self.start()
        with LoopbackServer(("127.0.0.1", 0), Page) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                for i in range(31):
                    run(["open", "-a", str(self.app), f"http://127.0.0.1:{server.server_port}/{i}"])
                    self.wait(lambda: f"load-{i}" in events, f"load tab {i}")
                loaded = time.monotonic()
                def sample(stage, offset):
                    # Anchor both trials to the last load. The menu action
                    # itself can take several seconds on a busy virtual Mac.
                    time.sleep(max(0, loaded + offset - time.monotonic()))
                    elapsed = time.monotonic() - loaded
                    report[stage + "StartSeconds"] = round(elapsed, 2)
                    if elapsed > offset + 1:
                        raise RuntimeError("Missed matched sample window for " + stage)
                    self.power_sample(prefix + stage)
                    hits = [page for when, page in ticks if when >= loaded + elapsed]
                    report["background"][stage] = {"requests": len(hits), "pages": len(set(hits))}
                    # Chromium can coalesce background timers even in the
                    # control. Use lifecycle notifications to distinguish a
                    # frozen page from one that simply missed a timer tick.
                    if stage == "before-sleep" and len(set(hits)) != 30:
                        raise RuntimeError("Not all 30 background tasks started")
                    if control and (frozen or not hits):
                        raise RuntimeError("Control froze or stopped all background work")
                    if not control and stage == "settled-sleep":
                        if hits or sorted(frozen) != sorted(str(i) for i in range(30)):
                            raise RuntimeError("Expected 30 freezes and no more background work")

                time.sleep(2)
                if os.getenv("KESTREL_POWER_ONLY") == "true":
                    sample("before-sleep", 22)
                report["beforeKiB"] = rss()
                if not control:
                    helper_call(self.helper, self.pid, "menu_click_path", "Tabs|Sleep Inactive Tabs")
                time.sleep(6)
                if os.getenv("KESTREL_POWER_ONLY") == "true":
                    sample("after-sleep", 65)
                    sample("settled-sleep", 95)
                report["afterKiB"] = rss()
                if sorted(events) != sorted(f"load-{i}" for i in range(31)):
                    raise RuntimeError("Unexpected reload or resume during 31-tab trial")
                if control:
                    # Probe the same tab as the sleep trial. An automatic freeze
                    # would invalidate this comparison.
                    helper_call(self.helper, self.pid, "menu_click_path", "Tabs|Previous Tab")
                    target = f"http://127.0.0.1:{server.server_port}/29"
                    self.wait(lambda: target in helper_call(self.helper, self.pid, "fields", "Address bar"),
                              "control selected tab 29")
                    time.sleep(2)
                    if len(events) != 31:
                        raise RuntimeError("Control tab resumed or reloaded")
                    return
                capture_screenshot(self.out / "screens/kestrel-settings-sleep.jpg", quality=88)
                helper_call(self.helper, self.pid, "menu_click_path", "Tabs|Previous Tab")
                self.wait(lambda: "resumed-29-1" in events, "resume with the same JavaScript heap")
                if events.count("load-29") != 1:
                    raise RuntimeError("Wake reloaded tab 29")
            finally:
                write_json(self.out / (prefix + "sleep.json"), report)
                server.shutdown()

    def reading_checks(self, *, isolation_only=False):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading

        visits = []

        class Article(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                visits.append(self.path)
                self.send_response(200)
                if self.path.startswith("/pixel/"):
                    self.send_header("Content-Type", "image/svg+xml")
                    self.end_headers()
                    self.wfile.write(b'<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8"/></svg>')
                    return
                if self.path.startswith("/images/"):
                    self.send_header("Content-Type", "text/html")
                    self.end_headers()
                    self.wfile.write(b"""<title>Garden</title><h1>Garden</h1><script>
                        const image = new Image(), stage = location.pathname.split('/').pop();
                        image.onload = () => fetch('/loaded/' + stage);
                        image.onerror = () => fetch('/blocked/' + stage);
                        image.src = '/pixel/' + stage;
                        document.body.appendChild(image);
                        // A content setting can suppress the request before
                        // Blink fires either load or error on the element.
                        window.addEventListener('load', () => setTimeout(() => {
                            fetch('/width/' + stage + '/' + image.naturalWidth);
                        }, 1200));
                    </script>""")
                    return
                if self.path.startswith("/isolation/"):
                    self.send_header("Content-Type", "text/html")
                    self.end_headers()
                    self.wfile.write(b"""<h1>Storage test</h1><script>
                        const name = location.pathname.split('/').pop();
                        const old = localStorage.getItem('test') || 'empty';
                        const cookie = document.cookie.includes('kestrel_private=') ? 'set' : 'empty';
                        localStorage.setItem('test', name);
                        document.cookie = 'kestrel_private=1; Path=/';
                        fetch('/observed/' + name + '/' + old + '/' + cookie);
                        const marker = location.pathname.split('/')[2];
                        if (marker.startsWith('incognito-')) (async () => {
                            const before = (await indexedDB.databases()).some(d => d.name === marker);
                            const cached = await caches.has(marker);
                            if (name === 'shared') {
                                console.error(marker);
                                localStorage.setItem('private-marker', marker);
                                document.cookie = 'private_marker=' + marker + '; Max-Age=600; Path=/';
                                await new Promise((resolve, reject) => {
                                    const request = indexedDB.open(marker, 1);
                                    request.onsuccess = () => { request.result.close(); resolve(); };
                                    request.onerror = reject;
                                });
                                const cache = await caches.open(marker);
                                await cache.put('/private-data', new Response(marker));
                            }
                            fetch('/stores/' + name + '/' + before + '/' + cached);
                        })();
                    </script>""")
                    return
                if self.path == "/paper.pdf":
                    content = b"BT /F1 30 Tf 50 600 Td (Evergreen) Tj ET"
                    objects = [
                        b"<< /Type /Catalog /Pages 2 0 R >>",
                        b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
                        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 480 680] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
                        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
                        b"<< /Length %d >>\nstream\n" % len(content) + content + b"\nendstream"]
                    data = b"%PDF-1.4\n"
                    refs = b"xref\n0 6\n0000000000 65535 f \n"
                    for i, obj in enumerate(objects, 1):
                        refs += b"%010d 00000 n \n" % len(data)
                        data += b"%d 0 obj\n" % i + obj + b"\nendobj\n"
                    data += refs + b"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % len(data)
                    self.send_header("Content-Type", "application/pdf")
                    self.send_header("Content-Length", str(len(data)))
                    self.end_headers()
                    self.wfile.write(data)
                    return
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                pages = {
                    "/scale": """<title>Scale</title><script>
                    let last; setInterval(()=>{if(last!==devicePixelRatio) {
                      last=devicePixelRatio; fetch('/scale?value='+last);
                    }},100)</script>""",
                    "/meadow": "<title>Meadow</title><h1>Meadow</h1><article><p>Wildflowers bloom in the meadow at sunrise.</p><p hidden>Hidden content</p></article><script>document.onkeydown=e=>{if(e.key==='x')fetch('/focused')}</script>",
                    "/river": "<title>River</title><h1>River</h1>",
                    "/forest": "<title>Forest</title><h1>Forest</h1><p>Cedar canopy</p>",
                    "/draft": """<title>Notes</title><textarea style="width:96vw;height:90vh;font-size:24px"></textarea>
                    <script>let f=document.querySelector('textarea'); f.onclick=()=>{f.value='Marigold draft';fetch('/edit')}</script>"""
                }
                self.wfile.write(pages.get(self.path, "").encode())

        def screen(stage, *expected):
            time.sleep(0.9)
            path = capture_screenshot(self.out / f"screens/kestrel-settings-reading-{stage}.jpg", quality=90)
            if expected:
                run([str(self.ocr_helper), str(path), *expected], timeout=30)

        def menu(path):
            for attempt in range(3):
                try:
                    helper_call(self.helper, self.pid, "menu_click_path", path)
                    break
                except RuntimeError as error:
                    if attempt == 2 or "Menu element has no visible frame:" not in str(error):
                        raise
                    self.cancel_menus()
                    time.sleep(0.3)
            time.sleep(0.5)

        def type_text(value):
            helper_call(self.helper, self.pid, "native-key", value)

        with LoopbackServer(("127.0.0.1", 0), Article) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            base = f"http://127.0.0.1:{server.server_port}"

            def load(path):
                run(["open", "-a", str(self.app), base + path])
                self.wait(lambda: path in visits, path)
                time.sleep(1)

            def private_agent_access():
                # No endpoint is copied. Check the visible grant on the same
                # Personal document before and after a real private window.
                def action(kind, label):
                    return helper_call(self.helper, self.pid, kind, label)

                def visible(label):
                    return action("count", label)["count"] == 1

                def connections():
                    self.key(43, "command")
                    # Settings can still be opening or animating. Keep the
                    # one-target assertion and retry a fresh capture instead.
                    for attempt in range(4):
                        time.sleep(0.8 if attempt == 0 else 0.6)
                        # Reopening Settings can restore Connections directly.
                        # Keep the independent server and grant checks below.
                        if visible("Start server") or visible("Stop server"):
                            return
                        current = capture_screenshot(self.out / "settings-current.jpg", quality=88)
                        try:
                            helper_call(self.helper, self.pid, "pointer-settings-category", "Connections", current)
                            return
                        except Exception:
                            if attempt == 3:
                                raise

                load("/meadow")
                connections()
                self.wait(lambda: visible("Start server"), "local server initially stopped")
                action("pointer", "Start server")
                grant = "Auto-approve all pages"
                active = "Stop auto-approving all pages"
                self.wait(lambda: visible(grant), "automatic access initially off")
                helper_call(self.helper, self.pid, "scroll-article")
                action("click", grant)
                self.wait(lambda: visible(active), "automatic access enabled")
                self.key(13, "command")
                time.sleep(0.6)
                menu("File|New Private Window")
                screen("agent-private", "Private Browsing")
                self.key(13, "command")
                screen("agent-return", "Wildflowers")
                connections()
                self.wait(lambda: visible("Stop server") and visible(grant) and not visible(active),
                          "server still running with automatic access revoked")
                if visits.count("/meadow") != 1:
                    raise RuntimeError("Personal page reloaded during the private window check")
                action("click", "Stop server")
                self.key(13, "command")

            def isolation():
                load("/isolation/ordinary")
                self.wait(lambda: "/observed/ordinary/empty/empty" in visits, "clean baseline")
                for name in ("first", "second"):
                    if name == "first":
                        menu("File|New Private Window")
                    else:
                        self.key(45, "command,shift")
                    time.sleep(1)
                    screen("private-" + name, "Private Browsing")
                    type_text(base + "/isolation/" + name)
                    self.key(36)
                    self.wait(lambda: f"/observed/{name}/empty/empty" in visits, "fresh " + name)
                    screen("private-loaded-" + name, "Storage test")
                    self.key(15, "command")
                    self.wait(lambda: f"/observed/{name}/{name}/set" in visits, "same session on reload")
                self.key(37, "command")
                time.sleep(0.4)
                type_text(base + "/isolation/other")
                self.key(36)
                self.wait(lambda: "/observed/other/second/set" in visits, "second private address")
                marker = "incognito-" + uuid.uuid4().hex

                def probe(name, previous, has_data):
                    self.key(37, "command")
                    time.sleep(0.4)
                    type_text(base + "/isolation/" + marker + "/" + name)
                    self.key(36)
                    cookie = "empty" if previous == "empty" else "set"
                    self.wait(lambda: f"/observed/{name}/{previous}/{cookie}" in visits,
                              "private cookies and local storage " + name)
                    self.wait(lambda: f"/stores/{name}/{has_data}/{has_data}" in visits,
                              "private IndexedDB and cache storage " + name)

                def fullscreen(enabled):
                    def settled():
                        state = helper_call(self.helper, self.pid, "fullscreen-state")
                        if state["full"] == enabled and (not enabled or state["coversDisplay"]):
                            return state
                        return False

                    self.key(3, "command,control")
                    return self.wait(settled, "native full screen " + str(enabled), timeout=12)

                self.key(17, "command")
                screen("incognito-new-tab", "Private Browsing", "Incognito")
                full = fullscreen(True)
                screen("incognito-fullscreen", "Private Browsing", "Incognito")
                probe("shared", "other", "false")
                screen("incognito-tabs", "Storage test")
                self.key(18, "command")  # Select the first tab and close only that tab.
                screen("incognito-first-tab", "Storage test")
                self.key(13, "command")
                screen("incognito-remaining-tab", "Storage test")
                probe("remaining", "shared", "true")
                if not helper_call(self.helper, self.pid, "fullscreen-state")["full"]:
                    raise RuntimeError("Closing a private tab left full screen")
                fullscreen(False)
                screen("incognito-exit-fullscreen", "Storage test")
                record(self.out, self.events, "incognito_fullscreen_passed",
                       width=full["width"], height=full["height"])
                # Both windows are open. Closing the second must not clear the first.
                self.key(13, "command")
                time.sleep(0.9)
                first_count = visits.count("/observed/first/first/set")
                self.key(15, "command")
                self.wait(lambda: visits.count("/observed/first/first/set") > first_count, "first window retains its data")
                self.key(13, "command")
                time.sleep(0.9)
                menu("File|New Private Window")
                time.sleep(1)
                probe("fresh", "empty", "false")
                self.key(13, "command")
                time.sleep(0.8)
                load("/isolation/return")
                self.wait(lambda: "/observed/return/ordinary/set" in visits, "ordinary session intact")
                self.key(12, "command")
                self.wait(lambda: process_id(self.executable) is None, "clean exit after private windows")
                import sqlite3
                bundle = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
                history = Path.home() / "Library/Application Support" / bundle / "CefSwift/Default/History"
                with sqlite3.connect(history.as_uri()+"?mode=ro", uri=True) as db:
                    paths = {url.rsplit("/", 1)[-1] for url, in db.execute(
                        "SELECT url FROM urls WHERE url LIKE ?", (base+"/isolation/%",))}
                if paths != {"ordinary", "return"}:
                    raise RuntimeError(f"Unexpected ordinary history after private browsing {paths}")
                prefs = self.out / "isolation-preferences.plist"
                run(["swift", str(Path(__file__).with_name("seed-macos-preferences.swift")),
                     bundle, "--export", str(prefs)], timeout=60)
                stored = plistlib.loads(prefs.read_bytes())
                for key, value in stored.items():
                    if marker in str(value) or any("/isolation/" + name in str(value)
                                                  for name in ("first", "second", "other")):
                        raise RuntimeError("Private URL persisted in " + key)
                if os.getenv("RUNNER_ENVIRONMENT") == "github-hosted":
                    record(self.out, self.events, "incognito_storage_passed",
                           files_checked=check_private_marker(bundle, marker))

            def library():
                load("/meadow")
                load("/forest")
                menu("Tabs|Search Tabs…")
                type_text("meadow")
                screen("tabs", "Search tabs", "Window")
                self.key(36)
                screen("selected", "Wildflowers")
                menu("File|Close Tab")
                menu("Tabs|Search Tabs…")
                type_text("meadow")
                screen("closed", "Recently closed")
                self.key(36)
                screen("recovered", "Wildflowers")

            def restart():
                self.key(12, "command")
                self.wait(lambda: process_id(self.executable) is None, "clean quit")
                self.start()
                time.sleep(1)

            def history():
                load("/meadow")
                restart()
                menu("Navigate|History by Date…")
                type_text("meadow")
                screen("history", "History by date", "127.0.0.1")
                type_text("absent")
                screen("filtered", "No matching visits")
                self.key(53)

            def zoom():
                def scales():
                    return [float(p.split("=")[1]) for p in visits if p.startswith("/scale?value=")]
                load("/scale")
                self.wait(lambda: scales(), "initial pixel ratio")
                initial = scales()[-1]
                menu("Navigate|Zoom In")
                self.wait(lambda: abs(scales()[-1] / initial - 1.1) < 0.01, "110 percent zoom")
                time.sleep(2)
                restart()
                visits.clear()
                load("/scale")
                self.wait(lambda: scales(), "pixel ratio on relaunch")
                record(self.out, self.events, "zoom_relaunch", initial=initial, restored=scales()[-1])
                restored = scales()[-1]
                menu("Navigate|Actual Size")
                self.wait(lambda: abs(scales()[-1] - initial) < 0.01, "reset zoom")
                if abs(restored / initial - 1.1) >= 0.01:
                    raise RuntimeError(f"Zoom changed after quit from {initial * 1.1} to {restored}")

            def translation():
                load("/meadow")
                menu("Navigate|Reader Mode")
                helper_call(self.helper, self.pid, "pointer", "Larger type")
                screen("larger", "20 pt")
                self.key(53)
                time.sleep(0.6)
                restart()
                load("/meadow")
                menu("Navigate|Translate Page…")
                screen("translate", "Translate", "English", "20 pt")
                helper_call(self.helper, self.pid, "pointer", "Smaller type")
                self.key(53)

            def permissions():
                load("/meadow")
                helper_call(self.helper, self.pid, "pointer", "Site settings")
                # Chromium's site settings can paint the permission rows after
                # the heading. Verify the same two labels on fresh captures.
                for attempt in range(4):
                    time.sleep(2 if attempt == 0 else 0.8)
                    try:
                        screen("permissions", "Permissions", "Camera")
                        return
                    except Exception:
                        if attempt == 3:
                            raise

            def image_exception():
                def change(stage, code):
                    helper_call(self.helper, self.pid, "pointer", "Site settings")
                    time.sleep(2)
                    path = self.out / f"screens/kestrel-settings-images-{stage}.png"
                    # The loopback settings page can still be painting when the
                    # first capture is taken. Retry the same bounded OCR check
                    # rather than accepting an unreadable row.
                    for attempt in range(6):
                        try:
                            helper_call(self.helper, self.pid, "fixture-image-setting", path)
                            break
                        except Exception:
                            if attempt == 5:
                                raise
                            time.sleep(1)
                    time.sleep(0.5)
                    self.key(code)
                    self.key(36)
                    # OCR can drop the leading I in "Images"; the selected
                    # exception value is the reliable visible confirmation.
                    screen("images-" + stage, "Block" if stage == "block" else "Allow")
                    self.key(13, "command")
                    time.sleep(0.8)

                load("/images/baseline")
                self.wait(lambda: "/loaded/baseline" in visits, "image loads by default")
                change("block", 11)  # B selects Block in the native dropdown.
                try:
                    load("/images/restricted")
                    self.wait(lambda: any(path.startswith("/width/restricted/") for path in visits),
                              "restricted document finished loading")
                    if "/width/restricted/0" not in visits or "/pixel/restricted" in visits:
                        raise RuntimeError("Image restriction failed " + str([p for p in visits if "restricted" in p]))
                    run(["open", "-a", str(self.app), f"http://localhost:{server.server_port}/images/control"])
                    self.wait(lambda: "/loaded/control" in visits, "different host still loads images")
                    self.key(13, "command")  # Close control, then the restricted document.
                    time.sleep(0.7)
                    self.key(13, "command")
                    time.sleep(0.7)
                finally:
                    load("/meadow")
                    change("default", 115)  # Home selects the first entry, Allow (default).
                load("/images/restored")
                self.wait(lambda: "/loaded/restored" in visits, "default image loading restored")
                if "/pixel/restricted" in visits:
                    raise RuntimeError("Restricted image request arrived late")

            def deny_discovery(stage):
                # Both Kestrel and its print helper can trigger a macOS prompt.
                # Decline only the known discovery request, including after save.
                for attempt in range(3):
                    path = self.out / f"screens/kestrel-settings-network-{stage}-{attempt}.png"
                    result = helper_call(self.helper, self.pid, "dismiss-local-network", path)
                    if not result["dismissed"]:
                        break
                    time.sleep(1)

            def printing():
                helper_call(self.helper, self.pid, "resize", "1200,800")
                load("/meadow")
                for button in ["Cancel", "PDF"]:
                    self.key(35, "command")
                    time.sleep(3)
                    deny_discovery(button.lower())
                    stage = "print-" + button.lower()
                    screen(stage, "Print", "Cancel", "PDF")
                    preview = self.out / f"screens/kestrel-settings-reading-{stage}.jpg"
                    if button == "Cancel":
                        self.key(53)
                        time.sleep(1)
                        screen("print-return", "Wildflowers")
                        closed = self.out / "screens/kestrel-settings-reading-print-return.jpg"
                        # The page title can also be visible behind the native panel.
                        if subprocess.run([str(self.ocr_helper), str(closed), "Cancel", "PDF"],
                                          capture_output=True, timeout=30).returncode == 0:
                            raise RuntimeError("Print panel still open after Escape")
                        continue
                    helper_call(self.helper, self.pid, "pointer-print", "PDF", str(preview))
                    # The native sheet can appear after the first capture on
                    # a busy runner. Retry the observation, never the PDF click.
                    for attempt in range(4):
                        try:
                            screen("save-panel", "Save")
                            break
                        except RuntimeError as error:
                            if attempt == 3 or "Screenshot did not contain" not in str(error):
                                raise
                    # Use a unique name in the disposable runner’s default save directory.
                    name = "Kestrel-Test-" + uuid.uuid4().hex
                    self.key(0, "command")
                    type_text(name)
                    screen("save-name")
                    self.key(36)
                    candidates = [Path.home() / folder / (name + ".pdf")
                                  for folder in ("Downloads", "Documents", "Desktop", "")]
                    target = self.wait(lambda: next((file for file in candidates
                                       if file.is_file() and file.stat().st_size > 0), None),
                                       "saved PDF", timeout=12)
                    run(["swift", "-e", """
                        import PDFKit
                        guard let pdf = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments.last!)),
                              pdf.pageCount == 1, pdf.string?.contains("Wildflowers") == true else { exit(1) }
                    """, str(target)], timeout=60)
                    deny_discovery("saved")
                    screen("save-return", "Wildflowers")

            def pdf():
                load("/paper.pdf")
                time.sleep(2)
                deny_discovery("viewer")
                screen("pdf", "Evergreen")

            def reader():
                load("/meadow")
                menu("Navigate|Reader Mode")
                screen("article", "Wildflowers", "Reader")
                self.key(53)
                time.sleep(0.7)
                self.key(7)
                self.wait(lambda: "/focused" in visits, "return keyboard focus to the original article", timeout=5)
                load("/river")
                menu("Navigate|Reader Mode")
                screen("empty", "No readable article")
                self.key(53)

            def search():
                load("/meadow")
                self.key(37, "command,control")
                time.sleep(0.5)
                self.key(0, "command")
                type_text("= (12 + 3) * 4")
                screen("math", "Copy result")
                self.key(36)
                time.sleep(0.5)
                if run(["pbpaste"]).strip() != "60":
                    raise RuntimeError("Keyboard arithmetic did not copy 60")
                self.key(17, "command")
                time.sleep(0.7)
                type_text("> set")
                screen("command", "Settings")
                self.key(36)
                time.sleep(1.5)
                screen("settings", "General", "Search settings")
                type_text("mcp")
                screen("filter", "Connections", "MCP activity")
                self.key(13, "command")

            def recent():
                load("/forest")
                load("/meadow")
                screen("before-close", "Wildflowers")
                menu("File|Close Tab")
                screen("after-close", "Cedar canopy")
                payload = helper_call(self.helper, self.pid, "menu_open_path", "File|Recently Closed")
                rows, _ = displayed_rows(row_occurrences(payload.get("rows", [])))
                meadow = next((row for row in rows if row.get("enabled") and
                               row.get("title", "").startswith("Meadow")), None)
                if not meadow:
                    raise RuntimeError("Recently Closed did not offer the closed Meadow tab")
                menu("File|Recently Closed|" + path_token(meadow))
                screen("reopened", "Wildflowers")

            def panes():
                load("/forest")
                load("/meadow")
                self.key(17, "command")
                time.sleep(0.6)
                type_text(base + "/river")
                self.key(124, "command")
                self.wait(lambda: "/river" in visits, "split opened River")
                time.sleep(0.9)
                menu("Tabs|Stack Panes")
                screen("stacked", "Meadow", "River")
                menu("Tabs|Add Third Pane|Forest")
                screen("three", "Meadow", "Cedar canopy", "River")
                self.wait(lambda: helper_call(self.helper, self.pid, "count", "Third pane: Forest")["count"] == 1,
                          "third pane membership", timeout=5)
                self.key(30, "command,option")
                time.sleep(0.6)
                menu("Tabs|Separate Split View")
                screen("focused", "Wildflowers")
                if any(visits.count(path) != 1 for path in ["/meadow", "/river", "/forest"]):
                    raise RuntimeError("Layout change reloaded an existing page")

            def transfer_window():
                load("/forest")
                self.key(45, "command")
                time.sleep(1.2)
                load("/draft")
                helper_call(self.helper, self.pid, "fixture-click")
                self.wait(lambda: "/edit" in visits, "edit note before window move")
                opened = helper_call(self.helper, self.pid, "menu_open_path", "Tabs|Move Tab to Window")
                if not any(row["title"] == "Window 1" and row["enabled"] for row in opened["rows"]):
                    raise RuntimeError("Move destination unavailable before cancellation")
                self.key(53)
                self.key(53)
                screen("window-cancel", "Marigold draft")
                menu("Tabs|Move Tab to Window|Window 1")
                screen("window-first", "Marigold draft")
                menu("Tabs|Move Tab to Window|Window 2")
                screen("window-return", "Marigold draft")
                if visits.count("/draft") != 1:
                    raise RuntimeError("Window move reloaded the draft")

            def compact():
                load("/draft")
                helper_call(self.helper, self.pid, "fixture-click")
                self.wait(lambda: "/edit" in visits, "edit note")
                menu("Tabs|Move to Compact Window")
                screen("compact", "Marigold draft", "Compact")
                self.key(13, "command")
                screen("returned", "Marigold draft")
                if visits.count("/draft") != 1:
                    raise RuntimeError("Compact move reloaded the draft")

            try:
                cases = [reader, panes, compact, transfer_window, private_agent_access]
                if os.getenv("KESTREL_WINDOWS_ONLY") != "true":
                    cases += [search, recent, library, history, zoom, translation, permissions, printing, pdf]
                if os.getenv("RUNNER_ENVIRONMENT") == "github-hosted":
                    cases.append(image_exception)
                # The isolation check explicitly quits to inspect history on disk.
                for check in ([isolation] if isolation_only else cases + [isolation]):
                    self.close()
                    visits.clear()
                    self.start()
                    time.sleep(0.8)
                    try:
                        # macOS can restore the previous full-screen Space after a
                        # relaunch. Native menu tests need a visible menu bar.
                        def state():
                            return helper_call(self.helper, self.pid, "document-fullscreen-state")
                        if state()["full"]:
                            helper_call(self.helper, self.pid, "exit-document-fullscreen", "off")
                            self.wait(lambda: not state()["full"] and not state()["coversDisplay"],
                                      "windowed reading fixture")
                            time.sleep(1)
                        check()
                        record(self.out, self.events, "reading_passed", check=check.__name__)
                    except Exception as error:
                        screen("error-"+check.__name__)
                        self.errors.append(f"reading/{check.__name__}: {error}")
                        if not process_id(self.executable) and os.getenv("RUNNER_ENVIRONMENT") == "github-hosted":
                            # Retain symbols only for this exact process on a disposable runner.
                            reports = Path.home() / "Library/Logs/DiagnosticReports"
                            for path in reports.glob("Kestrel*.ips"):
                                try:
                                    report = json.loads(path.read_text().split("\n", 1)[1])
                                    if report.get("pid") != self.pid:
                                        continue
                                    frames = [f.get("symbol", str(f.get("imageOffset")))[:220]
                                              for t in report["threads"] if t.get("triggered")
                                              for f in t.get("frames", [])[:36]]
                                    write_json(self.out / f"screens/kestrel-settings-{check.__name__}-stack.json",
                                               dict(exception=report.get("exception", {}).get("type"), frames=frames))
                                except (OSError, ValueError, KeyError, IndexError, TypeError):
                                    continue
            finally:
                server.shutdown()

    def organisation_checks(self):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading

        class Page(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(200)
                self.end_headers()
                self.wfile.write(("<title>Reading " + self.path[1:] + "</title><p>Reading</p>").encode())

        def action(kind, arg):
            return helper_call(self.helper, self.pid, kind, arg)

        def row(label):
            nodes = helper_call(self.helper, self.pid, "layout")
            seam = next(n["frame"]["x"] + n["frame"]["width"]/2 for n in nodes
                        if "Resize tab sidebar" in (n["AXDescription"], n["AXTitle"]) and n.get("frame"))
            for node in nodes:
                rect = node.get("frame")
                if (rect and rect["x"] + rect["width"] <= seam and rect["height"] >= (20 if label.startswith("Reading ") else 1)
                        and label in (node["AXTitle"], node["AXDescription"])):
                    return rect

        def screen(stage):
            time.sleep(0.6)
            capture_screenshot(self.out / f"screens/kestrel-settings-organisation-{stage}.jpg", quality=88)

        def centre(label):
            rect = self.wait(lambda: row(label), label)
            return f"{rect['x']+rect['width']/2},{rect['y']+rect['height']/2}"

        self.close()
        self.start()
        # macOS may restore a full-screen Space from a paired rail run.
        def document_state():
            return helper_call(self.helper, self.pid, "document-fullscreen-state")
        if document_state()["full"]:
            action("exit-document-fullscreen", "off")
            self.wait(lambda: not document_state()["full"] and not document_state()["coversDisplay"],
                      "windowed before positioning")
            time.sleep(1)
        action("resize", "1200,800")
        with LoopbackServer(("127.0.0.1", 0), Page) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                long_title = "AnUnusuallyLongArticleTitle" * 5
                for page in [long_title, "Alpha", "Beta"]:
                    run(["open", "-a", str(self.app), f"http://127.0.0.1:{server.server_port}/{page}"])
                    self.wait(lambda: row("Reading " + page), page)
                screen("start")
                # Open a background row's menu before reordering it. Its
                # actions must still be available after deferring menu work.
                action("context-row", centre("Reading Alpha"))
                try:
                    screen("tab-menu")
                    if self.ocr_helper:
                        run([str(self.ocr_helper), str(self.out / "screens/kestrel-settings-organisation-tab-menu.jpg"),
                             "Rename Tab", "Copy Link", "Open in Split View With"], timeout=30)
                finally:
                    self.key(53)
                target = centre("Reading Alpha")
                source = centre("Reading Beta")
                action("drag", source + "," + str(float(target.split(",")[0])+300) + "," + target.split(",")[1])
                screen("cancel")
                if not row("Reading Alpha") or not row("Reading Beta"):
                    raise RuntimeError("Cancelled drag lost a row")
                action("group-drag", source + "," + target)
                screen("name")
                self.key(0, "command")
                action("native-key", "Study")
                self.key(36)
                screen("expanded")
                self.wait(lambda: row("Collapse group Study"), "renamed group")
                action("pointer", "Manage group Study")
                time.sleep(0.3)
                self.key(125)
                self.key(36)
                self.wait(lambda: action("count", "Done")["count"] == 1, "group review sheet")
                screen("review")
                if self.ocr_helper:
                    run([str(self.ocr_helper), str(self.out / "screens/kestrel-settings-organisation-review.jpg"),
                         "2 pages across 1 site", "Suggested cleanup"], timeout=30)
                action("click", "Include Reading Alpha")
                screen("excluded")
                if self.ocr_helper:
                    run([str(self.ocr_helper), str(self.out / "screens/kestrel-settings-organisation-excluded.jpg"),
                         "1 page across 1 site"], timeout=30)
                action("click", "Done")
                self.wait(lambda: action("count", "Done")["count"] == 0, "review dismissed")
                self.key(43, "command")
                time.sleep(0.8)
                current = capture_screenshot(self.out / "settings-current.jpg", quality=88)
                helper_call(self.helper, self.pid, "pointer-settings-category", "Connections", current)
                self.wait(lambda: action("count", "Start server")["count"] == 1, "agent settings")
                action("pointer", "Start server")
                self.wait(lambda: action("count", "Allow Codex on this tab")["count"] == 1, "page grant available")
                helper_call(self.helper, self.pid, "scroll-article")
                action("click", "Allow Codex on this tab")
                self.wait(lambda: action("count", "Pause")["count"] == 1, "agent owns one tab")
                screen("granted")
                action("click", "Pause")
                self.wait(lambda: action("count", "Resume")["count"] == 1, "agent paused")
                screen("paused")
                action("click", "Resume")
                self.wait(lambda: action("count", "Pause")["count"] == 1, "agent resumed")
                action("click", "Take over")
                self.wait(lambda: action("count", "Pause")["count"] == 0, "agent access ended")
                action("click", "Stop server")
                self.key(13, "command")
                time.sleep(0.6)
                action("pointer", "Collapse group Study")
                screen("collapsed")
                self.wait(lambda: row("Expand group Study"), "collapsed group")
                # Hover a third tab over the closed folder, then release outside
                # the rail. The folder should expand without changing membership.
                long_row = centre("Reading " + long_title)
                action("hover-group", long_row + "," + centre("Expand group Study"))
                screen("hover-expanded")
                self.wait(lambda: row("Collapse group Study") and row("Reading Alpha"), "folder hover expansion")
                if centre("Reading " + long_title) != long_row:
                    raise RuntimeError("Cancelled folder drag moved the long title")
                time.sleep(0.5)
                action("menu_click_path", "Tabs|Ungroup Tabs")
                self.key(5, "command,option")
                screen("keyboard")
                self.key(53)
                action("menu_click_path", "Tabs|Ungroup Tabs")
                action("menu_click_path", "Tabs|Workspaces|New Workspace…")
                screen("editor")
                action("native-key", "Projects")
                self.key(36)
                screen("workspace")
                if row("Reading Beta"):
                    raise RuntimeError("Original page visible in new workspace")
                self.key(33, "command,shift,option")
                screen("returned")
                self.wait(lambda: row("Reading Beta"), "workspace keyboard switch")
                action("set-fullscreen", "on")
                self.wait(lambda: helper_call(self.helper, self.pid, "document-fullscreen-state")["coversDisplay"],
                          "workspace native full screen")
                time.sleep(1)
                home, projects = "Workspace: Home", "Workspace: Projects"
                self.wait(lambda: row(home) and row(projects) and row("Manage workspaces"), "workspace dots")
                record(self.out, self.events, "workspace_targets", home=row(home), projects=row(projects))
                screen("dots-home")
                record(self.out, self.events, "workspace_click", **action("pointer", projects))
                self.wait(lambda: not row("Reading Beta") and row(home), "clicked the second dot")
                screen("dots-projects")
                self.key(53)
                x, y = map(float, centre(projects).split(","))
                action("drag", f"{x},{y},{x+48},{y}")
                self.wait(lambda: row("Reading Beta"), "drag right to return to Home")
                action("workspace-scroll", centre(home) + ",80")
                if not row("Reading Beta"):
                    raise RuntimeError("Workspace swipe wrapped past the first page")
                action("workspace-scroll", centre(home) + ",-80")
                self.wait(lambda: not row("Reading Beta") and row(projects), "horizontal scroll to Projects")
                screen("dots-scrolled")
                self.key(53)
                screen("dots-before-return")
                record(self.out, self.events, "workspace_return_targets", home=row(home), projects=row(projects))
                record(self.out, self.events, "workspace_click", **action("pointer", home))
                self.wait(lambda: row("Reading Beta"), "return to original workspace by dot")
                screen("dots-restored")
                record(self.out, self.events, "workspace_dots_passed")
                action("exit-document-fullscreen", "off")
                self.wait(lambda: not helper_call(self.helper, self.pid, "document-fullscreen-state")["coversDisplay"],
                          "workspace full screen exited")
                record(self.out, self.events, "organisation_passed")
            finally:
                server.shutdown()

    def profile_menu_checks(self):
        """Use the actual menu and prove a second launch focuses the existing profile."""
        self.close()
        self.start()
        primary = self.pid

        def other_pids():
            result = run(["pgrep", "-x", self.executable])
            return {int(s) for s in result.splitlines()} - {primary}

        def menu(label):
            self.activate()
            helper_call(self.helper, primary, "menu_click_path", "Tabs|Profiles|" + label)
            time.sleep(0.8)

        def screen(stage):
            capture_screenshot(self.out / f"screens/kestrel-settings-profile-menu-{stage}.jpg", quality=88)

        menu("New Profile…")
        screen("create")
        helper_call(self.helper, primary, "native-key", "Studio")
        self.key(36)
        running = self.wait(other_pids, "Studio process")
        if len(running) != 1:
            raise RuntimeError("Expected one new Studio process")
        studio = next(iter(running))
        self.wait(lambda: helper_call(self.helper, studio, "benchmark-window"), "Studio browser window")
        time.sleep(1)
        screen("studio")
        menu("Studio")
        time.sleep(1)
        if other_pids() != running:
            raise RuntimeError("Reopening Studio duplicated the process")
        helper_call(self.helper, studio, "native-keycode", "12", "command")
        self.wait(lambda: not other_pids(), "Studio quit independently")
        self.activate()
        screen("personal")
        record(self.out, self.events, "profile_menu_passed")

    def profile_checks(self):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading
        import sqlite3

        seen = []
        private_checks = []
        profile = str(uuid.uuid4()).upper()
        marker = uuid.uuid4().hex
        self.close()
        bundle = seed_kestrel(self.app, self.out)
        prefs = str(Path(__file__).resolve().parent / "seed-macos-preferences.swift")
        # Give each process a distinct MV3 content script on exactly the same origin.
        for suffix, label in [("", "personal"), (".profile."+profile, "work")]:
            folder = self.out / ("profile-extension-" + label)
            folder.mkdir(exist_ok=True)
            (folder/"manifest.json").write_text(json.dumps({
                "name": "Profile fixture " + label, "version": "1.0", "manifest_version": 3,
                "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["marker.js"],
                                     "run_at": "document_end"}]}))
            (folder/"marker.js").write_text(f"document.documentElement.dataset.{label} = 'yes'")
            fixture = self.out / ("profile-" + label + ".plist")
            fixture.write_bytes(plistlib.dumps({"kestrel.chromium.approved-extension-paths.v1": [str(folder.resolve())]}))
            run(["swift", prefs, bundle+suffix, str(fixture)], timeout=60)

        class Site(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                if self.path.startswith("/seen/"):
                    if self.path.startswith("/seen/disposable-"):
                        private_checks.append(self.path == "/seen/disposable-none-none-no-no")
                    else:
                        seen.append(self.path[6:])
                    return
                self.wfile.write(("""<title>Profile test</title><script>
                const key = 'testMARKER', stage = location.pathname.split('/').pop();
                const cookie = document.cookie.split('; ').find(x=>x.startsWith(key+'='))?.split('=')[1];
                const previous = localStorage.getItem(key);
                if (stage !== 'return') {
                    document.cookie = key+'='+stage+'; Max-Age=600; Path=/';
                    localStorage.setItem(key, stage);
                }
                addEventListener('load', () => setTimeout(() => {
                    const loaded = document.documentElement.dataset;
                    fetch('/seen/'+stage+'-'+(cookie || 'none')+'-'+(previous || 'none')
                         +'-'+(loaded.personal || 'no')+'-'+(loaded.work || 'no'));
                }, 300));
                </script>""".replace("MARKER", marker)).encode())

        with LoopbackServer(("127.0.0.1", 0), Site) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                for stage in ["primary", "secondary", "return"]:
                    self.close()
                    self.start(["--kestrel-profile="+profile] if stage == "secondary" else [])
                    time.sleep(1)
                    run(["open", "-a", str(self.app), f"http://127.0.0.1:{server.server_port}/{marker}/{stage}"])
                    time.sleep(1)
                    capture_screenshot(self.out / f"screens/kestrel-settings-profile-{stage}.jpg", quality=88)
                    self.wait(lambda: any(entry.startswith(stage+"-") for entry in seen), stage+" page")
                    if stage == "primary":
                        # Same origin as the positive control. No private URL or values in events.
                        if seen != ["primary-none-none-yes-no"]:
                            raise RuntimeError("Personal extension positive control failed")
                        self.key(45, "command,shift")
                        time.sleep(1)
                        helper_call(self.helper, self.pid, "native-key",
                                    f"http://127.0.0.1:{server.server_port}/{marker}/disposable")
                        self.key(36)
                        self.wait(lambda: private_checks, "private extension check")
                        if private_checks != [True]:
                            raise RuntimeError("Private extension or storage isolation failed")
                        self.key(13, "command")
                        record(self.out, self.events, "private_extension_isolation_passed")
                    time.sleep(2)
                    self.key(12, "command")
                    self.wait(lambda: not process_id(self.executable), "profile quit")
                if seen != ["primary-none-none-yes-no", "secondary-none-none-no-yes", "return-primary-primary-yes-no"]:
                    raise RuntimeError(f"Profile cookie, storage or extension mismatch {seen}")
                exported = self.out / "profile-export.plist"
                run(["swift", prefs, bundle+".profile."+profile, "--export", str(exported)], timeout=60)
                saved = plistlib.loads(exported.read_bytes())
                if json.loads(saved.get("kestrel.assistant.conversations.v1", b"[]")):
                    raise RuntimeError("Personal chat copied to a secondary profile")
                base = Path.home() / "Library/Application Support" / bundle
                for root, expected in [(base, {"primary", "return"}), (base/"Profiles"/profile, {"secondary"})]:
                    history = root / "CefSwift/Default/History"
                    with sqlite3.connect(history.as_uri()+"?mode=ro", uri=True) as db:
                        paths = {url.rsplit("/", 1)[-1] for url, in db.execute(
                            "SELECT url FROM urls WHERE url LIKE ?", ("%/"+marker+"/%",))}
                        if paths != expected:
                            raise RuntimeError(f"Profile history mismatch {paths} vs {expected}")
                record(self.out, self.events, "profiles_passed", checks=seen)
            finally:
                server.shutdown()

    def crowded_rail_checks(self):
        from loopback_fixture import LoopbackServer
        import http.server
        import threading

        class Tab(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/visible/"):
                    self.server.events.append((self.path[8:], time.monotonic()))
                    self.send_response(204)
                    self.end_headers()
                    return
                if not self.path.startswith("/long-title-"):
                    self.send_error(404)
                    return
                self.server.requested[self.path] = time.monotonic()
                self.server.loads.append(self.path)
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(b"""<!doctype html><title>Workspace performance</title>
                    <h1>Restored page</h1><script>
                    function report() {
                      if (document.hidden) return;
                      requestAnimationFrame(() => requestAnimationFrame(() => {
                        if (!document.hidden) fetch('/visible' + location.pathname, {cache:'no-store'});
                      }));
                    }
                    document.addEventListener('visibilitychange', report);
                    report();
                    </script>""")

        with LoopbackServer(("127.0.0.1", 0), Tab) as server:
            server.loads, server.events = [], []
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                self.measure_crowded_rail(server)
            finally:
                server.shutdown()
                if os.getenv("KESTREL_RAIL_ONLY") == "true":
                    self.close()
                    fixture = self.out / "reset-rail.plist"
                    fixture.write_bytes(plistlib.dumps({"kestrel.tabs.restoreOnLaunch": False,
                                                       "kestrel.tabs.session.v1": b""}))
                    bundle = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
                    run(["swift", str(Path(__file__).with_name("seed-macos-preferences.swift")),
                         bundle, str(fixture)], timeout=60)

    def measure_crowded_rail(self, server):
        import runpy
        idle = runpy.run_path(str(Path(__file__).with_name("benchmark-browsers-macos.py")))["idle"]
        measurements = {}
        sizes = (100,) if os.getenv("KESTREL_REPEAT_100") == "true" else (50, 100, 200)
        for count in sizes:
            timings = self.crowded_rail(count, server)
            def probe(operation, *args):
                return run([str(self.helper), str(self.pid), operation, *args])
            measurements[count] = {**idle(self.pid, probe, 5), **timings}
            record(self.out, self.events, "crowded_metrics", count=count, **measurements[count])
            write_json(self.out / "screens/kestrel-settings-crowded.json", measurements)
            helper_call(self.helper, self.pid, "exit-document-fullscreen", "off")
            def windowed():
                state = helper_call(self.helper, self.pid, "document-fullscreen-state")
                return not state["full"] and not state["coversDisplay"]
            self.wait(windowed, "crowded rail full screen exited")
            time.sleep(2)
            if os.getenv("KESTREL_RAIL_ONLY") == "true":
                # Give AppKit a normal shutdown between bundles with the same ID.
                self.key(12, "command")
                self.wait(lambda: not process_id(self.executable), "crowded rail quit")

    def crowded_rail(self, count, server):
        self.close()
        prefs = str(Path(__file__).resolve().parent / "seed-macos-preferences.swift")
        bundle = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
        server.loads.clear()
        server.requested = {}
        server.events.clear()
        origin = f"http://rail.test:{server.server_port}"
        pages = [{"id": str(uuid.uuid4()).upper(), "address": origin + "/" + ("long-title-"*15) + f"{count}-{i}"}
                 for i in range(count)]
        session = {"pages": pages, "selected": pages[0]["id"], "sidebar": True, "pairs": []}
        fixture = self.out / "crowded.plist"
        # A previous workspace can otherwise override the seeded Home session.
        fixture.write_bytes(plistlib.dumps({"kestrel.tabs.restoreOnLaunch": True, "Kestrel.tabs.pinned.v1": b"[]",
                                           "kestrel.workspaces.v1": b"",
                                           "kestrel.tabs.session.v1": json.dumps(session).encode()}))
        run(["swift", prefs, bundle, str(fixture)], timeout=60)
        # Session restore excludes literal loopback addresses. Resolve only this fixture locally.
        self.start(extra_args=("--host-resolver-rules=MAP rail.test 127.0.0.1",))
        launched = Path(run([str(self.helper), str(self.pid), "benchmark-identity"]))
        if launched.resolve() != self.app.resolve():
            raise RuntimeError("Wrong Kestrel build in crowded tab trial")
        # Allow the restored page to attach before moving the document to a Space.
        self.wait(lambda: helper_call(self.helper, self.pid, "count", "Resize tab sidebar")["count"] == 1,
                  "restored sidebar")
        time.sleep(2)
        def fullscreen():
            return helper_call(self.helper, self.pid, "document-fullscreen-state")

        initial = fullscreen()
        record(self.out, self.events, "crowded_start", count=count, **initial)
        capture_screenshot(self.out / f"screens/kestrel-settings-restore-{count}.jpg", quality=85)
        if not initial["full"]:
            helper_call(self.helper, self.pid, "set-document-fullscreen", "on")
        time.sleep(2)
        self.activate()
        try:
            state = self.wait(lambda: (s if (s := fullscreen())["full"] and s["coversDisplay"] else None),
                              "crowded rail native full screen")
        except RuntimeError:
            record(self.out, self.events, "crowded_transition_failed",
                   alive=process_id(self.executable) == self.pid,
                   reports=[f.name for f in (Path.home() / "Library/Logs/DiagnosticReports").glob("Kestrel*.ips")])
            record(self.out, self.events, "crowded_last_state", **fullscreen())
            raise
        record(self.out, self.events, "crowded_fullscreen", count=count, **state)
        time.sleep(1)
        first, last = (pages[i]["address"][len(origin):] for i in (0, -1))
        self.wait(lambda: any(path == first for path, _ in server.events), "first restored page visible")

        def switch(key, target):
            start = time.monotonic()
            self.key(key, "command,control")
            end = self.wait(lambda: next((t for path, t in server.events
                                          if path == target and t >= start), None), "tab visible after two frames")
            if target == last and server.requested[last] >= start:
                phases["request_ms"] = round(1000 * (server.requested[last] - start), 1)
                phases["request_to_visible_ms"] = round(1000 * (end - server.requested[last]), 1)
            return round(1000 * (end - start), 1)

        phases = {}
        cold = switch(25, last)
        if not phases:
            raise RuntimeError("Last tab loaded before first selection")
        warm = [switch(key, target) for _ in range(3) for key, target in [(18, first), (25, last)]]
        if sorted(server.loads) != sorted([first, last]):
            raise RuntimeError(f"Expected two lazy page loads, observed {len(server.loads)}")
        time.sleep(1.5)
        capture_screenshot(self.out / f"screens/kestrel-settings-crowded-{count}.jpg", quality=88)
        exported = self.out / "crowded-export.plist"
        run(["swift", prefs, bundle, "--export", str(exported)], timeout=60)
        saved = json.loads(plistlib.loads(exported.read_bytes())["kestrel.tabs.session.v1"])
        if len(saved["pages"]) != count or saved["selected"] != pages[-1]["id"]:
            raise RuntimeError(f"Control-Command-9 failed. Restored {len(saved['pages'])} pages, selected index {next((i for i, item in enumerate(pages) if item['id'] == saved.get('selected')), None)}")
        record(self.out, self.events, "crowded_rail_passed", count=count)
        return {**phases, "first_switch_ms": cold, "warm_switch_ms": warm, "page_loads": len(server.loads)}

    def shelf_checks(self):
        """Ordinary native full screen, then two large desktop window sizes."""
        def probe(action, *args):
            return helper_call(self.helper, self.pid, action, *args)

        def shot(stage):
            time.sleep(0.6)
            return capture_screenshot(self.out / f"screens/kestrel-settings-shelf-{stage}.jpg", quality=92)

        def toggle(enabled):
            def settled():
                state = probe("fullscreen-state")
                return state if state["full"] == enabled and (not enabled or state["coversDisplay"]) else None
            probe("set-fullscreen", "on" if enabled else "off")
            return self.wait(settled, f"ordinary full screen {enabled}", timeout=14)

        last = "Overflow Bookmark 012"
        more = "More bookmarks"

        def control(title, focused=False):
            for row in probe("layout"):
                if title in (row["AXTitle"], row["AXDescription"]) and row.get("frame"):
                    if not focused or row["AXFocused"] == "1":
                        return row["frame"]
            return None

        def check_last(stage):
            chip = self.wait(lambda: control(last, True), "focused last chip " + stage, timeout=5)
            trigger = control(more)
            if not trigger or abs(chip["y"] - trigger["y"]) > 5:
                raise RuntimeError("Missing overflow trigger beside focused chip")
            edge = trigger["x"] - 8
            if chip["x"] < edge - 756 - 1 or chip["x"] + chip["width"] > edge + 1:
                raise RuntimeError(f"Focused chip outside shelf: {chip}, edge {edge}")
            record(self.out, self.events, "shelf_focus", stage=stage, chip=chip, more=trigger,
                   window=probe("window-bounds"))

        self.wait(lambda: probe("window-bounds"), "ordinary window")
        time.sleep(1)
        full = toggle(True)
        self.key(17, "command")
        self.wait(lambda: control(more), "full-screen bookmark shelf")
        shot("fullscreen")
        record(self.out, self.events, "ordinary_fullscreen_passed", **full)
        toggle(False)
        probe("resize", "1440,960")
        shot("desktop")
        for _ in range(32):
            if control(last, True):
                break
            self.key(48)
        shot("last")
        check_last("before")
        before = probe("window-bounds")
        probe("resize", "1650,1010")
        shot("resized")
        if probe("window-bounds")["width"] <= before["width"]:
            raise RuntimeError("Desktop window did not grow")
        check_last("after")
        probe("context-pointer", last)
        context = shot("context")
        run([str(self.ocr_helper), str(context), "Remove Bookmark"])
        self.key(53)
        self.wait(lambda: control(last), "cancelled bookmark removal")
        probe("pointer", more)
        menu = shot("menu")
        run([str(self.ocr_helper), str(menu), "Overflow Bookmark 001"])
        self.key(53)
        shot("escape")
        self.wait(lambda: control(more, True), "focus returned to More after Escape", timeout=5)
        self.key(49)
        reopened = shot("reopened")
        run([str(self.ocr_helper), str(reopened), "Overflow Bookmark 001"])
        self.key(115)  # Home selects the first item.
        self.key(36)
        self.wait(lambda: self.shelf_visits, "bookmark opened from More")
        # The first request can precede CEF's first painted frame. Retry
        # captures only, never the command that opens the bookmark.
        def destination_visible():
            selected = shot("selected")
            return subprocess.run([str(self.ocr_helper), str(selected), "Bookmark destination"],
                                  capture_output=True, timeout=10).returncode == 0

        self.wait(destination_visible, "painted bookmark destination", timeout=12)
        if self.shelf_visits != ["/bookmark/1"]:
            raise RuntimeError("More opened a wrong or duplicate destination")
        record(self.out, self.events, "bookmark_shelf_passed", opens=len(self.shelf_visits))

    def shelf_fit_checks(self):
        """Make four chips overflow by widening Assistant, then restore space to the page."""
        def probe(action, *args):
            return helper_call(self.helper, self.pid, action, *args)

        def focused(name):
            return probe("focused", name)["focused"]

        def shot(stage):
            record(self.out, self.events, "shelf_fit", stage=stage, window=probe("window-bounds"))
            return capture_screenshot(self.out / f"screens/kestrel-settings-fit-{stage}.jpg", quality=92)

        probe("resize", "1440,960")
        time.sleep(0.7)
        handle = next(row["frame"] for row in probe("layout")
                      if "Resize assistant sidebar" in (row["AXTitle"], row["AXDescription"]))
        x, y = handle["x"] + handle["width"]/2, handle["y"] + handle["height"]/2
        probe("drag", f"{x},{y},{x-140},{y}")
        self.key(17, "command")
        more, last = "More bookmarks", "Overflow Bookmark 004"
        self.wait(lambda: probe("count", more)["count"], "four bookmarks overflowing")
        shot("initial")
        self.wait(lambda: focused("Address bar"), "floating search ready for keyboard input", timeout=5)

        # A matching suggestion must own the click where the shelf used to be.
        # Use a loopback URL so the draft cannot become a remote search.
        destination = self.shelf_base + "/bookmark/2"

        def matching_suggestion():
            if probe("count", more)["count"] or probe("count", last)["count"]:
                return None
            for row in probe("layout"):
                if row["AXRole"] != "AXButton" or not row.get("frame"):
                    continue
                for label in (row["AXDescription"], row["AXTitle"]):
                    if "Overflow Bookmark 002" in label:
                        return label
            return None

        probe("native-key", destination)
        self.wait(matching_suggestion, "suggestion replaced the bookmark shelf", timeout=6)
        self.wait(lambda: destination in probe("fields", "Address bar"), "intact query")
        self.key(0, "command")
        self.key(51)
        self.wait(lambda: probe("count", more)["count"] and focused("Address bar"),
                  "clearing query restored More without taking focus")
        probe("native-key", destination)
        label = self.wait(matching_suggestion, "matching bookmark result")
        shot("suggestion")
        start = len(self.shelf_visits)
        probe("pointer", label)
        self.wait(lambda: destination in probe("fields", "Address bar")
                  and not probe("count", "Attach a file or tab")["count"], "suggestion destination")
        self.wait(lambda: len(self.shelf_visits) > start, "bookmark suggestion request")
        time.sleep(0.8)
        if self.shelf_visits[start:] != ["/bookmark/2"]:
            raise RuntimeError("Duplicate or incorrect suggestion navigation")
        shot("destination")
        self.key(13, "command")
        self.wait(lambda: self.shelf_base + "/left" in probe("fields", "Address bar"), "original tab")
        self.key(17, "command")
        self.wait(lambda: probe("count", more)["count"] and focused("Address bar"), "empty overlay restored")
        record(self.out, self.events, "shelf_suggestion_passed", opens=1)

        def chip(index):
            return f"Overflow Bookmark {index:03d}"

        def tab_to(target, reverse=False):
            self.key(48, "shift" if reverse else None)
            self.wait(lambda: focused(target), "keyboard focus on " + target, timeout=4)

        for index in range(1, 5):
            tab_to(chip(index))
        record(self.out, self.events, "overlay_tab_sequence", sequence=[chip(i) for i in range(1, 5)])
        shot("keyboard")
        attachment = "Attach a file or tab"

        def cancel_attachment_menu(stage):
            time.sleep(0.7)
            try:
                run([str(self.ocr_helper), str(shot(stage)), "Choose a file", "Open tabs"])
            finally:
                self.key(53)
            self.wait(lambda: focused(attachment), "attachment menu cancellation", timeout=4)

        try:
            for index in (3, 2, 1):
                tab_to(chip(index), reverse=True)
            shot("reverse")
            record(self.out, self.events, "overlay_reverse_passed")
            tab_to(attachment, reverse=True)
            shot("paperclip")
            self.key(49)
            cancel_attachment_menu("attachments")
            tab_to(chip(1))
            record(self.out, self.events, "overlay_attachment_passed")
        except RuntimeError as error:
            shot("attachment-error")
            for row in probe("layout"):
                if row["AXFocused"] == "1" or attachment in (row["AXDescription"], row["AXTitle"]):
                    record(self.out, self.events, "attachment_focus_error",
                           role=row["AXRole"], label=row["AXDescription"] or row["AXTitle"],
                           focused=row["AXFocused"], frame=row.get("frame"))
            self.errors.append("Shelf keyboard access: " + str(error))

        probe("pointer", attachment)
        cancel_attachment_menu("attachments-pointer")
        probe("pointer", more)
        time.sleep(0.5)
        self.key(53)
        self.wait(lambda: focused(more), "focused More before widening")
        shot("overflow")
        probe("resize", "1650,1010")
        self.wait(lambda: not probe("count", more)["count"], "More removed after widening")
        shot("expanded")
        try:
            self.wait(lambda: focused(last), "focus after removing More", timeout=5)
        except RuntimeError:
            self.errors.append("Focused More disappeared without handing focus to the last bookmark")
        # Removing 002 selects its successor. The remaining tail removals
        # must walk backwards across the gap, then give focus to search.
        for index, target in [(2, chip(3)), (4, chip(3)), (3, chip(1)), (1, "Address bar")]:
            title = chip(index)
            probe("context-pointer", title)
            time.sleep(0.4)
            self.key(125)
            self.key(36)
            self.wait(lambda: not probe("count", title)["count"], "removed " + title, timeout=5)
            self.wait(lambda: focused(target), "focus moved to " + target, timeout=5)
            record(self.out, self.events, "shelf_removed", index=index, focused=target)
            if index == 2:
                shot("middle")
        shot("empty")
        record(self.out, self.events, "shelf_fit_finished", removed=4)
        self.key(53)

    def panel_reversal_checks(self, mode):
        """Replay both motion paths without writing the runner's accessibility defaults."""
        def probe(action, *args):
            return helper_call(self.helper, self.pid, action, *args)

        def positions():
            frames = {}
            for row in probe("layout"):
                for name in ("Resize tab sidebar", "Resize assistant sidebar", "Site settings"):
                    if name in (row["AXTitle"], row["AXDescription"]) and row.get("frame"):
                        frames[name] = row["frame"]
            return frames if len(frames) == 3 else None

        self.close()
        if mode == "reduced":
            seed_kestrel(self.app, self.out, self.shelf_base, shelf_count=4)
        trace = self.out / f"panels-{mode}.log"
        flag = "--kestrel-motion-audit" if mode == "standard" else "--kestrel-reduced-motion-audit"
        self.start([flag], stderr_path=trace)
        page = self.shelf_base + "/left"
        run(["open", "-a", str(self.app), page])
        self.wait(lambda: page in probe("fields", "Address bar"), "active fixture")
        if not probe("fullscreen-state")["full"]:
            probe("set-fullscreen", "on")
        self.wait(lambda: probe("fullscreen-state")["coversDisplay"], "full-screen fixture")
        time.sleep(1)
        if not probe("count", "New tab")["count"]:
            self.key(1, "command,control")
            time.sleep(0.6)
        if probe("count", "Assistant message")["count"]:
            self.key(14, "command")
            time.sleep(0.6)
        self.key(14, "command")
        self.wait(lambda: probe("focused", "Assistant message")["focused"], "initial composer focus")
        time.sleep(0.5)
        baseline = self.wait(positions, "both resize handles and page controls")
        for panel, code, mods in [("rail", 1, "command,control"), ("assistant", 14, "command")]:
            # A pair of shortcuts alone cannot prove the panel reversed in flight.
            delay = 140
            for attempt in range(6):
                offset = trace.stat().st_size
                probe("native-reverse", code, mods, delay)
                time.sleep(0.7)
                self.wait(lambda: positions() == baseline, "restored " + panel + " and page bounds", timeout=5)
                with trace.open("rb") as stream:
                    stream.seek(offset)
                    events = re.findall(r"KESTREL_TOGGLE system=(\w+) reduced=(\w+) open=(\w+) fraction=([\d.]+)",
                                        stream.read().decode(errors="replace"))
                reduced = mode == "reduced"
                if [(e[1], e[2]) for e in events] != [(str(reduced).lower(), v) for v in ("false", "true")]:
                    raise RuntimeError(f"Missing {mode} {panel} transitions: {events}")
                fractions = [float(e[3]) for e in events]
                if reduced and fractions != [0, 1]:
                    raise RuntimeError(f"Reduce Motion displayed intermediate widths: {fractions}")
                if reduced or 0 < fractions[1] < 1:
                    break
                # Adjust for time spent dispatching the first shortcut before
                # the first display tick. Never accept a settled endpoint.
                delay = min(300, delay + 40) if fractions[1] == 1 else max(60, delay - 30)
            else:
                raise RuntimeError(f"Did not catch {panel} moving: {events}")
            if panel == "assistant":
                self.wait(lambda: probe("focused", "Assistant message")["focused"], "composer after reversal")
            record(self.out, self.events, "panel_reversal_passed", panel=panel, mode=mode,
                   system_reduced=events[-1][0], fractions=fractions, delay_ms=delay, attempts=attempt + 1)
        capture_screenshot(self.out / f"screens/kestrel-settings-panels-{mode}.jpg", quality=92)
        probe("set-fullscreen", "off")
        self.wait(lambda: not probe("fullscreen-state")["full"], "exit panel full screen")
        # AXFullScreen clears before the Space transition finishes.
        # Wait for the document to return to the desktop before sending keys.
        self.wait(lambda: not probe("fullscreen-state")["coversDisplay"], "restored window bounds")
        time.sleep(1)
        if mode == "reduced":
            self.shelf_fit_checks()
        self.key(12, "command")
        self.wait(lambda: not process_id(self.executable), "quit panel fixture")
    def desktop_chrome_checks(self):
        """Review the loaded page, rail, Assistant and split without leaving native full screen."""
        def probe(action, *args):
            return helper_call(self.helper, self.pid, action, *args)

        def frame(label):
            return next((row["frame"] for row in probe("layout") if row.get("frame")
                         and label in (row["AXTitle"], row["AXDescription"])), None)

        def capture(stage, *labels):
            time.sleep(0.9)
            state = probe("document-fullscreen-state")
            if not state["full"] or not state["coversDisplay"]:
                raise RuntimeError("Lost native full screen at " + stage)
            image = capture_screenshot(self.out / f"screens/kestrel-settings-desktop-{stage}.jpg", quality=92)
            run([str(self.ocr_helper), str(image), *labels])

        base = self.shelf_base
        run(["open", "-a", str(self.app), base + "/left"])
        time.sleep(2)
        if not probe("document-fullscreen-state")["full"]:
            probe("set-fullscreen", "on")
        self.wait(lambda: probe("document-fullscreen-state")["coversDisplay"], "loaded full screen")
        capture("page", "Harbour")

        def address():
            return probe("fields", "Address bar")

        def edit_address(expected):
            self.key(37, "command,control")
            self.wait(lambda: probe("focused", "Address bar")["focused"], "editing address")
            self.wait(lambda: expected in address(), "address editor contains " + expected, timeout=5)

        draft_url = base + "/unsent-draft"
        edit_address(base + "/left")
        self.key(0, "command")
        probe("native-key", draft_url)
        self.wait(lambda: draft_url in address(), "typed address draft")
        self.key(123, "command,control,option")
        self.wait(lambda: base + "/bookmark/1" in address(), "previous tab address")
        edit_address(base + "/bookmark/1")
        if draft_url in address():
            raise RuntimeError("Unsent address exposed in the other tab")
        self.key(53)
        self.key(124, "command,control,option")
        self.wait(lambda: base + "/left" in address(), "committed URL after return")
        edit_address(draft_url)
        self.key(53)
        self.wait(lambda: base + "/left" in address(), "Escape restored committed address")
        edit_address(base + "/left")
        self.key(53)
        record(self.out, self.events, "address_draft_passed")
        self.key(1, "command,control")
        self.wait(lambda: not frame("New tab"), "rail hidden")
        capture("rail-hidden", "Harbour")
        self.key(1, "command,control")
        self.wait(lambda: frame("New tab"), "rail restored")
        self.key(14, "command")
        self.wait(lambda: probe("focused", "Assistant message")["focused"], "Assistant composer focus")
        draft = "Unsent layout draft"
        probe("native-key", draft)

        def check_draft(stage):
            capture(stage, "Harbour")
            if draft not in probe("fields", "Assistant message"):
                raise RuntimeError("Assistant draft changed at " + stage)

        check_draft("assistant")
        for label, delta in [("Resize assistant sidebar", -70), ("Resize tab sidebar", 60)]:
            handle = self.wait(lambda: frame(label), label)
            x, y = handle["x"] + handle["width"]/2, handle["y"] + handle["height"]/2
            probe("drag", f"{x},{y},{x+delta},{y}")
            self.wait(lambda: abs(frame(label)["x"] - handle["x"] - delta) < 3, label + " moved")
            check_draft("wide-" + label.split()[1])
            probe("drag", f"{x+delta},{y},{x},{y}")
            self.wait(lambda: abs(frame(label)["x"] - handle["x"]) < 3, label + " restored")
        self.key(14, "command")
        self.wait(lambda: not frame("Assistant message"), "Assistant dismissed")
        self.key(17, "command")
        self.wait(lambda: frame("Attach a file or tab"), "floating search")
        capture("search", "Harbour", "Search or ask anything")
        probe("native-key", base + "/right")
        self.key(124, "command")
        divider = "Resize split panes"
        rect = self.wait(lambda: frame(divider), "split divider")
        capture("split", "Harbour", "Orchard")
        x, y = rect["x"] + rect["width"]/2, rect["y"] + rect["height"]/2
        probe("drag", f"{x},{y},{x+110},{y}")
        self.wait(lambda: frame(divider)["x"] > rect["x"] + 50, "split changed")
        capture("unequal", "Harbour", "Orchard")
        appearance = 'tell application "System Events" to tell appearance preferences to '
        original = run(["osascript", "-e", appearance + "get dark mode"])
        try:
            run(["osascript", "-e", appearance + "set dark mode to true"])
            capture("dark-unequal", "Harbour", "Orchard")
            # The macOS menu bar auto-hides in native full screen.
            moved = frame(divider)
            start = moved["x"] + moved["width"]/2
            probe("drag", f"{start},{y},{x},{y}")
            self.wait(lambda: abs(frame(divider)["x"] - rect["x"]) < 3, "dark split equalised")
            capture("dark-equal", "Harbour", "Orchard")
            run(["osascript", "-e", appearance + "set dark mode to false"])
            capture("light-equal", "Harbour", "Orchard")
        finally:
            run(["osascript", "-e", appearance + "set dark mode to " + original])
        probe("set-fullscreen", "off")
        self.wait(lambda: not probe("document-fullscreen-state")["full"]
                  and not probe("document-fullscreen-state")["coversDisplay"], "ordinary desktop restored")
        time.sleep(1)
        record(self.out, self.events, "desktop_chrome_passed")

    def run_audit(self, settings_only=False):
        if os.getenv("KESTREL_SHELF_ONLY") != "true":
            return self._run_audit(settings_only)
        if os.getenv("RUNNER_ENVIRONMENT") != "github-hosted" or not settings_only or self.engine != "kestrel":
            raise RuntimeError("Disposable hosted Kestrel settings audit required")
        import http.server
        import threading
        from loopback_fixture import LoopbackServer

        visits = []
        class Page(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/bookmark/"):
                    visits.append(self.path)
                    name = "Bookmark destination"
                else:
                    name = "Harbour" if self.path == "/left" else "Orchard"
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write((f"<title>{name}</title><style>body{{font:20px system-ui;"
                                  "margin:48px;color:#203344;background:#eef4f8}</style>"
                                  f"<h1>{name}</h1><p>Desktop layout fixture</p>").encode())

        with LoopbackServer(("127.0.0.1", 0), Page) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                self.shelf_base = f"http://127.0.0.1:{server.server_port}"
                self.shelf_visits = visits
                return self._run_audit(settings_only, self.shelf_base)
            finally:
                server.shutdown()

    def _run_audit(self, settings_only, shelf_base=None):
        if self.engine == "kestrel":
            seed_kestrel(self.app, self.out, shelf_base)
        try:
            # Each paired trial seeds and opens its own fixture. Never restore
            # the previous build's 200 tabs against a retired loopback server.
            if not (settings_only and os.getenv("KESTREL_RAIL_ONLY") == "true"):
                self.start()
            if settings_only:
                (self.out / "screens").mkdir(exist_ok=True)
                checks = [self.organisation_checks, self.profile_checks, self.profile_menu_checks, self.crowded_rail_checks]
                if os.getenv("KESTREL_RAIL_ONLY") == "true":
                    checks = [self.crowded_rail_checks]
                elif os.getenv("KESTREL_UPGRADE_ONLY") == "true":
                    if not os.getenv("KESTREL_UPGRADE_FROM"):
                        raise RuntimeError("Upgrade replay requires a verified preview")
                    checks = [self.upgrade_checks]
                elif os.getenv("KESTREL_POWER_ONLY") == "true":
                    # macOS can reopen in full screen and hide the manual sleep menu.
                    checks = [self.sleep_checks, self.power_mode_checks, self.power_checks, self.crowded_rail_checks]
                elif os.getenv("KESTREL_EVERYDAY_ONLY") == "true":
                    checks = [self.journal_checks, self.download_checks, self.upload_checks]
                elif os.getenv("KESTREL_SHELF_ONLY") == "true":
                    def private_windows():
                        self.reading_checks(isolation_only=True)

                    def standard_panels():
                        self.panel_reversal_checks("standard")

                    def reduced_panels():
                        self.panel_reversal_checks("reduced")

                    checks = [self.shelf_checks, self.desktop_chrome_checks, private_windows,
                              standard_panels, reduced_panels]
                elif os.getenv("KESTREL_PANELS_ONLY") == "true":
                    self.capture_settings(focused=True)
                    checks = []
                elif os.getenv("KESTREL_MEDIA_ONLY") == "true":
                    checks = [self.media_checks]
                elif os.getenv("KESTREL_WINDOWS_ONLY") == "true":
                    checks = [self.reading_checks]
                elif os.getenv("KESTREL_READING_ONLY") == "true":
                    checks = [self.download_checks, self.session_checks, self.mixed_session_checks,
                              self.crowded_rail_checks, self.reading_checks]
                elif os.getenv("KESTREL_RAIL_COMPARED") == "true":
                    # The paired step has already checked the candidate at all three sizes.
                    checks = [self.organisation_checks, self.profile_checks, self.profile_menu_checks]
                elif os.getenv("KESTREL_ORGANISATION_ONLY") != "true":
                    checks.append(self.reading_checks)
                    self.capture_settings(focused=True)
                    checks = [self.session_checks, self.download_checks, self.media_checks, self.window_checks,
                              self.sleep_checks, self.draft_checks, self.audio_checks, self.upgrade_checks] + checks
                for check in checks:
                    try:
                        check()
                    except Exception as error:
                        capture_screenshot(self.out / f"screens/kestrel-settings-error-{check.__name__}.jpg", quality=88)
                        self.errors.append(f"{check.__name__}: {error}")
                        if process_id(self.executable):
                            self.key(53)
                result = {"passed": not self.errors, "errors": self.errors}
                write_json(self.out / "result.json", result)
                if self.errors:
                    print(json.dumps(result), flush=True)
                return result
            self.capture_layouts()
            if self.engine == "kestrel":
                self.capture_settings()
            self.inventory()
            self.activate_all()
        finally:
            self.close()
        self.skipped_actions.extend(self.omitted_menu_rows)
        write_json(self.out / "actions.json", {"clicked": self.action_results, "skipped": self.skipped_actions})
        result = {
            "engine": self.engine,
            "app": str(self.app),
            "passed": not self.errors,
            "errors": self.errors,
            "topLevelMenus": menu_titles(self.pid) if process_id(self.executable) else [],
            "menusOpened": len(self.menus),
            "submenusOpened": sum(1 for menu in self.menus if len(menu["path"]) > 1),
            "rowsEnumerated": sum(len(menu["rows"]) for menu in self.menus),
            "omittedHiddenOrOverlappedRows": sum(len(menu.get("omittedRows", [])) for menu in self.menus),
            "enabledSubmenusClicked": sum(1 for action in self.submenu_results if action.get("clicked")),
            "submenusFailed": sum(1 for action in self.submenu_results if not action.get("clicked")),
            "enabledLeavesClicked": sum(1 for action in self.action_results if action.get("clicked")),
            "enabledLeavesFailed": sum(1 for action in self.action_results if not action.get("clicked")),
            "skipped": self.skipped_actions,
        }
        write_json(self.out / "result.json", result)
        return result


def write_json(path, value):
    Path(path).write_text(json.dumps(value, indent=2, ensure_ascii=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", choices=["kestrel", "ardia"])
    parser.add_argument("app", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("helper", type=Path)
    parser.add_argument("--ocr-helper", type=Path)
    parser.add_argument("--settings-only", action="store_true")
    args = parser.parse_args()
    if args.settings_only and args.engine != "kestrel":
        parser.error("Settings checks require Kestrel")
    if os.environ.get("CI") != "true":
        parser.error("Run this on a disposable CI desktop")
    if not args.app.is_dir():
        parser.error(f"App bundle does not exist: {args.app}")
    args.out.mkdir(parents=True, exist_ok=True)
    audit = MenuAudit(args.app, args.out, args.helper, args.engine, args.ocr_helper)
    result = audit.run_audit(args.settings_only)
    if not result["passed"]:
        raise SystemExit(1)
    print(json.dumps(result, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
