#if canImport(AppKit)
import AppKit
import TailmixKit

/// Draws the single menu bar icon: two strands that cross, for several
/// tailnets through one client. Its four states differ in shape: thin when
/// nothing is connected, solid when something is, with the number of
/// connections from two, and with a dot when a connection needs the user.
enum StatusGlyph {
    static let height: CGFloat = 18
    private static let glyphSize: CGFloat = 16
    private static let numberFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    private static let dotDiameter: CGFloat = 5

    static func image(_ glyph: MenuBarGlyph, appearance: NSAppearance) -> NSImage {
        var count = 0
        var lineWidth: CGFloat = 1.6
        var hasDot = false
        switch glyph {
        case .unavailable, .off: lineWidth = 1.0
        case .connected(let connected): count = connected
        case .attention(let connected):
            count = connected
            hasDot = true
            lineWidth = connected == 0 ? 1.0 : 1.6
        }
        let number = count >= 2 ? NSAttributedString(string: String(count), attributes: [.font: numberFont]) : nil
        let numberWidth = number.map { ceil($0.size().width) + 2 } ?? 0
        let dotWidth: CGFloat = hasDot ? dotDiameter / 2 + 1 : 0
        let size = NSSize(width: glyphSize + numberWidth + dotWidth, height: height)
        // The dot is amber, so the picture cannot be a template then; its
        // other colour is resolved against the menu bar's appearance.
        var ink = NSColor.black
        var amber = NSColor.black
        if hasDot {
            appearance.performAsCurrentDrawingAppearance {
                ink = NSColor.labelColor.usingColorSpace(.deviceRGB) ?? .labelColor
                amber = NSColor.systemOrange.usingColorSpace(.deviceRGB) ?? .systemOrange
            }
        }
        let image = NSImage(size: size, flipped: false) { _ in
            let origin = NSPoint(x: 0, y: (height - glyphSize) / 2)
            ink.setStroke()
            strands(at: origin, lineWidth: lineWidth).stroke()
            if let number {
                let text = NSMutableAttributedString(attributedString: number)
                text.addAttribute(.foregroundColor, value: ink, range: NSRange(location: 0, length: text.length))
                text.draw(at: NSPoint(x: glyphSize + 2, y: round((height - text.size().height) / 2)))
            }
            if hasDot {
                let dot = NSRect(x: size.width - dotDiameter, y: height - dotDiameter - 1, width: dotDiameter, height: dotDiameter)
                // A clear ring keeps the dot apart from the strands under it.
                NSGraphicsContext.current?.cgContext.setBlendMode(.clear)
                NSBezierPath(ovalIn: dot.insetBy(dx: -1.2, dy: -1.2)).fill()
                NSGraphicsContext.current?.cgContext.setBlendMode(.normal)
                amber.setFill()
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        image.isTemplate = !hasDot
        image.accessibilityDescription = description(glyph)
        return image
    }

    /// Two S-curves that cross in the middle and two short ends, in a
    /// 16-point box.
    private static func strands(at origin: NSPoint, lineWidth: CGFloat) -> NSBezierPath {
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: origin.x + x, y: origin.y + y) }
        let path = NSBezierPath()
        path.move(to: point(2, 11))
        path.curve(to: point(14, 5), controlPoint1: point(6, 11), controlPoint2: point(10, 5))
        path.move(to: point(2, 5))
        path.curve(to: point(14, 11), controlPoint1: point(6, 5), controlPoint2: point(10, 11))
        path.move(to: point(2, 8))
        path.line(to: point(4.2, 8))
        path.move(to: point(11.8, 8))
        path.line(to: point(14, 8))
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    static func description(_ glyph: MenuBarGlyph) -> String {
        switch glyph {
        case .unavailable: return "tailmix is not running"
        case .off: return "tailmix: nothing connected"
        case .connected(let count): return count == 1 ? "tailmix: connected" : "tailmix: \(count) connections on"
        case .attention(let count):
            return count == 0 ? "tailmix: a connection needs you" : "tailmix: \(count) on, a connection needs you"
        }
    }
}
#endif
