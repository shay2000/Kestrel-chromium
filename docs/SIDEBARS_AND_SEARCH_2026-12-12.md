# Sidebar, drag and search review — 12 December 2026

The review branch is `audit/motion-and-extension-install`. Use the default shortcuts below or check Settings → Shortcuts for custom bindings.

| Action | Default | Expected result |
| --- | --- | --- |
| Show or hide the tab rail | ⌃⌘S | The rail enters from the left. The page follows its inner edge. |
| Show or hide Assistant on a webpage | ⌘E | The panel enters from the right. |
| Edit the current address | ⌃⌘L | Select the current address for replacement. Return submits. |
| Search in a new tab | ⌘T | On a loaded page, type in the floating search bar. Escape dismisses it. Return opens the submitted destination. |

## Layout and interaction

[ContentView](../KestrelWebKit/ContentView.swift) keeps the current address above the pinned grid. The default rail width is 190 points. A saved width still takes precedence. Hidden rails and rails narrower than 150 points use the toolbar for editing. Each split pane keeps its address. On the empty New Tab dashboard the rail search button focuses the existing composer.

The panel content stays at its intended width while the visible region changes. The parent changes the allocated width so the native Chromium child window also resizes. A second toggle cancels pending updates and starts from the last width. Normal motion targets 180 ms for a full slide. Since 1.1.5 the active window’s display link samples the slide at the next presentation timestamp. A delayed callback skips outdated positions. Reduce Motion uses a single update.

During a drag, TabDragTarget moves adjacent views into their proposed slots. Original slot frames stay fixed for hit testing. Releasing commits one change within the same pin group. The preview avoids a second grid animation on drop.

## Test history

- [Full packaged Mac run at 7c7ed5e](https://github.com/shay2000/Kestrel-chromium/actions/runs/48914720809) passed 591 tests with five skips and zero failures, native page focus, split separation, lifecycle, Store installation, extension actions and desktop comparisons. A previous split check saw the formatted URL and hidden editor both labeled Address bar. [AddressTextField](../KestrelWebKit/AddressTextField.swift) now exposes the editor label only during editing.
- [System Reduce Motion run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48914712159) passed on the same revision. The runner reported Reduce Motion enabled. The one-step page transitions observed there match that preference. Earlier captures without a preference readback are inconclusive about normal motion.
- [Standard motion run at 70d47bd](https://github.com/shay2000/Kestrel-chromium/actions/runs/48915909280) passed. The disposable audit launch uses both `--kestrel-motion-audit` and `--use-mock-keychain` to exercise normal motion on that runner. This leaves macOS preferences intact. Fixed step counts caused long transitions under load, which motivated the elapsed-time change at 9225e65.
- The [interaction driver](../scripts/macos-interaction-audit.py) checks a click above the pins, local URL navigation, floating search text and Escape, a second popup submission, an ordinary tab swap, closing that tab, address refocus and the exact Google query parameter for “kestrel bird habitat”. This verifies routing. Search result relevance and provider availability are outside the check.

## Reproduction

Run the desktop diagnostics workflow with audit_interactions enabled. Use the motion and drag artifacts together. Inspect result.json, events.json, the before and settled images, and the timestamped frames in each gesture folder. Run `python3 scripts/measure-macos-motion.py EXTRACTED_DIRECTORY` with Pillow to trace the edges of the fixture header. The screen recording excludes the cursor. Since 1.1.5 the recorder requests all available frames. The reported intervals measure changes of more than two pixels, excluding input delay. Static frames, small movements and frames dropped during capture do not count as new positions. Capture timing on the hosted desktop is variable. Keyboard response time and physical refresh rate require separate measurements.

## Final interaction measurements at 9225e65

The [desktop diagnostics run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48917177358) produced [motion frames](https://github.com/shay2000/Kestrel-chromium/actions/runs/48917177358/artifacts/16591496954) and [drag and search evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48917177358/artifacts/16592221098). The interaction driver returned no failures.

| Gesture | Recorded page edge in pixels | First changed frame to final position |
| --- | --- | --- |
| Hide rail | 196 → 172 → 72 → 16 → 6 | 233 ms |
| Show rail | 6 → 30 → 131 → 186 → 196 | 284 ms |
| Hide Assistant | 648 → 696 → 998 → 1018 | 367 ms |
| Show Assistant | 1018 → 970 → 774 → 648 | 550 ms |

These are individual hosted Mac samples. They confirm intermediate positions but exceed the 180 ms target. They exclude the interval before the first visible change. For the next performance check, record ten open/close cycles on a physical Mac with Reduce Motion off. Measure shortcut to first movement separately from movement to rest. If the page lags, profile main-thread layout and Chromium resize calls during the same gesture before changing the duration. Repeat with Reduce Motion on and verify the page settles in one step.

The address click landed at y=93.5 above the pinned row at y=140. The pins exchanged x centers 33.5 and 95 and returned to their starting order. Ordinary tabs exchanged y centers 269 and 306 while keeping the selected page. The rail resized from 190 to 290 points and back and stopped at 360 on an oversized drag. Assistant’s left edge moved from 654 to 604 and back. The local extension ZIP flow exercised cancellation, review, approval and activation.

The [Chrome Web Store installation and use checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/48917177358/artifacts/16591974240) also passed on this revision. This targeted workflow did not repeat the full Swift suite or the recursive menu comparison.
