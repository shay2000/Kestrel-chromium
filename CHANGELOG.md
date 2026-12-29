# Kestrel Chromium changelog

## [1.2.5 Preview 1](docs/releases/v1.2.5-chromium-preview.1.md)

[Published 29 December 2026](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.5-chromium-preview.1).

- Show prepared Chromium tabs on the first display update. Avoid redundant tab and search updates, keep restored labels while pages start and skip duplicate workspace writes.
- Read media elements once per playback check. Inspect forms and embedded content when deciding if a tab can sleep.
- Avoid searching Chromium’s toolbar when no installed extension can have a pinned action.
- Add **Debug → Mac Diagnostics…** with Quick, Live, Battery and a combined Full run. Save a single local JSON file with performance and power readings. Opening Incognito cancels recording.
- Update Chromium to 158.0.8127.108. Fix document targeting for Find and Reload, add Save Page As and ask before opening a webpage link in another app.
- Keep populated bookmark folder paths on import and HTML export. Add bulk bookmark review, removal, moves and undo.
- Preserve retry information on repeated download failure callbacks.
- Cancel pending tab sleep if you revisit or reload the page during the safety check, including a reload at the same address.
- Use Chromium’s current extension shortcut when the address bar has focus. Local Command-Shift-letter actions still yield to browser and system commands.
- Reuse unchanged sidebar rows when switching tabs. Jump directly to the end of a plain list when selecting the last tab.
- Keep Import bookmarks available after restarting a fresh profile until the prompt is used or dismissed on that version.

## [1.2.4 Preview 1](docs/releases/v1.2.4-chromium-preview.1.md)

[Published 25 December 2026](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.4-chromium-preview.1).

- Keep starter sites in the sidebar and hide matching starter bookmarks on New Tab while their tiles are visible. Preserve saved bookmarks.
- Make Import bookmarks a visible first-run button and add Pin Tab and Unpin Tab to the Tabs menu.

## [1.2.3 Preview 1](docs/releases/v1.2.3-chromium-preview.1.md)

[Published 23 December 2026](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.3-chromium-preview.1). Includes the work below since 1.0.4, plus the following changes.

- Add automatic and manual power profiles, adaptive scrolling and a 30 fps Ultra Low Power target.
- Reduce idle background checks and protect active tasks when sleeping inactive tabs.
- Display live extension icons and badges where supported and keep unpinned actions in the Extensions menu.
- Restore search focus on blank tabs after keyboard navigation to bookmarks.

## [1.2.2 development candidate](docs/releases/v1.2.2-chromium-preview.1.md)

The 1.2.2 candidate was tested and folded into 1.2.3 without a separate release.

### Additional changes

- Remove superseded signed extension packages on the next launch so the running browser can finish using the original files.
- Warn when an imported extension shares an installed name but lacks a matching verified identity.
- Build group counts and split membership once per sidebar refresh and omit hidden rows in collapsed groups.

- Switch workspaces using the page dots above Chats or swipe horizontally over the sidebar. Swipes stop at either end. Keyboard shortcuts still wrap.
- Cancel a delayed extension action if the selected tab, document or owning window changes, even when the destination has the same URL.

- Open Chromium’s keyboard shortcut settings from Extensions. Registered local Command-Shift-letter actions can also run from the address field when the browser and macOS leave the shortcut free.
- Use numbered download names when a destination already exists or another tab is using it. The shelf ignores stale progress from replaced pages and checks that a completed file still exists before revealing or dragging it.
- Use Back and Forward shortcuts while a Chromium page has focus. The address editor leaves Return and Escape to active text composition.

- Keep an unfinished address edit in its ordinary tab when switching tabs. The collapsed address still shows the current page. Press Escape in the editor to discard the draft.
- Press Tab in an empty floating search field above a page to reach bookmarks. Shift-Tab moves back through the bookmarks to the paperclip. Space opens its menu and Escape cancels it.

- Open site permissions, stored data and time-based deletion for the current profile from Settings → Privacy.
- Show the requesting origin in permission prompts and reject approvals if the document, selected tab or window no longer matches.

- Add dark Incognito windows with temporary tabs, a private address field and an Incognito control in place of Assistant. Share in-memory site data only within one window and suppress private page console logging.

- End local agent access when opening or focusing a private window. Returning to Personal requires a new grant, even when automatic page access was enabled.
- Add play, pause and seek commands for supported pages.
- Edit bookmark names, addresses and tags, filter the whole list and confirm removals. Export eligible links and tags as local JSON.
- End MCP access when switching tabs or ordinary browser windows. Filter recent activity by client.

## 1.2.4 — Development build

- Deny MCP reads when the installed browser has no current page (a focused private window, a loading page or a failed navigation) instead of serving the ordinary window's page.
- Add **Copy CLI command** for WorkBuddy/CodeBuddy and Kilo, and name `~/.codebuddy/.mcp.json` and `~/.config/kilo/kilo.json(c)` in the setup instructions.

## 1.2.3 — Windows milestone verified in the 1.2.2 build

- Tabs → Move Tab to Window keeps drafts and the running page intact. Cancel with Escape. A closed destination stays invalid even when a new window takes its number. Pinned tabs stay in place.

## 1.2.2 — Development build

- File → New Private Window (Shift-Command-N) opens one temporary page with independent cookies and site storage. Command-L focuses the address and Command-R reloads. Close a private window to end that session. Pop-ups and downloads are disabled in these windows.
- Verify the in-memory request context before navigation, prevent restoration, and revoke MCP grants when private browsing takes focus.
- Focus Assistant when its panel is fully open, including with Reduce Motion enabled.

## 1.2.1 — Development milestone

- Extensions now list worker and native messaging declarations. A signed worker completed a round trip with a disposable Mac companion after restart. A declared capability alone does not verify a third-party companion.
- Version 1.2.0 was reserved for deferred credential work.

## 1.1.9 — Development milestone

- Reuse small in-memory favicons when lifting a tab. Skip redundant tab updates and avoid scanning dormant pages for sleep candidates.

## 1.1.8

- Preserve saved pin destinations and names when a site supplies oversized icons or titles. Report storage limits before accepting a change that cannot survive a restart.
- Keep the selected eligible tab and its split partners when a restored session hits the 200-page or 512 KiB limit.
- Report missing imported extensions in Settings. Require a fresh review before loading a replacement and keep unrelated approvals intact.

## 1.1.7

- Search tabs across windows, workspaces and recently closed tabs with Shift-Command-A. Filter history by date and title or domain.
- Remember Reader font, size, spacing and theme per profile. Translate readable page text on macOS 15 or newer.
- Show downloaded bytes, total size and percentage for transfers of known size.
- Open site permissions from the address bar, print or save as PDF with Command-P in the macOS print panel and manage PDF handling from File.
- Use browser zoom steps and review saved levels in Navigate. Request default-browser status from Settings → General.
- Open mail and phone apps only from direct user actions. Ignore automatic redirects.

## 1.1.6

- Improve contrast for search shortcuts, Settings descriptions and warnings in light and dark mode. Increase Contrast uses the primary label color.
- Give website names more room in narrow address bars, use consistent secondary text sizes and let attachment warnings wrap.

## 1.1.5

- Schedule tab rail and Assistant movement with the window’s display link and skip outdated animation frames.
- Open extensions from the macOS Extensions menu. Only pinned actions appear in the toolbar. Sidebar shortcuts require an explicit selection in Settings → Extensions.

## 1.1.4

- Reopening Kestrel after closing the last window restores saved profile pins, including their order and custom names. Removing every pin still leaves the sidebar empty.
- Apply native page and toolbar updates together when opening menus, and avoid repeated window ordering during layout.
- Keep sidebar motion local to each panel so resizing the page can reuse its toolbar.
- Remove duplicate split outlines and match the floating preview backing to the page corners.
- Show Recently Closed and Add Third Pane only when there are tabs to choose from.

## 1.1.3

- Back and Forward now default to Command-[ and Command-]. Saved keyboard shortcuts remain in effect.
- Opt into Consent-O-Matic in Settings → Privacy. On supported banners it keeps necessary cookies and declines optional tracking by default. Third-party cookie controls are available separately.

## 1.1.2 — In development

- Bundle uBlock Origin Lite for Chromium. Switch it off or on per profile in Settings → Extensions or the Extensions menu. Restart to apply changes. Existing Store installations take precedence.

## 1.1.1 — In development

- Open Extensions → Extension Settings and Imports… directly. Wrapped Finder ZIPs now ignore Mac metadata. Review localized names and optional site access before installing or updating.
- Give Chromium time to populate its native action menu and fall back to the menu if a pinned control declines the press.
- Added a clean Mac build check for Google Translate, Dark Reader, uBlock Origin Lite and Bitwarden, including Chromium’s enabled state after restart.

## 1.1.0 — In development

- Copy a separate MCP URL for each client and approve one page in Personal. Pause or take over from the sidebar. Revoke all client URLs in Connections. Existing setups need a new URL.
- Search activity by client, action and previous outcomes. Clearing activity does not interrupt an approval.
- Review a group or workspace locally. Exclude pages, search by related meaning when macOS has an English model, and preview duplicates or inactive tabs before closing them.

## 1.0.8 — Unreleased

- Review exported links before importing. Choose bookmarks, local history suggestions, background tabs and pins separately. Undo the last import in General.
- Compare requested access on signed CRX updates, disable approved local extensions and open tested Store listings individually. Review site permissions under Privacy. Retry failed pages at the original address.

## 1.0.7 — Unreleased

- Type `>` in either search field for local commands and workspaces, or `= (12 + 3) * 4` to copy an arithmetic result. Local commands stay out of search suggestions.
- Search eligible Chromium history alongside tabs and bookmarks. Manage tags in General → Browser data and filter Settings by keyword.
- Copy Clean Link strips common tracking fields. Copy Link keeps the original URL. Recognised signed links stay intact.
- Open Reader Mode from Navigate. Use Tabs to stack panes, add a third open page or move the current page to a compact window. Drag the divider near one third, one half or two thirds to snap.

## 1.0.6 — Unreleased

- Drag briefly to reorder or hold over another row to group tabs. ⌘⌥G groups with a neighbour. Rename, collapse, expand or ungroup from the rail.
- Create coloured workspaces with their own tabs, pins, splits and selected page. Move a tab from its context menu. Ordinary web pages follow the existing restore preference.
- Create a profile from Tabs → Profiles for separate Chromium storage, extensions, history and chats. Mac CLI sign-ins and MCP connections stay in Personal.
- The rail follows keyboard selection and shows delayed title and host previews. [Controls and limits](docs/ORGANISATION_1_0_6.md).

## 1.0.5 — Unreleased

- Choose automatic Picture in Picture separately for tab changes and window or app changes in General. Both are off by default. Eligible inactive tabs can also sleep in memory after 15, 30 or 60 minutes.
- Each window has its own tabs and splits. File → Reopen Closed Window brings back one of the five most recently closed windows in this launch. The launch window owns session restore.
- In General, opt in to restore ordinary web tabs, split layouts and the sidebar on launch. URLs with queries or fragments and temporary previews are excluded.
- Review duplicates, inactive pages and tabs above or below a selection before closing. Use Tabs → Undo Cleanup or File → Recently Closed. Right-click a tab to mute it. Tabs → Sleep Inactive Tabs pauses eligible background pages until you select them.
- A downloads popover in the expanded sidebar shows progress, pause, resume, cancel, retry and Finder actions. External links open beside existing pages. Open Chromium’s downloads page for the full history and retry options.

## [1.0.4 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.4-chromium-preview.1) — 12 December 2026

- Switching back to System appearance keeps Settings and the browser in sync. Click anywhere on a details row to expand it.
- Choose a client in Settings → Connections for Codex, WorkBuddy, Kilo, Claude Code, Claude Desktop, Cursor, VS Code, Gemini CLI, OpenCode or another HTTP client. Claude Desktop uses the bundled local bridge.

- Find saved chats under Assistant, and history, downloads and site settings under Navigate. Tabs → Select Tab now groups the nine numbered shortcuts.
- Added subtle selection fades, pinned-icon hover feedback and a sliding Find bar. These follow Reduce Motion.
- Settings → Connections shows searchable MCP activity for this launch. Expand a call to follow approval and execution. The last 16 calls stay in memory without page content or arguments.
- Address suggestions stop scanning each local source when its visible rows are full.

## [1.0.3 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.3-chromium-preview.1) — 12 December 2026

- Preview a webpage or search without leaving your current tab. Press ⌘T, type a destination and choose **Preview**. You can also right-click a tab and choose **Preview Webpage**.
- Press Escape to dismiss a preview. Choose **Open in Tab** or press ⌘Return to keep the live page, including text you entered. Switching to another tab also keeps the preview as a regular tab.
- Sidebar and Assistant slides now account for elapsed time when Chromium resizes slowly. Reduce Motion still applies.
- Improved the fit of long address suggestions in the tab rail.

The [native Mac checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/48926577235) covered preview form retention, split views, live search, host restrictions, a local extension and Store installs for Google Translate and Dark Reader.

## [1.0.2 Preview 2](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.2-chromium-preview.2) — 12 December 2026

- Moved the address bar above pinned tabs and added sliding sidebars.
- Added live movement of neighboring tabs and pins while dragging.

## [1.0.2 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.2-chromium-preview.1) — 5 November 2026

- Added native extension actions in the Extensions menu, toolbar and sidebar.
