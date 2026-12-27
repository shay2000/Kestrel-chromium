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
    # Match the first API call in CefRuntime. Verify the actual bundled library
    # supports the ABI used to compile the pinned wrapper, including in cached builds.
    engine.cef_api_hash.argtypes = [ctypes.c_int, ctypes.c_int]
    engine.cef_api_hash.restype = ctypes.c_char_p
    if engine.cef_api_hash(14800, 0) != b"c4a25b0e7f0beb51b9f5db9fb75904d11dd856a1":
        raise SystemExit("Bundled engine does not support the pinned macOS CEF 14800 API")
    print("macOS CEF 14800 ABI verified", flush=True)
    engine.cef_version_info.argtypes = [ctypes.c_int]
    engine.cef_version_info.restype = ctypes.c_int
    check(json.loads(Path(sys.argv[2]).read_text()), engine.cef_version_info)
