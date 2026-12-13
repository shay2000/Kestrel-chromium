import Foundation
#if canImport(SQLite3)
import SQLite3
#endif

enum LocalSearch {
    enum Action: Equatable {
        case history, downloads, settings, newTab, workspace(UUID), answer(String)
    }
    struct Match: Equatable {
        let title: String
        let action: Action
    }

    static func isLocal(_ query: String) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.hasPrefix(">") || text.hasPrefix("=") ||
            (text.contains(where: { "+-*/".contains($0) }) &&
             text.allSatisfy { "0123456789.+-*/() ".contains($0) })
    }

    static func matches(_ query: String, workspaces: [BrowserWorkspace]) -> [Match] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isLocal(text) else { return [] }
        if text.hasPrefix(">") {
            let prefix = text.dropFirst().trimmingCharacters(in: .whitespaces)
            let actions = [Match(title: "History", action: .history), Match(title: "Downloads", action: .downloads),
                           Match(title: "Settings", action: .settings), Match(title: "New tab", action: .newTab)]
            let choices = actions + workspaces.map { Match(title: "Workspace · " + $0.name, action: .workspace($0.id)) }
            return choices.filter { prefix.isEmpty || $0.title.localizedCaseInsensitiveContains(prefix) }
        }
        guard let answer = calculate(text) else { return [] }
        return [Match(title: answer, action: .answer(answer))]
    }

    // Parse a small arithmetic grammar locally. Never evaluate user input as code.
    static func calculate(_ text: String) -> String? {
        guard text.utf8.count <= 128 else { return nil }
        let chars = Array(text.hasPrefix("=") ? text.dropFirst() : text[...])
        var i = 0
        func take(_ c: Character) -> Bool {
            while i < chars.count && chars[i] == " " { i += 1 }
            guard i < chars.count && chars[i] == c else { return false }
            i += 1
            return true
        }
        func atom() -> Double? {
            if take("-") { return atom().map { -$0 } }
            if take("(") {
                guard let x = expression(), take(")") else { return nil }
                return x
            }
            let start = i
            while i < chars.count && "0123456789.".contains(chars[i]) { i += 1 }
            return Double(String(chars[start..<i]))
        }
        func product() -> Double? {
            guard var x = atom() else { return nil }
            while i < chars.count {
                if take("*") { guard let y = atom() else { return nil }; x *= y }
                else if take("/") { guard let y = atom(), y != 0 else { return nil }; x /= y }
                else { break }
            }
            return x
        }
        func expression() -> Double? {
            guard var x = product() else { return nil }
            while i < chars.count {
                if take("+") { guard let y = product() else { return nil }; x += y }
                else if take("-") { guard let y = product() else { return nil }; x -= y }
                else { break }
            }
            return x
        }
        guard let result = expression(), result.isFinite, i == chars.count else { return nil }
        return String(format: "%.12g", locale: Locale(identifier: "en_US_POSIX"), result)
    }

    static func clean(_ original: URL) -> URL {
        guard ["http", "https"].contains(original.scheme?.lowercased()),
              var parts = URLComponents(url: original, resolvingAgainstBaseURL: false),
              let raw = parts.percentEncodedQuery else { return original }
        let items = raw.components(separatedBy: "&")
        var kept = [String]()
        for item in items {
            guard let name = item.components(separatedBy: "=").first?.removingPercentEncoding?.lowercased(),
                  !name.contains("signature"), !name.hasPrefix("x-amz-"), !name.hasPrefix("x-goog-"),
                  !["sig","s","token","access_token","expires","policy","key-pair-id","hmac","hash","auth","jwt"].contains(name)
            else { return original }
            if !name.hasPrefix("utm_") && !["gclid","fbclid","msclkid","mc_eid","mc_cid"].contains(name) {
                kept.append(item)
            }
        }
        guard kept.count != items.count else { return original }
        parts.percentEncodedQuery = kept.isEmpty ? nil : kept.joined(separator: "&")
        return parts.url ?? original
    }
}

#if canImport(SQLite3)
/// Read this profile's Chromium history on demand. No secondary history database
/// or cached titles survive a query. Busy or incompatible schemas yield no rows.
enum ProfileHistory {
    static func search(_ query: String, path: URL? = nil) -> [BrowserBookmark] {
        guard query.count >= 2, query.utf8.count <= 256, !LocalSearch.isLocal(query),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return [] }
        let file = path ?? BrowserProfile.chromiumRoot(support).appendingPathComponent("Default/History")
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "SELECT url,title FROM urls WHERE hidden=0 ORDER BY last_visit_time DESC LIMIT 1500", -1, &statement, nil) == SQLITE_OK else { return [] }
        var pages = [BrowserBookmark]()
        var seen = Set<String>()
        while pages.count < 12, sqlite3_step(statement) == SQLITE_ROW {
            guard sqlite3_column_bytes(statement, 0) <= 2048, let raw = sqlite3_column_text(statement, 0),
                  sqlite3_column_bytes(statement, 1) <= 2048, let name = sqlite3_column_text(statement, 1) else { continue }
            let address = String(cString: raw), title = String(cString: name)
            guard address.localizedCaseInsensitiveContains(query) || title.localizedCaseInsensitiveContains(query),
                  let url = URLNormalisation.explicitHTTPURL(from: address),
                  url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
                  !url.path.lowercased().contains("/mcp/"), seen.insert(address).inserted else { continue }
            pages.append(BrowserBookmark(title: title, urlString: address))
        }
        return pages
    }
}
#endif
