import Foundation

/// The tailmix service (tailmixd and the tailmix command) as the app carries
/// it in Contents/Resources/service, and what the app has to do about the
/// one installed on this Mac. Installing runs install-service.sh from there
/// through the administrator prompt.
public enum ServiceInstaller {
    public enum Need: Equatable {
        /// Nothing to do, or this copy of the app carries no service.
        case none
        /// No service on this Mac.
        case install
        /// Installed, but it does not answer.
        case repair
        /// Running in another version than the app carries.
        case update(installed: String, bundled: String)
    }

    /// The version in the app's service folder; nil when the app was built without the service.
    public static func bundledVersion(resources: URL?) -> String? {
        guard let resources,
              let text = try? String(contentsOf: resources.appendingPathComponent("service/VERSION"), encoding: .utf8)
        else { return nil }
        let version = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return version.isEmpty ? nil : version
    }

    /// The installer in the app's service folder; nil when it is missing.
    public static func installScript(resources: URL?) -> String? {
        guard let path = resources?.appendingPathComponent("service/install-service.sh").path,
              FileManager.default.isReadableFile(atPath: path)
        else { return nil }
        return path
    }

    /// The first line of "tailmix version" is "tailmix v1.2.3".
    public static func parseVersion(_ output: String) -> String? {
        let words = output.split(whereSeparator: \.isNewline).first?.split(separator: " ") ?? []
        guard words.count == 2, words[0] == "tailmix" else { return nil }
        return String(words[1])
    }

    public static func need(bundled: String?, installed: String?, commandExists: Bool, reachable: Bool) -> Need {
        guard let bundled else { return .none }
        if !commandExists { return .install }
        if !reachable { return .repair }
        if let installed, installed != bundled { return .update(installed: installed, bundled: bundled) }
        return .none
    }

    /// The script path comes from the app's own bundle, the uid from the system.
    public static func installCommand(script: String, uid: UInt32) -> String {
        "/bin/sh \(ConnectionAdmin.quoted(script)) \(uid)"
    }
}
