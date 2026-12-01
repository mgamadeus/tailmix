import Foundation

/// The name the "Add Connection" window fills in, so adding needs one
/// decision (where to sign in) and no typing beyond the server's address.
public enum ConnectionNaming {
    /// Second-level labels that are part of a country's suffix, not a name.
    private static let genericLabels: Set<String> = ["co", "com", "org", "net", "ac", "gov", "edu"]

    /// "Tailscale" for Tailscale's own server; otherwise the name in the
    /// server's host: "https://vpn.example.com" gives "Example". A name that
    /// is taken gets a number: "Example-2".
    public static func suggestedName(loginServer: String?, existing: [String]) -> String {
        var base = "Tailscale"
        if let loginServer {
            base = name(fromHost: URLComponents(string: loginServer)?.host ?? "") ?? "Tailnet"
        }
        let taken = Set(existing.map { $0.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        var number = 2
        while taken.contains("\(base)-\(number)".lowercased()) { number += 1 }
        return "\(base)-\(number)"
    }

    static func name(fromHost host: String) -> String? {
        // An address has no name in it.
        if host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) { return nil }
        var labels = host.lowercased().split(separator: ".").map(String.init)
        guard !labels.isEmpty else { return nil }
        if labels.count >= 2 { labels.removeLast() }
        if labels.count >= 2, let last = labels.last, genericLabels.contains(last) { labels.removeLast() }
        guard let label = labels.last else { return nil }
        let allowed = label.unicodeScalars.filter {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_"
        }
        let cleaned = String(String.UnicodeScalarView(allowed)).trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(1).uppercased() + cleaned.dropFirst()).prefix(64).description
    }
}

/// Asks a login server whether it is one, before a connection is created for
/// it: every Tailscale-compatible coordination server (Headscale included)
/// publishes its key at /key.
public enum LoginServerCheck {
    /// The capability version sent with the question: the one tailmixd's own
    /// Tailscale engine speaks (tailcfg.CurrentCapabilityVersion; a Go test
    /// keeps the two equal). A server refuses versions older than it still
    /// supports — Headscale 0.29 answers 400 below 113 — and a server that
    /// refuses this one could not be joined either.
    static let capabilityVersion = 148

    public static func keyURL(_ loginServer: String) -> URL? {
        guard var components = URLComponents(string: loginServer), components.host?.isEmpty == false else { return nil }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path + "/key"
        components.queryItems = [URLQueryItem(name: "v", value: String(capabilityVersion))]
        return components.url
    }

    /// A login server answers 200 with its public key ("mkey:…").
    public static func isLoginServer(status: Int, body: Data) -> Bool {
        status == 200 && String(decoding: body.prefix(4096), as: UTF8.self).contains("mkey:")
    }
}

/// The check after tailmix or a connection is turned on: when the internet
/// answered before and does not answer after, tailmix turns itself off again.
public enum SafetyCheck {
    public enum Verdict: Equatable {
        case fine
        /// The internet was reachable before and is not now.
        case turnOff
        /// It was not reachable before either: nothing to conclude.
        case unknown
    }

    /// How long after turning on the internet is asked again.
    public static let delay: TimeInterval = 10

    public static func verdict(reachableBefore: Bool, reachableAfter: Bool) -> Verdict {
        if !reachableBefore { return .unknown }
        return reachableAfter ? .fine : .turnOff
    }
}

/// Another Tailscale client on this Mac. tailmix does not run beside one
/// that is connected; the app offers to disconnect it.
public enum OtherTailscaleClient {
    /// The Tailscale command of each way Tailscale is installed on a Mac: in
    /// the app (App Store and standalone), and next to a tailscaled.
    static let commandPaths = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/usr/local/bin/tailscale",
        "/opt/homebrew/bin/tailscale",
    ]

    /// "tailscale down" for every Tailscale command found: it disconnects
    /// and keeps the client disconnected, which stopping its VPN service in
    /// macOS does not (VPN On Demand starts that again).
    public static func disconnectCommands(isExecutable: (String) -> Bool) -> [(path: String, arguments: [String])] {
        commandPaths.filter(isExecutable).map { ($0, ["down"]) }
    }
}
