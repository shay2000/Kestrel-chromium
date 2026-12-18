# Kestrel handoff

Work on `main`. Open [the execution queue](docs/roadmap/NEXT.md) for the next task, files and pass criteria. Use the [roadmap](ROADMAP.md#what-remains-on-main) for milestone status and the [command guide](docs/roadmap/README.md) for runner setup.

## Last verified build

The [full build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50373687066) at `ab26013` passed on macOS arm64 in 24m35s. SwiftPM reported 685 passes, the same five skipped provider checks and zero failures, and the new hosted `Run disposable updater fixture host` step passed all four loopback scenarios. [Kestrel-Chromium-macOS artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50373687066/artifacts/17263566747). The R4 rehearsal evidence below remains tied to candidate `6074aa0`; `e1a4eaf` added the R5 update-configuration test and source plist alignment, `69e9130` added the feed seam and appcast fixture, `117865c` added the loopback server, and `ab26013` added the disposable updater host.

- [R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) passed. [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) at the same SHA has `result.json` `{"errors": [], "passed": true}`, eight four-launch upgrade stages and 178 screenshots at 1920 × 1200.
- DMG `Kestrel-Chromium-1.2.2-arm64.dmg` SHA256: `1c399305562f36aff98ad0efbdaa8b24590f4c5bbf492050d8fc84544c8d3214`. The package is ad-hoc signed; Developer ID, notarisation, Gatekeeper and signed updates remain unverified.
- R1 session identity, R2 mixed-session recovery and the R5 Store extension matrix have separate passing evidence in the [execution queue](docs/roadmap/NEXT.md). The [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) verified the built app’s Sparkle values and added an offline consistency test; the appcast feed is still unreachable. Seven synthetic bookmark sync tests passed and bookmarks stay local. See [sync limits and recovery assumptions](docs/FOLLOW_UP_RESEARCH.md#synthetic-checks-in-the-test-target).
- Opening or focusing a private window ends per-page and automatic agent access. The packaged private-window check and the suspended loopback read passed separately. A combined live check and signed-in WorkBuddy desktop acceptance remain open.

## Release and testing limits

- Physical 60 Hz and ProMotion profiling remains open. Small-window and laptop checks are paused. Password management, credential autofill and passkey changes remain deferred.
- The [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) found no reachable appcast: the built feed returns Not Found and no release exists in `shay2000/Kestrel-chromium`. [Kilo-assisted R5 work](docs/R5_KILO_WORK_LOG_2026-12-18.md) added a `DEBUG`-only updater feed seam, a loopback appcast generator/validator, a loopback HTTP fixture server and a disposable Sparkle host. Checks are 37 Python tests, 3 filtered Swift tests and 4 host scenarios: feed precedence, valid update found, no update, missing feed abort and bad-length appcast acceptance; the four host scenarios also passed on the hosted runner. Signed updates, download-time enforcement, installation, wrong-signature and profile-recovery checks remain open.
- The checked-in preview manifest describes 1.0.4. Publishing requires an explicitly authorised manual dispatch from main. Verify the release package and update the manifest and release notes before publishing.

## Evidence

[R4 release rehearsal](docs/RELEASE_REHEARSAL_2026-12-18.md) · [R5 update inventory](docs/UPDATE_CONFIGURATION_2026-12-18.md) · [R5 Kilo work log](docs/R5_KILO_WORK_LOG_2026-12-18.md) · [December verification](docs/VERIFICATION_2026-12-15_TO_18.md) · [Performance measurements](OPTIMISATION_LOG.md) · [Changelog](CHANGELOG.md) · [Earlier development records](archive/development/README.md)
