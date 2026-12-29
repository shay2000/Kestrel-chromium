# Start here for the next Kestrel task

See the [hosted test map](RUNNERS.md) for runner inputs, assertions and gaps by milestone.
**Published preview** — [1.2.5 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.5-chromium-preview.1) uses `3587afa`. See [release evidence](../../HANDOFF.md#125-preview-1). For a future release, pin a fresh passing build and compare it against 1.2.5 in the read-only rehearsal. Keep publication separate from testing.

**Physical diagnostic run** — Use [Debug → Mac Diagnostics…](../../README.md#mac-diagnostics) in 1.2.5 Preview 1. Choose Full in an ordinary full-screen browser for one file. Check revision and outcome before comparing reports. Inspect `trace.selections` for two cold selections with both `createEndMS` and `requestMS`, plus six warm `reuseMS` values. The request is the first observed Chromium main-frame navigation callback after creation. Keep missing stages unknown. Separate `sampleLeft` and `sampleRight` from real `tabs` and `assistant` in `trace.panels`. Display-link gaps measure callbacks. Actual presented frames still need optical or recording evidence. Review settled Automatic states and mismatch counts before using the final discharge window. Never commit a user report.

**Performance and UI priority** — [1.2.5 measurements](../../OPTIMISATION_LOG.md) showed slower warm switching in all three 100-tab pairs, mixed 50-tab timings and faster 200-tab switches. For the next comparison, use `compare_tabs` and `baseline_run=52426835543`. Rotate tab counts so 50 no longer runs first every time. Measure shortcut delivery, browser reuse and the two page callbacks separately before changing presentation. Keep two lazy loads and six warm switches per launch. Repeat with the build order reversed. Check all three sizes, background tab menus, groups and workspace dots. Use the physical trace for the delay before the first page request.

**Power replay** — Run `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f power_only=true`. Check the Kestrel-settings artifact for animation samples, Ultra after restart, full-screen cadence, form protection and recovery on Automatic. Physical ProMotion cadence (120 → 30 → 120 Hz), 31-tab sleep, six workload stages and 50/100/200-tab warm switches already passed at `575a356`; see the [physical ProMotion report](../PROMOTION_POWER_2026-12-23.md). Still on a physical MacBook: select Automatic and check the active mode after unplugging, toggling macOS Low Power Mode and reconnecting, and run **Battery · 30 min** or `python3 scripts/measure-battery-macos.py --minutes 30` unplugged for each profile with the same brightness, pages and workload. Keep battery estimates separate from hosted CPU results.

**Next extension task** — The specific-site dialog passed validation, add, restart, edit, cancellation and removal. The [hosted policy check](https://github.com/shay2000/Kestrel-chromium/actions/runs/52140946678/artifacts/17990350198) disabled and restored Translate across restarts. Next verify mandatory policy on a managed Mac. Keep the hosted test on the dedicated com.shayprasad.Kestrel.policy domain. The native dropdown and previously loaded tabs matched Chromium on return and reload. [Matching Store versions and host permission enforcement](133-137.md#site-access--27-december-2026) passed on fresh pages using the manager API. [Site exceptions](133-137.md#c-actions-updates-and-filtering) passed through both bundled popups on local origins. An unsupported banner stayed untouched. Eight public pages passed forward and reverse scrolling in both filtering modes. Keep the Guardian outside the scroll suite. Do not accept legal terms to complete a scroll test. [Custom shortcut changes](https://github.com/shay2000/Kestrel-chromium/actions/runs/51880143147) passed in the address bar and editable page across restart. Preserve the [live icon and badge checks](133-137.md#c-actions-updates-and-filtering) in Signed Migration, including the A → B → A screenshots, full screen, menu after unpinning and restart, same-window targeting, disable and uninstall. Keep companion registration on disposable hosted Macs only. Keep the packaged private-window agent replay deferred and narrow and laptop checks paused.

Use [ROADMAP.md](../../ROADMAP.md) for milestone status and [HANDOFF.md](../../HANDOFF.md) for the last verified revision. The numbered guides describe the full design, including work already completed. Use the queue below to choose the next change.

## Choose one target

| Order | Deliverable | Primary file | Evidence needed |
|---|---|---|---|
| R1 | Compare saved and restored session identities | `scripts/test-menu-hierarchy-macos.py` | **Passed** at `19bb0f7`: [Reading run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50283968392), all three events and relaunch screenshots checked |
| R2 | Recover a mixed session while excluding private state | Same script, separate scenario | **Passed** at `7c38e07`: [Reading run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50294548172), `mixed_ordinary_passed` and `mixed_session_passed`, private marker absent and partial download incomplete |
| R3 | Prove upgrade, rollback and return preserve data | Same script, `upgrade_checks` | **Passed** at `6074aa0`: [Full settings run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313), eight stages across restore and opt-out modes, `upgrade_rehearsal_passed` |
| R4 | Rehearse the candidate and list remaining release blockers | [Release rehearsal report](../RELEASE_REHEARSAL_2026-12-18.md) | **Passed** at `6074aa0`: [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667) and [diagnostic](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) share the SHA; 682 tests, five named skips, zero failures, DMG checksum verified |
| R5 | Exercise packaged profile recovery | [Update inventory](../UPDATE_CONFIGURATION_2026-12-18.md), [1.3.1–1.3.2](130-132.md) and [1.3.3–1.3.7](133-137.md) | Store matrix passed at `79fad51`. [Disposable installer tests](https://github.com/shay2000/Kestrel-chromium/actions/runs/50427719888) passed at `f9de239`. [Packaged recovery passed](#r5-archive-recovery). |

Read the latest handoff before choosing a row. If a row has passing evidence, move forward. If it failed, reproduce that failure first. When only external hardware, credentials or approval are missing, record exactly what remains and continue with an independent check. Keep incomplete milestone boxes open.

## Recovery regression check · 19 December 2026

[Reading at `a33a24b`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414593267) passed with [79 screenshots and a clean result.json](https://github.com/shay2000/Kestrel-chromium/actions/runs/50414593267/artifacts/17279708617). The session comparison rejects malformed sidebar and split orientation flags. The log confirms clean and crash identity, 200 restored pages, four ordinary pages and one pin in mixed recovery, an absent private marker and an incomplete partial transfer.

All 16 Reading cases passed. Earlier runner screenshots showed [missing OCR labels](https://github.com/shay2000/Kestrel-chromium/actions/runs/50406393307), [Connections already selected](https://github.com/shay2000/Kestrel-chromium/actions/runs/50409304919) and [a late Save sheet](https://github.com/shay2000/Kestrel-chromium/actions/runs/50411585257). The audit now retries small labels on a crop, recognises a restored Connections panel and waits for Save without repeating the PDF click. It still checks the actual image requests, revoked grant and saved PDF contents.

## R1 · Compare identity across relaunch

**Verified 18 December 2026** at `19bb0f7` in [run 50283968392](https://github.com/shay2000/Kestrel-chromium/actions/runs/50283968392): `session_recovery_passed`, `session_identity_passed` (clean 3, crash 2) and `full_session_recovery_passed` all appear in the log; `result.json` is clean and both relaunch screenshots show the expected pages. The expanded local Python suite now passes 17 tests at `6074aa0`.

**First edit** — locate `def session_checks(self)` and its nested `expect_count`. Keep the existing duplicate cleanup, undo, clean quit, forced quit and 200-page controls. The first fixture intentionally uses the same address three times. Never use the address alone as identity.

1. Add a pure comparison function in `scripts/session_snapshot.py` and test it in `scripts/tests/test_session_snapshot.py`. Import it in the menu audit using the same local module pattern as `loopback_fixture`. It should take two decoded session dictionaries. Keep AppKit, subprocess calls and preference access outside this function. Give each mismatch a field-specific error without logging URLs or the whole archive.
2. Start with a fixture containing two different UUIDs at the same eligible address. Select the second UUID. An identical snapshot must pass. **Each** of these changes must fail independently even when the count stays at two — swap the IDs, replace one ID, duplicate one ID, change only the selection, or change only one destination. Check the selected ID exists. For this fixture there are no selected pins.
3. Read `kestrel.tabs.session.v1` using the existing `seed-macos-preferences.swift --export` call pattern. Decode the bytes and return a snapshot from the count check. Preserve its expected-count assertion. On a new export, wait with a bounded timeout for the intended edit to reach disk. A stale file or missing key is a failure.
4. Save the actual three-page snapshot after Undo Cleanup. Compare it with the snapshot after clean relaunch. Close a tab, confirm two pages have been saved, then save **that** snapshot before the existing guarded termination. Compare it to the two pages after restart. Never seed preferences between termination and verification.
5. Keep `session_recovery_passed` and `full_session_recovery_passed`. Add a separate event such as `session_identity_passed` only after both comparisons pass. Include clean and crash counts. Verify all three events in the Reading job log. The workflow uploads result.json and screenshots but does not currently include events.json in Kestrel-settings. A persisted snapshot alone cannot prove the UI loaded it. Retain the screen captures and check actual visible selection separately in R2.

**If the comparison fails**, first check fixture timing and which app launched. Then trace `scheduleSessionSave`, `flushSession` and the call to `BrowserSession.restore` in [ChromiumTabStore.swift](../../KestrelChromium/ChromiumTabStore.swift). Check [BrowserSession.swift](../../KestrelChromium/BrowserSession.swift) for filtering and trimming. Reproduce any app defect in [BrowserSessionTests.swift](../../Tests/KestrelWebKitTests/BrowserSessionTests.swift) before changing Swift. Existing tests already cover 0/1/199/200/201 pages, byte limits, an active three-pane split, missing members and corrupt records.

## R2 · Recover a mixed session

**Verified 18 December 2026** at `7c38e07` in [run 50294548172](https://github.com/shay2000/Kestrel-chromium/actions/runs/50294548172): `mixed_ordinary_passed` and `mixed_session_passed` appear in the log; `result.json` is clean; before/after screenshots show the ordinary split and selected right pane, with no private window or completed transfer. Exact AX labels were replaced with prefix matching because page titles replace seeded host names after navigation.

Add a separate replay so R1 remains a control. Build it in two steps. Run the ordinary case before adding private browsing and the interrupted download.

1. Seed a disposable Personal profile with one separately archived pin, two grouped ordinary pages and two other ordinary pages in a split. Use distinct stable UUIDs and eligible HTTPS example addresses. Select the right pane, set a 0.63 divider and record sidebar visibility. Inspect `BrowserSession.Page`, `BrowserSession.Pair`, `TabGroup` and `PinnedTabArchive` in [TabModel.swift](../../KestrelWebKit/TabModel.swift) and BrowserSession.swift for the actual fields. The session stores ordinary pages and references pins by ID. Keep group members separate from split members.
2. Compare ordered IDs and addresses, selection, group ID/name/collapse state, split members and orientation, divider fraction, sidebar and pin identity. Compare decoded values, allowing a small documented floating-point tolerance for the divider. Check live tab selection and both visible panes through the existing accessibility helper. Missing, duplicated or dangling references fail.
3. Reuse the local server patterns in `reading_checks → isolation` and `download_checks`. Open a private page containing a unique synthetic marker. Start a throttled ordinary download. Wait for positive evidence of a partial transfer and a flushed ordinary session before terminating the app. Use a server barrier to prevent early completion. Loopback URLs are deliberately excluded from ordinary session restore.
4. Use only the isolated runner process. Preserve the existing executable and PID check immediately before termination. Abort if identity changes. Never target a browser by process name or use a personal profile. Release fixture waiters and close the server on failure.
5. After relaunch, repeat the ordinary assertions. Check restored windows, ordinary history and exported preferences for the private marker. Inspect history after a clean shutdown as in `isolation`. A missing database or failed export cannot prove absence. Confirm a partial file is never reported complete. If resuming or retrying, compare final bytes with the fixture digest. Keep opt-out and external-launch controls separate.

**Pass** when the mixed replay records all assertions and captures before/after UI evidence. Report an unsupported resume path separately. Keep the 200-page, 512 KiB and 2,048-byte address bounds and existing sensitive-address exclusions.

## R3 · Verify four actual launches

**Verified 18 December 2026** at `6074aa0` in [run 50336900313](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313): eight `upgrade_stage_passed` events cover previous → candidate → previous → candidate twice. `upgrade_restore_passed`, `upgrade_optout_passed` and `upgrade_rehearsal_passed` are present, all eight stage screenshots are 1920 × 1200, and `result.json` is clean.

Run `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f upgrade_only=true` for the checksum-verified 1.2.5 preview. Full settings keeps the 1.0.4 baseline. Require the two named bundles, eight `upgrade_stage_passed` events and `upgrade_rehearsal_passed`. The focused job fails if the verified preview is unavailable.

| Stage | Launch | Verify before moving on |
|---|---|---|
| Baseline | Previous preview | Confirm actual path, bundle ID and version. Save synthetic pin UUID, address, title and restoration preference. |
| Upgrade | Candidate | Verify original values before editing. Change one bookmark and keep a second profile unchanged. |
| Rollback | Previous preview | Verify compatible values survive. Preserve unsupported data for recovery. Never reset the profile to make the comparison pass. |
| Return | Candidate | Verify the edited bookmark, pin identity, profile separation and eligible session. Repeat separately with restoration disabled throughout. |

Retain the current media preference check. The existing upgrade step explicitly enables restoration, so it cannot prove opt-out survives. Record one result per launch and one final success event. Missing baseline, unexpected bundle, invalid checksum, skipped stage or lost data leaves the task open. Never publish a release from this rehearsal.

## R4 and R5 · Decide what can ship

**R4 passed** in [the release rehearsal report](../RELEASE_REHEARSAL_2026-12-18.md). Candidate `6074aa0` has matching [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667) and [Full settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336900313) runs, 682 tests with the same five named skips and zero failures, 178 screenshots at 1920 × 1200, artifact IDs and a recomputed DMG checksum. The previous verified build had 677 passes; no Swift test file changed in that range, so the difference is test-discovery count movement rather than added Swift coverage. The report records ad-hoc signing only and leaves Developer ID, notarisation, Gatekeeper and signed updates explicitly open.

### R5 archive recovery

[Six archive scenarios](../UPDATE_CONFIGURATION_2026-12-18.md#disposable-archive-rehearsal--19-december-2026) passed. Sparkle accepted a signed ZIP with the wrong advertised length and a same-name app with the wrong ID. Keep the metadata checks in the build. The profile marker belongs to a small test app.

[Generated appcast ordering](../UPDATE_CONFIGURATION_2026-12-18.md#generated-feed-ordering) passed at `ff59c0f`. Keep the 19 hosted checks.

[Packaged recovery](https://github.com/shay2000/Kestrel-chromium/actions/runs/50485142123) passed at `c7ea69e` on 19 December 2026. Repeat with `gh workflow run macos-recovery.yml --ref main`. The runner builds baseline `3c90eee` and the workflow revision. `scripts/packaged_recovery.py` stages copies with a unique test identifier, synthetic version numbers, a loopback feed and an ephemeral signing key. Keep the ArchiveProbe allowlist intact.

Check `packaged_identity_guard_passed` for rejection of the wrong expected ID and `packaged_no_update_passed` for no update on the installed version. Require seven `packaged_profile_passed` events in order — original, interrupted download, tampered payload, interrupted extraction, upgraded, manual rollback and return. Each launch verifies the signed app seal, executable digest, profile root, seeded bookmark, tab IDs, split layout and live right-pane selection. A failure before installation must leave the baseline launchable. Never reseed between stages.

The extraction test stops the disposable driver before replacement. It does not simulate power loss during the filesystem swap. Rollback restores the previous app manually and leaves the same profile in place. Production signing, notarisation and the public update feed remain separate [distribution checks](130-132.md).

## Work requiring a different environment or decision

| Earlier item | What is already established | Next evidence |
|---|---|---|
| 1.2.4 A | Cold-start PiP passed | Reopen only for a demonstrated regression. |
| 1.2.4 B | Two layout experiments were reverted after mixed results | Profile cold and warm slides on physical 60 Hz and ProMotion displays. See the [timing log](../../OPTIMISATION_LOG.md). |
| Narrow layouts | Paused by user direction | Leave laptop and minimum-width checks paused until resumed. |
| 1.2.5 | Local transfer and seven synthetic sync tests passed | Keep uploads disabled. Follow [recovery and custody requirements](../FOLLOW_UP_RESEARCH.md) before handling real data. |
| 1.2.6 | Private-window UI revocation and suspended loopback reads passed separately | Combine a pending proposal and suspended read with a real private-window switch. Verify signed-in WorkBuddy separately on an authorised disposable account. |

## Verify and hand off

Run from the repository root. Start with `git status --short --branch`, `git fetch origin main` and `git log --left-right --oneline HEAD...origin/main`. Preserve unrelated changes. Use [the command guide](README.md) for build setup, runner selection and artifact retrieval.

```bash
python3 -m unittest discover -s scripts/tests
python3 -m py_compile scripts/test-menu-hierarchy-macos.py
git diff --check
```

On macOS after the pinned build, run `swift test --filter 'BrowserSessionTests|BrowserWindowsTests|WorkspaceTests|ProfileTests'`. Check that the intended tests ran. Linux checks cannot verify the Mac app.

After pushing the intended code to main, verify the remote SHA before dispatch. Run one applicable diagnostic at a time.

| Task | Command |
|---|---|
| R1 and R2 | `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f reading_only=true` |
| Private-window controls | `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f windows_only=true` |
| R3 | `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true` |
| R5 Store matrix | `gh workflow run macos-desktop-diagnostics.yml --ref main -f extension_matrix=true` |

Match the run’s `headSha` to the code commit. Inspect `Kestrel-settings/result.json`, screenshots and the relevant log events. Record any skipped or failed check. If a required event is absent, find the dispatch condition or early return before retrying. Never weaken an assertion to obtain a green run.

For R1, set `run_id` to the Reading run ID. Confirm all three event names appear in the output and inspect the clean and crash relaunch screenshots. If log download fails, use the Actions job page.

```bash
gh run view "$run_id" --json headSha,conclusion,url
gh run view "$run_id" --log | grep -E 'session_identity_passed|session_recovery_passed|full_session_recovery_passed'
evidence=$(mktemp -d)
gh run download "$run_id" -n Kestrel-settings -D "$evidence"
find "$evidence" -name result.json -o -name '*session*relaunch*'
```

Update the starting task here and milestone status in ROADMAP.md after each verified change. Keep one short HANDOFF.md with the latest build, open limits and links. Store detailed results in a dated report under `docs/` using this format.

```text
Task ID and tested SHA
Expected result and actual observation
Files changed and regression test names
Run URL, artifact, event names and skipped checks
Remaining risk or exact blocker
Next task ID, first file and first action
```
