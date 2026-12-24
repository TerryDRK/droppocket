import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCTest
@testable import DropPocket

@MainActor
final class EverydayTests: XCTestCase {
    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func defaults() throws -> UserDefaults {
        let suite = "DropPocketTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func panel(_ root: URL) throws -> ShelfPanel {
        let store = PocketStore(library: PocketLibrary(root: root.appendingPathComponent("Library")))
        return try ShelfPanel(store: store, controls: ShelfControls(defaults: defaults()))
    }

    private func file(_ name: String = "Lease.txt") throws -> URL {
        let file = try directory().appendingPathComponent(name)
        try Data(name.utf8).write(to: file)
        return file
    }

    private func key(_ code: Int, _ text: String, _ flags: NSEvent.ModifierFlags, _ panel: ShelfPanel) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                                 timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                                 characters: text, charactersIgnoringModifiers: text,
                                                 isARepeat: false, keyCode: UInt16(code)))
        panel.sendEvent(event)
    }

    private func capture(_ view: NSView, _ name: String) async throws {
        try await Task.sleep(for: .milliseconds(200))
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testRentalApplicationCopyTwiceCollapseAndRestart() async throws {
        let root = try directory()
        let shelf = try panel(root)
        let board = NSPasteboard.withUniqueName()
        defer {
            shelf.orderOut(nil)
            board.releaseGlobally()
        }
        let sources = try ["Application.pdf", "Kitchen.jpg", "Garden.jpg", "Reference.txt"].map(file)
        let store = shelf.store
        let screen = try XCTUnwrap(NSScreen.main)
        shelf.reveal(at: CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY), on: screen)
        let frame = shelf.frame
        XCTAssertTrue(board.writeObjects(Array(sources.prefix(3)) as [NSURL]))
        FileDrag.paste(store, from: board)
        await store.receive([sources[3]], asCopies: true).value
        XCTAssertEqual(store.items.count, 4)
        try key(kVK_ANSI_J, "j", .command, shelf)
        await store.zip.wait()
        guard case .ready = store.zip.phase else { return XCTFail("No keep prompt") }
        try key(kVK_Return, "\r", .command, shelf)
        let zip = try XCTUnwrap(store.focusedItem)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(try ZIPService.contents(at: zip.url), sources.map(\.lastPathComponent))
        XCTAssertEqual(store.removed.count, 1)
        for operation: NSDragOperation in [[], .move, .link] {
            shelf.deliveryEnded(operation)
            XCTAssertFalse(shelf.controls.collapsed)
        }
        let content = try XCTUnwrap(shelf.contentView)
        for index in 0..<2 {
            FileDrag.copy(store, to: board)
            let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            XCTAssertEqual(urls, [zip.url])
            shelf.deliveryEnded(.copy)
            XCTAssertTrue(shelf.controls.collapsed)
            XCTAssertEqual(shelf.frame.size, ShelfPlacement.badgeSize)
            if index == 0 { try await capture(content, "Badge") }
            try key(kVK_Return, "\r", [], shelf)
            XCTAssertEqual(shelf.frame, frame)
            XCTAssertEqual(store.selected, [zip.id])
        }
        try key(kVK_ANSI_P, "p", .command, shelf)
        shelf.deliveryEnded(.copy)
        XCTAssertTrue(shelf.controls.pinned)
        XCTAssertFalse(shelf.controls.collapsed)
        await store.flush()
        let reopened = try panel(root)
        await reopened.store.flush()
        XCTAssertEqual(reopened.store.focusedID, zip.id)
        XCTAssertEqual(reopened.store.items.map(\.url), [zip.url])
        reopened.store.zip.start(reopened.store)
        try key(kVK_Escape, "\u{1b}", [], reopened)
        await reopened.store.zip.wait()
        await reopened.store.flush()
        XCTAssertFalse(reopened.store.zip.active)
        let afterCancel = try panel(root)
        await afterCancel.store.flush()
        XCTAssertEqual(afterCancel.store.selected, [zip.id])
        XCTAssertEqual(afterCancel.store.items.map(\.url), [zip.url])
        reopened.store.clear()
        await reopened.store.flush()
        XCTAssertEqual(reopened.store.removed.count, 2)
        XCTAssertEqual(try ZIPService.contents(at: zip.url).count, 4)
        XCTAssertTrue(sources.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    func testEdgeCancellationRestoresBadgeAndDropReopensIt() async throws {
        let shelf = try panel(directory())
        let edges = EdgeController(shelf: shelf)
        let drag = FixtureDrag()
        defer {
            edges.stop()
            shelf.orderOut(nil)
            drag.draggingPasteboard.releaseGlobally()
        }
        let screen = try XCTUnwrap(NSScreen.screens.max { $0.frame.maxX < $1.frame.maxX })
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        await shelf.store.receive([try file()]).value
        shelf.reveal(at: point, on: screen)
        shelf.deliveryEnded(.copy)
        let badge = shelf.frame
        let next = try file("New.txt")
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([next as NSURL]))
        edges.start(edge: .right, board: drag.draggingPasteboard)
        edges.placeTarget(at: point)
        drag.draggingDestinationWindow = edges.target.window
        XCTAssertEqual(edges.target.draggingEntered(drag), .copy)
        try await Task.sleep(for: .milliseconds(320))
        XCTAssertFalse(shelf.controls.collapsed)
        XCTAssertFalse(shelf.isKeyWindow)
        edges.stop()
        XCTAssertTrue(shelf.controls.collapsed)
        XCTAssertEqual(shelf.frame, badge)
        drag.draggingDestinationWindow = shelf
        XCTAssertEqual(shelf.target.draggingEntered(drag), .copy)
        XCTAssertTrue(shelf.target.performDragOperation(drag))
        await shelf.store.flush()
        XCTAssertFalse(shelf.controls.collapsed)
        XCTAssertEqual(shelf.store.items.map(\.name), ["Lease.txt", "New.txt"])
    }

    func testPinSettingsAndAutomaticKeepChoices() async throws {
        let prefs = try defaults()
        let controls = ShelfControls(defaults: prefs)
        XCTAssertFalse(controls.pinned)
        XCTAssertEqual(controls.zipChoice, .ask)
        controls.pinned = true
        controls.edge = .left
        controls.zipChoice = .both
        let saved = ShelfControls(defaults: prefs)
        XCTAssertTrue(saved.pinned)
        XCTAssertEqual(saved.edge, .left)
        XCTAssertEqual(saved.zipChoice, .both)
        let store = PocketStore(library: PocketLibrary(root: try directory()))
        let shelf = ShelfPanel(store: store, controls: saved)
        defer { shelf.orderOut(nil) }
        await store.receive([try file()]).value
        shelf.makeKeyAndOrderFront(nil)
        try key(kVK_ANSI_Comma, ",", .command, shelf)
        XCTAssertTrue(saved.showingSettings)
        try await capture(XCTUnwrap(shelf.contentView), "Settings")
        try key(kVK_Escape, "\u{1b}", [], shelf)
        XCTAssertFalse(saved.showingSettings)
        XCTAssertTrue(shelf.isVisible)
        for choice in [ZIPChoice.both, .only] {
            saved.zipChoice = choice
            store.zip.start(store)
            await store.zip.wait()
            XCTAssertFalse(store.zip.active)
            XCTAssertEqual(store.items.count, choice == .both ? 2 : 1)
            XCTAssertNotNil(store.focusedItem?.archive)
            store.undo()
            XCTAssertEqual(store.items.map(\.name), ["Lease.txt"])
        }
        await store.flush()
    }

    func testAppearanceKeyboardAndMenuPrivacy() async throws {
        let shelf = try panel(directory())
        defer { shelf.orderOut(nil) }
        let store = shelf.store
        let mark = MenuStatus(store: store).image()
        XCTAssertTrue(mark.isTemplate)
        let empty = try XCTUnwrap(mark.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: empty))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "Empty menu icon"
        attachment.lifetime = .keepAlways
        add(attachment)
        let names = ["Receipt.txt", "Lease.txt", "Letter.txt", "Application.txt"]
        await store.receive(try names.map(file)).value
        let status = MenuStatus(store: store)
        XCTAssertEqual(status.label, "DropPocket, 4 items")
        XCTAssertNotEqual(empty, status.image().tiffRepresentation)
        shelf.makeKeyAndOrderFront(nil)
        let content = try XCTUnwrap(shelf.contentView)
        try key(kVK_DownArrow, "\u{f701}", [], shelf)
        try key(kVK_DownArrow, "\u{f701}", .command, shelf)
        XCTAssertEqual(store.focusedItem?.name, "Receipt.txt")
        XCTAssertEqual(store.items[1].name, "Receipt.txt")
        try key(kVK_DownArrow, "\u{f701}", .shift, shelf)
        XCTAssertEqual(store.selected.count, 2)
        for appearance in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua] {
            shelf.appearance = NSAppearance(named: appearance)
            try await capture(content, appearance.rawValue)
        }
        try key(kVK_ANSI_A, "a", [.command, .shift], shelf)
        XCTAssertTrue(store.selected.isEmpty)
        await store.flush()
    }

    // SwiftUI accessibility nodes implement the AppKit attribute selectors
    // without always declaring conformance to NSAccessibilityProtocol.
    private func labels(_ root: NSObject, depth: Int = 0) -> [String] {
        guard depth < 16 else { return [] }
        func attribute(_ selector: String, _ key: String) -> AnyObject? {
            let getter = NSSelectorFromString(selector)
            if root.responds(to: getter), let result = root.perform(getter) {
                return result.takeUnretainedValue()
            }
            let legacy = NSSelectorFromString("accessibilityAttributeValue:")
            guard root.responds(to: legacy) else { return nil }
            return root.perform(legacy, with: key)?.takeUnretainedValue()
        }
        var result = [attribute("accessibilityLabel", "AXDescription"),
                      attribute("accessibilityTitle", "AXTitle"),
                      attribute("accessibilityValue", "AXValue")].compactMap { $0 as? String }
        let children = attribute("accessibilityChildren", "AXChildren") as? [NSObject] ?? []
        for child in children { result += labels(child, depth: depth + 1) }
        return result
    }

    func testAccessibilityNamesForBatchAndBadge() async throws {
        let shelf = try panel(directory())
        defer { shelf.orderOut(nil) }
        // Materialize SwiftUI's accessibility elements without changing the
        // user's system-wide VoiceOver setting.
        let host = try XCTUnwrap(shelf.target.subviews.first as? NSHostingView<ShelfView>)
        let accessible = NSHostingView(rootView: host.rootView.environment(\.accessibilityEnabled, true))
        accessible.sizingOptions = []
        accessible.frame = host.frame
        accessible.autoresizingMask = [.width, .height]
        shelf.target.replaceSubview(host, with: accessible)
        await shelf.store.receive([try file(), try file("Reference.txt"), try file("Notes.txt")]).value
        let items = shelf.store.items
        shelf.makeKeyAndOrderFront(nil)
        try key(kVK_DownArrow, "\u{f701}", [], shelf)
        try key(kVK_DownArrow, "\u{f701}", .option, shelf)
        try key(kVK_DownArrow, "\u{f701}", .option, shelf)
        XCTAssertEqual(shelf.store.selected, [items[0].id])
        XCTAssertEqual(shelf.store.highlightedID, items[2].id)
        try key(kVK_Space, " ", .option, shelf)
        XCTAssertEqual(shelf.store.selected, [items[0].id, items[2].id])
        try await Task.sleep(for: .milliseconds(250))
        let names = labels(shelf).joined(separator: " | ")
        for label in ["Pin Open", "ZIP Selected (2)", "Drag 2", "Lease.txt", "Remove Reference.txt"] {
            XCTAssertTrue(names.contains(label), "Missing \(label) in \(names)")
        }
        shelf.deliveryEnded(.copy)
        try await Task.sleep(for: .milliseconds(200))
        let badge = labels(shelf).joined(separator: " | ")
        XCTAssertTrue(badge.contains("Open DropPocket") && badge.contains("3 items"), badge)
        XCTAssertFalse(badge.contains("Lease.txt"))
        await shelf.store.flush()
    }

    func testResourceProfile() async throws {
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let seconds = try XCTUnwrap(delegate.timeToStatus)
        XCTAssertGreaterThanOrEqual(seconds, 0)
        guard ProcessInfo.processInfo.environment["EVERYDAY_PROFILE"] == "1" else { return }
        func sample(_ label: String) -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) +
                Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
            print("Everyday \(label) CPU \(cpu) peak RSS \(usage.ru_maxrss)")
            return cpu
        }
        print("Everyday status ready \(seconds) s")
        for screen in NSScreen.screens { print("Everyday screen \(screen.frame) visible \(screen.visibleFrame)") }
        try await Task.sleep(for: .seconds(1))
        let start = sample("idle start")
        try await Task.sleep(for: .seconds(5))
        print("Everyday idle CPU \((sample("idle end") - start) * 20)% of one core")
        let shelf = try panel(directory())
        defer { shelf.orderOut(nil) }
        let source = try file()
        await shelf.store.receive([source]).value
        shelf.makeKeyAndOrderFront(nil)
        shelf.store.selectAll()
        shelf.togglePreview()
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(shelf.preview?.isVisible == true)
        _ = sample("preview")
        shelf.togglePreview()
        let large = try file("Large.bin")
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: 256 * 1024 * 1024)
        try handle.close()
        await shelf.store.receive([large]).value
        shelf.store.zip.start(shelf.store, all: true)
        await shelf.store.zip.wait()
        guard case .ready = shelf.store.zip.phase else { return XCTFail("ZIP failed") }
        _ = sample("after ZIP")
    }
}
