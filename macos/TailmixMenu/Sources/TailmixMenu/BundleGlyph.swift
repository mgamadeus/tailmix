#if canImport(AppKit)
import AppKit

/// The tailmix menu bar glyph "Bündel" (bundle): three lines that run into one node, for several tailnets through
/// one client. The same geometry as the app icon in Resources/AppIcon.icon.
///
/// Coordinates are AppKit points (y up) in a 16-point box whose lower left corner is `origin`. Set the colour
/// before the call (`ink.set()`): the glyph strokes and fills with the current colour.
enum BundleGlyph {
    /// Not connected: 1 pt lines that stop short of a hollow node. Connected: 2 pt lines that run into a solid
    /// node. The thin drawing sits half a point higher, so both fill whole pixel rows at @1x when the box
    /// starts on a whole point.
    static func draw(at origin: NSPoint, connected: Bool) {
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: origin.x + x, y: origin.y + y) }
        let lines = NSBezierPath()
        lines.lineCapStyle = .round
        lines.lineJoinStyle = .round
        if connected {
            lines.lineWidth = 2
            lines.move(to: point(2, 13))
            lines.curve(to: point(10.6, 8), controlPoint1: point(7.25, 13), controlPoint2: point(6.13, 8))
            lines.move(to: point(2, 3))
            lines.curve(to: point(10.6, 8), controlPoint1: point(7.25, 3), controlPoint2: point(6.13, 8))
            lines.move(to: point(2, 8))
            lines.line(to: point(12.2, 8))
            lines.stroke()
            NSBezierPath(ovalIn: NSRect(x: origin.x + 9.6, y: origin.y + 5.4, width: 5.2, height: 5.2)).fill()
        } else {
            lines.lineWidth = 1
            lines.move(to: point(2, 13.5))
            lines.curve(to: point(8.5, 8.5), controlPoint1: point(5.96, 13.5), controlPoint2: point(5.12, 8.5))
            lines.move(to: point(2, 3.5))
            lines.curve(to: point(8.5, 8.5), controlPoint1: point(5.96, 3.5), controlPoint2: point(5.12, 8.5))
            lines.move(to: point(2, 8.5))
            lines.line(to: point(8.5, 8.5))
            lines.stroke()
            let node = NSBezierPath(ovalIn: NSRect(x: origin.x + 10.5, y: origin.y + 6.5, width: 4, height: 4))
            node.lineWidth = 1
            node.stroke()
        }
    }
}
#endif
