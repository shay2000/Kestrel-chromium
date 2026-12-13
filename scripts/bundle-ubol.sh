#!/bin/bash
# Package the upstream Chromium release unchanged, including its GPL and
# third-party notices. Never fetch executable code at application startup.
set -euo pipefail
resources="${1:?missing Resources directory}"
version=2026.1210.1510
digest=6e2ed87cd6b6eb7570105260a705dd365a7ce082f7087bc52997b530b5d1f13c
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
archive="${KESTREL_UBOL_ARCHIVE:-$work/ubol.zip}"
if [[ -z "${KESTREL_UBOL_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location --retry 3 --proto '=https' \
    "https://github.com/uBlockOrigin/uBOL-home/releases/download/$version/uBOLite_$version.chromium.zip" -o "$archive"
fi
[[ "$(shasum -a 256 "$archive" | cut -d ' ' -f1)" == "$digest" ]] || { echo 'Unexpected uBO Lite release checksum' >&2; exit 1; }
mkdir -p "$resources"
unzip -q "$archive" -d "$work/extension"
test -s "$work/extension/LICENSE.txt"
test -s "$work/extension/manifest.json"
test ! -e "$resources/uBOLite"
mv "$work/extension" "$resources/uBOLite"
cat > "$resources/uBOLite-source.txt" <<NOTICE
uBlock Origin Lite $version by Raymond Hill and contributors
Distributed unchanged as a separate Chromium extension under GNU GPL v3.
License and component notices: uBOLite/LICENSE.txt and uBOLite/lib/
Corresponding source and build files: https://github.com/uBlockOrigin/uBOL-home/tree/$version
Source archive: https://github.com/uBlockOrigin/uBOL-home/archive/refs/tags/$version.zip
Binary SHA-256: $digest
NOTICE
