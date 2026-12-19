# Kestrel handoff

Work on `main`. Open [the execution queue](docs/roadmap/NEXT.md) for the next task, files and pass criteria. Use the [roadmap](ROADMAP.md#what-remains-on-main) for milestone status and the [command guide](docs/roadmap/README.md) for runner setup.

## In progress · R5 staging

[Generated feed run 50428132029](https://github.com/shay2000/Kestrel-chromium/actions/runs/50428132029) passed at `ff59c0f`. All 19 cases passed, including Sparkle-generated 1.2.2 → 1.3.1 → no update and offline relaunch. This covers a disposable app. Next rehearse packaged Kestrel recovery with a synthetic browser profile.

[Focused Mac run 50427719888](https://github.com/shay2000/Kestrel-chromium/actions/runs/50427719888) passed all 12 controls and six ZIP scenarios at `f9de239`. Sparkle installed signed bytes with a wrong advertised length and a same-name app with a mismatched bundle ID. The preflight rejected both. A different filename forced ID lookup and rejection. Only disposable negative cases continue past a failed preflight. Offline rollback and return, interrupted retry and modified ZIP rejection passed.

The clean Kestrel build now checks the final ZIP ID and versions before upload. [Full Mac build 50427923614](https://github.com/shay2000/Kestrel-chromium/actions/runs/50427923614) at `269fa96` is pending. All 45 Python tests passed. Check the “Remove the smoke fixture and prepare clean distribution files” step. There is no production appcast. Use --length from staging metadata once available. Run `gh workflow run macos-updater.yml --ref main` for focused installer checks.

## Last verified build

The [full build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414595059) at `a33a24b` passed on macOS 26.7.3 arm64 with Xcode 26.6. Of 685 Swift tests, 680 passed and five provider checks were skipped. All 12 updater scenarios passed. The [Reading audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414593267) at the same revision passed recovery and all 16 Reading cases. [Download the app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414595059/artifacts/17280171044).

- [R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) passed at `6074aa0`. [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) at that SHA has `result.json` `{"errors": [], "passed": true}`, eight four-launch upgrade stages and 178 screenshots at 1920 × 1200.
- R4 DMG at `6074aa0` `Kestrel-Chromium-1.2.2-arm64.dmg` SHA256: `1c399305562f36aff98ad0efbdaa8b24590f4c5bbf492050d8fc84544c8d3214`. The package is ad-hoc signed; Developer ID, notarisation, Gatekeeper and signed updates remain unverified.
- R1 session identity, R2 mixed-session recovery and the R5 Store extension matrix have separate passing evidence in the [execution queue](docs/roadmap/NEXT.md). The [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) verified the built app’s Sparkle values and added an offline consistency test; the appcast feed is still unreachable. Seven synthetic bookmark sync tests passed and bookmarks stay local. See [sync limits and recovery assumptions](docs/FOLLOW_UP_RESEARCH.md#synthetic-checks-in-the-test-target).
- Opening or focusing a private window ends per-page and automatic agent access. The packaged private-window check and the suspended loopback read passed separately. A combined live check and signed-in WorkBuddy desktop acceptance remain open.

## Release and testing limits

- Physical 60 Hz and ProMotion profiling remains open. Small-window and laptop checks are paused. Password management, credential autofill and passkey changes remain deferred.
- The release feed returns 404. All seven releases are previews without an appcast. [Signed loopback checks](docs/UPDATE_CONFIGURATION_2026-12-18.md#signed-loopback-checks) cover invalid feeds and retry after interruption. The test harness checks cached bytes before extraction. Next, [rehearse packaged Kestrel recovery](docs/roadmap/NEXT.md#r5-archive-recovery).
- The checked-in preview manifest describes 1.0.4. Publishing requires an explicitly authorised manual dispatch from main. Verify the release package and update the manifest and release notes before publishing.

## Evidence

[R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) · [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) · [R5 Kilo work log](docs/R5_KILO_WORK_LOG_2026-12-18.md) · [December verification](docs/VERIFICATION_2026-12-15_TO_18.md) · [Performance measurements](OPTIMISATION_LOG.md) · [Changelog](CHANGELOG.md) · [Earlier development records](archive/development/README.md)
