# Kestrel handoff

Work on `main`. Use the [queue](docs/roadmap/NEXT.md), [roadmap](ROADMAP.md#what-remains-on-main) and [runner guide](docs/roadmap/README.md).

## 1.2.5 Preview 1 candidate · 29 December 2026

Candidate `53572f9` reduces tab notifications, skips toolbar discovery for unmatched extension pins and separates ordinary playback polling from tab sleep safety checks. All 85 local Python tests and 16 Node media tests passed. See [release notes in preparation](docs/releases/v1.2.5-chromium-preview.1.md).

Hold publication. The first candidate passed rehearsal, but both orders together showed slower first switches in all four 50-tab pairs and five of six 100-tab pairs. Test mounting the already materialised browser on the first SwiftUI pass. Repeat the full-screen comparison, verify host ownership, then replace the release manifest and repeat DMG checks and rehearsal if this change is retained.

Passed on macOS 26.7.3, Xcode 26.6 and Swift 6.3.3 with 742 XCTest cases, five provider or runtime skips and zero failures plus 11 Swift Testing cases. See [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422265699), [full-screen comparison with 52404656825](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422269235), [power](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422272360), [media](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422276054), [signed extensions](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422279349), [Mac Diagnostics](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422282506) and [upgrade](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422390284). The [verified image](https://github.com/shay2000/Kestrel-chromium/actions/runs/52425246269) is pinned in the manifest. Check read-only preview rehearsal against 1.2.4 and [reversed benchmark](https://github.com/shay2000/Kestrel-chromium/actions/runs/52424063520) before publication. Preserve all existing releases.

## Mac Diagnostics for the next release · 28 December 2026

[Debug → Mac Diagnostics…](README.md#mac-diagnostics-in-the-next-release) is available in ordinary windows on main. Choose **Full · 32 min** for one local JSON file. Opening Incognito cancels the recording. The first two packaged attempts exposed deliberate off-record console suppression. Keep it intact. Only the two disposable local documents return typed snapshots through their own titles.

- [macOS build ba512ac](https://github.com/shay2000/Kestrel-chromium/actions/runs/52404656825) passed with 736 XCTest cases, five provider or runtime skips and zero failures, plus 11 Swift Testing cases. First launch shows Debug beside Extensions. The [Apple Silicon development image](https://github.com/shay2000/Kestrel-chromium/actions/runs/52404656825/artifacts/18097415760) still reports 1.2.4. [SHA-256 and disk verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/52407788623) passed. The DMG SHA-256 is `f988bb4792ecac9ccf2d2d14ca7dafc86a603826b30be51a203f25739e22e248`. Subsequent changes cover the test driver, workflow and documentation. No tag or release was published.
- [Mac Diagnostics](https://github.com/shay2000/Kestrel-chromium/actions/runs/52405455874) passed on macOS 26.7.3, Xcode 26.6 and Swift 6.3.3. Reviewed all [seven window captures and the summary](https://github.com/shay2000/Kestrel-chromium/actions/runs/52405455874/artifacts/18095659897). Quick and Full each recorded two local pages and six switches. Stop captured an ordinary tab creation in a separate file. Cancel and Incognito produced no delayed write. Full opened over a native full-screen browser and entered the battery phase. Stopping after 27 power samples on AC gave a partial report with no estimate. Both release identifiers and owner-only file permissions matched. All 12 diagnostic Swift tests and 84 local Python tests passed.
- Reduce Motion was on. WebRTC timed out under the runner’s default network privacy settings. Keep the failure visible. A hosted result cannot establish physical display pacing, a real charger transition, battery life or device permission behaviour.
- Next, [collect a physical report](docs/roadmap/NEXT.md) with two unopened restored tabs and six warm switches. Compare each power profile with a separate matched Battery run. Review redacted results locally and keep user files out of the repository.

## Runner verification · 28 December 2026

This sweep tested app revision `0365b47` before Mac Diagnostics. The development build still reports 1.2.4. No tag or release was published.

[macOS build](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196137035) verified CEF 158.0.7, Chromium 158.0.8127.108 and the stable 14800 API after the shutdown fix. XCTest reported 724 cases, five provider or runtime skips and zero failures. All 11 Swift Testing lifecycle tests and 76 local Python tests passed. [DMG verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/52199885875) matched SHA-256 `6357c20cb6026db78e448e137e4bc7ebcc48d6201fd6600ba6ce6acdb069a2cf` and passed hdiutil.

- [Store and reference](https://github.com/shay2000/Kestrel-chromium/actions/runs/52191806267), [Incognito](https://github.com/shay2000/Kestrel-chromium/actions/runs/52191838790), [Clients](https://github.com/shay2000/Kestrel-chromium/actions/runs/52195332901), [Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/52195336425) and [Signed extensions](https://github.com/shay2000/Kestrel-chromium/actions/runs/52195329493) passed on Chromium 158. The main build confirmed a genuine initial pin, unpinned through Chromium, then verified toolbar placement, menu-only popup and restart.
- [Consent replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/52203003560) passed local choices, site exceptions and an unsupported banner. Cookiebot served no public banner and reported implied consent in all four modes, exactly matching clean Chromium. The real opt-in banner remains inconclusive for this run.
- [First launch and settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/52199352762) covered first input, text and date fields. [Shelf and panels](https://github.com/shay2000/Kestrel-chromium/actions/runs/52199355827) passed standard and reduced motion. [Reading](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196876460) passed all 16 cases including print cancellation. [Documents](https://github.com/shay2000/Kestrel-chromium/actions/runs/52202903773) passed simulated Unicode drops, native Save Page and cancellation, separate offline WebKit reopen, PDFKit ranges, zoom, Find and Escape.
- [Site controls](https://github.com/shay2000/Kestrel-chromium/actions/runs/52197309090) verified two profiles, aged history, permissions, certificate rejection, external link cancellation, a real POST warning and a single submission. An explicitly reloaded tab recovered after renderer termination without losing a draft in the other tab. [Eight public sites](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196173601) passed 16 down-and-up checks and both ProseMirror cases.
- [Everyday](https://github.com/shay2000/Kestrel-chromium/actions/runs/52195478269) verified a 16 MiB retry from byte zero, SHA-256, quarantine, the retry shelf and five additional hashes after relaunch. Bookmark undo is revision-bound. Populated same-name folders retain sibling order. Empty folders remain open.
- [Preview upgrade](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196519898) passed all eight launches with restore on and off. The process path distinguished both 1.2.4 bundles. [Packaged recovery](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196171064) and [disposable updater](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196168469) passed.
- [Power](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196176136) and [Media](https://github.com/shay2000/Kestrel-chromium/actions/runs/52197358823) passed. See [cadence, CPU and tab timings](OPTIMISATION_LOG.md#chromium-158-power-and-tab-checks--28-december-2026).

**Next checks** — Follow the [runner map](docs/roadmap/RUNNERS.md). Preserve the fresh GET fallback while investigating cross-restart transfer continuation. The hosted default WebRTC test still did not connect using mDNS. Only the isolated direct-candidate replay decoded video. Keep production privacy settings intact. First-request profiling and actual battery duration need a physical Mac. Narrow and laptop checks and the combined agent replay remain paused.

## Hosted release sweep · 27 December 2026

[Runner map](docs/roadmap/RUNNERS.md) covers the open milestones, replay inputs and boundaries. No tag or production release. All 72 Python tests passed.

- CEF 156.0.31 and Chromium 156.0.8078.100 were read from the packaged framework. The upstream 71fcf77 manifest and two version headers matched after two patch applications. [Everyday](https://github.com/shay2000/Kestrel-chromium/actions/runs/52141397252) verified missing-file actions, quarantine metadata and five matching hashes after relaunch. A native test then required preserving direct retry metadata for identical interrupted transfers. [Build de10be2](https://github.com/shay2000/Kestrel-chromium/actions/runs/52141937424) passed 719 XCTest cases with five skipped and zero failures plus 11 Swift Testing cases. [DMG checksum and disk verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/52144677958) passed.
- [Store evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/52140946678/artifacts/17990350198) shows a recommended USER_POLICY control, Translate DISABLED under ExtensionInstallBlocklist and ENABLED after removal. [Strict rerun](https://github.com/shay2000/Kestrel-chromium/actions/runs/52144101776) confirmed both states, Store restart and reference checks. Use Chromium Settings because chrome://policy stayed on the fixture. No mandatory MDM claim.
- [Signed](https://github.com/shay2000/Kestrel-chromium/actions/runs/52139813736), [Windows](https://github.com/shay2000/Kestrel-chromium/actions/runs/52140213618) and [Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/52140216389) passed. Private scan checked 1,445 files. Workspace dots passed.
- [Site replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/52139449492) passed cold, warm and paired links, one request per link, profile history, popup blocking, contrast, offline recovery and captions. VP8 was playable. AVC MP4 returned an empty canPlayType. [Revised replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/52145083261) passed composition, UTF-8 POST, redirect and reload with one submission. It decoded ten VP8 frames with track replacement and zero errors. The default WebRTC test gathered two host candidates without connecting. The passing fixture queues early candidates and disables mDNS only for a fresh runner profile. Default discovery, real devices and DRM remain unverified. The run used recent history only.
- Settings → Manage bookmarks now offers HTML and JSON export, folder search and confirmed bulk removal or move with one undo. Imported populated paths are capped at 16 names of 80 Unicode scalars. JSON retains tags. Global URL deduplication remains. Empty folders and same-name sibling identities remain open.

## Runner batch · 27 December 2026

[Client diagnostics](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130090880) exposed a nil NSApp before startup. Focus queries now return no active owner if AppKit is absent. The [isolated regression, 58 selected tests and client acceptance](https://github.com/shay2000/Kestrel-chromium/actions/runs/52134456566) passed at `a6d40bf`. [Fresh build](https://github.com/shay2000/Kestrel-chromium/actions/runs/52134459712) passed on the macOS 26 runner with Xcode 26.6, 716 XCTest cases, five skips and zero failures plus 11 Swift Testing cases. [DMG checksum and disk validation](https://github.com/shay2000/Kestrel-chromium/actions/runs/52138195963) passed. All 71 local Python tests passed. Later changes affect tests and documentation. No release published.

[Full-screen scrolling](https://github.com/shay2000/Kestrel-chromium/actions/runs/52134498716) passed on eight sites in both directions and both filtering modes at `f11b557`. Guardian is out of the suite. [Site results and replay](docs/roadmap/133-137.md#c-actions-updates-and-filtering).

The broad sweep below ran before the focus fix, at `33ebda6` and `9be06f8`.

- [Store and Chromium](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130265243) passed all four popups and [16 host observations](docs/roadmap/133-137.md#site-access--27-december-2026). The native dialog rejected a malformed site. Add, edit, cancellation, restart and removal passed. Both [Motion action files](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130093749/artifacts/17985798429) passed.
- [Settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130311525) passed eight upgrade stages. [Paired tab runs](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130340320) verified two page loads per launch. [Timing details](OPTIMISATION_LOG.md#hosted-regression-checks--27-december-2026).
- [Signed extensions](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130026399), [Chromium reference](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130035023) and [consent](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130032126) passed.
- [Everyday](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130061942), [media](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130064657) and [disposable updater](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130088015) passed.
- [Shelf and full-screen UI](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130067159), [Windows](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130069666), [Reading](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130072376), [panels](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130080228) and [organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130075100) passed. [WorkBuddy](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130314538) reached sign-in only.
- [Privacy](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130082954), [packaged recovery](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130085606), [development DMG](https://github.com/shay2000/Kestrel-chromium/actions/runs/52132453239) and [published 1.2.3 → 1.2.4 rehearsal](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130132974) passed. No publishing step ran.
- [Power](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130077688/artifacts/17986062213) confirmed 30 freezes and same-heap resume. At 95 seconds tree CPU measured 4.05% asleep and 9.97% awake with zero and 145 background requests. Battery duration remains unmeasured.

Recommended policy replay is covered above. Keep narrow layouts paused. Vendor sign-in and physical battery testing remain separate.

## Runner checks · 26 December 2026

[Sleep first](https://github.com/shay2000/Kestrel-chromium/actions/runs/52015520249) passed. At 95 seconds the sleeping trial recorded zero background requests and 3.61% process tree CPU against 125 requests and 7.92% awake. Both trial orders confirmed 30 freezes and a same-page resume. Physical battery testing and first-selection tracing remain in the queue.

[Consent-O-Matic](https://github.com/shay2000/Kestrel-chromium/actions/runs/52015722312) passed the popup exception, restoration and unsupported banner checks at `cb98ad9`.

## Unreleased · tab sleep, first selection and site exceptions

[Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/52011872466) at `cc95385` passed on macOS 26.7.3 with Xcode 26.6, 715 XCTest cases, five skips, zero failures and 11 Swift Testing cases. Test DMG artifact 17937528687. All 71 Python tests passed. Subsequent changes are confined to diagnostics and docs. The published preview remains unchanged.

Sleep rechecks the document and last use after each asynchronous step. [Power](https://github.com/shay2000/Kestrel-chromium/actions/runs/52011984745) verified 30 distinct freezes, zero subsequent timer requests and one same-heap wake. [Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/52011830956) passed three fresh launches per build at 100 tabs, plus 50 and 200 tabs, workspace dots and profile checks. [Measurements and caveats](OPTIMISATION_LOG.md#first-selection-and-active-background-pages--26-december-2026).

[Full-screen site checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/52015719577) passed the uBlock Origin Lite popup exception and restoration. Guardian’s public privacy page scrolled 550 px with filtering on and off. The homepage displayed legal terms in both modes and scrolling remains unverified there. See [site results](docs/roadmap/133-137.md#c-actions-updates-and-filtering) for separate request failures and broken images.

## Unreleased · shortcuts and sidebar performance

[Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/51877311690) at `e2244b4` passed on macOS 26.7.3 with Xcode 26.6. 714 XCTest cases, five skips, zero failures and 11 Swift Testing cases. Test DMG artifact 17884574554. All 70 local Python tests passed. Later changes affect runner checks and documentation only.

[Signed migration](https://github.com/shay2000/Kestrel-chromium/actions/runs/51880143147/artifacts/17885422832) changed Command-Shift-K to Command-Shift-J through Chromium. Checked both keys in the address field and editable page before and after restart, including typing, correct popup targeting, update and removal. [Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/51880539751) passed both builds at three tab counts, workspace dots and profile checks. [Timed sleep and scrolling](https://github.com/shay2000/Kestrel-chromium/actions/runs/51879068902) passed. See the [measurements](OPTIMISATION_LOG.md#sidebar-switching-and-timed-sleep--26-december-2026). See the follow-up above.

## Unreleased · first-run bookmark import

The [baseline restart](https://github.com/shay2000/Kestrel-chromium/actions/runs/51853739679) reproduced the switch to Reconnect agents after seeding. At `dda53c1` a fresh profile records its pending import version until dismissal. Older profiles without that marker keep existing upgrade behaviour. The [panels audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/51853828828) passed a full quit and relaunch and opened Browser data. See Kestrel-settings artifact 17874649711.

[Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/51853831552) passed on macOS 26.7.3 with Xcode 26.6, 714 XCTest cases with five skips and zero failures, plus 11 Swift Testing cases. Kestrel-Chromium-macOS-DMG artifact 17876440449 is a test build. All 70 local Python tests passed. The published preview is unchanged.

## 1.2.4 Preview 1

Source `6a972db` passed [Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/51837268023) on macOS 26.7.3 with Xcode 26.6, 712 XCTest cases, five skips, zero failures and 11 Swift Testing passes. Verified [DMG](https://github.com/shay2000/Kestrel-chromium/actions/runs/51839739443) artifact 17869338771. [Published on 25 December](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.4-chromium-preview.1) after [four launches](https://github.com/shay2000/Kestrel-chromium/actions/runs/51839856677) preserved the test bookmark and pin through 1.2.3 → 1.2.4 → 1.2.3 → 1.2.4. The workflow failed to write tag and release metadata. Git and the GitHub API completed those steps. The [publication workflow](https://github.com/shay2000/Kestrel-chromium/actions/runs/51840138213) uploaded and verified the assets.

[Mac follow-up](docs/RELEASE_1_2_3_MAC_USER_FOLLOWUP_2026-12-23.md) merged. The [full settings run](https://github.com/shay2000/Kestrel-chromium/actions/runs/51836080831) at identical app source passed all 16 reading checks including the seven previously blocked by hidden full-screen menus. [First-run controls](https://github.com/shay2000/Kestrel-chromium/actions/runs/51837265071) passed the six pin labels, hidden-sidebar bookmarks, keyboard, native site pin and unpin, and import action. Reviewed the [laptop layouts](https://github.com/shay2000/Kestrel-chromium/actions/runs/51836249779) at 700, 1512 and 1728 points, [everyday interaction and drag](https://github.com/shay2000/Kestrel-chromium/actions/runs/51837270411) and [signed extension checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/51837273147). YouTube and Gmail swapped x positions 393.5 and 455 and returned to their original tiles. Virtual display geometry cannot confirm physical camera clearance.

[Local media](https://github.com/shay2000/Kestrel-chromium/actions/runs/51837680198) passed twice. The [direct YouTube test](https://github.com/shay2000/Kestrel-chromium/actions/runs/51836246641) failed at a sign-in challenge. Repeat on a hosted runner with audit_settings, media_only and check_youtube. Never treat loading the player as proof of playback. The probe requires two seconds and at least 20 frames of the target video.

## 1.2.3 Preview 1

Source `ae4ee55` passed [Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/51335943136) on macOS 26.7.3 and Xcode 26.6 with 711 tests, five skips and zero failures. [Launch, tab and page input](https://github.com/shay2000/Kestrel-chromium/actions/runs/51335947989) and [DMG verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/51339906556) passed. Release manifest pins artifact 17663729216. [Published 23 December 2026](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.3-chromium-preview.1) after [upgrade, rollback and return](https://github.com/shay2000/Kestrel-chromium/actions/runs/51340268859) from 1.0.4. The four screenshots show the test bookmark. The pin and bookmark survived every launch. [Publication](https://github.com/shay2000/Kestrel-chromium/actions/runs/51340806024) downloaded and checked both assets. The public DMG digest matches the [release notes](docs/releases/v1.2.3-chromium-preview.1.md). The older 1.2.2 candidate is superseded.

Fresh-profile user checks on the hosted Mac runner passed for everyday browsing, local-fixture media controls, extension toolbar pin/unpin, and three window sizes. Direct YouTube playback and site-tile add/remove remain unverified; the display did not simulate a physical notch. The full settings workflow failed in its final report step. See the [Mac user follow-up](docs/RELEASE_1_2_3_MAC_USER_FOLLOWUP_2026-12-23.md) for run links and details.

## Local launch investigation

[Before the fix](https://github.com/shay2000/Kestrel-chromium/actions/runs/51323830256), Tab to bookmarks followed by Command-T left YouTube focused and search empty. At `53e2ca4` the dashboard explicitly focuses its native editor even when the search overlay is already visible. [Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/51324771466) passed 711 tests, five skipped, zero failures and native focus checks. Inspected the launch screenshot with one selected New Tab and the search caret. [Development DMG](https://github.com/shay2000/Kestrel-chromium/actions/runs/51324771466/artifacts/17661440616). Included in 1.2.3.

[Ordinary launch replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/51326151761) at `782c6fc` passed without audit flags or preloaded preferences. It checked the initial row, first text, second tab via pointer, last-window close and Command-N, Command-T from bookmarks, typed navigation, page text and date editing. Repeat with `audit_settings=true` and `panels_only=true`. The separate report of missing tabs at local launch remains unconfirmed. If it recurs, capture the launch method, sidebar visibility, restore preference and a redacted screenshot before changing profile state.

Physical evidence at `ed27a85` combines partial runs on a battery-powered MacBook. [120 → 30 → 120 fps](docs/PROMOTION_POWER_2026-12-23.md) verifies page cadence. The manually selected Plugged In profile was tested on battery. A power-source transition and sustained battery life remain unverified.

## Adaptive scrolling

App `5987ca8` passed [Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/51120227136) with 711 tests, five skipped and zero failures, and [signed extension checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/51120233681). At `2bcacda`, [native wheel replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/51120384589), [full-screen panels](https://github.com/shay2000/Kestrel-chromium/actions/runs/51120563648) and [Settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/51120390318) passed. Reviewed the power card and cadence screenshots. See [adaptive scrolling](OPTIMISATION_LOG.md#adaptive-scrolling--22-december-2026) for physical ProMotion checks. The hosted display cannot establish a 120 Hz result.

## Adaptive power modes

App `5c6cfed` passed the [full build](https://github.com/shay2000/Kestrel-chromium/actions/runs/51109538986) with 710 tests, five skips and zero failures, plus [media](https://github.com/shay2000/Kestrel-chromium/actions/runs/51109553360), [signed extensions](https://github.com/shay2000/Kestrel-chromium/actions/runs/51109547406) and [Settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/51109742333). Reviewed the power picker, picture-in-picture and pinned and unpinned artwork. [Power replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/51113696871) passed at `ec53f1a` including Ultra restart, native full screen, automatic sleep, form protection, wake and AC recovery. Keep manual sleep before full screen to avoid a hidden menu.

[Measurements](OPTIMISATION_LOG.md#adaptive-power-modes--22-december-2026) show 30 fps and about 40% lower CPU in Ultra on a local animation. Battery retained 60 fps with inconsistent CPU changes. Next test longer idle and Assistant workloads and actual battery transitions.

## Power measurements

[Power checks and battery replay](OPTIMISATION_LOG.md#power-and-battery-checks--21-december-2026) passed on [the warmed run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50923901056) at `98afc1a` for hosted measurements. VirtualMac2,1 has no battery and returned no usable energy readings. Keep watts and hours unreported until a physical unplugged Mac trial.

Next compare sleep with a time-matched untreated control and profile continuous scrolling. Media and desktop checks passed. The public site workflow failed Guardian scrolling behind a legal prompt in both modes. No consent was given. Local tests passed 70 Python and 14 video checks.

## Optimisation and UI checks

Earlier build `1db8feb` passed [Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50838070773), [full build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50838075361) with 708 tests, five skipped and zero failures, and [signed extension replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/50838097306/artifacts/17455571395). Inspected live A → B → A, full screen and unpinned.

[Performance and UI evidence](OPTIMISATION_LOG.md#sidebar-performance-and-ui--21-december-2026) covers two updated builds and a fresh baseline. At 200 tabs the median of six warm switches went from 849 ms to 542 and 624 ms. At 100 tabs results were mixed. Compare on the same Mac next. Right-clicking a tab no longer leaves a hover preview behind its menu. Settings passed in a separate run. Keep narrow and laptop checks paused.

## Live action artwork

[Signed Migration 50810583137](https://github.com/shay2000/Kestrel-chromium/actions/runs/50810583137) passed at `842983c` on macOS 26.7.3 with Xcode 26.6. [Screenshots and events](https://github.com/shay2000/Kestrel-chromium/actions/runs/50810583137/artifacts/17443480473) show a blue icon with red A, orange with green B, then blue with red A. Full screen and re-pinning also showed A. All five captures passed the pixel checks and measured a 4-point gap left of Assistant. Clicking the pinned action reached B. After unpinning, the Extensions menu reached A before and after restart. The native accessibility value remains empty for this fixture.

[Full Mac build 50810589178](https://github.com/shay2000/Kestrel-chromium/actions/runs/50810589178) passed on the same revision with 708 Swift tests, five skipped and zero failures. The [Google Translate cold-start capture](https://github.com/shay2000/Kestrel-chromium/actions/runs/50810589178/artifacts/17443237269) shows the native icon immediately left of Assistant. The signed fixture provides the dynamic badge proof.

For a replay, use a standard window for menu clicks and native full screen for the placement check. See [implementation and fallback](docs/roadmap/133-137.md#c-actions-updates-and-filtering).

## Preview preparation

The 1.2.2 candidate at `c17424a` was rehearsed but never tagged. For the next release, update the previous version, download name and SHA-256 in `scripts/preview_preflight.py` to the published 1.2.4 image. Preserve the current 1.2.3 → 1.2.4 rehearsal until the next candidate is selected.

[Disposable Sparkle](https://github.com/shay2000/Kestrel-chromium/actions/runs/50694545749) passed. Recovery 50694542331 failed before launch because an old baseline inherited the current media patch. [Isolated worktree replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/50694653554) passed interruption, tampered payload, staging interruption, upgrade, no update, manual rollback and return. The Sparkle feed uses synthetic versions.

[Settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50695032145/artifacts/17393787788) passed with light and dark captures. [Windows](https://github.com/shay2000/Kestrel-chromium/actions/runs/50695073096/artifacts/17394710203) passed transfer, access revocation, image exceptions and full-screen Incognito at 1920 × 1200. The marker was absent in 1,442 scanned files. [Signed](docs/roadmap/133-137.md#c-actions-updates-and-filtering) passed update and removal but revealed missing visible badges, now disclosed in the notes. [Site controls](https://github.com/shay2000/Kestrel-chromium/actions/runs/50695029312) passed permission reset after restart, cancellation, site deletion, last-15-minute history deletion with an older control, and all-time clearing with the other profile intact. Local checks passed 64 Python and 14 video tests.

## Performance, websites and extensions

[Signed Migration](https://github.com/shay2000/Kestrel-chromium/actions/runs/50680567378) at `52b309c` passed update, cancellation, disable and uninstall. [Version inventory and screenshots](https://github.com/shay2000/Kestrel-chromium/actions/runs/50680567378/artifacts/17387589951) show v1 and v2 until restart, v2 alone after restart and no package, injection, shortcut callback or menu action after removal. This covers managed files for new signed updates. No historical folder sweep or Chromium storage purge was performed.

[Full-screen websites](docs/roadmap/133-137.md#136--sites-input-and-accessibility) passed scrolling on all five sites, single-press Back on three, ProseMirror insertion and Undo, and remote WebM playback with filtering enabled and disabled.

[Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50680662168) at `f7c2793` passed group dragging, workspace dots and full-screen tab switching. The [repeat](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681703003) passed. At 200 tabs warm medians of 628 and 1085 ms varied against 1098 ms in [the baseline](OPTIMISATION_LOG.md#restored-tab-switching--20-december-2026). No consistent speedup established. The extra sidebar stack was reverted. Build 50681700144 includes selective frame observation and extension cleanup.

## Workspace dots

[Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50650966560) at `d62ee32` passed with app code from `1b1dbb4`. [Screenshots](https://github.com/shay2000/Kestrel-chromium/actions/runs/50650966560/artifacts/17375623894) and logs confirm both dot clicks, drag, horizontal scroll, stopping at the first workspace and keyboard switching. Home and Projects expose distinct 18 × 26 point accessibility targets. Keep each context menu on its own dot. A shared context menu previously made Home’s click target span the row.

The same run passed profile separation and 50, 100 and 200 tabs at 1920 × 1200. These gestures were generated on the runner. Physical trackpad feel and inertia still need hands-on review. Run `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f organisation_only=true` to repeat.

## Everyday browser checkpoint · 20 December 2026

Use the [compatibility table](docs/roadmap/133-137.md#compatibility-evidence--20-december-2026) and [diagnostic commands](docs/roadmap/README.md). Keep the packaged private-window agent replay deferred and narrow and laptop runs paused.

| Check | Current evidence and next step |
|---|---|
| Extensions | Store, Blocking and Consent passed. [Signed 50617219725](https://github.com/shay2000/Kestrel-chromium/actions/runs/50617219725) passed both shortcut paths, worker persistence and same-URL windows. API badge readback alone cannot establish toolbar rendering. |
| Actions | [Motion](https://github.com/shay2000/Kestrel-chromium/actions/runs/50617318388) passed real pages, import, preview and recovery. [Store evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/50617318388/artifacts/17363336906) confirms Translate opened its own options page after the native click. |
| Files | [Everyday](https://github.com/shay2000/Kestrel-chromium/actions/runs/50655729407) at `8ef11e2` passed five SHA-256 checks after relaunch, including both same-name downloads and a changed ETag and payload after interruption. [Picker screenshots](https://github.com/shay2000/Kestrel-chromium/actions/runs/50655729407/artifacts/17378302776) and receiver logs cover cancellation, one Unicode file and a pair. HTTP 200 from byte zero was a retry. [Reading](https://github.com/shay2000/Kestrel-chromium/actions/runs/50617857636/artifacts/17363454029) repeated the downloads and passed all 16 reading checks, including PDF, printing and private isolation at 1920 × 1200. The private marker was absent in 1,300 scanned files. |
| Navigation | [Full-screen journal](https://github.com/shay2000/Kestrel-chromium/actions/runs/50617822741/artifacts/17363162705) passed mixed-script paste, undo, redirect, Back, Forward, a single POST and scrolling to the end. Chromium 154.0.8037.57 passed `python3 scripts/check-everyday-chromium.py`. Live IME input remains open. |
| Media | [Media](https://github.com/shay2000/Kestrel-chromium/actions/runs/50617674261/artifacts/17362529918) passed captions, seeking, fullscreen and manual and automatic PiP. The five-second local VP8 clip has 120 frames. Regenerate with `sh scripts/fixtures/make-video.sh`. |
| Identity | [Signed Migration](https://github.com/shay2000/Kestrel-chromium/actions/runs/50655567782) at `b2ac518` passed five retired targets, window undo, both split panes, preview promotion and profile isolation. [Screenshots and events](https://github.com/shay2000/Kestrel-chromium/actions/runs/50655567782/artifacts/17378323291) show no injection in Incognito or the second ordinary profile. Personal retained its popup and settings. The worker UUID changed after 45 seconds idle on the same target. |
| Signed updates | [Migration](https://github.com/shay2000/Kestrel-chromium/actions/runs/50658022500) at `5017076` passed. [Review and events](https://github.com/shay2000/Kestrel-chromium/actions/runs/50658022500/artifacts/17379014086) show cancellation retained v1 without localhost. Approval activated v2 with localhost. Both retained the ID and setting. |

## Desktop UI checkpoint · 20 December 2026

The [combined Mac run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50612101042) at `5dd73b2` passed with app code from `cedfa3d`. Ordinary and private full screen reached 1920 × 1200. The private marker was absent in 1,293 files. Address drafts, both motion modes, split resizing and C2.5 passed. [Screenshots and logs](https://github.com/shay2000/Kestrel-chromium/actions/runs/50612101042/artifacts/17360522814) · [Detailed results](docs/roadmap/124.md#desktop-runner-verification--20-december-2026).

Shift-Tab now handles the native back-tab character. The paperclip uses an AppKit button with the original file picker and tab-reading callbacks. The test opens and cancels both keyboard and pointer menus without selecting content. Middle removal, tail removal and a single suggestion click passed.

To repeat, push the checkpoint and run `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f shelf_only=true`. Inspect `Kestrel-settings`, `result.json` and the workflow log. Expect `shelf_suggestion_passed`, `overlay_reverse_passed`, `overlay_attachment_passed`, four `shelf_removed` events and no errors. Keep narrow and laptop tests paused. Physical display measurements remain open.

## R5 and privacy · 19 December 2026

- [Packaged recovery](https://github.com/shay2000/Kestrel-chromium/actions/runs/50485142123) at `c7ea69e` and [disposable updater](https://github.com/shay2000/Kestrel-chromium/actions/runs/50484334005) at `b486cdc` passed. The generated feed, identity guard and no-update checks passed. Two builds shared one disposable profile across seven launches, including interrupted extraction, manual rollback and return. See [replay criteria](docs/roadmap/NEXT.md#r5-archive-recovery).
- [Timed deletion](https://github.com/shay2000/Kestrel-chromium/actions/runs/50484084703) at `df7a17a` preserved 16-minute-old visits. [Two-profile replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/50485466923) at `b499699` passed both directions of blocking and resetting camera, microphone, location and notifications. Synthetic audio and video requests failed as expected on blocked sites. Keep Chromium in charge of media access. The earlier CefSwift callback intercepted requests before site policy and conflated screen and camera access.
- [Windows](https://github.com/shay2000/Kestrel-chromium/actions/runs/50484929249) at `c7ea69e` passed native full screen and a 1,444-file private marker scan. [Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50485184333) at `edfcefa` and [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50482554365) at `dea49da` passed live extension isolation. [Clients](https://github.com/shay2000/Kestrel-chromium/actions/runs/50482472049) passed at `17904e1`.
- Keep [remaining privacy checks](docs/roadmap/130-132.md#b-site-permissions-and-deletion) open. Device approvals and screen sharing require a physical Mac. Keep signing, notarisation and public distribution separate.

## Incognito · 1.3.2

The [Reading audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50433518717) and [Clients audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50433538104) passed at `ab99219`. The private marker was absent after forced termination (1,234 files checked) and clean close (1,274 files). Windows run 50476112654 passed after retrying missing Images dropdown text on the same screenshot. The [full-screen audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50477121085) passed at `3c90eee` after fixing Control-Command-F with the private address field focused. The runner verified native full screen at 1920 × 1200, switched and closed tabs, returned to windowed mode and found no private marker in 1,442 files. All 48 Python tests passed.

## Earlier 1.2.2 build

The [full Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681700144) at `c17424a` passed on macOS 26.7.3 arm64 with Xcode 26.6. The clean ZIP passed the new bundle ID and version checks before upload. [Swift tests](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681700144/artifacts/17389625698) reported 701 passes, five skips and zero failures. Reviewed [launch, navigation, selection and Store captures](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681700144/artifacts/17388584362). At candidate build time 61 Python tests and 14 video tests passed. The preview preparation suite now includes three additional publication checks. [Download the app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681700144/artifacts/17389636169).

The [development DMG](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681700144/artifacts/17389815177) passed [independent checksum and disk image verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/50683648332). SHA-256 `b9fb5d3ae3376cd011a72474e71a59471357d1f274612abe1a36ca2136a84f70`.

Use `gh workflow run verify-development-dmg.yml --ref main -f build_run=50681700144` to compare the uploaded DMG with its checksum and verify the disk image without mounting or publishing it. This checks packaging integrity only. Developer ID and notarisation remain open.

The UI-shelf commit `41ff8b0` was built locally as a debug `.app` and visually audited on this Mac; it has **no hosted run**. The full local Swift suite reported 694 tests, seven skips and two baseline-only failures, while 50 Python tests passed. See [local evidence](docs/roadmap/124.md#local-mac-verification--19-december-2026).

The follow-up shelf patch on 20 December 2026 was also built and audited locally only. It passed 13 focused ReadingLayoutTests and the local variant cases recorded in [the 20 December evidence](docs/roadmap/124.md#local-mac-verification--20-december-2026). Escape focus and resize-while-focused remain open; no hosted run was dispatched.

The [focused updater run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50428132029) at `ff59c0f` passed 19 cases including a Sparkle-generated 1.2.2 → 1.3.1 → no update sequence. The disposable app preserved its profile marker through offline relaunch, manual rollback and return. Repeat with `gh workflow run macos-updater.yml --ref main`.

**Distribution** — Keep [archive checks](docs/UPDATE_CONFIGURATION_2026-12-18.md#packaging-checks) before signing and publishing. Sparkle 2.10 installed a signed same-name app with a different ID and accepted an incorrect advertised length. Our metadata checks caught both. The build checks the ID and versions. Compare length against the staging appcast once available.

- The [Reading audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414593267) at `a33a24b` passed recovery and all 16 Reading cases.
- [R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) passed at `6074aa0`. [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) at that SHA has `result.json` `{"errors": [], "passed": true}`, eight four-launch upgrade stages and 178 screenshots at 1920 × 1200.
- R4 DMG at `6074aa0` `Kestrel-Chromium-1.2.2-arm64.dmg` SHA256: `1c399305562f36aff98ad0efbdaa8b24590f4c5bbf492050d8fc84544c8d3214`. The package is ad-hoc signed; Developer ID, notarisation, Gatekeeper and signed updates remain unverified.
- R1 session identity, R2 mixed-session recovery and the R5 Store extension matrix have separate passing evidence in the [execution queue](docs/roadmap/NEXT.md). The [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) verified the built app’s Sparkle values and added an offline consistency test; the appcast feed is still unreachable. Seven synthetic bookmark sync tests passed and bookmarks stay local. See [sync limits and recovery assumptions](docs/FOLLOW_UP_RESEARCH.md#synthetic-checks-in-the-test-target).
- Opening or focusing a private window ends per-page and automatic agent access. The packaged private-window check and the suspended loopback read passed separately. A combined live check and signed-in WorkBuddy desktop acceptance remain open.

## Release and testing limits

- Physical ProMotion cadence, power modes, sleep and crowded-rail profiling passed at `575a356` on the developer's MacBook Pro on battery ([report](docs/PROMOTION_POWER_2026-12-23.md) and [JSON evidence](docs/evidence/2026-12-23-physical-mac)); 120 Hz → 30 Hz Ultra → 120 Hz Automatic, 31-tab sleep, six workload stages and 50/100/200-tab warm switches. Sustained 30-minute battery drain per profile and repeatable trackpad-gesture comparisons remain open. Small-window and laptop checks are paused. Password management, credential autofill and passkey changes remain deferred.
- The release feed returns 404. All nine releases are previews without an appcast.
- The checked-in preview manifest records the published 1.2.4 Preview 1. Publishing requires explicitly authorised manual dispatch from main. Use the read-only rehearsal for checks.

## Evidence

[R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) · [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) · [R5 Kilo work log](docs/R5_KILO_WORK_LOG_2026-12-18.md) · [December verification](docs/VERIFICATION_2026-12-15_TO_18.md) · [Physical ProMotion and power](docs/PROMOTION_POWER_2026-12-23.md) · [Performance measurements](OPTIMISATION_LOG.md) · [Changelog](CHANGELOG.md) · [Earlier development records](archive/development/README.md)
