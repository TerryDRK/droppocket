import AppKit
import XCTest
@testable import DropPocket

final class FileDragTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    @MainActor
    func testThreeFoldersThroughPasteboardsAndIndependentCopies() async throws {
        let store = PocketStore()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let sources = try ["旅费.txt", "Photo 2.dat", "Report.pdf"].map { name in
            let url = try makeDirectory().appendingPathComponent(name)
            try Data(name.utf8).write(to: url)
            return url
        }

        // Exercise AppKit URL decoding, including a multi-file drop.
        for batch in [[sources[0]], Array(sources.dropFirst())] {
            board.clearContents()
            XCTAssertTrue(board.writeObjects(batch as [NSURL]))
            XCTAssertTrue(FileDrag.accepts(board, external: true, operations: [.copy, .move]))
            XCTAssertFalse(FileDrag.accepts(board, external: true, operations: .move))
            XCTAssertFalse(FileDrag.accepts(board, external: false, operations: .copy))
            XCTAssertTrue(FileDrag.read(board, into: store))
        }
        await store.waitForImports()
        XCTAssertEqual(store.items.map(\.url), sources)
        XCTAssertFalse(store.importing)
        XCTAssertNil(store.notice)

        let out = NSPasteboard.withUniqueName()
        defer { out.releaseGlobally() }
        XCTAssertTrue(out.writeObjects(FileDrag.writers(for: store.items)))
        let urls = try XCTUnwrap(out.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL])
        XCTAssertEqual(urls, sources)
        XCTAssertEqual(FileDrag.operation(for: .outsideApplication), .copy)
        XCTAssertEqual(FileDrag.operation(for: .withinApplication), [])

        // Stand in for a copy destination. This does not simulate Finder's UI.
        let destination = try makeDirectory()
        for url in urls {
            let copy = destination.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: copy)
            XCTAssertEqual(try Data(contentsOf: copy), try Data(contentsOf: url))
            XCTAssertEqual(try Data(contentsOf: url), Data(url.lastPathComponent.utf8))
        }
        XCTAssertEqual(store.items.count, 3)
    }

    @MainActor
    func testRepeatedFilesAndNameCollision() async throws {
        let store = PocketStore()
        let first = try makeDirectory().appendingPathComponent("A.txt")
        let second = try makeDirectory().appendingPathComponent("A.txt")
        try Data("one".utf8).write(to: first)
        try Data("two".utf8).write(to: second)
        await store.receive([first, second, first]).value
        XCTAssertEqual(store.items.map(\.url), [first, second])
        let id = try XCTUnwrap(store.items.first?.id)
        XCTAssertEqual(store.repeated, [id])
        let link = first.deletingLastPathComponent().appendingPathComponent("hardlink.txt")
        try FileManager.default.linkItem(at: first, to: link)
        await store.receive([link]).value
        XCTAssertEqual(store.repeated, [id])
        XCTAssertEqual(store.items.count, 2)
        store.remove(id)
        XCTAssertEqual(store.items.map(\.url), [second])
        XCTAssertEqual(try Data(contentsOf: first), Data("one".utf8))
    }

    @MainActor
    func testPartialRejectionAndFolder() async throws {
        let store = PocketStore()
        let directory = try makeDirectory()
        await store.receive([directory, directory.appendingPathComponent("missing"),
                             try XCTUnwrap(URL(string: "https://example.com"))]).value
        XCTAssertEqual(store.items.count, 1)
        XCTAssertTrue(store.items[0].file.isDirectory)
        XCTAssertTrue(try XCTUnwrap(store.notice).contains("2 skipped"))
        let text = NSPasteboard.withUniqueName()
        defer { text.releaseGlobally() }
        text.setString("plain text", forType: .string)
        XCTAssertFalse(FileDrag.accepts(text, external: true, operations: .copy))
    }

    func testOuterEdgesOnly() throws {
        let left = CGRect(x: -1440, y: -200, width: 1440, height: 900)
        let right = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let displays = [left, right]
        let point = CGPoint(x: 1919, y: 460)
        XCTAssertNotNil(ShelfEdge.right.target(on: right, at: point, displays: displays))
        XCTAssertNil(ShelfEdge.off.target(on: right, at: point, displays: displays))
        XCTAssertNil(ShelfEdge.left.target(on: right, at: point, displays: displays))
        XCTAssertNil(ShelfEdge.right.target(on: left, at: CGPoint(x: -1, y: 100), displays: displays))
        XCTAssertNil(ShelfEdge.left.target(on: right, at: CGPoint(x: 0, y: 100), displays: displays))
        let outer = CGPoint(x: -1440, y: 100)
        XCTAssertNotNil(ShelfEdge.left.target(on: left, at: outer, displays: displays))
        let origin = ShelfPlacement.near(outer, in: left)
        XCTAssertTrue(left.contains(CGRect(origin: origin, size: ShelfPlacement.size)))
    }

    @MainActor
    func testEdgeRevealDoesNotBecomeKey() throws {
        let shelf = ShelfPanel()
        defer { shelf.orderOut(nil) }
        let screen = try XCTUnwrap(NSScreen.main)
        let previous = NSApp.keyWindow
        shelf.reveal(at: CGPoint(x: screen.frame.maxX - 1, y: screen.frame.midY), on: screen)
        XCTAssertTrue(shelf.isVisible)
        XCTAssertFalse(shelf.isKeyWindow)
        XCTAssertTrue(NSApp.keyWindow === previous)
        XCTAssertTrue(shelf.target.registeredDraggedTypes.contains(.fileURL))
    }
}
