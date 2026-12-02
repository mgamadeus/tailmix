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

/// A connection's own menu. Opening it asks the service for the connection's
/// devices.
private final class ConnectionMenu: NSMenu {
    var connection = ""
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
    private static let identitiesKey = "connectionIdentities"
    private static let badgePerConnectionKey = "BadgePerConnection"
    private static let notifySignInKey = "NotifySignIn"
    private static let safetyCheckKey = "SafetyCheck"
    private static let safetyTurnedOffKey = "SafetyTurnedOffAt"
    private static let safetyReportKey = "SafetyReport"
    private static let setUpDoneKey = "SetUpDone"
    private static let updateLastCheckKey = "UpdateLastCheck"
    private static let backgroundRefreshInterval: TimeInterval = 10
    private static let openMenuRefreshInterval: TimeInterval = 1

    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var timer: Timer?
    private var updateTimer: Timer?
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
    private var shownGlyph: MenuBarGlyph?
    private var shownStyleIsBadges: Bool?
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
    /// The other devices of each connection that is on, as last read. They
    /// are asked for when the connection's menu opens, not with the status.
    private var deviceLists: [String: DeviceList] = [:]
    /// Connections whose devices are being read right now.
    private var deviceReadings: Set<String> = []
    /// Each connection's "Devices" row in the menu as it is built, and
    /// before macOS 14.4 the line below it. An answer fills them in place:
    /// rebuilding the menu would close the submenu they sit in.
    private var devicesRows: [String: (row: NSMenuItem, reason: NSMenuItem?)] = [:]
    private var model = MenuModel.build(snapshot: nil, error: nil, currentUID: "", remembered: nil)
    private let currentUID = String(getuid())
    private let avatars = AvatarStore()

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
        UserDefaults.standard.register(defaults: [Self.notifySignInKey: true, Self.safetyCheckKey: true])
        installMainMenu()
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
        if !model.profiles.isEmpty { UserDefaults.standard.set(true, forKey: Self.setUpDoneKey) }
        let firstStart = model.isDaemonReachable && model.profiles.isEmpty && !UserDefaults.standard.bool(forKey: Self.setUpDoneKey)
        if serviceNeed == .install || firstStart {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.showSetUp() } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.backgroundRefreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshInBackground() }
        }
        // Once a day is enough; the hourly look only finds out whether the day is over.
        checkForUpdate(userAsked: false)
        updateTimer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForUpdate(userAsked: false) }
        }
    }

    /// A development aid: reads the service once, builds the menu as the app
    /// would and says what it holds, without showing anything:
    ///   TAILMIX_MENU_DESCRIBE=1 tailmix.app/Contents/MacOS/TailmixMenu
    /// With TAILMIX_UPDATE_AVAILABLE=v9.9.9 it shows the menu as if that
    /// version had been found; nothing is asked or downloaded.
    func describeMenu() -> String {
        availableUpdate = ProcessInfo.processInfo.environment["TAILMIX_UPDATE_AVAILABLE"]
        UserDefaults.standard.register(defaults: [Self.notifySignInKey: true, Self.safetyCheckKey: true])
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.autoenablesItems = false
        menu.showsStateColumn = false
        installedServiceVersion = readInstalledServiceVersion()
        refreshNow()
        // The devices are read when a connection's menu opens; none opens here.
        let client = readClient
        for row in model.profiles where row.deviceCount != nil {
            deviceLists[row.name] = DeviceList(answer: Result { try client.devices(of: row.name) }, known: nil)
        }
        rebuildMenu()
        func describe(_ menu: NSMenu, indent: String) -> [String] {
            menu.items.flatMap { item -> [String] in
                var text: String
                if item.isSeparatorItem {
                    text = "----"
                } else if let view = item.view {
                    text = "[\(type(of: view))] \(view.accessibilityLabel() ?? "")"
                } else {
                    text = item.title + (item.state == .on ? "  (checked)" : "") + (item.isEnabled ? "" : "  (disabled)")
                    if #available(macOS 14.4, *), let subtitle = item.subtitle, !subtitle.isEmpty {
                        text += "  — \(subtitle)"
                    }
                }
                if item.submenu != nil { text += "  >" }
                return [indent + text] + (item.submenu.map { describe($0, indent: indent + "      ") } ?? [])
            }
        }
        let icon = statusItem.button?.image?.accessibilityDescription ?? "none"
        let update = "update: \(availableUpdate ?? "none"), this app \(appVersion ?? "without a version"), cannot replace itself: \(updateObstacle.map { "\($0)" } ?? "no")"
        let lines = ["icon: \(icon)", "service: \(serviceNeed)", update, "settings: \(settingsState)", "set-up: \(setUpState)"]
        return (lines + describe(menu, indent: "")).joined(separator: "\n")
    }

    /// An app without a Dock icon still needs a main menu: Cut, Copy, Paste
    /// and Close reach a window's text fields through its key equivalents.
    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit tailmix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.mainMenu = main
    }

    // MARK: Signing in

    /// The connection whose sign-in the user asked for (added it, pressed
    /// Sign In, switched it on): its sign-in page opens by itself as soon as
    /// the service has the link, once. The row says so until the connection
    /// is on or the time is up.
    private var pendingSignIn: (name: String, until: Date, opened: Bool, renews: Bool)? {
        didSet { updateSignInTimer() }
    }
    private var signInTimer: Timer?

    /// renews: the connection is on and gets a new sign-in.
    private func expectSignIn(for name: String, within seconds: TimeInterval, renews: Bool = false) {
        pendingSignIn = (name, Date().addingTimeInterval(seconds), false, renews)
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

    private static func signInURL(_ profile: Profile) -> URL? {
        guard !profile.authURL.isEmpty, let url = URL(string: profile.authURL), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    private func followPendingSignIn(_ profiles: [Profile]) {
        guard let pending = pendingSignIn else { return }
        guard Date() < pending.until, let profile = profiles.first(where: { $0.name == pending.name }) else {
            pendingSignIn = nil
            return
        }
        let isOn = profile.runtimeState == "running"
        if !pending.opened {
            if let url = Self.signInURL(profile) {
                pendingSignIn?.opened = true
                NSWorkspace.shared.open(url)
            } else if isOn && !pending.renews {
                // It needed no sign-in.
                pendingSignIn = nil
            }
        } else if isOn && profile.authURL.isEmpty {
            pendingSignIn = nil
        }
    }

    /// The row's "Sign In" and "Open Again" and the menu's "Sign In Again…".
    private func signIn(_ name: String, renews: Bool = false) {
        menu.cancelTracking()
        if !renews, let profile = snapshot?.status.profiles.first(where: { $0.name == name }), let url = Self.signInURL(profile) {
            pendingSignIn = (name, Date().addingTimeInterval(600), true, false)
            NSWorkspace.shared.open(url)
            rebuildModel()
            return
        }
        expectSignIn(for: name, within: 600, renews: renews)
        perform("start the sign-in for \(name)") { client in
            try client.startSignIn(name)
        }
    }

    // MARK: Refreshing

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
            followPendingSignIn(snapshot.status.profiles)
            let merged = ConnectionIdentity.merged(identities, with: snapshot.status.profiles)
            if merged != identities { identities = merged }
            if !snapshot.status.profiles.isEmpty { UserDefaults.standard.set(true, forKey: Self.setUpDoneKey) }
            addWindow?.update(profiles: snapshot.status.profiles)
            checkNewlyConnected(snapshot.status)
        }
        rebuildModel()
        updateWindows()
    }

    /// Builds what the menu shows from the last reading and redraws what changed.
    private func rebuildModel() {
        let next = MenuModel.build(snapshot: snapshot, error: lastError, currentUID: currentUID, remembered: rememberedExitNode,
                                   identities: identities, signingIn: pendingSignIn?.name)
        updateIcon(next)
        // A list belongs to a connection that is on: after it was off,
        // renamed or removed, the list is read again.
        deviceLists = deviceLists.filter { name, _ in next.profiles.contains { $0.name == name && $0.deviceCount != nil } }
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
            if let connection = (menu as? ConnectionMenu)?.connection { readDevices(of: connection) }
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

    /// Connection rows draw their own highlight; redraw them as it moves.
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

    // MARK: The menu bar icon

    private var showsBadgePerConnection: Bool { UserDefaults.standard.bool(forKey: Self.badgePerConnectionKey) }

    /// Updates the status item only when something visible changed. The item
    /// has no tooltip; the image's accessibility description says the state.
    private func updateIcon(_ next: MenuModel, force: Bool = false) {
        guard let button = statusItem.button else { return }
        let appearance = button.effectiveAppearance.name
        let names = next.profiles.map(\.name)
        let badges = showsBadgePerConnection
        guard force || next.icon != shownIcon || next.glyph != shownGlyph || badges != shownStyleIsBadges
                || appearance != shownAppearance || names != shownNames else { return }
        shownIcon = next.icon
        shownGlyph = next.glyph
        shownStyleIsBadges = badges
        shownAppearance = appearance
        shownNames = names
        if case .unavailable = next.icon {
            button.image = symbolImage("exclamationmark.triangle", description: "tailmix is not running")
            button.appearsDisabled = true
            return
        }
        if badges, case .badges(let list) = next.icon, !list.isEmpty {
            button.image = BadgeIcon.image(
                list, appearance: button.effectiveAppearance,
                description: BadgeIcon.accessibilityDescription(list, names: names))
            button.appearsDisabled = false
            return
        }
        button.image = StatusGlyph.image(next.glyph, appearance: button.effectiveAppearance)
        // Thin and pale while nothing is connected.
        button.appearsDisabled = next.glyph == .off
    }

    private func symbolImage(_ symbol: String, description: String) -> NSImage? {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
            ?? NSImage(systemSymbolName: "network", accessibilityDescription: description)
        image?.isTemplate = true
        return image
    }

    // MARK: Building the menu

    /// tailmix is off and may not be turned on: another client is connected.
    private var isBlocked: Bool { model.isPaused && model.otherClientConnected }

    private func rebuildMenu() {
        menu.removeAllItems()
        exitNodeRow = nil
        devicesRows = [:]
        let header = NSMenuItem()
        header.view = MenuHeaderView(
            title: model.header.title, status: busy ? "Working…" : model.header.status,
            isOn: model.header.isOn, isEnabled: !busy && !isBlocked,
            onToggle: { [weak self] in self?.toggleRunning() })
        // An enabled item lets the view take the click on its switch.
        header.isEnabled = model.header.isOn != nil
        menu.addItem(header)
        addNotices()

        if model.isDaemonReachable {
            menu.addItem(.separator())
            if model.profiles.isEmpty {
                let empty = NSMenuItem()
                empty.view = MenuEmptyView(
                    title: "Add your first connection",
                    text: "A connection is one tailnet. You can add several and have them on at the same time.",
                    button: "Add Connection…", isEnabled: !busy,
                    onPress: { [weak self] in self?.showAddConnection() })
                menu.addItem(empty)
            } else {
                addConnections()
                menu.addItem(.separator())
                let add = actionItem("Add Connection…", #selector(showAddConnection))
                add.image = symbolImage("plus", description: "")
                menu.addItem(add)
            }
            if model.exitNode != nil {
                if model.profiles.isEmpty { menu.addItem(.separator()) }
                addExitNodes()
            }
        }

        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit tailmix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        layOutExitNodeValue()
    }

    /// What is in the way, at the top: one sentence each and the one button
    /// that fixes it.
    private func addNotices() {
        func notice(_ title: String, _ text: String, _ button: String?, _ tone: MenuBannerView.Tone, _ action: (() -> Void)? = nil) {
            let item = NSMenuItem()
            item.view = MenuBannerView(title: title, text: text, button: button, tone: tone, isEnabled: !busy, onPress: action)
            menu.addItem(item)
        }
        if let version = availableUpdate {
            if updateObstacle == nil {
                notice("tailmix \(version) is available",
                       "The app downloads it, checks that it comes from the same developer and starts again. Connections stay on.",
                       "Update tailmix", .info) { [weak self] in self?.installAppUpdate() }
            } else {
                notice("tailmix \(version) is available",
                       "This copy of the app cannot replace itself. Download the new version and move it to Applications.",
                       "Download…", .info) { [weak self] in self?.installAppUpdate() }
            }
        }
        switch serviceNeed {
        case .install:
            notice("Background service missing",
                   "tailmix keeps its connections in a background service. Installing it asks for your Mac password once.",
                   "Install Service", .info) { [weak self] in self?.installService() }
        case .repair:
            notice("The background service does not answer",
                   "It is installed again and started. Connections and settings are kept.",
                   "Repair Service", .warning) { [weak self] in self?.installService() }
        // A newer app brings a newer service: its update comes first, so the
        // service is updated, and the password asked for, once.
        case .update where availableUpdate != nil:
            break
        case .update:
            notice("Update ready",
                   "The app was updated; its background service was not yet. Connections pause for a few seconds.",
                   "Update Service", .info) { [weak self] in self?.installService() }
        case .none:
            if !model.isDaemonReachable {
                let words = (lastError.map { $0 is TransportError ? nil : "\($0)" } ?? nil) ?? "This copy of the app carries no service to install."
                notice("The background service is not running", words, nil, .warning)
            }
        }
        guard model.isDaemonReachable else { return }
        if model.needsOperator {
            let who = model.operatorName.map { "Right now only \($0) may." } ?? "Right now nobody may without a password."
            notice("Allow \(NSUserName()) to change tailmix",
                   "One user of this Mac manages the connections without a password. \(who) Your Mac password is needed once.",
                   "Allow \(NSUserName())…", .info) { [weak self] in self?.authorizeOperator() }
        }
        if isBlocked {
            notice("Tailscale is connected",
                   "Two clients at the same time cut the internet connection. Disconnect Tailscale to use tailmix.",
                   "Disconnect Tailscale and Turn On", .warning) { [weak self] in self?.disconnectOtherClient(thenTurnOn: true) }
        } else if model.isPaused, safetyTurnedOffAt != nil {
            notice("tailmix turned itself off",
                   "After it was turned on, this Mac could not reach the internet. It stays off until you turn it on.",
                   "Try Again", .warning) { [weak self] in self?.turnOn() }
        } else if model.isPaused, model.offReason == "other_client" {
            notice("tailmix turned itself off",
                   "Another Tailscale client connected on this Mac. It is disconnected now.",
                   "Turn On", .warning) { [weak self] in self?.turnOn() }
        }
        if !model.isPaused { addWarnings() }
    }

    /// The daemon's warnings, each on its own amber line under the header.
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

    private func picture(for row: ProfileRow) -> NSImage {
        avatars.image(name: row.name, pictureURL: row.identity?.pictureURL ?? "", indicator: row.indicator)
    }

    private func addConnections() {
        for row in model.profiles {
            let name = row.name
            let isEnabled = row.isActionable && !busy
            let accessory: ConnectionRowView.Accessory
            switch row.accessory {
            case .toggle:
                accessory = .toggle(isOn: pendingToggle.flatMap { $0.name == name ? $0.isOn : nil } ?? row.isOn)
            case .signIn:
                accessory = .button(title: "Sign In", isPrimary: true)
            case .openAgain:
                accessory = .button(title: "Open Again", isPrimary: false)
            }
            let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            item.view = ConnectionRowView(
                name: name, stateLine: row.stateLine, stateIsWarning: row.stateIsWarning, picture: picture(for: row),
                accessory: accessory, isEnabled: isEnabled, toolTip: row.errorMessage,
                onAccessory: { [weak self] in self?.rowAccessoryPressed(name) })
            item.submenu = connectionMenu(row)
            menu.addItem(item)
        }
    }

    /// A connection's own menu: who is signed in, what it reaches, and
    /// everything that can be done with it.
    private func connectionMenu(_ row: ProfileRow) -> NSMenu {
        let submenu = ConnectionMenu()
        submenu.connection = row.name
        submenu.delegate = self
        submenu.autoenablesItems = false
        let head = NSMenuItem()
        head.view = ConnectionInfoView(name: row.name, detail: row.identity?.summary ?? "", picture: picture(for: row))
        submenu.addItem(head)
        submenu.addItem(.separator())

        // tailmixd changes a connection only while it is turned on.
        let canChange = row.isActionable
        if !canChange {
            submenu.addItem(infoItem("Turn on tailmix to change this connection", ""))
            submenu.addItem(.separator())
        }
        // The switch again, for the keyboard: Return on the row opens this menu.
        submenu.addItem(actionItem(row.isOn ? "Turn Off" : "Turn On", #selector(toggleProfileItem(_:)), row.name, enabled: canChange))
        var facts: [NSMenuItem] = []
        if let thisMac = row.thisMac { facts.append(infoItem("This Mac", thisMac)) }
        if let count = row.deviceCount { facts += devicesItems(row, count: count) }
        if let location = row.location { facts.append(infoItem("Routes by location", location.summary)) }
        if let message = row.errorMessage {
            let error = infoItem("Problem", Self.truncated(message, limit: 70), valueColor: .systemOrange)
            error.toolTip = message
            facts.append(error)
        }
        if !facts.isEmpty {
            submenu.addItem(.separator())
            facts.forEach(submenu.addItem)
        }
        let locationActions = row.location.map { locationActionItems($0, for: row) } ?? []
        locationActions.forEach(submenu.addItem)

        submenu.addItem(.separator())
        let routes = actionItem("Use This Tailnet’s Routes", #selector(toggleRoutes(_:)), row.name, enabled: canChange)
        routes.state = row.usesRoutes ? .on : .off
        let names = actionItem("Use This Tailnet’s Names", #selector(toggleDNS(_:)), row.name, enabled: canChange)
        names.state = row.usesDNS ? .on : .off
        if #available(macOS 14.4, *) {
            routes.subtitle = "Reach the networks behind its devices"
            names.subtitle = "Its device names resolve on this Mac"
        }
        submenu.addItem(routes)
        submenu.addItem(names)
        lookUpEverythingItems(row, canChange: canChange).forEach(submenu.addItem)
        allTrafficItems(row, canChange: canChange).forEach(submenu.addItem)

        if row.isTailscale {
            submenu.addItem(.separator())
            submenu.addItem(actionItem("Sign In Again…", #selector(signInAgain(_:)), row.name, enabled: canChange && row.isOn))
            submenu.addItem(actionItem("Sign Out…", #selector(signOutConnection(_:)), row.name, enabled: canChange && row.isOn))
        }
        submenu.addItem(.separator())
        submenu.addItem(actionItem("Rename…", #selector(renameConnection(_:)), row.name, enabled: canChange))
        submenu.addItem(actionItem("Remove…", #selector(removeConnection(_:)), row.name, enabled: canChange))
        return submenu
    }

    /// "Devices": how many other devices the tailnet has and, as a submenu,
    /// the devices. The submenu shows what was read last; the service is
    /// asked again each time this connection's menu opens.
    private func devicesItems(_ row: ProfileRow, count: Int) -> [NSMenuItem] {
        let item = NSMenuItem(title: "Devices", action: nil, keyEquivalent: "")
        var reason: NSMenuItem?
        if #unavailable(macOS 14.4) { reason = disabledItem("", indent: 1) }
        devicesRows[row.name] = (item, reason)
        fill((item, reason), with: DevicesItem(count: count, list: deviceLists[row.name] ?? .loading))
        return [item] + (reason.map { [$0] } ?? [])
    }

    private func fill(_ rows: (row: NSMenuItem, reason: NSMenuItem?), with devices: DevicesItem) {
        let item = rows.row
        let font = NSFont.menuFont(ofSize: 0)
        let title = NSMutableAttributedString(string: "Devices", attributes: [.font: font])
        title.append(NSAttributedString(string: "   \(devices.count)", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
        item.title = "Devices: \(devices.count)"
        item.attributedTitle = title
        // Looking is not a change: the row stays usable while tailmix is
        // off or an action runs.
        item.isEnabled = devices.isEnabled
        if #available(macOS 14.4, *) { item.subtitle = devices.detail.isEmpty ? nil : devices.detail }
        rows.reason?.title = devices.detail
        rows.reason?.isHidden = devices.detail.isEmpty
        guard devices.isEnabled else {
            item.submenu = nil
            return
        }
        let submenu = item.submenu ?? NSMenu()
        if item.submenu == nil {
            submenu.delegate = self
            submenu.autoenablesItems = false
            submenu.showsStateColumn = false
            item.submenu = submenu
        }
        submenu.removeAllItems()
        devices.devices.forEach { submenu.addItem(deviceItem($0)) }
        if let note = devices.note { submenu.addItem(disabledItem(note)) }
    }

    /// One device: its short name over its address and whether it is
    /// online; its submenu copies the full name or the address.
    private func deviceItem(_ device: DeviceLine) -> NSMenuItem {
        let item = NSMenuItem(title: device.title, action: nil, keyEquivalent: "")
        if #available(macOS 14.4, *) {
            item.subtitle = device.detail
        } else {
            // No grey line below there: the same words follow the name.
            let font = NSFont.menuFont(ofSize: 0)
            let title = NSMutableAttributedString(string: device.title, attributes: [.font: font])
            title.append(NSAttributedString(string: "   " + device.detail, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            item.attributedTitle = title
        }
        let copy = NSMenu()
        copy.delegate = self
        copy.autoenablesItems = false
        copy.showsStateColumn = false
        copyItems(DeviceLine.copyNameTitle, device.fullName, detail: device.fullName).forEach(copy.addItem)
        copyItems(DeviceLine.copyAddressTitle, device.address, detail: device.copyAddressDetail).forEach(copy.addItem)
        item.submenu = copy
        return item
    }

    /// "Copy …" with what it copies in the grey line; with nothing to copy
    /// it is greyed out and the line says why.
    private func copyItems(_ title: String, _ text: String?, detail: String) -> [NSMenuItem] {
        let item = NSMenuItem(title: title, action: #selector(copyText(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = text
        item.isEnabled = text != nil
        if #available(macOS 14.4, *) {
            item.subtitle = detail
            return [item]
        }
        item.toolTip = detail
        return text == nil ? [item, disabledItem(detail, indent: 1)] : [item]
    }

    @objc private func copyText(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String, !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Asks the service for a connection's devices off the main thread. The
    /// menu shows what it has and takes the answer when it comes, so a slow
    /// service never holds the menu.
    private func readDevices(of name: String) {
        guard model.profiles.contains(where: { $0.name == name && $0.deviceCount != nil }),
              deviceReadings.insert(name).inserted else { return }
        let client = readClient
        DispatchQueue.global(qos: .userInitiated).async {
            let answer = Result { try client.devices(of: name) }
            DispatchQueue.main.async {
                self.deviceReadings.remove(name)
                let next = DeviceList(answer: answer, known: self.deviceLists[name])
                guard next != self.deviceLists[name] else { return }
                self.deviceLists[name] = next
                guard let rows = self.devicesRows[name],
                      let count = self.model.profiles.first(where: { $0.name == name })?.deviceCount else { return }
                self.fill(rows, with: DevicesItem(count: count, list: next))
            }
        }
    }

    /// "Look Up Everything Through This Tailnet": this connection's DNS
    /// servers for the names no tailnet claims. The checkmark is the choice,
    /// the grey line what is in effect. Always there — a tailnet that names
    /// no such servers says so instead of hiding the option.
    private func lookUpEverythingItems(_ row: ProfileRow, canChange: Bool) -> [NSMenuItem] {
        let state = row.lookUpEverything
        let item = actionItem("Look Up Everything Through This Tailnet", #selector(toggleLookUpEverything(_:)), row.name,
                              enabled: canChange && state.isEnabled)
        item.state = state.isOn ? .on : .off
        item.toolTip = state.detail
        if #available(macOS 14.4, *) {
            item.subtitle = state.detail
            return [item]
        }
        return state.detail.isEmpty ? [item] : [item, disabledItem(state.detail, indent: 1)]
    }

    /// "Send All Traffic Through This Tailnet": the exit node, offered where
    /// a person looks for it. Always there — a tailnet without an exit node
    /// says so in the grey line instead of hiding the option.
    private func allTrafficItems(_ row: ProfileRow, canChange: Bool) -> [NSMenuItem] {
        let state = row.allTraffic
        let item = actionItem("Send All Traffic Through This Tailnet", #selector(toggleAllTraffic(_:)), row.name,
                              enabled: canChange && state.isEnabled)
        item.state = state.isOn ? .on : .off
        item.toolTip = state.detail
        if let group = state.choice {
            // Several exit nodes: the item opens the choice, with "Off" first.
            item.action = nil
            let choice = NSMenu()
            choice.delegate = self
            choice.autoenablesItems = false
            let off = NSMenuItem(title: "Off", action: #selector(clearExitNode), keyEquivalent: "")
            off.target = self
            off.state = state.isOn ? .off : .on
            off.isEnabled = state.isOn && canChange && !busy
            choice.addItem(off)
            choice.addItem(.separator())
            addExitNodeChoices(group, to: choice)
            item.submenu = choice
        }
        if #available(macOS 14.4, *) {
            item.subtitle = state.detail
            return [item]
        }
        return state.detail.isEmpty ? [item] : [item, disabledItem(state.detail, indent: 1)]
    }

    /// One tailnet's exit nodes: those without a place first, then a
    /// submenu per country.
    private func addExitNodeChoices(_ group: ExitNodeProfileGroup, to submenu: NSMenu) {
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

    /// A line of a connection's menu that says something: "This Mac" in the
    /// menu's colour, its value in grey. Not clickable.
    private func infoItem(_ title: String, _ value: String, valueColor: NSColor = .secondaryLabelColor) -> NSMenuItem {
        let font = NSFont.menuFont(ofSize: 0)
        let text = NSMutableAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        if !value.isEmpty {
            text.append(NSAttributedString(string: "   " + value, attributes: [.font: font, .foregroundColor: valueColor]))
        }
        let item = NSMenuItem(title: value.isEmpty ? title : "\(title): \(value)", action: nil, keyEquivalent: "")
        // This submenu has checkmarks, so its titles sit past the state column.
        item.view = MenuTextView(text, leadingInset: MenuMetrics.leadingInsetWithStateColumn)
        return item
    }

    private func actionItem(_ title: String, _ action: Selector, _ represented: Any? = nil, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = represented
        item.isEnabled = enabled && !busy
        return item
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
            addExitNodeChoices(group, to: submenu)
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

    // MARK: Actions on connections

    private func rowAccessoryPressed(_ name: String) {
        guard let row = model.profiles.first(where: { $0.name == name }) else { return }
        switch row.accessory {
        case .toggle: toggleProfile(named: name)
        case .signIn, .openAgain: signIn(name)
        }
    }

    @objc private func toggleProfileItem(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        toggleProfile(named: name)
    }

    private func toggleProfile(named name: String) {
        guard !busy, let row = model.profiles.first(where: { $0.name == name }), row.isActionable else { return }
        let connect = !row.isOn
        pendingToggle = (name, connect)
        // Switching on a connection that is not signed in leads to the sign-in.
        if connect { expectSignIn(for: name, within: 120) } else if pendingSignIn?.name == name { pendingSignIn = nil }
        perform(connect ? "turn on \(name)" : "turn off \(name)", checksInternet: connect) { client in
            try client.setProfileConnected(name, connect)
        }
    }

    @objc private func signInAgain(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        signIn(name, renews: true)
    }

    @objc private func signOutConnection(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              confirm("Sign out of \(name)?", "The connection stays in the list. To use it again, sign in again.", confirmTitle: "Sign Out")
        else { return }
        if pendingSignIn?.name == name { pendingSignIn = nil }
        perform("sign out of \(name)") { client in
            try client.signOut(name)
        }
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
                let newName = try ConnectionAdmin.checkedName(values[0])
                if newName == name { return }
                perform("rename \(name)") { client in
                    try client.renameProfile(name, to: newName)
                }
                return
            } catch {
                showError("Check the name", error)
            }
        }
    }

    @objc private func removeConnection(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              confirm("Remove \(name)?", "The connection is turned off and taken off the list. Its sign-in is kept on this Mac: adding a connection with the same name brings it back.", confirmTitle: "Remove")
        else { return }
        if pendingSignIn?.name == name { pendingSignIn = nil }
        // The service keeps a removed connection's choice for every name.
        let holdsBinding = model.profiles.first { $0.name == name }?.lookUpEverything.holdsBinding ?? false
        perform("remove \(name)") { client in
            try client.removeProfile(name, unbindingAllNames: holdsBinding)
        }
    }

    /// Switches the use of the tailnet's subnet routes for one connection.
    @objc private func toggleRoutes(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let row = model.profiles.first(where: { $0.name == name }) else { return }
        let use = !row.usesRoutes
        perform("change the routes of \(name)", checksInternet: use) { client in
            try client.setUsesRoutes(name, use)
        }
    }

    /// Switches the use of the tailnet's DNS names for one connection.
    @objc private func toggleDNS(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let row = model.profiles.first(where: { $0.name == name }) else { return }
        let use = !row.usesDNS
        perform("change the names of \(name)", checksInternet: use) { client in
            try client.setUsesDNS(name, use)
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

    /// Chooses a connection's DNS servers for the names no tailnet claims,
    /// or takes that choice back. Both change who answers every ordinary
    /// name, so both ask the internet before and after.
    @objc private func toggleLookUpEverything(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let state = model.profiles.first(where: { $0.name == name })?.lookUpEverything else { return }
        switch state.click {
        case .nothing:
            return
        case .unbind:
            perform("stop looking up everything through \(name)", checksInternet: true) { client in
                try client.unbindAllNames(from: name)
            }
        case .bind, .move:
            let replace = state.click == .move
            perform("look up everything through \(name)", checksInternet: true) { client in
                try client.bindAllNames(to: name, replace: replace)
            }
        }
    }

    /// Sends all traffic through a connection's one exit node, or stops
    /// sending it there. Turning it on asks the internet before and after.
    @objc private func toggleAllTraffic(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let state = model.profiles.first(where: { $0.name == name })?.allTraffic else { return }
        if state.isOn {
            perform("stop sending all traffic through \(name)") { client in
                try client.clearExitNode()
            }
        } else if let target = state.target {
            perform("send all traffic through \(name)", checksInternet: true) { client in
                try client.setExitNode(profileName: target.profileName, nodeID: target.nodeID)
            }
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

    // MARK: On and off

    /// The switch in the header: tailmix as a whole.
    private func toggleRunning() {
        guard !busy, let isOn = model.header.isOn else { return }
        if isOn {
            pendingSignIn = nil
            perform("turn off tailmix") { client in
                try client.setRunning(false)
            }
        } else {
            turnOn()
        }
    }

    /// Turns tailmix on. The daemon refuses beside another connected
    /// Tailscale client; the menu then shows that with its own button, so
    /// that refusal needs no alert. force is for a user who was told and
    /// insists.
    private func turnOn(force: Bool = false) {
        guard !busy else { return }
        perform("turn on tailmix", checksInternet: true, silentCodes: ["other_client_connected"]) { client in
            try client.setRunning(true, force: force)
        }
    }

    /// Runs a change off the main thread, then refreshes. With
    /// checksInternet the internet is asked before and again after the
    /// change, and tailmix turns itself off if it stopped answering.
    private func perform(_ description: String, checksInternet: Bool = false, silentCodes: Set<String> = [],
                         _ action: @escaping (ControlClient) throws -> Void) {
        guard !busy else { return }
        busy = true
        rebuildMenu()
        let client = actionClient
        let run: (Bool?) -> Void = { reachableBefore in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try action(client) }
                DispatchQueue.main.async {
                    self.busy = false
                    self.pendingToggle = nil
                    switch result {
                    case .success:
                        if let reachableBefore {
                            self.safetyTurnedOffAt = nil
                            if reachableBefore { self.answeredBeforeChangeAt = Date() }
                            self.scheduleSafetyCheck(reachableBefore: reachableBefore, after: description)
                        }
                    case .failure(let error):
                        if !silentCodes.contains((error as? APIError)?.code ?? "") {
                            self.report(error, while: description)
                        }
                    }
                    self.refreshNow()
                    self.rebuildMenu()
                }
            }
        }
        if checksInternet && UserDefaults.standard.bool(forKey: Self.safetyCheckKey) {
            Connectivity.probe { reachable in run(reachable) }
        } else {
            run(nil)
        }
    }

    /// Says what went wrong in words the user can act on. Never on top of an
    /// open menu: the menu is closed first.
    private func report(_ error: Error, while description: String) {
        menu.cancelTracking()
        let words = self.words(for: error)
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated {
                self.showError("Could not \(description)", TransportError(words))
            }
        }
    }

    private func words(for error: Error) -> String {
        guard let api = error as? APIError else {
            return error is TransportError ? "The background service does not answer." : "\(error)"
        }
        switch api.code {
        case "permission_denied":
            if case .update = serviceNeed {
                return "The app is newer than its background service. Choose Update Service at the top of the tailmix menu, then try again."
            }
            return "\(NSUserName()) may not change tailmix yet. Choose Allow \(NSUserName())… at the top of the tailmix menu, then try again."
        case "other_client_connected":
            return "Tailscale is connected on this Mac, and tailmix does not start beside it. Disconnect Tailscale, then try again."
        case "profile_exists":
            return "A connection with this name exists already."
        case "dns_route_binding_conflict", "binding_profile_mismatch":
            return "Another connection was chosen to look up everything in the meantime. Open the menu again and choose there."
        case "http_404", "unsupported":
            if case .update = serviceNeed {
                return "The app is newer than its background service. Choose Update Service at the top of the tailmix menu, then try again."
            }
            return api.description
        default:
            return api.description
        }
    }

    // MARK: The safety net

    private var safetyTurnedOffAt: Date? {
        get { UserDefaults.standard.object(forKey: Self.safetyTurnedOffKey) as? Date }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: Self.safetyTurnedOffKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.safetyTurnedOffKey)
            }
        }
    }
    /// Only the newest change is checked.
    private var safetyGeneration = 0
    /// When the internet last answered right before a change the user asked
    /// for. A sign-in finishes in the browser, later than that change; the
    /// connection that comes on then is checked against this.
    private var answeredBeforeChangeAt: Date?
    /// The connections that were on at the last reading; nil before the first.
    private var connectedBefore: Set<String>?

    /// A connection takes over routes and names when it comes on, which can
    /// be minutes after it was added: at the end of its sign-in. That moment
    /// gets the same check as turning tailmix on.
    private func checkNewlyConnected(_ status: Status) {
        let connected = Set(status.profiles.filter { $0.runtimeState == "running" }.map(\.id))
        defer { connectedBefore = connected }
        guard let before = connectedBefore, status.state != "down" else { return }
        let new = status.profiles.filter { connected.contains($0.id) && !before.contains($0.id) }.map(\.name)
        guard !new.isEmpty, UserDefaults.standard.bool(forKey: Self.safetyCheckKey),
              let answered = answeredBeforeChangeAt, Date().timeIntervalSince(answered) < 900 else { return }
        scheduleSafetyCheck(reachableBefore: true, after: "connect \(new.joined(separator: ", "))")
    }

    /// Ten seconds after a change that can take the internet away, asks
    /// whether it still answers. If it answered before and does not now,
    /// twice in a row, tailmix is turned off; off survives a restart.
    private func scheduleSafetyCheck(reachableBefore: Bool, after description: String) {
        safetyGeneration += 1
        let generation = safetyGeneration
        guard reachableBefore else { return }
        let changedAt = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + SafetyCheck.delay) {
            guard generation == self.safetyGeneration, !self.model.isPaused else { return }
            Connectivity.probe { first in
                if SafetyCheck.verdict(reachableBefore: true, reachableAfter: first) != .turnOff { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    Connectivity.probe { second in
                        guard generation == self.safetyGeneration,
                              SafetyCheck.verdict(reachableBefore: true, reachableAfter: second) == .turnOff else { return }
                        self.turnOffForSafety(changedAt: changedAt, description: description)
                    }
                }
            }
        }
    }

    private func turnOffForSafety(changedAt: Date, description: String) {
        let client = actionClient
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try client.setRunning(false) }
            DispatchQueue.main.async {
                let time = DateFormatter()
                time.dateFormat = "HH:mm:ss"
                var report = "\(time.string(from: changedAt))  \(description.prefix(1).uppercased() + description.dropFirst()). Before it, the internet answered.\n"
                report += "\(time.string(from: Date()))  Two requests, three seconds apart, got no answer (\(Connectivity.targets.joined(separator: ", "))).\n"
                if case .failure(let error) = result {
                    report += "Turning tailmix off failed: \(error)"
                } else {
                    report += "tailmix was turned off."
                    self.safetyTurnedOffAt = Date()
                }
                UserDefaults.standard.set(report, forKey: Self.safetyReportKey)
                self.pendingSignIn = nil
                self.refreshNow()
                self.rebuildMenu()
                self.showSafetyAlert()
            }
        }
    }

    private func showSafetyAlert() {
        afterMenuCloses { self.runSafetyAlert() }
    }

    private func runSafetyAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "tailmix turned itself off"
        alert.informativeText = "After it was turned on, this Mac could not reach the internet. tailmix is off again, and it stays off after a restart. Your normal connection is back.\n\nChecked ten seconds after turning on: the same request that worked before."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Try Again")
        alert.addButton(withTitle: "Show What Happened")
        switch alert.runModal() {
        case .alertSecondButtonReturn:
            turnOn()
        case .alertThirdButtonReturn:
            let details = NSAlert()
            details.messageText = "What happened"
            details.informativeText = UserDefaults.standard.string(forKey: Self.safetyReportKey) ?? "Nothing was recorded."
            details.runModal()
        default:
            break
        }
    }

    // MARK: Another Tailscale client

    /// Disconnects the Tailscale client on this Mac with its own command and
    /// waits until the service no longer sees it.
    private func disconnectOtherClient(thenTurnOn: Bool) {
        guard !busy else { return }
        let commands = OtherTailscaleClient.disconnectCommands { FileManager.default.isExecutableFile(atPath: $0) }
        busy = true
        rebuildMenu()
        let client = readClient
        DispatchQueue.global(qos: .userInitiated).async {
            for command in commands {
                Self.run(command.path, command.arguments, timeout: 8)
            }
            var gone = false
            for _ in 0..<20 {
                if let status = try? client.status(), status.otherClients.isEmpty {
                    gone = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            DispatchQueue.main.async {
                self.busy = false
                self.refreshNow()
                self.rebuildMenu()
                if gone {
                    if thenTurnOn { self.turnOn() }
                    return
                }
                let foundCommand = !commands.isEmpty
                self.afterMenuCloses {
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = "Tailscale is still connected"
                    alert.informativeText = foundCommand
                        ? "tailmix asked Tailscale to disconnect, but it is still connected. Disconnect it in the Tailscale app, then turn tailmix on."
                        : "tailmix found no Tailscale command to disconnect it with. Disconnect it in the Tailscale app, then turn tailmix on."
                    alert.addButton(withTitle: "OK")
                    if thenTurnOn { alert.addButton(withTitle: "Turn On Anyway") }
                    if alert.runModal() == .alertSecondButtonReturn {
                        self.turnOn(force: true)
                    }
                }
            }
        }
    }

    /// Runs a command and waits for it, at most for the time given.
    private nonisolated static func run(_ path: String, _ arguments: [String], timeout: TimeInterval) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        if process.isRunning { process.terminate() }
    }

    // MARK: Windows

    private var addWindow: AddConnectionWindowController?
    private var setUpWindow: SetUpWindowController?
    private var settingsWindow: SettingsWindowController?

    @objc private func showAddConnection() {
        menu.cancelTracking()
        if addWindow == nil {
            addWindow = AddConnectionWindowController(handlers: .init(
                existingNames: { [weak self] in self?.model.profiles.map(\.name) ?? [] },
                add: { [weak self] connection, completion in self?.add(connection, completion: completion) },
                openSignIn: { [weak self] name in self?.signIn(name) },
                discard: { [weak self] name in self?.discard(name) }))
        }
        addWindow?.show()
    }

    /// The work behind "Continue in Browser": the server has to answer as a
    /// login server before anything is created, a tailmix that is off is
    /// turned on, the connection is added, and its sign-in page opens as
    /// soon as the service has the link.
    private func add(_ connection: NewConnection, completion: @escaping (String?) -> Void) {
        LoginServerProbe.check(connection.loginServer) { failure in
            if let failure {
                completion(failure)
                return
            }
            guard !self.busy else {
                completion("tailmix is busy with another change. Try again in a moment.")
                return
            }
            self.busy = true
            self.rebuildMenu()
            let client = self.actionClient
            let wasPaused = self.model.isPaused
            let checks = UserDefaults.standard.bool(forKey: Self.safetyCheckKey)
            let work: (Bool?) -> Void = { reachableBefore in
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result {
                        if wasPaused { try client.setRunning(true) }
                        try client.addProfile(connection)
                    }
                    DispatchQueue.main.async {
                        self.busy = false
                        switch result {
                        case .success:
                            self.expectSignIn(for: connection.name, within: 600)
                            if let reachableBefore {
                                self.safetyTurnedOffAt = nil
                                if reachableBefore { self.answeredBeforeChangeAt = Date() }
                                self.scheduleSafetyCheck(reachableBefore: reachableBefore, after: "add \(connection.name)")
                            }
                            completion(nil)
                        case .failure(let error):
                            completion(self.words(for: error))
                        }
                        self.refreshNow()
                        self.rebuildMenu()
                    }
                }
            }
            if checks { Connectivity.probe { work($0) } } else { work(nil) }
        }
    }

    /// Takes away a connection that was added in the window and whose
    /// sign-in was cancelled.
    private func discard(_ name: String) {
        if pendingSignIn?.name == name { pendingSignIn = nil }
        let client = actionClient
        DispatchQueue.global(qos: .userInitiated).async {
            _ = try? client.removeProfile(name)
            DispatchQueue.main.async {
                self.refreshNow()
                self.rebuildMenu()
            }
        }
    }

    private var setUpState: SetUpState {
        SetUpState(
            serviceReady: model.isDaemonReachable,
            serviceNeedsRepair: !model.isDaemonReachable && FileManager.default.isExecutableFile(atPath: Self.tailmixCommandPath),
            otherClientConnected: model.otherClientConnected,
            hasConnection: !model.profiles.isEmpty)
    }

    private func showSetUp() {
        if setUpWindow == nil {
            setUpWindow = SetUpWindowController(handlers: .init(
                installService: { [weak self] in self?.installService() },
                disconnectOtherClient: { [weak self] in self?.disconnectOtherClient(thenTurnOn: false) },
                addConnection: { [weak self] in self?.showAddConnection() },
                closed: {}))
        }
        setUpWindow?.show(setUpState)
    }

    private var settingsState: SettingsState {
        var state = SettingsState(
            openAtLogin: SMAppService.mainApp.status == .enabled,
            badgePerConnection: showsBadgePerConnection,
            notifySignIn: UserDefaults.standard.bool(forKey: Self.notifySignInKey),
            safetyCheck: UserDefaults.standard.bool(forKey: Self.safetyCheckKey))
        if let version = appVersion {
            if updateObstacle == .notSigned {
                state.appText = "\(version), built on this Mac. It does not update itself."
            } else if let newer = availableUpdate {
                state.appText = "\(version). \(newer) is available."
                state.appButton = updateObstacle == nil ? "Update…" : "Download…"
            } else if updateCheckRunning {
                state.appText = "\(version). Looking for a new version…"
            } else {
                let looked = (UserDefaults.standard.object(forKey: Self.updateLastCheckKey) as? Date).map {
                    " No newer one when it last looked: \(Self.updateCheckFormatter.string(from: $0))."
                } ?? ""
                state.appText = "\(version). It looks for a new version once a day.\(looked)"
                state.appButton = "Check Now"
            }
        } else {
            state.appText = "Built without a version. It does not update itself."
        }
        let carriesService = ServiceInstaller.bundledVersion(resources: Bundle.main.resourceURL) != nil
        switch serviceNeed {
        case .install:
            state.serviceText = "Not installed"
            state.serviceButton = "Install…"
        case .repair:
            state.serviceText = "Installed, but it does not answer"
            state.serviceButton = "Repair…"
        case .update(let installed, let bundled):
            state.serviceText = "Running \(installed); the app carries \(bundled)"
            state.serviceButton = "Update…"
        case .none:
            if model.isDaemonReachable {
                let version = installedServiceVersion.map { " (\($0))" } ?? ""
                state.serviceText = carriesService ? "Running, same version as the app\(version)" : "Running\(version)"
                state.serviceButton = carriesService ? "Repair…" : nil
            } else {
                state.serviceText = "Not running"
            }
        }
        if !model.isDaemonReachable {
            state.managerText = "Known once the service runs."
        } else if model.needsOperator {
            state.managerText = model.operatorName.map { "\($0), without a password. \(NSUserName()) may not yet." }
                ?? "Nobody without a password yet."
            state.managerButton = "Allow \(NSUserName())…"
        } else {
            state.managerText = "You, without a password. Installing and updating ask for it."
        }
        return state
    }

    @objc private func showSettings() {
        menu.cancelTracking()
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(handlers: .init(
                setOpenAtLogin: { [weak self] on in self?.setOpenAtLogin(on) },
                setBadgePerConnection: { [weak self] on in
                    UserDefaults.standard.set(on, forKey: Self.badgePerConnectionKey)
                    if let self { self.updateIcon(self.model, force: true) }
                },
                setNotifySignIn: { on in UserDefaults.standard.set(on, forKey: Self.notifySignInKey) },
                setSafetyCheck: { on in UserDefaults.standard.set(on, forKey: Self.safetyCheckKey) },
                appAction: { [weak self] in
                    guard let self else { return }
                    if self.availableUpdate != nil { self.installAppUpdate() } else { self.checkForUpdate(userAsked: true) }
                },
                serviceAction: { [weak self] in self?.installService(evenIfFine: true) },
                managerAction: { [weak self] in self?.authorizeOperator() }))
        }
        settingsWindow?.show(settingsState)
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            showError("Could not change Open at Login", error)
        }
        updateWindows()
    }

    /// Keeps the open windows in step with the service.
    private func updateWindows() {
        if let setUpWindow, setUpWindow.isVisible {
            setUpWindow.update(setUpState)
            // The first connection is on: the set-up is over.
            if model.profiles.contains(where: { $0.indicator == .connected }) { setUpWindow.close() }
        }
        if let settingsWindow, settingsWindow.isVisible { settingsWindow.update(settingsState) }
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
        guard UserDefaults.standard.bool(forKey: Self.notifySignInKey), let center = notificationCenter else { return }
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

    // MARK: App update

    /// The newer version the releases name, once a look has found one.
    private var availableUpdate: String?
    private var updateCheckRunning = false

    /// The version of this build; the service the app carries is built with it.
    private var appVersion: String? { ServiceInstaller.bundledVersion(resources: Bundle.main.resourceURL) }
    /// The developer team that signed this copy; a download has to come from the same one.
    private lazy var appTeamID: String? = AppUpdateInstaller.teamID(ofApp: Bundle.main.bundleURL)
    private lazy var updateObstacle: AppUpdate.Obstacle? = AppUpdateInstaller.obstacle(installed: Bundle.main.bundleURL)

    private static let updateCheckFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    /// Asks which release is the newest: by itself once a day, and when
    /// Settings asks. A copy built on this Mac never asks.
    private func checkForUpdate(userAsked: Bool) {
        guard let current = appVersion, appTeamID != nil, !updateCheckRunning else { return }
        let lastCheck = UserDefaults.standard.object(forKey: Self.updateLastCheckKey) as? Date
        guard userAsked || AppUpdate.isDue(lastCheck: lastCheck, now: Date()) else { return }
        updateCheckRunning = true
        updateWindows()
        Task {
            var failure: Error?
            do {
                let tag = try await AppUpdateInstaller.latestTag()
                UserDefaults.standard.set(Date(), forKey: Self.updateLastCheckKey)
                availableUpdate = AppUpdate.isNewer(tag, than: current) ? tag : nil
            } catch {
                failure = error
            }
            updateCheckRunning = false
            // Rebuilding would close the submenu being browsed; wait for it.
            if openSubmenus == 0 { rebuildMenu() } else { rebuildPending = true }
            updateWindows()
            if userAsked, let failure { showError("Could not look for a new version", failure) }
        }
    }

    /// Downloads the version found, checks it, puts it in this app's place
    /// and starts it. A copy that cannot replace itself opens the release's
    /// page instead.
    private func installAppUpdate() {
        guard let tag = availableUpdate, !busy else { return }
        guard updateObstacle == nil, let team = appTeamID, let identifier = Bundle.main.bundleIdentifier else {
            menu.cancelTracking()
            NSWorkspace.shared.open(AppUpdate.releasePageURL(tag: tag))
            return
        }
        let installed = Bundle.main.bundleURL
        afterMenuCloses {
            self.busy = true
            self.rebuildMenu()
            Task {
                do {
                    try await AppUpdateInstaller.install(tag: tag, over: installed, teamID: team, bundleIdentifier: identifier)
                    self.startAgain(installed)
                } catch {
                    self.busy = false
                    self.rebuildMenu()
                    self.showError("Could not update tailmix", error)
                }
            }
        }
    }

    /// Starts the app that now lies in this one's place, once this one has quit.
    private func startAgain(_ app: URL) {
        let wait = Process()
        wait.executableURL = URL(fileURLWithPath: "/bin/sh")
        wait.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh",
                          String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? wait.run()
        NSApp.terminate(nil)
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

    /// Installs, repairs or updates the service the app carries, whichever
    /// this Mac needs. The notice or window that leads here has said what
    /// happens; the only question left is the Mac's own password prompt.
    ///
    /// A service that is installed starts every connection again and may
    /// route and resolve differently from the one before, so the internet
    /// is asked before and again after, as for turning tailmix on.
    private func installService(evenIfFine: Bool = false) {
        guard !busy, let script = ServiceInstaller.installScript(resources: Bundle.main.resourceURL) else { return }
        let need = serviceNeed
        if need == .none && !evenIfFine { return }
        let description: String
        switch need {
        case .update: description = "update the background service"
        case .repair: description = "repair the background service"
        case .install, .none: description = "install the background service"
        }
        let install: @MainActor (Bool?) -> Void = { reachableBefore in
            self.busy = false
            let installed = self.runAsAdministrator(ServiceInstaller.installCommand(script: script, uid: getuid()),
                                                    failureTitle: "Could not install the tailmix service")
            self.installedServiceVersion = self.readInstalledServiceVersion()
            self.refreshNow()
            self.rebuildMenu()
            if installed, let reachableBefore {
                if reachableBefore { self.answeredBeforeChangeAt = Date() }
                self.scheduleSafetyCheck(reachableBefore: reachableBefore, after: description)
            }
        }
        guard UserDefaults.standard.bool(forKey: Self.safetyCheckKey) else {
            afterMenuCloses { install(nil) }
            return
        }
        // Asking takes up to four seconds when nothing answers; the
        // password prompt comes after it.
        busy = true
        afterMenuCloses {
            self.rebuildMenu()
            Connectivity.probe { reachable in
                self.afterMenuCloses { install(reachable) }
            }
        }
    }

    /// Runs work that shows a dialog or a password prompt once the menu is
    /// really gone. A button inside the menu is pressed while the menu still
    /// tracks the keyboard; a prompt opened then gets no key at all. The
    /// run loop's default mode comes back only when that tracking has ended.
    private func afterMenuCloses(_ work: @escaping @MainActor () -> Void) {
        menu.cancelTracking()
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { work() }
        }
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
    /// new state. A cancelled prompt (-128) is not an error. Says whether
    /// the command ran through.
    @discardableResult
    private func runAsAdministrator(_ command: String, failureTitle: String) -> Bool {
        var errorInfo: NSDictionary?
        NSApp.activate(ignoringOtherApps: true)
        let script = NSAppleScript(source: ConnectionAdmin.appleScript(for: command))
        script?.executeAndReturnError(&errorInfo)
        if let errorInfo, (errorInfo[NSAppleScript.errorNumber] as? Int) != -128 {
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "unknown error"
            showError(failureTitle, TransportError(message))
        }
        refreshNow()
        rebuildMenu()
        return script != nil && errorInfo == nil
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

    @objc private func authorizeOperator() {
        afterMenuCloses {
            guard let cli = self.tailmixCommand() else { return }
            // The command is built from a fixed path and a numeric uid only.
            self.runAsAdministrator("'\(cli)' operator set \(self.currentUID)",
                                    failureTitle: "Could not allow \(NSUserName()) to change tailmix")
        }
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
