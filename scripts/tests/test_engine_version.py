from pathlib import Path
import runpy
import unittest


check = runpy.run_path(str(Path(__file__).resolve().parents[1] / "check-bundled-engine.py"))["check"]


class EngineTests(unittest.TestCase):
    def test_release_numbers_and_stale_cache(self):
        manifest = {"cef": "156.0.31+ge603d97+chromium-156.0.8078.100", "chromium": "156.0.8078.100"}
        parts = [156, 0, 31, 123, 156, 0, 8078, 100]
        check(manifest, parts.__getitem__)
        for i in [2, 7]:
            stale = parts.copy()
            stale[i] -= 1
            with self.assertRaises(SystemExit):
                check(manifest, stale.__getitem__)
