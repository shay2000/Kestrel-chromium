import copy
import importlib.util
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("session_snapshot", ROOT / "scripts/session_snapshot.py")
session_snapshot = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(session_snapshot)

FIRST = "11111111-1111-4111-8111-111111111111"
SECOND = "22222222-2222-4222-8222-222222222222"
REPLACEMENT = "33333333-3333-4333-8333-333333333333"
SHARED_ADDRESS = "https://example.org/shared"
OTHER_ADDRESS = "https://example.org/other"


def fixture():
    """Two distinct page IDs at the same eligible address; no selected pins."""
    return {
        "pages": [
            {"id": FIRST, "address": SHARED_ADDRESS},
            {"id": SECOND, "address": SHARED_ADDRESS},
        ],
        "selected": SECOND,
        "sidebar": True,
        "pairs": [],
    }


class SessionIdentityChecks(unittest.TestCase):
    def test_identical_snapshot_passes(self):
        before = fixture()
        snapshot = session_snapshot.compare_sessions(before, copy.deepcopy(before))
        self.assertEqual(len(snapshot["pages"]), 2)
        self.assertEqual(snapshot["selected"], SECOND)

    def test_identity_changes_fail_independently_at_a_constant_count(self):
        mutations = {
            "swapped IDs": lambda s: (s["pages"][0].update(id=SECOND), s["pages"][1].update(id=FIRST)),
            "replaced ID": lambda s: s["pages"][0].update(id=REPLACEMENT),
            "duplicated ID": lambda s: (s["pages"][1].update(id=FIRST), s.update(selected=FIRST)),
            "selection only": lambda s: s.update(selected=FIRST),
            "destination only": lambda s: s["pages"][1].update(address=OTHER_ADDRESS),
        }
        for label, mutate in mutations.items():
            with self.subTest(label=label):
                before = fixture()
                after = copy.deepcopy(before)
                mutate(after)
                self.assertEqual(len(after["pages"]), 2)
                with self.assertRaises(session_snapshot.SessionSnapshotError) as caught:
                    session_snapshot.compare_sessions(before, after)
                message = str(caught.exception)
                self.assertRegex(message, r"^(pages\[[01]\]\.(id|address)|selected):")
                self.assertNotIn("example.org", message)
                self.assertNotIn(FIRST, message)
                self.assertNotIn(SECOND, message)

    def test_selected_id_must_exist(self):
        session = fixture()
        session["selected"] = REPLACEMENT
        with self.assertRaisesRegex(session_snapshot.SessionSnapshotError, r"^selected:"):
            session_snapshot.compare_sessions(fixture(), session)

    def test_pair_identity_and_fraction_are_compared(self):
        before = fixture()
        before["pages"].append({"id": REPLACEMENT, "address": SHARED_ADDRESS})
        before["pairs"] = [{"left": FIRST, "right": SECOND, "fraction": 0.63}]
        after = copy.deepcopy(before)
        self.assertEqual(session_snapshot.compare_sessions(before, after)["pairs"][0][2], 0.63)

        after["pairs"][0]["fraction"] = 0.6300001
        session_snapshot.compare_sessions(before, after)  # documented tolerance

        for field, value in (("left", REPLACEMENT), ("right", REPLACEMENT), ("fraction", 0.5), ("third", REPLACEMENT)):
            with self.subTest(field=field):
                after = copy.deepcopy(before)
                after["pairs"][0][field] = value
                with self.assertRaises(session_snapshot.SessionSnapshotError) as caught:
                    session_snapshot.compare_sessions(before, after)
                self.assertRegex(str(caught.exception), rf"^pairs\[0\]\.{field}:")
                self.assertNotIn("example.org", str(caught.exception))

    def test_layout_flags_cannot_silently_change_type(self):
        for value in (1, "false", [], None):
            with self.subTest(value=value):
                session = fixture()
                session["sidebar"] = value
                with self.assertRaisesRegex(session_snapshot.SessionSnapshotError, "^sidebar:"):
                    session_snapshot.session_snapshot(session)
                session = fixture()
                session["pairs"] = [{"left": FIRST, "right": SECOND, "fraction": 0.5, "stacked": value}]
                if value is None:  # Optional on older split records.
                    self.assertIs(session_snapshot.session_snapshot(session)["pairs"][0][3], False)
                    continue
                with self.assertRaisesRegex(session_snapshot.SessionSnapshotError, r"^pairs\[0\]\.stacked:"):
                    session_snapshot.session_snapshot(session)

    def test_pin_archive_identity_is_compared(self):
        before = [{"page": {"id": FIRST, "title": "Pinned", "urlString": SHARED_ADDRESS},
                   "customTitle": None}]
        after = copy.deepcopy(before)
        self.assertEqual(session_snapshot.compare_pin_archives(before, after)[0][0], FIRST)

        for label, mutate in {
            "replaced ID": lambda a: a[0]["page"].update(id=REPLACEMENT),
            "changed address": lambda a: a[0]["page"].update(urlString=OTHER_ADDRESS),
        }.items():
            with self.subTest(label=label):
                changed = copy.deepcopy(before)
                mutate(changed)
                with self.assertRaisesRegex(session_snapshot.SessionSnapshotError, r"^pins\[0\]\."):
                    session_snapshot.compare_pin_archives(before, changed)

        duplicated = copy.deepcopy(before)
        duplicated.append(copy.deepcopy(before[0]))
        with self.assertRaisesRegex(session_snapshot.SessionSnapshotError, r"^pins\[1\]\.page\.id: duplicated"):
            session_snapshot.compare_pin_archives(before, duplicated)

    def test_malformed_archives_are_rejected_without_values(self):
        session = fixture()
        session["pages"][1]["id"] = FIRST
        with self.assertRaisesRegex(session_snapshot.SessionSnapshotError, r"^pages\[1\]\.id: duplicated"):
            session_snapshot.session_snapshot(session)

        session = fixture()
        del session["pages"][1]["address"]
        with self.assertRaisesRegex(session_snapshot.SessionSnapshotError, r"^pages\[1\]\.address:"):
            session_snapshot.session_snapshot(session)


if __name__ == "__main__":
    unittest.main()
