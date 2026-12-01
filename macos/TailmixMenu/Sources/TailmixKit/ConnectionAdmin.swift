import Foundation

/// Why a value typed into one of the menu's connection dialogs was refused.
public struct ConnectionInputError: Error, Equatable, CustomStringConvertible {
    public var description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// A new connection as typed into "Add Connection…": a profile name and,
/// for a tailnet with its own coordination server (for example Headscale),
/// that server's URL.
public struct NewConnection: Equatable, Sendable {
    public var name: String
    /// nil signs in at Tailscale's own coordination server.
    public var loginServer: String?

    public init(name: String, loginServer: String = "") throws {
        self.name = try ConnectionAdmin.checkedName(name)
        self.loginServer = try ConnectionAdmin.checkedLoginServer(loginServer)
    }
}

/// Checks what is typed into the app's connection windows before it reaches
/// tailmixd, with tailmixd's own rules, so a refusal comes with words a user
/// can act on. Also wraps the few commands that still run behind the
/// administrator prompt (installing the service, naming the operator).
public enum ConnectionAdmin {
    /// tailmixd's own rule (validProfileName): letters, digits and, after the
    /// first character, "-", "_" and "."; at most 64 characters.
    public static func checkedName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ConnectionInputError("Enter a name for the connection.") }
        guard name.count <= 64 else { throw ConnectionInputError("The name can have at most 64 characters.") }
        for (index, scalar) in name.unicodeScalars.enumerated() {
            let isLetterOrDigit = ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
            let isJoiner = index > 0 && (scalar == "-" || scalar == "_" || scalar == ".")
            guard isLetterOrDigit || isJoiner else {
                throw ConnectionInputError(
                    "Use only letters, digits, \"-\", \"_\" and \".\" in the name, and start with a letter or digit.")
            }
        }
        return name
    }

    /// An empty value means Tailscale's own server. Anything else must be an
    /// http(s) URL made of host, port and path characters only.
    public static func checkedLoginServer(_ raw: String) throws -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let refusal = ConnectionInputError(
            "Enter the login server as a URL such as https://headscale.example.com, or leave the field empty for Tailscale.")
        guard value.count <= 255, let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil, components.query == nil, components.fragment == nil
        else { throw refusal }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_:/[]")
        guard value.unicodeScalars.allSatisfy(allowed.contains) else { throw refusal }
        return value
    }

    /// The command as an AppleScript that asks for an administrator password.
    public static func appleScript(for command: String) -> String {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    /// Single quotes around a value for a shell command line.
    static func quoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
