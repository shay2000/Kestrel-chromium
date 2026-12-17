# Connect an agent to Kestrel on this Mac

## 1.1.0 development

Each client now has its own URL. Replace any earlier registration. Open a web page in Personal, start the server and choose the client before copying setup details. Approve the page in Connections, then enable only the sharing required. The client table below still describes how to register each setup. Follow the [1.1.0 permission and revocation guide](CONTROL_1_1_0.md) for access.

## Earlier releases

**1.0.3 Preview 1** has a manual route for HTTP clients. Open Settings → Connections, enable local MCP connections, then expand Manual setup and other MCP clients and copy the server URL. If the server is paused, switch it off and on. Claude Desktop's bundled bridge requires 1.0.4 or later.

## 1.0.4 Preview 1

1. Move Kestrel into Applications before setting up clients. In **Settings → Connections**, click **Start server**. Start it again after each Kestrel launch.
2. Click **Test server** to check the local handshake and tool list. This check does not contact any external agent.
3. Choose **Client** and follow the matching row below. The URL and generated JSON contain a private access token. Keep them out of chat, shared projects, logs and screenshots. Merge only the `kestrel` entry into an existing configuration and preserve all other entries.
4. Open a public test page. Enable **Share the active tab title and address** and leave page text off. Paste **Copy test prompt** into a new conversation with your agent. Confirm that it reports the right tab and that Kestrel records the call in Connections. Disable sharing and repeat in a fresh conversation to check denial.

| Client | Setup |
| --- | --- |
| Tencent WorkBuddy desktop | In Connectors, look for custom MCP servers. If available add `kestrel` using Streamable HTTP and **Copy server URL**. If your version offers a JSON editor, use **Copy JSON** under `mcpServers`. A catalogue-only or cloud-only connector cannot reach this local server. |
| Codex | **Connect Codex**, then restart Codex. **Disconnect Codex** removes Kestrel’s managed registration. |
| Kilo Code | Add a remote MCP server with the URL or merge the generated entry under `mcp` in `~/.config/kilo/kilo.json` or `kilo.jsonc`. |
| Claude Code | Run **Copy setup command** in Terminal, then use **Copy server URL** at the hidden prompt. Restart Claude Code and check `/mcp`. |
| Claude Desktop | In Settings → Developer → Edit Config merge the JSON under `mcpServers`. Fully quit and reopen Claude. Recopy after moving Kestrel. The bundled helper translates standard input and output to local HTTP. |
| Cursor | Merge under `mcpServers` in `~/.cursor/mcp.json` and enable the server. |
| VS Code | Run **MCP: Open User Configuration**, merge under `servers`, then start it from **MCP: List Servers**. |
| Gemini CLI | Merge under `mcpServers` in `~/.gemini/settings.json` and restart. Check `/mcp`. |
| OpenCode | Merge under `mcp` in `~/.config/opencode/opencode.json` and run `opencode mcp list`. |
| Other local clients | Add a Streamable HTTP server with **Copy server URL**. |

These are external clients. Selecting WorkBuddy or Codex as Kestrel’s built-in assistant is separate. Never paste the URL into a conversation to teach a model how to connect.

In 1.0.4 permissions apply to every connected client. An agent may send returned data to its provider. Browser actions still require Kestrel approval. **Stop server** pauses access for all clients. Remove individual registrations in each client's settings.

## Local CLI linking check · 17 December 2026

On macOS 27.2.1 (M1 Pro) the rebuilt Kestrel app served the live local server to the installed CLIs in isolated temporary homes. All three linked and reported a connected server without any provider session or model turn:

| Client | Command | Config written | Listing |
| --- | --- | --- | --- |
| CodeBuddy CLI 2.191.1 | `codebuddy mcp add --transport http --scope user kestrel '<url>'` | `~/.codebuddy/.mcp.json` (`mcpServers.kestrel`, `type: "http"`) | `codebuddy mcp list` → Connected |
| WorkBuddy bundled CLI 2.181.0 | same as CodeBuddy | same | same |
| Kilo CLI 7.9.0 | `kilo mcp add kestrel --url '<url>'` | `~/.config/kilo/kilo.jsonc` (`mcp.kestrel`, `type: "remote"`, `oauth: false`) | `kilo mcp list` → connected |

- `codebuddy mcp add` without `--transport http` registers a stdio server, so include the flag. The CLI also accepts `Copy JSON` merged under `mcpServers` in `~/.codebuddy/.mcp.json`.
- Kilo reads both `kilo.json` and `kilo.jsonc`; merge `Copy JSON` under `mcp` or use `kilo mcp add kestrel --url '<url>'`. Without `--url` Kilo would add a local stdio server.
- Settings → Connections now offers **Copy CLI command** for WorkBuddy and Kilo. Run the copied command in Terminal, then use **Copy server URL** and paste it at the hidden prompt. This keeps the token out of shell history. The CLI still receives the URL as an argument and stores it in its configuration. Keep both private.
- On the test Mac, `~/.codebuddy/.mcp.json` did not exist and `~/.config/kilo/kilo.jsonc` had no `mcp` section, so neither CLI was registered before this check. Registering the entry through either method above is required; starting the server alone does not add clients.
- Live permission checks with the rebuilt app confirmed per-client grants, blanket auto-approval across page changes (denied on New Tab, allowed on the fixture page), Pause, Resume and Take over, plus the private-window denial fix from `c5d7852`.

## Verification boundaries

The Mac regression suite covers generated configuration and a local HTTP fixture for the bridge. Client versions, enterprise policies, sign-in and real agent tool calls need separate verification. For each client, record its version, whether the tool list appears, the metadata check above and whether stopping Kestrel blocks a fresh call. Never record the token.

## Local compatibility check · 13 December 2026

[1.1.0 scoped client verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116552999) repeated the four CLI connections successfully and denied all four after key rotation. The runner confirmed a rejected request and zero new successful handshakes for each revoked URL on the running listener.

The [WorkBuddy AI Desktop check](https://github.com/shay2000/Kestrel-chromium/actions/runs/49116811570) verified the pinned SHA-256 and code signature of the ARM64 international app version 5.12.4.46031840-59e2205b. Its initial screen showed Sign in, Privacy Policy and Terms. No connector, guest or MCP label was detected. No terms were accepted, no account was used and no login images were uploaded. The authenticated Desktop connector remains unverified.

[Runner report](https://github.com/shay2000/Kestrel-chromium/actions/runs/49067170952) at 03e08ee on macOS 26.7.3 and Xcode 26.6. The test started the Swift MCP listener with a disposable token, synthetic tab metadata and page reads disabled. Each CLI used a fresh home and temporary configuration. No provider session or model turn was involved.

| Client | Initialize | List tools | Call a browser tool | Account or UI |
| --- | --- | --- | --- | --- |
| Codex CLI 0.177.4 | Passed | Passed | Active-tab request succeeded against a synthetic tab | No sign-in tested |
| Claude Code 2.1.346 | Passed | Passed | Untested | Desktop app untested |
| Kilo CLI 7.8.40 | Passed | Passed | Untested | IDE untested |
| Tencent CodeBuddy CLI 2.191.0 | Passed | Passed | Untested | CLI only |
| Tencent WorkBuddy Desktop | Unverified | Unverified | Unverified | Sign-in screen observed in WorkBuddy AI 5.12.4 |

To reproduce, dispatch macOS desktop diagnostics with only audit_clients enabled. Check all four MCP acceptance lines for initialized=true, tools=true and exit=0. The script suppresses the client output because clients may echo their URL. Keep the endpoint and all credentials out of evidence.

For WorkBuddy Desktop, record the desktop version and whether custom HTTP servers are available. Use an empty chat and a synthetic local page. Start with both sharing switches off and confirm denial. Enable metadata only and confirm the title is returned and page text remains denied. Stop the server, reconnect using the old registration and verify no tool succeeds while stopped. Record only the outcome, never the URL, page or prompt.
