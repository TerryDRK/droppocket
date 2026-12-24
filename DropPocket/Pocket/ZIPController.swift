import Foundation
import Observation

struct ZIPRequest: Sendable {
    let id = UUID()
    var inputs: [ZIPInput]
    let selected: Set<UUID>
    let focus: UUID?
    let anchor: UUID?
    var ids: Set<UUID> { Set(inputs.map(\.id)) }

    var originals: Set<UUID> {
        Set(inputs.compactMap(\.archive).flatMap(\.sources)).intersection(ids)
    }
}

enum RepackChoice { case archive, originals, both }

enum ZIPChoice: String, CaseIterable {
    case ask = "Ask Every Time"
    case both = "Always Keep Both"
    case only = "Always Keep ZIP Only"
}

@MainActor
@Observable
final class ZIPController {
    enum Phase {
        case idle, options, repack, inspecting, review(ZIPPlan), working(ZIPProgress)
        case publishing, ready(UUID, Int64), failed(String), contents(String, [String])
    }

    private(set) var phase: Phase = .idle
    private(set) var request: ZIPRequest?
    private(set) var pendingOutput: UUID?
    var includeHidden = false
    @ObservationIgnored var preferredChoice: () -> ZIPChoice = { .ask }
    private var choice: ZIPChoice = .ask
    @ObservationIgnored private var task: Task<Void, Never>?

    var active: Bool { request != nil }
    var protectedIDs: Set<UUID> {
        var ids = request?.ids ?? []
        if let pendingOutput { ids.insert(pendingOutput) }
        return ids
    }
    var presentsSheet: Bool {
        switch phase {
        case .idle, .working, .inspecting, .publishing: false
        default: true
        }
    }

    func options() { if !active { phase = .options } }

    func start(_ store: PocketStore, all: Bool = false) {
        guard !active, store.library != nil, !store.loading, !store.readFailed,
              !store.items.isEmpty, !store.savingCopies else { return }
        store.dismissNotice()
        choice = preferredChoice()
        let request = store.zipRequest(all: all)
        self.request = request
        if !request.originals.isEmpty { phase = .repack }
        else { inspect(store, request) }
    }

    func repack(_ choice: RepackChoice, in store: PocketStore) {
        guard case .repack = phase, var request else { return }
        let matched = request.originals
        switch choice {
        case .archive: request.inputs.removeAll { matched.contains($0.id) }
        case .originals:
            request.inputs.removeAll { !($0.archive?.sources.isDisjoint(with: matched) ?? true) }
        case .both: break
        }
        self.request = request
        inspect(store, request)
    }

    private func inspect(_ store: PocketStore, _ request: ZIPRequest) {
        phase = .inspecting
        task = Task.detached(priority: .userInitiated) { [includeHidden] in
            do {
                let plan = try ZIPPlan.inspect(request.inputs, includeHidden: includeHidden)
                try Task.checkCancellation()
                await self.prepared(plan, request, store)
            } catch {
                await self.failed(error, request, store)
            }
        }
    }

    private func prepared(_ plan: ZIPPlan, _ request: ZIPRequest, _ store: PocketStore) {
        guard self.request?.id == request.id else { return }
        if Task.isCancelled { failed(CancellationError(), request, store) }
        else if plan.notes.isEmpty { write(plan, request, store) }
        else { phase = .review(plan) }
    }

    func confirm(_ store: PocketStore) {
        guard case .review(let plan) = phase, let request else { return }
        write(plan, request, store)
    }

    private func write(_ plan: ZIPPlan, _ request: ZIPRequest, _ store: PocketStore) {
        guard let library = store.library else { return }
        phase = .working(ZIPProgress(verifying: false, done: 0, total: plan.bytes))
        task = Task.detached(priority: .userInitiated) {
            do {
                let stage = try await library.stageZIP(id: request.id, name: plan.name)
                var last = ContinuousClock.now
                var verifying = false
                try ZIPService.build(plan, at: stage.output) { progress in
                    guard progress.verifying != verifying || last.duration(to: .now) >= .milliseconds(60) else { return }
                    verifying = progress.verifying
                    last = .now
                    Task { @MainActor in
                        if self.request?.id == request.id, case .working = self.phase {
                            self.phase = .working(progress)
                        }
                    }
                }
                try Task.checkCancellation()
                try await self.publish(stage, plan, request, store)
            } catch {
                await self.failed(error, request, store)
            }
        }
    }

    private func publish(_ stage: ZIPStage, _ plan: ZIPPlan, _ request: ZIPRequest, _ store: PocketStore) async throws {
        guard let library = store.library, self.request?.id == request.id else { return }
        try Task.checkCancellation()
        phase = .publishing
        let output = try await library.publishZIP(stage, sources: request.ids)
        pendingOutput = output.id
        store.insertZIP(output, request: request)
        await store.flush()
        // A failed manifest write must leave both the inputs and the verified copy available.
        guard store.storageError == nil else { reset(); return }
        phase = .ready(output.id, plan.bytes)
        if choice != .ask {
            keep(store, only: choice == .only)
            store.showNotice("ZIP ready. Press ⌘Z to undo.")
            await store.flush()
        }
    }

    private func failed(_ error: Error, _ request: ZIPRequest, _ store: PocketStore) {
        guard self.request?.id == request.id else { return }
        store.restoreSelection(request)
        if error is CancellationError || Task.isCancelled { reset() }
        else {
            phase = .failed(error.localizedDescription)
            Task { await store.refreshAccess() }
        }
    }

    func retry(_ store: PocketStore) {
        guard case .failed = phase, var request else { return }
        let ids = request.ids
        request.inputs = store.items.filter { ids.contains($0.id) }.map {
            ZIPInput(id: $0.id, file: $0.file, archive: $0.archive)
        }
        self.request = request
        inspect(store, request)
    }

    func keep(_ store: PocketStore, only: Bool) {
        guard case .ready(let id, _) = phase, let request else { return }
        store.keepZIP(id, replacing: only ? request.ids : [])
        reset()
    }

    func dismiss(_ store: PocketStore) {
        switch phase {
        case .inspecting, .working: task?.cancel()
        case .publishing: break
        case .ready: keep(store, only: false)
        default:
            if let request { store.restoreSelection(request) }
            reset()
        }
    }

    func rename(_ text: String, in store: PocketStore) {
        guard case .ready(let id, let bytes) = phase, let library = store.library,
              let item = store.items.first(where: { $0.id == id }), !store.transferring else { return }
        guard let name = ZIPPlan.filename(text) else {
            store.showNotice("Choose a shorter name without slashes, colons or a leading dot.")
            return
        }
        phase = .publishing
        task = Task {
            do {
                let file = try await library.renameZIP(item.saved, to: name)
                store.updateZIP(id, file: file)
                await store.flush()
                store.dismissNotice()
            } catch { store.showNotice("Could not rename the ZIP.") }
            if store.storageError == nil { phase = .ready(id, bytes) }
            else { reset() }
        }
    }

    func preview(_ item: PocketItem, in store: PocketStore) {
        guard !active, item.archive != nil, store.ready([item]) else { return }
        let file = item.file
        task = Task {
            let paths = try? await Task.detached { try ZIPService.contents(at: file.url) }.value
            guard !active, !Task.isCancelled else { return }
            if let paths { phase = .contents(item.name, paths) }
            else { store.showNotice("Could not read ZIP contents.") }
        }
    }

    private func reset() {
        pendingOutput = nil
        request = nil
        phase = .idle
    }

    func wait() async {
        // Inspection may hand off to a separate streaming worker.
        await task?.value
        await task?.value
    }

    func stop(_ store: PocketStore) async {
        dismiss(store)
        await wait()
    }
}
