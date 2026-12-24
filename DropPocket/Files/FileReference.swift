import Foundation

// A drag session retains these references even if a row leaves the shelf.
final class FileReference: Sendable {
    enum Identity: Hashable, Codable, Sendable {
        case inode(volume: String, number: UInt64)
        case path(URL)
    }

    struct Bookmark: Codable, Equatable, Sendable {
        let lastURL: URL
        let identity: Identity
        let data: Data?
    }

    let url: URL
    let identity: Identity
    let isDirectory: Bool
    let bytes: Int64?
    let available: Bool
    let bookmark: Bookmark?
    var owned: Bool { bookmark == nil }
    private let scoped: Bool

    static func inspect(_ urls: [URL], persist: Bool = false) async -> [FileReference] {
        await Task.detached(priority: .userInitiated) {
            urls.compactMap { FileReference($0, persist: persist) }
        }.value
    }

    private static func identity(at url: URL, attributes: [FileAttributeKey: Any]) -> Identity {
        guard let inode = attributes[.systemFileNumber] as? NSNumber, inode.uint64Value != 0,
              let device = attributes[.systemNumber] as? NSNumber else { return .path(url.standardizedFileURL) }
        let volume = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        return .inode(volume: volume ?? device.stringValue, number: inode.uint64Value)
    }

    func matchesSource() -> Bool {
        guard available, let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              FileManager.default.isReadableFile(atPath: url.path) else { return false }
        return Self.identity(at: url, attributes: attrs) == identity
    }

    init?(_ url: URL, owned: Bool = false, persist: Bool = false, previous: Bookmark? = nil) {
        guard url.isFileURL, !["", "/", ".", ".."].contains(url.lastPathComponent) else { return nil }
        let scoped = !owned && url.startAccessingSecurityScopedResource()
        let manager = FileManager.default
        guard manager.isReadableFile(atPath: url.path),
              let attributes = try? manager.attributesOfItem(atPath: url.path),
              let type = attributes[.type] as? FileAttributeType,
              type == .typeRegular || type == .typeDirectory || (!owned && type == .typeSymbolicLink) else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        self.url = url
        self.scoped = scoped
        available = true
        isDirectory = type == .typeDirectory
        bytes = isDirectory ? nil : (attributes[.size] as? NSNumber)?.int64Value
        identity = Self.identity(at: url, attributes: attributes)
        if owned {
            bookmark = nil
        } else {
            let data = persist ? try? url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil, relativeTo: nil
            ) : nil
            bookmark = Bookmark(lastURL: url, identity: identity, data: data ?? previous?.data)
        }
    }

    // A placeholder supplies only a label and the original identity. Never
    // open a path merely because a matching filename reappeared there.
    init(unavailable url: URL, directory: Bool, bookmark: Bookmark?) {
        self.url = url
        self.bookmark = bookmark
        identity = bookmark?.identity ?? .path(url)
        isDirectory = directory
        bytes = nil
        available = false
        scoped = false
    }

    static func resolve(_ bookmark: Bookmark, directory: Bool) -> FileReference {
        var stale = false
        if case .inode = bookmark.identity, let data = bookmark.data,
           let resolved = try? URL(resolvingBookmarkData: data,
                                   options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                   relativeTo: nil, bookmarkDataIsStale: &stale),
           let file = FileReference(resolved, persist: stale || resolved != bookmark.lastURL, previous: bookmark),
           file.isDirectory == directory, file.identity == bookmark.identity {
            return file
        }
        return FileReference(unavailable: bookmark.lastURL, directory: directory, bookmark: bookmark)
    }

    deinit {
        if scoped { url.stopAccessingSecurityScopedResource() }
    }
}

// Serialize directory walks away from the UI. Report an unknown total if any
// entry cannot be inspected. DirectoryEnumerator does not follow symlinks.
actor FolderSizer {
    static let shared = FolderSizer()

    func measure(_ file: FileReference) -> Int64? {
        var failed = false
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        guard !Task.isCancelled, file.isDirectory,
              let walker = FileManager.default.enumerator(
                at: file.url, includingPropertiesForKeys: Array(keys),
                errorHandler: { _, _ in failed = true; return false }
              ) else { return nil }
        var total: Int64 = 0
        for case let entry as URL in walker {
            guard !Task.isCancelled, let values = try? entry.resourceValues(forKeys: keys) else { return nil }
            if values.isDirectory == true && values.isSymbolicLink != true { continue }
            guard let bytes = values.fileSize else { return nil }
            let sum = total.addingReportingOverflow(Int64(bytes))
            guard !sum.overflow else { return nil }
            total = sum.partialValue
        }
        return failed ? nil : total
    }
}
