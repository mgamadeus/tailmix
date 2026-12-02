import Foundation
import Testing
@testable import TailmixKit

@Suite struct HTTPResponseTests {
    @Test func testContentLength() throws {
        let response = try HTTPResponse.parse(Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nContent-Type: application/json\r\n\r\n{}trailing".utf8))
        #expect(response.status == 200)
        #expect(response.headers["content-type"] == "application/json")
        #expect(String(decoding: response.body, as: UTF8.self) == "{}")
    }

    @Test func testChunked() throws {
        let raw = "HTTP/1.1 403 Forbidden\r\nTransfer-Encoding: chunked\r\n\r\n4\r\n{\"a\"\r\n5;ext=1\r\n:true\r\n1\r\n}\r\n0\r\n\r\n"
        let response = try HTTPResponse.parse(Data(raw.utf8))
        #expect(response.status == 403)
        #expect(String(decoding: response.body, as: UTF8.self) == "{\"a\":true}")
    }

    @Test func testCloseDelimited() throws {
        let response = try HTTPResponse.parse(Data("HTTP/1.0 200 OK\r\n\r\nhello".utf8))
        #expect(String(decoding: response.body, as: UTF8.self) == "hello")
    }

    @Test func testRejectsInvalidResponses() {
        #expect(throws: (any Error).self) { try HTTPResponse.parse(Data("HTTP/1.1 200 OK\r\n".utf8)) }
        #expect(throws: (any Error).self) { try HTTPResponse.parse(Data("SSH-2.0\r\n\r\n".utf8)) }
        #expect(throws: (any Error).self) { try HTTPResponse.parse(Data("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nshort".utf8)) }
        #expect(throws: (any Error).self) { try HTTPResponse.parse(Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n".utf8)) }
    }

    @Test func testProfilePathEscapesLikeGo() {
        #expect(ControlClient.profilePath("work") == "/v1/profiles/by-name/work")
        #expect(ControlClient.profilePath("my home/2") == "/v1/profiles/by-name/my%20home%2F2")
        #expect(ControlClient.profilePath("café") == "/v1/profiles/by-name/caf%C3%A9")
    }
}

@Suite struct ControlClientTests {
    @Test func testReadsSnapshotAndSendsMutations() throws {
        let server = try FakeDaemon { request in
            switch (request.method, request.path) {
            case ("GET", "/v1/status"): return (200, Fixtures.status)
            case ("GET", "/v1/exit-node"): return (200, Fixtures.exitNodes)
            case ("GET", "/v1/operator"): return (200, Fixtures.operatorInfo)
            case ("GET", "/v1/version"): return (200, Fixtures.version)
            case ("POST", "/v1/profiles/by-name/my%20work/enable"): return (200, #"{"name":"my work","enabled":true}"#)
            case ("PUT", "/v1/exit-node"): return (200, Fixtures.exitNodes)
            case ("DELETE", "/v1/exit-node"): return (403, Fixtures.permissionDenied)
            default: return (404, "404 page not found\n")
            }
        }
        defer { server.stop() }
        let client = ControlClient(socketDirectory: server.directory, timeout: 5)

        let snapshot = try client.snapshot()
        #expect(snapshot.status.profiles.count == 3)
        #expect(snapshot.exitNodes.available.count == 2)
        #expect(snapshot.operatorInfo == Operator(uid: "501", username: "alice"))
        #expect(snapshot.serviceVersion == "v0.2.0-dev.96")

        let profile = try client.setProfileConnected("my work", true)
        #expect(profile.enabled)

        try client.setExitNode(profileName: "home", nodeID: "nDE")
        let put = server.requests.first { $0.method == "PUT" }
        #expect(put?.contentType == "application/json")
        let body = try JSONSerialization.jsonObject(with: put?.body ?? Data()) as? [String: String]
        #expect(body == ["profileName": "home", "peer": "nDE"])

        let error = try #require(throws: (any Error).self) { try client.clearExitNode() }
        #expect((error as? APIError)?.isPermissionDenied == true)
    }

    @Test func testSendsLocationMutations() throws {
        let profile = #"{"name":"my work","enabled":true,"routesInEffect":true}"#
        let server = try FakeDaemon { request in
            switch (request.method, request.path) {
            case ("POST", "/v1/profiles/by-name/my%20work/location/home-networks/current"),
                 ("DELETE", "/v1/profiles/by-name/my%20work/location/home-networks/current"),
                 ("PUT", "/v1/profiles/by-name/my%20work/location/override"),
                 ("DELETE", "/v1/profiles/by-name/my%20work/location/override"):
                return (200, profile)
            default: return (404, "404 page not found\n")
            }
        }
        defer { server.stop() }
        let client = ControlClient(socketDirectory: server.directory, timeout: 5)

        #expect(try client.markCurrentNetworkHome("my work").routesInEffect)
        #expect(try client.forgetCurrentNetwork("my work").routesInEffect)
        #expect(try client.setLocationOverride("my work", routes: "off").routesInEffect)
        #expect(try client.clearLocationOverride("my work").routesInEffect)

        #expect(server.requests.map { "\($0.method) \($0.path)" } == [
            "POST /v1/profiles/by-name/my%20work/location/home-networks/current",
            "DELETE /v1/profiles/by-name/my%20work/location/home-networks/current",
            "PUT /v1/profiles/by-name/my%20work/location/override",
            "DELETE /v1/profiles/by-name/my%20work/location/override",
        ])
        let put = server.requests[2]
        #expect(put.contentType == "application/json")
        let body = try JSONSerialization.jsonObject(with: put.body) as? [String: String]
        #expect(body == ["routes": "off"])
    }

    @Test func testOldDaemonWithoutOperator() throws {
        let server = try FakeDaemon { request in
            switch request.path {
            case "/v1/status": return (200, Fixtures.status)
            case "/v1/exit-node": return (200, "{}")
            default: return (404, "404 page not found\n")
            }
        }
        defer { server.stop() }
        let snapshot = try ControlClient(socketDirectory: server.directory, timeout: 5).snapshot()
        #expect(snapshot.operatorInfo == nil)
        // It does not tell its version either, and counts as an old service.
        #expect(snapshot.serviceVersion == nil)
        #expect(!MenuModel.serviceReportsFallback(snapshot.serviceVersion))
    }

    /// The body of "PATCH /v1/dns/routes", read as the service reads it
    /// (controlapi.PatchDNSRoutesRequest).
    private struct DNSPatch: Decodable, Equatable {
        struct Mutation: Decodable, Equatable {
            var domain: String
            var profileName: String
        }
        var bind: [Mutation]?
        var unbind: [Mutation]?
        var replace: Bool?
    }

    private func patch(_ request: FakeDaemon.Request) throws -> DNSPatch {
        try JSONDecoder().decode(DNSPatch.self, from: request.body)
    }

    private let rootToWork = [DNSPatch.Mutation(domain: ".", profileName: "work")]

    @Test func testChoosesAConnectionForEveryName() throws {
        let server = try FakeDaemon { request in
            request.method == "PATCH" && request.path == "/v1/dns/routes" ? (200, "{}") : (404, "404 page not found\n")
        }
        defer { server.stop() }
        let client = ControlClient(socketDirectory: server.directory, timeout: 5)

        try client.bindAllNames(to: "work", replace: false)
        try client.bindAllNames(to: "work", replace: true)
        try client.unbindAllNames(from: "work")

        #expect(server.requests.map { "\($0.method) \($0.path)" } == Array(repeating: "PATCH /v1/dns/routes", count: 3))
        #expect(server.requests.allSatisfy { $0.contentType == "application/json" })
        #expect(try patch(server.requests[0]) == DNSPatch(bind: rootToWork, unbind: nil, replace: false))
        #expect(try patch(server.requests[1]) == DNSPatch(bind: rootToWork, unbind: nil, replace: true))
        #expect(try patch(server.requests[2]) == DNSPatch(bind: nil, unbind: rootToWork, replace: nil))
    }

    /// A service that answers the unbinding of "." with unbind, and the
    /// removal of "work" with the removed profile.
    private func serviceForRemoval(unbind: (Int, String)) throws -> FakeDaemon {
        try FakeDaemon { request in
            switch (request.method, request.path) {
            case ("PATCH", "/v1/dns/routes"): return unbind
            case ("DELETE", "/v1/profiles/by-name/work"): return (200, #"{"name":"work","enabled":false,"runtimeState":"removed"}"#)
            default: return (404, "404 page not found\n")
            }
        }
    }

    @Test func testRemovingAConnectionTakesItsChoiceForEveryNameAwayFirst() throws {
        let server = try serviceForRemoval(unbind: (200, "{}"))
        defer { server.stop() }
        let client = ControlClient(socketDirectory: server.directory, timeout: 5)

        // Chosen for every name: the binding goes, then the connection.
        try client.removeProfile("work", unbindingAllNames: true)
        #expect(server.requests.map { "\($0.method) \($0.path)" } == ["PATCH /v1/dns/routes", "DELETE /v1/profiles/by-name/work"])
        #expect(try patch(server.requests[0]) == DNSPatch(bind: nil, unbind: rootToWork, replace: nil))

        // Not chosen: nothing but the removal.
        try client.removeProfile("work")
        #expect(server.requests.map(\.method) == ["PATCH", "DELETE", "DELETE"])
    }

    @Test func testRemovingAConnectionStopsWhenItsChoiceCannotBeTakenAway() throws {
        // The binding stays, so the connection stays: removed, it would
        // keep the place of every other connection's resolvers.
        let refusing = try serviceForRemoval(unbind: (403, Fixtures.permissionDenied))
        defer { refusing.stop() }
        let error = try #require(throws: (any Error).self) {
            try ControlClient(socketDirectory: refusing.directory, timeout: 5).removeProfile("work", unbindingAllNames: true)
        }
        #expect((error as? APIError)?.isPermissionDenied == true)
        #expect(refusing.requests.map(\.method) == ["PATCH"])
    }

    @Test func testRemovingAConnectionGoesOnWhenAnotherOneWasChosenMeanwhile() throws {
        // The service refuses to unbind what another connection holds; that
        // choice is not this connection's, so nothing of it is left behind.
        let mismatch = #"{"code":"binding_profile_mismatch","message":"DNS route \".\" is bound to profile \"home\", not \"work\""}"#
        let server = try serviceForRemoval(unbind: (409, mismatch))
        defer { server.stop() }
        try ControlClient(socketDirectory: server.directory, timeout: 5).removeProfile("work", unbindingAllNames: true)
        #expect(server.requests.map(\.method) == ["PATCH", "DELETE"])
    }

    @Test func testReadsAConnectionsDevices() throws {
        let server = try FakeDaemon { request in
            switch (request.method, request.path) {
            case ("GET", "/v1/profiles/by-name/my%20work/devices"): return (200, Fixtures.devices)
            case ("GET", "/v1/profiles/by-name/empty/devices"): return (200, #"{"profileId":"p2","profileName":"empty","devices":[]}"#)
            case ("GET", "/v1/profiles/by-name/gone/devices"):
                return (404, #"{"code":"profile_not_found","message":"profile \"gone\" not found"}"#)
            default: return (404, "404 page not found\n")
            }
        }
        defer { server.stop() }
        let client = ControlClient(socketDirectory: server.directory, timeout: 5)

        let devices = try #require(try client.devices(of: "my work"))
        #expect(devices == [
            Device(nodeID: "n1", dnsName: "build.work.example", name: "build",
                   addresses: ["100.127.0.2", "fd6d:6e65:7400::2"], online: true, exitNodeOption: false),
            // No address yet: the service leaves the list out.
            Device(nodeID: "n2", dnsName: "gateway.work.example", name: "gateway", addresses: [], online: false, exitNodeOption: true),
        ])
        #expect(try client.devices(of: "empty") == [])
        #expect(server.requests.map { "\($0.method) \($0.path)" } == [
            "GET /v1/profiles/by-name/my%20work/devices", "GET /v1/profiles/by-name/empty/devices",
        ])
        #expect(server.requests.allSatisfy { $0.body.isEmpty })

        // A connection the service does not know is an error, not an old service.
        let error = try #require(throws: (any Error).self) { try client.devices(of: "gone") }
        #expect((error as? APIError)?.code == "profile_not_found")
    }

    @Test func testAnOlderServiceHasNoDevicesToList() throws {
        // Before the call existed the path is unknown: a plain "not found".
        let older = try FakeDaemon { _ in (404, "404 page not found\n") }
        defer { older.stop() }
        #expect(try ControlClient(socketDirectory: older.directory, timeout: 5).devices(of: "work") == nil)

        // A service that knows the path but cannot do it says so.
        let unable = try FakeDaemon { _ in
            (400, #"{"code":"unsupported","message":"this daemon does not list a profile's devices"}"#)
        }
        defer { unable.stop() }
        #expect(try ControlClient(socketDirectory: unable.directory, timeout: 5).devices(of: "work") == nil)

        // Anything else is not a sign of age.
        let refusing = try FakeDaemon { _ in (403, Fixtures.permissionDenied) }
        defer { refusing.stop() }
        #expect(throws: APIError.self) { try ControlClient(socketDirectory: refusing.directory, timeout: 5).devices(of: "work") }
    }

    @Test func testMissingSocketIsTransportError() throws {
        let client = ControlClient(socketDirectory: "/nonexistent-tailmix-dir", timeout: 1)
        let error = try #require(throws: (any Error).self) { try client.status() }
        #expect(error is TransportError, "\(error)")
    }
}
