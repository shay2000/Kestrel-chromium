import Darwin
import Foundation

/// Only link records from a file explicitly selected for review. No source profile access.
struct BrowserTransfer: Identifiable {
    enum Field: String, CaseIterable, Hashable {
        case bookmarks, history, tabs, pins
        var label: String { self == .history ? "History suggestions" : rawValue.capitalized }
    }
    struct Link: Codable {
        let url: String
        let title: String?
        let tags: [String]?
        let folders: [String]?
        let folderOrdinals: [Int]?
    }

    private struct BookmarkExport: Encodable {
        let kestrelLinks = 1
        let bookmarks: [Link]
    }

    /// Explicit local export only. Skip whole links with potentially sensitive
    /// query/fragment fields instead of changing the destination silently.
    static func exportBookmarks(_ items: [BrowserBookmark], html: Bool = false) throws -> (data: Data, skipped: Int) {
        guard items.count <= BrowserBookmarkImporter.maximumBookmarks else {
            throw BrowserBookmarkImporter.ImportError.fileTooLarge
        }
        let links = try items.compactMap { page -> Link? in
            guard page.urlString.utf8.count <= 2048, page.normalizedURLString != nil,
                  let url = URL(string: page.urlString), url.query == nil, url.fragment == nil,
                  !url.path.lowercased().contains("/mcp/") else { return nil }
            try validatePath(page.folders, ordinals: page.folderOrdinals)
            return Link(url: page.urlString, title: String(page.title.prefix(160)), tags: boundedTags(page.tags),
                        folders: BrowserBookmark.folderPath(page.folders), folderOrdinals: page.folderOrdinals)
        }
        let data = try html ? bookmarkHTML(links) : JSONEncoder().encode(BookmarkExport(bookmarks: links))
        guard data.count <= BrowserBookmarkImporter.maximumFileBytes else {
            throw BrowserBookmarkImporter.ImportError.fileTooLarge
        }
        return (data, items.count - links.count)
    }

    private static func validatePath(_ folders: [String]?, ordinals: [Int]?) throws {
        guard (folders?.count ?? 0) <= BrowserBookmark.maximumFolderDepth else {
            throw BrowserBookmarkImporter.ImportError.folderDepth
        }
        guard let ordinals else { return }
        guard let folders, folders.count == ordinals.count, !folders.isEmpty,
              folders == BrowserBookmark.folderPath(folders), ordinals.allSatisfy({ $0 >= 0 }) else {
            throw BrowserBookmarkImporter.ImportError.malformedFile
        }
    }

    private static func bookmarkHTML(_ links: [Link]) throws -> Data {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }
        var output = Data("""
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>

        """.utf8)
        var path: [String] = []
        var ordinals: [Int] = []
        for link in links {
            let next = link.folders ?? []
            let nextOrdinals = link.folderOrdinals ?? Array(repeating: 0, count: next.count)
            var shared = 0
            while shared < path.count, shared < next.count,
                  path[shared] == next[shared], ordinals[shared] == nextOrdinals[shared] {
                shared += 1
            }
            for _ in path.dropFirst(shared) { output.append(contentsOf: "</DL><p>\n".utf8) }
            for folder in next.dropFirst(shared) {
                output.append(contentsOf: "<DT><H3>\(escape(folder))</H3>\n<DL><p>\n".utf8)
            }
            path = next
            ordinals = nextOrdinals
            output.append(contentsOf: "<DT><A HREF=\"\(escape(link.url))\">\(escape(link.title ?? ""))</A>\n".utf8)
            guard output.count <= BrowserBookmarkImporter.maximumFileBytes else {
                throw BrowserBookmarkImporter.ImportError.fileTooLarge
            }
        }
        for _ in 0...path.count { output.append(contentsOf: "</DL><p>\n".utf8) }
        return output
    }

    private static func boundedTags(_ tags: [String]?) -> [String]? {
        guard let tags else { return nil }
        let values = tags.prefix(10).map { String($0.prefix(36)) }.filter { !$0.isEmpty }
        return values.isEmpty ? nil : values
    }

    let id = UUID()
    var pages: [Field: [BrowserBookmark]] = [:]
    var conflicts: [Field: Int] = [:]
    var excluded = 0

    static func read(_ url: URL, duringRead: (() -> Void)? = nil) throws -> BrowserTransfer {
        // A picker URL can cache the size of an earlier, corrupt export. Check the
        // opened descriptor and take a nonblocking shared lock for this read only.
        guard url.isFileURL else { throw BrowserBookmarkImporter.ImportError.unsupportedFormat }
        let fd = Darwin.open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC | O_SHLOCK)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw BrowserBookmarkImporter.ImportError.unsupportedFormat
        }
        let limit = BrowserBookmarkImporter.maximumFileBytes
        guard info.st_size <= limit else { throw BrowserBookmarkImporter.ImportError.fileTooLarge }
        var data = Data()
        while data.count <= limit, let bytes = try handle.read(upToCount: limit + 1 - data.count), !bytes.isEmpty {
            data.append(bytes)
        }
        duringRead?()
        var after = stat()
        guard data.count == info.st_size, fstat(fd, &after) == 0, after.st_size == info.st_size,
              after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec else {
            throw BrowserBookmarkImporter.ImportError.malformedFile
        }
        return try parse(data, filename: url.lastPathComponent)
    }

    static func parse(_ data: Data, filename: String) throws -> BrowserTransfer {
        guard data.count <= BrowserBookmarkImporter.maximumFileBytes else {
            throw BrowserBookmarkImporter.ImportError.fileTooLarge
        }
        var result = BrowserTransfer()
        var root: [String: Any]?
        if filename.lowercased().hasSuffix(".json") {
            do {
                root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            } catch {
                throw BrowserBookmarkImporter.ImportError.malformedFile
            }
        }
        if let root, root["kestrelLinks"] != nil || root["Browser History"] != nil {
            let portable = root["kestrelLinks"] != nil
            if portable {
                guard root["kestrelLinks"] as? Int == 1 else {
                    throw BrowserBookmarkImporter.ImportError.unsupportedVersion
                }
            }
            var count = 0
            for field in Field.allCases {
                if !portable && field != .history { continue }
                guard let raw = root[portable ? field.rawValue : "Browser History"] as? [Any] else { continue }
                count += raw.count
                guard count <= BrowserBookmarkImporter.maximumBookmarks else { throw BrowserBookmarkImporter.ImportError.fileTooLarge }
                let links: [Link]
                do {
                    links = try JSONDecoder().decode([Link].self, from: JSONSerialization.data(withJSONObject: raw))
                } catch {
                    throw BrowserBookmarkImporter.ImportError.malformedFile
                }
                result.pages[field] = try links.map { link in
                    var page = BrowserBookmark(title: link.title ?? "", urlString: link.url)
                    if field == .bookmarks {
                        try validatePath(link.folders, ordinals: link.folderOrdinals)
                        page.folderOrdinals = link.folderOrdinals
                        page.tags = boundedTags(link.tags)
                        page.folders = BrowserBookmark.folderPath(link.folders)
                    }
                    return page
                }
            }
        } else {
            result.pages[.bookmarks] = try BrowserBookmarkImporter.records(data: data, filename: filename)
        }
        guard result.pages.values.contains(where: { !$0.isEmpty }) else {
            throw BrowserBookmarkImporter.ImportError.malformedFile
        }
        for field in Field.allCases {
            guard let pages = result.pages[field] else { continue }
            result.pages[field] = pages.compactMap { item in
                guard item.urlString.utf8.count <= 2048, item.normalizedURLString != nil,
                      let url = URL(string: item.urlString), !url.path.lowercased().contains("/mcp/"),
                      field == .bookmarks || (url.query == nil && url.fragment == nil) else {
                    result.excluded += 1
                    return nil
                }
                var page = BrowserBookmark(title: String(item.title.prefix(160)), urlString: item.urlString)
                page.tags = item.tags
                page.folders = item.folders
                page.folderOrdinals = item.folderOrdinals
                return page
            }
        }
        return result
    }

    func review(bookmarks: [BrowserBookmark], history: [BrowserBookmark], tabs: [BrowserTab],
                selected: Set<Field>) -> BrowserTransfer {
        var result = self
        var open = Set(tabs.compactMap { BrowserBookmark(title: "", urlString: $0.urlString).normalizedURLString })
        var slots = max(0, 200 - tabs.count)
        let pins = tabs.filter(\.isPinned)
        for field in [Field.pins, .tabs, .bookmarks, .history] {
            guard let items = pages[field] else { continue }
            var seen = open
            var limit = slots
            switch field {
            case .bookmarks, .history:
                let existing = field == .history ? history : bookmarks
                seen = Set(existing.compactMap(\.normalizedURLString))
                limit = max(0, (field == .history ? 500 : 10000) - existing.count)
            case .pins: limit = min(slots, max(0, PinnedTabArchive.maximumCount - pins.count))
            case .tabs: break
            }
            var accepted = [BrowserBookmark]()
            for page in items {
                guard let key = page.normalizedURLString, seen.insert(key).inserted else {
                    result.conflicts[field, default: 0] += 1
                    continue
                }
                guard accepted.count < limit else { result.excluded += 1; continue }
                accepted.append(page)
            }
            if field == .pins && PinnedTabArchive.encode(pins + Self.tabs(accepted, pinned: true)) == nil {
                result.excluded += accepted.count
                accepted = []
            }
            if selected.contains(field) && field == .pins {
                open.formUnion(accepted.compactMap(\.normalizedURLString))
                slots -= accepted.count
            }
            result.pages[field] = accepted
        }
        return result
    }

    static func tabs(_ pages: [BrowserBookmark], pinned: Bool) -> [BrowserTab] {
        pages.map { BrowserTab(id: $0.id, title: $0.displayTitle, urlString: $0.urlString, isPinned: pinned) }
    }
}
