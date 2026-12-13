#!/usr/bin/env bash
# Observe only pre-login controls on a fresh hosted Mac. Keep screen content,
# URLs, login codes and client logs out of artifacts and console output.
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && "$(uname -s)" == Darwin ]] || exit 2
work="$(mktemp -d "$RUNNER_TEMP/workbuddy.XXXXXX")"
cd "$work"
# https://github.com/Homebrew/homebrew-cask/blob/HEAD/Casks/w/workbuddy-ai.rb
version=5.12.4.46031840-59e2205b
arch=arm64
checksum=b5039e427a9639011ee523df30d3644935407f981b6595f2ca707f4b421b019b
if [[ "$(uname -m)" == x86_64 ]]; then
    arch=x64
    checksum=743817b6db0d18ad6acf3cb2b3a177530a6e05153379814036468e718ee4f1b1
fi
curl -fsSL --retry 2 --max-time 200 "https://codebuddy-1328495429.cos.accelerate.myqcloud.com/workbuddy/saas/darwin-$arch/WorkBuddy-darwin-$arch-$version.dmg" -o app.dmg
echo "$checksum  app.dmg" | shasum -a 256 -c -
mkdir mounted
hdiutil attach -readonly -nobrowse -mountpoint "$work/mounted" app.dmg
trap 'hdiutil detach "$work/mounted" >/dev/null' EXIT
ditto "mounted/WorkBuddy AI.app" "WorkBuddy AI.app"
codesign --verify --deep --strict "WorkBuddy AI.app"
echo "Verified WorkBuddy AI $version $arch"
cat > inspect.swift <<'SWIFT'
import Foundation
import Vision
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
try VNImageRequestHandler(url: URL(fileURLWithPath: "local.png")).perform([request])
let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string.lowercased() }.joined(separator:" ")
let labels = ["workbuddy", "get started", "log in", "login", "sign in", "sign up", "continue with",
              "account", "email", "password", "scan", "privacy policy", "terms", "agree", "accept",
              "connectors", "settings", "preferences", "mcp", "extensions", "skip", "guest", "open project",
              "登录", "同意", "连接器", "设置"]
print("Visible labels:", labels.filter { text.contains($0) })
SWIFT
swiftc inspect.swift -o inspect
open -n "$work/WorkBuddy AI.app"
for delay in 10 22; do
    sleep "$delay"
    screencapture -xm local.png
    ./inspect
done
