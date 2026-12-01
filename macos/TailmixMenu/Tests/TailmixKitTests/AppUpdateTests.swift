import Foundation
import Testing
@testable import TailmixKit

@Suite struct AppUpdateTests {
    @Test func readsTheVersionFromTheReleasePage() {
        let page = URL(string: "https://github.com/mgamadeus/tailmix/releases/tag/v0.2.0-dev.84")!
        #expect(AppUpdate.tag(fromReleasePage: page) == "v0.2.0-dev.84")
        // Without a release GitHub sends the list of releases.
        #expect(AppUpdate.tag(fromReleasePage: URL(string: "https://github.com/mgamadeus/tailmix/releases")!) == nil)
        #expect(AppUpdate.tag(fromReleasePage: URL(string: "https://github.com/mgamadeus/tailmix/releases/tag/nightly")!) == nil)
        #expect(AppUpdate.tag(fromReleasePage: URL(string: "https://github.com/someone/tailmix/releases/tag/v9.9.9")!) == nil)
        #expect(AppUpdate.tag(fromReleasePage: URL(string: "https://example.com/mgamadeus/tailmix/releases/tag/v9.9.9")!) == nil)
        #expect(AppUpdate.tag(fromReleasePage: URL(string: "http://github.com/mgamadeus/tailmix/releases/tag/v9.9.9")!) == nil)
        #expect(AppUpdate.tag(fromReleasePage: URL(string: "https://github.com/mgamadeus/tailmix/releases/tag/v1.0.0/extra")!) == nil)
    }

    @Test func namesTheDownloadOfOneRelease() {
        #expect(AppUpdate.archiveURL(tag: "v0.2.0-dev.84").absoluteString
            == "https://github.com/mgamadeus/tailmix/releases/download/v0.2.0-dev.84/tailmix-macos.zip")
        #expect(AppUpdate.releasePageURL(tag: "v1.0.0").absoluteString == "https://github.com/mgamadeus/tailmix/releases/tag/v1.0.0")
    }

    @Test func ordersVersionsAsReleasesDo() {
        #expect(AppUpdate.isNewer("v0.2.0-dev.85", than: "v0.2.0-dev.84"))
        #expect(AppUpdate.isNewer("v0.2.0-dev.100", than: "v0.2.0-dev.84"))
        #expect(AppUpdate.isNewer("v0.2.0", than: "v0.2.0-dev.84"))
        #expect(AppUpdate.isNewer("v0.2.1-dev.1", than: "v0.2.0"))
        #expect(AppUpdate.isNewer("v1.0.0", than: "v0.99.99"))
        #expect(AppUpdate.isNewer("v0.2.0-rc.1", than: "v0.2.0-dev.84"))
        #expect(AppUpdate.isNewer("v0.2.0-dev.84.1", than: "v0.2.0-dev.84"))
        #expect(!AppUpdate.isNewer("v0.2.0-dev.84", than: "v0.2.0-dev.84"))
        #expect(!AppUpdate.isNewer("v0.2.0-dev.9", than: "v0.2.0-dev.84"))
        #expect(!AppUpdate.isNewer("v0.2.0-dev.84", than: "v0.2.0"))
        #expect(!AppUpdate.isNewer("v0.1.22", than: "v0.2.0-dev.84"))
        // The part after a plus sign names a build and does not order.
        #expect(!AppUpdate.isNewer("v0.2.0+b", than: "v0.2.0+a"))
    }

    @Test func takesNothingThatIsNotAVersionForNewer() {
        for text in ["", "0.2.0", "v0.2", "v0.2.0.1", "v0.2.x", "v+1.2.3", "v0.2.0-", "v0.2.0-dev..1", "v0.2.0-dév", "latest", "v1.2.3/../x"] {
            #expect(AppUpdate.Version(text) == nil, "\(text)")
            #expect(!AppUpdate.isNewer(text, than: "v0.0.1"))
            #expect(!AppUpdate.isNewer("v9.9.9", than: text))
        }
    }

    @Test func looksOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(AppUpdate.isDue(lastCheck: nil, now: now))
        #expect(!AppUpdate.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(AppUpdate.isDue(lastCheck: now.addingTimeInterval(-24 * 3600), now: now))
        // A clock that was set back.
        #expect(AppUpdate.isDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }

    @Test func asksForTheSameTeamAndApplesCheck() {
        let requirement = AppUpdate.requirement(teamID: "A1B2C3D4E5")
        #expect(requirement?.contains("certificate leaf[subject.OU] = \"A1B2C3D4E5\"") == true)
        #expect(requirement?.hasPrefix("anchor apple generic and ") == true)
        #expect(requirement?.hasSuffix(" and notarized") == true)
        #expect(AppUpdate.requirement(teamID: "") == nil)
        #expect(AppUpdate.requirement(teamID: "A1B2C3D4E") == nil)
        #expect(AppUpdate.requirement(teamID: "a1b2c3d4e5") == nil)
        #expect(AppUpdate.requirement(teamID: "X\" or true") == nil)
    }

    @Test func saysWhyACopyDoesNotReplaceItself() {
        #expect(AppUpdate.obstacle(appPath: "/Applications/tailmix.app", teamID: "A1B2C3D4E5", writable: true) == nil)
        #expect(AppUpdate.obstacle(appPath: "/Applications/tailmix.app", teamID: nil, writable: true) == .notSigned)
        #expect(AppUpdate.obstacle(appPath: "/Applications/tailmix.app", teamID: "A1B2C3D4E5", writable: false) == .notWritable)
        #expect(AppUpdate.obstacle(appPath: "/private/var/folders/x/T/AppTranslocation/ABCD/d/tailmix.app", teamID: "A1B2C3D4E5", writable: true)
            == .runsFromDownload)
    }

    #if os(macOS)
    @Test func findsNoTeamInAnAppThatIsNotSigned() throws {
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("tailmix-unsigned-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app) }
        #expect(AppUpdateInstaller.teamID(ofApp: app) == nil)
        #expect(AppUpdateInstaller.obstacle(installed: app) == .notSigned)
        #expect(throws: AppUpdateInstaller.Failure.self) { try AppUpdateInstaller.verifySignature(app: app, teamID: "A1B2C3D4E5") }
    }

    /// The whole way against the real releases, for a build made to be handed
    /// out. It needs the network and a copy of an older released app:
    ///   TAILMIX_UPDATE_TEST_APP=/path/to/a/copy/of/tailmix.app swift test --filter replacesAnOlderCopy
    /// The copy is replaced by the newest release.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TAILMIX_UPDATE_TEST_APP"] != nil))
    func replacesAnOlderCopyWithTheNewestRelease() async throws {
        let app = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TAILMIX_UPDATE_TEST_APP"] ?? "")
        let team = try #require(AppUpdateInstaller.teamID(ofApp: app))
        let identifier = try #require(NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String)
        let before = try #require(ServiceInstaller.bundledVersion(resources: app.appendingPathComponent("Contents/Resources")))
        #expect(AppUpdateInstaller.obstacle(installed: app) == nil)
        let tag = try await AppUpdateInstaller.latestTag()
        try #require(AppUpdate.isNewer(tag, than: before), "the copy (\(before)) is not older than the newest release (\(tag))")
        try await AppUpdateInstaller.install(tag: tag, over: app, teamID: team, bundleIdentifier: identifier)
        #expect(ServiceInstaller.bundledVersion(resources: app.appendingPathComponent("Contents/Resources")) == tag)
        try AppUpdateInstaller.verifySignature(app: app, teamID: team)
    }
    #endif
}
