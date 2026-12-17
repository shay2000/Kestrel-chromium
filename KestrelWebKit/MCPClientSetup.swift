import Foundation

enum MCPClientSetup: String, CaseIterable, Identifiable {
    case codex = "Codex"
    case workBuddy = "Tencent WorkBuddy"
    case kilo = "Kilo Code"
    case claudeCode = "Claude Code"
    case claudeDesktop = "Claude Desktop"
    case cursor = "Cursor"
    case vscode = "VS Code"
    case gemini = "Gemini CLI"
    case openCode = "OpenCode"
    case manual = "Other HTTP client"

    var id: String { rawValue }

    var instructions: String {
        switch self {
        case .codex: return "Connect to add Kestrel to your Codex configuration, then restart Codex. Disconnect removes only the managed entry."
        case .workBuddy: return "In desktop WorkBuddy, open Connectors and look for a custom MCP server. Choose Streamable HTTP and paste the server URL. For the WorkBuddy or CodeBuddy CLI, run the copied CLI command in Terminal and paste the server URL at the hidden prompt, or merge the kestrel entry under mcpServers in ~/.codebuddy/.mcp.json."
        case .kilo: return "In Kilo settings, open MCP servers and add a remote server with the copied URL. For the Kilo CLI, run the copied CLI command in Terminal and paste the server URL at the hidden prompt, or merge the kestrel entry under mcp in ~/.config/kilo/kilo.json or kilo.jsonc."
        case .claudeCode: return "Copy the setup command and run it in Terminal. Paste the server URL at the hidden prompt. Restart Claude Code and check /mcp."
        case .claudeDesktop: return "Install Kestrel in Applications first. In Claude Desktop → Settings → Developer → Edit Config, merge the kestrel entry under mcpServers. Restart Claude Desktop. The included bridge runs on this Mac."
        case .cursor: return "Merge the kestrel entry under mcpServers in ~/.cursor/mcp.json. Enable it in Cursor’s MCP settings."
        case .vscode: return "Run MCP: Open User Configuration in VS Code. Merge the kestrel entry under servers and start it from MCP: List Servers."
        case .gemini: return "Merge the kestrel entry under mcpServers in ~/.gemini/settings.json. Restart Gemini CLI and check /mcp."
        case .openCode: return "Merge the kestrel entry under mcp in ~/.config/opencode/opencode.json. Check the connection with opencode mcp list."
        case .manual: return "Add a Streamable HTTP server called kestrel in a desktop client running on this Mac. Paste the copied URL into its server address field."
        }
    }

    // Prompt separately so the endpoint is never part of shell history.
    static let claudeCommand = #"bash -c 'read -rs -p "Kestrel server URL: " endpoint && echo && claude mcp add --transport http --scope user kestrel "$endpoint"'"#
    static let example = "Use Kestrel to get the active tab title only. If access is disabled, tell me which permission to enable. Do not navigate or change the page."

    /// Keep client credentials out of the copied command and shell history.
    var cliCommand: String? {
        let command: String
        switch self {
        case .workBuddy: command = "codebuddy mcp add --transport http --scope user kestrel"
        case .kilo: command = "kilo mcp add kestrel --url"
        default: return nil
        }
        return #"bash -c 'IFS= read -rs -p "Kestrel server URL: " endpoint && echo && { [[ "$endpoint" =~ ^http://127[.]0[.]0[.]1:52768/mcp/[a-f0-9]{64}/mcp$ ]] || { echo "Invalid Kestrel server URL" >&2; exit 1; }; \#(command) "$endpoint"; }'"#
    }

    func configuration(endpoint: String, bundle: URL = Bundle.main.bundleURL) -> String? {
        guard endpoint.range(of: #"\Ahttp://127\.0\.0\.1:52768/mcp/[a-f0-9]{64}/mcp\z"#,
                             options: .regularExpression) != nil else { return nil }
        let root: String
        let server: [String: Any]
        switch self {
        case .kilo, .openCode:
            root = "mcp"
            server = ["type": "remote", "url": endpoint, "oauth": false]
        case .claudeDesktop:
            root = "mcpServers"
            server = ["command": bundle.appendingPathComponent("Contents/MacOS/KestrelMCPBridge").path,
                      "args": [String](), "env": ["KESTREL_MCP_URL": endpoint]]
        case .workBuddy, .vscode:
            root = self == .vscode ? "servers" : "mcpServers"
            server = ["type": "http", "url": endpoint]
        case .cursor:
            root = "mcpServers"
            server = ["url": endpoint]
        case .gemini:
            root = "mcpServers"
            server = ["httpUrl": endpoint]
        case .codex, .claudeCode, .manual: return nil
        }
        guard let data = try? JSONSerialization.data(withJSONObject: [root: ["kestrel": server]],
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
