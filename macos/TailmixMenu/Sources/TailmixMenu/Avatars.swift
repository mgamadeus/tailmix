#if canImport(AppKit)
import AppKit
import CryptoKit
import TailmixKit

/// The round picture in front of a connection: the signed-in account's
/// picture when its login server reports one (the Tailscale app shows the
/// same picture), otherwise the connection's initial on a colour. Dimmed
/// while the connection is off; an amber dot when it needs attention.
///
/// Pictures are fetched over https without cookies, kept in memory and in
/// the app's cache folder, and never block the menu: a row shows the initial
/// until the picture has arrived.
@MainActor
final class AvatarStore {
    nonisolated static let maxBytes = 2_000_000
    private static let retryAfter: TimeInterval = 600

    /// Called on the main thread when a picture has arrived.
    var onLoaded: (() -> Void)?

    private var pictures: [String: NSImage] = [:]
    private var loading: Set<String> = []
    private var failedAt: [String: Date] = [:]
    private let session = URLSession(configuration: .ephemeral)

    private let directory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent(Bundle.main.bundleIdentifier ?? "io.github.maisem.tailmix.menu")
            .appendingPathComponent("avatars")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    func image(name: String, pictureURL: String, indicator: ConnectionIndicator) -> NSImage {
        let picture = pictureURL.isEmpty ? nil : picture(pictureURL)
        return Self.compose(picture: picture, name: name, indicator: indicator)
    }

    private func picture(_ urlString: String) -> NSImage? {
        if let known = pictures[urlString] { return known }
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https" else { return nil }
        let file = directory?.appendingPathComponent(
            SHA256.hash(data: Data(urlString.utf8)).map { String(format: "%02x", $0) }.joined())
        if let file, let data = try? Data(contentsOf: file), let image = NSImage(data: data), image.isValid {
            pictures[urlString] = image
            return image
        }
        if loading.contains(urlString) { return nil }
        if let failed = failedAt[urlString], Date().timeIntervalSince(failed) < Self.retryAfter { return nil }
        loading.insert(urlString)
        session.dataTask(with: URLRequest(url: url, timeoutInterval: 10)) { data, response, _ in
            var loaded: Data?
            if (response as? HTTPURLResponse)?.statusCode == 200, let data, data.count <= Self.maxBytes,
               NSImage(data: data)?.isValid == true {
                loaded = data
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.loading.remove(urlString)
                    guard let loaded, let image = NSImage(data: loaded) else {
                        self.failedAt[urlString] = Date()
                        return
                    }
                    self.pictures[urlString] = image
                    if let file { try? loaded.write(to: file, options: .atomic) }
                    self.onLoaded?()
                }
            }
        }.resume()
        return nil
    }

    // MARK: Drawing

    private static let size: CGFloat = 24
    private static let dotDiameter: CGFloat = 8
    private static let palette: [NSColor] = [.systemBlue, .systemIndigo, .systemPurple, .systemPink, .systemTeal, .systemBrown]

    static func compose(picture: NSImage?, name: String, indicator: ConnectionIndicator) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let alpha: CGFloat
            switch indicator {
            case .off: alpha = 0.4
            case .connecting: alpha = 0.7
            case .connected, .attention: alpha = 1
            }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.saveGState()
            context.setAlpha(alpha)
            context.addEllipse(in: rect)
            context.clip()
            if let picture {
                // Fill the circle: scale the shorter side to the diameter.
                let source = picture.size
                let scale = max(rect.width / max(source.width, 1), rect.height / max(source.height, 1))
                let drawn = NSSize(width: source.width * scale, height: source.height * scale)
                picture.draw(in: NSRect(x: rect.midX - drawn.width / 2, y: rect.midY - drawn.height / 2,
                                        width: drawn.width, height: drawn.height),
                             from: .zero, operation: .sourceOver, fraction: alpha)
            } else {
                color(for: name).setFill()
                rect.fill()
                let initial = String(name.prefix(1)).uppercased()
                let text = NSAttributedString(string: initial, attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold), .foregroundColor: NSColor.white,
                ])
                let textSize = text.size()
                text.draw(at: NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2))
            }
            context.restoreGState()
            if indicator == .attention {
                let dot = CGRect(x: rect.maxX - dotDiameter, y: rect.maxY - dotDiameter, width: dotDiameter, height: dotDiameter)
                context.saveGState()
                context.setBlendMode(.destinationOut)
                context.fillEllipse(in: dot.insetBy(dx: -1.5, dy: -1.5))
                context.restoreGState()
                context.setFillColor(NSColor.systemOrange.cgColor)
                context.fillEllipse(in: dot)
            }
            context.endTransparencyLayer()
            return true
        }
        image.accessibilityDescription = name
        return image
    }

    /// The same colour for the same name on every start.
    private static func color(for name: String) -> NSColor {
        let sum = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 9973 }
        return palette[sum % palette.count]
    }
}
#endif
