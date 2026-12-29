# Kestrel for macOS · release roadmap

The starting point is [1.0.4 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.4-chromium-preview.1). Work through each version in order. An unchecked box means at least one required check remains open. Keep fixes for a failed check in the same version.

## What remains on main

[1.2.5 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.5-chromium-preview.1) shipped on 29 December 2026 from `3587afa`. The [release handoff](HANDOFF.md#125-preview-1) records upgrade, rollback, signature and checksum checks. See the [next tasks](docs/roadmap/NEXT.md) and [measurements](OPTIMISATION_LOG.md). Password management, credential autofill and passkey changes stay deferred.

### Implementation instructions

Start with the [setup, command list and completion checklist](docs/roadmap/README.md). Each guide names the files to inspect, the first failing test to write, expected behaviour, failure cases and evidence needed for review. The detailed steps are proposed work. Use the checkboxes on this page for verified progress.

| Milestone | Step-by-step instructions |
|---|---|
| 1.2.4 | [Immediate PiP, panel frame pacing and bookmark overflow](docs/roadmap/124.md) |
| 1.2.5–1.2.6 | [Bookmark portability, encrypted sync and MCP revocation](docs/roadmap/125-126.md) |
| 1.3.0–1.3.2 | [Release rehearsal, signed updates, private tabs and permissions](docs/roadmap/130-132.md) |
| 1.3.3–1.3.7 | [Extension compatibility, files, navigation, real sites, accessibility and organisation](docs/roadmap/133-137.md) |

**Next hosted assignment** — See the [28 December verification](HANDOFF.md#runner-verification--28-december-2026) before repeating checks. Investigate cross-restart transfer continuation and default WebRTC discovery without changing privacy defaults. The packaged private-window agent replay is deferred. Keep narrow and laptop checks paused.

**Physical Mac assignment** — Start with [Mac Diagnostics → Full](README.md#mac-diagnostics) for one local timing and power report. Profile cold and warm tab sidebar transitions using [1.2.4 B](docs/roadmap/124.md). The [hosted timing comparison](OPTIMISATION_LOG.md#124-b--hosted-sidebar-timings--18-december-2026) covers ten warm cycles per panel and two rejected layout experiments.

### Known gaps and release checks

- [x] **1.2.4 · Immediate picture-in-picture.** Passed three repeats at `f50012b` in [Media diagnostics](https://github.com/shay2000/Kestrel-chromium/actions/runs/49796268020): cold cases switch on the first `playing` event per preference pair, fast return and caption checks pass, and settled controls cover paused, fullscreen, manual PiP and splits. See [test evidence](docs/VERIFICATION_2026-12-15_TO_18.md#124-development--16-december-2026).
- [ ] **1.2.4 · Frame pacing.** The [60 Hz recording](https://github.com/shay2000/Kestrel-chromium/actions/runs/49674295299/artifacts/16944110877) showed a 163 ms gap opening Assistant. Repeat the same shortcuts with capture on and off. Compare `PanelMotion.swift` callbacks with native resize time and visible positions from `scripts/measure-macos-motion.py`. Check both directions, mid-slide reversal, drag reorder, Settings and menu opening on physical 60 Hz and ProMotion displays. Report median, 95th percentile and worst intervals, capture rate and missed refreshes. Require immediate Reduce Motion transitions and verify typing after Command-E. A simulated refresh rate cannot close this item. The [local 60 Hz paired baseline](docs/VERIFICATION_2026-12-15_TO_18.md#124-b-frame-pacing--17-december-2026) at `c5d7852` covers capture-on and capture-off runs on this Mac; ProMotion, tab-sidebar main-thread profiling and ten cold open/close samples remain.
- [ ] **1.2.4 · Narrow layouts.** The shelf now measures natural width, shows a trailing More menu, reveals focused chips and was [verified locally on this Mac](docs/roadmap/124.md#local-mac-verification--19-december-2026) with six defaults and 100 synthetic bookmarks. The [20 December pass](docs/roadmap/124.md#local-mac-verification--20-december-2026) added long titles, larger text, duplicate titles, missing favicon, RTL, query hiding and removal focus. Escape focus and resize-while-focused [passed on desktop](https://github.com/shay2000/Kestrel-chromium/actions/runs/50572733115). The original 780 × 620 OneDrive overrun was not re-run because narrow/laptop checks are paused by user direction. Repeat at 900 × 647, 944 × 647 and [laptop sizes](docs/MACBOOK_LAYOUT.md) only if that pause is lifted. At those sizes recheck split corners in light mode and hit targets in dark mode.
- [ ] **1.2.5 · Portable bookmarks and optional sync.** Local round-trip, bounds, undo and invalid-input coverage passed at `d6874ce` in [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/49803729199), [Migration](https://github.com/shay2000/Kestrel-chromium/actions/runs/49805915793) and [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/49821917229). See [test evidence](docs/VERIFICATION_2026-12-15_TO_18.md#125-and-126-development--16-december-2026). The [three-store simulation](docs/FOLLOW_UP_RESEARCH.md#synthetic-checks-in-the-test-target) passed the [Clients run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50258332291) for offline conflicts, restart, recovery, revocation and rotation. Keep uploads disabled. Account ownership, key custody, durable recovery, retention, independent review and the physical three-device exercise remain open.
- [ ] **1.2.6 · Agent access.** CLI discovery and revoked connections passed. The [local MCP check](docs/VERIFICATION_2026-12-15_TO_18.md#124-b-mcp-client-linking--17-december-2026) at `5e7407a` linked the real CodeBuddy, WorkBuddy bundled CLI and Kilo CLIs in temporary homes, verified per-client grants, blanket auto-approval across page changes, Pause, Resume, Take over, activity privacy and the private-window denial fix. The [packaged app](https://github.com/shay2000/Kestrel-chromium/actions/runs/50258326979) ended automatic access after a private window round trip. The [loopback test](https://github.com/shay2000/Kestrel-chromium/actions/runs/50258332291) denied suspended reads and invalidated pending approval checks under simulated private focus. Combine the private switch with a suspended read and a real pending proposal in one packaged run. Verify signed-in WorkBuddy separately from CodeBuddy CLI.
- [ ] **1.3.0 · Release readiness.** Recovery and upgrade evidence passed at `6074aa0` in the [R4 rehearsal report](docs/RELEASE_REHEARSAL_2026-12-18.md): [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667), [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313), R1/R2 mixed recovery, eight upgrade stages, 178 realistic screenshots and a verified DMG checksum. The 1.2.5 build reported 742 XCTest cases with five skips and zero failures, plus 11 Swift Testing passes. Keep this box open until Developer ID signing, notarisation, Gatekeeper launch, a successful signed update and the remaining menu/accessibility matrix are verified on the candidate. Do not conflate ad-hoc review signing with production readiness.

### Everyday browser coverage

These are proposed milestones. **Missing** means the current app lacks the stated capability. **Partial** identifies a narrower working path. **Verify** means Chromium may already supply the behaviour and a packaged Mac test should come before implementation. Treat any demonstrated data loss, isolation failure or security update failure as a release blocker regardless of the milestone.

| Target | Coverage today | What to do and how to verify it |
|---|---|---|
| 1.3.1 · Updates | Partial. [Six installer cases](docs/UPDATE_CONFIGURATION_2026-12-18.md#disposable-archive-rehearsal--19-december-2026) cover signed ZIP replacement, invalid signatures, identity, interruption, offline rollback and profile markers. Check ID and length explicitly because Sparkle accepted a same-name mismatch and incorrect length. The release feed returns 404. | [Generated 1.2.2 → 1.3.1 → no update](docs/UPDATE_CONFIGURATION_2026-12-18.md#generated-feed-ordering) passed on a test host. [Packaged update and manual rollback](docs/roadmap/NEXT.md#r5-archive-recovery) passed across distinct builds. Follow the [engine review cadence](docs/roadmap/RUNNERS.md) and port the CefSwift patches to the next stable engine. |
| 1.3.2 · Privacy and permissions | Partial. [Dark Incognito tabs](docs/roadmap/130-132.md#incognito-checks) share memory-only storage within one window. Recovery, private agent revocation, live extension isolation, [permission resets and timed deletion](docs/roadmap/130-132.md#b-site-permissions-and-deletion) passed on macOS. | Check modal sheet shortcuts, concurrent agent requests, real macOS device approvals and screen sharing. |
| 1.3.3 · Extension compatibility | Partial. [Four Store popups, restart, blocking and consent](docs/roadmap/133-137.md#compatibility-evidence--20-december-2026) passed. Signed MV3 passed editable and address shortcuts, worker persistence and same-URL window targeting. | [Signed split, preview, window transfer, closure and private isolation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50646936301) passed. [Two ordinary profiles, window undo and idle worker restart](https://github.com/shay2000/Kestrel-chromium/actions/runs/50655567782) passed. [Signed update approval and cancellation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50658022500) passed. [Signed uninstall](https://github.com/shay2000/Kestrel-chromium/actions/runs/50680567378) passed. [Live toolbar badges and icons](docs/roadmap/133-137.md#c-actions-updates-and-filtering) passed on the signed fixture. [Custom shortcuts](https://github.com/shay2000/Kestrel-chromium/actions/runs/51880143147) passed live and across restart. [Matching Chromium and Dark Reader host permissions](docs/roadmap/133-137.md#site-access--27-december-2026) passed. The site access dropdown and foreground reload matched Chromium. The specific-site dialog also passed add, cancel, edit, restart and removal. Check vendor companions and managed policies. [Site exceptions and opt-out](docs/roadmap/133-137.md#c-actions-updates-and-filtering) passed through settings and local popup controls. An unsupported banner stayed untouched. [Eight public pages](docs/roadmap/133-137.md#c-actions-updates-and-filtering) passed forward and reverse scrolling in both modes. Report page breakage and requests separately. |
| 1.3.4 · Downloads and files | Partial. [Five files](https://github.com/shay2000/Kestrel-chromium/actions/runs/50655729407) matched after restart, including duplicate names, unknown length and changed content. Single and paired Unicode picker uploads and cancellation passed. Pause, resume, cancel, drag and Reveal passed. The interrupted request restarted at byte zero. | [16 MiB recovery](https://github.com/shay2000/Kestrel-chromium/actions/runs/52195478269) passed hash and quarantine after a fresh GET. True cross-restart continuation remains open. [Quarantine and moved-file checks passed](https://github.com/shay2000/Kestrel-chromium/actions/runs/52141397252). [Documents](https://github.com/shay2000/Kestrel-chromium/actions/runs/52202903773) passed simulated drops, Save Page, PDF Find, zoom and print ranges. [Native print cancellation](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196876460) passed. Verify Finder gestures separately. |
| 1.3.5 · Navigation and reliability | Partial. Full-screen redirects, Back and Forward restored a draft and submitted once. Offline retry recovered on the same URL. | [Hosted replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/52195847102) passed cold and warm links, POST cancellation, popup blocking, external app cancellation, offline and certificate errors and renderer recovery. Check Mail, approved external launches, proxy changes and captive portals. Preserve the correct profile and never duplicate a submission. |
| 1.3.6 · Everyday sites and accessibility | Partial. Wikipedia, MDN, mixed-script paste, undo, a long local article, Unicode upload and [local VP8 playback](https://github.com/shay2000/Kestrel-chromium/actions/runs/50617674261) passed. | [Five public sites and ProseMirror typing and Undo](docs/roadmap/133-137.md#136--sites-input-and-accessibility) passed with blocking on and off. Centred scrolling passed all ten visits. Remote WebM playback and pause passed in both modes. Exercise a meeting sandbox and supported streaming. Check device switching, codec support, DRM availability, captions, fullscreen, translation, spellcheck, keyboard focus, IME composition, zoom and high contrast. Record service or licensing limitations separately from app defects. |
| 1.3.7 · Organisation and portability | Partial. Workspaces, pins, transfers and local search exist. | Populated paths, HTML export and bulk changes now exist. Same-name populated folders now retain distinct ordinals. Check empty folders, stable folder IDs, search across profiles and tab-group recovery. Verify no duplicate imports or cross-profile suggestions. [Memory, process wakeups and tab switching](OPTIMISATION_LOG.md#sidebar-performance-and-ui--21-december-2026) measured at 50, 100 and 200 tabs. Compare builds on the same Mac and measure battery on hardware. |

For each row, record the build SHA, fixture or site, OS, expected result, actual result and replay in a dated report under `docs/`. Link it from the handoff. Close only the paths that passed. Keep the older version-by-version evidence below.

## Findings behind the order

- On the [Mac menu and Settings review](docs/SETTINGS_REVIEW_2026-12-12.md), all nine Kestrel submenus opened. Ardia offered 22 including profile moves and browser layout. Its bookmarks bar click check was inconclusive. Keep the Kestrel menu bar compact and put contextual controls where people use them.
- [Ardia](https://github.com/ardia-browser/ardia) documents drag grouping, separate profile logins, tab sleep, recently cleaned tabs, history search, stacked panes, automatic picture-in-picture and migration. [Min](https://github.com/minbrowser/min) illustrates tasks, bookmark tags and reader view. Use the existing Kestrel rail, preview and approval system as the starting point.
- In 1.0.4 ChromiumTabStore saves pins but loses ordinary tabs and its 20-item closed stack on restart. Downloads and history open Chromium pages. Search already offers tabs and bookmarks. Losing work is the most costly gap.
- The [connection guide](docs/CONNECT_AGENTS.md) separates local handshake checks from live client calls. BrowserOS inspired the [activity timeline](docs/MCP_ACTIVITY_AND_MENUS_2026-12-12.md). Broader agent access depends on reliable tab identity, profile isolation and explicit consent.

## Release procedure for every version

1. Bump VERSION once when starting development and keep CHANGELOG.md current. Commit related implementation and regression tests together. Summarise remaining failures in HANDOFF.md and record measurements in OPTIMISATION_LOG.md.
2. Run the Swift suite and the packaged Mac workflow. Check navigation, drafts, search, splits, extension installation and restart. Inspect changed menus and Settings at narrow and wide sizes, in light and dark appearance and with Reduce Motion. Record Mac and Xcode versions, commit, run links, skips and failed cases.
3. Check each box only after its tests pass. A skip covering a requirement leaves it open. Resolve data loss, privacy or crash regressions before advancing. Check upgrade from the previous preview and rollback using a disposable profile.
4. Tag only the exact successful build, verify the checksum, signature and version, and publish release notes when authorised. Preserve old assets. Begin the next version only after the current requirements pass.

## 1.0.5 · Keep work safe and tidy

**Implementation and verification complete.** [Packaged build and desktop evidence](docs/RECOVERY_AND_DOWNLOADS_2026-12-12.md). The development DMG is available for testing. Public release is pending.

- [x] **Session recovery.** Add opt-in local restoration in General. Save ordinary web addresses, order, selection, split pairs and divider positions. Keep pin identity stable. Avoid persisting secrets, assistant content, forms or transient previews. Test clean quit, forced exit, corrupt or oversized data, disabling restore and a launch with an incoming URL.
- [x] **Closed items.** Show recently closed pages with time and site icon, let users restore a chosen page or a closed window, and preserve Command-Shift-T. Check repeated closes and undo, multiple windows, empty state and bounded history.
- [x] **Cleanup.** Review duplicates and inactive tabs before closing. Support closing above, below and outside a selection with undo. Never silently discard a pinned tab, an active download or an unsaved draft. Verify Stay cancels closure. Measure inactive memory with 30 tabs and test sleep and wake without losing live work.
- [x] **Automatic Picture in Picture.** Allow tab and window or app changes independently in General, both off initially. Verify all four combinations, paused playback, a visible split partner, switching back and an existing manual player.
- [x] **Audio and motion.** Add per-tab mute and an audio indicator, smooth close and neighbour movement, and confirmation on link copy. Test background playback, split focus, reordered rows, keyboard actions and reduced motion.
- [x] **Downloads.** Show progress, pause, resume, cancel, failure and retry, reveal in Finder and drag completed files out. Keep Chromium’s full downloads page reachable. Test simultaneous transfers, interrupted network, restart and missing files.

## 1.0.6 · Organise work

[Controls, test results and known limits](docs/ORGANISATION_1_0_6.md)

- [x] Group tabs by dropping onto a row, with a keyboard equivalent, suggested editable name, collapse, delayed hover expansion, reorder and ungroup. Test cancelled drags and undo after closing a group.
- [x] Add named workspaces with remembered tabs, pins, splits, selected page and colour. Switch from the rail and keyboard. Verify restoration and a move between workspaces.
- [x] Isolate profiles at the Chromium request-context and storage boundary. Verify different cookies, history, extensions, assistant context and agent access for the same origin. Never copy sign-in state implicitly.
- [x] Refine pinned spacing, delayed hover previews, sidebar empty states and selected rows. Test long titles, 100 tabs and keyboard-only navigation at minimum window size.

## 1.0.7 · Find and read

[Search and reading controls and test log](docs/FIND_AND_READ_1_0_7.md)

- [x] Extend the address and New Tab suggestion model with deduplicated history, command actions, arithmetic and workspace switching. Keep local commands out of remote suggestions. Test stale replies, keyboard selection and clearing history.
- [x] Add searchable history, bookmark tags, clean-link copying and settings search. Test tracking parameter removal while preserving signed URLs and offer original copy.
- [x] Add reader mode and extend the 1.0.5 video checks to subtitles and embedded players. Check article extraction, inaccessible content and focus return.
- [x] Add stacked and three-pane splits, snapping and compact independent windows. Check minimum widths, restore, keyboard focus and moving a live page without losing edits.

## 1.0.8 · Move in confidently

[Supported exports, privacy and test procedure](docs/MOVE_IN_1_0_8.md)

- [x] Build first-run import preview for Chrome, Safari, Arc, Dia, Edge and Firefox. Show supported fields per source, counts, conflicts and explicit consent. Start with bookmarks, history, tabs and pins. Use approved OS flows for credentials or mark unsupported.
- [x] Make imports cancellable, deduplicated and reversible. Verify locked and corrupt source profiles, repeated imports and zero source changes.
- [x] Suggest compatible extensions with per-item approval. Show permission changes, installation progress and restart state. Test disabled, rejected, broken and upgraded extensions plus toolbar placement.
- [x] Polish site permissions, offline recovery and update notes. Check camera and microphone denial, a failed navigation, a retry and one-time notes after upgrade.

## 1.1.0 · Understand and control agents

[Controls, implementation and client evidence](docs/CONTROL_1_1_0.md)

- [ ] Verify real clients in the connection guide, including WorkBuddy, Kilo, Codex and Claude. Report handshake, client activity and permissions separately. Verify revocation and failed reconnect without leaking tokens. [Four CLI checks passed](docs/CONNECT_AGENTS.md) and [repeated at `72c7e38`](https://github.com/shay2000/Kestrel-chromium/actions/runs/49834977472). Activity bounds, client filtering, acknowledgement versus completion, secret hygiene and fresh-launch clearing passed at [`72c7e38`](https://github.com/shay2000/Kestrel-chromium/actions/runs/49834952342). WorkBuddy AI Desktop stopped at sign-in. Its authenticated connector remains open.
- [x] Scope each agent to an approved profile and tab. Show active ownership, pause and takeover. Test concurrent clients, stale navigation, cancellation and approval denial.
- [x] Offer group summaries, semantic lookup and suggested cleanup with preview and undo. Keep excluded tabs out of prompts. Verify the exact evidence sent to each provider.
- [x] Extend recall with searchable outcomes and user-controlled clearing. Preserve bounded session-only activity and never record credentials, content or raw arguments. Test redaction, eviction, reset and approval transitions.

## 1.1.1 · Extension compatibility

- [x] Verify [native Store popups and local MV3 execution](docs/EXTENSIONS_1_1_1.md), including signed identity and restart.

## 1.1.2 · Default blocking

- [x] Bundle [uBlock Origin Lite](docs/BLOCKING_1_1_2.md) and add a per-profile preference to both the menu and Settings.
- [x] Verify effective blocking, opt-out, reactivation and live navigation in a clean Mac build.

## 1.1.3 · Cookie choices

- [x] Package [Consent-O-Matic](docs/COOKIES_1_1_3.md) with per-profile opt-in and access to third-party cookie controls.
- [x] Verify necessary-only submission, actual category settings and restart with automation off.

## 1.1.8 · Recovery and local extension reliability

[Implementation notes and acceptance steps](docs/RECOVERY_1_1_8.md)

- [x] Preserve pin destinations and labels under metadata pressure.
- [x] Keep the focused tab and split within the opt-in session budget. Verify recovery across clean and interrupted exits.
- [x] Make missing local imports visible and require renewed approval for replacement packages.

## Active plan after 1.1.8

Keep SwiftUI and CEF. Password management, credential autofill and passkey changes are deferred. Each item needs Mac acceptance before it can be marked complete. Version numbers here describe planned milestones, not published tags.

- [x] **1.1.9 · Performance measurements**. [Benchmarks and 60 Hz captures](OPTIMISATION_LOG.md). Eliminate the drag placeholder, avoid redundant updates and measure actual sidebar positions. Compare startup, switching and idle costs on the same machine. Stress the rail at 50, 100 and 200 restored pages. Record the real panel refresh rate separately from timing simulations.
- [ ] **Physical display follow-up**. Profile late Assistant callbacks at 60 Hz and on ProMotion hardware. Hosted capture gaps remain visible.
- [x] **1.2.1 · Extension compatibility**. [Signed worker](https://github.com/shay2000/Kestrel-chromium/actions/runs/49579419525) and [Store matrix](https://github.com/shay2000/Kestrel-chromium/actions/runs/49580517261). Validate signed worker identity, host permissions, a native companion round trip and disabled state on restart. Distinguish declared capabilities from observed activity.
- [x] **1.2.2 · Privacy**. [Storage, ordinary history and image exception replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/49676666141). Isolate private windows from ordinary history, cookies, suggestions, restoration, MCP and other private windows. Test using disposable loopback storage and verify per-site exceptions.
- [x] **1.2.3 · Windows and workspaces**. [Live cancellation and round trip](https://github.com/shay2000/Kestrel-chromium/actions/runs/49676666141) and [destination, pin and split tests](https://github.com/shay2000/Kestrel-chromium/actions/runs/49674840969/artifacts/16944841886) passed on the 1.2.2 development code. Support moving a live tab across windows without losing a draft. Verify cancellation, pinned tabs, splits and closed destinations.

Continue with [what remains on main](#what-remains-on-main).

## Follow-up research

[Proposed designs, offline behaviour and acceptance tests](docs/FOLLOW_UP_RESEARCH.md)

Before adding encrypted sync, define key recovery, conflicts, offline deletes and a lost-device test. Before offering currency conversion, choose a rate source with timestamps and an offline policy. Neither feature should silently transmit browsing data.
