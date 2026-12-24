import AppKit
import Carbon.HIToolbox
import Observation

enum ShelfEdge: String, CaseIterable {
    case right = "Right"
    case left = "Left"
    case off = "Off"

    func target(on screen: CGRect, at point: CGPoint, displays: [CGRect]) -> CGRect? {
        guard self != .off, screen.contains(point) else { return nil }
        let x = self == .right ? screen.maxX : screen.minX
        // Never put a target on a seam with another display.
        let beyond = CGPoint(x: x + (self == .right ? 1 : -1), y: point.y)
        guard !displays.contains(where: { $0.contains(beyond) }) else { return nil }
        let band = CGRect(x: self == .right ? x - 16 : x, y: screen.minY + 28,
                          width: 16, height: screen.height - 56)
        return band
    }
}

@MainActor
@Observable
final class ShelfControls {
    private let defaults: UserDefaults
    var showingSettings = false
    var collapsed = false
    var pinned: Bool {
        didSet { defaults.set(pinned, forKey: "pinOpen") }
    }
    var zipChoice: ZIPChoice {
        didSet { defaults.set(zipChoice.rawValue, forKey: "zipChoice") }
    }
    var edge: ShelfEdge {
        didSet {
            defaults.set(edge.rawValue, forKey: "edge")
            edgeChanged?()
        }
    }

    var shortcutEnabled: Bool {
        didSet {
            defaults.set(shortcutEnabled, forKey: "shortcutEnabled")
            configureShortcut()
        }
    }
    private(set) var shortcutUnavailable = false
    @ObservationIgnored var edgeChanged: (() -> Void)?
    @ObservationIgnored var toggle: (() -> Void)?
    @ObservationIgnored private var hotKey: EventHotKeyRef?
    @ObservationIgnored private var handler: EventHandlerRef?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        edge = ShelfEdge(rawValue: defaults.string(forKey: "edge") ?? "") ?? .right
        shortcutEnabled = defaults.bool(forKey: "shortcutEnabled")
        pinned = defaults.bool(forKey: "pinOpen")
        zipChoice = ZIPChoice(rawValue: defaults.string(forKey: "zipChoice") ?? "") ?? .ask
    }

    func configureShortcut() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        shortcutUnavailable = false
        guard shortcutEnabled else { return }

        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                               EventParamType(typeEventHotKeyID), nil,
                                               MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard status == noErr, id.signature == 0x44504B54, id.id == 1 else {
                    return OSStatus(eventNotHandledErr)
                }
                MainActor.assumeIsolated {
                    Unmanaged<ShelfControls>.fromOpaque(context).takeUnretainedValue().toggle?()
                }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }

        let id = EventHotKeyID(signature: 0x44504B54, id: 1)
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        shortcutUnavailable = handler == nil || RegisterEventHotKey(
            UInt32(kVK_ANSI_P), modifiers, id, GetApplicationEventTarget(), 0, &hotKey
        ) != noErr
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}
