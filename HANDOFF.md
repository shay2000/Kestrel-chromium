# Kestrel handoff

Work on `main`. Use the [queue](docs/roadmap/NEXT.md), [roadmap](ROADMAP.md#what-remains-on-main) and [runner guide](docs/roadmap/README.md).

## Everyday browser checkpoint

Everyday 50617073734 timed out even after waiting for complete duplicate bytes. CefSwift supplies an explicit path without checking collisions. The ordinary download delegate now selects a free numbered destination and reserves it across windows. Retest and inspect all four checksums.

Media 50616773693 showed a captioned frame but looped several times per second without a stable playback sample. The hosted audit now embeds a fixed 120-frame VP8 file. Recreate with sh scripts/fixtures/make-video.sh.

Everyday now checks cancelling a native upload and selecting a single Unicode file next to an unselected file. Expect upload_passed after journal_passed and four download_verified relaunch events.

Motion 50615747144 passed all interaction scenarios including local import, live pages, preview, recovery and device denial. Its separate Store action step missed the visible Translate footer. The audit now alternates the desktop with an enlarged crop and still requires the genuine options page after a pointer click.

The address binding also yields to Reader, Log Out, Stickies and every configured browser command including Assistant. Replay Signed with the address editor bridge for registered local Command-Shift-letter actions. Page shortcuts remain native. Check that the popup reports the original tab exactly once.

Everyday 50616004852 passed the full-screen journal. Download history showed the duplicate cancelled after quitting on filename creation. Wait for the exact bytes first. Signed 50615995337 passed the editable shortcut, persisted state and two same-URL windows. The address shortcut did not launch the popup.

Media 50615744645 reported ready and then error before playback. The fixture now waits for a decoded frame and logs pre-playback recording errors separately. Replay Media and check for recording errors.

The [compatibility table](docs/roadmap/133-137.md#compatibility-evidence--20-december-2026) records Store, Blocking and Consent results. Signed 50615695797 showed the worker running before the Extensions menu listed its action. Retry a missing menu lookup only before selection.

Store 50614635972 passed all four clean installs, persisted IDs, runtime enabled status and rendered/dismissed popups. Media shares the Settings concurrency group and cancelled 50615692947 before the Everyday audit ran. The Everyday group is now separate. Rerun with `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f everyday_only=true`.

Signed Migration now repeats activation over an editable page, after restart and across two Kestrel windows at the same URL. Check that both Chromium IDs differ and the original popup still works after closing the second window.

Pinned toolbar actions now use short native AX values only when unambiguous and on the owning tab. Verify the rendered badge separately from chrome.action readback. The Linux control disallowed unpacked extension installation by policy.

The extended Everyday fixture checks duplicate names without Content-Length and clearing finished rows during a live transfer. Check all four post-relaunch digests. Download run 50614959201 passed after relaunch. The retry returned HTTP 200 from byte zero. Signed run 50614802972 passed per-tab A/B worker and popup identity but macOS intercepted Command-Shift-Y. Replay Command-Shift-K. Run 50615115461 reached the review page but Back did not return to the editor. Repeat with navigation in the ordinary-window shortcut handler and a document-specific full-screen exit.

The user deferred the packaged private-window revocation replay. Keep the narrow and laptop pause. Store run 50614635972 tests the baseline. The new signed Migration fixture checks per-tab badge readback, icon updates, popup routing, keyboard activation and worker storage after restart. Inspect the runner before claiming support. Signed Migration 50614802972 is the first action replay. The download shelf now scopes transfer IDs by tab and rejects stale page progress and non-regular file targets. Use `audit_settings=true everyday_only=true` for the new range, retry and SHA-256 audit. Inspect download_requests before claiming a range resume. The Chromium 154 control passed `python3 scripts/check-everyday-chromium.py`. Everyday now exercises redirects, paste, undo, Back/Forward, a single POST and a long article. Verify journal_passed in the Mac log. Marked-text handling still needs a live IME.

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

## Last verified build

The [full Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50612022837) at `cedfa3d` passed on macOS arm64 with Xcode 26.6. The clean ZIP passed the new bundle ID and version checks before upload. Swift reported 692 passes, five skips and zero failures. All 50 local Python tests passed. [Download the app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50612022837/artifacts/17361206128).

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
