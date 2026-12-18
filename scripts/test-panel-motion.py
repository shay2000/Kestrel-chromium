"""Exercise the disposable Mac audit without launching a browser."""
from pathlib import Path
import runpy
import unittest

audit = runpy.run_path(str(Path(__file__).with_name("macos-interaction-audit.py")))


class PanelTests(unittest.TestCase):
    def test_variable_refresh_and_missing_samples(self):
        trace = {"delivery": "KESTREL_PANEL target=1 ticks=4 gaps_ms=[17, 17, 45] periods_ms=[16.67, 8.33, 16.67]"}
        result = audit["panel_summary"]([[trace, {"duration_ms": 2}], [], [trace, trace]])
        self.assertEqual(result["missing_traces"], 2)
        self.assertEqual(result["over_two_periods"], 2)
        self.assertEqual(result["native_resize"]["median_ms"], 2)
        self.assertEqual(result["callback"], {"count": 3, "median_ms": 17, "p95_ms": 45, "worst_ms": 45})

    def test_cycles_restore_both_panels(self):
        class Replay(audit["Audit"]):
            def __init__(self):
                self.events = []
                self.visible = {"New tab": True, "Assistant message": False}
                self.summaries = []

            def key(self, key, modifiers):
                field = {(1, "command,control"): "New tab", (14, "command"): "Assistant message"}[key, modifiers]
                self.visible[field] = not self.visible[field]

            def count(self, field):
                return int(self.visible[field])

            def motion(self, name, action, visible, capture):
                if capture or visible():
                    raise AssertionError(name)
                action()
                if not visible():
                    raise AssertionError(name)

            def record(self, label, **event):
                self.summaries.append(event["transitions"])

        replay = Replay()
        replay.warm_sidebar_cycles()
        self.assertEqual(replay.visible, {"New tab": True, "Assistant message": False})
        self.assertEqual(replay.summaries, [10] * 4)


if __name__ == "__main__":
    unittest.main()
