import Foundation

// Claude Desktop launches this adapter from the installed app. It has no
// Keychain access or browser privileges. Only the existing server handles tools.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@main
struct KestrelMCPBridge {
    static func main() async {
        guard let raw = ProcessInfo.processInfo.environment["KESTREL_MCP_URL"],
              raw.range(of: #"\Ahttp://127\.0\.0\.1:52768/mcp/[a-f0-9]{64}/mcp\z"#,
                        options: .regularExpression) != nil, let url = URL(string: raw) else {
            fputs("Invalid Kestrel MCP configuration. Copy it again from Connections.\n", stderr)
            exit(1)
        }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        while let line = readLine() {
            guard line.utf8.count <= 256 * 1024 else { exit(1) }
            let data = Data(line.utf8)
            guard let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  message["jsonrpc"] as? String == "2.0", message["method"] is String else { continue }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = data
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            do {
                let (result, response) = try await session.data(for: request)
                guard let id = message["id"] else { continue }
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let reply = try JSONSerialization.jsonObject(with: result) as? [String: Any],
                      reply["jsonrpc"] as? String == "2.0",
                      (reply["id"] as? NSObject)?.isEqual(id) == true else { throw URLError(.badServerResponse) }
                try write(reply)
            } catch {
                guard let id = message["id"] else { continue }
                try? write(["jsonrpc": "2.0", "id": id, "error": ["code": -32000,
                    "message": "Check that Kestrel is open and local MCP connections are running."]])
            }
        }
    }

    static func write(_ message: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(10)
        try FileHandle.standardOutput.write(contentsOf: data)
    }
}
