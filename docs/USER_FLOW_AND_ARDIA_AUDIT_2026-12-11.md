# User flow and Ardia audit — 11 December 2026

## Result

The Chromium review build at application source `9699a62` passes the native macOS build, the full SwiftPM suite (591 tests, 5 skips, 0 failures), CRX3 verifier checks (7 tests), native lifecycle and focus checks, Web Store installation and restart, extension actions, and the visible browser and Assistant workflows. The review branch is `audit/motion-and-extension-install`; the application code was exercised in full run [48760713564](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760713564). A later native macOS full-menu and layout pass succeeded at audit commit `6aad3db`; its [workflow run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114) and [captured artifact 16532956708](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114/artifacts/16532956708) contain the menu inventories, action results, accessibility frames and screenshots. This audit does not merge to `main` or publish the review DMG.

The main browser and extension flows feel understandable. The local importer explains the Store versus Mac package paths and requires separate permission and site access choices. Its settings location adds a step compared with Ardia's direct Extensions → Add Extension command. Google's Store promotion can also obscure its working “Add to Chrome” button. The narrow Kestrel sidebar preserves page width but replaces tab names with icons. The tab rail and floating search transitions look measured; the Assistant sidebar appears in a large visual step. Reduce Motion is implemented in source but was not toggled during the native animation capture.

The exhaustive visible menu pass opened and clicked all 8 Kestrel and 22 Ardia enabled submenu surfaces, then activated 46 and 91 enabled, safe leaf actions respectively; each app had zero submenu or leaf-action failures. It enumerated 172 Kestrel and 278 Ardia menu rows. The seven Kestrel Settings categories were also visited and their screenshots were checked against the category heading/subtitle. Menu row heights were consistently 24 points, with one taller wrapped row in each app; separator rows account for the 11-point visual breaks. Across three browser-window sizes, all enabled interactive controls had nonzero on-screen frames contained by their main window. Exact counts, dimensions and skip reasons follow below.

## What was exercised

| Flow | Result and evidence |
| --- | --- |
| Launch, address entry, local navigation, back/forward and page focus | Passed in native macOS UI with a local HTTP fixture. The first-run screenshot shows a ready New Tab search surface. Text selection, pointer focus, browser controls, window resize and native quit also passed in [48760713564](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760713564). |
| Tabs and split view | Passed: switch tabs, create and separate a split, equalise panes, resize to 780×620, retain both renderer documents, close/reopen a tab and close Settings without closing the browser. The narrow split capture was inspected. |
| Assistant surfaces | Passed with a synthetic unsent draft and attachment: show/hide the sidebar, keep draft and file attached while switching to the Assistant page, then use New Chat to clear both. The flow makes no live provider request and does not test an answer. |
| Menu and context controls | Earlier desktop diagnostics passed 56 Kestrel menu checks across all 13 menu-bar headings and five in-window menus, and 42 checks in the shipped WebKit build. The later exhaustive native menu pass, counts and results are in the visual audit section below. |
| Motion | A ScreenCaptureKit capture at a configured 30 fps observed tab-sidebar show/hide, floating search show/type/Escape, and Assistant sidebar show/hide while a local page was open. The visible search overlay received input and dismissed cleanly. The tab/search transitions look smooth; Assistant expansion/collapse reads as abrupt in the captured sequence. These are hosted desktop captures, not physical-display frame-rate measurements. [Motion and local import run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48595686103/artifacts/16429338664) · [review video](/workspace/scratch/Kestrel-motion-review.mp4). |
| Local Chromium extension import | Passed for one synthetic Manifest V3 ZIP: enable imports in Settings → Extensions, choose the ZIP in the native picker, cancel a first permission review, then separately select the `storage` permission and `127.0.0.1` site pattern. Approval is disabled until both are selected. The app shows the approved extension and restart requirement; after quit/relaunch its content script runs and writes to extension storage. This validates that sample path, not general Chrome API compatibility or GUI CRX3 import. |
| Chrome Web Store installation and actions | Passed for Google Translate (`aapbdbdomjkkjkaonfhkkikfgjllcleb`) and Dark Reader (`eimadpbcbfnmbkopoojfekhnkhdbieeh`). Both native confirmations were accepted; Dark Reader changed a real example.com page before and after restart. Google Translate's popup, menu action and options page worked; Kestrel's extension placement controls and a cold launch were checked. Quitting with the popup open passed. [Store evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760713564/artifacts/16511453731) · [action evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760713564/artifacts/16512055706). |
| Ardia 0.2.50 comparison | Three interleaved rounds ran on the same hosted Mac, using the same local page and process-tree sampling. Results and screenshots are below. [Benchmark](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760708397/artifacts/16511293204). |

## Exhaustive menus and visual sizing

On hosted macOS 26 ARM64, the [full-menu workflow](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114) opened every visible menu surface in Kestrel Chromium and Ardia 0.2.50. It recorded row titles, enabled state, hierarchy, row frames, screenshots and activation outcomes. The driver re-resolves menu rows after each state change, so dynamic menus were tested in their current displayed order. Both runs passed with no errors.

| Native menu audit | Kestrel | Ardia 0.2.50 |
| --- | ---: | ---: |
| Menu bar headings | 13 | 11 |
| Menu surfaces opened (top level + submenu) | 21 | 33 |
| Submenu surfaces opened and clicked | 8 / 8 | 22 / 22 |
| Menu rows enumerated | 172 | 278 |
| Enabled leaf actions activated | 46 | 91 |
| Submenu / enabled leaf failures | 0 / 0 | 0 / 0 |
| Hidden or overlapping rows omitted | 20 | 18 |
| Skipped records | 105 | 133 |

The skips are recorded by reason, not silently counted as successful clicks. Kestrel's 105 skips consist of 31 items disabled at inspection, 30 that became disabled after earlier state-changing actions, 20 duplicate rows sharing a visible frame, 15 macOS system launches, and 9 service/share handoffs. Ardia's 133 consist of 69 disabled at inspection, 19 later-disabled rows, 18 overlapping alternatives, 16 macOS system launches, 10 service/share handoffs and one external app/support handoff. Hidden/overlapped rows are omitted from action attempts because there is no distinct visible target. Disabled controls, launches to another app, and OS handoffs were not forced. This tests every visible enabled submenu and eligible enabled app action; it does not claim to execute disabled items or hand control outside the browser.

The menu screenshots show consistent native row rhythm in both apps. Of visible non-separator menu rows, 142/143 Kestrel rows and 229/230 Ardia rows are 24 points high; one wrapped row in each is 40 points. Gaps between ordinary consecutive item rows are 0 points. Where a separator intervenes, the measured break is 11 points. Kestrel had 94 ordinary 0-point gaps and 28 separator breaks; Ardia had 150 and 47. (Rows that touch or overlap in accessibility are deduplicated by the driver.)

| Window request | Kestrel actual frame | Ardia actual frame | Enabled interactive controls with valid on-screen bounds |
| --- | ---: | ---: | --- |
| 780 × 620 | 780 × 620 | 780 × 620 | 24 / 24; 6 / 6 |
| 900 × 700 | 900 × 647 | 900 × 647 | 24 / 24; 6 / 6 |
| 1200 × 800 | 944 × 647 | 944 × 647 | 24 / 24; 6 / 6 |

The hosted display is 1024 × 768; macOS menu bar and Dock limit the 900 × 700 and 1200 × 800 requests to the shown work-area heights and maximum width. At all three sizes, neither app had an enabled control missing a frame, with a zero-sized frame, outside its main window, or off-screen. Kestrel's 24 counted controls and Ardia's 6 are the controls exposed in their respective accessibility trees for this fixture, not a count of every clickable pixel or every web-page element.

All seven Settings categories were clicked and captured: General, About me, Shortcuts, Assistant, Privacy, Connections and Extensions. The screenshot verifier retried capture until OCR matched each expected category subtitle; it also saved the verification results with the artifact. Visual review of the Shortcuts and Extensions captures confirms the selected category, content heading and card alignment; the Settings category rows are uniformly 36 points high. The Extensions capture clearly presents Store versus local package guidance and separates the import permission toggle from the import control. Captures are under `kestrel/screens/` in the run artifact. This checks category navigation and presentation; it does not mean every individual Settings control was toggled.

The 780 × 620 New Tab screenshots show a balanced Kestrel search card and pinned-site row beside its compact icon rail. Ardia's wider sidebar keeps the “New Tab” label visible, but its first-run “Help fix Ardia?” prompt covers part of the lower-left content area in this clean-profile capture. These are observations from the retained screenshots, not claims about every profile or display. Menu hierarchy and screenshot capture use [`test-menu-hierarchy-macos.py`](../scripts/test-menu-hierarchy-macos.py), [`macos-accessibility.swift`](../scripts/macos-accessibility.swift) and [`verify-macos-screenshot.swift`](../scripts/verify-macos-screenshot.swift), orchestrated by [`macos-desktop-diagnostics.yml`](../.github/workflows/macos-desktop-diagnostics.yml).

## Ardia comparison

Median milliseconds or process-tree values; lower is better for this workload. The middle column is the previous Kestrel baseline. Idle measurements use a six-page process tree after warm-up.

| Measurement | Kestrel baseline | Kestrel review build | Ardia 0.2.50 |
| --- | ---: | ---: | ---: |
| Open local URL until page visible | 2,466 ms | 1,262 ms | 909 ms |
| Switch to loaded tab | 455 ms | 440 ms | 380 ms |
| Open a new window | 500 ms | 578 ms | 582 ms |
| Six-page idle CPU | 5.832% | 3.378% | 1.397% |
| Six-page process-tree footprint | 627 MiB | 599 MiB | 384 MiB |
| Six-page process-tree wakeups / second | 101.39 | 54.74 | 7.60 |

Kestrel's review build cut local URL time by about 49%, six-page CPU by 42% and wakeups by 46% relative to its previous Kestrel build. Ardia opened the local page about 353 ms faster and switched tabs about 59 ms faster. New-window timing was effectively equal. Ardia used about 36% less process-tree memory and 2.4 times less six-page CPU; its six-page wakeup rate was about 7.2 times lower. The runs are small-sample hosted measurements, so treat them as directional. The Ardia launch screenshot was blank at the window-visible signal; launch timing is excluded from a usable-content comparison.

The narrow captures show a visible trade-off. Kestrel uses a compact icon rail and gives the page more horizontal room; at 780 points, tab and pinned-site names are not visible. Ardia gives its rail more width and keeps truncated tab titles visible. Kestrel's menus add explicit Assistant, Chats and Chromium destinations. Ardia's census exposes direct commands such as Add Extension, Bookmarks, History, Open Command Bar, Close Duplicate Tabs and Clean Up Tabs. This is a menu-level comparison; a missing menu row does not prove the capability is absent elsewhere in Kestrel.

## Code and test cross-reference

| Behavior | Implementation | Native test driver |
| --- | --- | --- |
| Kestrel's app command menus and state-dependent enabled actions | [`KestrelCommands.swift`](../KestrelWebKit/KestrelCommands.swift#L8) | [`test-menu-hierarchy-macos.py`](../scripts/test-menu-hierarchy-macos.py), [`macos-accessibility.swift`](../scripts/macos-accessibility.swift) |
| Settings category titles/subtitles, sidebar rows and Extensions settings | [`SettingsView.swift`](../KestrelWebKit/SettingsView.swift#L13), [`SettingsView.swift`](../KestrelWebKit/SettingsView.swift#L103), [`SettingsView.swift`](../KestrelWebKit/SettingsView.swift#L240) | [`verify-macos-screenshot.swift`](../scripts/verify-macos-screenshot.swift), category captures in artifact `16532956708` |
| Reduce Motion transaction, tab rail and floating New Tab search | [`ContentView.swift`](../KestrelWebKit/ContentView.swift#L114), [`ContentView.swift`](../KestrelWebKit/ContentView.swift#L379), [`ContentView.swift`](../KestrelWebKit/ContentView.swift#L482), [`ContentView.swift`](../KestrelWebKit/ContentView.swift#L1292) | [`macos-interaction-audit.py`](../scripts/macos-interaction-audit.py) and [`capture-macos-motion.swift`](../scripts/capture-macos-motion.swift) |
| Store versus local import entry points | [`KestrelCommands.swift`](../KestrelWebKit/KestrelCommands.swift#L175), [`SettingsView.swift`](../KestrelWebKit/SettingsView.swift#L977) | [`test-desktop-menus-macos.py`](../scripts/test-desktop-menus-macos.py), [`test-chrome-web-store-macos.swift`](../scripts/test-chrome-web-store-macos.swift) |
| Local package staging and explicit permission approval | [`SettingsView.swift`](../KestrelWebKit/SettingsView.swift#L1004), [`SettingsView.swift`](../KestrelWebKit/SettingsView.swift#L1081), [`ChromiumExtensionHost.swift`](../KestrelChromium/ChromiumExtensionHost.swift#L80) | [`macos-interaction-audit.py`](../scripts/macos-interaction-audit.py), plus the CRX3 native verifier tests |
| Genuine extension menu, pinned action and popup lifecycle | [`ChromiumExtensionActions.swift`](../KestrelChromium/ChromiumExtensionActions.swift#L5), [`ChromiumBrowserView.swift`](../KestrelChromium/ChromiumBrowserView.swift#L36) | [`test-extension-actions-macos.swift`](../scripts/test-extension-actions-macos.swift) |
| Browser and Assistant journeys, menus and Ardia measurements | [`ContentView.swift`](../KestrelWebKit/ContentView.swift), [`KestrelCommands.swift`](../KestrelWebKit/KestrelCommands.swift) | [`macos-user-stress.py`](../scripts/macos-user-stress.py), [`test-desktop-menus-macos.py`](../scripts/test-desktop-menus-macos.py), [`benchmark-browsers-macos.py`](../scripts/benchmark-browsers-macos.py) |

Ardia's source is not present in this workspace. Its side of the comparison uses the observed Ardia 0.2.50 macOS menus, accessible frames, window screenshots and same-runner benchmark; no implementation-level Ardia claims are made.

## Follow-up findings

1. Verify Reduce Motion end to end by setting the accessibility preference on the disposable Mac, repeating the ScreenCaptureKit sample and checking that tab/search animations collapse to their reduced form.
2. Tune the Assistant sidebar transition and repeat the capture to confirm that its resize/appearance progresses visibly instead of reading as a single layout jump.
3. Add a direct, keyboard-accessible local-import action in the Extensions menu, or make the existing Settings route a clear actionable item. Keep Store and local package choices distinct.
4. Consider a compact-rail title reveal or another label cue so the icon-only rail remains scannable when several tabs share a generic globe icon.

## Not covered by this pass

The visible Assistant test used a local synthetic draft only; it did not call a provider or verify generated answers. All Settings categories were opened and screenshot-verified, but their individual controls were not exhaustively toggled. This pass did not download a file, exercise every extension in the Store or catalogue, test the local importer with a signed CRX3 package, or establish broad extension API compatibility. Synthetic WebAuthn passed, but no physical phone passkey ceremony or QR was observed. Motion was captured at configured 30 fps on hosted virtual hardware; no physical-display frame-rate or battery claim is made. These limits are separate from the passing unit, lifecycle and native acceptance results above.
