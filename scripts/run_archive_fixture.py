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
import zipfile

from run_updater_fixture import fixture, require


def build_probe(app, binary, info):
    executable = app / "Contents/MacOS/ArchiveProbe"
    executable.parent.mkdir(parents=True)
    shutil.copy2(binary, executable)
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", app], check=True, timeout=15)


def prepare(root, home, server, scenario):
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
        if scenario == "wrong-id":
            info["CFBundleIdentifier"] += ".different"
        build_probe(candidate, root / "updated", info)
        archive = home / "candidate.zip"
        subprocess.run(["ditto", "-c", "-k", "--keepParent", candidate, archive],
                       check=True, timeout=15)
        # Change only a ZIP comment after signing. The negative fixture
        # remains a readable archive with the advertised byte count.
        with zipfile.ZipFile(archive, "a") as package:
            package.comment = b"fixture-A"
        server.set_archive(archive.read_bytes())
        xml = server.appcast_bytes.decode().replace(
            "<enclosure ", '<enclosure sparkle:edSignature="__PAYLOAD_SIGNATURE__" ')
        request = dict(payload=base64.b64encode(server.payload_bytes).decode(), feed=xml)
        output, _ = signer.communicate(json.dumps(request), timeout=10)
        require(signer.returncode == 0, "fixture signer failed")
        result = json.loads(output)
        require(result["publicKey"] == key, "archive key changed")
        server.appcast_bytes = base64.b64decode(result["appcast"], validate=True)
        if scenario == "tampered":
            require(server.payload_bytes.endswith(b"fixture-A"), "ZIP comment missing")
            server.payload_bytes = server.payload_bytes[:-1] + b"B"
    return app, identifier


def exercise(root, scenario):
    with tempfile.TemporaryDirectory(dir=root) as temp:
        home = Path(temp).resolve()
        env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home))
        transport = scenario if scenario in ("interrupted", "bad-length") else "valid"
        with fixture.create_server(scenario=transport) as server:
            app, identifier = prepare(root, home, server, scenario)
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
            backup = home / "backup/ArchiveProbe.app"
            shutil.copytree(app, backup)

            def install():
                result = subprocess.run([root / "archive-driver"], env=env, text=True,
                                        stderr=subprocess.PIPE, timeout=75)
                print(result.stderr, flush=True)
                return result

            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                result = install()
                if scenario == "interrupted":
                    require(server.interrupted and result.returncode == 1 and
                            "SUSparkleErrorDomain 2001 " in result.stderr, "expected download failure")
                    launch(False)
                    result = install()
            finally:
                server.shutdown()
                thread.join(timeout=5)
        rejected = {
            "wrong-id": "SUSparkleErrorDomain 3002 No suitable install",
            "tampered": "signature validation before unarchiving failed",
        }
        if scenario in rejected:
            require(result.returncode == 1 and rejected[scenario] in result.stderr,
                    f"missing expected {scenario} validation failure")
            launch(False)
        else:
            require(result.returncode == 0, f"{scenario} install failed ({result.returncode})")
            launch(True)
            if scenario == "valid":
                # Simulate manual rollback, leaving the same synthetic profile in place.
                installed = home / "installed.app"
                app.rename(installed)
                backup.rename(app)
                launch(False)
                app.rename(backup)
                installed.rename(app)
                launch(True)
                print("Offline manual rollback and return passed", flush=True)
        print(f"Archive {scenario}: offline binary, ID, version and marker passed", flush=True)


if __name__ == "__main__":
    require(os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted", "hosted runner required")
    for case in ("wrong-id", "valid", "tampered", "interrupted", "bad-length"):
        exercise(Path(sys.argv[1]), case)
