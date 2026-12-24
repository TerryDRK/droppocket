import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    let store: PocketStore
    let controls: ShelfControls
    private(set) var preview: PreviewPanel?
    private(set) var picker: NSOpenPanel?
    private(set) lazy var target = FileDropView(store: store)

    init(store: PocketStore = PocketStore(), controls: ShelfControls = ShelfControls()) {
        self.store = store
        self.controls = controls
        store.zip.preferredChoice = { [weak controls] in controls?.zipChoice ?? .ask }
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
            choose: { [weak self] purpose in self?.chooseFiles(purpose) },
            preview: { [weak self] in self?.togglePreview() },
            restore: { [weak self] in self?.expand(makeKey: true) },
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
        expand()
        setFrameOrigin(ShelfPlacement.origin(below: anchor, in: screen.visibleFrame))
        makeKeyAndOrderFront(nil)
    }

    func reveal(at point: CGPoint, on screen: NSScreen) {
        expand()
        setFrameOrigin(ShelfPlacement.near(point, in: screen.visibleFrame))
        orderFrontRegardless()
    }

    func deliveryEnded(_ operation: NSDragOperation) {
        guard operation == .copy, isVisible, !controls.pinned, !controls.showingSettings,
              !store.showingRemoved, !store.zip.active, !store.zip.presentsSheet,
              !store.importing, !store.savingCopies, store.storageError == nil,
              !store.items.isEmpty, picker == nil else { return }
        collapse()
    }

    // Keep the same panel, drop target, top edge and horizontal center.
    func collapse() {
        guard !controls.collapsed else { return }
        preview?.close()
        preview = nil
        controls.collapsed = true
        let size = ShelfPlacement.badgeSize
        setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                        width: size.width, height: size.height), display: true)
    }

    func expand(makeKey: Bool = false) {
        guard controls.collapsed else { return }
        controls.collapsed = false
        let size = ShelfPlacement.size
        let anchor = CGRect(x: frame.midX, y: frame.maxY + 6, width: 0, height: 0)
        let origin = screen.map { ShelfPlacement.origin(below: anchor, in: $0.visibleFrame) }
            ?? CGPoint(x: frame.midX - size.width / 2, y: frame.maxY - size.height)
        setFrame(CGRect(origin: origin, size: size), display: true)
        if makeKey { makeKeyAndOrderFront(nil) }
        store.purgeExpired()
        Task { await store.refreshAccess() }
    }

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        let opening = !isVisible && place != .out
        super.order(place, relativeTo: otherWin)
        if opening {
            store.purgeExpired()
            Task { await store.refreshAccess() }
        }
    }

    enum Choice {
        case add, local, locate(PocketItem), export([PocketItem], clearAfterSaving: Bool)
    }

    func chooseFiles(_ purpose: Choice = .add) {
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
        switch purpose {
        case .add:
            dialog.prompt = "Add"
        case .local:
            dialog.prompt = "Add Copies"
            dialog.message = "Copy into DropPocket storage. Originals stay in Finder."
        case .locate(let item):
            dialog.prompt = "Locate"
            dialog.message = "Choose the original or a replacement for “\(item.name)”."
            dialog.allowsMultipleSelection = false
            dialog.canChooseDirectories = item.file.isDirectory
            dialog.canChooseFiles = !item.file.isDirectory
        case .export(let batch, _):
            dialog.prompt = "Save Here"
            let copies = batch.count == 1 ? "an independent copy" : "\(batch.count) independent copies"
            dialog.message = "Choose a folder for \(copies). Existing files will be kept."
            dialog.canChooseFiles = false
            dialog.allowsMultipleSelection = false
            dialog.canCreateDirectories = true
        }
        dialog.level = .modalPanel
        NSApp.activate()
        dialog.begin { [weak self] response in
            guard let self, let picker else { return }
            self.picker = nil
            if response == .OK, let url = picker.urls.first {
                switch purpose {
                case .add: store.receive(picker.urls)
                case .local: store.receive(picker.urls, asCopies: true)
                case .locate(let item): Task { await store.locate(item.id, at: url) }
                case .export(let batch, let clear):
                    Task {
                        if await store.saveCopies(batch, to: url), clear {
                            store.removeExported(batch)
                        }
                    }
                }
            }
            if isVisible { makeKeyAndOrderFront(nil) }
        }
    }

    func togglePreview() {
        if let preview, preview.isVisible {
            preview.close()
            return
        }
        guard let item = store.focusedItem, store.ready([item]) else { return }
        preview = PreviewPanel(item: item, near: self)
        preview?.makeKeyAndOrderFront(nil)
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        controls.showingSettings = false
        expand()
        if preview?.isVisible == true { preview?.close() }
        preview = nil
    }

    override func cancelOperation(_ sender: Any?) {
        if let preview, preview.isVisible {
            preview.close()
        } else if controls.showingSettings {
            controls.showingSettings = false
        } else if store.zip.presentsSheet || store.zip.active {
            store.zip.dismiss(store)
        } else if store.showingRemoved {
            store.showingRemoved = false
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
        guard event.type == .keyDown, picker == nil, attachedSheet == nil else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        let key = Int(event.keyCode)
        if key == kVK_Escape {
            if !event.isARepeat { cancelOperation(nil) }
            return true
        }
        if firstResponder is NSTextView { return false }
        if controls.collapsed {
            if key == kVK_Return || key == kVK_Space { expand(makeKey: true); return true }
            return false
        }
        if store.zip.presentsSheet {
            guard key == kVK_Return, !event.isARepeat, flags.isEmpty || flags == .command else { return false }
            switch store.zip.phase {
            case .ready: store.zip.keep(store, only: flags == .command)
            case .review: store.zip.confirm(store)
            case .failed: store.zip.retry(store)
            case .contents, .options: store.zip.dismiss(store)
            default: return false
            }
            return true
        }
        if store.showingRemoved { return false }
        if flags == .command && key == kVK_ANSI_Comma && !store.zip.active {
            controls.showingSettings.toggle()
            return true
        }
        if controls.showingSettings { return false }
        if flags == .option {
            switch key {
            case kVK_UpArrow, kVK_DownArrow:
                store.step(key == kVK_UpArrow ? -1 : 1, extending: false, preservingSelection: true)
            case kVK_Space:
                if let id = store.highlightedID, !event.isARepeat { store.select(id, toggling: true) }
            default: return false
            }
            return true
        }
        if flags == [.command, .shift] {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": store.clearSelection()
            case "j": store.zip.start(store, all: true)
            case "o": if !store.readFailed && !store.loading { chooseFiles(.local) }
            default: return false
            }
            return true
        }
        if flags == .command {
            if key == kVK_UpArrow || key == kVK_DownArrow {
                if let id = store.highlightedID { store.nudge(id, by: key == kVK_UpArrow ? -1 : 1) }
                return true
            }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": store.selectAll()
            case "p": controls.pinned.toggle()
            case "c": FileDrag.copy(store)
            case "v": FileDrag.paste(store)
            case "z": store.undo()
            case "o": chooseFiles()
            case "j": store.zip.start(store)
            case "s":
                let batch = store.delivery()
                if store.ready(batch) { chooseFiles(.export(batch, clearAfterSaving: false)) }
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
        default: return false
        }
        return true
    }
}

enum ShelfPlacement {
    static let size = CGSize(width: 356, height: 348)
    static let badgeSize = CGSize(width: 82, height: 38)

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
