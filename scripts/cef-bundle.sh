#!/usr/bin/env bash
# Retry only transport failures while CefSwift fetches the pinned distribution.
# Leave validation, compiler and signing failures visible on the first attempt.
set -euo pipefail
log="$(mktemp "${TMPDIR:-/tmp}/kestrel-cef.XXXXXXXX")"
trap 'rm -f "$log"' EXIT
for attempt in 1 2 3; do
  if swift package --allow-writing-to-package-directory --allow-network-connections all \
      cef bundle "$@" 2>&1 | tee "$log"; then
    exit 0
  else
    status=$?
  fi
  if [[ "$attempt" == 3 ]] || ! grep -Eq 'curl failed with exit code (6|7|18|28|52|56) downloading https://cef-builds\.spotifycdn\.com/' "$log"; then
    exit "$status"
  fi
  echo "CEF download interrupted. Retrying ($((attempt + 1))/3)." >&2
  sleep "$((attempt * 3))"
done
