#if canImport(AppKit)
import AppKit

// Top-level code runs on the main thread; AppDelegate is @MainActor.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    if let path = ProcessInfo.processInfo.environment["TAILMIX_MENU_PREVIEW"], !path.isEmpty {
        // A development aid: draw the menu's views into a picture and quit.
        exit(MenuPreview.render(to: path) ? 0 : 1)
    }
    if ProcessInfo.processInfo.environment["TAILMIX_MENU_DESCRIBE"] != nil {
        // A development aid: say what the menu would hold right now and quit.
        print(AppDelegate().describeMenu())
        exit(0)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
#else
print("TailmixMenu is a macOS menu bar app.")
#endif
