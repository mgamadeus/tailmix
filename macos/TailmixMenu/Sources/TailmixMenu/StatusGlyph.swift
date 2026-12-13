#if canImport(AppKit)
import AppKit
import TailmixKit

/// Draws the single menu bar icon: three lines that run into one node, for
/// several tailnets through one client (`BundleGlyph`). Its four states differ
/// in shape: thin lines short of a hollow ring when nothing is connected,
/// solid lines into a solid node when something is, with the number of
/// connections from two, and with a dot when a connection needs the user.
enum StatusGlyph {
    static let height: CGFloat = 18
    private static let glyphSize: CGFloat = 16
    private static let numberFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    private static let dotDiameter: CGFloat = 5

    static func image(_ glyph: MenuBarGlyph, appearance: NSAppearance) -> NSImage {
        var count = 0
        var hasDot = false
        switch glyph {
        case .unavailable, .off: break
        case .connected(let connected): count = connected
        case .attention(let connected):
            count = connected
            hasDot = true
        }
        let connected = count > 0
        let number = count >= 2 ? NSAttributedString(string: String(count), attributes: [.font: numberFont]) : nil
        let numberWidth = number.map { ceil($0.size().width) + 2 } ?? 0
        // Beside a number the dot moves further out, so its clear ring stays off the digit.
        let dotWidth: CGFloat = hasDot ? (number == nil ? 4 : 6) : 0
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
            // labelColor is translucent: drawn opaque in one layer, the node
            // and the line under it do not show darker where they overlap.
            let context = NSGraphicsContext.current?.cgContext
            context?.setAlpha(ink.alphaComponent)
            context?.beginTransparencyLayer(auxiliaryInfo: nil)
            ink.withAlphaComponent(1).set()
            BundleGlyph.draw(at: origin, connected: connected)
            context?.endTransparencyLayer()
            context?.setAlpha(1)
            if let number {
                let text = NSMutableAttributedString(attributedString: number)
                text.addAttribute(.foregroundColor, value: ink, range: NSRange(location: 0, length: text.length))
                text.draw(at: NSPoint(x: glyphSize + 2, y: round((height - text.size().height) / 2)))
            }
            if hasDot {
                let dot = NSRect(x: size.width - dotDiameter, y: height - dotDiameter - 1, width: dotDiameter, height: dotDiameter)
                // A clear ring keeps the dot apart from the lines under it.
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
