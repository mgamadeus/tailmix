#if canImport(AppKit)
import AppKit
import TailmixKit

// The app's three windows: adding a connection, the first-start set-up and
// the settings. Each is built in code from the same few parts.

@MainActor
private enum WindowParts {
    static let width: CGFloat = 420
    static let inset: CGFloat = 24

    static func window(title: String, content: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 200),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        setContent(content, of: window)
        window.center()
        return window
    }

    /// Puts content into the window and sizes the window to fit it, keeping
    /// the window's top edge where it is.
    static func setContent(_ content: NSView, of window: NSWindow) {
        let holder = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -inset),
            content.topAnchor.constraint(equalTo: holder.topAnchor, constant: inset - 4),
            content.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -inset + 4),
            content.widthAnchor.constraint(equalToConstant: width - 2 * inset),
        ])
        holder.layoutSubtreeIfNeeded()
        let size = holder.fittingSize
        let top = window.frame.maxY
        window.contentView = holder
        window.setContentSize(size)
        window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
    }

    static func stack(_ views: [NSView], spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        for view in views where !(view is NSButton) && !(view is MarkView) {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    static func heading(_ text: String, size: CGFloat = 17) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: .semibold)
        return label
    }

    static func text(_ text: String, secondary: Bool = true, size: CGFloat = NSFont.smallSystemFontSize + 1) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: size)
        label.textColor = secondary ? .secondaryLabelColor : .labelColor
        label.isSelectable = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }

    static func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text.uppercased())
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    /// Buttons at the right end of a row, the default one last.
    static func buttonRow(_ buttons: [NSButton]) -> NSView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [spacer] + buttons)
        row.orientation = .horizontal
        row.distribution = .fill
        row.spacing = 8
        for button in buttons { button.setContentHuggingPriority(.required, for: .horizontal) }
        return row
    }

    /// Views in the middle of a row.
    static func centered(_ views: [NSView]) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        for view in views { row.addView(view, in: .center) }
        return row
    }

    /// A view indented under a radio button or checkbox.
    static func indented(_ view: NSView, by indent: CGFloat = 20) -> NSView {
        let holder = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: indent),
            view.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            view.topAnchor.constraint(equalTo: holder.topAnchor),
            view.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
        ])
        return holder
    }

    static func show(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// The round mark of a step: its number, or a tick once it is done.
private final class MarkView: NSView {
    private let number: Int
    private let isDone: Bool

    init(number: Int, isDone: Bool) {
        self.number = number
        self.isDone = isDone
        super.init(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        widthAnchor.constraint(equalToConstant: 24).isActive = true
        heightAnchor.constraint(equalToConstant: 24).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(isDone ? "Done" : "Step \(number)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        (isDone ? NSColor.systemGreen : NSColor.labelColor.withAlphaComponent(0.1)).setFill()
        NSBezierPath(ovalIn: bounds).fill()
        if isDone {
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: 6.5, y: 12))
            tick.line(to: NSPoint(x: 10.5, y: 8))
            tick.line(to: NSPoint(x: 17.5, y: 16))
            tick.lineWidth = 2
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            NSColor.white.setStroke()
            tick.stroke()
        } else {
            let text = NSAttributedString(string: String(number), attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor,
            ])
            let size = text.size()
            text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
        }
    }
}

// MARK: - Add Connection

/// One window for a new connection: where to sign in, a name that is already
/// filled in, then the browser. While the sign-in runs it waits and closes by
/// itself when the connection is on.
@MainActor
final class AddConnectionWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    struct Handlers {
        var existingNames: () -> [String]
        /// Checks the server, turns tailmix on when it is off and adds the
        /// connection. Answers with nil, or with what stopped it.
        var add: (NewConnection, @escaping (String?) -> Void) -> Void
        /// Opens the connection's sign-in page again.
        var openSignIn: (String) -> Void
        /// Takes an added connection away again whose sign-in was cancelled.
        var discard: (String) -> Void
    }

    private let handlers: Handlers
    private var window: NSWindow?
    private var tailscaleChoice: NSButton!
    private var ownServerChoice: NSButton!
    private var serverBlock: NSView!
    private var serverField: NSTextField!
    private var nameField: NSTextField!
    private var errorLabel: NSTextField!
    private var continueButton: NSButton!
    private var cancelButton: NSButton!
    private var waitingText: NSTextField?
    private var openAgainButton: NSButton?
    /// The name was typed by the user, so it is no longer filled in.
    private var nameWasEdited = false
    private var isWorking = false
    /// The connection that was added and waits for its sign-in.
    private(set) var pendingName: String?
    private var pendingServer = ""

    init(handlers: Handlers) {
        self.handlers = handlers
    }

    func show() {
        if window == nil {
            let window = WindowParts.window(title: "Add Connection", content: formView())
            window.delegate = self
            self.window = window
            fillInName()
        }
        WindowParts.show(window)
        if pendingName == nil { window?.makeFirstResponder(ownServerChoice.state == .on ? serverField : nameField) }
    }

    var isVisible: Bool { window?.isVisible ?? false }

    // MARK: The form

    private func formView() -> NSView {
        tailscaleChoice = NSButton(radioButtonWithTitle: "Tailscale", target: self, action: #selector(choiceChanged))
        ownServerChoice = NSButton(radioButtonWithTitle: "My own server", target: self, action: #selector(choiceChanged))
        tailscaleChoice.state = .on
        let choices = NSView()
        let tailscaleHint = WindowParts.text("A tailnet at tailscale.com")
        let ownHint = WindowParts.text("Headscale or another login server")
        serverField = NSTextField(string: "")
        serverField.placeholderString = "https://vpn.example.com"
        serverField.delegate = self
        serverField.setAccessibilityLabel("Server address")
        let serverHint = WindowParts.text("Checked before anything is created: the server has to answer.")
        serverBlock = WindowParts.indented(WindowParts.stack([serverField, serverHint], spacing: 4))
        serverBlock.isHidden = true
        let choiceStack = WindowParts.stack([
            tailscaleChoice, WindowParts.indented(tailscaleHint),
            ownServerChoice, WindowParts.indented(ownHint), serverBlock,
        ], spacing: 4)
        choiceStack.setCustomSpacing(12, after: choiceStack.arrangedSubviews[1])
        choiceStack.setCustomSpacing(8, after: choiceStack.arrangedSubviews[3])
        // The two radio buttons form a group by sharing a superview and an action.
        choiceStack.translatesAutoresizingMaskIntoConstraints = false
        choices.addSubview(choiceStack)
        NSLayoutConstraint.activate([
            choiceStack.leadingAnchor.constraint(equalTo: choices.leadingAnchor),
            choiceStack.trailingAnchor.constraint(equalTo: choices.trailingAnchor),
            choiceStack.topAnchor.constraint(equalTo: choices.topAnchor),
            choiceStack.bottomAnchor.constraint(equalTo: choices.bottomAnchor),
        ])

        let nameLabel = NSTextField(labelWithString: "Name")
        nameLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1, weight: .semibold)
        nameField = NSTextField(string: "")
        nameField.delegate = self
        nameField.setAccessibilityLabel("Name")
        let nameHint = WindowParts.text("Shown in the menu. You can change it later.")
        let nameBlock = WindowParts.stack([nameLabel, nameField, nameHint], spacing: 4)

        errorLabel = WindowParts.text("", secondary: false)
        errorLabel.textColor = .systemRed
        errorLabel.isHidden = true

        cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancelButton.keyEquivalent = "\u{1b}"
        continueButton = NSButton(title: "Continue in Browser", target: self, action: #selector(continueInBrowser))
        continueButton.keyEquivalent = "\r"

        let stack = WindowParts.stack([
            WindowParts.heading("Where do you sign in?"), choices, nameBlock, errorLabel,
            WindowParts.buttonRow([cancelButton, continueButton]),
        ], spacing: 14)
        return stack
    }

    private var chosenServer: String? {
        ownServerChoice.state == .on ? serverField.stringValue : nil
    }

    private func fillInName() {
        guard !nameWasEdited else { return }
        var server = chosenServer?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let typed = server, !typed.isEmpty, !typed.contains("://") { server = "https://" + typed }
        if server?.isEmpty == true { server = "https://" }
        nameField.stringValue = ConnectionNaming.suggestedName(loginServer: server, existing: handlers.existingNames())
    }

    @objc private func choiceChanged() {
        serverBlock.isHidden = ownServerChoice.state != .on
        showError(nil)
        fillInName()
        resize()
        if ownServerChoice.state == .on { window?.makeFirstResponder(serverField) }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === nameField {
            nameWasEdited = !nameField.stringValue.isEmpty
        } else if field === serverField {
            fillInName()
        }
        if !errorLabel.isHidden { showError(nil) }
    }

    private func showError(_ message: String?) {
        errorLabel.stringValue = message ?? ""
        errorLabel.isHidden = message == nil
        resize()
    }

    private func resize() {
        guard let window, let holder = window.contentView else { return }
        holder.layoutSubtreeIfNeeded()
        let top = window.frame.maxY
        window.setContentSize(holder.fittingSize)
        window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
    }

    private func setWorking(_ working: Bool) {
        isWorking = working
        continueButton.isEnabled = !working
        continueButton.title = working ? "Checking…" : "Continue in Browser"
        for control in [tailscaleChoice, ownServerChoice] { control?.isEnabled = !working }
        for field in [serverField, nameField] { field?.isEnabled = !working }
    }

    @objc private func continueInBrowser() {
        guard !isWorking else { return }
        var server = chosenServer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if ownServerChoice.state == .on {
            guard !server.isEmpty else {
                showError("Enter the address of your login server, such as https://vpn.example.com.")
                return
            }
            // A bare host is meant as https.
            if !server.contains("://") { server = "https://" + server }
        }
        let connection: NewConnection
        do {
            connection = try NewConnection(name: nameField.stringValue, loginServer: server)
        } catch {
            showError("\(error)")
            return
        }
        if handlers.existingNames().contains(where: { $0.lowercased() == connection.name.lowercased() }) {
            showError("A connection named \(connection.name) exists already. Choose another name.")
            return
        }
        showError(nil)
        setWorking(true)
        handlers.add(connection) { [weak self] failure in
            guard let self else { return }
            self.setWorking(false)
            if let failure {
                self.showError(failure)
            } else {
                self.pendingName = connection.name
                self.pendingServer = connection.loginServer.map(ConnectionIdentity.serverName) ?? "Tailscale"
                self.showWaiting()
            }
        }
    }

    // MARK: Waiting for the sign-in

    private func showWaiting() {
        guard let window, pendingName != nil else { return }
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.startAnimation(nil)
        let title = WindowParts.heading("Finish signing in in your browser")
        title.alignment = .center
        let text = WindowParts.text("Preparing the sign-in page of \(pendingServer)…", size: NSFont.systemFontSize)
        text.alignment = .center
        waitingText = text
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let again = NSButton(title: "Open Browser Again", target: self, action: #selector(openAgain))
        again.isEnabled = false
        openAgainButton = again
        let stack = WindowParts.stack([
            WindowParts.centered([spinner]), title, text, WindowParts.centered([cancel, again]),
        ], spacing: 14)
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 0, bottom: 0, right: 0)
        WindowParts.setContent(stack, of: window)
    }

    /// Called with every reading of the service: follows the sign-in of the
    /// connection that was added, and closes the window once it is on.
    func update(profiles: [Profile]) {
        guard let name = pendingName else { return }
        guard let profile = profiles.first(where: { $0.name == name }) else { return }
        if profile.runtimeState == "running" {
            pendingName = nil
            close()
        } else if profile.runtimeState == "needs-login", !profile.authURL.isEmpty {
            waitingText?.stringValue = "The sign-in page of \(pendingServer) is open. When you are signed in, this window closes by itself and \(name) appears in the menu, switched on."
            openAgainButton?.isEnabled = true
            window?.contentView?.layoutSubtreeIfNeeded()
        } else if !profile.lastError.isEmpty {
            waitingText?.stringValue = "\(name) reports a problem: \(profile.lastError)"
        }
    }

    @objc private func openAgain() {
        if let name = pendingName { handlers.openSignIn(name) }
    }

    @objc private func cancel() {
        if let name = pendingName {
            pendingName = nil
            handlers.discard(name)
        }
        close()
    }

    private func close() {
        window?.delegate = nil
        window?.close()
        window = nil
        waitingText = nil
        openAgainButton = nil
        nameWasEdited = false
        isWorking = false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        cancel()
        return false
    }

    /// The content view, for the development preview.
    func previewViews() -> [NSView] {
        let form = WindowParts.window(title: "Add Connection", content: formView())
        ownServerChoice.state = .on
        tailscaleChoice.state = .off
        serverBlock.isHidden = false
        serverField.stringValue = "https://vpn.example.com"
        nameField.stringValue = "Example"
        form.contentView?.layoutSubtreeIfNeeded()
        form.setContentSize(form.contentView?.fittingSize ?? .zero)
        window = WindowParts.window(title: "Add Connection", content: NSView())
        pendingName = "Example"
        pendingServer = "vpn.example.com"
        showWaiting()
        update(profiles: [Profile(name: "Example", enabled: true, runtimeState: "needs-login", authURL: "https://vpn.example.com/a")])
        return [form.contentView, window?.contentView].compactMap { $0 }
    }
}

// MARK: - Set-up

/// What the first-start window shows.
struct SetUpState: Equatable {
    /// The service is installed and answers.
    var serviceReady = false
    /// The service is installed but does not answer.
    var serviceNeedsRepair = false
    var otherClientConnected = false
    var hasConnection = false
}

/// The first start: three steps, each with the one button it needs. No step
/// asks for a terminal.
@MainActor
final class SetUpWindowController: NSObject, NSWindowDelegate {
    struct Handlers {
        var installService: () -> Void
        var disconnectOtherClient: () -> Void
        var addConnection: () -> Void
        var closed: () -> Void
    }

    private let handlers: Handlers
    private var window: NSWindow?
    private var state = SetUpState()

    init(handlers: Handlers) {
        self.handlers = handlers
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func show(_ state: SetUpState) {
        self.state = state
        if window == nil {
            let window = WindowParts.window(title: "tailmix", content: content())
            window.delegate = self
            self.window = window
        }
        WindowParts.show(window)
    }

    func update(_ next: SetUpState) {
        guard let window, next != state else { return }
        state = next
        WindowParts.setContent(content(), of: window)
    }

    func close() {
        window?.delegate = nil
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        handlers.closed()
    }

    private func content() -> NSView {
        var steps: [NSView] = [WindowParts.heading("Set up tailmix", size: 20)]
        if state.serviceReady {
            steps.append(step(1, "Background service installed", "It keeps your connections running.", done: true))
        } else if state.serviceNeedsRepair {
            steps.append(step(1, "The background service does not answer",
                              "It is installed again and started. Your Mac password is needed for that.",
                              button: ("Repair…", #selector(installService))))
        } else {
            steps.append(step(1, "Install the background service",
                              "It keeps your connections running. Your Mac password is needed once; nothing changes on this Mac until you add a connection.",
                              button: ("Install…", #selector(installService))))
        }
        if !state.serviceReady {
            steps.append(step(2, "Other Tailscale clients", "Checked once the service runs.", disabled: true))
        } else if state.otherClientConnected {
            steps.append(step(2, "Tailscale is connected on this Mac",
                              "Two clients at the same time cut the internet connection. tailmix takes over the tailnets you add here.",
                              button: ("Disconnect Tailscale", #selector(disconnectOtherClient))))
        } else {
            steps.append(step(2, "No other Tailscale client is connected", "tailmix does not start beside one.", done: true))
        }
        let canAdd = state.serviceReady && !state.otherClientConnected
        if state.hasConnection {
            steps.append(step(3, "First connection added", "You find it in the menu bar.", done: true))
        } else {
            steps.append(step(3, "Add your first connection", "Sign in to a tailnet in your browser.",
                              button: ("Add Connection…", #selector(addConnection)), disabled: !canAdd))
        }
        return WindowParts.stack(steps, spacing: 18)
    }

    private func step(_ number: Int, _ title: String, _ text: String, button: (String, Selector)? = nil,
                      done: Bool = false, disabled: Bool = false) -> NSView {
        let titleLabel = WindowParts.text(title, secondary: false, size: NSFont.systemFontSize)
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let textLabel = WindowParts.text(text)
        let texts = WindowParts.stack([titleLabel, textLabel], spacing: 3)
        texts.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var views: [NSView] = [MarkView(number: number, isDone: done), texts]
        if let button {
            let control = NSButton(title: button.0, target: self, action: button.1)
            control.isEnabled = !disabled
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
            views.append(control)
        }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.distribution = .fill
        row.alignment = .top
        row.spacing = 12
        row.alphaValue = disabled ? 0.5 : 1
        return row
    }

    @objc private func installService() { handlers.installService() }
    @objc private func disconnectOtherClient() { handlers.disconnectOtherClient() }
    @objc private func addConnection() { handlers.addConnection() }

    func previewViews() -> [NSView] {
        state = SetUpState(serviceReady: true, otherClientConnected: true)
        let window = WindowParts.window(title: "tailmix", content: content())
        return [window.contentView].compactMap { $0 }
    }
}

// MARK: - Settings

/// What the settings window shows.
struct SettingsState: Equatable {
    var openAtLogin = false
    var badgePerConnection = false
    var notifySignIn = true
    var safetyCheck = true
    var appText = ""
    /// nil hides the button.
    var appButton: String?
    var serviceText = ""
    /// nil hides the button.
    var serviceButton: String?
    var managerText = ""
    var managerButton: String?
}

/// Settings as a window with words: what each switch does stands under it.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    struct Handlers {
        var setOpenAtLogin: (Bool) -> Void
        var setBadgePerConnection: (Bool) -> Void
        var setNotifySignIn: (Bool) -> Void
        var setSafetyCheck: (Bool) -> Void
        var appAction: () -> Void
        var serviceAction: () -> Void
        var managerAction: () -> Void
    }

    private let handlers: Handlers
    private var window: NSWindow?
    private var state = SettingsState()

    init(handlers: Handlers) {
        self.handlers = handlers
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func show(_ state: SettingsState) {
        self.state = state
        if let window {
            WindowParts.setContent(content(), of: window)
        } else {
            let window = WindowParts.window(title: "tailmix Settings", content: content())
            window.delegate = self
            self.window = window
        }
        WindowParts.show(window)
    }

    func update(_ next: SettingsState) {
        guard let window, next != state else { return }
        state = next
        WindowParts.setContent(content(), of: window)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }

    private func content() -> NSView {
        WindowParts.stack([
            WindowParts.sectionTitle("General"),
            check("Open tailmix at login", "The connections that were on come back on.",
                  state.openAtLogin, #selector(toggleOpenAtLogin(_:))),
            check("Show one badge per connection in the menu bar", "Instead of the single icon.",
                  state.badgePerConnection, #selector(toggleBadge(_:))),
            check("Tell me when a connection needs a sign-in", "A notification that opens the sign-in page.",
                  state.notifySignIn, #selector(toggleNotify(_:))),
            WindowParts.sectionTitle("Safety"),
            check("Turn off again when the internet stops working",
                  "Checked ten seconds after tailmix or a connection is turned on.",
                  state.safetyCheck, #selector(toggleSafety(_:))),
            WindowParts.sectionTitle("Version"),
            value("This app", state.appText, state.appButton, #selector(appAction)),
            WindowParts.sectionTitle("Service"),
            value("Background service", state.serviceText, state.serviceButton, #selector(serviceAction)),
            value("Who manages connections", state.managerText, state.managerButton, #selector(managerAction)),
        ], spacing: 12)
    }

    private func check(_ title: String, _ text: String, _ isOn: Bool, _ action: Selector) -> NSView {
        let box = NSButton(checkboxWithTitle: title, target: self, action: action)
        box.state = isOn ? .on : .off
        return WindowParts.stack([box, WindowParts.indented(WindowParts.text(text))], spacing: 2)
    }

    private func value(_ title: String, _ text: String, _ button: String?, _ action: Selector) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        let texts = WindowParts.stack([titleLabel, WindowParts.text(text)], spacing: 2)
        texts.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var views: [NSView] = [texts]
        if let button {
            let control = NSButton(title: button, target: self, action: action)
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
            views.append(control)
        }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.distribution = .fill
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    @objc private func toggleOpenAtLogin(_ sender: NSButton) { handlers.setOpenAtLogin(sender.state == .on) }
    @objc private func toggleBadge(_ sender: NSButton) { handlers.setBadgePerConnection(sender.state == .on) }
    @objc private func toggleNotify(_ sender: NSButton) { handlers.setNotifySignIn(sender.state == .on) }
    @objc private func toggleSafety(_ sender: NSButton) { handlers.setSafetyCheck(sender.state == .on) }
    @objc private func appAction() { handlers.appAction() }
    @objc private func serviceAction() { handlers.serviceAction() }
    @objc private func managerAction() { handlers.managerAction() }

    func previewViews() -> [NSView] {
        state = SettingsState(openAtLogin: true, appText: "v0.2.0. It looks for a new version once a day.", appButton: "Check Now",
                              serviceText: "Running, same version as the app (v0.2.0)", serviceButton: "Repair…",
                              managerText: "You, without a password. Installing and updating ask for it.")
        let window = WindowParts.window(title: "tailmix Settings", content: content())
        return [window.contentView].compactMap { $0 }
    }
}
#endif
