#!/usr/bin/env bash
# Build Kestrel's Chromium Embedded Framework (CEF) macOS app bundle.
#
#   ./build.sh            release .app
#   ./build.sh debug      debug .app
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
CONFIG="${1:-release}"
BUILD_DIR="${KESTREL_BUILD_DIR:-$ROOT/build}"
APP="$BUILD_DIR/Kestrel.app"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: CEF app bundles must be built on macOS." >&2
  exit 1
fi

case "$CONFIG" in
  debug|release) ;;
  *) echo "usage: $0 [debug|release]" >&2; exit 2 ;;
esac

cd "$ROOT"
# Previous bundles and the CEF distribution can carry extended attributes
# into CEF's re-sign step.
if [[ -d "$BUILD_DIR" ]]; then xattr -cr "$BUILD_DIR" 2>/dev/null || true; fi
if [[ -d "$ROOT/.cef" ]]; then xattr -cr "$ROOT/.cef" 2>/dev/null || true; fi
if [[ -d "$ROOT/.build" ]]; then xattr -cr "$ROOT/.build" 2>/dev/null || true; fi
swift package resolve
bash "$ROOT/scripts/apply-cefswift-patches.sh"
bash "$ROOT/scripts/cef-bundle.sh" \
  --product Kestrel \
  --configuration "$CONFIG" \
  --output "$BUILD_DIR" \
  --bundle-id com.shayprasad.Kestrel \
  --sign -
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  python3 scripts/check-bundled-engine.py "$APP" .build/checkouts/CefSwift/CEF_VERSION.json
fi

# CefSwift assembles and signs the CEF framework and helper apps. Add Kestrel's
# app resources, Sparkle's dynamic framework and browser permission
# descriptions, then re-sign the app container so its resource seal includes
# them while preserving nested code.
mkdir -p "$APP/Contents/Resources"
bash "$ROOT/scripts/bundle-ubol.sh" "$APP/Contents/Resources"
bash "$ROOT/scripts/bundle-consent.sh" "$APP/Contents/Resources"
SPARKLE_FRAMEWORK="$(find "$ROOT/.build/artifacts" -path '*/Sparkle.framework' -print -quit)"
if [[ -z "$SPARKLE_FRAMEWORK" || ! -d "$SPARKLE_FRAMEWORK" ]]; then
  echo "error: the resolved Sparkle.framework was not found under .build/artifacts." >&2
  exit 1
fi
mkdir -p "$APP/Contents/Frameworks"
cp -R "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"
# SwiftPM links the executable to Sparkle with @rpath, but CefSwift's app
# template does not include the app-level Frameworks directory in its runpath.
# Add it explicitly so dyld can resolve the framework from this bundle.
MAIN_EXECUTABLE="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")"
if ! otool -l "$MAIN_EXECUTABLE" | grep -Fq '@executable_path/../Frameworks'; then
  install_name_tool -add_rpath '@executable_path/../Frameworks' "$MAIN_EXECUTABLE"
fi
cp "$ROOT/licenses/Sparkle-LICENSE.txt" "$APP/Contents/Resources/Sparkle-LICENSE.txt"
# SwiftPM's output directory capitalises the configuration on newer Xcode
# toolchains; match either case so local and hosted builds find the bundle.
RESOURCE_BUNDLE="$(find "$ROOT/.build" -type d -name 'KestrelChromium_KestrelWebKit.bundle' -ipath "*/$CONFIG/*" -print -quit)"
if [[ -z "$RESOURCE_BUNDLE" || ! -d "$RESOURCE_BUNDLE" ]]; then
  echo "error: the compiled Kestrel resource bundle was not found under .build for $CONFIG." >&2
  exit 1
fi
# `swift build` copies .xcassets as a directory instead of compiling it to an
# Assets.car. Compile the catalog into the same resource bundle so SwiftUI's
# Image(name, bundle:) lookups work in the packaged app.
xcrun actool \
  --compile "$RESOURCE_BUNDLE" \
  --platform macosx \
  --minimum-deployment-target 14.0 \
  --output-partial-info-plist "$BUILD_DIR/KestrelAssetsInfo.plist" \
  "$ROOT/KestrelWebKit/Assets.xcassets"
test -s "$RESOURCE_BUNDLE/Assets.car"
cp -R "$RESOURCE_BUNDLE" "$APP/Contents/Resources/KestrelChromium_KestrelWebKit.bundle"
cp "$ROOT/KestrelWebKit/Kestrel.icns" "$APP/Contents/Resources/Kestrel.icns"
INFO="$APP/Contents/Info.plist"
set_plist_string() {
  local key="$1" value="$2"
  /usr/libexec/PlistBuddy -c "Set :$key $value" "$INFO" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :$key string $value" "$INFO"
}
set_plist_bool() {
  local key="$1" value="$2"
  /usr/libexec/PlistBuddy -c "Set :$key $value" "$INFO" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :$key bool $value" "$INFO"
}
set_plist_string CFBundleDisplayName "Kestrel Chromium"
set_plist_string CFBundleIconFile Kestrel.icns
set_plist_string CFBundleShortVersionString "$VERSION"
set_plist_string CFBundleVersion "$VERSION"
# Distinguish development builds sharing a display version without embedding a checkout path.
revision="$(git -C "$ROOT" rev-parse --short=12 HEAD 2>/dev/null || true)"
if [[ "$revision" =~ ^[0-9a-f]{12,40}$ ]]; then set_plist_string KestrelRevision "$revision"; fi
chromium_version="$(python3 -c 'import json; print(json.load(open(".build/checkouts/CefSwift/CEF_VERSION.json"))["chromium"])')"
set_plist_string KestrelChromiumVersion "$chromium_version"
set_plist_string LSApplicationCategoryType public.app-category.utilities
set_plist_string NSCameraUsageDescription "Websites you visit may ask to use your camera."
set_plist_string NSMicrophoneUsageDescription "Websites you visit may ask to use your microphone."
set_plist_string NSBluetoothAlwaysUsageDescription "Bluetooth lets websites verify that a phone used for passkey sign-in is nearby."
set_plist_string NSLocationUsageDescription "Websites you visit may ask to use your location."
set_plist_string NSLocationWhenInUseUsageDescription "Websites you visit may ask to use your location."
set_plist_string NSDownloadsFolderUsageDescription "Files you download are saved to your Downloads folder."
set_plist_string SUFeedURL "https://github.com/shay2000/Kestrel-chromium/releases/latest/download/appcast.xml"
set_plist_string SUPublicEDKey "1Fe/NeDkmo8kFRAvGxgma0GKqbad8w3is5pGuHSwkdc="
set_plist_bool SUEnableAutomaticChecks true
set_plist_bool SUEnableInstallerLauncherService true

if ! /usr/libexec/PlistBuddy -c 'Print :CFBundleURLTypes' "$INFO" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes array' "$INFO"
fi
if ! /usr/libexec/PlistBuddy -c 'Print :CFBundleURLTypes:0' "$INFO" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes:0 dict' "$INFO"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes:0:CFBundleTypeRole string Viewer' "$INFO"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes:0:CFBundleURLName string HTTP and HTTPS web pages' "$INFO"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes:0:CFBundleURLSchemes array' "$INFO"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string http' "$INFO"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes:0:CFBundleURLSchemes:1 string https' "$INFO"
fi

if ! /usr/libexec/PlistBuddy -c 'Print :NSAppTransportSecurity' "$INFO" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c 'Add :NSAppTransportSecurity dict' "$INFO"
fi
/usr/libexec/PlistBuddy -c 'Add :NSAppTransportSecurity:NSAllowsArbitraryLoads bool true' "$INFO" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c 'Set :NSAppTransportSecurity:NSAllowsArbitraryLoads true' "$INFO"
cp "$ROOT/licenses/CEF-LICENSE.txt" "$APP/Contents/Resources/CEF-LICENSE.txt"
cp "$ROOT/licenses/CefSwift-LICENSE.txt" "$APP/Contents/Resources/CefSwift-LICENSE.txt"
bash "$ROOT/scripts/package-codex-runtime.sh" "$APP"
bridge="$APP/Contents/MacOS/KestrelMCPBridge"
xcrun swiftc -parse-as-library -target arm64-apple-macos14.0 "$ROOT/scripts/KestrelMCPBridge.swift" -o "$bridge"
codesign --force --sign - "$bridge"
# Copied resources can carry extended attributes from the source tree or
# download cache; codesign rejects that detritus in the resource envelope.
xattr -cr "$APP"
codesign --force --sign - "$APP" >/dev/null
codesign --verify --deep --strict "$APP"

echo "built: $APP"
