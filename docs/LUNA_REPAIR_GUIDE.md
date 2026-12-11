# Kestrel Chromium repair guide

Start with **01**. Work on one numbered task per commit. Each task gives the setup, change and observable result. Use the Chromium review branch `audit/motion-and-extension-install` at `5ddef23` as the baseline. Read `AGENTS.md` and check `git status --short` before editing. Keep unrelated changes intact.

## What Luna reviewed

The [September review](../archive/development/VISUALS_PASSTHROUGH.md#findings) combines three Luna inspections and subsequent implementation notes. Compare its [status table](../archive/development/VISUALS_PASSTHROUGH.md#implementation-and-verification-status--28-september-2026) and [later shelf experiment](../archive/development/VISUALS_PASSTHROUGH.md#bookmark-shelf-runtime-follow-up--28-september-2026) with the [December Chromium audit](USER_FLOW_AND_ARDIA_AUDIT_2026-12-11.md). The old review covered a different build. The numbered proposals below are new recommendations. Ardia 0.2.50 provides a visual reference only.

| Luna IDs | What happened | What to do now |
| --- | --- | --- |
| NT-01 | A partial final bookmark under a fade was intentional. Synthetic scrolling never proved the last item reachable. | Run 05 before editing the shelf. |
| NT-02–05 | New Tab emphasis, favicon sizing, Attach heading and pinned menu emphasis were adjusted. | Check narrow and expanded rails, Attach and right-click menus in 04 and 06. |
| SET-01–04 | Helper text, wrapped disclosures, tint and provider tiles were revised. | Check all seven current pages in 06. The old five-page count is obsolete. |
| SET-05 and AST-07 | Native title band and Window menu were retained. | Leave system geometry alone unless a reproducible overlap blocks input. |
| AST-01 and AST-05 | Saved chats were grouped. | Check both menu entry points in 01. |
| AST-02–04 | Provider selection, composer and header were restyled. | Preserve draft, focus and attachment during 03 and 06. |
| AST-06 | The explanation was shortened. Chromium still displays a static import hint. | Implement the direct route in 02. |

## 01 · Fix the evidence before changing menu commands

[Run 48801289114](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114/artifacts/16532956708) opened 8/8 Kestrel and 22/22 Ardia menu-bar submenus. The driver sent 46 and 91 leaf clicks. It skipped another 30 and 19 commands that appeared enabled during inventory. Start with the [49 exact paths](MENU_RETEST_2026-12-11.csv). The CSV preserves the original result. Update only the last two columns with the new outcome and evidence path.

1. In [run_audit](../scripts/test-menu-hierarchy-macos.py#L655), save the heading names from the inventory before closing the app. The current result queries a stopped process and returns an empty list. Compare the saved names with the one-component menu paths.
2. In [menu_click_path](../scripts/macos-accessibility.swift#L314), distinguish an explicit false AXEnabled value from an absent attribute or read error. Record the raw value, active window title and target path. Reopen once on a missing value. Report an unresolved read as a test error. Never force a disabled command.
3. In [activate_all](../scripts/test-menu-hierarchy-macos.py#L497), run the fixtures below independently. Cancel any open menu, dismiss the previous sheet, activate the browser, ensure a document window is key and wait for the fixture to be ready. Reopen the path by title. Rebuild the fixture once if the target changed state. Save both attempts. Run window-changing commands and Quit last.
4. Capture a before and after screenshot and check the expected effect. A live process after a pointer event proves only that the process survived. Keep separate counts for verified effects, clicks without confirmed effects, disabled, excluded and failed. Fail the fixture if a required effect is missing.

| Fixture | Action and required effect |
| --- | --- |
| Eight distinct local documents A–H | Select 1 through 8 and Last. Check the displayed document for each. From B, Next shows C and Previous returns to B. Close H and reopen it. |
| Two loaded tabs | Move one left and the other right. Confirm both headings. Drag the divider, equalise within one point, then separate and confirm both tabs remain. |
| Local page A linking to B | Navigate A → B, Back → A, Forward → B. Reload and check a new fixture request. Find a unique word and close Find. Focus Address Bar and verify keyboard focus. |
| Editable local field containing synthetic text | Select All, Copy, Cut, Paste, Undo and Redo. Check the field after each edit. Use plain text for Ardia’s spelling and substitutions menus. Record unavailable system services separately. |
| Normal document with no sheet | Open About and Settings separately, verify each window title, then close it. For zoom and tiling compare window or document geometry and restore before the next case. Record system restrictions. |
| Disposable chats with 0, 1, 5, 6 and 12 distinct titles | Open Chats from the menu bar and the rail. Expect 12 to group as 5/5/2. Select each saved title, verify the matching transcript, then test New Chat last. |

Keep OS launches, credential access, sharing and external handoffs separate. Do not change app enablement to raise coverage. If a command remains unavailable, record its preconditions and the actual AX value. Report remaining gaps explicitly.

## 02 · Make local extension import discoverable

**Reproduce.** Open Extensions. The Store command works. The final line describing local packages is static text. Ardia exposes Add Extension directly. Kestrel already has a working permission review, so reuse it.

1. Replace only the [static Text](../KestrelWebKit/KestrelCommands.swift#L186) with a button named “Import from Mac…”. Keep Manage Extensions and Open Chrome Web Store unchanged.
2. Use SwiftUI’s openSettings environment action. Pass a one-use request through the shared [AppSettings](../KestrelWebKit/AppSettings.swift#L91) instance used by [the Settings scene](../KestrelChromium/KestrelChromiumApp.swift#L302). Use an optional published UUID with no persistence. Assign a new UUID before opening Settings.
3. In [SettingsView](../KestrelWebKit/SettingsView.swift#L158), consume a pending UUID on appearance and on change so an already open window also works. Set selectedPage to .extensions, clear the request and bring Settings forward. Keep Page private. Ordinary Settings opens must not redirect later.
4. If imports are off, focus “Allow WebExtension imports” and leave it off. If on, focus “Import WebExtension…”. Reuse the existing picker and approval path. Do not enable imports, approve permissions or restart automatically.
5. Extend [test_import](../scripts/macos-interaction-audit.py#L198). Try a closed Settings window, then one already showing Privacy, then repeat the command. Require one Settings window and OCR “Manage WebExtension support” every time. Cancel the picker and permission sheet separately. Verify no installation. Retry with the sample ZIP. Approval stays disabled until both storage and the site are selected. Relaunch and verify the content script.

**Pass** when the menu reaches the correct page in one click and normal Settings navigation still works. Recheck Google Translate and Dark Reader through the native Store workflow. Google owns the “Switch to Chrome” banner. Keep its dismissal in test code and leave the Store page intact.

## 03 · Diagnose the Assistant jump and verify Reduce Motion

1. Run [test_motion](../scripts/macos-interaction-audit.py#L145) on a loaded local page. Capture three open/close cycles with Command-E, then repeat from the toolbar and Assistant menu. Save frames with timestamps. Compare the page’s right edge and sidebar’s left edge from first movement to rest.
2. Check [the menu animation](../KestrelWebKit/KestrelCommands.swift#L131), [conditional width](../KestrelWebKit/ContentView.swift#L148), [sidebar insertion](../KestrelWebKit/ContentView.swift#L343) and [motion override](../KestrelWebKit/ContentView.swift#L379). A 0.22-second animation and move/opacity transition already exist. If frames are missing across the entire transition, repeat capture before blaming layout.
3. If only one entry point jumps, trace its call to AssistantChatLauncher.toggle and align its animation transaction with the menu. If the page snaps while the panel slides, test a trailing clipped container whose reserved width animates between zero and the chosen width. Keep the inner panel at its chosen width. Drive the handle and panel together. Disable hit testing and accessibility while hidden. Keep drag resizing immediate. Avoid a second animation on the entire browser.
4. On a disposable Mac record the current Accessibility → Display → Reduce motion setting. Enable it, confirm the app observes the change, repeat the same actions and restore the original setting even on failure. Check the tab rail and Command-T search too.

**Pass** when normal captures show intermediate positions without a blank page or final snap, reduced mode has no sliding, and the final widths agree within one point. Resize, toggle quickly and reopen. Verify one composer, retained unsent text and attachment, working page clicks and Escape dismissal of search. Never send the draft. Record inconclusive captures as such.

## 04 · Distinguish compact tabs with the same icon

1. Open three local pages titled Alpha, Beta and Gamma with the same favicon at 780 × 620. Hover each tab, focus using the keyboard, then switch tabs. Record whether a user can identify each before selecting it.
2. [TabRowView](../KestrelWebKit/ContentView.swift#L1817) already supplies a title tooltip and accessibility label. Do not duplicate them. If identification remains slow, prototype a single title preview anchored beside the hovered or focused compact row. Use the existing displayTitle, limit to one line, keep the preview inside the window and let pointer events pass through. Clear it on exit, drag, menu opening and tab closure.
3. Repeat with a split pair and pinned tiles. Preserve [context menus and dragging](../KestrelWebKit/ContentView.swift#L1458). If the preview obscures page input or duplicates the native tooltip, discard the prototype and document the trade-off.

**Pass** when each tab can be identified before selection, hover causes no layout shift, keyboard and pointer selection agree and the expanded rail still shows titles. Ardia’s wider labeled rail is an alternative design, not a width requirement.

## 05 · Prove bookmark overflow works

Import 12 local bookmarks named B01 through B12 with distinct URLs in a disposable profile. Capture the narrow shelf. Hover directly over a pill and use a horizontal trackpad gesture. Record the first and last visible labels and their x coordinates. Reach B12, open it, check its URL, return and scroll back to B01. Repeat with keyboard navigation and with the shelf short enough to fit.

If automation shows no movement, try the same gesture on a known working horizontal scroll view. If both fail, report an input limitation. If only the shelf fails, inspect [FadingHorizontalScroll](../KestrelWebKit/ContentView.swift#L2635) and [BookmarkShelf](../KestrelWebKit/ContentView.swift#L2696). Check content width versus viewport and whether an overlay intercepts input. Fix only the reproduced cause. Keep the 18-point fade, 36-point pill height and 8-point spacing. The shared scroller also serves attachment chips, so repeat with many attachments.

**Pass** when the final bookmark becomes fully visible and opens the right destination, the fade disappears at the reached end and a short shelf shows no fade. Accessibility enumeration alone cannot prove this.

## 06 · Check spacing and Settings controls

Extend [capture_settings](../scripts/test-menu-hierarchy-macos.py#L311) in a disposable profile. Keep the OCR subtitle check. Record each control by page, section, role and label. Scroll until the last section is visible, expand every disclosure, open each picker and include newly exposed controls. For each reversible change record the original value, change it once, check the effect, restore it and verify the restoration. Use synthetic data. Record unavailable account, hardware or external actions separately.

| Page | Minimum exercise and expected result |
| --- | --- |
| General | Switch Light and Dark, transparency, reply location and search engine. Reopen to verify persistence before restoring. Cancel bookmark import and check the shelf remains unchanged. |
| About me | Save synthetic details, reopen, cancel Clear details and verify the draft survives. Keep real personal data out of evidence. |
| Shortcuts | Filter, record a free chord, test it, cancel a second edit with Escape, reset the first binding and verify the original works. |
| Assistant | Switch providers, open model picker and Connection details. Check long names, missing runtime and empty states. Keep the draft unsent. |
| Privacy | Expand Privacy details, check wrapped text and restore each available permission toggle. Record physical passkey verification separately. |
| Connections | Inspect web search and coding agent controls with no credentials. Check disabled states and help text. Avoid changing real registrations. |
| Extensions | Run 02, then toggle menu, toolbar and Chats placement independently with a sample installed. Verify each destination appears and disappears. |

Compare like controls within each section. Use the same appearance and window frame for before and after. Capture Light and Dark at actual 780 × 620, 900 × 647 and 944 × 647 where possible. Log actual frames on other displays. At 900 × 632 Settings, compare sidebar row heights against 36 points. For native menus expect 24-point actions and 11-point separators. Exclude the 40-point Help search area. Flag peer alignment differences over one point for inspection, allowing intentional wrapping. Check clipped final lines, focus rings and obscured click targets visually. A frame inside the window can still be covered.

If multiple pages share the defect, locate the common component in [SettingsView](../KestrelWebKit/SettingsView.swift#L103) and fix it once. For a single wrapped label, adjust its local alignment or vertical sizing. Avoid global font or padding changes. Recheck adjacent pages, Attach, pinned menus, Chats, the model picker and both composer states.

## Run and hand off each task

Use the repository root. For Python driver changes run the following syntax check.

```sh
python3 -m py_compile scripts/test-menu-hierarchy-macos.py scripts/macos-interaction-audit.py
git diff --check
git status --short
```

On macOS build the packaged app with `./build.sh`. Run `swift test` for Swift changes. For hosted testing, commit the focused change and push the review branch first. Dispatch the relevant command below from an authenticated GitHub CLI. Replace the branch name if working on a different branch.

```sh
gh workflow run macos-desktop-diagnostics.yml --ref audit/motion-and-extension-install -f audit_full_menus=true
gh workflow run macos-desktop-diagnostics.yml --ref audit/motion-and-extension-install -f audit_interactions=true
```

Use the first for menu and layout work, the second for motion and local import. These run existing coverage plus any checks you added. Perform remaining manual steps on a Mac. Confirm the workflow commit matches the tested change. Inspect actions.json, events.json, menu-inventory.json, layout-summary.json and screenshots for menu runs. Inspect the motion clips and install evidence for interaction runs. Use the full macOS Chromium build workflow for Store installs and restart.

Record each task in [the log](../OPTIMISATION_LOG.md) and link it from [the handoff](../HANDOFF.md). Use one row per attempted case.

| Task and commit | Fixture and actual frame | Expected effect | Observed effect | Run and evidence path | Status |
| --- | --- | --- | --- | --- | --- |
| 01, pending | Eight local tabs, B selected | Next Tab shows C | Pending | Pending | Untested |

Use passed, failed, blocked or untested. A failed assertion needs a reproduction, a focused change and the same check repeated. When a check passes before editing, retain the evidence and skip speculative product changes. Commit the evidence summary separately. Keep screenshots containing personal information out of Git.
