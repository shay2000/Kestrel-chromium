from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import tempfile
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[2]
SPEC = spec_from_file_location("appcast_fixture", ROOT / "scripts" / "appcast_fixture.py")
fixture = module_from_spec(SPEC)
SPEC.loader.exec_module(fixture)

SHIPPED_GITHUB_FEED = (
    "https://github.com/shay2000/Kestrel-chromium/releases/latest/download/appcast.xml"
)


def item_xml(version="2.0", short_version="2.0.0", minimum="14.0",
             url="http://127.0.0.1:8765/Kestrel.zip", length="1234", include_enclosure=True):
    fields = []
    if version is not None:
        fields.append(f"<sparkle:version>{version}</sparkle:version>")
    if short_version is not None:
        fields.append(f"<sparkle:shortVersionString>{short_version}</sparkle:shortVersionString>")
    if minimum is not None:
        fields.append(f"<sparkle:minimumSystemVersion>{minimum}</sparkle:minimumSystemVersion>")
    if include_enclosure:
        enclosure = f'<enclosure url="{url}"'
        if length is not None:
            enclosure += f' length="{length}"'
        enclosure += ' type="application/octet-stream" />'
        fields.append(enclosure)
    return (
        '<?xml version="1.0" encoding="utf-8"?>'
        '<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">'
        "<channel><title>Fixture</title><item>" + "".join(fields) + "</item></channel></rss>"
    )


class AppcastFixtureTests(unittest.TestCase):
    def test_valid_round_trip_accepts_both_loopback_hosts(self):
        items = [
            fixture.AppcastItem("1.0", "1.0.0", "http://127.0.0.1:8765/Kestrel-1.0.dmg", 100),
            fixture.AppcastItem("1.1", "1.1.0", "http://localhost:8765/Kestrel-1.1.dmg", 200, "14.2"),
        ]
        xml = fixture.appcast_xml(items, "Kestrel Test & Fixture")
        self.assertIn("http://127.0.0.1:8765/Kestrel-1.0.dmg", xml)
        self.assertIn("http://localhost:8765/Kestrel-1.1.dmg", xml)
        self.assertIn("Kestrel Test &amp; Fixture", xml)
        self.assertIn('sparkle:minimumSystemVersion', xml)

        parsed = fixture.parse_appcast(xml)
        self.assertEqual(len(parsed), 2)
        validated = fixture.validate_appcast(xml)
        self.assertEqual(validated, [
            {
                "version": "1.0",
                "short_version": "1.0.0",
                "url": "http://127.0.0.1:8765/Kestrel-1.0.dmg",
                "length": 100,
                "minimum_system_version": "14.0",
            },
            {
                "version": "1.1",
                "short_version": "1.1.0",
                "url": "http://localhost:8765/Kestrel-1.1.dmg",
                "length": 200,
                "minimum_system_version": "14.2",
            },
        ])

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "appcast.xml"
            fixture.write_appcast(path, items, "Kestrel Test & Fixture")
            self.assertEqual(path.read_text(encoding="utf-8"), xml)
            self.assertEqual(fixture.validate_appcast(path.read_text(encoding="utf-8")), validated)

    def test_choose_update_selects_numerically_newest_or_none(self):
        items = [
            {"version": "1.9", "short_version": "1.9.0"},
            {"version": "1.10", "short_version": "1.10.0"},
            {"version": "1.2", "short_version": "1.2.0"},
        ]
        self.assertEqual(fixture.choose_update(items, "1.9")["version"], "1.10")
        self.assertEqual(fixture.choose_update(items, "1.10.0"), None)
        self.assertEqual(fixture.choose_update(items, "2.0"), None)
        self.assertEqual(fixture.choose_update([], "1.0"), None)

        numeric = [{"version": "10"}, {"version": "9"}]
        self.assertEqual(fixture.choose_update(numeric, "9")["version"], "10")

    def test_non_loopback_urls_are_rejected_including_shipped_feed(self):
        urls = [
            SHIPPED_GITHUB_FEED,
            "https://github.com/shay2000/Kestrel-chromium/releases/download/v1/Kestrel.dmg",
            "https://127.0.0.1:8765/Kestrel.dmg",
            "http://localhost.evil.example/Kestrel.dmg",
            "http://localhost/Kestrel.dmg",
            "http://127.0.0.1:0/Kestrel.dmg",
            "http://192.168.1.20/Kestrel.dmg",
            "http://example.com/Kestrel.dmg",
            "http://0.0.0.0/Kestrel.dmg",
            "file:///tmp/Kestrel.dmg",
        ]
        for url in urls:
            with self.subTest(url=url):
                with self.assertRaisesRegex(ValueError, "loopback|http loopback"):
                    fixture.validate_appcast(item_xml(url=url))
                with self.assertRaisesRegex(ValueError, "loopback|http loopback"):
                    fixture.appcast_xml(
                        [fixture.AppcastItem("2.0", "2.0.0", url, 1234)],
                        "Fixture",
                    )

    def test_parse_appcast_rejects_shipped_github_feed(self):
        with self.assertRaisesRegex(ValueError, "loopback|http loopback"):
            fixture.parse_appcast(item_xml(url=SHIPPED_GITHUB_FEED))

    def test_malformed_xml_is_rejected(self):
        for xml in [
            "<rss><channel><item>",
            "not xml at all",
            "<plist><dict /></plist>",
            '<rss version="2.0"></rss>',
        ]:
            with self.subTest(xml=xml):
                with self.assertRaises((ET.ParseError, ValueError)):
                    fixture.parse_appcast(xml)
                with self.assertRaises((ET.ParseError, ValueError)):
                    fixture.validate_appcast(xml)

    def test_missing_required_fields_report_the_field(self):
        cases = [
            ("sparkle:version", item_xml(version=None)),
            ("shortVersionString", item_xml(short_version=None)),
            ("minimumSystemVersion", item_xml(minimum=None)),
            ("enclosure", item_xml(include_enclosure=False)),
            ("enclosure length", item_xml(length=None)),
            ("enclosure url", item_xml(url="")),
        ]
        for message, xml in cases:
            with self.subTest(message=message):
                with self.assertRaisesRegex(ValueError, message):
                    fixture.validate_appcast(xml)

    def test_bad_length_is_rejected(self):
        for length in ["0", "-1", "abc", "1.5", "", " 0 "]:
            with self.subTest(length=length):
                with self.assertRaisesRegex(ValueError, "enclosure length"):
                    fixture.validate_appcast(item_xml(length=length))


if __name__ == "__main__":
    unittest.main()
