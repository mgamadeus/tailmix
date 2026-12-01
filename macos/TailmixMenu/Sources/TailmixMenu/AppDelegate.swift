#if canImport(AppKit)
import AppKit
import ServiceManagement
import TailmixKit
@preconcurrency import UserNotifications

/// Wraps an exit node choice for NSMenuItem.representedObject.
private final class ExitNodeBox: NSObject {
    let ref: ExitNodeRef
    init(_ ref: ExitNodeRef) { self.ref = ref }
}

/// Wraps a routes override choice for NSMenuItem.representedObject, so the
/// action uses the direction the clicked item showed.
private final class RoutesOverrideBox: NSObject {
    let profile: String
    let routes: String
    init(profile: String, routes: String) {
        self.profile = profile
        self.routes = routes
    }
}

/// Draws the menu bar icon: one rounded badge per profile.
private enum BadgeIcon {
    // Tall enough to centre the badge with room for the routes bar below it.
    static let height: CGFloat = 18
    static let badgeHeight: CGFloat = 12
    static let minBadgeWidth: CGFloat = 12
    static let spacing: CGFloat = 2
    static let barHeight: CGFloat = 2
    static let lineWidth: CGFloat = 1.3
    static let cornerRadius: CGFloat = 3
    static let font = NSFont.systemFont(ofSize: 9.5, weight: .bold)
    /// The amber dot on a badge whose key expires soon.
    static let expiringDotDiameter: CGFloat = 4.5
    /// The amber dot with "!" on a badge that needs sign-in.
    static let signInDotDiameter: CGFloat = 6.5
    /// The clear ring that separates a dot from the badge under it.
    static let dotGap: CGFloat = 1
    static let bangFont = NSFont.systemFont(ofSize: 6, weight: .black)

    /// A template image unless a badge shows an error or a sign-in mark;
    /// then the colours are fixed, resolved against the menu bar's appearance.
    static func image(_ badges: [ProfileBadge], appearance: NSAppearance, description: String) -> NSImage {
        let hasColor = badges.contains { $0.error || $0.expiringSoon || $0.needsSignIn }
        var normal = NSColor.black.cgColor
        var warning = NSColor.black.cgColor
        if hasColor {
            appearance.performAsCurrentDrawingAppearance {
                normal = NSColor.labelColor.cgColor
                warning = NSColor.systemOrange.cgColor
            }
        }
        let widths = badges.map(badgeWidth)
        var rects: [NSRect] = []
        var x: CGFloat = 0
        for badgeWidth in widths {
            rects.append(NSRect(x: x, y: (height - badgeHeight) / 2, width: badgeWidth, height: badgeHeight))
            x += badgeWidth + spacing
        }
        // Room for the last badge's mark, which overhangs its right edge,
        // rounded up to whole points so the badges stay on the pixel grid.
        let overhang = badges.last.flatMap(markDiameter).map { $0 / 2 } ?? 0
        let width = max(ceil((rects.last?.maxX ?? 0) + overhang), 1)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // The knocked-out labels clear only this layer, not what is behind the image.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            for (badge, rect) in zip(badges, rects) {
                draw(badge, in: rect, color: badge.error ? warning : normal, context: context)
            }
            // Marks go on top, so a mark's gap also clears the next badge's edge.
            for (badge, rect) in zip(badges, rects) {
                drawMark(badge, on: rect, color: warning, context: context)
            }
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = !hasColor
        image.accessibilityDescription = description
        return image
    }

    /// For example "home connected, routes on; work off".
    static func accessibilityDescription(_ badges: [ProfileBadge], names: [String]) -> String {
        let parts = badges.enumerated().map { index, badge in
            let name = index < names.count ? names[index] : badge.label
            var state = badge.connected ? "connected, routes \(badge.routes ? "on" : "off")" : "off"
            if badge.error { state += ", error" }
            if badge.needsSignIn {
                state += ", needs sign-in"
            } else if badge.expiringSoon {
                state += ", key expires soon"
            }
            return "\(name) \(state)"
        }
        return parts.isEmpty ? "tailmix" : "tailmix: " + parts.joined(separator: "; ")
    }

    private static func label(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.black])
    }

    /// One solid badge in the given colour, for use inside the menu.
    static func menuBadge(_ label: String, color: NSColor) -> NSImage {
        let badge = ProfileBadge(label: label, connected: true, routes: false, error: false)
        let size = NSSize(width: badgeWidth(badge), height: badgeHeight)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // Resolved here, so it follows the menu's appearance.
            let cgColor = color.cgColor
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(badge, in: rect, color: cgColor, context: context)
            context.endTransparencyLayer()
            return true
        }
        image.accessibilityDescription = label
        return image
    }

    private static func badgeWidth(_ badge: ProfileBadge) -> CGFloat {
        max(minBadgeWidth, ceil(label(badge.label).size().width) + 6)
    }

    /// Draws text in the context's fill colour with its ink centred in rect.
    /// Centring the glyphs' own bounds, not the font's line box, keeps the
    /// letters clear of the badge's top edge (the line box is taller than
    /// ascender plus descender).
    private static func drawLabel(_ text: String, centredIn rect: NSRect, font: NSFont = font, context: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = .zero
        let ink = CTLineGetImageBounds(line, context)
        context.textPosition = CGPoint(x: rect.midX - ink.midX, y: rect.midY - ink.midY)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private static func draw(_ badge: ProfileBadge, in rect: NSRect, color: CGColor, context: CGContext) {
        context.setFillColor(color)
        context.setStrokeColor(color)
        if badge.connected {
            context.addPath(CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
            context.fillPath()
            context.saveGState()
            context.setBlendMode(.destinationOut)
            drawLabel(badge.label, centredIn: rect, context: context)
            context.restoreGState()
        } else {
            let inset = rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            let radius = cornerRadius - lineWidth / 2
            context.setLineWidth(lineWidth)
            context.addPath(CGPath(roundedRect: inset, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.strokePath()
            drawLabel(badge.label, centredIn: rect, context: context)
        }
        if badge.routes {
            let bar = NSRect(x: rect.minX + 2, y: 0, width: rect.width - 4, height: barHeight)
            context.addPath(CGPath(roundedRect: bar, cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil))
            context.fillPath()
        }
    }

    /// The mark's diameter: needs sign-in wins over expiring soon.
    private static func markDiameter(_ badge: ProfileBadge) -> CGFloat? {
        if badge.needsSignIn { return signInDotDiameter }
        if badge.expiringSoon { return expiringDotDiameter }
        return nil
    }

    /// Draws the amber dot centred on the badge's top-right corner, moved
    /// down just enough to stay inside the image, with a clear ring around it
    /// and, for needs sign-in, a knocked-out "!".
    private static func drawMark(_ badge: ProfileBadge, on rect: NSRect, color: CGColor, context: CGContext) {
        guard let diameter = markDiameter(badge) else { return }
        let radius = diameter / 2
        let centre = CGPoint(x: rect.maxX, y: min(rect.maxY, height - radius))
        let dot = CGRect(x: centre.x - radius, y: centre.y - radius, width: diameter, height: diameter)
        context.saveGState()
        context.setBlendMode(.destinationOut)
        context.fillEllipse(in: dot.insetBy(dx: -dotGap, dy: -dotGap))
        context.restoreGState()
        context.setFillColor(color)
        context.fillEllipse(in: dot)
        if badge.needsSignIn {
            context.saveGState()
            context.setBlendMode(.destinationOut)
            drawLabel("!", centredIn: dot, font: bangFont, context: context)
            context.restoreGState()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private static let rememberedExitNodeKey = "LastExitNode"
    private static let sentNotificationsKey = "signInNotificationsSent"
    private static let socketDirectoryKey = "SocketDirectory"
    private static let backgroundRefreshInterval: TimeInterval = 10
    private static let openMenuRefreshInterval: TimeInterval = 1

    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var timer: Timer?
    private var menuIsOpen = false
    /// Submenus of the open menu that are showing; rebuilding would close them.
    private var openSubmenus = 0
    /// A change arrived while a submenu was showing.
    private var rebuildPending = false
    /// Refreshes while the menu is open, in the run loop's common modes so
    /// it keeps firing during menu tracking.
    private var openMenuTimer: Timer?
    /// What the status item currently shows, so refreshes skip no-op updates.
    private var shownIcon: IconState?
    private var shownAppearance: NSAppearance.Name?
    private var shownNames: [String] = []
    private var busy = false
    /// The state a profile switch is moving to while its action runs, so the
    /// switch keeps the clicked position instead of snapping back.
    private var pendingToggle: (name: String, isOn: Bool)?
    /// The Exit Node row, whose trailing value is laid out once the whole
    /// menu exists.
    private var exitNodeRow: (item: NSMenuItem, value: String, badge: String?, color: NSColor)?
    private var snapshot: Snapshot?
    private var lastError: Error?
    private var model = MenuModel.build(snapshot: nil, error: nil, currentUID: "", remembered: nil)
    private let currentUID = String(getuid())

    private var socketDirectory: String {
        if let configured = UserDefaults.standard.string(forKey: Self.socketDirectoryKey), !configured.isEmpty {
            return configured
        }
        if let env = ProcessInfo.processInfo.environment["TAILMIX_SOCKET_DIR"], !env.isEmpty {
            return env
        }
        return ControlClient.defaultSocketDirectory
    }

    /// Reads must not hold up the menu; profile starts can take longer.
    private var readClient: ControlClient { ControlClient(socketDirectory: socketDirectory, timeout: 2) }
    private var actionClient: ControlClient { ControlClient(socketDirectory: socketDirectory, timeout: 60) }

    /// The notification delegate must be set before launch finishes, so a
    /// click on a notification that launched the app is delivered.
    func applicationWillFinishLaunching(_ notification: Notification) {
        notificationCenter?.delegate = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        menu.autoenablesItems = false
        // No item in the main menu shows a checkmark; drop the column so
        // titles start at the edge. MenuMetrics.leadingInset assumes this.
        menu.showsStateColumn = false
        statusItem.menu = menu
        installedServiceVersion = readInstalledServiceVersion()
        avatars.onLoaded = { [weak self] in
            guard let self else { return }
            // Rebuilding would close the submenu being browsed; wait for it.
            if self.openSubmenus == 0 { self.rebuildMenu() } else { self.rebuildPending = true }
        }
        refreshNow()
        if serviceNeed == .install {
            // A first start on this Mac: offer the service without a search through the menu.
            DispatchQueue.main.async { MainActor.assumeIsolated { self.installService() } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.backgroundRefreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshInBackground() }
        }
    }

    // MARK: Refreshing

    private let avatars = AvatarStore()

    /// The connection the user just asked to sign in (added it, started a new
    /// sign-in, or switched it on): its sign-in page opens by itself as soon
    /// as the service has the link, once, and only until the time given.
    private var pendingSignIn: (name: String, until: Date)? {
        didSet { updateSignInTimer() }
    }
    private var signInTimer: Timer?

    private func expectSignIn(for name: String, within seconds: TimeInterval) {
        pendingSignIn = (name, Date().addingTimeInterval(seconds))
    }

    /// While a sign-in is expected the service is read every second, so the
    /// browser opens without the menu being open.
    private func updateSignInTimer() {
        if pendingSignIn == nil {
            signInTimer?.invalidate()
            signInTimer = nil
        } else if signInTimer == nil {
            signInTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshInBackground() }
            }
        }
    }

    private func openPendingSignIn(_ profiles: [Profile]) {
        guard let pending = pendingSignIn else { return }
        guard Date() < pending.until, let profile = profiles.first(where: { $0.name == pending.name }) else {
            pendingSignIn = nil
            return
        }
        if profile.runtimeState == "running" {
            pendingSignIn = nil
        } else if profile.runtimeState == "needs-login", !profile.authURL.isEmpty, let url = URL(string: profile.authURL),
                  url.scheme?.lowercased() == "https" {
            pendingSignIn = nil
            NSWorkspace.shared.open(url)
        }
    }

    /// Account, login server and picture per connection, as last reported:
    /// the daemon knows them only while the connection runs.
    private var identities: [String: ConnectionIdentity] = {
        guard let data = UserDefaults.standard.data(forKey: AppDelegate.identitiesKey) else { return [:] }
        return (try? JSONDecoder().decode([String: ConnectionIdentity].self, from: data)) ?? [:]
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(identities) {
                UserDefaults.standard.set(data, forKey: Self.identitiesKey)
            }
        }
    }

    private static let identitiesKey = "connectionIdentities"

    private var rememberedExitNode: ExitNodeRef? {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.rememberedExitNodeKey) else { return nil }
            return try? JSONDecoder().decode(ExitNodeRef.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.rememberedExitNodeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.rememberedExitNodeKey)
            }
        }
    }

    /// Reads the daemon synchronously. Used right before the menu opens, so it
    /// never shows stale state; the socket is local and the timeout short.
    private func refreshNow() {
        do {
            apply(snapshot: try readClient.snapshot(), error: nil)
        } catch {
            apply(snapshot: nil, error: error)
        }
    }

    private func refreshInBackground() {
        let client = readClient
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try client.snapshot() }
            DispatchQueue.main.async {
                switch result {
                case .success(let snapshot): self.apply(snapshot: snapshot, error: nil)
                case .failure(let error): self.apply(snapshot: nil, error: error)
                }
            }
        }
    }

    private func apply(snapshot: Snapshot?, error: Error?) {
        self.snapshot = snapshot
        lastError = error
        if let selected = snapshot?.exitNodes.selected {
            let label = MenuModel.shortName(selected.dnsName, fallback: selected.nodeID)
            let ref = ExitNodeRef(profileName: selected.profileName, nodeID: selected.nodeID, label: label)
            if rememberedExitNode != ref { rememberedExitNode = ref }
        }
        if let snapshot {
            notifySignIn(snapshot.status.profiles)
            openPendingSignIn(snapshot.status.profiles)
        }
        if let snapshot {
            let merged = ConnectionIdentity.merged(identities, with: snapshot.status.profiles)
            if merged != identities { identities = merged }
        }
        let next = MenuModel.build(snapshot: snapshot, error: error, currentUID: currentUID, remembered: rememberedExitNode,
                                   identities: identities)
        updateIcon(next)
        if next != model || menu.items.isEmpty {
            model = next
            // Rebuilding would close the submenu being browsed; wait for it.
            if openSubmenus == 0 {
                rebuildMenu()
            } else {
                rebuildPending = true
            }
        }
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu, !busy else { return }
        refreshNow()
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else {
            openSubmenus += 1
            return
        }
        menuIsOpen = true
        openSubmenus = 0
        rebuildPending = false
        let timer = Timer(timeInterval: Self.openMenuRefreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshInBackground() }
        }
        RunLoop.main.add(timer, forMode: .common)
        openMenuTimer = timer
    }

    /// Profile rows draw their own highlight; redraw them as it moves.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for case let view as ConnectionRowView in menu.items.compactMap(\.view) {
            view.needsDisplay = true
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === self.menu else {
            openSubmenus = max(openSubmenus - 1, 0)
            if openSubmenus == 0 && rebuildPending {
                rebuildPending = false
                // Not from inside the submenu's own close callout.
                DispatchQueue.main.async { if self.openSubmenus == 0 { self.rebuildMenu() } }
            }
            return
        }
        openMenuTimer?.invalidate()
        openMenuTimer = nil
        menuIsOpen = false
        openSubmenus = 0
        rebuildPending = false
        rebuildMenu()
    }

    // MARK: Building the menu

    /// Updates the status item only when something visible changed. The item
    /// has no tooltip; the image's accessibility description names each
    /// profile's state instead.
    private func updateIcon(_ next: MenuModel) {
        guard let button = statusItem.button else { return }
        let appearance = button.effectiveAppearance.name
        let names = next.profiles.map(\.name)
        guard next.icon != shownIcon || appearance != shownAppearance || names != shownNames else { return }
        shownIcon = next.icon
        shownAppearance = appearance
        shownNames = names
        switch next.icon {
        case .unavailable:
            button.image = symbolImage("exclamationmark.triangle", description: "tailmix is not running")
            button.appearsDisabled = true
        case .paused:
            button.image = symbolImage("pause.circle", description: "tailmix is paused")
            button.appearsDisabled = true
        case .badges(let badges) where badges.isEmpty:
            // An empty badge image would leave nothing to click.
            button.image = symbolImage("network", description: "tailmix: no profiles")
            button.appearsDisabled = false
        case .badges(let badges):
            button.image = BadgeIcon.image(
                badges, appearance: button.effectiveAppearance,
                description: BadgeIcon.accessibilityDescription(badges, names: names))
            button.appearsDisabled = false
        }
    }

    private func symbolImage(_ symbol: String, description: String) -> NSImage? {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
            ?? NSImage(systemSymbolName: "network", accessibilityDescription: description)
        image?.isTemplate = true
        return image
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        exitNodeRow = nil
        let header = NSMenuItem()
        header.view = MenuHeaderView(
            title: model.header.title, status: busy ? "Working…" : model.header.status,
            isOn: model.header.isOn, isEnabled: !busy,
            onToggle: { [weak self] in self?.toggleRunning() })
        // An enabled item lets the view take the click on its switch.
        header.isEnabled = model.header.isOn != nil
        menu.addItem(header)

        if !model.isDaemonReachable {
            if let lastError, !(lastError is TransportError) {
                menu.addItem(disabledItem("\(lastError)", indent: 1))
            } else if serviceNeed == .none {
                menu.addItem(disabledItem("Start it with: sudo launchctl kickstart system/io.github.maisem.tailmixd", indent: 1))
            }
            addServiceItem()
        } else {
            addServiceItem()
            if model.needsOperator {
                menu.addItem(.separator())
                let allow = NSMenuItem(title: "Allow \(NSUserName()) to Control tailmix…", action: #selector(authorizeOperator), keyEquivalent: "")
                allow.target = self
                allow.toolTip = model.operatorName.map { "The operator is currently \($0)." }
                    ?? "Connecting profiles and choosing exit nodes requires administrator approval once."
                menu.addItem(allow)
            }
            addWarnings()
            addProfiles()
            addConnectionManagement()
            addExitNodes()
        }

        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        let settingsMenu = NSMenu()
        settingsMenu.delegate = self
        settingsMenu.autoenablesItems = false
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        settingsMenu.addItem(login)
        settings.submenu = settingsMenu
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quit tailmix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        layOutExitNodeValue()
    }

    private func addProfiles() {
        menu.addItem(.separator())
        if model.profiles.isEmpty {
            menu.addItem(disabledItem("No connections yet", indent: 1))
            return
        }
        for row in model.profiles {
            let name = row.name
            let isEnabled = row.isActionable && !busy
            let isOn = pendingToggle.flatMap { $0.name == name ? $0.isOn : nil } ?? row.isOn
            // The action lets Return toggle the highlighted row; clicks go
            // to the view.
            let item = NSMenuItem(title: name, action: #selector(toggleProfileItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = name
            item.isEnabled = isEnabled
            let detail = row.identity.flatMap { $0.isEmpty ? nil : $0.summary }
            item.view = ConnectionRowView(
                name: name, detail: detail,
                picture: avatars.image(name: name, pictureURL: row.identity?.pictureURL ?? "", indicator: row.indicator),
                isOn: isOn, isEnabled: isEnabled, toolTip: row.errorMessage,
                onToggle: { [weak self] in self?.toggleProfile(named: name) })
            menu.addItem(item)
            if let status = row.status {
                menu.addItem(profileStatusItem(status, for: row))
            }
        }
    }

    /// The daemon's warnings (for example another Tailscale client being
    /// connected), each on its own amber line under the header.
    private func addWarnings() {
        for warning in model.warnings {
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            let font = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)
            item.view = MenuTextView(NSAttributedString(
                string: Self.truncated(warning, limit: 110),
                attributes: [.font: font, .foregroundColor: NSColor.systemOrange]))
            item.toolTip = warning
            menu.addItem(item)
        }
    }

    /// Adding, renaming, signing out and removing connections and turning
    /// tailmix on or off. tailmixd accepts these from root only, so each one
    /// asks for an administrator password.
    private func addConnectionManagement() {
        menu.addItem(.separator())
        menu.addItem(actionItem("Add Connection…", #selector(addConnection)))

        if !model.profiles.isEmpty {
            let manage = NSMenuItem(title: "Manage Connections", action: nil, keyEquivalent: "")
            let manageMenu = NSMenu()
            manageMenu.delegate = self
            manageMenu.autoenablesItems = false
            // tailmixd changes a connection only while it is turned on.
            let canChange = !model.isPaused
            if !canChange {
                let hint = NSMenuItem(title: "Turn on tailmix to change connections", action: nil, keyEquivalent: "")
                hint.isEnabled = false
                manageMenu.addItem(hint)
                manageMenu.addItem(.separator())
            }
            for row in model.profiles {
                let connection = NSMenuItem(title: row.name, action: nil, keyEquivalent: "")
                let connectionMenu = NSMenu()
                connectionMenu.autoenablesItems = false
                if row.isTailscale {
                    connectionMenu.addItem(actionItem("Sign In Again…", #selector(signInConnection(_:)), row.name, enabled: row.isActionable && canChange))
                    connectionMenu.addItem(actionItem("Sign Out…", #selector(signOutConnection(_:)), row.name, enabled: row.isActionable && canChange))
                    connectionMenu.addItem(.separator())
                }
                let routes = actionItem("Use Routes of This Tailnet", #selector(toggleRoutes(_:)), row.name, enabled: canChange)
                routes.state = row.usesRoutes ? .on : .off
                connectionMenu.addItem(routes)
                let dns = actionItem("Use DNS Names of This Tailnet", #selector(toggleDNS(_:)), row.name, enabled: canChange)
                dns.state = row.usesDNS ? .on : .off
                connectionMenu.addItem(dns)
                connectionMenu.addItem(.separator())
                connectionMenu.addItem(actionItem("Rename…", #selector(renameConnection(_:)), row.name, enabled: canChange))
                connectionMenu.addItem(actionItem("Remove…", #selector(removeConnection(_:)), row.name, enabled: canChange))
                connection.submenu = connectionMenu
                manageMenu.addItem(connection)
            }
            manage.submenu = manageMenu
            menu.addItem(manage)
        }
    }

    private func actionItem(_ title: String, _ action: Selector, _ represented: Any? = nil, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = represented
        item.isEnabled = enabled && !busy
        return item
    }

    /// A profile's second row: opens the login link, opens a submenu, or is
    /// plain text.
    private func profileStatusItem(_ status: ProfileStatus, for row: ProfileRow) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        // Flush with the profile name above, like a two-line row.
        item.attributedTitle = statusTitle(status.segments)
        if let url = status.opensURL {
            // An action, so it looks like one: the menu's own font and colour
            // and a symbol, not the small coloured text of a state.
            item.attributedTitle = nil
            item.title = status.segments.map(\.text).joined(separator: " · ")
            item.image = symbolImage("arrow.up.forward.square", description: "Opens the browser")
            item.action = #selector(openURL(_:))
            item.target = self
            item.representedObject = url
        } else if status.hasSubmenu {
            let submenu = NSMenu()
            submenu.delegate = self
            submenu.autoenablesItems = false
            if let message = row.errorMessage {
                let error = disabledItem(Self.truncated(message))
                error.toolTip = message
                submenu.addItem(error)
            }
            let actions = row.location.map { locationActionItems($0, for: row) } ?? []
            if row.errorMessage != nil && !actions.isEmpty {
                submenu.addItem(.separator())
            }
            actions.forEach(submenu.addItem)
            item.submenu = submenu
        } else {
            item.view = MenuTextView(statusTitle(status.segments), leadingInset: ConnectionRowView.textInset)
        }
        // A native item (sign-in link, submenu) cannot be inset exactly;
        // three levels come closest to the text column of the row above.
        item.indentationLevel = 3
        return item
    }

    private func statusTitle(_ segments: [StatusSegment]) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)
        let result = NSMutableAttributedString()
        for (index, segment) in segments.enumerated() {
            let color: NSColor = segment.style == .warning ? .systemOrange : .secondaryLabelColor
            if index > 0 {
                result.append(NSAttributedString(string: " · ", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            }
            result.append(NSAttributedString(string: segment.text, attributes: [.font: font, .foregroundColor: color]))
        }
        return result
    }

    /// Error messages can be long; the submenu shows the start and the
    /// tooltip the whole message.
    private static func truncated(_ message: String, limit: Int = 80) -> String {
        let line = message.split(whereSeparator: \.isNewline).joined(separator: " ")
        return line.count <= limit ? line : String(line.prefix(limit - 1)) + "…"
    }

    /// The routing actions that apply now, in the order: use/skip routes,
    /// mark/forget the network, return to automatic.
    private func locationActionItems(_ location: LocationRow, for row: ProfileRow) -> [NSMenuItem] {
        var overrideBox: RoutesOverrideBox?
        if let routes = location.overrideRoutes {
            overrideBox = RoutesOverrideBox(profile: row.name, routes: routes)
        }
        let actions: [(String?, Selector, Any?)] = [
            (location.overrideTitle, #selector(overrideRoutes(_:)), overrideBox),
            (location.markTitle, #selector(markNetworkHome(_:)), row.name),
            (location.forgetTitle, #selector(forgetNetwork(_:)), row.name),
            (location.clearOverrideTitle, #selector(clearRoutesOverride(_:)), row.name),
        ]
        return actions.compactMap { title, action, represented in
            guard let title else { return nil }
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = represented
            item.isEnabled = row.isActionable && !busy
            return item
        }
    }

    private func addExitNodes() {
        guard let section = model.exitNode else { return }
        menu.addItem(.separator())

        let row = NSMenuItem(title: "Exit Node", action: nil, keyEquivalent: "")
        exitNodeRow = (row, section.value, section.badge, section.isWarning ? .systemOrange : .secondaryLabelColor)
        let submenu = NSMenu()
        submenu.delegate = self
        submenu.autoenablesItems = false
        if let note = section.note {
            let item = NSMenuItem(title: note, action: nil, keyEquivalent: "")
            // This submenu has checkmarks, so its titles sit past the state column.
            item.view = MenuTextView(
                NSAttributedString(string: note, attributes: [
                    .font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.systemOrange,
                ]),
                leadingInset: MenuMetrics.leadingInsetWithStateColumn)
            submenu.addItem(item)
        }
        let none = NSMenuItem(title: "None", action: #selector(clearExitNode), keyEquivalent: "")
        none.target = self
        none.state = section.isOn ? .off : .on
        none.isEnabled = !busy
        submenu.addItem(none)
        if let lastUsed = section.lastUsed {
            let item = NSMenuItem(title: lastUsed.title, action: #selector(useLastExitNode), keyEquivalent: "")
            item.target = self
            item.isEnabled = lastUsed.isActionable && !busy
            item.toolTip = lastUsed.isActionable ? nil : "Not available right now"
            submenu.addItem(item)
        }
        if section.groups.isEmpty {
            submenu.addItem(.separator())
            submenu.addItem(disabledItem("No connected profile offers an exit node"))
        }
        for group in section.groups {
            submenu.addItem(.separator())
            submenu.addItem(sectionHeader(group.profileName))
            for node in group.nodes {
                submenu.addItem(exitNodeItem(node))
            }
            for country in group.countries {
                let countryItem = NSMenuItem(title: country.name, action: nil, keyEquivalent: "")
                countryItem.state = country.containsSelection ? .mixed : .off
                let cities = NSMenu()
                cities.delegate = self
                cities.autoenablesItems = false
                for node in country.nodes {
                    cities.addItem(exitNodeItem(node))
                }
                countryItem.submenu = cities
                submenu.addItem(countryItem)
            }
        }
        row.submenu = submenu
        row.isEnabled = !busy
        menu.addItem(row)
    }

    /// Gives the Exit Node row its grey (or amber) value, pushed right by a
    /// right tab stop as far as the menu's width allows. Runs once every
    /// item exists. The row's own chrome (state column, submenu arrow,
    /// key-equivalent column) is measured from the menu rather than
    /// guessed: past the menu's natural width, its width grows one point
    /// per point of tab location.
    private func layOutExitNodeValue() {
        guard let (item, value, badge, color) = exitNodeRow else { return }
        let title = "Exit Node"
        let font = NSFont.menuFont(ofSize: 0)
        let badgeImage = badge.map { BadgeIcon.menuBadge($0, color: color) }
        func width(_ text: String) -> CGFloat {
            ceil(NSAttributedString(string: text, attributes: [.font: font]).size().width)
        }
        let badgeWidth = badgeImage.map { $0.size.width + width(" ") } ?? 0
        let minimum = width(title) + 24 + badgeWidth + width(value)
        func titled(_ tabLocation: CGFloat) -> NSAttributedString {
            trailingValueTitle(title, value: value, badge: badgeImage, valueColor: color, tabLocation: tabLocation)
        }
        let probe: CGFloat = 10_000
        item.attributedTitle = titled(probe)
        let chrome = menu.size.width - probe
        item.attributedTitle = titled(minimum)
        let natural = menu.size.width
        item.attributedTitle = titled(max(minimum, natural - chrome))
    }

    /// "Exit Node", then at a right tab the selected node's profile badge
    /// and the value.
    private func trailingValueTitle(_ title: String, value: String, badge: NSImage?, valueColor: NSColor,
                                    tabLocation: CGFloat) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: tabLocation)]
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph]
        let result = NSMutableAttributedString(string: title + "\t", attributes: attributes)
        if let badge {
            let attachment = NSTextAttachment()
            attachment.image = badge
            // Centre the badge on the capital letters of the value.
            attachment.bounds = NSRect(x: 0, y: round((font.capHeight - badge.size.height) / 2),
                                       width: badge.size.width, height: badge.size.height)
            let badgeString = NSMutableAttributedString(attachment: attachment)
            badgeString.addAttributes(attributes, range: NSRange(location: 0, length: badgeString.length))
            result.append(badgeString)
            result.append(NSAttributedString(string: " ", attributes: attributes))
        }
        var valueAttributes = attributes
        valueAttributes[.foregroundColor] = valueColor
        result.append(NSAttributedString(string: value, attributes: valueAttributes))
        return result
    }

    private func exitNodeItem(_ node: ExitNodeChoice) -> NSMenuItem {
        let title = node.isOnline ? node.title : "\(node.title) (offline)"
        let item = NSMenuItem(title: title, action: #selector(selectExitNode(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ExitNodeBox(node.ref)
        item.state = node.isSelected ? .on : .off
        item.isEnabled = (node.isOnline || node.isSelected) && !busy
        return item
    }

    private func sectionHeader(_ title: String) -> NSMenuItem {
        if #available(macOS 14.0, *) {
            return NSMenuItem.sectionHeader(title: title)
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        item.isEnabled = false
        return item
    }

    private func disabledItem(_ title: String, indent: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.indentationLevel = indent
        return item
    }

    // MARK: Actions

    /// Return on a highlighted profile row.
    @objc private func toggleProfileItem(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        toggleProfile(named: name)
    }

    /// Both the row's view and its menu item land here; the busy check makes
    /// a second call for the same press a no-op.
    private func toggleProfile(named name: String) {
        guard !busy, let row = model.profiles.first(where: { $0.name == name }), row.isActionable else { return }
        let connect = !row.isOn
        pendingToggle = (name, connect)
        // Switching on a connection that is not signed in leads to the sign-in.
        if connect { expectSignIn(for: name, within: 120) } else if pendingSignIn?.name == name { pendingSignIn = nil }
        perform(connect ? "connect \(name)" : "disconnect \(name)") { client in
            try client.setProfileConnected(name, connect)
        }
    }

    @objc private func markNetworkHome(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        perform("mark this network as home for \(name)") { client in
            _ = try client.markCurrentNetworkHome(name)
        }
    }

    @objc private func forgetNetwork(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        perform("forget this network for \(name)") { client in
            _ = try client.forgetCurrentNetwork(name)
        }
    }

    @objc private func overrideRoutes(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? RoutesOverrideBox else { return }
        let name = box.profile, routes = box.routes
        perform(routes == "on" ? "use \(name) routes" : "skip \(name) routes") { client in
            _ = try client.setLocationOverride(name, routes: routes)
        }
    }

    @objc private func clearRoutesOverride(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        perform("return \(name) to automatic routes") { client in
            _ = try client.clearLocationOverride(name)
        }
    }

    @objc private func useLastExitNode() {
        guard let target = model.exitNode?.lastUsed?.ref else { return }
        perform("use exit node \(target.label)") { client in
            try client.setExitNode(profileName: target.profileName, nodeID: target.nodeID)
        }
    }

    @objc private func selectExitNode(_ sender: NSMenuItem) {
        guard let ref = (sender.representedObject as? ExitNodeBox)?.ref else { return }
        perform("use exit node \(ref.label)") { client in
            try client.setExitNode(profileName: ref.profileName, nodeID: ref.nodeID)
        }
    }

    @objc private func clearExitNode() {
        perform("stop using the exit node") { client in
            try client.clearExitNode()
        }
    }

    @objc private func openURL(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleOpenAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showError("Could not change Open at Login", error)
        }
        rebuildMenu()
    }

    /// Runs a mutation off the main thread, then refreshes.
    private func perform(_ description: String, _ action: @escaping (ControlClient) throws -> Void) {
        guard !busy else { return }
        busy = true
        rebuildMenu()
        let client = actionClient
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try action(client) }
            DispatchQueue.main.async {
                self.busy = false
                self.pendingToggle = nil
                if case .failure(let error) = result {
                    // No alert on top of an open menu: close it, and show
                    // the alert once its tracking loop has returned.
                    self.menu.cancelTracking()
                    let permissionDenied = (error as? APIError)?.isPermissionDenied ?? false
                    let message = "\(error)"
                    RunLoop.main.perform(inModes: [.default]) {
                        MainActor.assumeIsolated {
                            if permissionDenied {
                                self.offerOperator(after: description)
                            } else {
                                self.showError("Could not \(description)", TransportError(message))
                            }
                        }
                    }
                }
                self.refreshNow()
                self.rebuildMenu()
            }
        }
    }

    // MARK: Notifications

    /// nil when not running from an app bundle (for example `swift run`),
    /// where the notification center is unavailable.
    private var notificationCenter: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    private var sentNotifications: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.sentNotificationsKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: Self.sentNotificationsKey) }
    }

    /// Posts each sign-in notification once per episode. Called only with a
    /// snapshot from the daemon, so an unreachable daemon leaves the
    /// remembered episodes alone.
    private func notifySignIn(_ profiles: [Profile]) {
        guard let center = notificationCenter else { return }
        let sent = sentNotifications
        let plan = SignInNotifications.plan(profiles: profiles, sent: sent, now: Date())
        if plan.sent != sent { sentNotifications = plan.sent }
        guard !plan.post.isEmpty else { return }
        let requests = plan.post.map { notification in
            let content = UNMutableNotificationContent()
            content.title = notification.title
            content.body = notification.body
            content.sound = .default
            content.userInfo = ["profileID": notification.profileID]
            return UNNotificationRequest(identifier: notification.key, content: content, trigger: nil)
        }
        // Asks for permission the first time; once decided, macOS remembers.
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                NSLog("tailmix: notifications not authorized: %@", error.localizedDescription)
            }
            guard granted else { return }
            for request in requests {
                center.add(request) { error in
                    if let error {
                        NSLog("tailmix: could not post notification: %@", error.localizedDescription)
                    }
                }
            }
        }
    }

    /// Shows notifications even while the menu is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let profileID = response.notification.request.content.userInfo["profileID"] as? String
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.openSignIn(profileID: profileID) }
        }
        completionHandler()
    }

    /// Opens the profile's sign-in link, or the menu when there is none yet.
    private func openSignIn(profileID: String?) {
        refreshNow()
        if let profile = snapshot?.status.profiles.first(where: { $0.id == profileID }),
           !profile.authURL.isEmpty, let url = URL(string: profile.authURL) {
            NSWorkspace.shared.open(url)
        } else {
            statusItem.button?.performClick(nil)
        }
    }

    // MARK: Connections

    @objc private func addConnection() {
        var information = "Give the connection a name. For a tailnet with its own login server (for example Headscale), enter the server's address; leave it empty for Tailscale. The sign-in page then opens in your browser. The connection uses the routes and DNS names its tailnet offers."
        if model.isPaused {
            information += "\n\ntailmix is paused and is turned on first."
        }
        information += warningParagraph()
        var values = ["", ""]
        while true {
            guard let answer = promptFields(
                title: "Add Connection", information: information,
                fields: [("Name", "work", values[0]), ("Login server", "https://… (empty for Tailscale)", values[1])],
                confirmTitle: "Add")
            else { return }
            values = answer
            do {
                let connection = try NewConnection(name: values[0], loginServer: values[1])
                // Adding turns a paused tailmix on. With a warning from the
                // daemon (another client connected, for one) that is asked
                // for by itself, as it is in "Turn On tailmix…".
                let warnings = warningParagraph()
                if model.isPaused, !warnings.isEmpty,
                   !confirm("Turn on tailmix to add \(connection.name)?",
                            "tailmix takes over routes and DNS for its connections." + warnings, confirmTitle: "Turn On and Add") {
                    return
                }
                guard let cli = tailmixCommand() else { return }
                expectSignIn(for: connection.name, within: 600)
                runAsAdministrator(
                    ConnectionAdmin.addCommand(cli: cli, connection, tailmixIsPaused: model.isPaused),
                    failureTitle: "Could not add \(connection.name)")
                return
            } catch {
                showError("Check the connection", error)
            }
        }
    }

    @objc private func signInConnection(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        var values = [""]
        while true {
            guard let answer = promptFields(
                title: "Sign In to \(name)",
                information: "Starts a new sign-in; the sign-in page opens in your browser. Enter a login server only to change it; empty keeps the one this connection uses.",
                fields: [("Login server", "https://… (empty keeps the current one)", values[0])],
                confirmTitle: "Sign In")
            else { return }
            values = answer
            do {
                guard let cli = tailmixCommand() else { return }
                let command = try ConnectionAdmin.loginCommand(cli: cli, name: name, loginServer: values[0])
                expectSignIn(for: name, within: 600)
                runAsAdministrator(command, failureTitle: "Could not start the sign-in for \(name)")
                return
            } catch {
                showError("Check the login server", error)
            }
        }
    }

    @objc private func signOutConnection(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              confirm("Sign out of \(name)?", "The connection stays in the list. To use it again, sign in again.", confirmTitle: "Sign Out"),
              let cli = tailmixCommand(), let command = try? ConnectionAdmin.logoutCommand(cli: cli, name: name)
        else { return }
        runAsAdministrator(command, failureTitle: "Could not sign out of \(name)")
    }

    @objc private func renameConnection(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        var values = [name]
        while true {
            guard let answer = promptFields(
                title: "Rename \(name)", information: "The connection keeps its sign-in and settings.",
                fields: [("New name", name, values[0])], confirmTitle: "Rename")
            else { return }
            values = answer
            do {
                guard let cli = tailmixCommand() else { return }
                let command = try ConnectionAdmin.renameCommand(cli: cli, from: name, to: values[0])
                runAsAdministrator(command, failureTitle: "Could not rename \(name)")
                return
            } catch {
                showError("Check the name", error)
            }
        }
    }

    @objc private func removeConnection(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              confirm("Remove \(name)?", "The connection is disconnected and taken off the list. Its sign-in is kept on this Mac: adding a connection with the same name brings it back.", confirmTitle: "Remove"),
              let cli = tailmixCommand(), let command = try? ConnectionAdmin.removeCommand(cli: cli, name: name)
        else { return }
        runAsAdministrator(command, failureTitle: "Could not remove \(name)")
    }

    /// Switches the use of the tailnet's subnet routes for one connection.
    @objc private func toggleRoutes(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let row = model.profiles.first(where: { $0.name == name }),
              let cli = tailmixCommand(),
              let command = try? ConnectionAdmin.routesCommand(cli: cli, name: name, use: !row.usesRoutes)
        else { return }
        runAsAdministrator(command, failureTitle: "Could not change the routes of \(name)")
    }

    /// Switches the use of the tailnet's DNS names for one connection.
    @objc private func toggleDNS(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let row = model.profiles.first(where: { $0.name == name }),
              let cli = tailmixCommand(),
              let command = try? ConnectionAdmin.dnsCommand(cli: cli, name: name, use: !row.usesDNS)
        else { return }
        runAsAdministrator(command, failureTitle: "Could not change the DNS names of \(name)")
    }

    /// The switch in the header: tailmix as a whole on or off. The operator
    /// may do that without a password; anyone else, and with a service older
    /// than this app, the same goes through the administrator prompt.
    @objc private func toggleRunning() {
        guard !busy, let isOn = model.header.isOn else { return }
        let turnOn = !isOn
        if turnOn {
            let warnings = warningParagraph()
            if !warnings.isEmpty {
                menu.cancelTracking()
                guard confirm("Turn on tailmix?", "tailmix takes over routes and DNS for its connections." + warnings,
                              confirmTitle: "Turn On") else { return }
            }
        }
        busy = true
        rebuildMenu()
        let client = actionClient
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try client.setRunning(turnOn) }
            DispatchQueue.main.async {
                self.busy = false
                if case .failure(let error) = result {
                    self.menu.cancelTracking()
                    let permissionDenied = (error as? APIError)?.isPermissionDenied ?? false
                    let message = "\(error)"
                    RunLoop.main.perform(inModes: [.default]) {
                        MainActor.assumeIsolated {
                            let title = turnOn ? "Could not turn on tailmix" : "Could not pause tailmix"
                            if permissionDenied, let cli = self.tailmixCommand() {
                                self.runAsAdministrator(ConnectionAdmin.runningCommand(cli: cli, on: turnOn), failureTitle: title)
                            } else if !permissionDenied {
                                self.showError(title, TransportError(message))
                            }
                        }
                    }
                }
                self.refreshNow()
                self.rebuildMenu()
            }
        }
    }

    /// The daemon's warnings as a paragraph for a dialog; empty when there are none.
    private func warningParagraph() -> String {
        model.warnings.isEmpty ? "" : "\n\n" + model.warnings.map { "Warning: \($0)" }.joined(separator: "\n")
    }

    // MARK: Service

    /// What "tailmix version" of the installed command says; nil without one.
    private var installedServiceVersion: String?

    private var serviceNeed: ServiceInstaller.Need {
        ServiceInstaller.need(
            bundled: ServiceInstaller.bundledVersion(resources: Bundle.main.resourceURL),
            installed: installedServiceVersion,
            commandExists: FileManager.default.isExecutableFile(atPath: Self.tailmixCommandPath),
            reachable: model.isDaemonReachable)
    }

    private func readInstalledServiceVersion() -> String? {
        let path = Self.tailmixCommandPath
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["version"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ServiceInstaller.parseVersion(String(decoding: data, as: UTF8.self))
    }

    /// Install, Repair or Update, whichever the service on this Mac needs.
    private func addServiceItem() {
        let title: String
        switch serviceNeed {
        case .none: return
        case .install: title = "Install tailmix Service…"
        case .repair: title = "Repair tailmix Service…"
        case .update(_, let bundled): title = "Update tailmix Service to \(bundled)…"
        }
        menu.addItem(.separator())
        menu.addItem(actionItem(title, #selector(installService)))
    }

    @objc private func installService() {
        guard let script = ServiceInstaller.installScript(resources: Bundle.main.resourceURL) else { return }
        let question: (title: String, text: String, button: String)
        switch serviceNeed {
        case .none: return
        case .install:
            question = ("Install the tailmix service?",
                        "tailmix keeps its connections in a background service. Installing it asks for an administrator password once. It starts paused: nothing changes on this Mac until you add a connection.",
                        "Install")
        case .repair:
            question = ("Repair the tailmix service?",
                        "The service is installed but does not answer. It is installed again and started; connections and settings are kept.",
                        "Repair")
        case .update(let installed, let bundled):
            question = ("Update the tailmix service?",
                        "The service runs \(installed), this app carries \(bundled). Connections are interrupted for a few seconds and come back by themselves.",
                        "Update")
        }
        guard confirm(question.title, question.text, confirmTitle: question.button) else { return }
        runAsAdministrator(ServiceInstaller.installCommand(script: script, uid: getuid()),
                           failureTitle: "Could not install the tailmix service")
        installedServiceVersion = readInstalledServiceVersion()
        refreshNow()
        rebuildMenu()
    }

    /// The tailmix command the administrator prompt runs: only the link the
    /// installer puts into a root-owned folder. A copy in a folder the user
    /// can write (Homebrew's, for one) would run as root whatever it is.
    private static let tailmixCommandPath = "/usr/local/bin/tailmix"

    private func tailmixCommand() -> String? {
        let path = Self.tailmixCommandPath
        guard FileManager.default.isExecutableFile(atPath: path) else {
            showError("Could not find the tailmix command", TransportError("Looked for \(path)."))
            return nil
        }
        guard Self.isRootOwned(path) else {
            showError("Could not use the tailmix command",
                      TransportError("\(path) or its folder does not belong to root, so it is not run as administrator."))
            return nil
        }
        return path
    }

    /// Whether the file behind path, and the folder it lies in, belong to root.
    private static func isRootOwned(_ path: String) -> Bool {
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let owners = [path, (path as NSString).deletingLastPathComponent,
                      resolved.path, resolved.deletingLastPathComponent().path].map {
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.ownerAccountID] as? NSNumber
        }
        return owners.allSatisfy { $0?.intValue == 0 }
    }

    /// Runs a tailmix command behind the administrator prompt, then shows the
    /// new state. A cancelled prompt (-128) is not an error.
    private func runAsAdministrator(_ command: String, failureTitle: String) {
        var errorInfo: NSDictionary?
        NSApp.activate(ignoringOtherApps: true)
        NSAppleScript(source: ConnectionAdmin.appleScript(for: command))?.executeAndReturnError(&errorInfo)
        if let errorInfo, (errorInfo[NSAppleScript.errorNumber] as? Int) != -128 {
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "unknown error"
            showError(failureTitle, TransportError(message))
        }
        refreshNow()
        rebuildMenu()
    }

    private func confirm(_ title: String, _ information: String, confirmTitle: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = information
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// A dialog with one labelled text field per entry; nil when cancelled.
    private func promptFields(title: String, information: String, fields: [(label: String, placeholder: String, value: String)],
                              confirmTitle: String) -> [String]? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = information
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "Cancel")

        let width: CGFloat = 320
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        var inputs: [NSTextField] = []
        for field in fields {
            let label = NSTextField(labelWithString: field.label)
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            let input = NSTextField(string: field.value)
            input.placeholderString = field.placeholder
            input.translatesAutoresizingMaskIntoConstraints = false
            input.widthAnchor.constraint(equalToConstant: width).isActive = true
            stack.addArrangedSubview(label)
            stack.addArrangedSubview(input)
            stack.setCustomSpacing(10, after: input)
            inputs.append(input)
        }
        stack.layoutSubtreeIfNeeded()
        // A label, its field and the gap below: never less than that per entry.
        let height = max(stack.fittingSize.height, CGFloat(fields.count) * 50)
        stack.frame = NSRect(origin: .zero, size: NSSize(width: width, height: height))
        alert.accessoryView = stack
        alert.window.initialFirstResponder = inputs.first
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return inputs.map(\.stringValue)
    }

    // MARK: Operator

    private func offerOperator(after description: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Could not \(description)"
        alert.informativeText = "tailmix only accepts changes from root or its operator. Make \(NSUserName()) the operator to connect profiles and choose exit nodes from this menu. You will be asked for an administrator password once."
        alert.addButton(withTitle: "Allow \(NSUserName())")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            authorizeOperator()
        }
    }

    @objc private func authorizeOperator() {
        guard let cli = tailmixCommand() else { return }
        // The command is built from a fixed path and a numeric uid only.
        let command = "'\(cli)' operator set \(currentUID)"
        let source = "do shell script \"\(command)\" with administrator privileges"
        var errorInfo: NSDictionary?
        NSApp.activate(ignoringOtherApps: true)
        NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
        if let errorInfo, (errorInfo[NSAppleScript.errorNumber] as? Int) != -128 {
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "unknown error"
            showError("Could not make \(NSUserName()) the operator", TransportError(message))
        }
        refreshNow()
        rebuildMenu()
    }

    private func showError(_ title: String, _ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = "\(error)"
        alert.runModal()
    }
}
#endif
