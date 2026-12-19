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
trap 'rm -rf "$TEMP_DIR"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

APP="$TEMP_DIR/UpdaterFixtureHost.app"
EXECUTABLE="$APP/Contents/MacOS/UpdaterFixtureHost"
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

xcrun swiftc -swift-version 5 "$ROOT/scripts/updater_fixture_host/FixtureSigning.swift" \
  -o "$TEMP_DIR/fixture-signing"
python3 "$ROOT/scripts/run_updater_fixture.py" "$APP" "$TEMP_DIR/fixture-signing"

if [[ "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]; then
  SOURCE="$ROOT/scripts/updater_fixture_host"
  xcrun clang -fobjc-arc -fmodules -F "$FRAMEWORK_SEARCH_DIR" -framework Sparkle -framework AppKit \
    -Wl,-rpath,"$APP/Contents/Frameworks" "$SOURCE/ArchiveDriver.m" -o "$TEMP_DIR/archive-driver"
  xcrun swiftc "$SOURCE/ArchiveProbe.swift" -o "$TEMP_DIR/original"
  xcrun swiftc -D UPDATED "$SOURCE/ArchiveProbe.swift" -o "$TEMP_DIR/updated"
  export SPARKLE_GENERATOR="$(find "$ROOT/.build/artifacts" -type f -path '*/bin/generate_appcast' -print -quit)"
  test -x "$SPARKLE_GENERATOR"
  python3 "$ROOT/scripts/run_archive_fixture.py" "$TEMP_DIR"
fi
