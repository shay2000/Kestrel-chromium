# Kestrel handoff

Work on `main`. Use the [queue](docs/roadmap/NEXT.md), [roadmap](ROADMAP.md#what-remains-on-main) and [runner guide](docs/roadmap/README.md).

## Next task · UI polish

The [combined Mac run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50575397884) passed at `ecbaa44` with the native More button from `7475061`. Escape restored focus, Space reopened the menu and Return loaded one destination exactly once. The last bookmark stayed focused during desktop resize. Ordinary and Incognito windows reached native full screen at 1920 × 1200. The private marker was absent in 1,290 files. [Screenshots and logs](https://github.com/shay2000/Kestrel-chromium/actions/runs/50575397884/artifacts/17344884900) include the rail, Assistant draft during both panel drags, floating search, light and dark splits and private tabs. [Settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50574194564) passed separately.

[Address draft replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/50577997959) passed at `ce7ce58`. Control-Command-L revealed the pending edit only on the originating tab. The collapsed toolbar displayed the committed URL and Escape discarded the edit. The private marker was absent from 1,308 files. The [standard motion run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50578633008) caught rail and Assistant at 39% and 82% open. Quit fired during the Space transition. Run 50580270677 passed both motion paths for both panels. Run 50580952969 repeated both passes. Tab did not reach chip 004 over the loaded page. Run 50581829891 passed direct More focus handoff and all four removals. Run 50582606341 traced Tab cycling through the page address bar instead of the overlay chips. Verify the explicit empty-query handoff and chip traversal through overlay_tab_sequence.

The [remaining desktop checks](docs/roadmap/124.md#desktop-runner-verification--20-december-2026) now have hosted probes. Check four `panel_reversal_passed` events, including fractional widths in standard mode, then `shelf_fit_finished` for More disappearing and removal through the last chip. The test overrides only Kestrel's motion path on disposable launches. Keep narrow and laptop tests paused. Physical frame pacing remains open.

Push the checkpoint and run `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f shelf_only=true`. Inspect `Kestrel-settings` and the workflow log. Keep the bounded screenshot wait for first paint. Never repeat the bookmark activation to retry a screenshot.

## R5 and privacy · 19 December 2026

- [Packaged recovery](https://github.com/shay2000/Kestrel-chromium/actions/runs/50485142123) at `c7ea69e` and [disposable updater](https://github.com/shay2000/Kestrel-chromium/actions/runs/50484334005) at `b486cdc` passed. The generated feed, identity guard and no-update checks passed. Two builds shared one disposable profile across seven launches, including interrupted extraction, manual rollback and return. See [replay criteria](docs/roadmap/NEXT.md#r5-archive-recovery).
- [Timed deletion](https://github.com/shay2000/Kestrel-chromium/actions/runs/50484084703) at `df7a17a` preserved 16-minute-old visits. [Two-profile replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/50485466923) at `b499699` passed both directions of blocking and resetting camera, microphone, location and notifications. Synthetic audio and video requests failed as expected on blocked sites. Keep Chromium in charge of media access. The earlier CefSwift callback intercepted requests before site policy and conflated screen and camera access.
- [Windows](https://github.com/shay2000/Kestrel-chromium/actions/runs/50484929249) at `c7ea69e` passed native full screen and a 1,444-file private marker scan. [Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50485184333) at `edfcefa` and [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50482554365) at `dea49da` passed live extension isolation. [Clients](https://github.com/shay2000/Kestrel-chromium/actions/runs/50482472049) passed at `17904e1`.
- Keep [remaining privacy checks](docs/roadmap/130-132.md#b-site-permissions-and-deletion) open. Device approvals and screen sharing require a physical Mac. Keep signing, notarisation and public distribution separate.

## Incognito · 1.3.2

The [Reading audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50433518717) and [Clients audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50433538104) passed at `ab99219`. The private marker was absent after forced termination (1,234 files checked) and clean close (1,274 files). Windows run 50476112654 passed after retrying missing Images dropdown text on the same screenshot. The [full-screen audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50477121085) passed at `3c90eee` after fixing Control-Command-F with the private address field focused. The runner verified native full screen at 1920 × 1200, switched and closed tabs, returned to windowed mode and found no private marker in 1,442 files. All 48 Python tests passed.

## Last verified build

The [full Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50578169759) at `5f3a27a` passed on macOS arm64 with Xcode 26.6. The clean ZIP passed the new bundle ID and version checks before upload. Swift reported 692 passes, five skips and zero failures. All 50 local Python tests passed. [Download the app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50578169759/artifacts/17346648026).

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

- Physical 60 Hz and ProMotion profiling remains open. Small-window and laptop checks are paused. Password management, credential autofill and passkey changes remain deferred.
- The release feed returns 404. All seven releases are previews without an appcast.
- The checked-in preview manifest describes 1.0.4. Publishing requires an explicitly authorised manual dispatch from main. Verify the release package and update the manifest and release notes before publishing.

## Evidence

[R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) · [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) · [R5 Kilo work log](docs/R5_KILO_WORK_LOG_2026-12-18.md) · [December verification](docs/VERIFICATION_2026-12-15_TO_18.md) · [Performance measurements](OPTIMISATION_LOG.md) · [Changelog](CHANGELOG.md) · [Earlier development records](archive/development/README.md)
