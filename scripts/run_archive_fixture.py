"""Hosted Mac only. Install a real ZIP into a new disposable probe bundle."""
import base64
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import threading
import uuid

from run_updater_fixture import fixture, require


def build_probe(app, binary, info):
    executable = app / "Contents/MacOS/ArchiveProbe"
    executable.parent.mkdir(parents=True)
    shutil.copy2(binary, executable)
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", app], check=True, timeout=15)


def prepare(root, home, server, wrong_bundle):
    identifier = "com.shayprasad.Kestrel.ArchiveProbe." + uuid.uuid4().hex
    app = home / "ArchiveProbe.app"
    helper = root / "fixture-signing"
    with subprocess.Popen([helper, "--archive"], text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as signer:
        key = signer.stdout.readline().strip()
        require(len(base64.b64decode(key, validate=True)) == 32, "missing fixture key")
        info = dict(CFBundleIdentifier=identifier, CFBundleName="ArchiveProbe",
                    CFBundleExecutable="ArchiveProbe", CFBundlePackageType="APPL",
                    CFBundleVersion="1.0.0", CFBundleShortVersionString="1.0.0",
                    SUFeedURL=server.appcast_url, SUPublicEDKey=key, SUEnableAutomaticChecks=False,
                    SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True,
                    SUSignedFeedFailureExpirationInterval=0)
        build_probe(app, root / "original", info)
        # Sparkle searches by filename first. Force identifier matching in both cases.
        candidate = home / "Candidate.app"
        info.update(CFBundleVersion="2.0.0", CFBundleShortVersionString="2.0.0")
        if wrong_bundle:
            info["CFBundleIdentifier"] += ".different"
        build_probe(candidate, root / "updated", info)
        archive = home / "candidate.zip"
        subprocess.run(["ditto", "-c", "-k", "--keepParent", candidate, archive],
                       check=True, timeout=15)
        server.set_archive(archive.read_bytes())
        xml = server.appcast_bytes.decode().replace(
            "<enclosure ", '<enclosure sparkle:edSignature="__PAYLOAD_SIGNATURE__" ')
        request = dict(payload=base64.b64encode(server.payload_bytes).decode(), feed=xml)
        output, _ = signer.communicate(json.dumps(request), timeout=10)
        require(signer.returncode == 0, "fixture signer failed")
        result = json.loads(output)
        require(result["publicKey"] == key, "archive key changed")
        server.appcast_bytes = base64.b64decode(result["appcast"], validate=True)
    return app, identifier


def exercise(root, wrong_bundle):
    with tempfile.TemporaryDirectory(dir=root) as temp:
        home = Path(temp).resolve()
        env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home))
        with fixture.create_server() as server:
            app, identifier = prepare(root, home, server, wrong_bundle)
            marker = home / "Library/Application Support" / identifier / "marker"
            marker.parent.mkdir(parents=True)
            token = uuid.uuid4().hex
            marker.write_text(token)

            def launch(updated):
                binary = "updated" if updated else "original"
                version = "2.0.0" if updated else "1.0.0"
                executable = app / "Contents/MacOS/ArchiveProbe"
                require(executable.read_bytes() == binaries[binary], "unexpected executable")
                observed = json.loads(subprocess.check_output([executable], env=env, timeout=10))
                require(observed == dict(identifier=identifier, version=version, binary=binary,
                                         marker=token), "offline identity or profile mismatch")
                require(marker.read_text() == token, "profile marker changed")

            binaries = {name: (home / directory / "Contents/MacOS/ArchiveProbe").read_bytes()
                        for name, directory in [("original", "ArchiveProbe.app"), ("updated", "Candidate.app")]}
            launch(False)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                result = subprocess.run([root / "archive-driver"], env=env, text=True,
                                        stderr=subprocess.PIPE, timeout=75)
                print(result.stderr, flush=True)
            finally:
                server.shutdown()
                thread.join(timeout=5)
        if wrong_bundle:
            require(result.returncode == 1 and "No suitable install" in result.stderr,
                    "expected Sparkle to reject mismatched bundle identity")
        else:
            require(result.returncode == 0, f"installation failed ({result.returncode})")
        launch(not wrong_bundle)
        print(f"Archive wrong_bundle={wrong_bundle}: offline binary, ID, version and marker passed", flush=True)


if __name__ == "__main__":
    require(os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted", "hosted runner required")
    for wrong in (True, False):
        exercise(Path(sys.argv[1]), wrong)
