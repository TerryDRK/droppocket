import Darwin
import Foundation

struct SavedItem: Codable, Sendable {
    let id: UUID
    let name: String
    let directory: Bool
    let bookmark: FileReference.Bookmark?
    let archive: ZIPInfo?

    init(id: UUID, file: FileReference, archive: ZIPInfo? = nil) {
        self.id = id
        name = file.url.lastPathComponent
        directory = file.isDirectory
        bookmark = file.bookmark
        self.archive = archive
    }
}

struct Removal: Codable, Identifiable, Sendable {
    var id: UUID { item.id }
    let item: SavedItem
    let position: Int
    let expires: Date
}

struct PocketManifest: Codable, Sendable {
    var version = 1
    var items: [SavedItem] = []
    var selected: Set<UUID> = []
    var focus: UUID?
    var anchor: UUID?
    var removed: [Removal] = []
    var deleting: Set<UUID> = []

    func validate() throws {
        let records = items + removed.map(\.item)
        let ids = Set(records.map(\.id))
        guard version == 1, ids.count == records.count, ids.isDisjoint(with: deleting),
              removed.allSatisfy({ $0.item.bookmark == nil && $0.position >= 0 }),
              selected.isSubset(of: Set(items.map(\.id))),
              focus.map(selected.contains) != false, anchor.map(selected.contains) != false,
              records.allSatisfy({ record in
                  let name = record.name
                  return (record.archive == nil || (record.bookmark == nil && !record.directory))
                      && !name.isEmpty && name != "." && name != ".." && !name.contains("/")
                      && !name.contains("\0") && record.bookmark?.lastURL.isFileURL != false
              }) else { throw CocoaError(.fileReadCorruptFile) }
    }
}

struct LoadedItem: Sendable {
    let id: UUID
    let file: FileReference
    var archive: ZIPInfo?
}

// Hold a per-job lock while streaming, without monopolizing the manifest lock.
final class ZIPStage: Sendable {
    let id: UUID
    let folder: URL
    let output: URL
    private let fd: Int32

    init(id: UUID, folder: URL, name: String) throws {
        self.id = id
        self.folder = folder
        output = folder.appendingPathComponent(name)
        fd = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        close(fd)
    }
}

// All paths used for cleanup are constructed from app-owned IDs. External
// bookmark URLs and user filenames are never inputs to removeItem.
actor PocketLibrary {
    nonisolated let root: URL
    private let manager = FileManager.default
    private var manifestURL: URL { root.appendingPathComponent("manifest.json") }
    private var loaded = false
    private var lastWrite: Data?

    init(root: URL) {
        self.root = root
    }

    static func applicationLibrary() -> PocketLibrary {
        PocketLibrary(root: URL.applicationSupportDirectory.appendingPathComponent("DropPocket"))
    }

    private func ensureDirectory(_ url: URL) throws {
        try manager.createDirectory(at: url, withIntermediateDirectories: true)
        guard try manager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory
        else { throw CocoaError(.fileReadNoPermission) }
    }

    private func directory(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try ensureDirectory(url)
        return url
    }

    private func existingManifest() throws -> Data? {
        do { return try Data(contentsOf: manifestURL) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    // Serialize publication and staging cleanup across running builds, too.
    private func lock() throws -> Int32 {
        try ensureDirectory(root)
        let fd = Darwin.open(root.appendingPathComponent(".lock").path,
                             O_CREAT | O_RDWR | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        return fd
    }

    func load() throws -> (PocketManifest, [LoadedItem], needsSave: Bool) {
        loaded = false
        let fd = try lock()
        defer { close(fd) }
        let data = try existingManifest()
        var manifest = try data.map { try JSONDecoder().decode(PocketManifest.self, from: $0) } ?? PocketManifest()
        try manifest.validate()
        let staging = try directory("Staging")
        for url in try manager.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
            where url.pathExtension == "partial" && UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil {
            let lease = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK)
            guard lease >= 0 else { continue }
            defer { close(lease) }
            try? manager.removeItem(at: url)
        }
        // A copy may have finished its atomic move just before a crash.
        // Only adopt a complete single-entry directory with our canonical ID.
        let originalCount = manifest.items.count
        let known = Set(manifest.items.map(\.id)).union(manifest.removed.map(\.id)).union(manifest.deleting)
        let items = try directory("Items")
        for parent in try manager.contentsOfDirectory(at: items, includingPropertiesForKeys: nil) {
            guard let id = UUID(uuidString: parent.lastPathComponent), id.uuidString == parent.lastPathComponent,
                  !known.contains(id),
                  (try? manager.attributesOfItem(atPath: parent.path)[.type] as? FileAttributeType) == .typeDirectory,
                  let entries = try? manager.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil),
                  entries.count == 1, let file = FileReference(entries[0], owned: true) else { continue }
            manifest.items.append(SavedItem(id: id, file: file))
        }
        let files = try manifest.items.map { try resolve($0) }
        lastWrite = data
        loaded = true
        let refreshed = zip(files, manifest.items).contains {
            $0.file.bookmark != $1.bookmark || $0.file.url.lastPathComponent != $1.name
        }
        return (manifest, files, originalCount != files.count || refreshed || !manifest.deleting.isEmpty)
    }

    func save(_ manifest: PocketManifest) throws {
        guard loaded else { throw CocoaError(.fileWriteNoPermission) }
        try manifest.validate()
        let data = try JSONEncoder().encode(manifest)
        let fd = try lock()
        defer { close(fd) }
        guard try existingManifest() == lastWrite else { throw CocoaError(.fileWriteFileExists) }
        try data.write(to: manifestURL, options: .atomic)
        lastWrite = data
        // A crash after publication leaves an idempotent deletion record.
        if !manifest.deleting.isEmpty {
            let items = try directory("Items")
            for id in manifest.deleting {
                let url = items.appendingPathComponent(id.uuidString)
                do { try manager.removeItem(at: url) }
                catch let error as CocoaError where error.code == .fileNoSuchFile { continue }
            }
            var completed = manifest
            completed.deleting.removeAll()
            let updated = try JSONEncoder().encode(completed)
            try updated.write(to: manifestURL, options: .atomic)
            lastWrite = updated
        }
    }

    func references(_ urls: [URL]) -> [FileReference] {
        urls.compactMap { url in
            guard let file = FileReference(url, persist: true), !Self.contains(root, url) else { return nil }
            return file
        }
    }

    func resolve(_ record: SavedItem, current: FileReference? = nil) throws -> LoadedItem {
        let file: FileReference
        if let bookmark = record.bookmark {
            let resolved = FileReference.resolve(bookmark, directory: record.directory)
            if !resolved.available, let current, current.matchesSource() {
                file = current
            } else {
                file = resolved
            }
        } else {
            let parent = try directory("Items").appendingPathComponent(record.id.uuidString)
            var url = parent.appendingPathComponent(record.name, isDirectory: record.directory)
            let type = try? manager.attributesOfItem(atPath: parent.path)[.type] as? FileAttributeType
            // A rename may have completed just before the manifest write.
            if type == .typeDirectory, record.archive != nil, !manager.fileExists(atPath: url.path),
               let children = try? manager.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil),
               children.count == 1, children[0].pathExtension == "zip" { url = children[0] }
            if type == .typeDirectory, let copy = FileReference(url, owned: true),
               copy.isDirectory == record.directory {
                file = copy
            } else {
                file = FileReference(unavailable: url, directory: record.directory, bookmark: nil)
            }
        }
        return LoadedItem(id: record.id, file: file, archive: record.archive)
    }

    func stageZIP(id: UUID, name: String) throws -> ZIPStage {
        guard loaded, ZIPPlan.filename(name) == name else { throw CocoaError(.fileWriteInvalidFileName) }
        let fd = try lock()
        defer { close(fd) }
        let folder = try directory("Staging").appendingPathComponent(id.uuidString + ".partial")
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        return try ZIPStage(id: id, folder: folder, name: name)
    }

    func publishZIP(_ stage: ZIPStage, sources: Set<UUID>) throws -> LoadedItem {
        let fd = try lock()
        defer { close(fd) }
        guard try existingManifest() == lastWrite else { throw CocoaError(.fileWriteFileExists) }
        let parent = try directory("Items").appendingPathComponent(stage.id.uuidString)
        try manager.moveItem(at: stage.folder, to: parent)
        guard let file = FileReference(parent.appendingPathComponent(stage.output.lastPathComponent), owned: true)
        else { throw CocoaError(.fileReadUnknown) }
        return LoadedItem(id: stage.id, file: file, archive: ZIPInfo(sources: sources))
    }

    func renameZIP(_ record: SavedItem, to name: String) throws -> FileReference {
        guard loaded, record.archive != nil, record.bookmark == nil, ZIPPlan.filename(name) == name else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let fd = try lock()
        defer { close(fd) }
        let file = try resolve(record).file
        guard file.matchesSource(), try existingManifest() == lastWrite else { throw ZIPFailure.changed(record.name) }
        let target = file.url.deletingLastPathComponent().appendingPathComponent(name)
        if file.url != target { try manager.moveItem(at: file.url, to: target) }
        guard let result = FileReference(target, owned: true) else { throw CocoaError(.fileReadUnknown) }
        return result
    }

    func importCopy(_ source: FileReference) throws -> LoadedItem {
        guard loaded, source.matchesSource() else { throw CocoaError(.fileReadNoPermission) }
        let fd = try lock()
        defer { close(fd) }
        guard try existingManifest() == lastWrite else { throw CocoaError(.fileWriteFileExists) }
        let id = UUID()
        let staging = try directory("Staging").appendingPathComponent(id.uuidString + ".partial")
        let parent = try directory("Items").appendingPathComponent(id.uuidString)
        let name = source.url.lastPathComponent
        guard !name.isEmpty, name != "/", !Self.contains(root, source.url),
              !source.isDirectory || !Self.contains(source.url, root),
              try manager.attributesOfItem(atPath: source.url.path)[.type] as? FileAttributeType != .typeSymbolicLink
        else { throw CocoaError(.fileReadUnsupportedScheme) }
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        try manager.copyItem(at: source.url, to: staging.appendingPathComponent(name))
        try manager.moveItem(at: staging, to: parent)
        guard let copy = FileReference(parent.appendingPathComponent(name), owned: true)
        else { throw CocoaError(.fileReadUnknown) }
        return LoadedItem(id: id, file: copy)
    }

    static func contains(_ ancestor: URL, _ child: URL) -> Bool {
        let root = ancestor.resolvingSymlinksInPath().standardizedFileURL
        let target = child.resolvingSymlinksInPath().standardizedFileURL
        if target.pathComponents.starts(with: root.pathComponents) { return true }
        var relationship = FileManager.URLRelationship.other
        try? FileManager.default.getRelationship(&relationship, ofDirectoryAt: root, toItemAt: target)
        return relationship != .other
    }

    // Never publish an incomplete copy under the user's chosen name.
    nonisolated static func export(_ files: [FileReference], to folder: URL, excluding root: URL?) async -> Int {
        await Task.detached(priority: .userInitiated) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            if let root, contains(root, folder) { return 0 }
            let manager = FileManager.default
            var saved = 0
            for file in files {
                guard file.matchesSource(), !file.isDirectory || !contains(file.url, folder),
                      (try? manager.attributesOfItem(atPath: file.url.path)[.type] as? FileAttributeType) != .typeSymbolicLink
                else { continue }
                let ext = file.isDirectory ? "" : file.url.pathExtension
                let stem = (ext.isEmpty ? file.url : file.url.deletingPathExtension()).lastPathComponent
                var name = file.url.lastPathComponent
                var index = 2
                while manager.fileExists(atPath: folder.appendingPathComponent(name).path) {
                    name = "\(stem) (\(index))" + (ext.isEmpty ? "" : ".\(ext)")
                    index += 1
                }
                do {
                    let staging = folder.appendingPathComponent(".DropPocket-\(UUID()).partial")
                    try manager.createDirectory(at: staging, withIntermediateDirectories: false)
                    defer { try? manager.removeItem(at: staging) }
                    let output = staging.appendingPathComponent(name)
                    try manager.copyItem(at: file.url, to: output)
                    try manager.moveItem(at: output, to: folder.appendingPathComponent(name))
                    saved += 1
                } catch { continue }
            }
            return saved
        }.value
    }
}
