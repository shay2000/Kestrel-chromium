"""Exercise Sparkle feed decisions and separately verify downloaded fixture bytes."""
import base64
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import threading
import xml.etree.ElementTree as ET

import serve_appcast_fixture as fixture


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def crypto(helper, payload, **fields):
    fields["payload"] = base64.b64encode(payload).decode("ascii")
    return subprocess.check_output([helper], input=json.dumps(fields), text=True, timeout=120).strip()


def sign_fixture(server, helper, scenario):
    # Only the disposable host gets this public key. The helper never exports its private key.
    xml = server.appcast_bytes.decode().replace(
        "<enclosure ", '<enclosure sparkle:edSignature="__PAYLOAD_SIGNATURE__" ')
    result = json.loads(crypto(helper, server.payload_bytes, feed=xml))
    signed = base64.b64decode(result["appcast"], validate=True)
    if scenario == "tampered-feed":
        title = fixture.FIXTURE_TITLE.encode()
        require(signed.count(title) == 1, "expected one fixture title")
        signed = signed.replace(title, title.lower())  # Same length and valid XML.
    if scenario != "unsigned":
        server.appcast_bytes = signed
    if scenario == "wrong-key":
        return json.loads(crypto(helper, server.payload_bytes, feed=xml))["publicKey"]
    return result["publicKey"]


def check_decision(data, server, expectation, signed):
    require(data["timedOut"] is False and data["feedRequested"] is True, "feed delegate missing")
    require(data["requestedFeedURL"] == server.appcast_url, "feed override ignored")
    finished = data["finished"]
    require(finished["checkType"] == "updateInformation" and finished["updateCheckRawValue"] == 2,
            "unexpected update check")
    loaded, update = data["didFinishLoading"], data["updateFound"]
    none, aborted = data["noUpdate"], data["aborted"]
    if expectation in ("missing-feed", "rejected"):
        require(loaded is None and update is None and none is None, "bad feed was accepted")
        for error in (aborted, finished["error"]):
            require(error["domain"] == "SUSparkleErrorDomain" and error["description"], "missing failure")
            if expectation == "rejected":
                # SUAppcastParseError wrapping SUValidationError, not a network or XML failure.
                require(error["code"] == 1000 and error["underlyingCode"] == 3002, str(error))
        return

    require(loaded["itemCount"] == 1, "unexpected feed item count")
    require(loaded["signingStatus"] == ("succeeded" if signed else "skipped"), str(loaded))
    if expectation == "no-update":
        require(update is None and none["reason"] == 1, "expected latest version")
        require(none["reasonName"] == "SPUNoUpdateFoundReasonOnLatestVersion", str(none))
        for error in [none, finished["error"]] + ([aborted] if aborted is not None else []):
            require(error["domain"] == "SUSparkleErrorDomain" and error["code"] == 1001, str(error))
        return

    require(expectation == "update" and none is None and aborted is None and finished["error"] is None,
            "expected update")
    require(update["versionString"] == fixture.FIXTURE_VERSION == "2.0.0", "wrong version")
    require(update["displayVersionString"] == fixture.FIXTURE_SHORT_VERSION == "2.0.0", "wrong display version")
    require(update["fileURL"] == server.payload_url, "unexpected enclosure URL")
    offset = fixture.BAD_LENGTH_OFFSET if server.scenario == "bad-length" else 0
    require(update["contentLength"] == len(server.payload_bytes) + offset, "wrong declared length")


def run_host(app, env, output):
    output.unlink(missing_ok=True)
    subprocess.run([app / "Contents/MacOS/UpdaterFixtureHost"], env=env, check=True, timeout=30)
    return json.loads(output.read_text())


def check_download(app, env, output, server, helper, public_key):
    # Stop the disposable process at didDownloadUpdate. Inspect only its own
    # Sparkle cache, never a pre-existing profile or an installer destination.
    env = dict(env, KESTREL_FIXTURE_DOWNLOAD="1")
    cache = output.parent / "Library/Caches"

    def transferred():
        data = run_host(app, env, output)
        require(data["requestedFeedURL"] == server.appcast_url, "unexpected download feed")
        require(data["didFinishLoading"]["signingStatus"] == "succeeded", "unverified feed")
        require(data["updateFound"]["fileURL"] == server.payload_url, "unexpected download")
        return data

    data = transferred()
    if server.scenario == "interrupted":
        error = data["finished"]["error"]
        require(server.interrupted and not data["downloaded"], "partial download was accepted")
        require(error["domain"] == "SUSparkleErrorDomain" and error["code"] == 2001, str(error))
        data = transferred()  # Restart with the same temporary home and a complete response.
    require(data["downloaded"] and data["finished"] is None, "download callback missing")
    files = [p for p in cache.rglob("*") if "PersistentDownloads" in p.parts and p.is_file()]
    require(len(files) == 1, f"expected one disposable payload, got {len(files)}")
    payload = files[0].read_bytes()
    enclosure = ET.fromstring(server.appcast_bytes).find("channel/item/enclosure")
    signature = enclosure.attrib[fixture.appcast_fixture.SPARKLE + "edSignature"]
    result = crypto(helper, payload, publicKey=public_key, signature=signature)
    length_ok = len(payload) == data["updateFound"]["contentLength"]
    require(length_ok == (server.scenario != "bad-length"), "unexpected length result")
    require(result == ("invalid" if server.scenario == "tampered-payload" else "valid"),
            "unexpected payload signature result")
    print(f"Sparkle downloaded {server.scenario}: length matches={length_ok}, signature={result}", flush=True)


def run_case(app, helper, scenario, version, expectation, signed=True):
    server_case = scenario if scenario in fixture.SCENARIOS else "valid"
    with fixture.create_server(scenario=server_case) as server, tempfile.TemporaryDirectory() as temp:
        template = Path(__file__).parent / "updater_fixture_host" / "Info.plist.template"
        info = plistlib.loads(template.read_bytes())
        info.update(CFBundleVersion=version, CFBundleShortVersionString=version)
        if signed:
            info.update(SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True,
                        SUAllowsAutomaticUpdates=True, SUAutomaticallyUpdate=True,
                        SUSignedFeedFailureExpirationInterval=0,
                        SUPublicEDKey=sign_fixture(server, helper, scenario))
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        output = Path(temp) / "output.json"
        env = dict(os.environ, KESTREL_FIXTURE_DOWNLOAD="0", HOME=temp, CFFIXED_USER_HOME=temp, XDG_CONFIG_HOME=temp + "/.config",
                   XDG_DATA_HOME=temp + "/.local/share", KESTREL_UPDATER_TEST_FEED=server.appcast_url,
                   KESTREL_UPDATER_TEST_OUTPUT=str(output))
        thread = threading.Thread(target=server.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        try:
            data = run_host(app, env, output)
            check_decision(data, server, expectation, signed)
            if signed and expectation == "update":
                check_download(app, env, output, server, helper, info["SUPublicEDKey"])
        finally:
            server.shutdown()
            thread.join(timeout=5)
    print(f"{scenario}-{version}: passed ({expectation}, signed policy={signed})", flush=True)


def main(app, helper):
    require(app.name == "UpdaterFixtureHost.app" and not (app / "Contents/Info.plist").exists(),
            "expected a fresh disposable updater host")
    run_case(app, helper, "valid", "1.0.0", "update", signed=False)
    run_case(app, helper, "valid", "2.0.0", "no-update", signed=False)
    run_case(app, helper, "missing-feed", "1.0.0", "missing-feed", signed=False)
    run_case(app, helper, "bad-length", "1.0.0", "update", signed=False)
    for scenario in ("signed", "bad-length", "tampered-payload", "interrupted"):
        run_case(app, helper, scenario, "1.0.0", "update")
    run_case(app, helper, "signed", "2.0.0", "no-update")
    for scenario in ("tampered-feed", "wrong-key", "unsigned"):
        run_case(app, helper, scenario, "1.0.0", "rejected")


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
