import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    let store = PocketStore()
    let controls = ShelfControls()
    private(set) var preview: PreviewPanel?
    private(set) var picker: NSOpenPanel?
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

        target.registerForDraggedTypes([.fileURL, RowReorder.type])
        let view = ShelfView(
            store: store, controls: controls, reorder: target.reorder,
            addFiles: { [weak self] in self?.chooseFiles() },
            preview: { [weak self] in self?.togglePreview() },
            dismiss: { [weak self] in self?.orderOut(nil) }
        )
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

    func chooseFiles() {
        if let picker {
            picker.makeKeyAndOrderFront(nil)
            return
        }
        if preview?.isVisible == true { preview?.close() }
        let dialog = NSOpenPanel()
        picker = dialog
        dialog.canChooseFiles = true
        dialog.canChooseDirectories = true
        dialog.allowsMultipleSelection = true
        dialog.resolvesAliases = false
        dialog.prompt = "Add"
        dialog.level = .modalPanel
        NSApp.activate()
        dialog.begin { [weak self] response in
            guard let self, let picker else { return }
            if response == .OK { store.receive(picker.urls) }
            self.picker = nil
            if isVisible { makeKeyAndOrderFront(nil) }
        }
    }

    func togglePreview() {
        if let preview, preview.isVisible {
            preview.close()
            return
        }
        guard let item = store.focusedItem else { return }
        preview = PreviewPanel(item: item, near: self)
        preview?.makeKeyAndOrderFront(nil)
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        if preview?.isVisible == true { preview?.close() }
        preview = nil
    }

    override func cancelOperation(_ sender: Any?) {
        if let preview, preview.isVisible {
            preview.close()
        } else {
            orderOut(nil)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleShortcut(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && handleShortcut(event) { return }
        super.sendEvent(event)
    }

    // Only the key shelf handles these commands. No global key listener.
    private func handleShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, picker == nil else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if flags == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": store.selectAll()
            case "z": store.undo()
            case "o": chooseFiles()
            default: return false
            }
            return true
        }
        guard flags.isEmpty || flags == .shift else { return false }
        switch Int(event.keyCode) {
        case kVK_UpArrow: store.step(-1, extending: flags == .shift)
        case kVK_DownArrow: store.step(1, extending: flags == .shift)
        case kVK_Delete, kVK_ForwardDelete: store.removeSelected()
        case kVK_Space: if !event.isARepeat { togglePreview() }
        case kVK_Escape: if !event.isARepeat { cancelOperation(nil) }
        default: return false
        }
        return true
    }
}

enum ShelfPlacement {
    static let size = CGSize(width: 356, height: 348)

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
