#!/usr/bin/env bash
set -euo pipefail
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export PATH="$work:$PATH" calls="$work/calls" TMPDIR="$work"
cat > "$work/swift" <<'MOCK'
#!/usr/bin/env bash
[[ "$*" == "package --allow-writing-to-package-directory --allow-network-connections all cef bundle --product Kestrel" ]] || exit 2
echo attempt >> "$calls"
if [[ "$scenario" == compile ]]; then echo "compiler error"; exit 9; fi
if [[ "$scenario" == recover && "$(wc -l < "$calls")" -gt 1 ]]; then exit 0; fi
echo "error: curl failed with exit code 18 downloading https://cef-builds.spotifycdn.com/archive.tar.bz2"
exit 1
MOCK
printf '#!/bin/sh\nexit 0\n' > "$work/sleep"
chmod +x "$work/swift" "$work/sleep"
check() {
  : > "$calls"
  local status=0
  scenario="$1" bash "$(dirname "$0")/cef-bundle.sh" --product Kestrel || status=$?
  [[ "$status" == "$2" && "$(wc -l < "$calls")" -eq "$3" ]]
}
check recover 0 2
check compile 9 1
check interrupted 1 3
