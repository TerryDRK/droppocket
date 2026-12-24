import Foundation
import Observation

@MainActor
@Observable
final class PocketItem: Identifiable {
    let id: UUID
    let file: FileReference
    var archive: ZIPInfo?
    var url: URL { file.url }
    var name: String { url.lastPathComponent }
    private(set) var bytes: Int64?
    private(set) var measuring = false
    @ObservationIgnored private var measurement: Task<Void, Never>?

    var saved: SavedItem { SavedItem(id: id, file: file, archive: archive) }

    init(id: UUID = UUID(), file: FileReference, archive: ZIPInfo? = nil) {
        self.id = id
        self.file = file
        self.archive = archive
        bytes = file.bytes
    }

    func measureIfNeeded() {
        guard file.available, file.isDirectory, bytes == nil, !measuring else { return }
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
        var removed: [Removal] = []
    }

    private var state = Snapshot() {
        didSet { scheduleSave() }
    }
    let library: PocketLibrary?
    let zip = ZIPController()
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var deleting = Set<UUID>()
    private(set) var storageError: String?
    private(set) var loading = false
    private(set) var readFailed = false
    private(set) var savingCopies = false
    var removed: [Removal] { state.removed }
    var localCount: Int { items.filter { $0.file.owned }.count }
    var transferring: Bool { delivering || savingCopies }
    var showingRemoved = false

    private var history: [Snapshot] = []
    var items: [PocketItem] { state.items }
    var selected: Set<UUID> { state.selected }
    var focusedID: UUID? { state.focus }
    private(set) var cursor: UUID?
    var highlightedID: UUID? { cursor ?? focusedID }
    var focusedItem: PocketItem? { items.first { $0.id == highlightedID } }
    var canUndo: Bool { !history.isEmpty && !zip.active }
    private(set) var repeated = Set<UUID>()
    private(set) var notice: String?
    private var batches = 0
    var importing: Bool { batches > 0 }
    var receiving = false
    var delivering = false
    @ObservationIgnored private var pending: Task<Void, Never>?

    init(library: PocketLibrary? = nil) {
        self.library = library
        if let library {
            loading = true
            pending = Task { await open(library) }
        }
    }

    // Preserve the order of separate drops even if the first volume is slow.
    @discardableResult
    func receive(_ urls: [URL], rejected: Int = 0, asCopies: Bool = false) -> Task<Void, Never> {
        let previous = pending
        batches += 1
        let task = Task {
            await previous?.value
            let sources = await inspect(urls, asCopies: asCopies)
            var results: [LoadedItem] = []
            for source in sources {
                if asCopies {
                    if let copy = try? await library?.importCopy(source) { results.append(copy) }
                } else {
                    results.append(LoadedItem(id: UUID(), file: source))
                }
            }
            apply(results, rejected: rejected + urls.count - results.count, asCopies: asCopies)
        }
        pending = task
        return task
    }

    func waitForImports() async {
        await pending?.value
    }

    private func inspect(_ urls: [URL], asCopies: Bool = false) async -> [FileReference] {
        if let library, !asCopies { return await library.references(urls) }
        return await FileReference.inspect(urls)
    }

    private func apply(_ files: [LoadedItem], rejected: Int, asCopies: Bool) {
        var existing = Dictionary(items.map { ($0.file.identity, $0.id) }, uniquingKeysWith: { a, _ in a })
        var additions: [PocketItem] = []
        repeated.removeAll()
        for result in files {
            let file = result.file
            if let id = existing[file.identity] {
                repeated.insert(id)
            } else {
                let item = PocketItem(id: result.id, file: file)
                additions.append(item)
                existing[file.identity] = item.id
            }
        }
        if !additions.isEmpty {
            showingRemoved = false
            if zip.pendingOutput != nil, var snapshot = history.last {
                // The pending ZIP remains the next Undo step, even when an
                // import completes while the keep prompt is on screen.
                snapshot.items.append(contentsOf: additions)
                recordChange(snapshot)
            } else {
                recordChange()
            }
            state.items.append(contentsOf: additions)
            for item in additions { item.measureIfNeeded() }
        }

        var messages: [String] = []
        if !repeated.isEmpty {
            messages.append("\(repeated.count) already in pocket")
        }
        if library != nil && additions.contains(where: { !$0.file.owned && $0.file.bookmark?.data == nil }) {
            messages.append("Some items may need Locate after reopening.")
        }
        if rejected > 0 {
            messages.append(asCopies ? "\(rejected) couldn’t be copied. Check access and free space." :
                                "\(rejected) skipped. Drop readable local files or folders.")
        }
        notice = messages.isEmpty ? nil : messages.joined(separator: " · ")
        batches -= 1
    }

    func select(_ id: UUID, extending: Bool = false, toggling: Bool = false) {
        guard let end = items.firstIndex(where: { $0.id == id }) else { return }
        cursor = nil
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

    func step(_ offset: Int, extending: Bool, preservingSelection: Bool = false) {
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == highlightedID } ?? (offset > 0 ? -1 : items.count)
        let index = min(items.count - 1, max(0, current + offset))
        if preservingSelection { cursor = items[index].id; return }
        select(items[index].id, extending: extending)
    }

    func selectAll() {
        cursor = nil
        state.selected = Set(items.map(\.id))
        state.anchor = items.first?.id
        state.focus = state.focus ?? items.first?.id
    }

    func clearSelection() {
        cursor = nil
        state.selected.removeAll()
        state.focus = nil
        state.anchor = nil
    }

    func delivery(from row: UUID? = nil) -> [PocketItem] {
        if let row, !selected.contains(row) { return items.filter { $0.id == row } }
        return selected.isEmpty ? items : items.filter { selected.contains($0.id) }
    }

    func nudge(_ id: UUID, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        move(id, before: index + (offset > 0 ? 2 : -1))
    }

    // Insertion slots refer to the order before the row is lifted.
    func move(_ id: UUID, before slot: Int) {
        guard !zip.active, (0...items.count).contains(slot),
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
    func removeExported(_ batch: [PocketItem]) {
        let ids = Set(batch.map(ObjectIdentifier.init))
        remove(ids: Set(items.filter { ids.contains(ObjectIdentifier($0)) }.map(\.id)))
    }

    private func remove(ids: Set<UUID>, recording: Bool = true) {
        guard !ids.isEmpty, items.contains(where: { ids.contains($0.id) }) else { return }
        if recording {
            guard zip.pendingOutput == nil, ids.isDisjoint(with: zip.protectedIDs) else {
                notice = "Finish or cancel the ZIP before removing these items."
                return
            }
            recordChange()
        }
        for (position, item) in items.enumerated() where ids.contains(item.id) {
            item.stopMeasuring()
            if item.file.owned { state.removed.append(removal(for: item, position: position)) }
        }
        state.items.removeAll { ids.contains($0.id) }
        if let cursor, ids.contains(cursor) { self.cursor = nil }
        state.selected.subtract(ids)
        if let focus = state.focus, ids.contains(focus) {
            state.focus = items.first(where: { selected.contains($0.id) })?.id
        }
        if let anchor = state.anchor, ids.contains(anchor) { state.anchor = state.focus }
        dismissNotice()
    }

    private func recordChange(_ snapshot: Snapshot? = nil) {
        // Bound the references (including their security scopes) retained for Undo.
        if history.count == 50 { history.removeFirst() }
        history.append(snapshot ?? state)
    }

    func undo() {
        guard canUndo, var previous = history.popLast() else { return }
        cursor = nil
        let restoring = Set(previous.items.map(\.id))
        let retired = Set(previous.removed.map(\.id))
        for (position, item) in items.enumerated() where !restoring.contains(item.id) {
            item.stopMeasuring()
            if item.file.owned && !retired.contains(item.id) {
                previous.removed.append(removal(for: item, position: position))
            }
        }
        // Undoing earlier edits must not discard a later import's recovery record.
        previous.removed += removed.filter { !restoring.contains($0.id) && !retired.contains($0.id) }
        showingRemoved = false
        state = previous
        for item in items { item.measureIfNeeded() }
        dismissNotice()
    }

    func dismissNotice() {
        notice = nil
        repeated.removeAll()
    }

    func showNotice(_ text: String) { notice = text }
}

extension PocketStore {
    private func open(_ library: PocketLibrary) async {
        defer { loading = false }
        do {
            let (manifest, loaded, needsSave) = try await library.load()
            let rows = loaded.map { PocketItem(id: $0.id, file: $0.file, archive: $0.archive) }
            state = Snapshot(items: rows, selected: manifest.selected, focus: manifest.focus,
                             anchor: manifest.anchor, removed: manifest.removed)
            deleting = manifest.deleting
            for row in rows { row.measureIfNeeded() }
            loading = false
            purgeExpired()
            if needsSave { scheduleSave() }
        } catch {
            readFailed = true
            storageError = "Saved pocket could not be opened. This session is temporary. Saved data was left intact."
        }
    }

    private func scheduleSave() {
        guard let library, !loading, !readFailed else { return }
        dirty = true
        guard writer == nil else { return }
        writer = Task {
            while dirty {
                dirty = false
                let manifest = PocketManifest(
                    items: items.map(\.saved), selected: selected, focus: focusedID, anchor: state.anchor,
                    removed: removed, deleting: deleting
                )
                do {
                    try await library.save(manifest)
                    deleting.subtract(manifest.deleting)
                    storageError = nil
                } catch {
                    storageError = "Could not save changes. Check storage and try again."
                }
            }
            writer = nil
        }
    }

    func retrySave() { scheduleSave() }

    func flush() async {
        await pending?.value
        await writer?.value
    }

    func locate(_ id: UUID, at url: URL) async {
        guard !zip.active, let item = items.first(where: { $0.id == id }), !item.file.owned else { return }
        guard let file = await inspect([url]).first,
              file.isDirectory == item.file.isDirectory else {
            notice = "Choose a readable replacement of the same type."
            return
        }
        guard !items.contains(where: { $0.id != id && $0.file.identity == file.identity }) else {
            notice = "That item is already in the pocket."
            return
        }
        guard !zip.active, let index = items.firstIndex(where: { $0 === item }) else { return }
        recordChange()
        replace(at: index, with: file)
        notice = file.bookmark?.data == nil && library != nil ? "Access may be needed again after reopening." : nil
    }

    private func replace(at index: Int, with file: FileReference) {
        let old = state.items[index]
        old.stopMeasuring()
        let next = PocketItem(id: old.id, file: file, archive: old.archive)
        state.items[index] = next
        next.measureIfNeeded()
    }

    func refreshAccess() async {
        guard let library, !loading, !readFailed else { return }
        for item in items {
            guard let result = try? await library.resolve(item.saved, current: item.file),
                  let index = items.firstIndex(where: { $0 === item }) else { continue }
            let file = result.file
            if item.file.available != file.available || file.url != item.url ||
                file.bytes != item.file.bytes || file.bookmark != item.file.bookmark {
                replace(at: index, with: file)
            }
        }
    }

    func ready(_ batch: [PocketItem]) -> Bool {
        guard batch.allSatisfy({ $0.file.matchesSource() }) else {
            notice = "An item is unavailable. Locate or remove it before continuing."
            Task { await refreshAccess() }
            return false
        }
        return !batch.isEmpty
    }

    func saveCopies(_ batch: [PocketItem], to folder: URL) async -> Bool {
        guard !savingCopies, ready(batch) else { return false }
        savingCopies = true
        defer { savingCopies = false }
        let saved = await PocketLibrary.export(batch.map(\.file), to: folder, excluding: library?.root)
        if saved == batch.count {
            for item in batch where item.archive != nil {
                item.archive?.saved = true
                scheduleSave()
            }
        }
        notice = saved == batch.count ? "Saved \(saved) to \(folder.lastPathComponent)." :
            "Saved \(saved) of \(batch.count). Check access and free space."
        return saved == batch.count
    }

    private func removal(for item: PocketItem, position: Int) -> Removal {
        Removal(item: item.saved, position: position, expires: Date().addingTimeInterval(7 * 86_400))
    }

    func restore(_ id: UUID) async {
        guard let library, let entry = removed.first(where: { $0.id == id }),
              let restored = try? await library.resolve(entry.item), restored.file.available else {
            notice = "This local copy is unavailable."
            return
        }
        guard zip.pendingOutput == nil, removed.contains(where: { $0.id == id }) else { return }
        recordChange()
        let item = PocketItem(id: id, file: restored.file, archive: restored.archive)
        state.removed.removeAll { $0.id == id }
        state.items.insert(item, at: min(entry.position, state.items.count))
        item.measureIfNeeded()
        select(id)
        showingRemoved = false
        dismissNotice()
    }

    func purgeExpired(now: Date = Date()) {
        purge(Set(removed.filter { $0.expires <= now }.map(\.id)))
    }

    func deleteLocalCopy(_ id: UUID) { purge([id]) }

    private func purge(_ requested: Set<UUID>) {
        guard !transferring else { return }
        let ids = requested.intersection(removed.map(\.id)).subtracting(items.map(\.id))
        guard !ids.isEmpty else { return }
        // A later Undo must never resurrect deleted content.
        for i in history.indices {
            history[i].items.removeAll { ids.contains($0.id) }
            history[i].removed.removeAll { ids.contains($0.id) }
            history[i].selected.subtract(ids)
            if let id = history[i].focus, ids.contains(id) { history[i].focus = nil }
            if let id = history[i].anchor, ids.contains(id) { history[i].anchor = nil }
        }
        deleting.formUnion(ids)
        state.removed.removeAll { ids.contains($0.id) }
    }
}

extension PocketStore {
    func zipRequest(all: Bool) -> ZIPRequest {
        let inputs = (all ? items : delivery()).map {
            ZIPInput(id: $0.id, file: $0.file, archive: $0.archive)
        }
        return ZIPRequest(inputs: inputs, selected: selected, focus: focusedID, anchor: state.anchor)
    }

    func restoreSelection(_ request: ZIPRequest) {
        cursor = nil
        state.selected = request.selected.intersection(items.map(\.id))
        state.focus = request.focus.flatMap { selected.contains($0) ? $0 : nil }
        state.anchor = request.anchor.flatMap { selected.contains($0) ? $0 : nil }
    }

    // Both keep choices share a single undo snapshot, taken after any arrivals.
    func insertZIP(_ output: LoadedItem, request: ZIPRequest) {
        restoreSelection(request)
        recordChange()
        let index = items.firstIndex { request.ids.contains($0.id) } ?? items.endIndex
        let zip = PocketItem(id: output.id, file: output.file, archive: output.archive)
        state.items.insert(zip, at: index)
        select(zip.id)
        dismissNotice()
    }

    func keepZIP(_ output: UUID, replacing ids: Set<UUID>) {
        guard items.contains(where: { $0.id == output && $0.archive != nil }) else { return }
        remove(ids: ids, recording: false)
        select(output)
    }

    func updateZIP(_ id: UUID, file: FileReference) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        replace(at: index, with: file)
    }
}
