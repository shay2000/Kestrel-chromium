# Kestrel Chromium

[Current development notes](HANDOFF.md) · The [performance log](OPTIMISATION_LOG.md) compares 1.1.9 with 1.1.8 and Ardia. Preview features and remaining checks are tracked in the [roadmap](ROADMAP.md).

[1.2.2 Apple Silicon development DMG](https://github.com/shay2000/Kestrel-chromium/actions/runs/49674840969/artifacts/16943804793) · [Changes](CHANGELOG.md) · Shift-Command-N opens a private window with separate temporary site storage. Each window holds one page. Downloads and pop-ups are disabled.

[1.1.8 recovery changes](docs/RECOVERY_1_1_8.md) · Keep the active split when the session fills up, protect pins from large site icons and review unavailable local extensions in Settings.

[Everyday browsing in 1.1.7](docs/EVERYDAY_1_1_7.md) · Search tabs with Shift-Command-A, filter history by date and customise Reader.

[1.1.6 legibility pass](CHANGELOG.md) · Search hints and Settings descriptions use stronger contrast. Turn on Increase Contrast in macOS Accessibility → Display for full label contrast on these hints and warnings.

[1.1.5 development notes](CHANGELOG.md) · With a webpage open, use Extensions → Show Extensions in the macOS menu bar to pin or unpin a toolbar action. Choose shortcuts beside Chats separately in Settings → Extensions.

[1.1.4 development notes](CHANGELOG.md) · Opening a new window after closing the last one restores your saved profile pins. Use File → Reopen Closed Window to recover the closed tabs as well.

[1.1.3 cookie choices](docs/COOKIES_1_1_3.md) · Opt into Consent-O-Matic in Settings → Privacy or manage third-party cookies separately.

[1.1.2 built-in ad blocking](docs/BLOCKING_1_1_2.md) · uBlock Origin Lite is on by default. Change it per profile in Extensions or Settings and restart Kestrel.

[1.1.1 extension compatibility](docs/EXTENSIONS_1_1_1.md) · Store installs, Finder ZIPs, signed CRX3 imports and live Manifest V3 checks.

[1.1.0 development guide](docs/CONTROL_1_1_0.md) · Reconnect each agent with a new URL, approve one tab, pause access and review related tabs locally. [Client verification matrix](docs/CONNECT_AGENTS.md) includes separate results for WorkBuddy Desktop and CodeBuddy CLI.

[MacBook sizing report](docs/MACBOOK_LAYOUT.md) · Verified 2× laptop window sizes, split dragging and dark appearance.

[1.0.8 migration guide](docs/MOVE_IN_1_0_8.md) · Review selected exports, undo an import, compare signed extension access and retry failed pages.

[1.0.7 development guide](docs/FIND_AND_READ_1_0_7.md) · Search with local commands, read an article, add a third pane or move a live page to a compact window.

[1.0.6 development guide](docs/ORGANISATION_1_0_6.md) · Hold a dragged tab to group it. Use the rail for named workspaces or Tabs → Profiles for a separate website login.

[Download 1.0.3 Preview 1](#download-the-preview) · [Changelog](CHANGELOG.md) · [Native testing report](docs/SPLIT_PREVIEW_AND_EXTENSIONS_2026-12-12.md)

[Sidebar, drag and search review](docs/SIDEBARS_AND_SEARCH_2026-12-12.md) — 12 December 2026. The tab rail and Assistant slide in from opposite sides. The address bar sits above the pins and neighboring tabs move during a drag. See also the [earlier Chromium and extension audit](docs/CHROMIUM_DRAG_2026-12-11.md).

Kestrel Chromium is the Chromium-engine build of the Kestrel macOS browser. It embeds the Chrome-style Chromium runtime through [CEF](https://bitbucket.org/chromiumembedded/cef/) and [CefSwift](https://github.com/Rajaniraiyn/CefSwift); web pages are rendered by Chromium, not `WKWebView`.

The app carries over Kestrel's SwiftUI browser, tabs and split view, assistant and provider integrations, bounded page operator, local profile fill, MCP server, bookmarks, settings, updater, and optional Codex host. Chromium backs each tab and the extension manager. The built-in `chrome://extensions` page uses Chromium's own runtime. Kestrel Settings stages Manifest V3 extension folders, ZIP archives, and signature-verified CRX3 packages for permission review; approved extensions load when Kestrel starts. Compatibility varies by extension and has not been established for the Chrome Web Store catalogue as a whole.

CRX3 imports verify RSA/SHA-256 or ECDSA/P-256 signatures and preserve the signed developer extension ID when Chromium loads the extracted package. Conflicting manifest keys, tampered packages and legacy CRX2 files are rejected. ZIP and folder imports have no verified package signature. This verification does not prove Chrome Web Store provenance or broad API compatibility.

The Chromium build keeps its own browser profile. Cookies and history from a WebKit build are not migrated. Saved chats are imported from the older WebKit sandbox only when the current archive is absent; existing or deliberately empty archives are preserved. Other current settings and Keychain stores retain their values.

On first launch, Kestrel seeds YouTube, Gmail, Google Drive, X, Reddit, and OneDrive into both the bookmarks and the pinned site tiles above the tab list. Existing bookmark lists and pinned sites, including deliberately empty lists, are kept as they are.

## Download the preview

[Download the Apple silicon DMG](https://github.com/shay2000/Kestrel-chromium/releases/download/v1.0.4-chromium-preview.1/Kestrel-Chromium-1.0.4-arm64.dmg) · [SHA-256 checksum](https://github.com/shay2000/Kestrel-chromium/releases/download/v1.0.4-chromium-preview.1/Kestrel-Chromium-1.0.4-arm64.dmg.sha256) · [Release notes](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.4-chromium-preview.1)

In **1.0.4 Preview 1**, open Settings → Connections to set up a local MCP client. For a floating webpage, press ⌘T, type a URL or search and choose **Preview**. Escape closes the preview. **Open in Tab** or ⌘Return keeps the page and your form entries.

For Apple silicon Macs running macOS 14 or later. The app is **ad-hoc signed and not notarised**, so Gatekeeper may block it.

## Connect an agent

[Setup guide for WorkBuddy, Codex, Kilo, Claude and other MCP clients](docs/CONNECT_AGENTS.md). The 1.0.4 preview includes the client picker and the Claude Desktop bridge. See the [release roadmap](ROADMAP.md) for upcoming work.

## Earlier port history

The review branch also contains [desktop parity fixes](docs/DESKTOP_PARITY_FIXES_2026-11-06.md) for split-page ownership, reentrant native creation, Command-arrow shortcuts, native address focus and clean Command-Q, plus saved-chat upgrade migration. Native testing passes 590 tests (five skips), the actual migration, both engines' menu/advanced workflows and direct split-document checks. Fully framed narrow captures were inspected against shipped WebKit 1.0.0. [Full Mac acceptance 42242594639](https://github.com/shay2000/Kestrel-chromium/actions/runs/42242594639) passes at `0ab4e61dd99b0d4a557f0b71bde646375cd3001f`, including native Store/actions, fresh popup-open quit and clean app/DMG/signatures. [Review DMG/checksum](https://github.com/shay2000/Kestrel-chromium/actions/runs/42242594639/artifacts/13518745146) (expires 6 December; retains version 1.0.2). These changes are separate from the published 1.0.2 DMG below.

[Native Mac run 42085793532](https://github.com/shay2000/Kestrel-chromium/actions/runs/42085793532), source `757a17f779ea6dfe01527500c1189e4cebaedc09`, passed all 17 real focus/toolbar/network assertions, native overlay/window-order checks, seven CRX cases, 11 CEF lifecycle/ownership cases, browser/MV3/selection smoke, cancellable/rapid/last-page closure, Store installs/options/restart, genuine extension action/setup/restart/popup-quit acceptance, WebKit comparison and clean DMG/signatures. Screenshots were inspected. [Publication 42087963304](https://github.com/shay2000/Kestrel-chromium/actions/runs/42087963304) verifies and promotes those bytes without rebuilding.

Google Translate's actual popup reported the selected Kestrel URL before and after restart; menu and sidebar actions and both visible placement-toggle states passed. Dark Reader modifies example.com before and after relaunch. Window censuses reject escaped standalone Chromium toolbars while recording the native toolbar embedded beneath Kestrel's own header. [Implementation and evidence](docs/EXTENSION_ACTIONS_2026-11-05.md).

**Latest review audit — 11 December 2026:** the native Mac workflow passed 591 SwiftPM tests (five skips), browser lifecycle/focus checks, Chrome Web Store installs, extension actions after restart, and the WebKit menu/advanced-flow comparison. The follow-up [full menu and layout audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114) opened/clicked all 8 Kestrel and 22 Ardia enabled submenu surfaces, activated 46 and 91 eligible enabled menu actions with zero failures, and checked all seven Settings categories. At three window sizes, enabled controls stayed on-screen and in-bounds; menu row heights were consistently 24 points apart from one taller Help row per app. A same-runner benchmark compared Kestrel with Ardia 0.2.50; the current build improved on its Kestrel baseline but Ardia remained faster on local navigation and lighter at idle. A visible Settings flow passed for one synthetic Manifest V3 ZIP, including permission approval and restart activation. See the [full user-flow and Ardia audit](docs/USER_FLOW_AND_ARDIA_AUDIT_2026-12-11.md) and [menu, screenshots and accessibility artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114/artifacts/16532956708).

Compatibility remains bounded to tested extensions and API paths. Initial GET routing does not preserve provisional native tab IDs or virtualise every tabs/windows API. Dynamic shortcut artwork/badge mirroring, catalogue-wide compatibility, third-party CRX3 packages and vendor-specific native integrations remain unverified.

Physical phone/QR passkey sign-in remains unverified. The [1.0.1 QR audit](docs/EXTENSION_MENU_QR_AUDIT_2026-11-05.md) produced no FIDO QR because the runner's virtual Bluetooth controller could not power on. Apple's iCloud Passwords helper requires an accepted signed browser identity; Kestrel is absent from Apple's current list. [Free passkey options](docs/FREE_PASSKEY_OPTIONS_2026-10-31.md) · [Apple extension research](docs/APPLE_PASSWORDS_EXTENSION_2026-10-31.md).

One material difference remains in page automation: CefSwift exposes JavaScript execution in the page's main world. Kestrel's CEF operator keeps its fixed scripts, bounded data, action allow-list, approvals, and revalidation, but does not retain WebKit's isolated JavaScript world. Do not treat that as equivalent isolation or use model-supplied JavaScript/selectors.

See [HANDOFF.md](HANDOFF.md) for the active review branch, latest CRX verification results and remaining release gates.

## Build on macOS

Requirements: macOS 14 or later, Xcode 16 or later, Swift 6, and an internet connection for the pinned CEF package and binary download.

```sh
./build.sh
open build/Kestrel.app
```

Use `./build.sh debug` for a debug configuration. CEF's helper processes use Chromium's sandbox. The generated app is ad-hoc signed for local development; it is not notarized for distribution.

The `macos-26` GitHub Actions workflow builds pull requests and can be run manually. It reports the runner's macOS/Xcode versions, launches and smoke-checks the app, runs the WebKit comparison, then uploads a clean zipped app, a versioned `.dmg` with SHA-256 checksum, screenshots, and the build log. The DMG is an ad-hoc signed review build, not a notarized public release.

## CEF dependency and licensing

The package pins [CefSwift](https://github.com/Rajaniraiyn/CefSwift) at commit `b18cceef8afaf6686147e19a9239f31c2dd81541`, which pins the CEF and Chromium build used by this app. `build.sh` resolves that dependency and applies `patches/cefswift-browser-lifecycle.patch`, rejecting an unexpected revision or patch state. It then creates the required CEF framework and helper-app layout, embeds Sparkle for the updater, adds Kestrel's macOS browser permission descriptions and URL handling, and packages the CEF, CefSwift and Sparkle notices in `Kestrel.app/Contents/Resources`. A Codex runtime is included only when a developer explicitly supplies the pinned official executable with `KESTREL_CODEX_EXECUTABLE`.

## Source layout

- `KestrelChromium/` — CEF-backed app entry point, browser stores, operator, extension host, and Chromium bridge.
- `KestrelWebKit/` — shared Kestrel UI and engine-independent assistant/settings code, plus retained WebKit reference implementations.
- `Package.swift` — builds the `Kestrel` CEF app product and platform-neutral package tests.
- `build.sh` — bundles the CEF product as a runnable macOS app.
- `.github/workflows/macos-chromium-build.yml` — hosted macOS app build and artifact upload.
