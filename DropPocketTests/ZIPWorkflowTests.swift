import AppKit
import XCTest
@testable import DropPocket

@MainActor
final class ZIPWorkflowTests: XCTestCase {
    private func fixture(large: Bool = false) async throws -> (PocketStore, URL, [URL]) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("Receipts")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let files = try ["A", "B", "C", "D", "E"].map { name in
            let file = folder.appendingPathComponent(name + ".txt")
            try Data(name.utf8).write(to: file)
            if large && name == "B" {
                let handle = try FileHandle(forWritingTo: file)
                try handle.truncate(atOffset: 96 * 1024 * 1024)
                try handle.close()
            }
            return file
        }
        let library = dir.appendingPathComponent("Library")
        let store = PocketStore(library: PocketLibrary(root: library))
        await store.receive(Array(files.prefix(4))).value
        store.select(store.items[1].id)
        store.select(store.items[3].id, toggling: true)
        await store.flush()
        return (store, library, files)
    }

    private func waitForWriter(_ store: PocketStore) async throws {
        for _ in 0..<500 {
            switch store.zip.phase {
            case .working(let progress) where progress.done > 0: return
            case .inspecting, .working: try await Task.sleep(for: .milliseconds(2))
            case .failed(let reason): XCTFail(reason); return
            default: XCTFail("Did not observe writing"); return
            }
        }
        XCTFail("Timed out waiting for ZIP progress")
    }

    func testFrozenSelectionKeepChoicesArrivalUndoAndRestart() async throws {
        for only in [true, false] {
            let (store, root, files) = try await fixture(large: true)
            let previous = store.selected
            XCTAssertEqual(store.zipLabel, "ZIP Selected (2)")
            store.zip.start(store)
            try await waitForWriter(store)
            store.selectAll()
            store.removeSelected()
            XCTAssertEqual(store.items.count, 4)
            await store.receive([files[4]]).value
            await store.zip.wait()
            guard case .ready(let id, _) = store.zip.phase else { return XCTFail("Expected verified ZIP") }
            let zip = try XCTUnwrap(store.focusedItem)
            XCTAssertEqual(zip.id, id)
            XCTAssertEqual(try ZIPService.contents(at: zip.url), ["B.txt", "D.txt"])
            // The prompt must already be recoverable as Keep Both.
            let duringPrompt = PocketStore(library: PocketLibrary(root: root))
            await duringPrompt.flush()
            XCTAssertEqual(duringPrompt.items.map(\.name), ["A.txt", "Receipts.zip", "B.txt", "C.txt", "D.txt", "E.txt"])
            XCTAssertEqual(duringPrompt.focusedItem?.archive?.sources, previous)
            store.zip.keep(store, only: only)
            await store.flush()
            let expected = only ? ["A.txt", "Receipts.zip", "C.txt", "E.txt"] : duringPrompt.items.map(\.name)
            XCTAssertEqual(store.items.map(\.name), expected)
            XCTAssertEqual(store.delivery().map(\.id), [id])
            let reopened = PocketStore(library: PocketLibrary(root: root))
            await reopened.flush()
            XCTAssertEqual(reopened.items.map(\.name), expected)
            XCTAssertEqual(reopened.selected, [id])
            store.undo()
            XCTAssertEqual(store.items.map(\.url), files)
            XCTAssertEqual(store.selected, previous)
            XCTAssertEqual(store.removed.map(\.id), [id])
            await store.flush()
            XCTAssertNil(store.storageError)
            XCTAssertTrue(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        }
    }

    func testCancellationRemovesPartialAndRestoresSelection() async throws {
        let (store, root, _) = try await fixture(large: true)
        let selected = store.selected
        store.zip.start(store)
        try await waitForWriter(store)
        store.clearSelection()
        store.zip.dismiss(store)
        await store.zip.wait()
        await store.flush()
        XCTAssertFalse(store.zip.active)
        XCTAssertEqual(store.selected, selected)
        XCTAssertEqual(store.items.count, 4)
        for directory in ["Staging", "Items"] {
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(directory).path).isEmpty)
        }
    }

    func testLateArrivalWhileChoosingSurvivesBothUndoSteps() async throws {
        let (store, _, files) = try await fixture()
        let original = store.selected
        store.zip.start(store)
        await store.zip.wait()
        await store.receive([files[4]]).value
        store.zip.keep(store, only: true)
        XCTAssertEqual(store.items.map(\.name), ["A.txt", "Receipts.zip", "C.txt", "E.txt"])
        store.undo()
        XCTAssertEqual(store.items.map(\.url), files)
        XCTAssertEqual(store.selected, original)
        store.undo()
        XCTAssertEqual(store.items.map(\.url), Array(files.prefix(4)))
        XCTAssertEqual(store.removed.count, 1)
        await store.flush()
        XCTAssertNil(store.storageError)
    }

    func testRepackingAnArchiveWithSourcesAndUnrelatedItems() async throws {
        for choice in [RepackChoice.archive, .both] {
            let (store, _, _) = try await fixture()
            store.zip.start(store)
            await store.zip.wait()
            store.zip.keep(store, only: false)
            store.clearSelection()
            store.zip.start(store)
            guard case .repack = store.zip.phase else { return XCTFail("Expected repack choice") }
            store.zip.repack(choice, in: store)
            await store.zip.wait()
            let zip = try XCTUnwrap(store.focusedItem)
            let expected = choice == .archive ? ["A.txt", "Receipts.zip", "C.txt"] :
                ["A.txt", "Receipts.zip", "B.txt", "C.txt", "D.txt"]
            XCTAssertEqual(try ZIPService.contents(at: zip.url), expected)
            store.zip.keep(store, only: true)
            XCTAssertEqual(store.items.count, choice == .archive ? 3 : 1)
            XCTAssertEqual(store.removed.count, 1)
            store.undo()
            XCTAssertEqual(store.items.count, 5)
            XCTAssertTrue(store.selected.isEmpty)
            await store.flush()
            XCTAssertNil(store.storageError)
        }
    }

    func testAllRenameDismissPreviewExportAndRepack() async throws {
        let (store, root, files) = try await fixture()
        let shelf = ShelfPanel(store: store)
        shelf.makeKeyAndOrderFront(nil)
        defer { shelf.orderOut(nil) }
        await store.receive([files[4]], asCopies: true).value
        store.zip.start(store, all: true)
        await store.zip.wait()
        guard case .ready = store.zip.phase else { return XCTFail("Expected ZIP All") }
        store.zip.rename("收入.zip.ZIP", in: store)
        await store.zip.wait()
        try await capture(shelf, "ZIP ready")
        shelf.cancelOperation(nil)
        let item = try XCTUnwrap(store.focusedItem)
        XCTAssertEqual(item.name, "收入.zip")
        XCTAssertEqual(store.items.count, 6)
        XCTAssertEqual(store.delivery().map(\.id), [item.id])
        try await capture(shelf, "Drag ZIP")
        store.zip.preview(item, in: store)
        await store.zip.wait()
        guard case .contents(_, let paths) = store.zip.phase else { return XCTFail("No preview") }
        try await capture(shelf, "ZIP preview")
        XCTAssertEqual(paths, ["A.txt", "B.txt", "C.txt", "D.txt", "E.txt"])
        store.zip.dismiss(store)
        let export = root.deletingLastPathComponent()
        let saved = await store.saveCopies([item], to: export)
        XCTAssertTrue(saved)
        XCTAssertEqual(item.archive?.saved, true)
        store.selectAll()
        store.zip.start(store)
        guard case .repack = store.zip.phase else { return XCTFail("Missing repack warning") }
        store.zip.repack(.originals, in: store)
        await store.zip.wait()
        XCTAssertEqual(store.focusedItem?.archive?.sources.count, 5)
        store.zip.keep(store, only: true)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertTrue(store.items.contains { $0.id == item.id })
        XCTAssertEqual(store.removed.count, 1)
        store.clear()
        await store.flush()
        let reopened = PocketStore(library: PocketLibrary(root: root))
        await reopened.flush()
        XCTAssertTrue(reopened.items.isEmpty)
        await reopened.restore(item.id)
        await reopened.flush()
        XCTAssertEqual(reopened.focusedItem?.archive?.saved, true)
        XCTAssertEqual(try ZIPService.contents(at: export.appendingPathComponent("收入.zip")), paths)
    }

    func testSourceLostAfterReviewWithholdsArchive() async throws {
        let (store, root, files) = try await fixture()
        let folder = files[0].deletingLastPathComponent()
        try Data().write(to: folder.appendingPathComponent(".hidden"))
        await store.receive([folder]).value
        store.clearSelection()
        XCTAssertEqual(store.zipLabel, "ZIP All (5)")
        store.zip.start(store)
        await store.zip.wait()
        guard case .review = store.zip.phase else { return XCTFail("Expected review") }
        try FileManager.default.removeItem(at: files[1])
        store.zip.confirm(store)
        await store.zip.wait()
        guard case .failed = store.zip.phase else { return XCTFail("Missing source accepted") }
        XCTAssertEqual(store.items.count, 5)
        XCTAssertTrue(store.selected.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Items").path).isEmpty)
        store.zip.dismiss(store)
        await store.flush()
    }

    private func capture(_ panel: ShelfPanel, _ name: String) async throws {
        try await Task.sleep(for: .milliseconds(240))
        let content = try XCTUnwrap(panel.contentView)
        content.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        let image = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: image, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
