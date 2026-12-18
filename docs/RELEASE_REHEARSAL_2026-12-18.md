# R4 release rehearsal · 18 December 2026

**Task:** R4 — rehearse the candidate and list remaining release blockers.  
**Candidate SHA:** `6074aa03fd00c41ce6bf7e41d894d9671451709a` (`6074aa0`).  
**Candidate version:** Kestrel 1.2.2, arm64.  
**Baseline:** checksum-verified previous preview 1.0.4 supplied by `KESTREL_UPGRADE_FROM`.  
**Conclusion:** the rehearsal passed on the candidate SHA. This is not release authorisation: signed distribution, notarisation, Gatekeeper and signed-update checks remain open.

## Expected result and actual observation

The candidate had to complete one Full settings diagnostic with the same `headSha` as the macOS build, preserve synthetic data through previous → candidate → previous → candidate twice, record one result per launch, and produce readable Mac-sized evidence. All of those conditions passed.

- [Full settings diagnostic](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) — success at `6074aa0`; [`result.json`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313/artifacts/17247022702) is exactly `{"errors": [], "passed": true}`.
- [macOS Chromium build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667) — success at the same SHA; SwiftPM reported **682 tests, 5 skipped, 0 failures**.
- All **178** screenshots in `Kestrel-settings` are **1920 × 1200**, including the Settings, print, permissions, session-recovery and all eight upgrade-stage captures.
- R3 recorded eight upgrade stages across two modes, one success event per mode and one final success event. No stage was skipped or reset to make a comparison pass.
- R1 and R2 evidence remains valid from their earlier runs; the final Full settings run also re-checked `session_identity_passed` and `full_session_recovery_passed`.

## Candidate environment

| Field | Observed |
|---|---|
| Repository | `shay2000/Kestrel-chromium`, `main` |
| Commit | `6074aa03fd00c41ce6bf7e41d894d9671451709a` |
| App version | 1.2.2 |
| Architecture | Apple Silicon / arm64 |
| Runner | macOS 26.7.3 (25G342), image `macos-26-arm64` |
| Xcode | 26.6 |
| Engine distribution | `156.0.14+g4fa4ab5+chromium-156.0.8078.48_macosarm64_minimal` |
| Bundle signing | ad-hoc (`--sign -`); no Developer ID or notarisation evidence |
| Diagnostic display | 1x CoreGraphics virtual display, 1920 × 1200 |

The hosted runner initially reported a 1024 × 768 framebuffer. Changing the main display mode did not change `screencapture` output, so the workflow now creates a 1x CoreGraphics virtual display and rejects any screenshot below 1600 × 900. The 1x setting keeps Vision OCR bounding boxes aligned with CoreGraphics point coordinates for pointer checks.

## R3 · Four-launch rehearsal

The Full settings run exercised the real 1.0.4 preview and the 1.2.2 candidate. The harness verified the baseline path, bundle `com.shayprasad.Kestrel`, baseline version 1.0.4 and candidate version 1.2.2 before seeding synthetic data.

| Event | Count | Evidence |
|---|---:|---|
| `upgrade_baseline_identified` | 1 | `/Users/runner/work/_temp/previous-preview/Kestrel.app`, bundle `com.shayprasad.Kestrel`, 1.0.4 → 1.2.2 |
| `upgrade_stage_passed` | 8 | Four launches in restore mode and four in opt-out mode |
| `upgrade_restore_passed` | 1 | Four stages, pin `91C42A3B-7803-47AF-B661-EF67B15EEB5D`, bookmark `31eadd16-50e4-4294-a7eb-f4ebc8f48efc` |
| `upgrade_optout_passed` | 1 | Same identities with restoration disabled throughout |
| `upgrade_rehearsal_passed` | 1 | `modes=2`, `stages=8` |

The sequence was:

1. **Baseline / 1.0.4** — confirm actual bundle, version, synthetic pin, bookmark and restoration preference.
2. **Upgrade / 1.2.2** — verify original values, edit one bookmark, keep the second profile unchanged.
3. **Rollback / 1.0.4** — verify compatible values survive; preserve unsupported data rather than resetting the profile.
4. **Return / 1.2.2** — verify the edited bookmark, pin identity, profile separation and eligible session.
5. Repeat all four launches with restoration disabled from the start. The preference seeder merges keys, so the opt-out baseline explicitly writes an empty `kestrel.tabs.session.v1` key.

Screenshots for each stage are `kestrel-settings-upgrade-restore-{baseline,upgrade,rollback,return}.jpg` and `kestrel-settings-upgrade-optout-{baseline,upgrade,rollback,return}.jpg`.

## Related recovery evidence

| Task | SHA / run | Evidence |
|---|---|---|
| R1 | `19bb0f7`, [run 50283968392](https://github.com/shay2000/Kestrel-chromium/actions/runs/50283968392) | `session_recovery_passed`, `session_identity_passed`, `full_session_recovery_passed`; clean 3, crash 2 |
| R2 | `7c38e07`, [run 50294548172](https://github.com/shay2000/Kestrel-chromium/actions/runs/50294548172) | `mixed_ordinary_passed`, `mixed_session_passed`; private marker absent, transfer incomplete |
| R3 | `6074aa0`, [run 50336900313](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) | Eight stages, two modes, final success event |
| R5 start | `79fad51`, [run 50286090059](https://github.com/shay2000/Kestrel-chromium/actions/runs/50286090059) | Store extension matrix with four extensions and restart runtime evidence |

The final Full settings log also re-recorded `session_identity_passed` with clean 3 and crash 2, `full_session_recovery_passed` with 200 restored pages, 54 `application_started`, 16 `reading_passed` and 11 `settings_control_clicked` events. `mixed_session_passed` is absent from this run because it is a `reading_only` scenario; its passing evidence is the earlier R2 run.

## Swift results and named skips

The candidate build ran **682 tests with five skips and zero failures**. The previous verified build at `437359e` reported 677 passes with the same five opt-in skips. No Swift test file changed between those commits; the five-test difference is therefore runner/test-discovery count movement, not newly added Swift assertions. Do not treat the count increase as extra coverage.

| Skipped test | Reason |
|---|---|
| `testLiveOnDeviceDecisions` | Requires `KESTREL_LIVE_LOCAL_MODEL_TESTS=1` on an Apple Intelligence Mac |
| `testOfficialRuntimeStartsWithPrivateEmptyHomeWithoutReadingHostSignIn` | Opt-in real Codex app-server runtime smoke check |
| `testLiveCodexProducesOneAllowListedBrowserDecision` | Opt-in authenticated Codex CLI acceptance |
| `testLiveCodexReadsThroughTheActualMCPBridge` | Opt-in authenticated Codex MCP acceptance |
| `testLiveWorkBuddyBrowserProposal` | Requires an explicitly enabled live CodeBuddy connection |

None of these skips covers session restoration, the four-launch upgrade path, print, permissions, the Store extension matrix or the Settings audit. They remain separately open provider/live-account checks.

## Artifacts

Full settings artifact:

| ID | Name |
|---:|---|
| 17247022702 | `Kestrel-settings` — `result.json`, events, 178 screenshots |

Candidate build artifacts:

| ID | Name |
|---:|---|
| 17247290414 | `Kestrel-Chromium-runtime-smoke` |
| 17247160690 | `Kestrel-Chromium-macOS` |
| 17247135915 | `Kestrel-Chromium-extension-actions` |
| 17247025611 | `Kestrel-desktop-webkit-comparison` |
| 17247021300 | `Kestrel-Chromium-extension-tests` |
| 17247021285 | `Kestrel-Chromium-web-store-acceptance` |
| 17246413490 | `Kestrel-native-regression-tests` |
| 17245879375 | `Kestrel-Chromium-lifecycle-tests` |
| 17245879344 | `Kestrel-Chromium-chrome-web-store-screenshot` |
| 17245769715 | `Kestrel-Chromium-macOS-DMG` |
| 17245764594 | `Kestrel-Chromium-build-log` |
| 17245764568 | `Kestrel-WebKit-versus-Chromium` |
| 17244832460 | `Kestrel-Chromium-first-run-screenshot` |

The uploaded **artifact ZIP** for the DMG has SHA256 `6ef9bd1c3cc2c8a0877fdeb13fad5caa533f912a9b39bafff21a7964dcc227f9`; that digest describes the ZIP wrapper only.

The **DMG itself**, `Kestrel-Chromium-1.2.2-arm64.dmg`, has SHA256:

```text
1c399305562f36aff98ad0efbdaa8b24590f4c5bbf492050d8fc84544c8d3214
```

The value was read from the `.sha256` file in the artifact and independently recomputed from the DMG bytes.

## Files changed and regression coverage

Implementation and harness changes in the rehearsal range were confined to:

- `KestrelChromium/ChromiumTabStore.swift` — `automaticAtStart` guard prevents a stale `sampleMedia()` probe from clearing automatic PiP ownership after entry.
- `scripts/session_snapshot.py` and `scripts/tests/test_session_snapshot.py` — pure decoded-archive identity comparison with field-specific errors; 17 local Python tests pass.
- `scripts/test-menu-hierarchy-macos.py` — R1 identity export, R2 mixed replay, R3 four-launch rehearsal, bounded Settings settling retries, realistic-screenshot enforcement.
- `scripts/macos-accessibility.swift` — strict print-control OCR matching and focused print-window containment.
- `scripts/realistic-display.m` — 1x 1920 × 1200 CoreGraphics virtual display for hosted pointer/OCR checks.
- `.github/workflows/macos-desktop-diagnostics.yml` — creates the virtual display, selects its capture index, enforces screenshot dimensions and cleans up the helper.
- Documentation under `docs/`, `ROADMAP.md` and `HANDOFF.md`.

Local checks on `6074aa0`: 17 Python tests passed, `py_compile` passed and `git diff --check` was clean.

## Exclusions, open risks and release blockers

- **No signed distribution.** The package is ad-hoc signed. Developer ID signing, entitlements review, notarisation, stapling and quarantine/Gatekeeper launch are not verified.
- **No signed update.** Sparkle is bundled, but the feed, appcast, staging signature, interrupted update, wrong-signature rejection and recovery with a profile intact remain unverified.
- **No public release.** The preview manifest describes 1.0.4. Publishing still requires an explicitly authorised manual dispatch from `main`.
- **Live provider checks remain opt-in.** The five named Swift skips above are not substituted by CLI transport fixtures.
- **Physical display work remains open.** Frame pacing on physical 60 Hz and ProMotion displays, tab-sidebar main-thread profiling and cold open/close samples are not closed by hosted captures.
- **Narrow layouts remain paused by user direction.** No laptop-size or minimum-width check was run in this rehearsal.
- **Broader compatibility work remains.** The Store matrix passed at `79fad51`; update configuration, recovery fixtures, private tabs, permissions, downloads, navigation, real sites and organisation still need their specific R5 acceptance evidence.

## Rollback instructions for this rehearsal

1. Quit the 1.2.2 candidate.
2. Restore the checksum-verified 1.0.4 preview supplied through `KESTREL_UPGRADE_FROM` to a disposable location; keep the candidate package adjacent for the return pass.
3. Launch 1.0.4 against the same disposable profile/workspace used by the rehearsal.
4. Verify the synthetic pin, bookmark, restoration preference and eligible session. Do not reset the profile to force a pass. Confirm candidate-only unsupported data is preserved for recovery.
5. Return to 1.2.2 and repeat the four-launch sequence before claiming rollback and return again.

## Next task

**R5 · first outstanding compatibility check.** First file: `docs/roadmap/133-137.md`; first action: inventory the update configuration and disposable-fixture recovery path in `docs/roadmap/130-132.md` §1.3.1, then continue in milestone order. Do not use live accounts, publish keys or alter signing/publishing configuration.
