"""Read-only release checks. Never invoke the publication entry point."""
import json
import os
from pathlib import Path
import plistlib
import runpy
import subprocess
import tempfile
import time
import uuid

publisher = runpy.run_path(str(Path(__file__).with_name("publish-chromium-preview.py")))
require = publisher["require"]
command = publisher["command"]
OLD_VERSION = "1.2.4"
OLD = f"v{OLD_VERSION}-chromium-preview.1"
OLD_HASH = "67a8487a34fd0445bc35d95c2a14f2c421ceb0a7c040ea42234ca19f3b99c8a9"
BUNDLE = "com.shayprasad.Kestrel"


def rehearse(root, evidence, apps):
    env = os.environ.copy()
    for key in ("GH_TOKEN", "GITHUB_TOKEN"):
        env.pop(key, None)
    for source, name in [("macos-accessibility", "ax"), ("seed-macos-preferences", "prefs")]:
        command("swiftc", "scripts/" + source + ".swift", "-o", root / name)
    marker = {"id": str(uuid.uuid4()).upper(), "title": "Preview marker",
              "urlString": "https://example.org/preview"}
    bookmarks = "kestrel.browser.bookmarks.v1"
    pins = "Kestrel.tabs.pinned.v1"
    values = {bookmarks: [marker], pins: [{"page": marker, "customTitle": marker["title"]}]}
    seed = root / "seed.plist"
    seed.write_bytes(plistlib.dumps({k: json.dumps(v).encode() for k, v in values.items()}))
    command(root / "prefs", BUNDLE, seed, env=env)
    stages = []
    for stage, app in apps:
        print("Checking", stage)
        command("codesign", "--verify", "--strict", "--deep", app)
        with subprocess.Popen([app / "Contents/MacOS/Kestrel", "--kestrel-desktop-audit",
                               "--use-mock-keychain", "--disable-background-networking",
                               "--host-resolver-rules=MAP * ~NOTFOUND"], env=env,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
            try:
                deadline = time.monotonic() + 45
                while time.monotonic() < deadline:
                    require(proc.poll() is None, "Browser exited during " + stage)
                    result = subprocess.run([root / "ax", str(proc.pid), "count", "Pinned tab: Preview marker"],
                                            capture_output=True, timeout=15)
                    if result.returncode == 0 and json.loads(result.stdout)["count"] == 1:
                        break
                    time.sleep(0.5)
                else:
                    raise RuntimeError("Pin unavailable during " + stage)
                time.sleep(1)
                command("screencapture", "-xm", evidence / (stage + ".png"))
                command(root / "ax", str(proc.pid), "native-keycode", "12", "command")
                require(proc.wait(timeout=20) == 0, "Unclean exit during " + stage)
            finally:
                if proc.poll() is None:
                    proc.kill()
        export = root / "state.plist"
        command(root / "prefs", BUNDLE, "--export", export, env=env)
        actual = plistlib.loads(export.read_bytes())
        for key, expected in values.items():
            require(json.loads(actual[key]) == expected, stage + " changed " + key)
        stages.append(stage)
        print("Profile passed", stage)
    return stages


def main():
    require(os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted", "Disposable runner required")
    temp = Path(os.environ["RUNNER_TEMP"])
    evidence = temp / "preview-evidence"
    evidence.mkdir()
    with tempfile.TemporaryDirectory(dir=temp) as directory:
        root = Path(directory)
        new, old = (root / name / "Kestrel.app" for name in ("candidate", "previous"))
        new.parent.mkdir()
        old.parent.mkdir()
        request, _, checksum, app, _, exists = publisher["verify_candidate"](
            ".github/releases/chromium-preview.json", root / "verified", new)
        report = dict(tag=request["tag"], source=request["source"], checksum=checksum,
                      application=app, tag_exists=exists, previous=OLD)
        print(json.dumps(report))
        image = root / "previous.dmg"
        command("gh", "release", "download", OLD, "--repo", publisher["REPOSITORY"],
                "--pattern", f"Kestrel-Chromium-{OLD_VERSION}-arm64.dmg", "--output", image)
        require(publisher["digest"](image) == OLD_HASH, "Previous preview checksum mismatch")
        publisher["verify_mounted_app"](image, OLD_VERSION, old)
        report["stages"] = rehearse(root, evidence, [
            ("previous", old), ("upgrade", new), ("rollback", old), ("return", new)])
        (evidence / "result.json").write_text(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
