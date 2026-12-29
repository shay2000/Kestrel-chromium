# Implementing the Kestrel roadmap

[Milestone status](../../ROADMAP.md) · [Latest evidence](../../HANDOFF.md) · [Working rules](../../AGENTS.md)

Start with [the next executable task](NEXT.md). Use the short queue to choose the next action and the guides below for details. A historical unchecked step in a guide may already have passing evidence in the handoff. Keep milestone status in ROADMAP.md.

| Guide | Use it for |
|---|---|
| [1.2.4](124.md) | Physical panel timing. Cold-start PiP passed. Narrow layouts remain paused. |
| [1.2.5 and 1.2.6](125-126.md) | Sync design limits and outstanding combined agent checks |
| [1.3.0 through 1.3.2](130-132.md) | Session recovery, rollback, delivery and private tabs |
| [1.3.3 through 1.3.7](133-137.md) | Extensions, downloads, navigation, accessibility and organisation |

For the bundled extension and local MV3 comparison, run `gh workflow run extension-reference.yml --ref main`. Check all four groups in the job log. The Store replay separately copies the installed versions into temporary profiles on the same hosted Mac. Only the extension files are reused. Do not transfer profiles, sign in, or upload Store packages.

## Before editing

1. Read the top of HANDOFF.md. Run the following in the repository root. Preserve unrelated edits. If the local and remote heads differ, inspect `git log --left-right --oneline HEAD...origin/main` before integrating. Never discard work to obtain a clean checkout.

   ```bash
   git status --short --branch
   git fetch origin main
   git log -1 --oneline
   git rev-parse origin/main
   cat VERSION
   ```
2. Use `VERSION` and the current handoff for the tested app version. Check CHANGELOG.md before changing VERSION. Bump once when implementation of the next app milestone starts. A documentation or test-only change does not need a version bump. Preserve main as the integration branch.
3. `KestrelChromium/` contains the shipping CEF implementation. `KestrelWebKit/` contains shared SwiftUI views and historical code. Check `Package.swift` for target membership before editing a similarly named file. Never edit generated files under `.build` as the permanent fix. Keep CEF changes in reviewed patches and test on a clean checkout.
4. Use only disposable profiles and synthetic data. The desktop scripts can terminate running Kestrel processes, modify settings or replace fixtures. Run them on isolated macOS runners. No live credentials, personal browsing data or production signing keys in fixtures or logs. Keep password work deferred.

## Test commands

Local checks from the root, where applicable. Compare the number of tests run against the intended case. A filter that matches zero tests gives no evidence.

```bash
git diff --check
python3 -m py_compile scripts/macos-interaction-audit.py scripts/test-menu-hierarchy-macos.py
python3 -m unittest discover -s scripts/tests
bash scripts/test-cef-bundle.sh
node --test scripts/test-video-policy.mjs
```

On a Mac with Xcode, build first so the pinned dependency is patched. Substitute the filter printed in the task for the example. Use the full suite before closing a milestone.

```bash
./build.sh release
swift test --filter 'BrowserSessionTests|BrowserWindowsTests|WorkspaceTests|ProfileTests'
swift test
swift test --package-path .build/checkouts/CefSwift --filter KestrelLifecycleTests
```

Linux cannot validate the Mac UI. After the change is committed and on main, check the push-triggered build and run the focused diagnostics below. Replace the example flags with **one row** from the table. Each manually dispatched desktop check has its own concurrency group. Match the run ID and revision when several checks overlap. If another commit arrives, match by head SHA before attributing results.

```bash
sha=$(git rev-parse HEAD)
gh run list --workflow macos-chromium-build.yml --commit "$sha"
gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f media_only=true
gh run list --workflow macos-desktop-diagnostics.yml --commit "$sha" --json databaseId,headSha,status,createdAt
```

| Name used in guides | Flags for the diagnostics command | What to inspect |
|---|---|---|
| Media | `-f audit_settings=true -f media_only=true` | Kestrel-settings, video-events.json and screenshots |
| Everyday | `-f audit_settings=true -f everyday_only=true` | Full-screen redirects, draft and form history, five download hashes after restart including changed content, picker cancellation and single and paired Unicode uploads |
| Desktop UI | `-f audit_settings=true -f shelf_only=true` | Native full screen, shelf focus, panel handles, split geometry and private isolation |
| Windows | `-f audit_settings=true -f windows_only=true` | Private windows, live moves, splits and image permissions |
| Reading | `-f audit_settings=true -f reading_only=true` | Downloads, sessions, history, zoom, PDF and print |
| Organisation | `-f audit_settings=true -f organisation_only=true` | Groups, full-screen workspace dot clicks and swipes, profiles and crowded rail |
| Full settings | `-f audit_settings=true` | Upgrade, recovery, sleep, media and settings |
| Motion | `-f audit_interactions=true` | Kestrel-motion-and-local-import, Kestrel-sidebar-frames and native Store actions |
| Laptop (paused) | `-f audit_interactions=true -f laptop_only=true` | Actual geometry at each requested size |
| Migration | `-f audit_interactions=true -f migration_only=true` | Transfer, offline recovery and extension lifecycle |
| Signed Migration | `-f audit_interactions=true -f signed_import=true -f migration_only=true` | Signed fixture ID, five closed targets, profile isolation, idle worker restart, signed update grants, managed files, uninstall and companion |
| Store | `-f extension_matrix=true` | Kestrel-extension-matrix for Kestrel UI results. Inspect the separate Chromium replay step for vendor comparisons |
| Blocking | `-f adblock_sites=true` | Full-screen site loads, article and Back, ProseMirror input and Undo, public WebM playback |
| Consent | `-f cookie_banners=true` | Consent choice and disable behaviour |
| Clients | `-f audit_clients=true` | Tool discovery, grant denial and revocation |
| WorkBuddy | `-f workbuddy_desktop=true` | Pre-login desktop inspection only |
| Menus | `-f audit_full_menus=true` | Kestrel-full-menu-visual-audit, both result files and layout summaries |
| Benchmark | `-f compare_ardia=true` | Kestrel-Ardia-benchmark, same-runner measurements |

Use Bash for the following snippet. Use the run ID from the matching row. Check failure logs before retrying. A failed run may still have useful artifacts.

```bash
read -r -p 'Run ID: ' run_id
gh run view "$run_id" --json headSha,status,conclusion,url
gh run watch "$run_id" --exit-status
gh run view "$run_id" --log-failed
gh api "repos/{owner}/{repo}/actions/runs/$run_id/artifacts" --jq '.artifacts[].name'
```

Download only the artifact needed into a new temporary directory with `gh run download "$run_id" -n Kestrel-settings -D "$(mktemp -d)"` or use the run page. Replace the artifact name for other suites. Inspect assertions, screenshots and observed state. A job can pass with skipped paths. Report those separately.

## Finish one task

- [ ] For a bug fix, add a regression that fails before the fix. For a coverage gap, prove a deliberately incorrect fixture fails and the valid control passes. Preserve the old passing control. Never make a failing test pass by dropping a case, extending a delay or weakening a privacy check.
- [ ] Commit small changes with explicit paths. Check `git diff --cached --check` and `git diff --cached --stat` first. Verify the pushed SHA with `git ls-remote origin refs/heads/main`. Keep release publication separate.
- [ ] Keep the latest status in HANDOFF.md and link to the detailed results in a dated report under `docs/`. Add timing or resource evidence to OPTIMISATION_LOG.md and user-visible changes to CHANGELOG.md. Link the evidence from the milestone. If blocked, leave it open and name the smallest missing experiment.
- [ ] If a change loses data or crosses a profile boundary, stop the rollout. Disable the new path, preserve the failing fixture and revert the isolated change through a reviewed commit. Check stored-data compatibility before reverting a schema change.

Use the [evidence template](NEXT.md#verify-and-hand-off) for each completed check.
