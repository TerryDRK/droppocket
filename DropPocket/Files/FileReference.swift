import Foundation

// A drag session retains these references even if a row leaves the shelf.
final class FileReference: Sendable {
    enum Identity: Hashable, Sendable {
        case inode(volume: UInt64, number: UInt64)
        case path(URL)
    }

    let url: URL
    let identity: Identity
    let isDirectory: Bool
    let bytes: Int64?
    private let scoped: Bool

    static func inspect(_ urls: [URL]) async -> [FileReference] {
        await Task.detached(priority: .userInitiated) {
            urls.compactMap { FileReference($0) }
        }.value
    }

    private init?(_ url: URL) {
        guard url.isFileURL else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        let manager = FileManager.default
        guard manager.isReadableFile(atPath: url.path),
              let attributes = try? manager.attributesOfItem(atPath: url.path),
              let type = attributes[.type] as? FileAttributeType,
              type == .typeRegular || type == .typeDirectory || type == .typeSymbolicLink else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        self.url = url
        self.scoped = scoped
        isDirectory = type == .typeDirectory
        bytes = isDirectory ? nil : (attributes[.size] as? NSNumber)?.int64Value
        if let device = attributes[.systemNumber] as? NSNumber,
           let inode = attributes[.systemFileNumber] as? NSNumber, inode.uint64Value != 0 {
            identity = .inode(volume: device.uint64Value, number: inode.uint64Value)
        } else {
            identity = .path(url.standardizedFileURL)
        }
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
