# Kestrel 1.0.7 · Find and read

## Search and privacy

Start with `>` in the address bar or New Tab. Type part of a workspace name or choose History, Downloads, Settings or New tab. Use the arrow keys and Return to choose a result. Arithmetic accepts parentheses, decimal numbers and +, − (keyboard minus), * and /. Start with `=` to keep every keystroke local. Return copies the answer.

The History command opens Chromium's full history, where you can search or delete pages. Ordinary search suggestions can include matches from the active profile's most recent 1,500 non-hidden Chromium entries. The lookup opens that profile's History database read-only. A busy or missing database can leave the section empty. URLs with embedded credentials, queries, fragments or MCP token paths are excluded. Repeating the search reads the current database again. No extra history archive is created.

General → Browser data → Manage bookmark tags accepts up to ten comma-separated tags per bookmark. Search Settings by category or keyword. The tab menu offers Copy Clean Link when a known tracking field can be removed. Copy Link always preserves the original. Unknown signing schemes can depend on exact query bytes, so use the original for access-controlled links.

## Reading and windows

- Navigate → Reader Mode displays visible article or main text locally. The document stays open. Esc returns to the original page. Reader omits form controls, embedded frames and hidden sections. It cannot recover restricted content.
- Tabs → Stack Panes changes the direction of an existing split. Open an additional ordinary page before choosing Tabs → Add Third Pane. Focus Next Pane cycles in layout order. Drag the divider close to a third, half or two thirds to snap. Very narrow windows stack automatically. Opt in to session restoration to keep eligible arrangements.
- Tabs → Move to Compact Window borrows a live ordinary page from the current workspace. Close the small window to put the page back. Return the page before switching workspaces.

## Testing

Run the desktop diagnostics workflow with audit_settings and reading_only enabled for the focused suite. The combined Settings run also covers the caption and iframe fixtures. In the reading screenshots verify Reader text, the empty fallback, three distinct pages and the draft both before and after return. Confirm the fixture server sees one request per page. For a failure, compare result.json with the matching error screenshot before changing input timing.

## Mac verification log · 13 December 2026

- [First search package ce44ba4](https://github.com/shay2000/Kestrel-chromium/actions/runs/49062458116) passed. LocalSearchTests confirmed profile history deletion, duplicate filtering, tag persistence, signed-link preservation and local arithmetic. [Package febcd65](https://github.com/shay2000/Kestrel-chromium/actions/runs/49063031847) ran 622 Swift tests with 617 passes, five opt-in skips and no failures. The added coverage includes stale replies, snapping, minimum sizes and three-pane restore.
- [First focused desktop run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49062800515) showed a live draft in both the compact window and its original tab. The test server saw a single request. The Reader sheet showed the visible paragraph and the empty fallback on the second page. The search screenshots show the value 60 and Settings opening from the New Tab command.
- [Combined suite c5d4c6d](https://github.com/shay2000/Kestrel-chromium/actions/runs/49062923160) used macOS 26.7.3 and Xcode 26.6. Caption cues were visible in the original page. Text track mode stayed showing across PiP entry and exit. A player inside an iframe remained under the frame's control. These checks do not establish that macOS renders captions inside its PiP window.
- Reviewing the combined capture exposed a false positive. A tab title counted as page content when the third page did not open at minimum size. The menu now puts recently used pages first and groups older entries. The test requires both the unique phrase “Cedar canopy” and a third-pane accessibility label. A stricter [focus check](https://github.com/shay2000/Kestrel-chromium/actions/runs/49063420575) showed the article did not receive typing after Reader. The document now returns keyboard ownership to its Chromium child. [Interaction retest](https://github.com/shay2000/Kestrel-chromium/actions/runs/49063389846) passed the motion and local import suite but its Web Store probe evaluated a style before the document was ready. The probe now tolerates an absent document element during loading and still requires actual extension injection.
- The older [full desktop run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49064332561) reported one failure, keyboard return. At 2300251 the [retest](https://github.com/shay2000/Kestrel-chromium/actions/runs/49064444569) passed with an actual keystroke received by the article, three separate documents and Settings → Connections at 700 × 520 with 100 restored tabs. The [interaction and Store run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49064440927) passed local import, Google results, tab dragging, split resizing, preview, Translate and Dark Reader installation, restart, menu, action popup and quit with the popup open.
- The [final 1.0.7 package](https://github.com/shay2000/Kestrel-chromium/actions/runs/49064438248) at 2300251 passed 617 Swift tests with five opt-in skips and no failures. The review DMG is an Actions artifact.
