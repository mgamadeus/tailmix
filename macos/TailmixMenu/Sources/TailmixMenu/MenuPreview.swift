#if canImport(AppKit)
import AppKit
import TailmixKit

/// Draws the app's own views with sample connections into PNG files, for
/// looking at a layout change without a daemon:
///   TAILMIX_MENU_PREVIEW=/tmp/preview tailmix.app/Contents/MacOS/TailmixMenu
/// writes /tmp/preview-menu.png (the menu's states, light and dark),
/// -windows.png (the three windows) and -icon.png (the menu bar icon).
@MainActor
enum MenuPreview {
    static func render(to path: String) -> Bool {
        let base = path.hasSuffix(".png") ? String(path.dropLast(4)) : path
        let menus = [NSAppearance.Name.aqua, .darkAqua].flatMap { appearance in
            [everyDay, signingIn, blocked, empty].map { column($0(), appearance: appearance) }
        }
        let add = AddConnectionWindowController(handlers: .init(existingNames: { [] }, add: { _, _ in }, openSignIn: { _ in }, discard: { _ in }))
        let setUp = SetUpWindowController(handlers: .init(installService: {}, disconnectOtherClient: {}, addConnection: {}, closed: {}))
        let settings = SettingsWindowController(handlers: .init(
            setOpenAtLogin: { _ in }, setBadgePerConnection: { _ in }, setNotifySignIn: { _ in }, setSafetyCheck: { _ in },
            appAction: {}, serviceAction: {}, managerAction: {}))
        let windows = (add.previewViews() + setUp.previewViews() + settings.previewViews()).map(panel)
        return write(row(menus, perRow: 4), to: base + "-menu.png")
            && write(row(windows, perRow: 2), to: base + "-windows.png")
            && write(icons(), to: base + "-icon.png")
    }

    // MARK: Sample menus

    private static let width = MenuBannerView.menuWidth
    private static let avatars = AvatarStore()

    private static func connection(_ name: String, _ line: String, _ indicator: ConnectionIndicator,
                                   _ accessory: ConnectionRowView.Accessory, warning: Bool = false, enabled: Bool = true) -> NSView {
        ConnectionRowView(name: name, stateLine: line, stateIsWarning: warning,
                          picture: avatars.image(name: name, pictureURL: "", indicator: indicator),
                          accessory: accessory, isEnabled: enabled, toolTip: nil, onAccessory: {})
    }

    private static func separator() -> NSView {
        let box = NSBox(frame: NSRect(x: 0, y: 0, width: width, height: 11))
        box.boxType = .separator
        return box
    }

    private static func line(_ text: String) -> NSView {
        MenuTextView(NSAttributedString(string: text, attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.labelColor]))
    }

    private static func everyDay() -> [NSView] {
        [
            MenuHeaderView(title: "tailmix", status: "2 of 3 connected", isOn: true, onToggle: {}),
            MenuBannerView(title: "Update ready", text: "The app was updated; its background service was not yet. Connections pause for a few seconds.",
                           button: "Update Service", tone: .info),
            separator(),
            connection("Work", "Connected · vpn.example.com", .connected, .toggle(isOn: true)),
            connection("Home", "Connected · Tailscale", .connected, .toggle(isOn: true)),
            connection("Lab", "Off · hs.example.org", .off, .toggle(isOn: false)),
            separator(), line("Add Connection…"), line("Exit Node"), separator(), line("Settings…"), line("Quit tailmix"),
        ]
    }

    private static func signingIn() -> [NSView] {
        [
            MenuHeaderView(title: "tailmix", status: "1 of 3 connected", isOn: true, onToggle: {}),
            separator(),
            connection("Work", "Sign-in needed", .attention, .button(title: "Sign In", isPrimary: true), warning: true),
            connection("Home", "Waiting for sign-in in your browser…", .attention, .button(title: "Open Again", isPrimary: false)),
            connection("Lab", "Connected · sign-in expires Fri", .connected, .toggle(isOn: true), warning: true),
            separator(), line("Add Connection…"), separator(), line("Settings…"), line("Quit tailmix"),
        ]
    }

    private static func blocked() -> [NSView] {
        [
            MenuHeaderView(title: "tailmix", status: "Off", isOn: false, isEnabled: false, onToggle: {}),
            MenuBannerView(title: "Tailscale is connected",
                           text: "Two clients at the same time cut the internet connection. Disconnect Tailscale to use tailmix.",
                           button: "Disconnect Tailscale and Turn On", tone: .warning),
            separator(),
            connection("Work", "Off · vpn.example.com", .off, .toggle(isOn: false), enabled: false),
            connection("Home", "Off · Tailscale", .off, .toggle(isOn: false), enabled: false),
            separator(), line("Add Connection…"), separator(), line("Settings…"), line("Quit tailmix"),
        ]
    }

    private static func empty() -> [NSView] {
        [
            MenuHeaderView(title: "tailmix", status: "No connections yet", isOn: true, onToggle: {}),
            MenuBannerView(title: "tailmix v0.3.0 is available",
                           text: "The app downloads it, checks that it comes from the same developer and starts again. Connections stay on.",
                           button: "Update tailmix", tone: .info),
            separator(),
            MenuEmptyView(title: "Add your first connection",
                          text: "A connection is one tailnet. You can add several and have them on at the same time.",
                          button: "Add Connection…", isEnabled: true, onPress: {}),
            separator(), line("Settings…"), line("Quit tailmix"),
        ]
    }

    // MARK: Putting pictures together

    private static func column(_ views: [NSView], appearance: NSAppearance.Name) -> NSView {
        let height = views.reduce(0) { $0 + $1.frame.height } + 10
        let column = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        column.appearance = NSAppearance(named: appearance)
        let background = NSBox(frame: column.bounds)
        background.boxType = .custom
        background.borderWidth = 0
        background.fillColor = .windowBackgroundColor
        column.addSubview(background)
        var y = height - 5
        for view in views {
            y -= view.frame.height
            view.frame = NSRect(x: 0, y: y, width: width, height: view.frame.height)
            column.addSubview(view)
        }
        return column
    }

    private static func panel(_ content: NSView) -> NSView {
        content.layoutSubtreeIfNeeded()
        let size = content.fittingSize
        let panel = NSView(frame: NSRect(origin: .zero, size: size))
        let background = NSBox(frame: panel.bounds)
        background.boxType = .custom
        background.borderWidth = 0
        background.fillColor = .windowBackgroundColor
        panel.addSubview(background)
        content.frame = panel.bounds
        panel.addSubview(content)
        return panel
    }

    private static func row(_ views: [NSView], perRow: Int) -> NSView {
        let gap: CGFloat = 14
        var rows: [[NSView]] = []
        for (index, view) in views.enumerated() {
            if index % perRow == 0 { rows.append([]) }
            rows[rows.count - 1].append(view)
        }
        let rowHeights = rows.map { $0.map(\.frame.height).max() ?? 0 }
        let rowWidths = rows.map { $0.reduce(0) { $0 + $1.frame.width } + gap * CGFloat($0.count + 1) }
        let total = NSSize(width: rowWidths.max() ?? 0, height: rowHeights.reduce(0, +) + gap * CGFloat(rows.count + 1))
        let canvas = NSView(frame: NSRect(origin: .zero, size: total))
        let background = NSBox(frame: canvas.bounds)
        background.boxType = .custom
        background.borderWidth = 0
        background.fillColor = NSColor(calibratedWhite: 0.55, alpha: 1)
        canvas.addSubview(background)
        var y = total.height
        for (views, height) in zip(rows, rowHeights) {
            y -= gap + height
            var x = gap
            for view in views {
                view.setFrameOrigin(NSPoint(x: x, y: y + height - view.frame.height))
                canvas.addSubview(view)
                x += view.frame.width + gap
            }
        }
        return canvas
    }

    private static func icons() -> NSView {
        let glyphs: [MenuBarGlyph] = [.off, .connected(1), .connected(3), .attention(connected: 1), .attention(connected: 0)]
        let scale: CGFloat = 3
        let cell = NSSize(width: 40 * scale, height: 24 * scale)
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: cell.width * CGFloat(glyphs.count), height: cell.height * 2))
        for (rowIndex, name) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
            let appearance = NSAppearance(named: name)!
            let strip = NSBox(frame: NSRect(x: 0, y: CGFloat(1 - rowIndex) * cell.height, width: canvas.frame.width, height: cell.height))
            strip.boxType = .custom
            strip.borderWidth = 0
            strip.fillColor = rowIndex == 0 ? NSColor(calibratedWhite: 0.88, alpha: 1) : NSColor(calibratedWhite: 0.16, alpha: 1)
            canvas.addSubview(strip)
            for (index, glyph) in glyphs.enumerated() {
                let image = StatusGlyph.image(glyph, appearance: appearance)
                let view = NSImageView(frame: NSRect(
                    x: CGFloat(index) * cell.width + (cell.width - image.size.width * scale) / 2,
                    y: CGFloat(1 - rowIndex) * cell.height + (cell.height - image.size.height * scale) / 2,
                    width: image.size.width * scale, height: image.size.height * scale))
                view.imageScaling = .scaleAxesIndependently
                view.image = image
                // A template picture takes the colour of the bar it sits in.
                view.contentTintColor = rowIndex == 0 ? .black : .white
                view.alphaValue = glyph == .off ? 0.45 : 1
                canvas.addSubview(view)
            }
        }
        return canvas
    }

    private static func write(_ view: NSView, to path: String) -> Bool {
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path))) != nil
    }
}
#endif
