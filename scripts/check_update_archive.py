"""Compare a staged macOS ZIP with trusted release metadata without extracting it."""
import argparse
from pathlib import Path
import plistlib
import stat
import zipfile


def check_archive(path, *, length, identifier, version, display_version):
    if length is not None and path.stat().st_size != length:
        raise ValueError("enclosure length mismatch")
    with zipfile.ZipFile(path) as archive:
        entries = archive.infolist()
        for entry in entries:
            parts = entry.filename.split("/")
            if entry.filename.startswith("/") or ".." in parts or "." in parts:
                raise ValueError("invalid archive path")
        # Ignore nested helper apps. Reject multiple top-level apps even if
        # their names differ, since Sparkle may choose a filename match first.
        roots = {item.filename.split("/")[0] for item in entries}
        roots.discard("__MACOSX")
        if len(roots) != 1 or not next(iter(roots)).endswith(".app"):
            raise ValueError("expected one top-level app")
        app = roots.pop()
        name = app + "/Contents/Info.plist"
        metadata = [entry for entry in entries if entry.filename.casefold() == name.casefold()]
        if len(metadata) != 1 or metadata[0].filename != name:
            raise ValueError("missing or ambiguous Info.plist")
        entry = metadata[0]
        if entry.file_size > 1024 * 1024 or stat.S_ISLNK(entry.external_attr >> 16):
            raise ValueError("invalid Info.plist entry")
        info = plistlib.loads(archive.read(entry))
        if not isinstance(info, dict):
            raise ValueError("invalid Info.plist contents")
        for field, expected in (("CFBundleIdentifier", identifier), ("CFBundleVersion", version),
                                ("CFBundleShortVersionString", display_version)):
            if not expected or info.get(field) != expected:
                raise ValueError(field + " mismatch")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    size = parser.add_mutually_exclusive_group(required=True)
    size.add_argument("--length", type=int, help="length declared in the staging appcast")
    size.add_argument("--before-appcast", dest="length", action="store_const", const=None,
                      help="check the initial build before a feed exists")
    parser.add_argument("--identifier", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--display-version", required=True)
    try:
        check_archive(**vars(parser.parse_args()))
    except (ValueError, OSError, zipfile.BadZipFile, plistlib.InvalidFileException) as error:
        parser.error(str(error))
