import AppKit
import XCTest
@testable import DropPocket

final class RecoveryTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func sample(_ name: String = "Invoice.txt", text: String = "original") throws -> URL {
        let url = try directory().appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    @MainActor
    private func open(_ root: URL) async -> PocketStore {
        let store = PocketStore(library: PocketLibrary(root: root))
        await store.flush()
        return store
    }

    @MainActor
    func testProcessRecovery() async throws {
        // make test-relaunch runs these phases in separate sandbox hosts.
        let process = ProcessInfo.processInfo
        let phase = process.environment["DROPPOCKET_PHASE"]
        if let phase { print("Recovery phase \(phase), PID \(process.processIdentifier)") }
        let id = process.environment["DROPPOCKET_RELAUNCH_ID"].flatMap(UUID.init(uuidString:)) ?? UUID()
        let fixtures = FileManager.default.temporaryDirectory.appendingPathComponent("Recovery-\(id)")
        let root = fixtures.appendingPathComponent("Library")
        let source = fixtures.appendingPathComponent("Original.txt")
        let renamed = fixtures.appendingPathComponent("Renamed.txt")
        let missing = fixtures.appendingPathComponent("Disconnected.txt")
        let owner = fixtures.appendingPathComponent("process")
        let pid = Data(String(process.processIdentifier).utf8)
        if phase != "reopen" {
            try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: false)
            try pid.write(to: owner)
            try Data("live".utf8).write(to: source)
            try Data("only copy".utf8).write(to: missing)
            let store = await open(root)
            await store.receive([source, missing]).value
            await store.receive([missing], asCopies: true).value
            store.remove(try XCTUnwrap(store.items.last?.id))
            await store.flush()
            XCTAssertNil(store.storageError)
            try FileManager.default.moveItem(at: source, to: renamed)
            try FileManager.default.removeItem(at: missing)
            if phase == "prepare" { return }
        }
        let firstPID = try Data(contentsOf: owner)
        if phase == "reopen" { XCTAssertNotEqual(firstPID, pid) }
        defer { try? FileManager.default.removeItem(at: fixtures) }
        let store = await open(root)
        XCTAssertNil(store.storageError)
        XCTAssertEqual(store.items.map(\.file.available), [true, false])
        XCTAssertEqual(store.items.first?.url, renamed)
        await store.restore(try XCTUnwrap(store.removed.first?.id))
        try Data("replacement".utf8).write(to: missing)
        await store.locate(try XCTUnwrap(store.items.first(where: { !$0.file.available })?.id), at: missing)
        await store.flush()
        XCTAssertNil(store.storageError)
        XCTAssertEqual(try store.items.map { try String(contentsOf: $0.url, encoding: .utf8) },
                       ["live", "replacement", "only copy"])
    }

    @MainActor
    func testRelaunchResolvesScopedBookmarkAfterRenameAndKeepsOrder() async throws {
        let root = try directory()
        let first = try sample()
        let second = try sample("Travel.txt")
        let renamed = first.deletingLastPathComponent().appendingPathComponent("Renamed.txt")
        let original = PocketStore(library: PocketLibrary(root: root))
        await original.receive([first, second]).value
        let ids = original.items.map(\.id)
        original.move(ids[1], before: 0)
        original.select(ids[0])
        await original.flush()
        XCTAssertNil(original.storageError)
        XCTAssertNotNil(original.items[0].file.bookmark?.data)
        try FileManager.default.moveItem(at: first, to: renamed)
        let reopened = await open(root)
        XCTAssertNil(reopened.storageError)
        XCTAssertEqual(reopened.items.map(\.id), ids.reversed())
        XCTAssertEqual(reopened.items.map(\.url), [second, renamed])
        XCTAssertEqual(reopened.focusedID, ids[0])
        XCTAssertTrue(reopened.items.allSatisfy { $0.file.available })
        XCTAssertTrue(reopened.ready(reopened.delivery()))
    }

    @MainActor
    func testMissingSourceAndRemovedLocalCopyRecoverTogether() async throws {
        let root = try directory()
        let source = try sample()
        let local = try sample("Notes.txt", text: "the only copy")
        let store = await open(root)
        await store.receive([source]).value
        await store.receive([local], asCopies: true).value
        let copy = try XCTUnwrap(store.items.last)
        XCTAssertTrue(copy.file.owned)
        XCTAssertNotEqual(copy.url, local)
        let ids = store.items.map(\.id)
        store.remove(copy.id)
        await store.flush()
        try FileManager.default.removeItem(at: source)
        try FileManager.default.removeItem(at: local)
        try Data("different".utf8).write(to: source)
        let reopened = await open(root)
        XCTAssertEqual(reopened.removed.map(\.id), [copy.id])
        let missing = try XCTUnwrap(reopened.items.first)
        XCTAssertFalse(missing.file.available)
        XCTAssertFalse(reopened.ready(reopened.items))
        let replacement = try sample("Corrected.txt")
        await reopened.locate(missing.id, at: replacement)
        await reopened.restore(copy.id)
        await reopened.flush()
        let restored = await open(root)
        XCTAssertEqual(restored.items.map(\.id), ids)
        XCTAssertEqual(restored.items.map(\.url), [replacement, copy.url])
        XCTAssertTrue(restored.items.allSatisfy { $0.file.available })
        XCTAssertTrue(restored.removed.isEmpty)
        XCTAssertEqual(try Data(contentsOf: copy.url), Data("the only copy".utf8))
        XCTAssertEqual(try Data(contentsOf: source), Data("different".utf8))
    }

    @MainActor
    func testExpiryAndEarlyDeletionProtectSourcesVisibleItemsAndTransfers() async throws {
        let root = try directory()
        let store = await open(root)
        let source = try sample()
        await store.receive([source], asCopies: true).value
        let item = try XCTUnwrap(store.items.first)
        store.purgeExpired(now: .distantFuture)
        store.deleteLocalCopy(item.id)
        store.clear()
        let deadline = try XCTUnwrap(store.removed.first?.expires)
        XCTAssertEqual(deadline.timeIntervalSinceNow, 7 * 86_400, accuracy: 5)
        store.purgeExpired(now: deadline.addingTimeInterval(-1))
        store.delivering = true
        store.purgeExpired(now: deadline)
        store.deleteLocalCopy(item.id)
        await store.flush()
        XCTAssertEqual(store.removed.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: item.url.path))
        store.delivering = false
        store.undo()
        store.purgeExpired(now: .distantFuture)
        XCTAssertEqual(store.items.map(\.id), [item.id])
        store.clear()
        store.purgeExpired(now: .distantFuture)
        await store.flush()
        XCTAssertNil(store.storageError)
        XCTAssertFalse(FileManager.default.fileExists(atPath: item.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        store.undo()
        await store.flush()
        XCTAssertTrue(store.items.isEmpty)
        let reopened = await open(root)
        XCTAssertTrue(reopened.removed.isEmpty)
        XCTAssertNil(reopened.storageError)
    }

    @MainActor
    func testSaveCopiesKeepsBothNamesAndSurvivesClear() async throws {
        let root = try directory()
        let destination = try directory()
        let existing = destination.appendingPathComponent("Invoice.txt")
        try Data("keep".utf8).write(to: existing)
        let store = await open(root)
        let original = try sample()
        await store.receive([original]).value
        await store.receive([try sample(text: "local")], asCopies: true).value
        let saved = await store.saveCopies(store.delivery(), to: destination)
        XCTAssertTrue(saved)
        store.clear()
        XCTAssertEqual(store.removed.count, 1)
        store.deleteLocalCopy(try XCTUnwrap(store.removed.first?.id))
        await store.flush()
        let reopened = await open(root)
        XCTAssertTrue(reopened.items.isEmpty && reopened.removed.isEmpty)
        XCTAssertEqual(try Data(contentsOf: existing), Data("keep".utf8))
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("Invoice (2).txt")), Data("original".utf8))
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("Invoice (3).txt")), Data("local".utf8))
        XCTAssertEqual(try Data(contentsOf: original), Data("original".utf8))
    }

    @MainActor
    func testUnreadableOrFutureManifestIsNeverReplaced() async throws {
        var newer = PocketManifest()
        newer.version = 99
        for data in [Data("{broken".utf8), try JSONEncoder().encode(newer)] {
            let root = try directory()
            let manifest = root.appendingPathComponent("manifest.json")
            try data.write(to: manifest)
            let store = await open(root)
            XCTAssertTrue(store.readFailed)
            await store.receive([try sample()]).value
            store.clear()
            store.retrySave()
            await store.flush()
            XCTAssertEqual(try Data(contentsOf: manifest), data)
        }
    }

    @MainActor
    func testInterruptedOutputCleanupIsScopedAndIgnoresUnrelatedFiles() async throws {
        let root = try directory()
        let staging = root.appendingPathComponent("Staging")
        let partial = staging.appendingPathComponent(UUID().uuidString + ".partial")
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: true)
        let original = try sample()
        try FileManager.default.createSymbolicLink(at: partial.appendingPathComponent("link"), withDestinationURL: original)
        let unknown = staging.appendingPathComponent("Other.partial")
        try Data("unrecognized".utf8).write(to: unknown)
        let store = await open(root)
        XCTAssertNil(store.storageError)
        XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unknown.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }

    @MainActor
    func testInterruptedPublicationAndDeletionReplay() async throws {
        let root = try directory()
        let library = PocketLibrary(root: root)
        _ = try await library.load()
        let source = try sample()
        let copy = try await library.importCopy(XCTUnwrap(FileReference(source)))
        // Simulate interruption on either side of the manifest commit.
        let recovered = await open(root)
        XCTAssertEqual(recovered.items.map(\.id), [copy.id])
        XCTAssertEqual(try Data(contentsOf: copy.file.url), Data("original".utf8))
        let manifest = root.appendingPathComponent("manifest.json")
        let saved = try JSONDecoder().decode(PocketManifest.self, from: Data(contentsOf: manifest))
        XCTAssertEqual(saved.items.map(\.id), [copy.id])
        try JSONEncoder().encode(PocketManifest(deleting: [copy.id])).write(to: manifest, options: .atomic)
        for _ in 0..<2 {
            let reopened = await open(root)
            XCTAssertNil(reopened.storageError)
            XCTAssertTrue(reopened.items.isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: copy.file.url.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
            let result = try JSONDecoder().decode(PocketManifest.self, from: Data(contentsOf: manifest))
            XCTAssertTrue(result.deleting.isEmpty)
        }
    }

    @MainActor
    func testFolderExportRejectsRecursionAndPrivateStorage() async throws {
        let root = try directory()
        let source = try sample()
        let folder = source.deletingLastPathComponent()
        let store = await open(root)
        await store.receive([folder]).value
        let nested = await store.saveCopies(store.items, to: folder)
        XCTAssertFalse(nested)
        let internalSave = await store.saveCopies(store.items, to: root)
        XCTAssertFalse(internalSave)
        await store.receive([folder], asCopies: true).value
        let local = try XCTUnwrap(store.items.last)
        XCTAssertTrue(local.file.owned)
        store.remove(local.id)
        await store.receive([local.url]).value
        XCTAssertEqual(store.items.count, 1)
        let output = try directory()
        await store.restore(local.id)
        let saved = await store.saveCopies([local], to: output)
        XCTAssertTrue(saved)
        let exported = output.appendingPathComponent(folder.lastPathComponent).appendingPathComponent("Invoice.txt")
        XCTAssertEqual(try Data(contentsOf: exported), Data("original".utf8))
        await store.flush()
        XCTAssertNil(store.storageError)
    }

    @MainActor
    func testHostedMissingAndRemovedRows() async throws {
        let root = try directory()
        let source = try sample("Travel receipts from September 2026.pdf")
        let store = await open(root)
        await store.receive([source]).value
        await store.receive([try sample(), try sample("Notes for the conference.txt")], asCopies: true).value
        store.remove(try XCTUnwrap(store.items.last?.id))
        await store.flush()
        try FileManager.default.removeItem(at: source)
        let reopened = await open(root)
        let shelf = ShelfPanel(store: reopened)
        defer { shelf.orderOut(nil) }
        shelf.makeKeyAndOrderFront(nil)
        let content = try XCTUnwrap(shelf.contentView)
        for removed in [false, true] {
            reopened.showingRemoved = removed
            try await Task.sleep(for: .milliseconds(300))
            content.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let screenshot = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            let attachment = XCTAttachment(data: screenshot, uniformTypeIdentifier: "public.png")
            attachment.name = removed ? "Recently Removed" : "Missing source"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        shelf.cancelOperation(nil)
        XCTAssertFalse(reopened.showingRemoved)
        XCTAssertTrue(shelf.isVisible)
        XCTAssertEqual(reopened.removed.count, 1)
        XCTAssertEqual(reopened.items.map(\.file.available), [false, true])
        await reopened.flush()
    }

    @MainActor
    func testConcurrentManifestChangeCannotBeClobbered() async throws {
        let root = try directory()
        let store = await open(root)
        await store.receive([try sample()]).value
        await store.flush()
        let manifest = root.appendingPathComponent("manifest.json")
        let newer = Data("new data".utf8)
        try newer.write(to: manifest, options: .atomic)
        store.clear()
        await store.flush()
        XCTAssertNotNil(store.storageError)
        XCTAssertEqual(try Data(contentsOf: manifest), newer)
    }
}
