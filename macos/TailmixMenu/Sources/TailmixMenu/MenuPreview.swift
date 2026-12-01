#if canImport(AppKit)
import AppKit
import TailmixKit

/// Draws the menu's own views with sample connections into a PNG, light and
/// dark side by side, for looking at a layout change without a daemon:
///   TAILMIX_MENU_PREVIEW=/tmp/menu.png tailmix.app/Contents/MacOS/TailmixMenu
@MainActor
enum MenuPreview {
    static func render(to path: String) -> Bool {
        let width: CGFloat = 320
        let columns = [NSAppearance.Name.aqua, .darkAqua].map { column(width: width, appearance: $0) }
        let height = columns.map(\.frame.height).max() ?? 0
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: width * 2 + 12, height: height))
        for (index, view) in columns.enumerated() {
            view.setFrameOrigin(NSPoint(x: CGFloat(index) * (width + 12), y: height - view.frame.height))
            canvas.addSubview(view)
        }
        let window = NSWindow(contentRect: canvas.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = canvas
        canvas.layoutSubtreeIfNeeded()
        guard let bitmap = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) else { return false }
        canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path))) != nil
    }

    private static func column(width: CGFloat, appearance: NSAppearance.Name) -> NSView {
        let avatars = AvatarStore()
        let small = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)
        func status(_ text: String, _ color: NSColor = .secondaryLabelColor) -> NSView {
            MenuTextView(NSAttributedString(string: text, attributes: [.font: small, .foregroundColor: color]),
                         leadingInset: ConnectionRowView.textInset)
        }
        func row(_ name: String, _ detail: String?, _ indicator: ConnectionIndicator, isOn: Bool) -> NSView {
            ConnectionRowView(name: name, detail: detail,
                              picture: avatars.image(name: name, pictureURL: "", indicator: indicator),
                              isOn: isOn, isEnabled: true, toolTip: nil, onToggle: {})
        }
        func separator() -> NSView {
            let box = NSBox(frame: NSRect(x: 0, y: 0, width: width, height: 11))
            box.boxType = .separator
            return box
        }
        let views: [NSView] = [
            MenuHeaderView(title: "tailmix", status: "2 of 4 connected", isOn: true, onToggle: {}),
            separator(),
            row("work", "ada@example.com · vpn.example.com", .connected, isOn: true),
            status("Connected · 8 devices"),
            row("home", "ada@example.net · Tailscale", .connected, isOn: true),
            status("Connected · 3 devices · away, routes on"),
            row("lab", "ada@example.org · hs.example.org", .attention, isOn: true),
            status("Needs login — Log in…", .systemOrange),
            row("customer", "ada@example.com · vpn.example.io", .off, isOn: false),
            row("new", nil, .off, isOn: false),
            separator(),
        ]
        let height = views.reduce(0) { $0 + $1.frame.height } + 8
        let column = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        column.appearance = NSAppearance(named: appearance)
        column.wantsLayer = true
        let background = NSBox(frame: column.bounds)
        background.boxType = .custom
        background.borderWidth = 0
        background.fillColor = .windowBackgroundColor
        column.addSubview(background)
        var y = height - 4
        for view in views {
            y -= view.frame.height
            view.frame = NSRect(x: 0, y: y, width: width, height: view.frame.height)
            column.addSubview(view)
        }
        return column
    }
}
#endif
