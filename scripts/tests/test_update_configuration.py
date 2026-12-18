import plistlib
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
BUILD_SCRIPT = ROOT / "build.sh"
INFO_PLIST = ROOT / "KestrelWebKit" / "Info.plist"
UPDATER_SOURCE = ROOT / "KestrelWebKit" / "KestrelUpdater.swift"
VERSION_FILE = ROOT / "VERSION"

EXPECTED_FEED = "https://github.com/shay2000/Kestrel-chromium/releases/latest/download/appcast.xml"
EXPECTED_BUNDLE_ID = "com.shayprasad.Kestrel"


def build_assignments():
    text = BUILD_SCRIPT.read_text()
    strings = dict(re.findall(r'^set_plist_string\s+(\S+)\s+"([^"]*)"', text, re.MULTILINE))
    booleans = dict(re.findall(r'^set_plist_bool\s+(\S+)\s+(true|false)\s*$', text, re.MULTILINE))
    return text, strings, booleans


class UpdateConfiguration(unittest.TestCase):
    def setUp(self):
        self.build_text, self.strings, self.booleans = build_assignments()
        self.info = plistlib.loads(INFO_PLIST.read_bytes())

    def test_source_and_build_feed_target_the_chromium_repository(self):
        self.assertEqual(self.strings.get("SUFeedURL"), EXPECTED_FEED)
        self.assertEqual(self.info.get("SUFeedURL"), EXPECTED_FEED)
        self.assertNotIn("Kestrel-Browser", self.info.get("SUFeedURL", ""))

    def test_public_key_and_bundle_identity_are_consistent(self):
        public_key = self.info.get("SUPublicEDKey")
        self.assertTrue(public_key)
        self.assertEqual(self.strings.get("SUPublicEDKey"), public_key)
        match = re.search(r"--bundle-id\s+(\S+)", self.build_text)
        self.assertIsNotNone(match)
        self.assertEqual(match.group(1), EXPECTED_BUNDLE_ID)

    def test_automatic_checks_are_enabled_in_source_and_build(self):
        for key in ("SUEnableAutomaticChecks", "SUEnableInstallerLauncherService"):
            self.assertIs(self.info.get(key), True)
            self.assertEqual(self.booleans.get(key), "true")

    def test_build_assigns_explicit_version_fields_from_version_file(self):
        version = VERSION_FILE.read_text().strip()
        self.assertRegex(version, r"^\d+\.\d+\.\d+$")
        self.assertEqual(self.strings.get("CFBundleShortVersionString"), "$VERSION")
        self.assertEqual(self.strings.get("CFBundleVersion"), "$VERSION")

    def test_native_updater_starts_with_sparkle_controller(self):
        source = UPDATER_SOURCE.read_text()
        self.assertIn("SPUStandardUpdaterController", source)
        self.assertIn("startingUpdater: true", source)


if __name__ == "__main__":
    unittest.main()
