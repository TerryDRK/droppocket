import AppKit
import SwiftUI

// Keep a local drag source alive even if SwiftUI recycles the original row
// while scrolling. This session never puts file URLs on the pasteboard.
@MainActor
@Observable
final class RowReorder: NSObject, NSDraggingSource {
    static let type = NSPasteboard.PasteboardType("com.terrydrk.DropPocket.row")
    static let pitch: CGFloat = 44
    @ObservationIgnored weak var surface: NSView?
    private(set) var id: UUID?
    var slot: Int?

    func prepare(id: UUID) -> NSPasteboardItem {
        self.id = id
        let writer = NSPasteboardItem()
        writer.setString(id.uuidString, forType: Self.type)
        return writer
    }

    func begin(id: UUID, in grip: NSView, event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: prepare(id: id))
        let image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: nil)
        item.setDraggingFrame(grip.bounds, contents: image)
        grip.beginDraggingSession(with: [item], event: event, source: self)
    }

    func owns(_ info: NSDraggingInfo) -> Bool {
        id != nil && info.draggingSource as? RowReorder === self
    }

    static func insertionSlot(at y: CGFloat, count: Int) -> Int {
        min(count, max(0, Int((y / pitch).rounded())))
    }

    func update(at location: NSPoint, count: Int) -> NSDragOperation {
        guard let surface, let scroll = surface.enclosingScrollView else {
            slot = nil
            return []
        }
        let clip = scroll.contentView
        let point = clip.convert(location, from: nil)
        guard clip.bounds.contains(point) else {
            slot = nil
            return []
        }
        // AppKit sends periodic updates while the pointer stays at the edge.
        let bounds = clip.bounds
        let step: CGFloat = point.y < bounds.minY + 16 ? -10 : (point.y > bounds.maxY - 16 ? 10 : 0)
        if step != 0 {
            let next = clip.constrainBoundsRect(bounds.offsetBy(dx: 0, dy: step))
            clip.scroll(to: next.origin)
            scroll.reflectScrolledClipView(clip)
        }
        let y = surface.convert(location, from: nil).y
        slot = Self.insertionSlot(at: y, count: count)
        return .move
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func draggingSession(
        _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        id = nil
        slot = nil
    }
}

struct RowSurface: NSViewRepresentable {
    let reorder: RowReorder

    final class Surface: NSView {
        override var isFlipped: Bool { true }
    }

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        reorder.surface = view
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {}
}

struct ReorderGrip: NSViewRepresentable {
    let id: UUID
    let reorder: RowReorder

    final class Grip: NSView {
        var id: UUID?
        weak var reorder: RowReorder?
        private var down: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { down = event.locationInWindow }
        override func mouseUp(with event: NSEvent) { down = nil }
        override func mouseDragged(with event: NSEvent) {
            let point = event.locationInWindow
            guard let down, let id, hypot(point.x - down.x, point.y - down.y) >= 3 else { return }
            self.down = nil
            reorder?.begin(id: id, in: self, event: event)
        }
    }

    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) {
        view.id = id
        view.reorder = reorder
    }
}
