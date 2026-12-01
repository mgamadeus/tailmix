#if canImport(AppKit)
import AppKit

/// Metrics shared by the custom menu-item views, chosen to line their text up
/// with native item titles in a menu without a state column (the main menu
/// sets showsStateColumn to false).
enum MenuMetrics {
    /// From the item's left edge to where native titles start, measured on
    /// macOS 26 without a state column.
    static let leadingInset: CGFloat = 14.5
    /// The same, in a submenu that has a state column (checkmarks).
    static let leadingInsetWithStateColumn: CGFloat = 28.5
    static let trailingInset: CGFloat = 14
    /// The height of a native single-line menu item.
    static let rowHeight: CGFloat = 22
    static let titleFont = NSFont.menuFont(ofSize: 0)
    static let smallFont = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)
}

private func menuLabel(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = font
    label.textColor = color
    label.lineBreakMode = .byTruncatingTail
    label.setAccessibilityElement(false)
    return label
}

/// A line of styled text that is not clickable. A disabled NSMenuItem would
/// do, but AppKit dims its title again on top of the grey or amber colours.
final class MenuTextView: NSView {
    init(_ text: NSAttributedString, leadingInset: CGFloat = MenuMetrics.leadingInset, toolTip: String? = nil) {
        let label = NSTextField(labelWithAttributedString: text)
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityElement(false)
        let labelHeight = ceil(label.intrinsicContentSize.height)
        let height = max(labelHeight + 6, 20)
        let width = leadingInset + ceil(label.intrinsicContentSize.width) + MenuMetrics.trailingInset
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        autoresizingMask = [.width]
        self.toolTip = toolTip
        label.frame = NSRect(x: leadingInset, y: floor((height - labelHeight) / 2),
                             width: width - leadingInset - MenuMetrics.trailingInset, height: labelHeight)
        label.autoresizingMask = [.width]
        addSubview(label)

        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(text.string)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// "tailmix" over a grey status line and, when the service answers, the
/// switch for tailmix as a whole on the right. Only the switch takes clicks:
/// it disconnects everything, so the rest of the header does nothing.
final class MenuHeaderView: NSView {
    private let onToggle: (() -> Void)?
    private let isEnabled: Bool
    private var toggleFrame = NSRect.zero

    init(title: String, status: String, isOn: Bool? = nil, isEnabled: Bool = true, onToggle: (() -> Void)? = nil) {
        self.onToggle = isOn == nil ? nil : onToggle
        self.isEnabled = isEnabled
        let titleLabel = menuLabel(title, font: .systemFont(ofSize: MenuMetrics.titleFont.pointSize, weight: .semibold), color: .labelColor)
        let statusLabel = menuLabel(status, font: MenuMetrics.smallFont, color: .secondaryLabelColor)
        let titleHeight = ceil(titleLabel.intrinsicContentSize.height)
        let statusHeight = ceil(statusLabel.intrinsicContentSize.height)
        let verticalInset: CGFloat = 5
        let height = verticalInset * 2 + titleHeight + statusHeight
        let switchSize = MenuToggle.size
        let gap: CGFloat = 16
        let textWidth = ceil(max(titleLabel.intrinsicContentSize.width, statusLabel.intrinsicContentSize.width))
        let width = MenuMetrics.leadingInset + textWidth + (isOn == nil ? 0 : gap + switchSize.width) + MenuMetrics.trailingInset
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        autoresizingMask = [.width]

        let labelWidth = textWidth
        statusLabel.frame = NSRect(x: MenuMetrics.leadingInset, y: verticalInset, width: labelWidth, height: statusHeight)
        titleLabel.frame = NSRect(x: MenuMetrics.leadingInset, y: verticalInset + statusHeight, width: labelWidth, height: titleHeight)
        for label in [titleLabel, statusLabel] {
            label.autoresizingMask = [.width]
            addSubview(label)
        }
        if let isOn {
            let toggle = MenuToggle(isOn: isOn, isEnabled: isEnabled)
            toggleFrame = NSRect(x: width - MenuMetrics.trailingInset - switchSize.width, y: floor((height - switchSize.height) / 2),
                                 width: switchSize.width, height: switchSize.height)
            toggle.frame = toggleFrame
            toggle.autoresizingMask = [.minXMargin]
            addSubview(toggle)
            self.toggle = toggle
        }

        setAccessibilityElement(true)
        if let isOn {
            setAccessibilityRole(.checkBox)
            setAccessibilitySubrole(.toggle)
            setAccessibilityLabel("\(title), \(status)")
            setAccessibilityValue(isOn)
            setAccessibilityEnabled(isEnabled)
        } else {
            setAccessibilityRole(.staticText)
            setAccessibilityLabel("\(title), \(status)")
        }
    }

    private var toggle: MenuToggle?

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // Take the click instead of letting the menu treat it as a selection.
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        // The switch keeps its place at the right edge when the menu is wider than this view was built.
        guard let frame = toggle?.frame, frame.insetBy(dx: -8, dy: -6).contains(convert(event.locationInWindow, from: nil)) else { return }
        press()
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, onToggle != nil else { return false }
        press()
        return true
    }

    private func press() {
        guard isEnabled, let onToggle else { return }
        DispatchQueue.main.async { onToggle() }
    }
}

/// A button drawn by hand, for the same reason as MenuToggle: controls in a
/// menu are never in a key window. It only draws; its row takes the clicks.
final class MenuPill: NSView {
    static let height: CGFloat = 22
    private let title: String
    private let isPrimary: Bool
    private let isEnabled: Bool
    var isHighlighted = false {
        didSet { if isHighlighted != oldValue { needsDisplay = true } }
    }

    private static let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)

    static func width(for title: String) -> CGFloat {
        ceil(NSAttributedString(string: title, attributes: [.font: font]).size().width) + 20
    }

    init(title: String, isPrimary: Bool, isEnabled: Bool = true) {
        self.title = title
        self.isPrimary = isPrimary
        self.isEnabled = isEnabled
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width(for: title), height: Self.height))
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        let alpha: CGFloat = isEnabled ? 1 : 0.45
        let fill: NSColor
        let text: NSColor
        if isHighlighted {
            // On the row's selection, which is the accent colour.
            fill = .white.withAlphaComponent(isPrimary ? 0.95 : 0.25)
            text = isPrimary ? .controlAccentColor : .white
        } else if isPrimary {
            fill = .controlAccentColor
            text = .white
        } else {
            fill = NSColor.labelColor.withAlphaComponent(0.1)
            text = .labelColor
        }
        fill.withAlphaComponent(fill.alphaComponent * alpha).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        let string = NSAttributedString(string: title, attributes: [
            .font: Self.font, .foregroundColor: text.withAlphaComponent(text.alphaComponent * alpha),
        ])
        let size = string.size()
        string.draw(at: NSPoint(x: round((bounds.width - size.width) / 2), y: round((bounds.height - size.height) / 2)))
    }
}

/// One connection: its picture, its name over its state in words, and at the
/// right end its switch or, while it waits for a sign-in, a button. Only that
/// control takes clicks. The rest of the row belongs to the item's submenu,
/// which opens when the row is highlighted, so a click on the row never
/// switches the connection. The row draws the menu's selection itself.
final class ConnectionRowView: NSView {
    enum Accessory: Equatable {
        case toggle(isOn: Bool)
        case button(title: String, isPrimary: Bool)
    }

    /// From the row's left edge to its text, past the picture.
    static let textInset = MenuMetrics.leadingInset + pictureSize + 9
    static let pictureSize: CGFloat = 24
    private static let chevronWidth: CGFloat = 7
    private static let chevronGap: CGFloat = 9

    private let isEnabled: Bool
    private let stateIsWarning: Bool
    private let onAccessory: () -> Void
    private let label: NSTextField
    private let stateLabel: NSTextField
    private let accessoryView: NSView
    private let showsChevron: Bool

    init(name: String, stateLine: String, stateIsWarning: Bool, picture: NSImage, accessory: Accessory,
         isEnabled: Bool, showsChevron: Bool = true, toolTip: String?, onAccessory: @escaping () -> Void) {
        self.isEnabled = isEnabled
        self.stateIsWarning = stateIsWarning
        self.onAccessory = onAccessory
        self.showsChevron = showsChevron

        let label = menuLabel(name, font: MenuMetrics.titleFont, color: .labelColor)
        self.label = label
        let stateLabel = menuLabel(stateLine, font: MenuMetrics.smallFont, color: .secondaryLabelColor)
        self.stateLabel = stateLabel
        let control: NSView
        let accessibilityAction: String
        switch accessory {
        case .toggle(let isOn):
            control = MenuToggle(isOn: isOn, isEnabled: isEnabled)
            accessibilityAction = isOn ? "on" : "off"
        case .button(let title, let isPrimary):
            control = MenuPill(title: title, isPrimary: isPrimary, isEnabled: isEnabled)
            accessibilityAction = title
        }
        self.accessoryView = control
        let controlSize = control.frame.size
        let gap: CGFloat = 14
        let labelHeight = ceil(label.intrinsicContentSize.height)
        let stateHeight = ceil(stateLabel.intrinsicContentSize.height)
        let textWidth = ceil(max(label.intrinsicContentSize.width, stateLabel.intrinsicContentSize.width))
        let trailing = MenuMetrics.trailingInset + (showsChevron ? Self.chevronWidth + Self.chevronGap : 0)
        let width = Self.textInset + textWidth + gap + controlSize.width + trailing
        let height: CGFloat = 42
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        autoresizingMask = [.width]
        self.toolTip = toolTip

        let image = NSImageView(frame: NSRect(x: MenuMetrics.leadingInset, y: floor((height - Self.pictureSize) / 2),
                                              width: Self.pictureSize, height: Self.pictureSize))
        image.image = picture
        image.imageScaling = .scaleProportionallyUpOrDown
        image.setAccessibilityElement(false)
        addSubview(image)

        let controlX = width - trailing - controlSize.width
        control.frame = NSRect(x: controlX, y: floor((height - controlSize.height) / 2),
                               width: controlSize.width, height: controlSize.height)
        control.autoresizingMask = [.minXMargin]
        let textAreaWidth = controlX - gap - Self.textInset
        let bottom = floor((height - labelHeight - stateHeight) / 2)
        label.frame = NSRect(x: Self.textInset, y: bottom + stateHeight, width: textAreaWidth, height: labelHeight)
        stateLabel.frame = NSRect(x: Self.textInset, y: bottom, width: textAreaWidth, height: stateHeight)
        for text in [label, stateLabel] {
            text.autoresizingMask = [.width]
            addSubview(text)
        }
        addSubview(control)

        setAccessibilityElement(true)
        if case .toggle(let isOn) = accessory {
            setAccessibilityRole(.checkBox)
            setAccessibilitySubrole(.toggle)
            setAccessibilityValue(isOn)
        } else {
            setAccessibilityRole(.button)
        }
        setAccessibilityLabel("\(name), \(stateLine), \(accessibilityAction)")
        setAccessibilityEnabled(isEnabled)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var isHighlighted: Bool { enclosingMenuItem?.isHighlighted ?? false }

    override func viewWillDraw() {
        super.viewWillDraw()
        let highlighted = isHighlighted
        label.textColor = highlighted ? .selectedMenuItemTextColor : .labelColor
        stateLabel.textColor = highlighted ? NSColor.selectedMenuItemTextColor.withAlphaComponent(0.85)
            : stateIsWarning ? .systemOrange : .secondaryLabelColor
        (accessoryView as? MenuToggle)?.isHighlighted = highlighted
        (accessoryView as? MenuPill)?.isHighlighted = highlighted
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = isHighlighted
        if highlighted {
            // The rounded, inset selection of native menu items since macOS 11.
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 0), xRadius: 6, yRadius: 6).fill()
        }
        guard showsChevron else { return }
        // The mark of a row that opens something, as native submenu items have.
        let x = bounds.maxX - MenuMetrics.trailingInset - Self.chevronWidth + 1.5
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: bounds.midY + 4.5))
        path.line(to: NSPoint(x: x + 4.5, y: bounds.midY))
        path.line(to: NSPoint(x: x, y: bounds.midY - 4.5))
        path.lineWidth = 1.6
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        (highlighted ? NSColor.selectedMenuItemTextColor : NSColor.tertiaryLabelColor).setStroke()
        path.stroke()
    }

    // Take the click instead of letting the menu treat it as a selection.
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard accessoryView.frame.insetBy(dx: -8, dy: -8).contains(convert(event.locationInWindow, from: nil)) else { return }
        press()
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        press()
        return true
    }

    /// The handler rebuilds the menu that owns this view, so it runs after
    /// the current event finishes.
    private func press() {
        guard isEnabled else { return }
        let onAccessory = self.onAccessory
        DispatchQueue.main.async { onAccessory() }
    }
}

/// The head of a connection's submenu: its picture, its name and who is
/// signed in where. Not clickable.
final class ConnectionInfoView: NSView {
    init(name: String, detail: String, picture: NSImage) {
        let title = menuLabel(name, font: .systemFont(ofSize: MenuMetrics.titleFont.pointSize, weight: .semibold), color: .labelColor)
        let sub = menuLabel(detail, font: MenuMetrics.smallFont, color: .secondaryLabelColor)
        let titleHeight = ceil(title.intrinsicContentSize.height)
        let subHeight = detail.isEmpty ? 0 : ceil(sub.intrinsicContentSize.height)
        let inset = MenuMetrics.leadingInset
        let textX = inset + ConnectionRowView.pictureSize + 9
        let textWidth = ceil(max(title.intrinsicContentSize.width, detail.isEmpty ? 0 : sub.intrinsicContentSize.width))
        let height: CGFloat = 44
        super.init(frame: NSRect(x: 0, y: 0, width: textX + textWidth + MenuMetrics.trailingInset, height: height))
        autoresizingMask = [.width]
        let image = NSImageView(frame: NSRect(x: inset, y: floor((height - ConnectionRowView.pictureSize) / 2),
                                              width: ConnectionRowView.pictureSize, height: ConnectionRowView.pictureSize))
        image.image = picture
        image.setAccessibilityElement(false)
        addSubview(image)
        let bottom = floor((height - titleHeight - subHeight) / 2)
        title.frame = NSRect(x: textX, y: bottom + subHeight, width: textWidth, height: titleHeight)
        title.autoresizingMask = [.width]
        addSubview(title)
        if !detail.isEmpty {
            sub.frame = NSRect(x: textX, y: bottom, width: textWidth, height: subHeight)
            sub.autoresizingMask = [.width]
            addSubview(sub)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(detail.isEmpty ? name : "\(name), \(detail)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// Something that is in the way, at the top of the menu: one sentence and
/// the one button that fixes it.
final class MenuBannerView: NSView {
    enum Tone { case warning, info }

    static let menuWidth: CGFloat = 300
    private let pill: MenuPill?
    private let onPress: (() -> Void)?
    private let tone: Tone
    private let box: NSRect

    init(title: String, text: String, button: String?, tone: Tone, isEnabled: Bool = true, onPress: (() -> Void)? = nil) {
        self.tone = tone
        self.onPress = button == nil ? nil : onPress
        let outer: CGFloat = 8
        let inner: CGFloat = 10
        let width = Self.menuWidth
        let textWidth = width - 2 * outer - 2 * inner
        let titleLabel = menuLabel(title, font: .systemFont(ofSize: MenuMetrics.titleFont.pointSize, weight: .semibold), color: .labelColor)
        let body = NSTextField(wrappingLabelWithString: text)
        body.font = MenuMetrics.smallFont
        body.textColor = .labelColor
        body.isSelectable = false
        body.setAccessibilityElement(false)
        body.preferredMaxLayoutWidth = textWidth
        let titleHeight = ceil(titleLabel.intrinsicContentSize.height)
        let bodyHeight = ceil(body.sizeThatFits(NSSize(width: textWidth, height: 1000)).height)
        let pill = button.map { MenuPill(title: $0, isPrimary: true, isEnabled: isEnabled) }
        self.pill = pill
        let pillHeight = pill == nil ? 0 : MenuPill.height + 8
        let boxHeight = inner + titleHeight + 2 + bodyHeight + pillHeight + inner
        let height = boxHeight + 6
        box = NSRect(x: outer, y: 3, width: width - 2 * outer, height: boxHeight)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        autoresizingMask = [.width]

        var y = box.maxY - inner - titleHeight
        titleLabel.frame = NSRect(x: outer + inner, y: y, width: textWidth, height: titleHeight)
        addSubview(titleLabel)
        y -= 2 + bodyHeight
        body.frame = NSRect(x: outer + inner, y: y, width: textWidth, height: bodyHeight)
        addSubview(body)
        if let pill {
            pill.setFrameOrigin(NSPoint(x: outer + inner, y: box.minY + inner))
            addSubview(pill)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(button == nil ? .staticText : .button)
        setAccessibilityLabel([title, text, button].compactMap { $0 }.joined(separator: ". "))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor = tone == .warning ? .systemOrange : .controlAccentColor
        let path = NSBezierPath(roundedRect: NSRect(x: box.minX, y: box.minY, width: bounds.width - 2 * box.minX, height: box.height),
                                xRadius: 8, yRadius: 8)
        color.withAlphaComponent(0.16).setFill()
        path.fill()
        color.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let pill, pill.frame.insetBy(dx: -6, dy: -6).contains(convert(event.locationInWindow, from: nil)) else { return }
        press()
    }

    override func accessibilityPerformPress() -> Bool {
        guard onPress != nil else { return false }
        press()
        return true
    }

    private func press() {
        guard let onPress else { return }
        enclosingMenuItem?.menu?.cancelTracking()
        DispatchQueue.main.async { onPress() }
    }
}

/// The menu before the first connection: what a connection is and the one
/// button that adds one.
final class MenuEmptyView: NSView {
    private let pill: MenuPill
    private let onPress: () -> Void

    init(title: String, text: String, button: String, isEnabled: Bool, onPress: @escaping () -> Void) {
        self.onPress = onPress
        let width = MenuBannerView.menuWidth
        let textWidth = width - 52
        let titleLabel = menuLabel(title, font: .systemFont(ofSize: MenuMetrics.titleFont.pointSize + 1, weight: .semibold), color: .labelColor)
        titleLabel.alignment = .center
        let body = NSTextField(wrappingLabelWithString: text)
        body.font = MenuMetrics.smallFont
        body.textColor = .secondaryLabelColor
        body.alignment = .center
        body.isSelectable = false
        body.setAccessibilityElement(false)
        let titleHeight = ceil(titleLabel.intrinsicContentSize.height)
        let bodyHeight = ceil(body.sizeThatFits(NSSize(width: textWidth, height: 1000)).height)
        pill = MenuPill(title: button, isPrimary: true, isEnabled: isEnabled)
        let height = 18 + titleHeight + 6 + bodyHeight + 12 + MenuPill.height + 16
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        autoresizingMask = [.width]
        var y = height - 18 - titleHeight
        titleLabel.frame = NSRect(x: 26, y: y, width: textWidth, height: titleHeight)
        titleLabel.autoresizingMask = [.width]
        addSubview(titleLabel)
        y -= 6 + bodyHeight
        body.frame = NSRect(x: 26, y: y, width: textWidth, height: bodyHeight)
        body.autoresizingMask = [.width]
        addSubview(body)
        pill.setFrameOrigin(NSPoint(x: round((width - pill.frame.width) / 2), y: 16))
        pill.autoresizingMask = [.minXMargin, .maxXMargin]
        addSubview(pill)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(title). \(text). \(button)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard pill.frame.insetBy(dx: -6, dy: -6).contains(convert(event.locationInWindow, from: nil)) else { return }
        press()
    }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }

    private func press() {
        enclosingMenuItem?.menu?.cancelTracking()
        let onPress = self.onPress
        DispatchQueue.main.async { onPress() }
    }
}
/// A switch drawn by hand. NSSwitch draws its "on" track in the accent
/// colour only in the key window, and a menu never is, so it looked grey.
/// It only draws; the row it sits in takes the clicks.
final class MenuToggle: NSView {
    static let size = NSSize(width: 32, height: 18)
    private static let knobInset: CGFloat = 2

    private let isOn: Bool
    private let isEnabled: Bool
    var isHighlighted = false {
        didSet { if isHighlighted != oldValue { needsDisplay = true } }
    }

    init(isOn: Bool, isEnabled: Bool) {
        self.isOn = isOn
        self.isEnabled = isEnabled
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        let alpha: CGFloat = isEnabled ? 1 : 0.5
        let track = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        let trackColor: NSColor
        if isHighlighted {
            // The row's selection is the accent colour; a translucent white
            // track stays visible on it.
            trackColor = .white.withAlphaComponent(isOn ? 0.45 : 0.2)
        } else {
            trackColor = isOn ? .controlAccentColor : .quaternaryLabelColor
        }
        trackColor.withAlphaComponent(trackColor.alphaComponent * alpha).setFill()
        track.fill()

        let diameter = bounds.height - Self.knobInset * 2
        let x = isOn ? bounds.maxX - Self.knobInset - diameter : Self.knobInset
        let knob = NSRect(x: x, y: Self.knobInset, width: diameter, height: diameter)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.3 * alpha)
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.shadowBlurRadius = 1
        shadow.set()
        NSColor.white.withAlphaComponent(alpha).setFill()
        NSBezierPath(ovalIn: knob).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}
#endif
