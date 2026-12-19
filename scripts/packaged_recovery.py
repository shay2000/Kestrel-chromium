"""Hosted Sparkle rehearsal with two disposable versions of the packaged app."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import threading
import time
import uuid

from run_archive_fixture import check_archive, fixture, generated_feed, require
from session_snapshot import compare_sessions


def baseline():
    return Path(os.environ["RUNNER_TEMP"]) / "baseline/Kestrel.app"


def digest(app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    binary = app / "Contents/MacOS" / info["CFBundleExecutable"]
    return hashlib.sha256(binary.read_bytes()).digest()


def packaged(root, home, server, scenario, key, current, target):
    identifier = "com.shayprasad.Kestrel.ArchiveProbe." + uuid.uuid4().hex
    app = home / "ArchiveProbe.app"
    incoming = home / "incoming/ArchiveProbe.app"
    for path, version in [(app, current), (incoming, target)]:
        source = baseline() if version == current else Path("build/Kestrel.app")
        subprocess.run(["ditto", source, path], check=True)
        plist = path / "Contents/Info.plist"
        info = plistlib.loads(plist.read_bytes())
        require(info["CFBundleIdentifier"] == "com.shayprasad.Kestrel", "unexpected build")
        info.update(CFBundleIdentifier=identifier, CFBundleVersion=version,
                    CFBundleShortVersionString=version, SUFeedURL=server.appcast_url,
                    SUPublicEDKey=key, SUEnableAutomaticChecks=False,
                    SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True,
                    SUSignedFeedFailureExpirationInterval=0)
        plist.write_bytes(plistlib.dumps(info))
        subprocess.run(["codesign", "-f", "-s", "-", "--preserve-metadata=entitlements", path], check=True)
    return app, identifier, incoming


def visible(rows):
    panes = {}
    for row in rows:
        label = row.get("AXTitle") or row.get("AXDescription") or ""
        if row.get("onscreen") and row.get("insideMainWindow") and row.get("frame"):
            for side in ("Left", "Right"):
                if label.startswith(side + " pane: "):
                    if side in panes:
                        return False
                    panes[side] = row
    return (len(panes) == 2 and panes["Left"]["frame"]["x"] < panes["Right"]["frame"]["x"]
            and panes["Right"].get("AXSelected") == "1" and panes["Left"].get("AXSelected") != "1")


def exercise(root, home, server):
    env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home), KESTREL_STAGE_ORDERING="1")
    require(digest(baseline()) != digest(Path("build/Kestrel.app")), "expected distinct browser builds")
    current, target = "1.2.2", "1.3.1"
    app, bundle, incoming = generated_feed(root, home, server, env, current, target, build=packaged)
    archive = home / "staging/payload.zip"
    try:
        check_archive(archive, length=archive.stat().st_size, identifier=bundle + ".different",
                      version=target, display_version=target)
    except ValueError as error:
        require(str(error) == "CFBundleIdentifier mismatch", "unexpected metadata rejection")
    else:
        raise AssertionError("accepted unexpected app identity")
    print("packaged_identity_guard_passed")
    expected = {current: digest(app), target: digest(incoming)}
    backup = home / "backup/ArchiveProbe.app"
    subprocess.run(["ditto", app, backup], check=True)
    profile, left, right = [str(uuid.uuid4()).upper() for _ in range(3)]
    suite = bundle + ".profile." + profile
    session = {"pages": [{"id": left, "address": "https://left.invalid/"},
                         {"id": right, "address": "https://right.invalid/"}],
               "selected": right, "sidebar": True,
               "pairs": [{"left": left, "right": right, "fraction": 0.63, "stacked": False}]}
    bookmarks = [{"id": str(uuid.uuid4()), "title": "Recovery", "urlString": "https://saved.invalid/"}]
    seed = home / "seed.plist"
    seed.write_bytes(plistlib.dumps({"kestrel.tabs.restoreOnLaunch": True,
                                    "kestrel.tabs.session.v1": json.dumps(session).encode(),
                                    "kestrel.browser.bookmarks.v1": json.dumps(bookmarks).encode()}))
    prefs = [root / "prefs", suite]
    subprocess.run([*prefs, seed], env=env, check=True)

    profile_root = None

    def launch(stage, version=current):
        nonlocal profile_root
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        require(info["CFBundleIdentifier"] == bundle and
                info["CFBundleVersion"] == info["CFBundleShortVersionString"] == version, stage)
        require(digest(app) == expected[version], "unexpected installed browser executable")
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        binary = app / "Contents/MacOS" / info["CFBundleExecutable"]
        with subprocess.Popen([binary, "--kestrel-desktop-audit", "--use-mock-keychain",
                               "--kestrel-profile=" + profile, "--disable-background-networking",
                               "--host-resolver-rules=MAP * ~NOTFOUND"], env=env,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
            try:
                print(stage, binary, proc.pid, bundle, version, profile)
                deadline = time.monotonic() + 45
                while time.monotonic() < deadline:
                    require(proc.poll() is None, "browser exited before UI check")
                    result = subprocess.run([root / "ax", str(proc.pid), "layout"],
                                            capture_output=True, timeout=15)
                    if result.returncode == 0 and visible(json.loads(result.stdout or b"[]")):
                        break
                    time.sleep(0.5)
                else:
                    raise RuntimeError("selected right pane missing")
                time.sleep(1)
            finally:
                if proc.poll() is None:
                    proc.terminate()
                    try:
                        proc.wait(timeout=15)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        raise
        roots = [base / "Library/Application Support" / bundle / "Profiles" / profile / "CefSwift"
                 for base in (home, Path.home())]
        observed = [path for path in roots if path.is_dir()]
        require(len(observed) == 1, "profile root missing or ambiguous")
        if profile_root is None:
            profile_root = observed[0].resolve()
        require(observed[0].resolve() == profile_root, "profile root changed")
        export = home / (stage + ".plist")
        subprocess.run([*prefs, "--export", export], env=env, check=True)
        values = plistlib.loads(export.read_bytes())
        require(json.loads(values["kestrel.browser.bookmarks.v1"]) == bookmarks, "bookmark mismatch")
        compare_sessions(session, json.loads(values["kestrel.tabs.session.v1"]))
        print("packaged_profile_passed", stage, observed[0])

    launch("original")
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        for scenario, error in [("interrupted", "SUSparkleErrorDomain 2001 "),
                                ("tampered-payload", "signature validation before unarchiving failed"),
                                ("staging", "Interrupted at extraction"),
                                ("valid", None)]:
            staging = scenario == "staging"
            server.scenario = "valid" if staging else scenario
            driver_env = dict(env, KESTREL_INTERRUPT_STAGING="1" if staging else "0")
            result = subprocess.run([root / "archive-driver"], env=driver_env, text=True,
                                    stderr=subprocess.PIPE, timeout=90)
            print(scenario, result.returncode, result.stderr)
            if error:
                require(result.returncode == (5 if staging else 1) and error in result.stderr,
                        "unexpected " + scenario)
                if scenario == "interrupted":
                    require(server.interrupted, "download never interrupted")
                launch(scenario)
            else:
                require(result.returncode == 0, "installation failed")
                latest = subprocess.run([root / "archive-driver"], env=driver_env, text=True,
                                        stderr=subprocess.PIPE, timeout=90)
                require(latest.returncode == 3 and "Already on latest version" in latest.stderr,
                        "installed version offered another update")
                print("packaged_no_update_passed")
    finally:
        server.shutdown()
        thread.join()
    launch("upgraded", target)
    installed = home / "installed.app"
    app.rename(installed)
    backup.rename(app)
    launch("manual-rollback")
    app.rename(backup)
    installed.rename(app)
    launch("returned", target)


if __name__ == "__main__":
    require(os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted", "hosted runner required")
    root = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(dir=root) as temp, fixture.create_server(scenario="valid") as server:
        exercise(root, Path(temp).resolve(), server)
