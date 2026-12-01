import Foundation

/// How the app finds a newer version of itself and what makes a download
/// trustworthy. Releases live on GitHub; trust comes from the signature: a
/// download is taken only when the same Apple developer team signed it as the
/// running app and Apple's notary service has checked it.
public enum AppUpdate {
    /// GitHub answers this address with a redirect to the page of the newest
    /// release. Its API answers the same question, but allows one public
    /// address 60 requests an hour, and an office shares one address.
    public static let latestReleaseURL = URL(string: "https://github.com/mgamadeus/tailmix/releases/latest")!
    public static let archiveName = "tailmix-macos.zip"
    public static let checkInterval: TimeInterval = 24 * 60 * 60

    /// "v1.2.3" from ".../mgamadeus/tailmix/releases/tag/v1.2.3"; nil for any
    /// other address and for a tag that is not a version.
    public static func tag(fromReleasePage url: URL) -> String? {
        let prefix = latestReleaseURL.deletingLastPathComponent().pathComponents + ["tag"]
        let parts = url.pathComponents
        guard url.scheme == "https", url.host == latestReleaseURL.host, parts.count == prefix.count + 1,
              Array(parts.dropLast()) == prefix, let tag = parts.last, Version(tag) != nil
        else { return nil }
        return tag
    }

    public static func releasePageURL(tag: String) -> URL {
        latestReleaseURL.deletingLastPathComponent().appendingPathComponent("tag").appendingPathComponent(tag)
    }

    /// The app of one release. The tag is named, not "latest": what is
    /// downloaded is the version the check found.
    public static func archiveURL(tag: String) -> URL {
        latestReleaseURL.deletingLastPathComponent().appendingPathComponent("download")
            .appendingPathComponent(tag).appendingPathComponent(archiveName)
    }

    /// Whether candidate is a later version than current. Anything that is
    /// not a version is never newer.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let candidate = Version(candidate), let current = Version(current) else { return false }
        return current < candidate
    }

    public static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        // A clock set back must not keep the app from ever looking again.
        return now.timeIntervalSince(lastCheck) >= checkInterval || lastCheck > now
    }

    /// What a downloaded app has to satisfy, in the language of code
    /// requirements: Apple's Developer ID chain, the team given, and Apple's
    /// notarisation. nil for anything that is not a team identifier.
    public static func requirement(teamID: String) -> String? {
        guard teamID.count == 10, teamID.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isUppercase) }) else { return nil }
        return "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
            + " and certificate leaf[subject.OU] = \"\(teamID)\" and notarized"
    }

    /// Why a copy of the app does not replace itself.
    public enum Obstacle: Equatable {
        /// Built on this Mac (ad hoc signature): there is no team to compare a download with.
        case notSigned
        /// macOS runs a downloaded app that was never moved from a hidden, read-only copy.
        case runsFromDownload
        /// The app or its folder belongs to somebody else.
        case notWritable
    }

    public static func obstacle(appPath: String, teamID: String?, writable: Bool) -> Obstacle? {
        guard teamID != nil else { return .notSigned }
        if appPath.contains("/AppTranslocation/") { return .runsFromDownload }
        return writable ? nil : .notWritable
    }

    /// A version as the releases name it: "v", three numbers, and for a
    /// build before a release a suffix such as "-dev.84". Ordered as semantic
    /// versioning orders them: 0.2.0-dev.9 < 0.2.0-dev.84 < 0.2.0 < 0.2.1.
    public struct Version: Comparable {
        let numbers: [Int]
        let suffix: [String]

        public init?(_ text: String) {
            guard text.hasPrefix("v") else { return nil }
            var rest = text.dropFirst()
            // What follows a plus sign names a build and does not order.
            if let plus = rest.firstIndex(of: "+") { rest = rest[..<plus] }
            let halves = rest.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            let numbers = halves[0].split(separator: ".", omittingEmptySubsequences: false).map { Self.number($0) }
            guard numbers.count == 3, !numbers.contains(nil) else { return nil }
            var suffix: [String] = []
            if halves.count == 2 {
                suffix = halves[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
                let allowed = { (c: Character) in c.isASCII && (c.isLetter || c.isNumber || c == "-") }
                guard suffix.allSatisfy({ !$0.isEmpty && $0.allSatisfy(allowed) }) else { return nil }
            }
            self.numbers = numbers.compactMap { $0 }
            self.suffix = suffix
        }

        private static func number<S: StringProtocol>(_ text: S) -> Int? {
            guard !text.isEmpty, text.count <= 9, text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(text)
        }

        public static func < (a: Version, b: Version) -> Bool {
            if a.numbers != b.numbers { return a.numbers.lexicographicallyPrecedes(b.numbers) }
            // A build before a release comes before the release itself.
            if a.suffix.isEmpty || b.suffix.isEmpty { return !a.suffix.isEmpty && b.suffix.isEmpty }
            for (x, y) in zip(a.suffix, b.suffix) where x != y {
                switch (number(x), number(y)) {
                case let (m?, n?): if m != n { return m < n }
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return x < y
                }
            }
            return a.suffix.count < b.suffix.count
        }
    }
}

#if os(macOS)
import Security

/// The steps of an update on a Mac: ask for the newest release, download it,
/// check it, put it in the place of the running app.
public enum AppUpdateInstaller {
    public struct Failure: Error, CustomStringConvertible, Equatable {
        public let description: String
        public init(_ description: String) { self.description = description }
    }

    /// The team whose certificate signed the app; nil for an ad hoc signature or none.
    public static func teamID(ofApp app: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let values = information as? [String: Any]
        else { return nil }
        return values[kSecCodeInfoTeamIdentifier as String] as? String
    }

    public static func obstacle(installed app: URL) -> AppUpdate.Obstacle? {
        let files = FileManager.default
        let writable = files.isWritableFile(atPath: app.path) && files.isWritableFile(atPath: app.deletingLastPathComponent().path)
        return AppUpdate.obstacle(appPath: app.path, teamID: teamID(ofApp: app), writable: writable)
    }

    /// The version GitHub names as the newest release.
    public static func latestTag(session: URLSession = .shared) async throws -> String {
        var request = URLRequest(url: AppUpdate.latestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request)
        guard let page = response.url, let tag = AppUpdate.tag(fromReleasePage: page) else {
            throw Failure("The release page did not name a version.")
        }
        return tag
    }

    /// Downloads the app of a release and unpacks it into directory. What it
    /// returns is not checked yet.
    public static func fetch(tag: String, into directory: URL, session: URLSession = .shared) async throws -> URL {
        let (file, response) = try await session.download(from: AppUpdate.archiveURL(tag: tag))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Failure("The download of \(tag) was not found.")
        }
        let archive = directory.appendingPathComponent(AppUpdate.archiveName)
        try FileManager.default.moveItem(at: file, to: archive)
        let unpack = Process()
        unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unpack.arguments = ["-x", "-k", archive.path, directory.path]
        unpack.standardOutput = FileHandle.nullDevice
        unpack.standardError = FileHandle.nullDevice
        try unpack.run()
        unpack.waitUntilExit()
        try? FileManager.default.removeItem(at: archive)
        let app = directory.appendingPathComponent("tailmix.app")
        guard unpack.terminationStatus == 0, FileManager.default.fileExists(atPath: app.path) else {
            throw Failure("The download of \(tag) could not be unpacked.")
        }
        return app
    }

    /// Throws unless the app is intact, signed with a Developer ID of the
    /// team and notarised by Apple.
    public static func verifySignature(app: URL, teamID: String) throws {
        guard let text = AppUpdate.requirement(teamID: teamID) else { throw Failure("\(teamID) is not a developer team.") }
        var requirement: SecRequirement?
        var code: SecStaticCode?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code
        else { throw Failure("The signature of the download could not be read.") }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        var error: Unmanaged<CFError>?
        guard SecStaticCodeCheckValidityWithErrors(code, flags, requirement, &error) == errSecSuccess else {
            let reason = error.map { CFErrorCopyDescription($0.takeRetainedValue()) as String } ?? "unknown reason"
            throw Failure("The download is not a tailmix signed by the same developer and checked by Apple (\(reason)).")
        }
    }

    /// The signature, and that the download is this app in the version asked for.
    public static func check(app: URL, teamID: String, bundleIdentifier: String, tag: String) throws {
        try verifySignature(app: app, teamID: teamID)
        let information = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard information?["CFBundleIdentifier"] as? String == bundleIdentifier else {
            throw Failure("The download is another app.")
        }
        let carried = ServiceInstaller.bundledVersion(resources: app.appendingPathComponent("Contents/Resources"))
        guard carried == tag else {
            throw Failure("The download is version \(carried ?? "unknown"), not \(tag).")
        }
    }

    /// Downloads a release, checks it and puts it in the place of the
    /// installed app. The running app keeps running from memory; the new one
    /// starts with the next launch.
    public static func install(tag: String, over installed: URL, teamID: String, bundleIdentifier: String,
                               session: URLSession = .shared) async throws {
        let files = FileManager.default
        let directory = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: installed, create: true)
        defer { try? files.removeItem(at: directory) }
        let app = try await fetch(tag: tag, into: directory, session: session)
        try check(app: app, teamID: teamID, bundleIdentifier: bundleIdentifier, tag: tag)
        _ = try files.replaceItemAt(installed, withItemAt: app)
    }
}
#endif
