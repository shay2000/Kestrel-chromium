#if canImport(CefKit) && canImport(SwiftUI)
import AppKit
import CefKit
import SwiftUI

/// CEF takes a final destination and may replace an existing file. Reserve
/// names across ordinary windows until CEF finishes or the browser goes away.
/// Chromium still owns writing the file, quarantine and cancellation.
@MainActor
final class DownloadDestinations {
    static let shared = DownloadDestinations()
    private final class Pending {
        var paths: [UInt32: URL] = [:]
    }
    private let owners = NSMapTable<AnyObject, Pending>(keyOptions: [.weakMemory, .objectPointerPersonality],
                                                      valueOptions: .strongMemory)

    func reserve(_ name: String, in directory: URL, owner: AnyObject, id: UInt32) -> URL? {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0"),
              directory.isFileURL else { return nil }
        let directory = directory.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue, access(directory.path, W_OK | X_OK) == 0 else { return nil }
        let pending = owners.object(forKey: owner) ?? Pending()
        if let existing = pending.paths[id] { return existing }
        let occupied = Set((owners.objectEnumerator()?.allObjects as? [Pending] ?? [])
            .flatMap { $0.paths.values.map { $0.path.lowercased() } })
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        for index in 0...100 {
            let suffix = ext.isEmpty ? "" : "." + ext
            let candidate = index == 0 ? name : "\(stem) (\(index))\(suffix)"
            let file = directory.appendingPathComponent(candidate, isDirectory: false)
            guard !occupied.contains(file.path.lowercased()) else { continue }
            // Check directory entries without following dangling symlinks.
            var info = stat()
            guard lstat(file.path, &info) != 0 else { continue }
            guard errno == ENOENT else { return nil }
            pending.paths[id] = file
            owners.setObject(pending, forKey: owner)
            return file
        }
        return nil
    }

    func release(owner: AnyObject, id: UInt32) {
        owners.object(forKey: owner)?.paths.removeValue(forKey: id)
    }
}

/// Keep transfers separate from the tab publisher. A progress update should
/// only redraw the shelf. Chromium owns the on-disk history and retry logic.
@MainActor
final class DownloadShelf: ObservableObject {
    struct Entry: Identifiable {
        let tabID: UUID
        let transfer: CefDownload
        var direct = false
        var canRestart: Bool { direct && transfer.isInterrupted && transfer.isCanceled }
        struct ID: Hashable {
            let tab: UUID
            let transfer: UInt32
        }
        var id: ID { ID(tab: tabID, transfer: transfer.id) }
        var active: Bool { !transfer.isComplete && !transfer.isCanceled }
        var action: String {
            if transfer.isInterrupted { return "Retry" }
            return transfer.isPaused ? "Resume" : "Pause"
        }
        var file: URL? {
            guard transfer.isComplete, let file = transfer.fullPath, file.isFileURL,
                  let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
                  attributes[.type] as? FileAttributeType == .typeRegular else { return nil }
            return file
        }
        var name: String { transfer.fullPath?.lastPathComponent ?? transfer.url?.lastPathComponent ?? "Download" }
        var status: String {
            if transfer.isInterrupted { return "Interrupted" }
            if transfer.isCanceled { return "Cancelled" }
            if transfer.isComplete { return file == nil ? "File unavailable" : "Complete" }
            if transfer.isPaused { return "Paused" }
            let received = ByteCountFormatter.string(fromByteCount: transfer.receivedBytes, countStyle: .file)
            guard transfer.totalBytes > 0 else { return received }
            let total = ByteCountFormatter.string(fromByteCount: transfer.totalBytes, countStyle: .file)
            let fraction = min(1, max(0, Double(transfer.receivedBytes) / Double(transfer.totalBytes)))
            return "\(received) of \(total) · \(Int(fraction * 100))%"
        }
    }
    @Published private(set) var entries: [Entry] = []
    var protectedTabs: Set<UUID> { Set(entries.filter(\.active).map(\.tabID)) }

    func update(_ transfer: CefDownload, tab: UUID, direct: Bool = false) {
        let row = Entry(tabID: tab, transfer: transfer, direct: direct)
        var next = entries
        if let index = next.firstIndex(where: { $0.id == row.id }) {
            // Keep the first terminal result even if cancellation races completion.
            if !next[index].active {
                // A repeated interruption can establish direct-link retry eligibility.
                // Never attach that permission to a different transfer snapshot.
                guard row.canRestart, !next[index].direct, next[index].transfer == transfer else { return }
            }
            next[index] = row
        } else {
            next.insert(row, at: 0)
        }
        var finished = 0
        entries = next.filter {
            if $0.active { return true }
            finished += 1
            return finished <= 20
        }
    }

    func detach(_ tab: UUID) {
        entries.removeAll { $0.tabID == tab && $0.active }
    }

    func removeInterrupted(_ id: Entry.ID) { entries.removeAll { $0.id == id && $0.canRestart } }

    func clearFinished() { entries.removeAll { !$0.active } }
}

struct DownloadShelfButton: View {
    @ObservedObject var shelf: DownloadShelf
    let control: (DownloadShelf.Entry, DownloadCommand) -> Void
    let retry: (DownloadShelf.Entry) -> Void
    let showAll: () -> Void
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: shelf.protectedTabs.isEmpty ? "arrow.down.circle" : "arrow.down.circle.fill")
                .frame(width: 26, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Downloads").accessibilityLabel("Recent downloads")
        .popover(isPresented: $open) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Downloads").font(.headline)
                    Spacer()
                    Button("Clear finished") { shelf.clearFinished() }
                        .disabled(!shelf.entries.contains { !$0.active })
                }
                if shelf.entries.isEmpty {
                    Text("No downloads this session.").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(shelf.entries) { entry in
                                transferRow(entry)
                            }
                        }
                    }.frame(height: min(310, CGFloat(shelf.entries.count) * 64))
                }
                Divider()
                Button("All downloads and retry options…") { open = false; showAll() }
            }.padding(16).frame(width: 354)
        }
    }

    private func transferRow(_ entry: DownloadShelf.Entry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name).lineLimit(1).truncationMode(.middle)
                Text(entry.status).font(KestrelTypography.chromeDetail).foregroundStyle(ChromeInk.supporting)
                if entry.active {
                    if entry.transfer.totalBytes > 0 {
                        ProgressView(value: min(1, max(0, Double(entry.transfer.receivedBytes) / Double(entry.transfer.totalBytes))))
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if entry.active {
                Button(entry.action) {
                    control(entry, entry.transfer.isInterrupted || entry.transfer.isPaused ? .resume : .pause)
                }
                Button("Cancel") { control(entry, .cancel) }
            } else if entry.canRestart {
                Button("Retry") { retry(entry) }
            } else if entry.transfer.isInterrupted {
                Button("Retry…") { open = false; showAll() }
            } else if entry.file != nil {
                Image(systemName: "doc.fill")
                    .frame(width: 24, height: 28).contentShape(Rectangle())
                    .onDrag {
                        guard let file = entry.file else { return NSItemProvider() }
                        return NSItemProvider(object: file as NSURL)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Drag this file").accessibilityIdentifier("download-file-drag")
                    .help("Drag this file")
                Button("Reveal") {
                    if let file = entry.file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }.help("Reveal in Finder")
            }
        }.frame(minHeight: 48)
    }
}
#endif
