# Kestrel 1.0.6 · Organise work

## Choosing what to use

- **Groups** tidy a set of related tabs inside the current workspace. Drag a row to reorder. Hold it over another ordinary row for 0.7 seconds until “Group” appears, then release. Press ⌘⌥G to group with a neighbour. The suggested name comes from the destination host. Escape keeps that name. Click the folder to collapse or expand. Hold a drag over a closed folder to open it. Use the folder menu to rename, ungroup or close. Tabs → Undo Cleanup restores the last eligible batch. The batch limit is 20. Media, downloads, pending closes and agent work can prevent closing.
- **Workspaces** keep the current site's sign-in. Create a named, coloured workspace from the bottom of the rail or Tabs → Workspaces. ⌘⌥⇧[ and ⌘⌥⇧] cycle through them. Right-click an ordinary tab and choose Move to Workspace to follow it into another workspace. Moving one pane separates its split. Edit or remove an empty workspace from its menu. Home can be renamed. The limit is 12 including Home.
- **Profiles** give sites a separate sign-in. In Personal, choose Tabs → Profiles → New Profile. The app opens another Kestrel process with a separate Chromium data directory, history, extensions, assistant storage and credential namespace. Manage the list from Personal. Secondary profiles do not use the Mac CLI helper, environment API keys or Kestrel's MCP listener. A profile shares the same macOS user, system services, filesystem and downloads folder. Use separate macOS accounts when different people need an access boundary.

## What survives quitting

Only the launch window saves the workspace list. Names, colours, last workspace and pins persist. General → Restore web tabs controls eligible pages, tab groups, split layout and selection. Queries, fragments, embedded credentials, loopback addresses, temporary previews and assistant pages are excluded. Live pages can keep playing or using memory while a workspace is inactive. Workspaces share assistant history and agent permissions within the profile.

## Regression checks

Use disposable Mac accounts for all steps. The desktop script replaces synthetic preferences and stops test processes.

1. Run the macOS Chromium build workflow. Check the Swift results for TabGroupTests, WorkspaceTests and ProfileTests, including group cleanup undo, read grants, opt-out, collisions and incoming URLs. Check the packaged MCP bridge and video policy steps. Save the exact commit and runner versions.
2. Run macOS desktop diagnostics with audit_settings enabled. Inspect Kestrel-settings/result.json and the organisation screenshots. In scripts/test-menu-hierarchy-macos.py, organisation_checks exercises pointer release outside the rail, a held drag, editable name, collapse, keyboard grouping and the workspace editor. If the name sheet is absent, compare the two row frames against TabFramePreference and the gesture coordinates in ContentView.swift before changing the delay.
3. In profile_checks, the disposable server sees Personal, a second UUID and Personal again on one origin. Check cookies and local storage before writing. Only the current profile's MV3 script should mark the document. Query each closed Chromium History database for the unique fixture path and check the second preference suite for imported chats. A missing marker in both profiles means the fixture failed to load. A marker in the wrong profile blocks release. Trace BrowserProfile.activeID, CefConfiguration and BrowserExtensionHost.commandLineSwitches together.
4. In crowded_rail_checks, confirm ⌃⌘9 selects the hundredth page after resize. Inspect the screenshot for clipped controls. Check a long page title in a wide window, then shrink to compact width. Repeat with dark appearance and Reduce Motion. Confirm the hover label never shifts the row under the pointer.
5. Run audit_interactions for short reorders, sidebar motion, search, split, preview and extension coverage. On a physical Mac also try two profiles at once, reuse an open profile from the menu, and test a real login explicitly in both. Never use a shared sign-in or personal browsing history in retained test captures.
