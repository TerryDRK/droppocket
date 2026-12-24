import AppKit
import XCTest
@testable import DropPocket

// A private pasteboard keeps the user's clipboard and any live drag intact.
@MainActor
private final class FixtureDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingSource: Any?
    var draggingLocation = CGPoint(x: 5, y: 200)
    var draggingDestinationWindow: NSWindow?
    var draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight = .none
    nonisolated var draggedImage: NSImage? { nil }
    var draggedImageLocation = CGPoint.zero
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?,
        classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

final class EdgeTests: XCTestCase {
    @MainActor
    func testWatcherIgnoresTextAndDoesNotOpenOnMetadataAlone() async throws {
        let shelf = ShelfPanel()
        let edges = EdgeController(shelf: shelf)
        let board = NSPasteboard.withUniqueName()
        defer {
            edges.stop()
            board.releaseGlobally()
        }
        let strip = try XCTUnwrap(edges.target.window)
        let url = FileManager.default.temporaryDirectory as NSURL
        edges.start(edge: .off, board: board)
        XCTAssertTrue(board.writeObjects([url]))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(strip.isVisible)
        edges.start(edge: .right, board: board)
        board.clearContents()
        board.setString("text", forType: .string)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(strip.isVisible)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([url]))
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(shelf.isVisible)
        XCTAssertTrue(shelf.store.items.isEmpty)
        edges.stop()
        XCTAssertFalse(strip.isVisible)
    }

    @MainActor
    func testDwellCancelAndContinueIntoShelf() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.max { $0.frame.maxX < $1.frame.maxX })
        let shelf = ShelfPanel()
        let edges = EdgeController(shelf: shelf)
        let drag = FixtureDrag()
        defer {
            edges.stop()
            shelf.orderOut(nil)
            drag.draggingPasteboard.releaseGlobally()
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("sample".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([url as NSURL]))
        edges.start(edge: .right, board: drag.draggingPasteboard)
        edges.placeTarget(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
        let strip = try XCTUnwrap(edges.target.window)
        XCTAssertTrue(strip.isVisible)
        XCTAssertEqual(edges.target.bounds.width, 16)
        XCTAssertFalse(shelf.isVisible)
        drag.draggingDestinationWindow = strip
        drag.draggingSourceOperationMask = .move
        XCTAssertEqual(edges.target.draggingEntered(drag), [])
        drag.draggingSourceOperationMask = .copy
        XCTAssertEqual(edges.target.draggingUpdated(drag), .copy)
        edges.target.draggingExited(drag)
        try await Task.sleep(for: .milliseconds(320))
        XCTAssertFalse(shelf.isVisible)

        XCTAssertEqual(edges.target.draggingEntered(drag), .copy)
        XCTAssertFalse(shelf.isVisible)
        try await Task.sleep(for: .milliseconds(320))
        XCTAssertTrue(shelf.isVisible)
        XCTAssertFalse(shelf.isKeyWindow)
        edges.target.draggingExited(drag)
        drag.draggingDestinationWindow = shelf
        XCTAssertEqual(shelf.target.draggingEntered(drag), .copy)
        XCTAssertTrue(shelf.store.receiving)
        XCTAssertTrue(shelf.target.performDragOperation(drag))
        await shelf.store.waitForImports()
        edges.stop()
        XCTAssertTrue(shelf.isVisible)
        XCTAssertFalse(strip.isVisible)
        XCTAssertFalse(shelf.store.receiving)
        XCTAssertEqual(shelf.store.items.map(\.url), [url])
    }
}
