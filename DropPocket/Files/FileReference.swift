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
