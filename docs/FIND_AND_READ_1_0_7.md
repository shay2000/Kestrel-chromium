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
