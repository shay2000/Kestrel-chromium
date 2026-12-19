from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
try:
    from packaged_recovery import visible
finally:
    sys.path.pop(0)


class RecoverySelectionTests(unittest.TestCase):
    def setUp(self):
        self.left = dict(AXTitle="Left pane: A", AXSelected="0", frame={"x": 10},
                         onscreen=True, insideMainWindow=True)
        self.right = dict(self.left, AXTitle="", AXDescription="Right pane: B",
                          frame={"x": 300}, AXSelected="1")

    def test_selection_and_order_are_live(self):
        self.assertTrue(visible([self.left, self.right]))
        for change in [dict(frame={"x": 5}), dict(AXSelected="0"), dict(onscreen=False),
                       dict(insideMainWindow=False), dict(frame=None), dict(AXDescription="Tab")]:
            self.assertFalse(visible([self.left, dict(self.right, **change)]))

    def test_requires_exactly_one_of_each(self):
        for rows in ([], [self.left], [self.right], [self.left, self.right, self.left],
                     [dict(self.left, AXSelected="1"), self.right]):
            self.assertFalse(visible(rows))
