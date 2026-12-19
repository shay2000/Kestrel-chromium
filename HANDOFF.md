# Kestrel handoff

## Active checkpoint · R5 and privacy

Recovery run 50482341475 passed six launches on 5a7c940. 50482870576 exposed a skipped ready-to-relaunch callback for a stopped target. 50483027652 exposed a SwiftPM sandbox restriction on external output. Build in the workspace before moving the baseline. Check 50483502749 for separate builds and extraction interruption. Run `gh workflow run macos-recovery.yml --ref main` and inspect packaged_profile_passed stages. The first rehearsals used two copies of one build. The latest workflow builds 3c90eee and the current commit separately and compares executable digests on each launch. Only the disposable copies use synthetic version labels. It interrupts the driver at extraction start, separate from truncated download and rejected signature. No simulation of power loss during filesystem swap. All 50 Python tests pass.

Work on `main`. Open [the execution queue](docs/roadmap/NEXT.md) for the next task, files and pass criteria. Use the [roadmap](ROADMAP.md#what-remains-on-main) for milestone status and the [command guide](docs/roadmap/README.md) for runner setup.

Added native Chromium shortcuts in Privacy and a live MV3 negative control in profile_checks. Verify private_extension_isolation_passed in Organisation and Full settings. Two-profile permission/reset and deletion replay still pending.

Quick deletion run 50483782921 passed at ab27225 using build 50477121864. The workflow now builds the current checkout. Two-profile replay now checks cookies, cache, local storage, history, bookmark and four permission types. 50483543147 passed both profile seeds plus block, restart and reset after switching from SIGTERM to Command-Q. Timed run 50484084703 at df7a17a checks both sides of the 15-minute boundary. Run macos-privacy.yml with age_fixture=false on this checkpoint for both directions of profile isolation and blocked synthetic device calls. Clients 50482472049 passed at 17904e1. Windows 50482469899 passed including native full screen and 1,445 files checked. Full settings 50482554365 and control discovery 50482562100 started at dea49da.

Permission sheets now show scheme, host and port. Only explicit Allow on the same selected document and window can grant access. Verify Swift tests and device denial on the hosted Mac.

## Incognito · 1.3.2

The [Reading audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50433518717) and [Clients audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50433538104) passed at `ab99219`. The private marker was absent after forced termination (1,234 files checked) and clean close (1,274 files). Windows run 50476112654 passed after retrying missing Images dropdown text on the same screenshot. The [full-screen audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/50477121085) passed at `3c90eee` after fixing Control-Command-F with the private address field focused. The runner verified native full screen at 1920 × 1200, switched and closed tabs, returned to windowed mode and found no private marker in 1,442 files. All 48 Python tests passed.

## Last verified build

The [full Mac build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50477121864) at `3c90eee` passed on macOS 26.7.3 arm64 with Xcode 26.6. The clean ZIP passed the new bundle ID and version checks before upload. Swift reported 681 passes, five skips and zero failures. [Download the app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50477121864/artifacts/17306260856).

The [focused updater run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50428132029) at `ff59c0f` passed 19 cases including a Sparkle-generated 1.2.2 → 1.3.1 → no update sequence. The disposable app preserved its profile marker through offline relaunch, manual rollback and return. Repeat with `gh workflow run macos-updater.yml --ref main`.

**Resume after Incognito** — [Rehearse packaged Kestrel recovery](docs/roadmap/NEXT.md#r5-archive-recovery). The probes do not exercise a real browser profile. Keep [archive checks](docs/UPDATE_CONFIGURATION_2026-12-18.md#packaging-checks) before signing and publishing. Sparkle 2.10 installed a signed same-name app with a different ID and accepted an incorrect advertised length. Our metadata checks caught both. The build checks the ID and versions. Compare length against the staging appcast once available.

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
