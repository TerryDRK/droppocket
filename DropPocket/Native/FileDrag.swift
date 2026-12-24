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
}

final class FileDropView: NSView {
    let store: PocketStore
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
        guard accepting else { return }
        accepting = false
        exited?()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { endHover() }
        guard FileDrag.accepts(sender) else { return false }
        let accepted = FileDrag.read(sender.draggingPasteboard, into: store)
        if accepted { dropped?() }
        return accepted
    }
}

// AppKit owns the drag so every row contributes a distinct public.file-url.
struct DragHandle: NSViewRepresentable {
    let store: PocketStore
    let items: [PocketItem]

    func makeNSView(context: Context) -> Source {
        Source()
    }

    func updateNSView(_ view: Source, context: Context) {
        view.store = store
        view.items = items
    }

    final class Source: NSView, NSDraggingSource {
        weak var store: PocketStore?
        var items: [PocketItem] = []
        private var active: [PocketItem] = []
        private var down: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { down = event.locationInWindow }
        override func mouseUp(with event: NSEvent) { down = nil }
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDragged(with event: NSEvent) {
            let point = event.locationInWindow
            guard let down, hypot(point.x - down.x, point.y - down.y) >= 3, !items.isEmpty else { return }
            self.down = nil
            active = items
            let origin = convert(point, from: nil)
            let frame = NSRect(x: origin.x - 16, y: origin.y - 16, width: 32, height: 32)
            let draggingItems = FileDrag.writers(for: active).map { writer in
                let drag = NSDraggingItem(pasteboardWriter: writer)
                drag.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: (writer as URL).path))
                return drag
            }
            store?.delivering = true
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
        }
    }
}
