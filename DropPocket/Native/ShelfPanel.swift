import AppKit
import SwiftUI

@MainActor
final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    let store = PocketStore()
    let controls = ShelfControls()
    private(set) lazy var target = FileDropView(store: store)

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: ShelfPlacement.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        title = "DropPocket"
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none

        let view = ShelfView(store: store, controls: controls) { [weak self] in self?.orderOut(nil) }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        contentView = target
        host.frame = target.bounds
        host.autoresizingMask = [.width, .height]
        target.addSubview(host)
        target.entered = { [weak self] in self?.store.receiving = true }
        target.exited = { [weak self] in self?.store.receiving = false }
    }

    func show(below anchor: NSRect, on screen: NSScreen) {
        setFrameOrigin(ShelfPlacement.origin(below: anchor, in: screen.visibleFrame))
        makeKeyAndOrderFront(nil)
    }

    func reveal(at point: CGPoint, on screen: NSScreen) {
        setFrameOrigin(ShelfPlacement.near(point, in: screen.visibleFrame))
        orderFrontRegardless()
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

enum ShelfPlacement {
    static let size = CGSize(width: 356, height: 292)

    static func origin(below anchor: CGRect, in visibleFrame: CGRect) -> CGPoint {
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        let x = min(anchor.midX - size.width / 2, bounds.maxX - size.width)
        let y = min(anchor.minY - 6, bounds.maxY) - size.height
        return CGPoint(x: max(x, bounds.minX), y: max(y, bounds.minY))
    }

    static func near(_ point: CGPoint, in frame: CGRect) -> CGPoint {
        let anchor = CGPoint(x: point.x, y: point.y + size.height / 2 + 6)
        return origin(below: CGRect(origin: anchor, size: .zero), in: frame)
    }
}
