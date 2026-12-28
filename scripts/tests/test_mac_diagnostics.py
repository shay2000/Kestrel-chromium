import json
from pathlib import Path
import runpy
import tempfile
import unittest
import uuid


driver = runpy.run_path(str(Path(__file__).parents[1] / "test-mac-diagnostics.py"))
validate = driver["validate"]
verify_discard = driver["verify_discard"]


class MacDiagnosticsTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / f"Kestrel-Diagnostics-{uuid.uuid4()}.json"
        self.report = {
            "schemaVersion": 1, "outcome": "completed", "mode": "quick", "durationSeconds": 25,
            "display": {"reduceMotion": False}, "trace": {}, "powerSummary": {"sampleCount": 2},
            "powerSamples": [{"elapsed": 0}, {"elapsed": 20}],
            "checks": [{"id": name, "status": "recorded", "detail": "private fixture text"}
                       for name in ("display", "power", "panels", "tabs", "battery", "browser", "webRTC", "other")]
        }

    def check_report(self, expected="completed"):
        self.path.write_text(json.dumps(self.report))
        return validate(self.path, expected)

    def test_summary_only_returns_safe_fields(self):
        self.report["checks"][4]["status"] = "unavailable"
        result = self.check_report()
        self.assertEqual(result["checks"], 8)
        self.assertEqual(result["status"]["battery"], "unavailable")
        self.assertNotIn("private fixture text", json.dumps(result))
        self.assertNotIn("other", json.dumps(result))

    def test_stopped_report_may_be_partial(self):
        self.report.update(outcome="stopped", checks=[], powerSamples=[], powerSummary={"sampleCount": 0})
        self.assertEqual(self.check_report("stopped")["powerSamples"], 0)
        with self.assertRaises(RuntimeError):
            self.check_report()

    def test_full_must_reach_battery_phase_and_withhold_short_estimates(self):
        self.report.update(mode="full", outcome="stopped", durationSeconds=125, batteryStartSeconds=120)
        self.report["checks"].append({"id": "transitions", "detail": "no changes", "status": "incomplete"})
        self.report["checks"][4]["status"] = "incomplete"
        self.path.write_text(json.dumps(self.report))
        with self.assertRaisesRegex(RuntimeError, "guided"):
            validate(self.path, "stopped", mode="full")
        self.report["powerSamples"][-1]["elapsed"] = 124
        self.path.write_text(json.dumps(self.report))
        self.assertEqual(validate(self.path, "stopped", mode="full")["mode"], "full")
        self.report["powerSummary"]["battery"] = {"averageWatts": 42}
        self.path.write_text(json.dumps(self.report))
        with self.assertRaisesRegex(RuntimeError, "insufficient data"):
            validate(self.path, "stopped", mode="full")

    def test_reduce_motion_exempts_only_panels(self):
        self.report["checks"][2]["status"] = "unavailable"
        with self.assertRaisesRegex(RuntimeError, "panels"):
            self.check_report()
        self.report["display"]["reduceMotion"] = True
        self.check_report()
        self.report["checks"][5]["status"] = "incomplete"
        with self.assertRaisesRegex(RuntimeError, "browser"):
            self.check_report()

    def test_inconsistent_reports_rejected(self):
        for key, invalid in [
            ("schemaVersion", True), ("mode", "battery"), ("durationSeconds", float("nan")),
            ("checks", self.report["checks"][:-2]), ("checks", self.report["checks"] * 2),
            ("powerSamples", [{"elapsed": 2}, {"elapsed": 1}]), ("powerSummary", {"sampleCount": 0}),
        ]:
            with self.subTest(key=key):
                valid = self.report[key]
                self.report[key] = invalid
                with self.assertRaises(RuntimeError):
                    self.check_report()
                self.report[key] = valid

    def test_discard_rejects_new_or_overwritten_reports(self):
        self.path.write_bytes(b"existing")
        saved = {self.path: self.path.read_bytes()}
        before = {self.path}
        verify_discard(self.path.parent, before, saved)
        extra = self.path.parent / f"Kestrel-Diagnostics-{uuid.uuid4()}.json"
        extra.touch()
        with self.assertRaisesRegex(RuntimeError, "set of reports"):
            verify_discard(self.path.parent, before, saved)
        extra.unlink()
        self.path.write_bytes(b"other")
        with self.assertRaisesRegex(RuntimeError, "changed a saved report"):
            verify_discard(self.path.parent, before, saved)

    def test_ordinary_timing_evidence_excludes_tab_data(self):
        self.report["outcome"] = "stopped"
        for timing in ({"offsetMS": 300, "kind": "cold", "createEndMS": 9.1}, {"offsetMS": 300, "kind": "warm", "reuseMS": 1.5}):
            self.report["trace"]["selections"] = [timing]
            self.path.write_text(json.dumps(self.report))
            result = validate(self.path, "stopped", tab_sample=True)
            self.assertEqual(result["tabSelections"], 1)
        for samples in ([], [{"kind": "cold"}], [{"kind": "warm", "reuseMS": -1}],
                        [{"kind": "warm", "reuseMS": 1, "url": "private fixture text"}]):
            self.report["trace"]["selections"] = samples
            self.path.write_text(json.dumps(self.report))
            with self.assertRaisesRegex(RuntimeError, "tab timing") as caught:
                validate(self.path, "stopped", tab_sample=True)
            self.assertNotIn("private fixture text", str(caught.exception))

    def test_report_symlink_rejected(self):
        self.path.symlink_to(self.path.parent / "missing")
        with self.assertRaisesRegex(RuntimeError, "regular report"):
            validate(self.path, "completed")
