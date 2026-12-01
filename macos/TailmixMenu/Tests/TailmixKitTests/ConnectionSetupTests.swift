import Foundation
import Testing
@testable import TailmixKit

@Suite struct ConnectionNamingTests {
    @Test func tailscaleIsCalledTailscale() {
        #expect(ConnectionNaming.suggestedName(loginServer: nil, existing: []) == "Tailscale")
    }

    @Test(arguments: [
        ("https://vpn.example.com", "Example"),
        ("https://example.com", "Example"),
        ("https://hs.my-company.io:8443/base", "My-company"),
        ("https://vpn.example.co.uk", "Example"),
        ("https://headscale", "Headscale"),
        ("https://192.0.2.10", "Tailnet"),
        ("https://[2001:db8::1]:8080", "Tailnet"),
        ("https://", "Tailnet"),
    ])
    func takesTheNameFromTheServer(_ server: String, _ name: String) {
        #expect(ConnectionNaming.suggestedName(loginServer: server, existing: []) == name)
    }

    @Test func aTakenNameGetsANumber() {
        #expect(ConnectionNaming.suggestedName(loginServer: nil, existing: ["tailscale"]) == "Tailscale-2")
        #expect(ConnectionNaming.suggestedName(loginServer: "https://vpn.example.com", existing: ["Example", "example-2"]) == "Example-3")
    }

    @Test func everySuggestionIsANameTheDaemonAccepts() throws {
        for server in ["https://vpn.example.com", "https://x_y.example.org", "https://-odd-.example.net", "https://192.0.2.10"] {
            let name = ConnectionNaming.suggestedName(loginServer: server, existing: [])
            #expect(try ConnectionAdmin.checkedName(name) == name)
        }
    }
}

@Suite struct LoginServerCheckTests {
    @Test func asksTheServerForItsKey() {
        #expect(LoginServerCheck.keyURL("https://vpn.example.com")?.absoluteString == "https://vpn.example.com/key?v=148")
        #expect(LoginServerCheck.keyURL("https://vpn.example.com:8443/base/")?.absoluteString == "https://vpn.example.com:8443/base/key?v=148")
        #expect(LoginServerCheck.keyURL("not a url") == nil)
    }

    @Test func onlyAKeyCountsAsAnAnswer() {
        #expect(LoginServerCheck.isLoginServer(status: 200, body: Data(#"{"publicKey":"mkey:abc"}"#.utf8)))
        #expect(!LoginServerCheck.isLoginServer(status: 200, body: Data("<html>welcome</html>".utf8)))
        #expect(!LoginServerCheck.isLoginServer(status: 404, body: Data("mkey:abc".utf8)))
    }
}

@Suite struct SafetyCheckTests {
    @Test func turnsOffOnlyWhenTheInternetWasThereBefore() {
        #expect(SafetyCheck.verdict(reachableBefore: true, reachableAfter: true) == .fine)
        #expect(SafetyCheck.verdict(reachableBefore: true, reachableAfter: false) == .turnOff)
        #expect(SafetyCheck.verdict(reachableBefore: false, reachableAfter: false) == .unknown)
        #expect(SafetyCheck.verdict(reachableBefore: false, reachableAfter: true) == .unknown)
    }
}

@Suite struct OtherTailscaleClientTests {
    @Test func disconnectsWithEveryTailscaleCommandThatExists() {
        let app = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
        let found = OtherTailscaleClient.disconnectCommands { $0 == app || $0 == "/opt/homebrew/bin/tailscale" }
        #expect(found.map(\.path) == [app, "/opt/homebrew/bin/tailscale"])
        #expect(found.allSatisfy { $0.arguments == ["down"] })
        #expect(OtherTailscaleClient.disconnectCommands { _ in false }.isEmpty)
    }
}

@Suite struct ConnectionManagementTests {
    @Test func managesConnectionsThroughTheService() throws {
        let profile = #"{"name":"Example","enabled":true}"#
        let server = try FakeDaemon { request in
            switch (request.method, request.path) {
            case ("POST", "/v1/up?force=1"), ("POST", "/v1/up"): return (200, #"{"state":"up"}"#)
            case ("POST", "/v1/profiles"), ("PATCH", "/v1/profiles/by-name/Example"), ("DELETE", "/v1/profiles/by-name/Example"),
                 ("POST", "/v1/profiles/by-name/Example/login"), ("POST", "/v1/profiles/by-name/Example/logout"):
                return (200, profile)
            case ("PATCH", "/v1/routes"), ("PATCH", "/v1/dns/routes"): return (200, "{}")
            default: return (404, "404 page not found\n")
            }
        }
        defer { server.stop() }
        let client = ControlClient(socketDirectory: server.directory, timeout: 5)

        #expect(try client.setRunning(true).state == "up")
        #expect(try client.setRunning(true, force: true).state == "up")
        #expect(try client.addProfile(NewConnection(name: "Example", loginServer: "https://vpn.example.com")).name == "Example")
        try client.renameProfile("Example", to: "Work")
        try client.startSignIn("Example")
        try client.signOut("Example")
        try client.setUsesRoutes("Example", false)
        try client.setUsesDNS("Example", true)
        try client.removeProfile("Example")

        func json(_ index: Int) throws -> [String: Any] {
            try #require(try JSONSerialization.jsonObject(with: server.requests[index].body) as? [String: Any])
        }
        let requests = server.requests
        #expect(requests.map { "\($0.method) \($0.path)" } == [
            "POST /v1/up", "POST /v1/up?force=1", "POST /v1/profiles", "PATCH /v1/profiles/by-name/Example",
            "POST /v1/profiles/by-name/Example/login", "POST /v1/profiles/by-name/Example/logout",
            "PATCH /v1/routes", "PATCH /v1/dns/routes", "DELETE /v1/profiles/by-name/Example",
        ])
        let added = try json(2)
        #expect(added["name"] as? String == "Example")
        #expect(added["loginServer"] as? String == "https://vpn.example.com")
        #expect(added["acceptAllRoutes"] as? Bool == true)
        #expect(added["acceptAllDnsRoutes"] as? Bool == true)
        #expect(try json(3)["name"] as? String == "Work")
        #expect((try json(6)["acceptAll"] as? [String: Bool]) == ["Example": false])
        #expect((try json(7)["acceptAll"] as? [String: Bool]) == ["Example": true])
    }

    @Test func aConnectionAtTailscaleSendsNoLoginServer() throws {
        let server = try FakeDaemon { _ in (200, #"{"name":"Tailscale","enabled":true}"#) }
        defer { server.stop() }
        try ControlClient(socketDirectory: server.directory, timeout: 5).addProfile(NewConnection(name: "Tailscale"))
        let body = try #require(try JSONSerialization.jsonObject(with: server.requests[0].body) as? [String: Any])
        #expect(body["loginServer"] == nil)
    }

    @Test func readsWhatIsInTheWayFromStatus() throws {
        let status = try JSONDecoder().decode(Status.self, from: Data(
            #"{"state":"down","otherClients":["utun8"],"offReason":"other_client","profiles":[{"name":"a","selfIps":["100.64.0.9","fd7a::9"]}]}"#.utf8))
        #expect(status.otherClients == ["utun8"])
        #expect(status.offReason == "other_client")
        #expect(status.profiles[0].selfIPs == ["100.64.0.9", "fd7a::9"])
    }
}
