import AppKit
import SwiftUI

@MainActor
final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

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

        let view = ShelfView { [weak self] in self?.orderOut(nil) }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        contentView = host
    }

    func show(below anchor: NSRect, on screen: NSScreen) {
        let origin = ShelfPlacement.origin(below: anchor, in: screen.visibleFrame)
        setFrameOrigin(origin)
        makeKeyAndOrderFront(nil)
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

enum ShelfPlacement {
    static let size = CGSize(width: 356, height: 204)

    static func origin(below anchor: CGRect, in visibleFrame: CGRect) -> CGPoint {
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        let x = min(anchor.midX - size.width / 2, bounds.maxX - size.width)
        let y = min(anchor.minY - 6, bounds.maxY) - size.height
        return CGPoint(x: max(x, bounds.minX), y: max(y, bounds.minY))
    }
}
