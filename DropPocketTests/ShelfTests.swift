import AppKit
import XCTest
@testable import DropPocket

final class ShelfTests: XCTestCase {
    func testCenteredUnderMenuBarWithVisibleFrameInset() {
        let screen = CGRect(x: 0, y: 80, width: 1440, height: 800)
        let button = CGRect(x: 900, y: 880, width: 24, height: 24)
        let origin = ShelfPlacement.origin(below: button, in: screen)
        let panel = CGRect(origin: origin, size: ShelfPlacement.size)
        XCTAssertEqual(panel.midX, button.midX)
        XCTAssertEqual(panel.maxY, screen.maxY - 8)
    }

    func testBothEdgesOnDisplayLeftOfMainScreen() {
        let screen = CGRect(x: -1600, y: -250, width: 1600, height: 900)
        for x in [screen.minX, screen.maxX - 24] {
            let button = CGRect(x: x, y: screen.maxY, width: 24, height: 24)
            let origin = ShelfPlacement.origin(below: button, in: screen)
            let panel = CGRect(origin: origin, size: ShelfPlacement.size)
            XCTAssertTrue(screen.insetBy(dx: 8, dy: 8).contains(panel))
        }
    }

    @MainActor
    func testMenuBarButtonTogglesOneFloatingPanel() throws {
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let button = try XCTUnwrap(delegate.statusItem?.button)
        let panel = delegate.shelf
        defer { panel.orderOut(nil) }
        XCTAssertEqual(NSApp.activationPolicy(), .accessory)
        XCTAssertTrue(button.image?.isTemplate == true)
        XCTAssertEqual(button.image?.size, NSSize(width: 18, height: 18))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertEqual(panel.level, .floating)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.isVisible)
        button.performClick(nil)
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.frame.width, 356)
        let content = try XCTUnwrap(panel.contentView)
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(content.bounds.size, ShelfPlacement.size)
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        let screenshot = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: screenshot, uniformTypeIdentifier: "public.png")
        attachment.name = "Empty pocket"
        attachment.lifetime = .keepAlways
        add(attachment)
        button.performClick(nil)
        XCTAssertFalse(panel.isVisible)
        button.performClick(nil)
        XCTAssertTrue(panel.isVisible)
        panel.cancelOperation(nil)
        XCTAssertFalse(panel.isVisible)
    }
}
