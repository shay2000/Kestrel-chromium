import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest
import zipfile


spec = importlib.util.spec_from_file_location("check_update_archive",
                                             Path(__file__).resolve().parents[1] / "check_update_archive.py")
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)


class ArchiveMetadataTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "fixture.zip"
        self.info = plistlib.dumps(dict(CFBundleIdentifier="test.probe", CFBundleVersion="42",
                                        CFBundleShortVersionString="2.0"))
        with zipfile.ZipFile(self.path, "w") as archive:
            archive.writestr("Probe.app/Contents/Info.plist", self.info)
            archive.writestr("Probe.app/Contents/Helpers/Child.app/Contents/Info.plist", b"child")
        self.expected = dict(identifier="test.probe", version="42", display_version="2.0")

    def check(self, **changes):
        fields = dict(self.expected, length=self.path.stat().st_size)
        checker.check_archive(self.path, **dict(fields, **changes))

    def test_nested_helper_is_not_the_host(self):
        self.check()

    def test_initial_build_still_checks_identity_without_feed(self):
        self.check(length=None)
        with self.assertRaisesRegex(ValueError, "CFBundleIdentifier"):
            self.check(length=None, identifier="wrong")

    def test_mismatched_release_metadata(self):
        for field, value in (("identifier", "other"), ("version", "41"),
                             ("display_version", "1.9"), ("length", 1)):
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "mismatch"):
                self.check(**{field: value})

    def test_ambiguous_or_traversing_paths(self):
        for name, reason in (("Other.app/Contents/Info.plist", "one top-level"),
                             ("Probe.app/Contents/INFO.plist", "ambiguous"),
                             ("Probe.app/../Info.plist", "invalid archive path")):
            with self.subTest(name=name):
                original = self.path.read_bytes()
                with zipfile.ZipFile(self.path, "a") as archive:
                    archive.writestr(name, self.info)
                with self.assertRaisesRegex(ValueError, reason):
                    self.check()
                self.path.write_bytes(original)
