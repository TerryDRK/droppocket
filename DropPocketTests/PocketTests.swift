import AppKit
import XCTest
@testable import DropPocket

final class PocketTests: XCTestCase {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func files() throws -> [URL] {
        let root = try folder()
        return try ["Receipt.txt", "Hotel.rtf", "Train.txt", "Notes.md"].enumerated().map { index, name in
            let url = root.appendingPathComponent(name)
            try Data(repeating: 65, count: (index + 1) * 1000).write(to: url)
            return url
        }
    }

    @MainActor
    func testRangeSelectionAndDragScope() async throws {
        let store = PocketStore()
        let urls = try files()
        await store.receive(urls).value
        let ids = store.items.map(\.id)
        XCTAssertEqual(store.delivery().map(\.url), urls)
        XCTAssertEqual(PocketSize.total(store.delivery()), .bytes(10_000))
        store.select(ids[3])
        store.select(ids[1], toggling: true)
        XCTAssertEqual(store.focusedID, ids[1])
        XCTAssertEqual(store.delivery(from: ids[3]).map(\.url), [urls[1], urls[3]])
        XCTAssertEqual(store.delivery(from: ids[0]).map(\.url), [urls[0]])
        XCTAssertEqual(PocketSize.total(store.delivery()), .bytes(6_000))
        store.select(ids[1], toggling: true)
        XCTAssertEqual(store.focusedID, ids[3])
        store.select(ids[1], extending: true)
        XCTAssertEqual(store.delivery().map(\.id), Array(ids[1...3]))
        store.select(ids[2], extending: true)
        XCTAssertEqual(store.delivery().map(\.id), Array(ids[2...3]))
        store.select(ids[0], toggling: true)
        store.select(ids[1], extending: true, toggling: true)
        XCTAssertEqual(store.selected, Set(ids))
        store.clearSelection()
        XCTAssertNil(store.focusedID)
        XCTAssertEqual(store.delivery().map(\.url), urls)
    }

    @MainActor
    func testReorderRemoveClearAndUndoPreserveIdentityAndFocus() async throws {
        let store = PocketStore()
        let urls = try files()
        await store.receive(urls).value
        let ids = store.items.map(\.id)
        store.select(ids[1])
        store.select(ids[3], toggling: true)
        store.move(ids[3], before: 0)
        let moved = [ids[3], ids[0], ids[1], ids[2]]
        XCTAssertEqual(store.items.map(\.id), moved)
        XCTAssertEqual(store.delivery().map(\.id), [ids[3], ids[1]])
        store.removeSelected()
        XCTAssertEqual(store.items.map(\.id), [ids[0], ids[2]])
        XCTAssertTrue(store.selected.isEmpty)
        XCTAssertNil(store.focusedID)
        store.undo()
        XCTAssertEqual(store.items.map(\.id), moved)
        XCTAssertEqual(store.selected, [ids[1], ids[3]])
        XCTAssertEqual(store.focusedID, ids[3])
        store.clear()
        XCTAssertTrue(store.items.isEmpty)
        store.undo()
        XCTAssertEqual(store.delivery().map(\.id), [ids[3], ids[1]])
        store.undo()
        XCTAssertEqual(store.items.map(\.id), ids)
        XCTAssertEqual(store.focusedID, ids[3])
        store.select(ids[2], extending: true)
        XCTAssertEqual(store.selected, [ids[2], ids[3]])
        store.move(ids[0], before: ids.count)
        XCTAssertEqual(store.items.map(\.id), [ids[1], ids[2], ids[3], ids[0]])
        for (index, file) in urls.enumerated() {
            XCTAssertEqual(try Data(contentsOf: file), Data(repeating: 65, count: (index + 1) * 1000))
        }
    }

    @MainActor
    func testUndoIgnoresNoOpsAndRestoresEarlierBatch() async throws {
        let store = PocketStore()
        let urls = try files()
        await store.receive([urls[0]]).value
        store.selectAll()
        let focus = store.focusedID
        await store.receive(Array(urls.dropFirst())).value
        store.move(store.items[1].id, before: 2)
        store.move(UUID(), before: 0)
        await store.receive(urls).value
        store.undo()
        XCTAssertEqual(store.items.map(\.url), [urls[0]])
        XCTAssertEqual(store.focusedID, focus)
        store.undo()
        XCTAssertFalse(store.canUndo)
        XCTAssertTrue(store.items.isEmpty)
        store.clear()
        XCTAssertFalse(store.canUndo)
    }

    @MainActor
    func testMixedSelectionAfterReorderAndUndoUsesOrderedFileWriters() async throws {
        let store = PocketStore()
        let directory = try folder()
        let nested = directory.appendingPathComponent("Nested.txt")
        let payload = Data("Nested file".utf8)
        try payload.write(to: nested)
        let files = try files()
        await store.receive([files[0], files[1], directory, files[2]]).value
        let ids = store.items.map(\.id)
        store.select(ids[0])
        store.select(ids[2], toggling: true)
        store.move(ids[2], before: 0)
        store.removeSelected()
        store.undo()
        let expected = [directory, files[0]]
        XCTAssertEqual(FileDrag.writers(for: store.delivery()) as [URL], expected)
        XCTAssertEqual(FileDrag.writers(for: store.delivery(from: ids[0])) as [URL], expected)
        XCTAssertEqual(FileDrag.writers(for: store.delivery(from: ids[1])) as [URL], [files[1]])
        XCTAssertEqual(try Data(contentsOf: nested), payload)
        store.clearSelection()
        XCTAssertEqual(store.delivery().map(\.id), [ids[2], ids[0], ids[1], ids[3]])
    }

    @MainActor
    func testMixedFolderSizeDoesNotTraverseSymlink() async throws {
        let store = PocketStore()
        let dir = try folder()
        let outside = try files()[0]
        let link = dir.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        let nested = dir.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data("abc".utf8).write(to: nested.appendingPathComponent("a.txt"))
        try Data("ab".utf8).write(to: dir.appendingPathComponent(".hidden"))
        let linkBytes = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: link.path)[.size] as? NSNumber)
        await store.receive([dir, outside]).value
        store.clear()
        store.undo()
        for _ in 0..<100 where store.items[0].measuring { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(PocketSize.total(store.items), .bytes(1005 + linkBytes.int64Value))
        store.select(store.items[0].id)
        XCTAssertEqual(PocketSize.total(store.delivery()), .bytes(5 + linkBytes.int64Value))
    }

    @MainActor
    private func key(_ code: UInt16, _ text: String, flags: NSEvent.ModifierFlags = [], in panel: NSPanel) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: 0, windowNumber: panel.windowNumber, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
        ))
        panel.sendEvent(event)
    }

    @MainActor
    func testPickerAllowsMixedSelectionAndCancelKeepsThePocket() async throws {
        let shelf = ShelfPanel()
        defer {
            shelf.picker?.cancel(nil)
            shelf.orderOut(nil)
        }
        let input = try files()
        await shelf.store.receive(input).value
        shelf.store.selectAll()
        shelf.makeKeyAndOrderFront(nil)
        try key(31, "o", flags: .command, in: shelf)
        let picker = try XCTUnwrap(shelf.picker)
        XCTAssertTrue(picker.canChooseFiles && picker.canChooseDirectories && picker.allowsMultipleSelection)
        try await Task.sleep(for: .milliseconds(500))
        picker.cancel(nil)
        for _ in 0..<100 where shelf.picker != nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(shelf.picker)
        XCTAssertEqual(shelf.store.items.map(\.url), input)
        XCTAssertEqual(shelf.store.selected.count, 4)
    }

    @MainActor
    func testShelfKeyboardCommandsAndQuickLook() async throws {
        let shelf = ShelfPanel()
        defer { shelf.orderOut(nil) }
        await shelf.store.receive(try files()).value
        shelf.makeKeyAndOrderFront(nil)
        try key(125, "\u{f701}", in: shelf)
        XCTAssertEqual(shelf.store.focusedID, shelf.store.items[0].id)
        let wasKey = shelf.isKeyWindow
        try key(49, " ", in: shelf)
        let preview = try XCTUnwrap(shelf.preview)
        XCTAssertTrue(preview.isVisible)
        XCTAssertEqual(preview.title, "Receipt.txt")
        try key(53, "\u{1b}", in: preview)
        XCTAssertFalse(preview.isVisible)
        if wasKey { XCTAssertTrue(shelf.isKeyWindow) }
        XCTAssertTrue(shelf.isVisible)
        try key(125, "\u{f701}", flags: .shift, in: shelf)
        XCTAssertEqual(shelf.store.selected.count, 2)
        try key(0, "a", flags: .command, in: shelf)
        XCTAssertEqual(shelf.store.selected.count, 4)
        try key(51, "\u{7f}", in: shelf)
        XCTAssertTrue(shelf.store.items.isEmpty)
        try key(6, "z", flags: .command, in: shelf)
        XCTAssertEqual(shelf.store.items.count, 4)
        XCTAssertEqual(shelf.store.selected.count, 4)
        try key(53, "\u{1b}", in: shelf)
        XCTAssertFalse(shelf.isVisible)
    }

    @MainActor
    func testHostedReorderUsesLocalTypeAndVisibleRows() async throws {
        let shelf = ShelfPanel()
        let drag = FixtureDrag()
        defer {
            shelf.orderOut(nil)
            drag.draggingPasteboard.releaseGlobally()
        }
        let urls = try files()
        await shelf.store.receive(urls).value
        shelf.store.select(shelf.store.items[1].id)
        shelf.store.select(shelf.store.items[3].id, toggling: true)
        shelf.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(350))
        let content = try XCTUnwrap(shelf.contentView)
        content.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        let screenshot = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: screenshot, uniformTypeIdentifier: "public.png")
        attachment.name = "Selected files"
        attachment.lifetime = .keepAlways
        add(attachment)
        let reorder = shelf.target.reorder
        let surface = try XCTUnwrap(reorder.surface)
        XCTAssertEqual(surface.bounds.height, 4 * RowReorder.pitch, accuracy: 1)
        let writer = reorder.prepare(id: shelf.store.items[3].id)
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([writer]))
        XCTAssertNil(drag.draggingPasteboard.availableType(from: [.fileURL]))
        drag.draggingDestinationWindow = shelf
        drag.draggingSource = reorder
        drag.draggingSourceOperationMask = .move
        drag.draggingLocation = surface.convert(NSPoint(x: 12, y: 4), to: nil)
        XCTAssertEqual(shelf.target.draggingEntered(drag), .move)
        XCTAssertEqual(reorder.slot, 0)
        XCTAssertTrue(shelf.target.performDragOperation(drag))
        XCTAssertEqual(shelf.store.delivery().map(\.url), [urls[3], urls[1]])
        XCTAssertNil(reorder.slot)
        XCTAssertFalse(shelf.store.receiving)
    }

    @MainActor
    func testRowHitTargetsAndModifierClicks() async throws {
        let shelf = ShelfPanel()
        defer { shelf.orderOut(nil) }
        await shelf.store.receive(try files()).value
        let ids = shelf.store.items.map(\.id)
        shelf.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(150))
        let surface = try XCTUnwrap(shelf.target.reorder.surface)
        let content = try XCTUnwrap(shelf.contentView)
        let root = try XCTUnwrap(content.superview)
        let grip = surface.convert(NSPoint(x: 12, y: 22), to: root)
        XCTAssertTrue(content.hitTest(grip) is ReorderGrip.Grip, "\(String(describing: content.hitTest(grip)))")
        func click(_ index: Int, flags: NSEvent.ModifierFlags = []) throws {
            let location = surface.convert(NSPoint(x: 110, y: 22 + CGFloat(index) * RowReorder.pitch), to: nil)
            let target = try XCTUnwrap(content.hitTest(root.convert(location, from: nil)) as? DragHandle.Source)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: location, modifierFlags: flags,
                    timestamp: 0, windowNumber: shelf.windowNumber, context: nil,
                    eventNumber: 1, clickCount: 1, pressure: 1
                ))
                if type == .leftMouseDown {
                    target.mouseDown(with: event)
                } else {
                    target.mouseUp(with: event)
                }
            }
        }
        try click(0)
        try click(2, flags: .command)
        XCTAssertEqual(shelf.store.selected, [ids[0], ids[2]])
        try click(3, flags: .shift)
        XCTAssertEqual(shelf.store.selected, [ids[2], ids[3]])
        try click(1)
        XCTAssertEqual(shelf.store.selected, [ids[1]])
    }

    @MainActor
    func testScrollingListCanReorderBeyondInitialViewport() async throws {
        let shelf = ShelfPanel()
        defer { shelf.orderOut(nil) }
        let urls = try (0..<4).flatMap { _ in try files() }
        await shelf.store.receive(urls).value
        shelf.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        let reorder = shelf.target.reorder
        let surface = try XCTUnwrap(reorder.surface)
        let clip = try XCTUnwrap(surface.enclosingScrollView?.contentView)
        let pointer = clip.convert(NSPoint(x: clip.bounds.midX, y: clip.bounds.maxY - 4), to: nil)
        let initialY = surface.convert(pointer, from: nil).y
        for _ in 0..<12 {
            XCTAssertEqual(reorder.update(at: pointer, count: urls.count), .move)
        }
        let slot = try XCTUnwrap(reorder.slot)
        XCTAssertGreaterThan(slot, RowReorder.insertionSlot(at: initialY, count: urls.count))
        XCTAssertEqual(reorder.update(at: NSPoint(x: -1, y: -1), count: urls.count), [])
        XCTAssertNil(reorder.slot)
    }
}
