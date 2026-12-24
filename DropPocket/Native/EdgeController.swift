import AppKit

/// Only the drag pasteboard's generation and offered type are queried here.
/// AppKit delivers the file URLs to FileDropView on a deliberate drop.
@MainActor
final class EdgeController {
    private let shelf: ShelfPanel
    private let strip: NSPanel
    let target: FileDropView
    private var watcher: Task<Void, Never>?
    private var dwell: Task<Void, Never>?
    private var revealed = false
    private var previousOrigin: CGPoint?
    private var previousBadge = false
    private var committed = false
    private var edge: ShelfEdge = .off

    init(shelf: ShelfPanel) {
        self.shelf = shelf
        strip = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        strip.isOpaque = false
        strip.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14)
        strip.level = .statusBar
        strip.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        strip.hasShadow = false
        strip.hidesOnDeactivate = false
        target = FileDropView(store: shelf.store)
        strip.contentView = target
        target.entered = { [weak self] in self?.beginDwell() }
        target.exited = { [weak self] in self?.cancelDwell() }
        target.dropped = { [weak self] in
            guard let self else { return }
            if !revealed { reveal() }
            finishDrop()
        }
        shelf.target.dropped = { [weak self] in self?.finishDrop() }
    }

    func start(edge: ShelfEdge, board: NSPasteboard = NSPasteboard(name: .drag)) {
        stop()
        self.edge = edge
        guard edge != .off else { return }
        var generation = board.changeCount
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self else { return }
                let next = board.changeCount
                guard generation != next else { continue }
                generation = next
                guard board.availableType(from: [.fileURL]) != nil,
                      !shelf.store.delivering else { continue }
                await track(board, generation: next)
            }
        }
    }

    private func track(_ board: NSPasteboard, generation: Int) async {
        committed = false
        // Some input devices deliver AppKit drag events without a physical
        // button press. In that case allow one second to enter a destination.
        let deadline = ContinuousClock.now + .seconds(1)
        var mouseDrag = false
        while !committed && board.changeCount == generation {
            let pressed = NSEvent.pressedMouseButtons & 1 != 0
            if pressed { mouseDrag = true }
            if !pressed && !target.accepting && !shelf.store.receiving &&
                (mouseDrag || .now >= deadline) { break }
            if !target.accepting && !shelf.store.receiving { placeTarget() }
            do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
        }
        reset()
    }

    func stop() {
        watcher?.cancel()
        watcher = nil
        edge = .off
        reset()
    }

    func placeTarget(at point: CGPoint = NSEvent.mouseLocation) {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.frame.contains(point) }) else {
            reset()
            return
        }
        if revealed {
            let corridor = shelf.frame.union(strip.frame)
            if corridor.contains(point) && abs(point.y - shelf.frame.midY) <= shelf.frame.height / 2 + 12 {
                return
            }
            reset()
        }
        guard let band = edge.target(
            on: screen.frame, at: point, displays: screens.map(\.frame)
        ) else {
            if strip.isVisible { reset() }
            return
        }
        guard !strip.isVisible || strip.frame != band else { return }
        reset()
        strip.setFrame(band, display: true)
        strip.orderFrontRegardless()
    }

    private func beginDwell() {
        guard dwell == nil, !revealed else { return }
        strip.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.4)
        dwell = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            self?.reveal()
        }
    }

    private func reveal() {
        guard let screen = strip.screen else { return }
        previousOrigin = shelf.isVisible ? shelf.frame.origin : nil
        previousBadge = shelf.controls.collapsed
        revealed = true
        shelf.reveal(at: target.screenPoint, on: screen)
    }

    private func finishDrop() {
        committed = true
        cancelDwell()
        revealed = false
        previousOrigin = nil
        strip.orderOut(nil)
    }

    private func cancelDwell() {
        dwell?.cancel()
        dwell = nil
        strip.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14)
    }

    private func reset() {
        target.endHover()
        strip.orderOut(nil)
        if revealed {
            if let previousOrigin {
                if previousBadge { shelf.collapse() }
                shelf.setFrameOrigin(previousOrigin)
            }
            else { shelf.orderOut(nil) }
        }
        revealed = false
        previousOrigin = nil
    }
}
