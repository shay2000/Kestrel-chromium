# Connect an agent to Kestrel on this Mac

**1.0.3 Preview 1** has a manual route for HTTP clients. Open Settings → Connections, enable local MCP connections, then expand Manual setup and other MCP clients and copy the server URL. If the server is paused, switch it off and on. Claude Desktop's bundled bridge requires the development build.

## 1.0.4 development build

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

Permissions apply to every connected client. An agent may send returned data to its provider. Browser actions still require Kestrel approval. **Stop server** pauses access for all clients. Remove individual registrations in each client's settings.

## Verification boundaries

The Mac regression suite covers generated configuration and a local HTTP fixture for the bridge. Client versions, enterprise policies, sign-in and real agent tool calls need separate verification. For each client, record its version, whether the tool list appears, the metadata check above and whether stopping Kestrel blocks a fresh call. Never record the token.
