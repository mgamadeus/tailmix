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
public struct NewConnection: Equatable {
    public var name: String
    /// nil signs in at Tailscale's own coordination server.
    public var loginServer: String?

    public init(name: String, loginServer: String = "") throws {
        self.name = try ConnectionAdmin.checkedName(name)
        self.loginServer = try ConnectionAdmin.checkedLoginServer(loginServer)
    }
}

/// Builds the commands behind the menu's connection management. Adding,
/// renaming, signing out and removing a profile and turning tailmix on or off
/// are root-only in tailmixd, so the app runs the tailmix command with an
/// administrator prompt. Every value that reaches a command line is checked
/// here first and limited to characters a shell never interprets.
public enum ConnectionAdmin {
    /// How long a started sign-in waits in the background for the browser.
    public static let loginWait = "10m"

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

    /// Adds the profile. tailmixd refuses to add one while it is paused, so a
    /// paused tailmix is turned on first. The new connection uses the subnet
    /// routes and the DNS routes its tailnet offers, as the Tailscale app on
    /// a Mac does; a profile added on the command line uses none until told
    /// to. With a login server the sign-in is started there in the
    /// background; without one tailmixd offers the sign-in link by itself.
    public static func addCommand(cli: String, _ connection: NewConnection, tailmixIsPaused: Bool) -> String {
        var steps: [String] = []
        if tailmixIsPaused {
            steps.append("\(quoted(cli)) up")
        }
        steps.append("\(quoted(cli)) profiles add \(connection.name)")
        steps.append("\(quoted(cli)) routes set --profile \(connection.name) --accept-all=true")
        steps.append("\(quoted(cli)) dns routes set --profile \(connection.name) --accept-all=true")
        var command = steps.joined(separator: " && ")
        if let server = connection.loginServer {
            command += " && " + backgroundLogin(cli: cli, name: connection.name, loginServer: server)
        }
        return command
    }

    public static func renameCommand(cli: String, from oldName: String, to newName: String) throws -> String {
        "\(quoted(cli)) profiles rename \(try checkedName(oldName)) \(try checkedName(newName))"
    }

    /// The profile's definition and state directory are kept (no --purge), so
    /// adding the same name again brings the connection back.
    public static func removeCommand(cli: String, name: String) throws -> String {
        "\(quoted(cli)) profiles remove \(try checkedName(name))"
    }

    public static func logoutCommand(cli: String, name: String) throws -> String {
        "\(quoted(cli)) ts --profile \(try checkedName(name)) logout"
    }

    /// Starts a new sign-in for an existing profile; an empty server keeps the
    /// one the profile already uses.
    public static func loginCommand(cli: String, name: String, loginServer: String = "") throws -> String {
        backgroundLogin(cli: cli, name: try checkedName(name), loginServer: try checkedLoginServer(loginServer))
    }

    /// Whether the connection uses the subnet routes its tailnet offers.
    public static func routesCommand(cli: String, name: String, use: Bool) throws -> String {
        "\(quoted(cli)) routes set --profile \(try checkedName(name)) --accept-all=\(use)"
    }

    /// Whether the connection uses the DNS names its tailnet offers.
    public static func dnsCommand(cli: String, name: String, use: Bool) throws -> String {
        "\(quoted(cli)) dns routes set --profile \(try checkedName(name)) --accept-all=\(use)"
    }

    public static func runningCommand(cli: String, on: Bool) -> String {
        "\(quoted(cli)) \(on ? "up" : "down")"
    }

    /// The command as an AppleScript that asks for an administrator password.
    public static func appleScript(for command: String) -> String {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    /// The sign-in waits for the browser, so it must not hold up the prompt:
    /// it runs detached, with its output discarded, and gives up after
    /// loginWait. The menu shows the sign-in link as soon as tailmixd has it.
    private static func backgroundLogin(cli: String, name: String, loginServer: String?) -> String {
        var login = "\(quoted(cli)) ts --profile \(name) login --timeout=\(loginWait)"
        if let loginServer {
            // Quoted: the brackets of an IPv6 address are pattern characters to a shell.
            login += " --login-server=\(quoted(loginServer))"
        }
        return "{ \(login) >/dev/null 2>&1 & }"
    }

    /// Single quotes around a value. The command path is fixed, the login
    /// server is checked before; neither comes unchecked from input.
    private static func quoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
