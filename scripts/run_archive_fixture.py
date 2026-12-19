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
import xml.etree.ElementTree as ET
import zipfile

from check_update_archive import check_archive
from run_updater_fixture import crypto, fixture, require


def build_probe(app, binary, info):
    executable = app / "Contents/MacOS/ArchiveProbe"
    executable.parent.mkdir(parents=True)
    shutil.copy2(binary, executable)
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", app], check=True, timeout=120)


def probes(root, home, server, scenario, key, current, target):
    identifier = "com.shayprasad.Kestrel.ArchiveProbe." + uuid.uuid4().hex
    app = home / "ArchiveProbe.app"
    info = dict(CFBundleIdentifier=identifier, CFBundleName="ArchiveProbe",
                CFBundleExecutable="ArchiveProbe", CFBundlePackageType="APPL",
                CFBundleVersion=current, CFBundleShortVersionString=current, LSMinimumSystemVersion="14.0",
                SUFeedURL=server.appcast_url, SUPublicEDKey=key, SUEnableAutomaticChecks=False,
                SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True,
                SUSignedFeedFailureExpirationInterval=0)
    build_probe(app, root / "original", info)
    # Sparkle searches by filename first. Force identifier matching in both cases.
    candidate = home / "incoming" / ("ArchiveProbe.app" if scenario == "same-name" else "Candidate.app")
    info.update(CFBundleVersion=target, CFBundleShortVersionString=target)
    if scenario in ("wrong-id", "same-name"):
        info["CFBundleIdentifier"] += ".different"
    build_probe(candidate, root / "updated", info)
    return app, identifier, candidate


def generated_feed(root, home, server, env, current, target):
    # No Keychain or private key file. Never include the seed in argv or logs.
    seed = os.urandom(32)
    helper = root / "fixture-signing"
    key = subprocess.check_output([helper, "--public-key"], input=seed, timeout=10).decode().strip()
    app, identifier, candidate = probes(root, home, server, "generated", key, current, target)
    staging = home / "staging"
    staging.mkdir()
    archive = staging / "payload.zip"
    subprocess.run(["ditto", "-c", "-k", "--keepParent", candidate, archive], check=True, timeout=120)
    subprocess.run([env["SPARKLE_GENERATOR"], "--ed-key-file", "-", "--download-url-prefix",
                    server.base_url + "/", staging], input=base64.b64encode(seed) + b"\n",
                   check=True, env=env, timeout=60)
    feed = (staging / "appcast.xml").read_bytes()
    item, = fixture.appcast_fixture.validate_appcast(feed.decode())
    enclosure = ET.fromstring(feed).find("channel/item/enclosure")
    ns = fixture.appcast_fixture.SPARKLE
    # Sparkle 2.10 treats omitted sparkle:os as macOS.
    require(enclosure.get(ns + "os", "macos") == "macos", "unexpected platform")
    require(item["minimum_system_version"] == "14.0", "unexpected minimum OS")
    require(item["version"] == item["short_version"] == target, "wrong generated versions")
    require(item["url"] == server.base_url + "/payload.zip", "wrong generated URL")
    check_archive(archive, length=item["length"], identifier=identifier,
                  version=target, display_version=target)
    payload = archive.read_bytes()
    require(crypto(helper, payload, publicKey=key, signature=enclosure.attrib[ns + "edSignature"])
            == "valid", "invalid generated archive signature")
    server.set_archive(payload)
    server.appcast_bytes = feed
    return app, identifier, candidate


def prepare(root, home, server, scenario, build=probes):
    helper = root / "fixture-signing"
    with subprocess.Popen([helper, "--archive"], text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as signer:
        key = signer.stdout.readline().strip()
        require(len(base64.b64decode(key, validate=True)) == 32, "missing fixture key")
        app, identifier, candidate = build(root, home, server, scenario, key, "1.0.0", "2.0.0")
        archive = home / "candidate.zip"
        subprocess.run(["ditto", "-c", "-k", "--keepParent", candidate, archive],
                       check=True, timeout=120)
        # Change only a ZIP comment after signing. The negative fixture
        # remains a readable archive with the advertised byte count.
        with zipfile.ZipFile(archive, "a") as package:
            package.comment = b"fixture-A"
        server.set_archive(archive.read_bytes())
        item, = fixture.appcast_fixture.validate_appcast(server.appcast_bytes.decode())
        expected_error = {"wrong-id": "CFBundleIdentifier mismatch", "same-name": "CFBundleIdentifier mismatch",
                          "bad-length": "enclosure length mismatch"}.get(scenario)
        try:
            check_archive(archive, length=item["length"], identifier=identifier,
                          version=item["version"], display_version=item["short_version"])
        except ValueError as error:
            # Only deliberately invalid hosted fixtures may continue to signing.
            require(expected_error and str(error) == expected_error, str(error))
            print(f"Preflight rejected {scenario}: {error}", flush=True)
        else:
            require(expected_error is None, "preflight accepted invalid metadata")
        xml = server.appcast_bytes.decode().replace(
            "<enclosure ", '<enclosure sparkle:edSignature="__PAYLOAD_SIGNATURE__" ')
        request = dict(payload=base64.b64encode(server.payload_bytes).decode(), feed=xml)
        output, _ = signer.communicate(json.dumps(request), timeout=120)
        require(signer.returncode == 0, "fixture signer failed")
        result = json.loads(output)
        require(result["publicKey"] == key, "archive key changed")
        server.appcast_bytes = base64.b64decode(result["appcast"], validate=True)
        if scenario == "tampered":
            require(server.payload_bytes.endswith(b"fixture-A"), "ZIP comment missing")
            server.payload_bytes = server.payload_bytes[:-1] + b"B"
    return app, identifier, candidate


def exercise(root, scenario):
    with tempfile.TemporaryDirectory(dir=root) as temp:
        home = Path(temp).resolve()
        env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home))
        transport = scenario if scenario in ("interrupted", "bad-length") else "valid"
        with fixture.create_server(scenario=transport) as server:
            if scenario == "generated":
                current, target = "1.2.2", "1.3.1"
                env["KESTREL_STAGE_ORDERING"] = "1"
                app, identifier, candidate = generated_feed(root, home, server, env, current, target)
            else:
                current, target = "1.0.0", "2.0.0"
                env["KESTREL_STAGE_ORDERING"] = "0"
                app, identifier, candidate = prepare(root, home, server, scenario)
            marker = home / "Library/Application Support" / identifier / "marker"
            marker.parent.mkdir(parents=True)
            token = uuid.uuid4().hex
            marker.write_text(token)

            def launch(updated):
                binary = "updated" if updated else "original"
                version = target if updated else current
                executable = app / "Contents/MacOS/ArchiveProbe"
                require(executable.read_bytes() == binaries[binary], "unexpected executable")
                observed = json.loads(subprocess.check_output([executable], env=env, timeout=10))
                require(observed == dict(identifier=identifier, version=version, binary=binary,
                                         marker=token), "offline identity or profile mismatch")
                require(marker.read_text() == token, "profile marker changed")

            binaries = {name: (bundle / "Contents/MacOS/ArchiveProbe").read_bytes()
                        for name, bundle in [("original", app), ("updated", candidate)]}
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
                if scenario == "generated":
                    require(result.returncode == 0, "generated appcast installation failed")
                    launch(True)
                    latest = install()
                    require(latest.returncode == 3 and "Already on latest version" in latest.stderr,
                            "expected no update after installation")
                    print(f"Generated signed feed {current} -> {target} -> no update passed", flush=True)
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
        if scenario == "same-name":
            # Sparkle 2.10 looks for a filename match before comparing IDs.
            # Characterise that behaviour only on a synthetic, disposable app.
            info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
            require(result.returncode == 0 and info["CFBundleIdentifier"] == identifier + ".different"
                    and info["CFBundleVersion"] == "2.0.0", "unexpected same-name installer result")
            app.rename(home / "mismatched.app")
            backup.rename(app)
            launch(False)
            print("Sparkle installed same-name mismatched ID. Original restored offline.", flush=True)
            return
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
    for case in ("wrong-id", "valid", "tampered", "interrupted", "bad-length", "same-name", "generated"):
        exercise(Path(sys.argv[1]), case)
