# Kestrel handoff

Work on `main`. Open [the execution queue](docs/roadmap/NEXT.md) for the next task, files and pass criteria. Use the [roadmap](ROADMAP.md#what-remains-on-main) for milestone status and the [command guide](docs/roadmap/README.md) for runner setup.

## In progress · R5 archive recovery

[Mac run 50427370346](https://github.com/shay2000/Kestrel-chromium/actions/runs/50427370346) passed at `2e4d697`. The 12 controls passed. Sparkle 2.10 rejected the alternate-name ZIP with the wrong ID (3002, no suitable install) and installed the matching ZIP. Both offline launches verified the exact executable, version, identifier and profile marker. All 41 Python tests passed locally including the new ZIP route check. Next test a modified ZIP against Sparkle’s own validation and rehearse rollback in scripts/run_archive_fixture.py.

Run `gh workflow run macos-updater.yml --ref main` for a focused Mac check. Both ZIPs use Candidate.app to force bundle ID matching. Same-name replacement remains separate.

## Last verified build

The [full build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414595059) at `a33a24b` passed on macOS 26.7.3 arm64 with Xcode 26.6. Of 685 Swift tests, 680 passed and five provider checks were skipped. All 12 updater scenarios passed. The [Reading audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414593267) at the same revision passed recovery and all 16 Reading cases. [Download the app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414595059/artifacts/17280171044).

- [R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) passed at `6074aa0`. [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) at that SHA has `result.json` `{"errors": [], "passed": true}`, eight four-launch upgrade stages and 178 screenshots at 1920 × 1200.
- R4 DMG at `6074aa0` `Kestrel-Chromium-1.2.2-arm64.dmg` SHA256: `1c399305562f36aff98ad0efbdaa8b24590f4c5bbf492050d8fc84544c8d3214`. The package is ad-hoc signed; Developer ID, notarisation, Gatekeeper and signed updates remain unverified.
- R1 session identity, R2 mixed-session recovery and the R5 Store extension matrix have separate passing evidence in the [execution queue](docs/roadmap/NEXT.md). The [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) verified the built app’s Sparkle values and added an offline consistency test; the appcast feed is still unreachable. Seven synthetic bookmark sync tests passed and bookmarks stay local. See [sync limits and recovery assumptions](docs/FOLLOW_UP_RESEARCH.md#synthetic-checks-in-the-test-target).
- Opening or focusing a private window ends per-page and automatic agent access. The packaged private-window check and the suspended loopback read passed separately. A combined live check and signed-in WorkBuddy desktop acceptance remain open.

## Release and testing limits

- Physical 60 Hz and ProMotion profiling remains open. Small-window and laptop checks are paused. Password management, credential autofill and passkey changes remain deferred.
- The release feed returns 404. All seven releases are previews without an appcast. [Signed loopback checks](docs/UPDATE_CONFIGURATION_2026-12-18.md#signed-loopback-checks) cover invalid feeds and retry after interruption. The test harness checks cached bytes before extraction. Next, [test wrong-bundle rejection and offline recovery](docs/roadmap/NEXT.md#r5-archive-recovery).
- The checked-in preview manifest describes 1.0.4. Publishing requires an explicitly authorised manual dispatch from main. Verify the release package and update the manifest and release notes before publishing.

## Evidence

[R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) · [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) · [R5 Kilo work log](docs/R5_KILO_WORK_LOG_2026-12-18.md) · [December verification](docs/VERIFICATION_2026-12-15_TO_18.md) · [Performance measurements](OPTIMISATION_LOG.md) · [Changelog](CHANGELOG.md) · [Earlier development records](archive/development/README.md)
