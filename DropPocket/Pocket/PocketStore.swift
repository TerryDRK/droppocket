import Foundation
import Observation

struct PocketItem: Identifiable {
    let id = UUID()
    let file: FileReference
    var url: URL { file.url }
    var name: String { url.lastPathComponent }
}

@MainActor
@Observable
final class PocketStore {
    private(set) var items: [PocketItem] = []
    private(set) var repeated = Set<UUID>()
    private(set) var notice: String?
    private var batches = 0
    var importing: Bool { batches > 0 }
    var receiving = false
    @ObservationIgnored var delivering = false
    @ObservationIgnored private var pending: Task<Void, Never>?

    // Preserve the order of separate drops even if the first volume is slow.
    @discardableResult
    func receive(_ urls: [URL], rejected: Int = 0) -> Task<Void, Never> {
        let previous = pending
        batches += 1
        let task = Task {
            await previous?.value
            let files = await FileReference.inspect(urls)
            apply(files, rejected: rejected + urls.count - files.count)
        }
        pending = task
        return task
    }

    func waitForImports() async {
        await pending?.value
    }

    private func apply(_ files: [FileReference], rejected: Int) {
        var existing = Dictionary(uniqueKeysWithValues: items.map { ($0.file.identity, $0.id) })
        repeated.removeAll()
        for file in files {
            if let id = existing[file.identity] {
                repeated.insert(id)
            } else {
                let item = PocketItem(file: file)
                items.append(item)
                existing[file.identity] = item.id
            }
        }

        var messages: [String] = []
        if !repeated.isEmpty {
            messages.append("\(repeated.count) already in pocket")
        }
        if rejected > 0 {
            messages.append("\(rejected) skipped. Drop readable local files or folders.")
        }
        notice = messages.isEmpty ? nil : messages.joined(separator: " · ")
        batches -= 1
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        dismissNotice()
    }

    func dismissNotice() {
        notice = nil
        repeated.removeAll()
    }
}
