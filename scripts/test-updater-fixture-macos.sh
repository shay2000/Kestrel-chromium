#!/usr/bin/env bash
# Build and run a disposable macOS updater host against the loopback appcast.
# Uses a throwaway bundle and public key; no production feed, signing key or external network.
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: updater fixture host requires macOS." >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SPARKLE_FRAMEWORK="$(find "$ROOT/.build/artifacts" -type d -name Sparkle.framework -print -quit 2>/dev/null || true)"
if [[ -z "$SPARKLE_FRAMEWORK" ]]; then
  echo "info: Sparkle.framework not found under .build/artifacts; running swift build -c debug."
  swift build -c debug
  SPARKLE_FRAMEWORK="$(find "$ROOT/.build/artifacts" -type d -name Sparkle.framework -print -quit 2>/dev/null || true)"
fi
if [[ -z "$SPARKLE_FRAMEWORK" || ! -d "$SPARKLE_FRAMEWORK" ]]; then
  echo "error: Sparkle.framework was not found under .build/artifacts." >&2
  exit 1
fi

TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/kestrel-updater-fixture.XXXXXX")"
SERVER_PID=""

cleanup() {
  local status=$?
  trap - EXIT
  if [[ -n "${SERVER_PID:-}" ]]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
    SERVER_PID=""
  fi
  rm -rf "$TEMP_DIR"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

APP="$TEMP_DIR/UpdaterFixtureHost.app"
EXECUTABLE="$APP/Contents/MacOS/UpdaterFixtureHost"
INFO_TEMPLATE="$ROOT/scripts/updater_fixture_host/Info.plist.template"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks"
cp -R "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"

FRAMEWORK_SEARCH_DIR="$(dirname "$SPARKLE_FRAMEWORK")"
FRAMEWORK_HEADERS="$SPARKLE_FRAMEWORK/Headers"
ARCH="$(uname -m)"
xcrun swiftc -swift-version 5 -D DEBUG \
  -target "$ARCH-apple-macos14.0" \
  -F "$FRAMEWORK_SEARCH_DIR" \
  -I "$FRAMEWORK_HEADERS" \
  -framework Sparkle \
  -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
  "$ROOT/KestrelWebKit/KestrelUpdater.swift" \
  "$ROOT/scripts/updater_fixture_host/main.swift" \
  -o "$EXECUTABLE"

if ! otool -l "$EXECUTABLE" | grep -Fq '@executable_path/../Frameworks'; then
  echo "error: fixture host is missing @executable_path/../Frameworks rpath." >&2
  exit 1
fi

write_info_plist() {
  local version="$1"
  python3 - "$INFO_TEMPLATE" "$APP/Contents/Info.plist" "$version" <<'PY'
import pathlib
import sys

template_path, destination, version = sys.argv[1:4]
text = pathlib.Path(template_path).read_text(encoding="utf-8")
text = text.replace("__CF_BUNDLE_VERSION__", version)
text = text.replace("__CF_BUNDLE_SHORT_VERSION__", version)
pathlib.Path(destination).write_text(text, encoding="utf-8")
PY
}

stop_server() {
  if [[ -n "${SERVER_PID:-}" ]]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
    SERVER_PID=""
  fi
}

STARTED_APPCAST_URL=""

start_server() {
  local scenario="$1"
  local log="$2"
  STARTED_APPCAST_URL=""
  python3 "$ROOT/scripts/serve_appcast_fixture.py" \
    --host 127.0.0.1 --port 0 --scenario "$scenario" > "$log" 2>&1 &
  SERVER_PID=$!

  local appcast_url=""
  for _ in $(seq 1 100); do
    if grep -q '^Appcast URL: ' "$log" 2>/dev/null; then
      appcast_url="$(sed -n 's/^Appcast URL: //p' "$log" | head -n 1)"
      break
    fi
    if ! kill -0 "$SERVER_PID" 2>/dev/null; then
      echo "error: fixture server exited before printing the Appcast URL for $scenario." >&2
      cat "$log" >&2 || true
      stop_server
      return 1
    fi
    sleep 0.1
  done
  if [[ -z "$appcast_url" ]]; then
    echo "error: timed out waiting for the Appcast URL for $scenario." >&2
    cat "$log" >&2 || true
    stop_server
    return 1
  fi
  STARTED_APPCAST_URL="$appcast_url"
}

run_scenario() {
  local scenario="$1"
  local host_version="$2"
  local expectation="$3"
  local case_name="$scenario-$host_version"
  local case_dir="$TEMP_DIR/$case_name"
  local server_log="$case_dir/server.log"
  local output_path="$case_dir/output.json"
  local host_log="$case_dir/host.log"
  mkdir -p "$case_dir"

  write_info_plist "$host_version"
  start_server "$scenario" "$server_log"
  local appcast_url="$STARTED_APPCAST_URL"

  local result=0
  if ! python3 - "$ROOT" "$EXECUTABLE" "$appcast_url" "$output_path" "$expectation" "$case_name" "$host_log" <<'PY'
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys

root, executable, feed_url, output_path, expectation, case_name, host_log = sys.argv[1:8]

spec = importlib.util.spec_from_file_location(
    "serve_appcast_fixture", Path(root) / "scripts" / "serve_appcast_fixture.py"
)
serve = importlib.util.module_from_spec(spec)
spec.loader.exec_module(serve)

if not feed_url.startswith("http://127.0.0.1:"):
    raise AssertionError(f"{case_name}: feed is not loopback 127.0.0.1: {feed_url!r}")
base_url = feed_url[: -len("/appcast.xml")]
if not feed_url.endswith("/appcast.xml"):
    raise AssertionError(f"{case_name}: unexpected feed URL {feed_url!r}")
expected_payload_url = base_url + "/payload"

env = os.environ.copy()
home = Path(output_path).parent / "home"
home.mkdir(parents=True, exist_ok=True)
env["HOME"] = str(home)
env["XDG_CONFIG_HOME"] = str(home / ".config")
env["XDG_DATA_HOME"] = str(home / ".local" / "share")
env["KESTREL_UPDATER_TEST_FEED"] = feed_url
env["KESTREL_UPDATER_TEST_OUTPUT"] = output_path
try:
    completed = subprocess.run(
        [executable],
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )
except subprocess.TimeoutExpired as error:
    Path(host_log).write_text(
        f"timeout\nstdout:\n{error.stdout or ''}\nstderr:\n{error.stderr or ''}",
        encoding="utf-8",
    )
    raise AssertionError(f"{case_name}: fixture host timed out") from error

Path(host_log).write_text(
    f"exit: {completed.returncode}\nstdout:\n{completed.stdout}\nstderr:\n{completed.stderr}",
    encoding="utf-8",
)
if completed.returncode != 0:
    raise AssertionError(
        f"{case_name}: fixture host exited with {completed.returncode}; see {host_log}"
    )

output_file = Path(output_path)
if not output_file.is_file():
    raise AssertionError(f"{case_name}: output JSON was not written")
data = json.loads(output_file.read_text(encoding="utf-8"))

assert data["timedOut"] is False, f"{case_name}: host timed out"
assert data["feedRequested"] is True, f"{case_name}: feed delegate was not called"
assert data["requestedFeedURL"] == feed_url, (
    f"{case_name}: delegate feed precedence failed: {data['requestedFeedURL']!r}"
)
finished = data["finished"]
assert isinstance(finished, dict), f"{case_name}: finished callback missing"
assert finished["checkType"] == "updateInformation", (
    f"{case_name}: unexpected check type {finished['checkType']!r}"
)
assert finished["updateCheckRawValue"] == 2, (
    f"{case_name}: unexpected update check raw value {finished['updateCheckRawValue']!r}"
)

if expectation == "update":
    loading = data["didFinishLoading"]
    assert isinstance(loading, dict), f"{case_name}: didFinishLoading missing"
    assert loading["itemCount"] == 1, f"{case_name}: item count {loading['itemCount']!r}"
    assert loading["signingStatus"] == "skipped", (
        f"{case_name}: unexpected signing status {loading['signingStatus']!r}"
    )
    update = data["updateFound"]
    assert isinstance(update, dict), f"{case_name}: updateFound missing"
    assert update["versionString"] == serve.FIXTURE_VERSION == "2.0.0", (
        f"{case_name}: unexpected version {update['versionString']!r}"
    )
    assert update["displayVersionString"] == serve.FIXTURE_SHORT_VERSION == "2.0.0", (
        f"{case_name}: unexpected display version {update['displayVersionString']!r}"
    )
    assert update["fileURL"] == expected_payload_url, (
        f"{case_name}: unexpected payload URL {update['fileURL']!r}"
    )
    assert update["fileURL"].startswith("http://127.0.0.1:"), (
        f"{case_name}: payload URL is not loopback: {update['fileURL']!r}"
    )
    assert update["contentLength"] == len(serve.PAYLOAD_BYTES), (
        f"{case_name}: unexpected content length {update['contentLength']!r}"
    )
    assert data["noUpdate"] is None, f"{case_name}: unexpected noUpdate result"
    assert data["aborted"] is None, f"{case_name}: unexpected aborted result"
    assert finished["error"] is None, f"{case_name}: unexpected finished error"
elif expectation == "no-update":
    loading = data["didFinishLoading"]
    assert isinstance(loading, dict), f"{case_name}: didFinishLoading missing"
    assert loading["itemCount"] == 1, f"{case_name}: item count {loading['itemCount']!r}"
    assert data["updateFound"] is None, f"{case_name}: unexpected updateFound result"
    no_update = data["noUpdate"]
    assert isinstance(no_update, dict), f"{case_name}: noUpdate missing"
    assert no_update["code"] == 1001, f"{case_name}: unexpected noUpdate code {no_update['code']!r}"
    assert no_update["domain"] == "SUSparkleErrorDomain", (
        f"{case_name}: unexpected noUpdate domain {no_update['domain']!r}"
    )
    assert no_update["reason"] == 1, f"{case_name}: unexpected reason {no_update['reason']!r}"
    assert no_update["reasonName"] == "SPUNoUpdateFoundReasonOnLatestVersion", (
        f"{case_name}: unexpected reason name {no_update['reasonName']!r}"
    )
    aborted = data["aborted"]
    if aborted is not None:
        assert isinstance(aborted, dict), f"{case_name}: unexpected aborted result"
        assert aborted["code"] == 1001, (
            f"{case_name}: unexpected aborted code for no-update {aborted['code']!r}"
        )
        assert aborted["domain"] == "SUSparkleErrorDomain", (
            f"{case_name}: unexpected aborted domain {aborted['domain']!r}"
        )
    finished_error = finished["error"]
    assert isinstance(finished_error, dict), f"{case_name}: finished error missing"
    assert finished_error["code"] == 1001, (
        f"{case_name}: unexpected finished error code {finished_error['code']!r}"
    )
    assert finished_error["domain"] == "SUSparkleErrorDomain", (
        f"{case_name}: unexpected finished error domain {finished_error['domain']!r}"
    )
elif expectation == "aborted":
    assert data["didFinishLoading"] is None, f"{case_name}: unexpected didFinishLoading"
    assert data["updateFound"] is None, f"{case_name}: unexpected updateFound result"
    assert data["noUpdate"] is None, f"{case_name}: unexpected noUpdate result"
    aborted = data["aborted"]
    assert isinstance(aborted, dict), f"{case_name}: aborted missing"
    assert isinstance(aborted["code"], int), f"{case_name}: aborted code missing"
    assert aborted["domain"] == "SUSparkleErrorDomain", (
        f"{case_name}: unexpected aborted domain {aborted['domain']!r}"
    )
    assert isinstance(aborted["description"], str) and aborted["description"], (
        f"{case_name}: aborted description missing"
    )
    assert isinstance(finished["error"], dict), f"{case_name}: finished error missing"
elif expectation == "bad-length":
    loading = data["didFinishLoading"]
    assert isinstance(loading, dict), f"{case_name}: didFinishLoading missing"
    assert loading["itemCount"] == 1, f"{case_name}: item count {loading['itemCount']!r}"
    update = data["updateFound"]
    assert isinstance(update, dict), f"{case_name}: updateFound missing"
    assert update["versionString"] == serve.FIXTURE_VERSION, (
        f"{case_name}: unexpected version {update['versionString']!r}"
    )
    expected_length = len(serve.PAYLOAD_BYTES) + serve.BAD_LENGTH_OFFSET
    assert update["contentLength"] == expected_length, (
        f"{case_name}: declared content length {update['contentLength']!r} != {expected_length}"
    )
    assert update["fileURL"] == expected_payload_url, (
        f"{case_name}: unexpected payload URL {update['fileURL']!r}"
    )
    assert data["noUpdate"] is None, f"{case_name}: unexpected noUpdate result"
    assert data["aborted"] is None, f"{case_name}: unexpected aborted result"
    assert finished["error"] is None, f"{case_name}: unexpected finished error"
else:
    raise AssertionError(f"unknown expectation {expectation!r}")

print(
    f"{case_name}: passed (feed={feed_url}, update={data['updateFound'] is not None}, "
    f"noUpdate={data['noUpdate'] is not None}, aborted={data['aborted'] is not None})"
)
PY
  then
    result=1
  fi

  stop_server
  if [[ "$result" -ne 0 ]]; then
    echo "error: scenario $case_name failed." >&2
    if [[ -s "$host_log" ]]; then
      cat "$host_log" >&2 || true
    fi
    if [[ -s "$server_log" ]]; then
      echo "--- server log ---" >&2
      cat "$server_log" >&2 || true
    fi
    return "$result"
  fi
}

run_scenario valid 1.0.0 update
run_scenario valid 2.0.0 no-update
run_scenario missing-feed 1.0.0 aborted
# Appcast-decision acceptance only: checkForUpdateInformation does not download the enclosure.
run_scenario bad-length 1.0.0 bad-length

echo "Updater fixture host scenarios passed."
