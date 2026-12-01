import Foundation
import Testing
@testable import TailmixKit

@Suite struct ServiceInstallerTests {
    @Test func readsTheVersionOfTheInstalledCommand() {
        #expect(ServiceInstaller.parseVersion("tailmix v0.2.0-dev.67\n  commit: 0ec755f\n") == "v0.2.0-dev.67")
        #expect(ServiceInstaller.parseVersion("") == nil)
        #expect(ServiceInstaller.parseVersion("command not found") == nil)
    }

    @Test func decidesWhatTheServiceNeeds() {
        #expect(ServiceInstaller.need(bundled: nil, installed: nil, commandExists: false, reachable: false) == .none)
        #expect(ServiceInstaller.need(bundled: "v2", installed: nil, commandExists: false, reachable: false) == .install)
        #expect(ServiceInstaller.need(bundled: "v2", installed: "v2", commandExists: true, reachable: false) == .repair)
        #expect(ServiceInstaller.need(bundled: "v2", installed: "v1", commandExists: true, reachable: true)
            == .update(installed: "v1", bundled: "v2"))
        #expect(ServiceInstaller.need(bundled: "v2", installed: "v2", commandExists: true, reachable: true) == .none)
        #expect(ServiceInstaller.need(bundled: "v2", installed: nil, commandExists: true, reachable: true) == .none)
    }

    @Test func readsTheServiceTheAppCarries() throws {
        let resources = FileManager.default.temporaryDirectory.appendingPathComponent("tailmix-service-\(UUID().uuidString)")
        let service = resources.appendingPathComponent("service")
        try FileManager.default.createDirectory(at: service, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: resources) }
        #expect(ServiceInstaller.bundledVersion(resources: resources) == nil)
        #expect(ServiceInstaller.installScript(resources: resources) == nil)
        try "v0.2.0-dev.73\n".write(to: service.appendingPathComponent("VERSION"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\n".write(to: service.appendingPathComponent("install-service.sh"), atomically: true, encoding: .utf8)
        #expect(ServiceInstaller.bundledVersion(resources: resources) == "v0.2.0-dev.73")
        #expect(ServiceInstaller.installScript(resources: resources) == service.appendingPathComponent("install-service.sh").path)
    }

    @Test func buildsTheInstallCommand() {
        #expect(ServiceInstaller.installCommand(script: "/Applications/tailmix.app/Contents/Resources/service/install-service.sh", uid: 501)
            == "/bin/sh '/Applications/tailmix.app/Contents/Resources/service/install-service.sh' 501")
        #expect(ServiceInstaller.installCommand(script: "/Users/o'neil/tailmix.app/x.sh", uid: 502)
            == "/bin/sh '/Users/o'\\''neil/tailmix.app/x.sh' 502")
    }
}
