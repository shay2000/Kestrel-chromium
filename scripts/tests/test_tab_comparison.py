import json
from pathlib import Path
import runpy
import tempfile
import unittest


comparison = runpy.run_path(str(Path(__file__).resolve().parents[1] / "summarize-tab-comparison.py"))


def sample(ms):
    return dict(page_loads=2, request_ms=ms, request_to_visible_ms=10,
                first_switch_ms=ms + 10, warm_switch_ms=[ms + 50, ms, ms, ms + 2, ms + 4, ms - 1])


class TabComparisonTests(unittest.TestCase):
    def test_launch_medians_and_pairs_use_matching_suffixes(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for suffix, before, after in [("", 10, 17), ("-2", 20, 11), ("-3", 30, 38)]:
                for build, ms in [("baseline", before), ("candidate", after)]:
                    trial = root / (build + suffix)
                    (trial / "screens").mkdir(parents=True)
                    (trial / "result.json").write_text('{"passed": true}')
                    (trial / "screens/kestrel-settings-crowded.json").write_text(
                        json.dumps({str(n): sample(ms) for n in (50, 100, 200)}))
            report = comparison["summary"](root)
            self.assertIn("| 50 | First switch | 30.00 | 27.00 | +7.00 | 1/3 |", report)
            self.assertIn("| 100 | First warm switch | 70.00 | 67.00 | +7.00 | 1/3 |", report)
            self.assertIn("| 200 | All six warm switches | 21.00 | 18.00 | +7.00 | 1/3 |", report)
            (trial / "result.json").write_text('{"passed": false}')
            with self.assertRaisesRegex(ValueError, "candidate-3"):
                comparison["summary"](root)

    def test_rejects_incomplete_or_inconsistent_trials(self):
        for change in [dict(page_loads=3), dict(warm_switch_ms=[12] * 5),
                       dict(request_ms=None), dict(first_switch_ms=30),
                       dict(warm_switch_ms=[float("nan")] * 6), dict(request_to_visible_ms=-1)]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                comparison["timings"]({**sample(15), **change})


if __name__ == "__main__":
    unittest.main()
