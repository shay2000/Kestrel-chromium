"""The private storage audit must detect deliberately planted test values."""
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock


spec = importlib.util.spec_from_file_location(
    "menu_audit", Path(__file__).resolve().parents[1] / "test-menu-hierarchy-macos.py")
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


class PrivateMarkerTests(unittest.TestCase):
    bundle = "com.shayprasad.Kestrel"
    token = "incognito-test-0123456789"

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.home = Path(directory.name)
        environment = mock.patch.dict(os.environ, HOME=str(self.home), RUNNER_ENVIRONMENT="github-hosted")
        environment.start()
        self.addCleanup(environment.stop)

    def test_rejects_empty_scan_wrong_app_or_non_runner(self):
        with self.assertRaisesRegex(RuntimeError, "Missing disposable"):
            audit.check_private_marker(self.bundle, self.token)
        with self.assertRaisesRegex(RuntimeError, "hosted Kestrel"):
            audit.check_private_marker("other", self.token)
        with mock.patch.dict(os.environ, RUNNER_ENVIRONMENT="local"):
            with self.assertRaisesRegex(RuntimeError, "hosted Kestrel"):
                audit.check_private_marker(self.bundle, self.token)

    def test_detects_marker_in_filename_without_disclosing_it(self):
        folder = self.home / "Library/Caches" / self.bundle
        folder.mkdir(parents=True)
        (folder / self.token).touch()
        with self.assertRaisesRegex(RuntimeError, "filename") as caught:
            audit.check_private_marker(self.bundle, self.token)
        self.assertNotIn(self.token, str(caught.exception))

    def test_detects_plain_and_utf16_values_without_reporting_the_secret(self):
        for relative in (f"Application Support/{self.bundle}/CefSwift/Default/History",
                         f"Caches/{self.bundle}/Cache", f"Preferences/{self.bundle}.plist",
                         f"Saved Application State/{self.bundle}.savedState/windows.plist",
                         "Logs/Kestrel_debug.log"):
            path = self.home / "Library" / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            for encoding in ("utf8", "utf-16le", "utf-16be"):
                with self.subTest(path=relative, encoding=encoding):
                    path.write_bytes(b"prefix" + self.token.encode(encoding) + b"suffix")
                    with self.assertRaisesRegex(RuntimeError, "Private marker") as caught:
                        audit.check_private_marker(self.bundle, self.token)
                    self.assertNotIn(self.token, str(caught.exception))
            path.write_bytes(b"ordinary")
        self.assertEqual(audit.check_private_marker(self.bundle, self.token), 5)
