# Kestrel Chromium

**[1.2.5 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.5-chromium-preview.1)** · [Remaining browser work](ROADMAP.md#what-remains-on-main) · [Next task](docs/roadmap/NEXT.md) · [Current status](HANDOFF.md) · [Changelog](CHANGELOG.md) · [Performance](OPTIMISATION_LOG.md)

[Download for Apple Silicon](https://github.com/shay2000/Kestrel-chromium/releases/download/v1.2.5-chromium-preview.1/Kestrel-Chromium-1.2.5-arm64.dmg) · [SHA-256 checksum](https://github.com/shay2000/Kestrel-chromium/releases/download/v1.2.5-chromium-preview.1/Kestrel-Chromium-1.2.5-arm64.dmg.sha256) · [Release notes](docs/releases/v1.2.5-chromium-preview.1.md)

Requires macOS 14 or later. This preview is ad-hoc signed and has no Apple notarisation. Gatekeeper may block it. Updates are manual.

**Workspaces** — Click a dot above Chats, drag across the dots, or swipe horizontally over the tab sidebar. The larger colored dot marks your current workspace. Hover over a dot to see its name. Right-click the dots or choose Tabs → Workspaces to create, edit or switch workspaces.

**Power** — Choose **Tabs → Power Mode** or **Settings → General → Power**. Automatic follows the power source and switches to Ultra Low Power when macOS Low Power Mode is on while running on battery. A manual choice stays in effect across restarts until you select Automatic again.

| Mode | Assistant and background work | Motion and inactive tabs |
| --- | --- | --- |
| Plugged In | Live Assistant feedback, AI chat titles and frequent media and extension checks | Adaptive scrolling and panels, no automatic tab sleep |
| Battery | Fewer idle checks, reduced animation and chat titles from your prompt | Adaptive scrolling and panels, eligible tabs sleep after 10 minutes |
| Ultra Low Power | Longer idle intervals, static Assistant feedback and local address suggestions only | Targets 30 fps for Chromium pages and sidebar motion, eligible tabs sleep after 2 minutes |

On displays above 60 Hz, brisk scrolling requests the display’s peak rate. Battery waits for faster movement and releases the request sooner. macOS and Chromium determine the delivered cadence. Active Assistant requests continue in every mode. The frame limit applies inside Kestrel and leaves the Mac’s display settings alone. Under **Inactive tabs**, a fixed timer or **Never** overrides the mode. Choose **Follow power mode** to use the defaults above.

**Settings → Privacy** — Review camera, microphone, location and notifications for the current profile. Use Manage site data to clear one site or Delete browsing data to choose a time range and data types. Clearing cookies can sign you out. macOS controls device access separately.

**Incognito** — Press Shift-Command-N or choose File → New Private Window. The dark window has Kestrel’s tab sidebar and an Incognito button in place of Assistant. Command-T opens a private tab, Command-L focuses the address, Control-Tab switches tabs and Command-W closes the selected tab. Control-Command-F toggles native full screen. Close the last tab or the entire window to end its session.

Tabs in one private window share temporary cookies and site storage. Other private windows and ordinary profiles stay separate. Private pages stay out of Kestrel history, suggestions, recently closed tabs, workspace saves and session restore. Downloads and pop-ups are disabled. Opening or focusing a private window revokes agent page access.

Incognito does not hide requests from sites, search providers or network operators. Anything you copy or submit can outlive the session. macOS, input tools and other software may keep their own records. See [what the Mac tests cover](docs/roadmap/130-132.md#incognito-checks).

Kestrel Chromium is the Chromium-engine build of the Kestrel macOS browser. It embeds the Chrome-style Chromium runtime through [CEF](https://bitbucket.org/chromiumembedded/cef/) and [CefSwift](https://github.com/Rajaniraiyn/CefSwift); web pages are rendered by Chromium, not `WKWebView`.

The app carries over Kestrel's SwiftUI browser, tabs and split view, assistant and provider integrations, bounded page operator, local profile fill, MCP server, bookmarks, settings, updater, and optional Codex host. Chromium backs each tab and the extension manager. The built-in `chrome://extensions` page uses Chromium's own runtime. Kestrel Settings stages Manifest V3 extension folders, ZIP archives, and signature-verified CRX3 packages for permission review; approved extensions load when Kestrel starts. Compatibility varies by extension and has not been established for the Chrome Web Store catalogue as a whole.

Open **Extensions → Show Extensions** in the macOS menu bar to pin or unpin an extension. Pinned shortcuts appear immediately left of Assistant when toolbar space allows. Pinned shortcuts show Chromium’s live icon and badge when the selected tab’s native button can be aligned. Otherwise Kestrel uses the manifest icon or a puzzle piece. Unpinning removes the shortcut. You can still open the extension directly from the **Extensions** menu.

Change bindings in **Extensions → Extension Keyboard Shortcuts…**. In the address bar, local extension actions support Command-Shift-letter shortcuts that are free of browser and system conflicts. Web pages use Chromium’s own shortcut handling.

CRX3 imports verify RSA/SHA-256 or ECDSA/P-256 signatures and preserve the signed developer extension ID when Chromium loads the extracted package. Conflicting manifest keys, tampered packages and legacy CRX2 files are rejected. ZIP and folder imports have no verified package signature. This verification does not prove Chrome Web Store provenance or broad API compatibility.

The Chromium build keeps its own browser profile. Cookies and history from a WebKit build are not migrated. Saved chats are imported from the older WebKit sandbox only when the current archive is absent; existing or deliberately empty archives are preserved. Other current settings and Keychain stores retain their values.

On first launch, **Import bookmarks** opens the browser data controls. YouTube, Gmail, Google Drive, X, Reddit and OneDrive start as sidebar tiles. New Tab hides their matching starter bookmarks while the tiles are visible. Hide the sidebar or unpin a site to see its bookmark. Choose **Tabs → Pin Tab** or **Unpin Tab** for the current site. Existing saved bookmarks and pins are preserved.

## Mac Diagnostics

Close all Incognito windows and choose **Debug → Mac Diagnostics…**. For one report covering all stages, select **Full · 32 min** and click **Run**. Start plugged in with **Tabs → Power Mode → Automatic** and macOS Low Power Mode off. Leave two restored tabs unopened since launch.

1. Keep the diagnostics window visible for the first 25 seconds. Kestrel tests two temporary local pages, switching, display timing, panel motion, video format support and a local WebRTC data channel.
2. Follow the prompts to unplug, turn Low Power Mode on and off, reconnect, then unplug again. Open the two restored tabs, switch between loaded tabs six times and toggle both sidebars. Kestrel leaves your power settings and tabs under your control.
3. Browse on battery for 30 minutes. Keep the Mac awake with steady brightness. Restore any settings you changed afterwards. The estimate covers the whole Mac and needs at least 15 minutes of valid readings and 2% discharge.

**Quick** runs just the 25-second checks. **Live** allows two minutes for interactions. **Battery** runs for 30 minutes and starts unplugged. **Stop** saves a partial report. **Cancel**, closing the window during a run or opening Incognito discards the recording.

Use **Show in Finder** to locate `Kestrel-Diagnostics-<UUID>.json` in Downloads, or **Save As…** to choose a location. Review it before sharing. It contains build and system details, timings, power readings and main-process resource use. It excludes page text, addresses, screenshots and account details. Kestrel never uploads the report.

## Public preview history

[1.2.4 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.4-chromium-preview.1) · [Release notes](docs/releases/v1.2.4-chromium-preview.1.md)

[Download the older 1.0.4 public preview](https://github.com/shay2000/Kestrel-chromium/releases/download/v1.0.4-chromium-preview.1/Kestrel-Chromium-1.0.4-arm64.dmg) · [SHA-256 checksum](https://github.com/shay2000/Kestrel-chromium/releases/download/v1.0.4-chromium-preview.1/Kestrel-Chromium-1.0.4-arm64.dmg.sha256) · [Release notes](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.4-chromium-preview.1)

In **1.0.4 Preview 1**, open Settings → Connections to set up a local MCP client. For a floating webpage, press ⌘T, type a URL or search and choose **Preview**. Escape closes the preview. **Open in Tab** or ⌘Return keeps the page and your form entries.

## Connect an agent

Opening or focusing a private window ends agent page access, including automatic access. Grant access again in Settings → Connections after returning to Personal. Bookmarks remain local. The [encrypted sync simulation](docs/FOLLOW_UP_RESEARCH.md#synthetic-checks-in-the-test-target) uses disposable test data only.

[Setup guide for WorkBuddy, Codex, Kilo, Claude and other MCP clients](docs/CONNECT_AGENTS.md). The 1.0.4 preview includes the client picker and the Claude Desktop bridge. See the [release roadmap](ROADMAP.md) for upcoming work.

## Earlier port history

The review branch also contains [desktop parity fixes](docs/DESKTOP_PARITY_FIXES_2026-11-06.md) for split-page ownership, reentrant native creation, Command-arrow shortcuts, native address focus and clean Command-Q, plus saved-chat upgrade migration. Native testing passes 590 tests (five skips), the actual migration, both engines' menu/advanced workflows and direct split-document checks. Fully framed narrow captures were inspected against shipped WebKit 1.0.0. [Full Mac acceptance 42242594639](https://github.com/shay2000/Kestrel-chromium/actions/runs/42242594639) passes at `0ab4e61dd99b0d4a557f0b71bde646375cd3001f`, including native Store/actions, fresh popup-open quit and clean app/DMG/signatures. [Review DMG/checksum](https://github.com/shay2000/Kestrel-chromium/actions/runs/42242594639/artifacts/13518745146) (expires 6 December; retains version 1.0.2). These changes are separate from the published 1.0.2 DMG below.

[Native Mac run 42085793532](https://github.com/shay2000/Kestrel-chromium/actions/runs/42085793532), source `757a17f779ea6dfe01527500c1189e4cebaedc09`, passed all 17 real focus/toolbar/network assertions, native overlay/window-order checks, seven CRX cases, 11 CEF lifecycle/ownership cases, browser/MV3/selection smoke, cancellable/rapid/last-page closure, Store installs/options/restart, genuine extension action/setup/restart/popup-quit acceptance, WebKit comparison and clean DMG/signatures. Screenshots were inspected. [Publication 42087963304](https://github.com/shay2000/Kestrel-chromium/actions/runs/42087963304) verifies and promotes those bytes without rebuilding.

Google Translate's actual popup reported the selected Kestrel URL before and after restart; menu and sidebar actions and both visible placement-toggle states passed. Dark Reader modifies example.com before and after relaunch. Window censuses reject escaped standalone Chromium toolbars while recording the native toolbar embedded beneath Kestrel's own header. [Implementation and evidence](docs/EXTENSION_ACTIONS_2026-11-05.md).

**20 December 2026** — The [Mac regression suite](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681700144) passed 701 tests with five skips. [Hosted browser checks](docs/roadmap/133-137.md#b-preserve-tab-identity) verified signed updates, uninstall, profile isolation and worker restart. [Full-screen website checks](docs/roadmap/133-137.md#136--sites-input-and-accessibility) include mixed-script typing and Undo in ProseMirror and remote WebM playback.

**Review audit on 11 December 2026** — The native Mac workflow passed 591 SwiftPM tests (five skips), browser lifecycle/focus checks, Chrome Web Store installs, extension actions after restart, and the WebKit menu/advanced-flow comparison. The follow-up [full menu and layout audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114) opened/clicked all 8 Kestrel and 22 Ardia enabled submenu surfaces, activated 46 and 91 eligible enabled menu actions with zero failures, and checked all seven Settings categories. At three window sizes, enabled controls stayed on-screen and in-bounds; menu row heights were consistently 24 points apart from one taller Help row per app. A same-runner benchmark compared Kestrel with Ardia 0.2.50; the current build improved on its Kestrel baseline but Ardia remained faster on local navigation and lighter at idle. A visible Settings flow passed for one synthetic Manifest V3 ZIP, including permission approval and restart activation. See the [full user-flow and Ardia audit](docs/USER_FLOW_AND_ARDIA_AUDIT_2026-12-11.md) and [menu, screenshots and accessibility artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114/artifacts/16532956708).

Compatibility remains bounded to tested extensions and API paths. Initial GET routing does not preserve provisional native tab IDs or virtualise every tabs/windows API. Catalogue-wide compatibility, third-party CRX3 packages and vendor-specific native integrations remain unverified.

Physical phone/QR passkey sign-in remains unverified. The [1.0.1 QR audit](docs/EXTENSION_MENU_QR_AUDIT_2026-11-05.md) produced no FIDO QR because the runner's virtual Bluetooth controller could not power on. Apple's iCloud Passwords helper requires an accepted signed browser identity; Kestrel is absent from Apple's current list. [Free passkey options](docs/FREE_PASSKEY_OPTIONS_2026-10-31.md) · [Apple extension research](docs/APPLE_PASSWORDS_EXTENSION_2026-10-31.md).

One material difference remains in page automation: CefSwift exposes JavaScript execution in the page's main world. Kestrel's CEF operator keeps its fixed scripts, bounded data, action allow-list, approvals, and revalidation, but does not retain WebKit's isolated JavaScript world. Do not treat that as equivalent isolation or use model-supplied JavaScript/selectors.

See the [verification report](docs/VERIFICATION_2026-12-15_TO_18.md) for recent checks, the [extension guide](docs/EXTENSIONS_1_1_1.md) for install tests and the [roadmap](ROADMAP.md#what-remains-on-main) for release gates.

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
