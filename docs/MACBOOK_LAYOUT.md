# Measuring Kestrel at laptop sizes

Run the **macOS desktop diagnostics** workflow on a disposable hosted Mac with both `audit_interactions` and `laptop_only` enabled. No changes to the developer's display are required. The script builds the app, starts a temporary virtual display only for the audit and shuts down its helper when the test exits. The display helper is outside the product target.

| Window in points | Purpose |
| --- | --- |
| 700 × 552 | Smallest outer window observed for 700 × 520 content plus 32 points of chrome |
| 1512 × 982 | 14-inch MacBook Pro default logical screen dimensions |
| 1728 × 1117 | 16-inch MacBook Pro default logical screen dimensions |

This simulates window space. A physical laptop also has a camera housing, screen insets, a menu bar, and potentially a visible Dock. A maximised window on that laptop can be smaller. Report the actual display mode, pixel dimensions and backing scale alongside these window sizes.

## How to verify a capture

1. Open the **Kestrel-motion-and-local-import** artifact. Inspect `result.json` and `events.json`. Compare requested and actual bounds for each window. Filenames describe targets and cannot prove that a size was achieved.
2. Compare each page, search and assistant PNG. Look for cropping, hidden pins, offset Chromium surfaces, missed window edges, changes to tab row height and seams between the sidebars and webpage.
3. Inspect the accessibility JSON next to each PNG. Check the fields for the New tab row, Attach a file or tab, Resize tab sidebar and Assistant message controls. Verify complete frames, not just their centres. A compact rail is expected with both side panels visible at minimum width.
4. Check that Escape dismisses search, Command-E hides the assistant and the final Settings window opens normally. Review the separate Settings audit for individual categories, dark appearance and upgrade checks.

## Log

The [initial audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/49113267227) demonstrated why requested sizes are insufficient. A 1024 × 768 runner at 1× constrained both large windows to 944 × 647. Its built-in modes included 1600 × 1200 and 1920 × 1080. Neither can contain the larger target plus desktop margins. The minimum outer height measured 552 points.

[HiDPI run fe92eaf](https://github.com/shay2000/Kestrel-chromium/actions/runs/49113848520) passed on 13 December 2026. macOS reported a 1920 × 1280 desktop at 2×. The PNGs are 3840 × 2560 pixels. Both large window bounds matched the requests exactly. At both sizes, the New tab row measured 178 × 28, the rail resize handle was 6 points wide and the assistant field was 326 × 51 points. Its right inset was 22 points at both sizes. The search attachment control moved 108 points horizontally when the window grew by 216. All inspected control frames were inside the window.

With the assistant visible at 700 × 552 the New tab row switched to a 42 × 28 icon and the assistant field narrowed to 262 × 51. The local fixture heading wrapped within the remaining column. The captures show the search popover above the live page and General opening over the largest window. This run used standard motion.

[Follow-up bfc0847](https://github.com/shay2000/Kestrel-chromium/actions/runs/49114541148) passed with system motion settings. It checks that the whole New tab, sidebar resize and search or assistant control frames fit inside the window at all three sizes. After loading two distinct pages it drags the divider in the largest window and confirms both documents remain visible. Dark Settings and the dark rail appeared beside the original light website colours. [Download screenshots, JSON frames and event timings](https://github.com/shay2000/Kestrel-chromium/actions/runs/49114541148/artifacts/16676008691).

[Final 1.1.0 retest](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116931608/artifacts/16677541718) at 12ef60f passed on the same 2× desktop. The 178 × 28 tab row, 326 × 51 assistant field and 6-point rail handle matched at both laptop dimensions. Review the laptop-dark-split and laptop-dark-settings captures for the browser chrome alongside unchanged web content.
