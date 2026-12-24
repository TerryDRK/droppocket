import AppKit

// The status item never gets a file URL, display name or thumbnail.
struct MenuStatus: Equatable {
    let count: Int
    let percent: Int?

    @MainActor
    init(store: PocketStore) {
        count = store.items.count
        switch store.zip.phase {
        case .inspecting: percent = 0
        case .working(let progress):
            let fraction = Double(progress.done) / Double(max(1, progress.total))
            percent = (progress.verifying ? 50 : 0) + Int(fraction * 50)
        case .publishing: percent = 100
        default: percent = nil
        }
    }

    var label: String {
        let items = count == 1 ? "1 item" : "\(count) items"
        if let percent { return "DropPocket, \(items), ZIP \(percent)%" }
        return "DropPocket, \(items)"
    }

    @MainActor
    func image() -> NSImage {
        let mark = NSImage(resource: .dropPocketMark)
        if count > 0 && percent == nil { return mark }
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            if let percent {
                mark.draw(in: rect.insetBy(dx: 4, dy: 4))
                let track = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                track.lineWidth = 1.5
                NSColor.black.withAlphaComponent(0.25).setStroke()
                track.stroke()
                let arc = NSBezierPath()
                arc.appendArc(withCenter: CGPoint(x: 9, y: 9), radius: 8, startAngle: -90,
                              endAngle: -90 + 3.6 * CGFloat(max(1, percent)))
                arc.lineWidth = 1.5
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            } else {
                mark.draw(in: rect)
                let inset = NSBezierPath()
                inset.move(to: CGPoint(x: 2.3, y: 7.3))
                inset.curve(to: CGPoint(x: 15.7, y: 7.3), controlPoint1: CGPoint(x: 7.1, y: 9.8),
                            controlPoint2: CGPoint(x: 10.9, y: 9.8))
                inset.line(to: CGPoint(x: 15.7, y: 11))
                inset.curve(to: CGPoint(x: 13.6, y: 13.8), controlPoint1: CGPoint(x: 15.7, y: 12.4),
                            controlPoint2: CGPoint(x: 15, y: 13.2))
                inset.line(to: CGPoint(x: 10, y: 15.4))
                inset.curve(to: CGPoint(x: 8, y: 15.4), controlPoint1: CGPoint(x: 9.3, y: 15.7),
                            controlPoint2: CGPoint(x: 8.7, y: 15.7))
                inset.line(to: CGPoint(x: 4.4, y: 13.8))
                inset.curve(to: CGPoint(x: 2.3, y: 11), controlPoint1: CGPoint(x: 3, y: 13.2),
                            controlPoint2: CGPoint(x: 2.3, y: 12.4))
                inset.close()
                inset.addClip()
                rect.fill(using: .clear)
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
