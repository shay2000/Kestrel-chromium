from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from consent_reference import check_implied


class ConsentReferenceTests(unittest.TestCase):
    def setUp(self):
        self.default = dict(loaded=True, banner=False, decision=True, explicit=False,
                            implied=True, gdpr=False, optional=True)
        self.states = [dict(mode=mode, state=self.default.copy())
                       for mode in ("initial", "exempt", "enabled", "disabled")]

    def test_only_unchanged_defaults_compare(self):
        check_implied(self.states, self.default)
        for field in self.default:
            for state in [self.default, *(row["state"] for row in self.states)]:
                with self.subTest(field=field), self.assertRaises(ValueError):
                    state[field] = not state[field]
                    check_implied(self.states, self.default)
                state[field] = not state[field]

    def test_missing_checks_and_matched_explicit_opt_in_are_rejected(self):
        with self.assertRaises(ValueError):
            check_implied(self.states[:-1], self.default)
        self.default["explicit"] = True
        for row in self.states:
            row["state"]["explicit"] = True
        with self.assertRaises(ValueError):
            check_implied(self.states, self.default)
