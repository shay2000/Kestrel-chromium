from pathlib import Path
import runpy
import unittest


check = runpy.run_path(str(Path(__file__).resolve().parents[1] / "check-bundled-engine.py"))["check"]


class EngineTests(unittest.TestCase):
    def test_release_numbers_and_stale_cache(self):
        manifest = {"cef": "158.0.7+g8900448+chromium-158.0.8127.108", "chromium": "158.0.8127.108"}
        parts = [158, 0, 7, 123, 158, 0, 8127, 108]
        check(manifest, parts.__getitem__)
        for i in [2, 7]:
            stale = parts.copy()
            stale[i] -= 1
            with self.assertRaises(SystemExit):
                check(manifest, stale.__getitem__)
