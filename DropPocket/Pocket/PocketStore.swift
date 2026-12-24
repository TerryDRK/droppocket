import Foundation
import Observation

@MainActor
@Observable
final class PocketItem: Identifiable {
    let id = UUID()
    let file: FileReference
    var url: URL { file.url }
    var name: String { url.lastPathComponent }
    private(set) var bytes: Int64?
    private(set) var measuring = false
    @ObservationIgnored private var measurement: Task<Void, Never>?

    init(file: FileReference) {
        self.file = file
        bytes = file.bytes
    }

    func measureIfNeeded() {
        guard file.isDirectory, bytes == nil, !measuring else { return }
        measuring = true
        measurement = Task { [weak self, file] in
            let count = await FolderSizer.shared.measure(file)
            guard !Task.isCancelled else { return }
            self?.bytes = count
            self?.measuring = false
        }
    }

    func stopMeasuring() {
        measurement?.cancel()
        measurement = nil
        measuring = false
    }
}

@MainActor
@Observable
final class PocketStore {
    private struct Snapshot {
        var items: [PocketItem] = []
        var selected: Set<UUID> = []
        var focus: UUID?
        var anchor: UUID?
    }

    private var state = Snapshot()
    private var history: [Snapshot] = []
    var items: [PocketItem] { state.items }
    var selected: Set<UUID> { state.selected }
    var focusedID: UUID? { state.focus }
    var focusedItem: PocketItem? { items.first { $0.id == focusedID } }
    var canUndo: Bool { !history.isEmpty }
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
        var additions: [PocketItem] = []
        repeated.removeAll()
        for file in files {
            if let id = existing[file.identity] {
                repeated.insert(id)
            } else {
                let item = PocketItem(file: file)
                additions.append(item)
                existing[file.identity] = item.id
            }
        }
        if !additions.isEmpty {
            recordChange()
            state.items.append(contentsOf: additions)
            for item in additions { item.measureIfNeeded() }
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

    func select(_ id: UUID, extending: Bool = false, toggling: Bool = false) {
        guard let end = items.firstIndex(where: { $0.id == id }) else { return }
        if extending, let start = items.firstIndex(where: { $0.id == state.anchor }) {
            let range = items[min(start, end)...max(start, end)].map(\.id)
            state.selected = toggling ? selected.union(range) : Set(range)
        } else {
            state.selected = toggling ? selected.symmetricDifference([id]) : [id]
            state.anchor = id
        }
        state.focus = selected.contains(id) ? id : items.last(where: { selected.contains($0.id) })?.id
        if !selected.contains(id) { state.anchor = state.focus }
    }

    func step(_ offset: Int, extending: Bool) {
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == focusedID } ?? (offset > 0 ? -1 : items.count)
        let index = min(items.count - 1, max(0, current + offset))
        select(items[index].id, extending: extending)
    }

    func selectAll() {
        state.selected = Set(items.map(\.id))
        state.anchor = items.first?.id
        state.focus = state.focus ?? items.first?.id
    }

    func clearSelection() {
        state.selected.removeAll()
        state.focus = nil
        state.anchor = nil
    }

    func delivery(from row: UUID? = nil) -> [PocketItem] {
        if let row, !selected.contains(row) { return items.filter { $0.id == row } }
        return selected.isEmpty ? items : items.filter { selected.contains($0.id) }
    }

    // Insertion slots refer to the order before the row is lifted.
    func move(_ id: UUID, before slot: Int) {
        guard (0...items.count).contains(slot),
              let source = items.firstIndex(where: { $0.id == id }) else { return }
        let destination = slot > source ? slot - 1 : slot
        guard source != destination else { return }
        recordChange()
        let item = state.items.remove(at: source)
        state.items.insert(item, at: destination)
        dismissNotice()
    }

    func remove(_ id: UUID) { remove(ids: [id]) }
    func removeSelected() { remove(ids: selected) }
    func clear() { remove(ids: Set(items.map(\.id))) }

    private func remove(ids: Set<UUID>) {
        guard !ids.isEmpty, items.contains(where: { ids.contains($0.id) }) else { return }
        recordChange()
        for item in items where ids.contains(item.id) { item.stopMeasuring() }
        state.items.removeAll { ids.contains($0.id) }
        state.selected.subtract(ids)
        if let focus = state.focus, ids.contains(focus) {
            state.focus = items.first(where: { selected.contains($0.id) })?.id
        }
        if let anchor = state.anchor, ids.contains(anchor) { state.anchor = state.focus }
        dismissNotice()
    }

    private func recordChange() {
        // Bound the references (including their security scopes) retained for Undo.
        if history.count == 50 { history.removeFirst() }
        history.append(state)
    }

    func undo() {
        guard let previous = history.popLast() else { return }
        let restoring = Set(previous.items.map(\.id))
        for item in items where !restoring.contains(item.id) { item.stopMeasuring() }
        state = previous
        for item in items { item.measureIfNeeded() }
        dismissNotice()
    }

    func dismissNotice() {
        notice = nil
        repeated.removeAll()
    }
}
