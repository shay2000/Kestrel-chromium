# 1.1.0 · Control agents and review tabs

## Reconnect local clients

After upgrading, open the New Tab notice or Settings → Connections. Use Personal, choose a client and start the local server. Replace the earlier Kestrel registration with the new setup for that client. Codex can update a managed registration through Connect Codex. Use the [client guide](CONNECT_AGENTS.md) for other clients. Each setup has a different secret URL. A client label identifies which URL was presented. It cannot prove which application used a copied URL.

Test server exercises the local protocol. A successful handshake or tool list does not grant page access. Open the intended page, wait for it to load and choose **Allow … on this tab** in Connections. Check the site and profile first. Turn on metadata or visible text only when needed. Both switches remain independent. Even an approved client must request confirmation in Kestrel for every change.

With a per-page grant, only one client URL can own a page. Switching clients in the picker alone leaves ownership unchanged. Granting a new client cancels existing external work. Switching tabs or browser windows, reloading or navigating ends the grant. Returning to the original document requires a fresh grant.

**Auto-approve all pages** lets all connected client URLs use the current supported Personal page as you switch pages. The sharing switches still apply. Each change still requires approval on the original document. Opening or focusing a private window ends both per-page and automatic access. When you return to Personal, choose a new grant in Connections. The server can stay running.

- **Pause** blocks calls and cancels a pending external proposal. Resume on the same document.
- **Take over** ends the grant. It cannot undo a completed page action.
- **Stop server** ends the grant and closes the listener. Restarting still requires a new grant.
- **Revoke all client URLs** stops the server and replaces the shared Keychain secret used to derive setup URLs. Re-register each trusted client after revocation. If Keychain reports failure, keep the server off until rotation succeeds.

## Recall

In Connections, search the last 16 calls using setup labels, operation names or any recorded transition, for example `Codex declined` or `approval`. Filters narrow results by current state. An acknowledged proposal is waiting for approval. A successful status lookup only confirms the lookup succeeded. Expand the action to see its outcome. Clear removes the displayed history. It leaves the separate bounded request-status table and outstanding approvals intact. Quit to discard session state. Activity labels are fixed by Kestrel. They contain no tool arguments, responses, page text, URLs or user-supplied client names.

## Local review

Choose **Review Group…** from a group menu or **Review Workspace Tabs…** from a tab menu. The summary counts included pages and hosts and extracts frequent title terms. Uncheck a page to leave it out. Clear search to see excluded pages again. This exclusion is local to the current review.

Exact title and host matches come first. When an English sentence embedding is available locally, the next results include related titles. The lookup examines at most 200 nonliteral candidates and drops stale replies. If the model is missing, title, site and keyword matching remain available. No model download, page read, agent call or provider prompt occurs. The provider evidence for this feature is empty across all providers.

Suggested cleanup offers exact duplicate addresses and pages inactive for 24 hours. Choose up to 20. Active pages, pins, split panes, active downloads and other protected pages are excluded. Kestrel checks eligibility again before each close. Tabs → Undo Cleanup restores addresses. It cannot restore discarded form edits.

## Code and verification

| Area | Implementation | Regression checks |
| --- | --- | --- |
| Client identity and page access | MCPControl.swift, KestrelMCPServer.swift, KestrelChromiumApp.swift, ChromiumBrowserStore.swift | MCPControlTests, MCPClientAcceptance |
| Cancellation and visible history | AIChatStore.swift, MCPActivity.swift, SettingsView.swift | OperatorReliabilityTests, MCPActivityTests |
| Local review and cleanup | TopicReview.swift, TabCleanup.swift, ChromiumTabStore.swift | TopicReviewTests, TabCleanupTests, organisation_checks in test-menu-hierarchy-macos.py |

The [first scoped client run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116003274) used macOS 26.7.3 and Xcode 26.6. All four installed CLIs initialized and listed tools. Codex called a synthetic tab handler. A separate transport test attempted simultaneous calls with two different URLs, verified pause, changed the document at the same address, took over and retried an invalidated path against a running listener. See the [connection matrix](CONNECT_AGENTS.md) for remaining UI and account checks.

[Client revocation run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116552999) at 3581a34 passed on macOS 26.7.3 with Xcode 26.6. After rotating the test key, the test replayed each old path on the new live port. Codex, Claude Code, Kilo and CodeBuddy all exited with status 1. For each one the server rejected the path and recorded no successful initialization. No endpoint was printed.

The [desktop test](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116277635) at a8d307b opened Study, verified two pages from one site, excluded Reading Alpha and verified one page remained in the summary. The captured title terms no longer included Alpha. In Connections it granted the active page to Codex, paused, resumed, took over and stopped the listener. Separate CLI tests cover the protocol. [All focused Settings categories](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116162872) passed.

## Final package and visual checks

All app code for these checks is at `12ef60f`. The subsequent commits only record the results and follow-up plan. These are ad-hoc-signed ARM64 builds for review. The signing log reports ad-hoc signing and the desktop entitlement dump showed no entitlement keys for the Kestrel executable. No notarisation or App Store validation was tested.

| Check | Evidence |
| --- | --- |
| [Mac package](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116913723) | Xcode 26.6. 633 tests executed, 628 passed, five skipped and zero failed. Native action placement and cold restart passed. [Download the review DMG artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116913723/artifacts/16678097620). |
| [Desktop diagnostics](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116934861) | macOS 26.7.3. Settings, expanded extension details, downloads, upgrade and rollback, PiP, profiles, grouped tab review, pause and takeover, crowded rail and reading passed. |
| [Laptop layout](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116931608/artifacts/16677541718) | 3840 × 2560 capture at 2×. All three window sizes, dark Settings, search, assistant and split resizing passed. |
| [Full browser interaction retest](https://github.com/shay2000/Kestrel-chromium/actions/runs/49117161376) | With only documentation changes after packaging, local import, consent, drag motion, search results, two live reference pages, split resizing, floating previews, recovery and device denials passed. Translate and Dark Reader installed, survived restart and passed native action checks. |

The five opt-in skips cover Apple Intelligence, isolated Codex runtime smoke, authenticated Codex CLI, authenticated Codex MCP and a live CodeBuddy provider connection. The disposable MCP CLI tests use synthetic data without a provider account. They do not cover those five tests. WorkBuddy Desktop sign-in remains a separate open item.
