import Foundation

/// Who a connection is signed in as and where: what the menu shows under the
/// connection's name and as its picture. The daemon reports it only while the
/// connection runs, so the app remembers the last values per connection.
public struct ConnectionIdentity: Codable, Equatable {
    /// The login name, such as "ada@example.com".
    public var account: String
    /// The login server's host, or "Tailscale" for Tailscale's own.
    public var server: String
    /// The account's picture at its identity provider; empty when it has none.
    public var pictureURL: String

    public init(account: String = "", server: String = "", pictureURL: String = "") {
        self.account = account
        self.server = server
        self.pictureURL = pictureURL
    }

    /// nil while the daemon reports nothing about the signed-in user.
    public init?(_ profile: Profile) {
        guard !profile.loginName.isEmpty || !profile.controlURL.isEmpty else { return nil }
        self.init(account: profile.loginName, server: Self.serverName(profile.controlURL),
                  pictureURL: Self.checkedPictureURL(profile.profilePicURL))
    }

    public var isEmpty: Bool { account.isEmpty && server.isEmpty }

    /// "ada@example.com · vpn.example.com", or the part that is known.
    public var summary: String {
        [account, server].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The host of a login server URL. Tailscale's own server is named, not
    /// shown as a host.
    public static func serverName(_ controlURL: String) -> String {
        guard !controlURL.isEmpty else { return "" }
        guard let host = URLComponents(string: controlURL)?.host, !host.isEmpty else { return controlURL }
        if host == "controlplane.tailscale.com" || host == "login.tailscale.com" { return "Tailscale" }
        if let port = URLComponents(string: controlURL)?.port { return "\(host):\(port)" }
        return host
    }

    /// Pictures are fetched over https only; anything else counts as none.
    public static func checkedPictureURL(_ raw: String) -> String {
        guard let components = URLComponents(string: raw), components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty
        else { return "" }
        return raw
    }

    /// The remembered identities with what the daemon reports now laid over
    /// them; connections that no longer exist are forgotten.
    public static func merged(_ remembered: [String: ConnectionIdentity], with profiles: [Profile]) -> [String: ConnectionIdentity] {
        var result: [String: ConnectionIdentity] = [:]
        for profile in profiles where !profile.id.isEmpty {
            if let live = ConnectionIdentity(profile) {
                result[profile.id] = live
            } else if let known = remembered[profile.id] {
                result[profile.id] = known
            }
        }
        return result
    }
}
