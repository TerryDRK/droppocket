import AppKit
import Carbon.HIToolbox
import Quartz

// A dedicated Quick Look view keeps preview keys local to this accessory app.
@MainActor
final class PreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    private weak var shelf: ShelfPanel?

    init?(item: PocketItem, near shelf: ShelfPanel) {
        let bounds = (shelf.screen?.visibleFrame ?? shelf.frame).insetBy(dx: 20, dy: 24)
        let width = min(680, bounds.width)
        let height = min(520, bounds.height)
        let x = shelf.frame.midX > bounds.midX ? shelf.frame.minX - width - 12 : shelf.frame.maxX + 12
        let rect = NSRect(x: min(max(x, bounds.minX), bounds.maxX - width),
                          y: min(max(shelf.frame.midY - height / 2, bounds.minY), bounds.maxY - height),
                          width: width, height: height)
        guard let view = QLPreviewView(frame: NSRect(origin: .zero, size: rect.size), style: .normal)
        else { return nil }
        super.init(contentRect: rect, styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        self.shelf = shelf
        title = item.name
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        contentView = view
        view.shouldCloseWithWindow = true
        view.previewItem = item.url as NSURL
    }

    override func close() {
        let returnFocus = isKeyWindow && shelf?.isVisible == true
        super.close()
        if returnFocus { shelf?.makeKey() }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && [kVK_Space, kVK_Escape].contains(Int(event.keyCode)) {
            if !event.isARepeat { close() }
            return
        }
        super.sendEvent(event)
    }
}
