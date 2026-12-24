import Darwin
import Foundation

struct ZIPInfo: Codable, Sendable {
    let sources: Set<UUID>
    var saved = false
}

struct ZIPInput: Sendable {
    let id: UUID
    let file: FileReference
    var archive: ZIPInfo?
    var name: String { file.url.lastPathComponent }
}

enum ZIPFailure: LocalizedError {
    case unavailable(String), changed(String), unsafe(String), space, integrity, empty

    var errorDescription: String? {
        switch self {
        case .unavailable(let name): "Cannot read “\(name)”. Reconnect the drive or locate the item."
        case .changed(let name): "“\(name)” changed. Retry to include its latest version."
        case .unsafe(let name): "“\(name)” is a link or has an unsupported ZIP path."
        case .space: "Not enough free space. Free some space and retry."
        case .integrity: "The ZIP did not pass verification."
        case .empty: "No files or folders to archive."
        }
    }
}

struct ZIPEntry: Sendable {
    struct Stamp: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let size: Int64
        let modified: Int
        let nanoseconds: Int
        let changed: Int
        let changeNanoseconds: Int
        let kind: mode_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            modified = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
            changed = info.st_ctimespec.tv_sec
            changeNanoseconds = info.st_ctimespec.tv_nsec
            kind = info.st_mode & S_IFMT
        }

        static func read(_ url: URL) throws -> Stamp {
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw ZIPFailure.unavailable(url.lastPathComponent) }
            return Stamp(info)
        }
    }

    let url: URL
    let path: String
    let stamp: Stamp
    var directory: Bool { stamp.kind == S_IFDIR }
    var bytes: Int64 { directory ? 0 : stamp.size }

    func validate() throws {
        guard try Stamp.read(url) == stamp else { throw ZIPFailure.changed(url.lastPathComponent) }
    }

    func openFile() throws -> FileHandle {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw ZIPFailure.unavailable(url.lastPathComponent) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, Stamp(info) == stamp else {
            throw ZIPFailure.changed(url.lastPathComponent)
        }
        return handle
    }
}

struct ZIPPlan: Sendable {
    let inputs: [ZIPInput]
    let name: String
    private(set) var entries: [ZIPEntry] = []
    private(set) var notes: [String] = []
    private(set) var bytes: Int64 = 0
    private var overhead: Int64 = 4096
    private var paths = Set<String>()

    static func filename(_ text: String) -> String? {
        var stem = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while stem.lowercased().hasSuffix(".zip") {
            stem = String(stem.dropLast(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !stem.isEmpty, !stem.hasPrefix("."), stem.utf8.count <= 251,
              stem.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)) == nil
        else { return nil }
        return stem + ".zip"
    }

    private static func suggested(_ inputs: [ZIPInput]) -> String {
        let file = inputs[0].file
        let parent = file.url.deletingLastPathComponent()
        if inputs.count == 1 {
            let url = file.isDirectory ? file.url : file.url.deletingPathExtension()
            if let name = filename(url.lastPathComponent) { return name }
        } else if inputs.allSatisfy({ !$0.file.owned && $0.file.url.deletingLastPathComponent() == parent }),
                  let name = filename(parent.lastPathComponent) {
            return name
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmm"
        return "Archive \(formatter.string(from: Date())).zip"
    }

    static func inspect(_ inputs: [ZIPInput], includeHidden: Bool = false) throws -> ZIPPlan {
        guard !inputs.isEmpty else { throw ZIPFailure.empty }
        var plan = ZIPPlan(inputs: inputs, name: suggested(inputs))
        let roots = inputs.filter { $0.file.isDirectory }.map { $0.file.url.standardizedFileURL.pathComponents }
        var names = Set<String>()
        for input in inputs {
            try Task.checkCancellation()
            let file = input.file
            guard file.matchesSource() else { throw ZIPFailure.unavailable(input.name) }
            let components = file.url.standardizedFileURL.pathComponents
            if roots.contains(where: { components.count > $0.count && components.starts(with: $0) }) { continue }
            if plan.paths.contains(file.url.standardizedFileURL.path) { continue }
            var name = input.name
            var suffix = 2
            let ext = file.isDirectory ? "" : file.url.pathExtension
            let stem = ext.isEmpty ? name : file.url.deletingPathExtension().lastPathComponent
            while !names.insert(name.lowercased()).inserted {
                name = "\(stem) (\(suffix))" + (ext.isEmpty ? "" : ".\(ext)")
                suffix += 1
            }
            if name != input.name { plan.notes.append("\(input.name) → \(name)") }
            try plan.visit(file.url, path: name, includeHidden: includeHidden, root: true)
        }
        // Only count an overlap when the child was actually included. A
        // filtered-out explicit selection must never be silently replaced.
        for input in inputs {
            let path = input.file.url.standardizedFileURL.path
            guard plan.paths.contains(path) else { throw ZIPFailure.unsafe(input.name) }
            let components = input.file.url.standardizedFileURL.pathComponents
            if roots.contains(where: { components.count > $0.count && components.starts(with: $0) }) {
                plan.notes.append("Included inside folder: \(input.name)")
            }
        }
        plan.paths.removeAll()
        return plan
    }

    private mutating func visit(_ url: URL, path: String, includeHidden: Bool, root: Bool) throws {
        try Task.checkCancellation()
        let name = url.lastPathComponent
        let stamp = try ZIPEntry.Stamp.read(url)
        if !root {
            if stamp.kind != S_IFREG && stamp.kind != S_IFDIR {
                notes.append("Skipped link or special file: \(path)")
                return
            }
            if name == ".DS_Store" || name.hasPrefix("._") {
                notes.append("Skipped Finder metadata: \(path)")
                return
            }
            if name.hasPrefix(".") || (try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden) == true {
                notes.append((includeHidden ? "Included hidden item: " : "Skipped hidden item: ") + path)
                if !includeHidden { return }
            }
        }
        guard stamp.kind == S_IFDIR || stamp.kind == S_IFREG, ![".", "..", ""].contains(name),
              !path.contains("\\"), !path.contains(":"), path.utf8.count < Int(UInt16.max) else {
            throw ZIPFailure.unsafe(name)
        }
        guard FileManager.default.isReadableFile(atPath: url.path) else { throw ZIPFailure.unavailable(name) }
        let cloud = try? url.resourceValues(forKeys: [
            .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey
        ])
        if cloud?.ubiquitousItemDownloadingStatus == .notDownloaded || cloud?.ubiquitousItemIsDownloading == true {
            throw ZIPFailure.unavailable(name)
        }
        let item = ZIPEntry(url: url, path: stamp.kind == S_IFDIR ? path + "/" : path, stamp: stamp)
        paths.insert(url.standardizedFileURL.path)
        entries.append(item)
        guard item.bytes >= 0, item.bytes < Int64.max / 2 - bytes else { throw ZIPFailure.space }
        bytes += item.bytes
        overhead += Int64(256 + 2 * item.path.utf8.count)
        if item.directory {
            let children: [URL]
            do {
                children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isHiddenKey])
            } catch { throw ZIPFailure.unavailable(name) }
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                try visit(child, path: path + "/" + child.lastPathComponent, includeHidden: includeHidden, root: false)
            }
            try item.validate()
        }
    }

    func checkSpace(_ free: Int64) throws {
        guard free >= bytes + bytes / 100 + overhead else { throw ZIPFailure.space }
    }
}
