"""Hosted Mac only. Check the visible blank tab before any external URL opens."""
import json
from pathlib import Path
import subprocess
import sys
import time


helper, pid, app, directory = sys.argv[1:]


def probe(*args):
    return subprocess.check_output([helper, pid, *args], text=True, timeout=10).strip()


def check_text(marker):
    probe("native-key", marker)
    for _ in range(20):
        fields = json.loads(probe("fields", "Address bar"))
        if marker in fields:
            print("first_input_passed", marker, flush=True)
            probe("native-keycode", "0", "command")
            probe("native-keycode", "51")
            return
        time.sleep(0.1)
    raise RuntimeError("Missing native input in New Tab for " + marker)


if Path(probe("benchmark-identity")).resolve() != Path(app).resolve():
    raise RuntimeError("Expected the smoke test bundle")
try:
    for label in ("New tab", "New Tab"):
        if not json.loads(probe("count", label))["count"]:
            raise RuntimeError("Missing launch control or row " + label)
    check_text("2026-12-23")
    probe("native-keycode", "17", "command")
    time.sleep(0.35)
    check_text("kestrel test")
except Exception:
    subprocess.run(["screencapture", "-x", directory + "/first-input-failure.png"])
    Path(directory, "first-input-layout.json").write_text(probe("layout"))
    raise
