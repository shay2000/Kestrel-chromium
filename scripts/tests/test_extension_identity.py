import importlib.util
from pathlib import Path
import unittest


spec = importlib.util.spec_from_file_location("audit", Path(__file__).resolve().parents[1] / "macos-interaction-audit.py")
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


class ExtensionIdentityTests(unittest.TestCase):
    def setUp(self):
        self.page = dict(kind="ready", tabId=10, windowId=20, id="fixture", badge="A")
        self.popup = dict(self.page, kind="popup", live=[10, 11], events=[["created", 10, 20]])

    def test_pinned_action_is_adjacent_and_left_of_assistant(self):
        action = dict(x=887, y=66, width=26, height=30)
        assistant = dict(x=917, y=67, width=100, height=28)
        self.assertEqual(audit.verify_toolbar_position(action, assistant), 4)
        for change in (dict(x=1018), dict(x=900), dict(x=800), dict(y=101)):
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                audit.verify_toolbar_position(dict(action, **change), assistant)

    def test_artwork_requires_both_icon_and_badge_for_selected_tab(self):
        a = dict(blue=80, red=60, orange=0, green=0)
        b = dict(blue=0, red=0, orange=80, green=60)
        audit.verify_action_pixels("A", a)
        audit.verify_action_pixels("B", b)
        for pixels in (b, dict(a, red=0), dict(a, blue=0)):
            with self.assertRaises(RuntimeError):
                audit.verify_action_pixels("A", pixels)

    def test_window_transfer_preserves_native_ids_and_evidence(self):
        current, live, events = audit.verify_popup(self.page, [self.popup], {9})
        self.assertEqual((current["tabId"], current["windowId"]), (10, 20))
        self.assertEqual((live, events), (self.popup["live"], self.popup["events"]))

    def test_same_badge_does_not_prove_identity(self):
        for changes in (dict(tabId=11), dict(windowId=21), dict(id="replacement"), dict(live=[11])):
            with self.subTest(changes=changes), self.assertRaises(RuntimeError):
                audit.verify_popup(self.page, [dict(self.popup, **changes)], set())

    def test_missing_duplicate_or_reloaded_target(self):
        for reports in ([], [self.popup, self.popup], [self.page], [self.page, self.popup]):
            with self.subTest(reports=reports), self.assertRaises(RuntimeError):
                audit.verify_popup(self.page, reports, set())

    def test_closed_targets_must_disappear(self):
        with self.assertRaises(RuntimeError):
            audit.verify_popup(self.page, [self.popup], {11})
        removed = dict(self.popup, events=[["removed", 10, 20]])
        with self.assertRaises(RuntimeError):
            audit.verify_popup(self.page, [removed], set())

    def test_lifecycle_requires_order_and_stable_window_until_removal(self):
        events = [[event, 10, 20] for event in ("created", "activated", "loading", "complete", "removed")]
        audit.verify_lifecycles({10: 20}, events + [["created", 11, 21]])
        for invalid in (events[1:], events[:-1], events[::-1], events + events,
                        events[:-1] + [["removed", 10, 21]]):
            with self.subTest(events=invalid), self.assertRaises(RuntimeError):
                audit.verify_lifecycles({10: 20}, invalid)

    def test_worker_wakeup_needs_two_distinct_instances(self):
        audit.verify_worker_wake("first", "replacement")
        for before, after in (("same", "same"), (None, "next"), ("first", "")):
            with self.subTest(before=before, after=after), self.assertRaises(RuntimeError):
                audit.verify_worker_wake(before, after)

    def test_signed_update_only_adds_loopback_host_and_version(self):
        import json
        import os
        import subprocess
        import sys
        import tempfile
        from unittest.mock import patch
        import zipfile

        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, {"KESTREL_SIGNED_IMPORT": "true"}):
            audit_driver = audit.Audit(None, Path(folder) / "out", None, None, None, None)
            source = audit_driver.package()
            signer = Path(audit.__file__).with_name("sign-audit-extension.py")
            identity = subprocess.check_output([sys.executable, signer, source], text=True).strip()
            self.assertRegex(identity, r"^[a-p]{32}$")
            with zipfile.ZipFile(source.with_suffix(".crx")) as first, \
                    zipfile.ZipFile(source.with_suffix(".update.crx")) as second:
                self.assertEqual(first.namelist(), second.namelist())
                for name in first.namelist():
                    if name != "manifest.json":
                        self.assertEqual(first.read(name), second.read(name))
                self.assertIn(identity.encode(), first.read("worker.js"))
                expected = json.loads(first.read("manifest.json"))
                self.assertEqual(expected["version"], "1.0.0")
                self.assertEqual(expected["host_permissions"], ["http://127.0.0.1/*"])
                expected["version"] = "2.0.0"
                expected["host_permissions"].append("http://localhost/*")
                self.assertEqual(json.loads(second.read("manifest.json")), expected)
