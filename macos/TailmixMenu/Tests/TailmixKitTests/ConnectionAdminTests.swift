import Testing
@testable import TailmixKit

@Suite struct ConnectionAdminTests {
    @Test func acceptsTheNamesTheDaemonAccepts() throws {
        #expect(try ConnectionAdmin.checkedName("  work ") == "work")
        #expect(try ConnectionAdmin.checkedName("Client-2_b.eu") == "Client-2_b.eu")
    }

    @Test(arguments: ["", "   ", "-work", ".work", "my work", "work;id", "wörk", "a'b", "$(id)", String(repeating: "a", count: 65)])
    func refusesOtherNames(_ name: String) {
        #expect(throws: ConnectionInputError.self) { try ConnectionAdmin.checkedName(name) }
    }

    @Test func anEmptyLoginServerMeansTailscale() throws {
        #expect(try ConnectionAdmin.checkedLoginServer("  ") == nil)
        #expect(try NewConnection(name: "work").loginServer == nil)
    }

    @Test func acceptsALoginServerURL() throws {
        #expect(try ConnectionAdmin.checkedLoginServer(" https://headscale.example.com ") == "https://headscale.example.com")
        #expect(try ConnectionAdmin.checkedLoginServer("https://vpn.example.com:8443/base") == "https://vpn.example.com:8443/base")
    }

    @Test(arguments: [
        "headscale.example.com", "ftp://example.com", "https://", "https://user:secret@example.com",
        "https://example.com/?a=b", "https://example.com/#x", "https://example.com/a b", "https://example.com/$(id)",
        "https://example.com/';id;'", "https://example.com/`id`",
    ])
    func refusesOtherLoginServers(_ value: String) {
        #expect(throws: ConnectionInputError.self) { try ConnectionAdmin.checkedLoginServer(value) }
    }

    @Test func escapesTheCommandForAppleScript() {
        #expect(ConnectionAdmin.appleScript(for: "'/usr/local/bin/tailmix' up")
            == "do shell script \"'/usr/local/bin/tailmix' up\" with administrator privileges")
        #expect(ConnectionAdmin.appleScript(for: "a \"b\" \\c") == "do shell script \"a \\\"b\\\" \\\\c\" with administrator privileges")
    }
}
