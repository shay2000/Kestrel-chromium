# 1.0.4 development handoff

[1.0.3 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.3-chromium-preview.1) is the published version. Its [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/48928078828) and [publication verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/48929708828) both passed. Everything below belongs to the next version.

## MCP activity

Open Settings → Connections → MCP activity. Use the name search, filter by outcome and expand a row to see timestamps. A browser action starts with an approval request. Approval allows execution and the final result determines success. A successful status lookup only means the lookup succeeded. To review the browser action itself, expand the original action row. Clear removes displayed history without changing any approval or the external client's ability to check a known request.

The activity list is in memory for the current launch. At most 16 entries are kept. Completed calls are removed first so polling does not normally evict a pending approval. Each row holds a fixed display name, timestamps, states and internal identifiers. Unknown inputs receive a generic label. No arbitrary names, URLs, page contents, screenshots, access tokens, client arguments or result bodies enter the rows. No MCP tool exposes the list. No new permissions are granted.

### Reference and implementation

BrowserOS Neo documents [a local MCP endpoint](https://github.com/browseros-ai/BrowserOS/blob/43eee9472174ca070cab1213468455133779554a/docs/neo/mcp/index.mdx) and [searchable sessions with replay](https://github.com/browseros-ai/BrowserOS/blob/43eee9472174ca070cab1213468455133779554a/docs/neo/audit-and-replay.mdx). Its [observer](https://github.com/browseros-ai/BrowserOS/blob/43eee9472174ca070cab1213468455133779554a/packages/browseros-agent/apps/claw-server/src/api/mcp/observers/audit.rs) builds bounded events at dispatch. Its [audit service](https://github.com/browseros-ai/BrowserOS/blob/43eee9472174ca070cab1213468455133779554a/packages/browseros-agent/apps/claw-server/src/services/audit.rs) queues storage and screenshot work. Kestrel adopts the searchable action timeline. There is no persistent browsing archive, client attribution, DOM recording or video replay.

1. [KestrelMCPServer](../KestrelWebKit/KestrelMCPServer.swift) starts an entry for each authenticated tool call. The handshake reports the bundle version. Startup and the tool-list probe do not create tool events.
2. [KestrelChromiumApp](../KestrelChromium/KestrelChromiumApp.swift) associates an accepted proposal's UUID with the entry. [AIChatStore](../KestrelWebKit/AIChatStore.swift) reports running, decline, cancellation and completion using that identifier.
3. [MCPActivity](../KestrelWebKit/MCPActivity.swift) ignores stale updates after clearing or reaching a terminal state. Only the activity view observes this list. The browser shell need not refresh for every state change.
4. Run the [loopback and retention tests](../Tests/KestrelWebKitTests/MCPActivityTests.swift) before changing the observer. For a manual check, connect a disposable agent, request an ordinary navigation, decline it and verify that the original row shows Declined. Repeat with approval. Confirm a page read does not reveal text in the list. Quit and reopen to check history is gone.

## Menu and motion checks

- Assistant now contains New Chat and the saved chat groups. Navigate now contains Site Permissions & Browser Settings, Browsing History and Downloads. Extensions retains its dedicated menu and visibility setting. Tabs → Select Tab contains all nine numbered shortcuts. See [KestrelCommands](../KestrelWebKit/KestrelCommands.swift).
- Hover over a pin, switch between tabs and open and dismiss Find. The pin image grows slightly within the same hit target. Tab fill fades and the Find panel slides in from above. Repeat with Reduce Motion enabled.
- [SuggestionRows](../KestrelWebKit/SuggestionPanelLayout.swift) stops after four matches per local source and applies the existing screen-size budget. Keyboard navigation and drawing use the same ordering. A query with no matches can still scan every entry. Wall-clock performance has not been benchmarked.

## Branch cleanup

Five remote branches were retired after checking exact ancestry. Each deletion was conditional on the remote branch still matching its inspected tip.

| Retired branch | Tip | Retained in |
| --- | --- | --- |
| fix/extension-windows | 75b6336 | main |
| fix/native-window-integration | 42b7dd8 | main |
| full-feature-port | 636a819 | main |
| optimise/ardia-desktop-audit | 7666e28 | 1.0.3 tag and development branch |
| optimise/navigation-and-tabs | 303ad98 | 1.0.3 tag and development branch |

The release and passkey audit branches have workflow references. The prototype, maintenance and two WIP branches contain commits outside the active history. Leave them in place until a patch review establishes what should be kept. The default branch was unchanged.

## Verification

The [macOS build for 66f2c8b](https://github.com/shay2000/Kestrel-chromium/actions/runs/48930100531) completed successfully with 594 tests, five skips and zero failures. The test log confirms a real localhost tool call with a synthetic handler, retention and clearing during a pending action, and bounded search matches across 500 history entries. The test handler supplied the action identifier and simulated outcome updates. No external agent account was connected.

The [desktop comparison](https://github.com/shay2000/Kestrel-chromium/actions/runs/48930100531/artifacts/16597862959) shows the new Assistant → Recent Chats, Navigate and Tabs → Select Tab layouts. The workflow also passed extension installation and cold restart. The activity screen and individual motion transitions still need interactive visual checks. The [development DMG](https://github.com/shay2000/Kestrel-chromium/actions/runs/48930100531/artifacts/16598247199) is an expiring workflow artifact, separate from the published 1.0.3 release.
