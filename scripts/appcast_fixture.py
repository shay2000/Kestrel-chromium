"""Offline Sparkle appcast fixtures for loopback-only updater tests."""
from dataclasses import dataclass
from pathlib import Path
import re
import xml.etree.ElementTree as ET
from urllib.parse import urlsplit
from xml.sax.saxutils import escape, quoteattr


SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
SPARKLE = f"{{{SPARKLE_NS}}}"
LOOPBACK_HOSTS = {"127.0.0.1", "localhost"}
POSITIVE_INTEGER = re.compile(r"^[0-9]+$")


@dataclass
class AppcastItem:
    version: str
    short_version: str
    url: str
    length: int
    minimum_system_version: str = "14.0"


def _clean_text(element, name):
    if element is None:
        return None
    text = element.findtext(f"{SPARKLE}{name}")
    if text is None:
        return None
    return text.strip()


def _parse_root(xml):
    root = ET.fromstring(xml)
    if root.tag != "rss":
        raise ValueError("appcast root element must be rss")
    channel = root.find("channel")
    if channel is None:
        raise ValueError("appcast channel element is missing")
    return root, channel


def _validate_url(url, label):
    if not url:
        raise ValueError(f"missing enclosure url in item {label}")
    if any(character.isspace() for character in url):
        raise ValueError(f"enclosure url contains whitespace in item {label}")
    parsed = urlsplit(url)
    if parsed.scheme.lower() != "http":
        raise ValueError(
            f"enclosure url must use http loopback (127.0.0.1 or localhost) in item {label}"
        )
    if parsed.username is not None or parsed.password is not None:
        raise ValueError(
            f"enclosure url must not contain credentials in item {label}"
        )
    try:
        port = parsed.port
    except ValueError as error:
        raise ValueError(
            f"invalid enclosure url port in item {label}: {error}"
        ) from error
    host = (parsed.hostname or "").lower()
    if host not in LOOPBACK_HOSTS:
        raise ValueError(
            f"enclosure url must be loopback (127.0.0.1 or localhost) in item {label}"
        )
    if not port:
        raise ValueError(f"loopback enclosure needs an explicit non-zero port in item {label}")
    if parsed.fragment:
        raise ValueError(f"enclosure url must not contain a fragment in item {label}")
    return url, port


def _validate_length(length, label):
    if length is None or str(length).strip() == "":
        raise ValueError(f"missing enclosure length in item {label}")
    value = str(length).strip()
    if not POSITIVE_INTEGER.match(value) or int(value) <= 0:
        raise ValueError(
            f"invalid enclosure length in item {label}: must be a positive integer"
        )
    return int(value)


def _validate_item(fields, label):
    version = (fields.get("version") or "").strip()
    if not version:
        raise ValueError(f"missing sparkle:version in item {label}")
    short_version = (fields.get("short_version") or "").strip()
    if not short_version:
        raise ValueError(f"missing sparkle:shortVersionString in item {label}")
    minimum = (fields.get("minimum_system_version") or "").strip()
    if not minimum:
        raise ValueError(f"missing sparkle:minimumSystemVersion in item {label}")
    url, _ = _validate_url(fields.get("url"), label)
    length = _validate_length(fields.get("length"), label)
    return {
        "version": version,
        "short_version": short_version,
        "url": url,
        "length": length,
        "minimum_system_version": minimum,
    }


def appcast_xml(items, title):
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        f'<rss version="2.0" xmlns:sparkle="{SPARKLE_NS}">',
        "  <channel>",
        f"    <title>{escape(title)}</title>",
    ]
    for index, item in enumerate(items, start=1):
        fields = {
            "version": item.version,
            "short_version": item.short_version,
            "url": item.url,
            "length": item.length,
            "minimum_system_version": item.minimum_system_version,
        }
        valid = _validate_item(fields, index)
        lines.extend([
            "    <item>",
            f"      <sparkle:version>{escape(valid['version'])}</sparkle:version>",
            f"      <sparkle:shortVersionString>{escape(valid['short_version'])}</sparkle:shortVersionString>",
            f"      <sparkle:minimumSystemVersion>{escape(valid['minimum_system_version'])}</sparkle:minimumSystemVersion>",
            f'      <enclosure url={quoteattr(valid["url"])} length="{valid["length"]}" type="application/octet-stream" />',
            "    </item>",
        ])
    lines.extend([
        "  </channel>",
        "</rss>",
        "",
    ])
    return "\n".join(lines)


def parse_appcast(xml):
    return validate_appcast(xml)


def validate_appcast(xml):
    _, channel = _parse_root(xml)
    validated = []
    for index, element in enumerate(channel.findall("item"), start=1):
        enclosure = element.find("enclosure")
        fields = {
            "version": _clean_text(element, "version"),
            "short_version": _clean_text(element, "shortVersionString"),
            "minimum_system_version": _clean_text(element, "minimumSystemVersion"),
            "url": enclosure.get("url") if enclosure is not None else None,
            "length": enclosure.get("length") if enclosure is not None else None,
        }
        if enclosure is None:
            raise ValueError(f"missing enclosure in item {index}")
        validated.append(_validate_item(fields, index))
    return validated


def write_appcast(path, items, title):
    target = Path(path)
    target.write_text(appcast_xml(items, title), encoding="utf-8")
    return target


def _version_key(version, label):
    value = str(version).strip()
    if not value:
        raise ValueError(f"missing {label}")
    parts = value.split(".")
    if any(not part.isdigit() for part in parts):
        raise ValueError(f"{label} must be a numeric dotted version: {version!r}")
    numbers = [int(part) for part in parts]
    while numbers and numbers[-1] == 0:
        numbers.pop()
    return tuple(numbers)


def choose_update(items, current_version):
    current = _version_key(current_version, "current_version")
    best = None
    best_key = None
    for item in items:
        candidate = _version_key(item.get("version"), "sparkle:version")
        if candidate > current and (best_key is None or candidate > best_key):
            best = item
            best_key = candidate
    return best
