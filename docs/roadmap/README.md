# Implementing the Kestrel roadmap

[Milestone status](../../ROADMAP.md) · [Latest evidence](../../HANDOFF.md) · [Working rules](../../AGENTS.md)

Start with **1.2.4 A**. Pick one unchecked task, reproduce it, change one behaviour and run its focused test. Treat numbered steps and checkboxes in these guides as work instructions. Track actual completion in ROADMAP.md so two copies of the status cannot drift.

| Order | Guide | First deliverable |
|---|---|---|
| 1 | [1.2.4](124.md) | A failing cold-start PiP replay with a passing detected-playback control |
| 2 | [1.2.5 and 1.2.6](125-126.md) | A round-trip fixture and a revoked in-flight MCP read |
| 3 | [1.3.0 through 1.3.2](130-132.md) | A reproducible release report, update test and private session boundary |
| 4 | [1.3.3 through 1.3.7](133-137.md) | Extension compatibility matrix, then everyday browser checks |

## Before editing

1. Read the top of HANDOFF.md. Run the following in the repository root. Preserve unrelated edits. If the local and remote heads differ, inspect `git log --left-right --oneline HEAD...origin/main` before integrating. Never discard work to obtain a clean checkout.

   ```bash
   git status --short --branch
   git fetch origin main
   git log -1 --oneline
   git rev-parse origin/main
   cat VERSION
   ```
2. The starting app version is 1.2.2. Window work planned for 1.2.3 was already verified. Check CHANGELOG.md before changing VERSION. Bump once when implementation of the next app milestone starts. A documentation or test-only change does not need a version bump. Preserve main as the integration branch.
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
swift test --filter 'MediaPreferencesTests|ReadingLayoutTests'
swift test
swift test --package-path .build/checkouts/CefSwift --filter KestrelLifecycleTests
```

Linux cannot validate the Mac UI. After the change is committed and on main, check the push-triggered build and run the focused diagnostics below. Replace the example flags with **one row** from the table. Run separate jobs sequentially for the same revision to avoid workflow concurrency cancellations. If another commit arrives, match by head SHA before attributing results.

```bash
sha=$(git rev-parse HEAD)
gh run list --workflow macos-chromium-build.yml --commit "$sha"
gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f media_only=true
gh run list --workflow macos-desktop-diagnostics.yml --commit "$sha" --json databaseId,headSha,status,createdAt
```

| Name used in guides | Flags for the diagnostics command | What to inspect |
|---|---|---|
| Media | `-f audit_settings=true -f media_only=true` | Kestrel-settings, video-events.json and screenshots |
| Windows | `-f audit_settings=true -f windows_only=true` | Private windows, live moves, splits and image permissions |
| Reading | `-f audit_settings=true -f reading_only=true` | Downloads, sessions, history, zoom, PDF and print |
| Organisation | `-f audit_settings=true -f organisation_only=true` | Groups, workspaces, profiles and crowded rail |
| Full settings | `-f audit_settings=true` | Upgrade, recovery, sleep, media and settings |
| Motion | `-f audit_interactions=true` | Kestrel-motion-and-local-import, Kestrel-sidebar-frames and native Store actions |
| Laptop | `-f audit_interactions=true -f laptop_only=true` | Actual geometry at each requested size |
| Migration | `-f audit_interactions=true -f migration_only=true` | Transfer, offline recovery and extension lifecycle |
| Signed | `-f audit_interactions=true -f signed_import=true` | Signed fixture ID, access and companion |
| Store | `-f extension_matrix=true` | Kestrel-extension-matrix |
| Blocking | `-f adblock_sites=true` | Paired site loads and failures |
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

- [ ] Add a regression that fails before the change. Preserve the old passing control. Never make a failing test pass by dropping a case, extending a delay or weakening a privacy check.
- [ ] Commit small changes with explicit paths. Check `git diff --cached --check` and `git diff --cached --stat` first. Verify the pushed SHA with `git ls-remote origin refs/heads/main`. Keep release publication separate.
- [ ] Record results in HANDOFF.md using the form below. Add timing or resource evidence to OPTIMISATION_LOG.md and user-visible changes to CHANGELOG.md. Link the evidence from the milestone. If blocked, leave it open and name the smallest missing experiment.
- [ ] If a change loses data or crosses a profile boundary, stop the rollout. Disable the new path, preserve the failing fixture and revert the isolated change through a reviewed commit. Check stored-data compatibility before reverting a schema change.

```text
Task and commit
Baseline and failing reproduction
Files and behaviour changed
OS, Xcode, Chromium, display and profile setup
Command, run URL, artifact and exact test name
Expected / observed / skipped
Rollback and next unchecked step
```
