# Chromium runtime and drag acceptance — 11 December 2026

[KestrelChromiumApp.swift](../KestrelChromium/KestrelChromiumApp.swift#L16) configures CefSwift for the Chrome runtime, native windowed rendering and the Chromium sandbox. Kestrel owns the SwiftUI shell, tab model and window routing. The embedded engine runs locally. A standalone Chrome installation is unnecessary. Chrome profile sync, complete extension API parity and physical phone sign-in cannot be inferred from these results.

## Browser and extension checks

The [full native baseline](https://github.com/shay2000/Kestrel-chromium/actions/runs/48871764147) at f641aff passed the Swift suite, CRX3 verification, browser lifecycle, Chromium text selection by dragging, first-click and focus checks, Store installs and desktop comparison. The [lifecycle driver](../scripts/test-chromium-lifecycle-macos.swift) edits a local draft, cancels quit and verifies the original text survived. It also covers rapid closure, last-page handling and synthetic WebAuthn. Physical passkey completion remains open.

The [first interaction run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48871945875) at ec565de failed the pin assertion. Its [Store results](https://github.com/shay2000/Kestrel-chromium/actions/runs/48871945875/artifacts/16568536526) independently passed Google Translate and Dark Reader installation, restart, cold extension actions and quitting with a popup. The local MV3 ZIP flow passed cancellation, separate API and host permission selection, approval, restart and content script storage. Signed CRX3 through the GUI, arbitrary extensions, native messaging and full tabs/windows API compatibility remain unverified.

## Native drag checks

The [interaction rerun](https://github.com/shay2000/Kestrel-chromium/actions/runs/48873834608) at a93ff8d passed, including [both Store installs, restart and popup quit](https://github.com/shay2000/Kestrel-chromium/actions/runs/48873834608/artifacts/16569907665). It uses the same product source as ec565de. The shared [sidebar handle](../KestrelWebKit/ContentView.swift#L860) now measures translation in global coordinates so the moving handle has a stable reference. No before/after latency improvement was measured.

The [driver](../scripts/macos-interaction-audit.py) sends native down, drag and release events via [the Swift helper](../scripts/macos-accessibility.swift). It checks actual control positions and verifies the local page remains visible. The first test assumed a vertical pin list. The rerun checks both axes in the actual grid.

| Case | Observed on the hosted Mac |
| --- | --- |
| Reorder and restore YouTube and Gmail | Both centers exchanged x positions 33.5 and 95 at y 101, then returned. |
| Resize tab rail | Handle moved from x 190 to 290 and back to 190. Dragging beyond the maximum stopped at width 360 within two points. |
| Resize Assistant | Handle moved from x 654 to 604 and back to 654. |
| Toggle rail or Assistant | Both reached the requested state. The visible Chromium page edge jumped directly between endpoints for both toggles. |
| Search and local import | Search accepted typing and Escape. The local ZIP activated after restart. |

[Drag recordings](https://github.com/shay2000/Kestrel-chromium/actions/runs/48873834608/artifacts/16569727738) and [motion, import and events](https://github.com/shay2000/Kestrel-chromium/actions/runs/48873834608/artifacts/16569856748) contain the evidence. Run `python3 scripts/measure-macos-motion.py EXTRACTED_DIRECTORY` with Pillow on each archive to reproduce [the sampled page edges](DRAG_FRAMES_2026-12-11.json). The script tracks the blue fixture header and ignores changes up to two pixels. Recorded edges moved through intermediate positions during dragging. Some three-second clips ended before release, so final positions come from accessibility readback and settled screenshots. The capture omits the cursor. These checks cannot establish physical refresh rate or every frame's alignment.

Next, profile [native page layout](../KestrelChromium/ChromiumBrowserView.swift#L203) beside the SwiftUI transitions using the same fixture. Follow [task 03](LUNA_REPAIR_GUIDE.md) and verify Reduce Motion. Repeat with regular tabs, cross-group drops, cancelled drags and a split divider. The pin drag only covers the seeded pair.
