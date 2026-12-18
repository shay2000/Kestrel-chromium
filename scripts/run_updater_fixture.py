"""Exercise Sparkle feed decisions and separately verify downloaded fixture bytes."""
import base64
import http.client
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
    return subprocess.check_output([helper], input=json.dumps(fields), text=True, timeout=10).strip()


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


def download(server, update, helper, public_key):
    # This probe is independent of Sparkle's installer. Never follow redirects or
    # open an address supplied by the appcast. Use the bound server directly.
    connection = http.client.HTTPConnection("127.0.0.1", server.port, timeout=5)
    try:
        connection.request("GET", "/payload")
        response = connection.getresponse()
        require(response.status == 200, "unexpected payload response")
        try:
            payload = response.read()
        except http.client.IncompleteRead as error:
            require(0 < len(error.partial) < len(server.payload_bytes), "expected partial transfer")
            return "interrupted"
    finally:
        connection.close()
    if len(payload) != update["contentLength"]:
        return "wrong-length"
    enclosure = ET.fromstring(server.appcast_bytes).find("channel/item/enclosure")
    signature = enclosure.attrib[fixture.appcast_fixture.SPARKLE + "edSignature"]
    return crypto(helper, payload, publicKey=public_key, signature=signature)


def run_case(app, helper, scenario, version, expectation, signed=True):
    server_case = scenario if scenario in fixture.SCENARIOS else "valid"
    with fixture.create_server(scenario=server_case) as server, tempfile.TemporaryDirectory() as temp:
        template = Path(__file__).parent / "updater_fixture_host" / "Info.plist.template"
        info = plistlib.loads(template.read_bytes())
        info.update(CFBundleVersion=version, CFBundleShortVersionString=version)
        if signed:
            info.update(SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True,
                        SUSignedFeedFailureExpirationInterval=0,
                        SUPublicEDKey=sign_fixture(server, helper, scenario))
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        output = Path(temp) / "output.json"
        env = dict(os.environ, HOME=temp, CFFIXED_USER_HOME=temp, XDG_CONFIG_HOME=temp + "/.config",
                   XDG_DATA_HOME=temp + "/.local/share", KESTREL_UPDATER_TEST_FEED=server.appcast_url,
                   KESTREL_UPDATER_TEST_OUTPUT=str(output))
        thread = threading.Thread(target=server.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        try:
            subprocess.run([app / "Contents/MacOS/UpdaterFixtureHost"], env=env, check=True, timeout=30)
            data = json.loads(output.read_text())
            check_decision(data, server, expectation, signed)
            if signed and expectation == "update":
                expected = {"bad-length": "wrong-length", "tampered-payload": "invalid",
                            "interrupted": "interrupted"}.get(scenario, "valid")
                actual = download(server, data["updateFound"], helper, info["SUPublicEDKey"])
                require(actual == expected, f"payload expected {expected}, got {actual}")
                if actual == "interrupted":
                    retry = download(server, data["updateFound"], helper, info["SUPublicEDKey"])
                    require(retry == "valid", "fresh download after interruption failed")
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
