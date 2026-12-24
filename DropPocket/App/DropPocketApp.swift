import AppKit

@main
enum DropPocketApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var statusItem: NSStatusItem?
    let shelf = ShelfPanel()
    private lazy var edges = EdgeController(shelf: shelf)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        guard let button = item.button else { return }
        button.image = NSImage(resource: .dropPocketMark)
        button.toolTip = "DropPocket"
        button.setAccessibilityLabel("DropPocket")
        button.target = self
        button.action = #selector(toggleShelf)
        shelf.controls.edgeChanged = { [weak self] in
            guard let self else { return }
            edges.start(edge: shelf.controls.edge)
        }
        shelf.controls.toggle = { [weak self] in self?.toggleNearPointer() }
        shelf.controls.configureShortcut()
        edges.start(edge: shelf.controls.edge)
    }

    func applicationWillTerminate(_ notification: Notification) {
        edges.stop()
        shelf.controls.stop()
    }

    private func toggleNearPointer() {
        if shelf.isVisible {
            shelf.orderOut(nil)
            return
        }
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
        shelf.setFrameOrigin(ShelfPlacement.near(point, in: screen.visibleFrame))
        shelf.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleShelf(_ sender: NSStatusBarButton) {
        if shelf.isVisible {
            shelf.orderOut(nil)
            return
        }
        guard let window = sender.window, let screen = window.screen else { return }
        let anchor = window.convertToScreen(sender.convert(sender.bounds, to: nil))
        shelf.show(below: anchor, on: screen)
    }
}
