import AppKit
import SwiftUI

@MainActor
enum FileDrag {
    static func accepts(_ info: NSDraggingInfo) -> Bool {
        accepts(info.draggingPasteboard, external: info.draggingSource == nil,
                operations: info.draggingSourceOperationMask)
    }

    static func accepts(_ board: NSPasteboard, external: Bool, operations: NSDragOperation) -> Bool {
        external && operations.contains(.copy) && board.availableType(from: [.fileURL]) != nil
    }

    static func read(_ board: NSPasteboard, into store: PocketStore) -> Bool {
        let urls = board.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        let count = board.pasteboardItems?.count ?? 0
        store.receive(urls, rejected: max(count - urls.count, urls.isEmpty ? 1 : 0))
        return !urls.isEmpty
    }

    static func operation(for context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    static func writers(for items: [PocketItem]) -> [NSURL] {
        items.map { $0.url as NSURL }
    }

    static func copy(_ store: PocketStore, to board: NSPasteboard = .general) {
        let batch = store.delivery()
        guard store.ready(batch) else { return }
        board.clearContents()
        if board.writeObjects(writers(for: batch)) {
            store.showNotice(batch.count == 1 ? "Copied 1 item. Paste in Finder." :
                                "Copied \(batch.count) items. Paste in Finder.")
        } else {
            store.showNotice("Could not copy. Try Save a Copy instead.")
        }
    }

    static func paste(_ store: PocketStore, from board: NSPasteboard = .general) {
        guard board.availableType(from: [.fileURL]) != nil else {
            store.showNotice("Copy files or folders in Finder before pasting.")
            return
        }
        _ = read(board, into: store)
    }
}

final class FileDropView: NSView {
    let store: PocketStore
    let reorder = RowReorder()
    var entered: (() -> Void)?
    var exited: (() -> Void)?
    var dropped: (() -> Void)?
    private(set) var accepting = false
    private(set) var screenPoint = CGPoint.zero

    init(store: PocketStore) {
        self.store = store
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        screenPoint = window?.convertPoint(toScreen: sender.draggingLocation) ?? NSEvent.mouseLocation
        if reorder.owns(sender) {
            return reorder.update(at: sender.draggingLocation, count: store.items.count)
        }
        let next = FileDrag.accepts(sender)
        if next != accepting {
            accepting = next
            if next { entered?() } else { exited?() }
        }
        return next ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        endHover()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        endHover()
    }

    func endHover() {
        reorder.slot = nil
        guard accepting else { return }
        accepting = false
        exited?()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { endHover() }
        if reorder.owns(sender) {
            guard let id = reorder.id, let slot = reorder.slot else { return false }
            store.move(id, before: slot)
            return true
        }
        guard FileDrag.accepts(sender) else { return false }
        let accepted = FileDrag.read(sender.draggingPasteboard, into: store)
        if accepted {
            (window as? ShelfPanel)?.expand()
            dropped?()
        }
        return accepted
    }
}

// AppKit owns the drag so every row contributes a distinct public.file-url.
struct DragHandle: NSViewRepresentable {
    let store: PocketStore
    var row: UUID? = nil

    func makeNSView(context: Context) -> Source {
        Source()
    }

    func updateNSView(_ view: Source, context: Context) {
        view.store = store
        view.row = row
    }

    final class Source: NSView, NSDraggingSource {
        weak var store: PocketStore?
        var row: UUID?
        private var active: [PocketItem] = []
        private weak var shelf: ShelfPanel?
        private var down: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.makeKey()
            down = event.locationInWindow
        }

        // Wait for the click to finish. Starting a drag on a selected row
        // must preserve the full selection until AppKit takes the snapshot.
        override func mouseUp(with event: NSEvent) {
            defer { down = nil }
            guard down != nil, let row, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            store?.select(row, extending: event.modifierFlags.contains(.shift),
                         toggling: event.modifierFlags.contains(.command))
            if event.clickCount == 2 { (window as? ShelfPanel)?.togglePreview() }
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDragged(with event: NSEvent) {
            let point = event.locationInWindow
            guard let down, hypot(point.x - down.x, point.y - down.y) >= 3, let store else { return }
            self.down = nil
            active = store.delivery(from: row)
            guard store.ready(active) else {
                active.removeAll()
                return
            }
            let origin = convert(point, from: nil)
            let frame = NSRect(x: origin.x - 16, y: origin.y - 16, width: 32, height: 32)
            let draggingItems = FileDrag.writers(for: active).map { writer in
                let drag = NSDraggingItem(pasteboardWriter: writer)
                drag.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: (writer as URL).path))
                return drag
            }
            store.delivering = true
            shelf = window as? ShelfPanel
            let session = beginDraggingSession(with: draggingItems, event: event, source: self)
            session.draggingFormation = .pile
        }

        func draggingSession(
            _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation {
            FileDrag.operation(for: context)
        }

        func draggingSession(
            _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
        ) {
            store?.delivering = false
            active.removeAll()
            shelf?.deliveryEnded(operation)
            shelf = nil
        }
    }
}
