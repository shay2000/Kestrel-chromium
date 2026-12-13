#!/bin/bash
set -euo pipefail
resources="${1:?missing Resources directory}"
version=v1.1.5
digest=37cec881fc5f53c84419e39d6a01cb79ff0b06b8df556219ac5c74887ba1473a
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
archive="${KESTREL_CONSENT_ARCHIVE:-$work/consent.zip}"
if [[ -z "${KESTREL_CONSENT_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location --retry 3 --proto '=https' \
    "https://github.com/cavi-au/Consent-O-Matic/releases/download/$version/consent-o-matic-$version-unpacked-release-chromium.zip" -o "$archive"
fi
[[ "$(shasum -a 256 "$archive" | cut -d ' ' -f1)" == "$digest" ]] || { echo 'Unexpected Consent-O-Matic checksum' >&2; exit 1; }
mkdir -p "$resources"
unzip -q "$archive" -d "$work/extension"
test -s "$work/extension/manifest.json"
test ! -e "$resources/Consent-O-Matic"
mv "$work/extension" "$resources/Consent-O-Matic"
cp "$(dirname "$0")/../ThirdParty/Consent-O-Matic-LICENSE.txt" "$resources/"
