"""Compare the actual app framework with the reviewed CefSwift manifest."""
import ctypes
import json
from pathlib import Path
import sys


def check(manifest, version):
    cef = ".".join(str(version(i)) for i in range(3))
    chrome = ".".join(str(version(i)) for i in range(4, 8))
    print(f"Bundled CEF {cef}, Chromium {chrome}", flush=True)
    if cef != manifest["cef"].split("+")[0] or chrome != manifest["chromium"]:
        raise SystemExit("Bundled browser engine differs from the pinned manifest")


if __name__ == "__main__":
    name = "Chromium Embedded Framework"
    binary = Path(sys.argv[1]).resolve(strict=True) / "Contents/Frameworks" / (name + ".framework") / name
    engine = ctypes.CDLL(str(binary))
    engine.cef_version_info.argtypes = [ctypes.c_int]
    engine.cef_version_info.restype = ctypes.c_int
    check(json.loads(Path(sys.argv[2]).read_text()), engine.cef_version_info)
