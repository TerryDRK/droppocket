import AppKit
import Observation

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
    private var lastStatus: MenuStatus?
    private(set) var timeToStatus: TimeInterval?
    private(set) var statusItem: NSStatusItem?
    // Hosted tests create their own libraries in unique temporary roots.
    private static var testing: Bool {
        NSClassFromString("XCTestCase") != nil ||
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
    let shelf = ShelfPanel(store: PocketStore(library: AppDelegate.testing ? nil : .applicationLibrary()))
    private var recoveryTimer: Task<Void, Never>?
    private lazy var edges = EdgeController(shelf: shelf)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        guard let button = item.button else { return }
        observeStatus()
        button.target = self
        button.action = #selector(toggleShelf)
        if let launch = NSRunningApplication.current.launchDate {
            timeToStatus = Date().timeIntervalSince(launch)
        }
        shelf.controls.edgeChanged = { [weak self] in
            guard let self else { return }
            edges.start(edge: shelf.controls.edge)
        }
        shelf.controls.toggle = { [weak self] in self?.toggleNearPointer() }
        if !Self.testing {
            for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
                NSWorkspace.shared.notificationCenter.addObserver(
                    self, selector: #selector(volumesChanged), name: name, object: nil
                )
            }
            recoveryTimer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(3600)) } catch { return }
                    self?.shelf.store.purgeExpired()
                }
            }
        }
        shelf.controls.configureShortcut()
        edges.start(edge: shelf.controls.edge)
    }

    private func observeStatus() {
        let status = withObservationTracking {
            MenuStatus(store: shelf.store)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeStatus() }
        }
        guard lastStatus != status, let button = statusItem?.button else { return }
        lastStatus = status
        button.image = status.image()
        button.toolTip = status.label
        button.setAccessibilityLabel(status.label)
    }

    @objc private func volumesChanged(_ notification: Notification) {
        if shelf.isVisible { Task { await shelf.store.refreshAccess() } }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.testing { return .terminateNow }
        Task {
            let store = shelf.store
            await store.zip.stop(store)
            while store.savingCopies { try? await Task.sleep(for: .milliseconds(100)) }
            await store.flush()
            if let message = store.storageError {
                let alert = NSAlert()
                alert.messageText = "Quit without saving this session?"
                alert.informativeText = message
                alert.addButton(withTitle: "Cancel")
                alert.addButton(withTitle: "Quit Anyway")
                sender.reply(toApplicationShouldTerminate: alert.runModal() == .alertSecondButtonReturn)
            } else {
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        recoveryTimer?.cancel()
        edges.stop()
        shelf.controls.stop()
    }

    private func toggleNearPointer() {
        if shelf.controls.collapsed { shelf.expand(makeKey: true); return }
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
        if shelf.controls.collapsed { shelf.expand(makeKey: true); return }
        if shelf.isVisible {
            shelf.orderOut(nil)
            return
        }
        guard let window = sender.window, let screen = window.screen else { return }
        let anchor = window.convertToScreen(sender.convert(sender.bounds, to: nil))
        shelf.show(below: anchor, on: screen)
    }
}
