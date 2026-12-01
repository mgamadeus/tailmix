import Testing
@testable import TailmixKit

@Suite struct ConnectionAdminTests {
    static let cli = "/usr/local/bin/tailmix"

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

    @Test func addsAConnectionAtTailscale() throws {
        let command = ConnectionAdmin.addCommand(cli: Self.cli, try NewConnection(name: "work"), tailmixIsPaused: false)
        #expect(command == "'/usr/local/bin/tailmix' profiles add work"
            + " && '/usr/local/bin/tailmix' routes set --profile work --accept-all=true && '/usr/local/bin/tailmix' dns routes set --profile work --accept-all=true")
    }

    @Test func turnsAPausedTailmixOnBeforeAdding() throws {
        let command = ConnectionAdmin.addCommand(cli: Self.cli, try NewConnection(name: "work"), tailmixIsPaused: true)
        #expect(command == "'/usr/local/bin/tailmix' up && '/usr/local/bin/tailmix' profiles add work"
            + " && '/usr/local/bin/tailmix' routes set --profile work --accept-all=true && '/usr/local/bin/tailmix' dns routes set --profile work --accept-all=true")
    }

    @Test func startsTheSignInAtALoginServerInTheBackground() throws {
        let connection = try NewConnection(name: "infra", loginServer: "https://headscale.example.com")
        let command = ConnectionAdmin.addCommand(cli: Self.cli, connection, tailmixIsPaused: false)
        #expect(command == "'/usr/local/bin/tailmix' profiles add infra"
            + " && '/usr/local/bin/tailmix' routes set --profile infra --accept-all=true && '/usr/local/bin/tailmix' dns routes set --profile infra --accept-all=true && "
            + "{ '/usr/local/bin/tailmix' ts --profile infra login --timeout=10m --login-server='https://headscale.example.com' >/dev/null 2>&1 & }")
    }

    @Test func buildsTheOtherCommands() throws {
        #expect(try ConnectionAdmin.renameCommand(cli: Self.cli, from: "work", to: "office") == "'/usr/local/bin/tailmix' profiles rename work office")
        #expect(try ConnectionAdmin.removeCommand(cli: Self.cli, name: "work") == "'/usr/local/bin/tailmix' profiles remove work")
        #expect(try ConnectionAdmin.logoutCommand(cli: Self.cli, name: "work") == "'/usr/local/bin/tailmix' ts --profile work logout")
        #expect(try ConnectionAdmin.loginCommand(cli: Self.cli, name: "work")
            == "{ '/usr/local/bin/tailmix' ts --profile work login --timeout=10m >/dev/null 2>&1 & }")
        #expect(try ConnectionAdmin.routesCommand(cli: Self.cli, name: "work", use: true)
            == "'/usr/local/bin/tailmix' routes set --profile work --accept-all=true")
        #expect(try ConnectionAdmin.dnsCommand(cli: Self.cli, name: "work", use: false)
            == "'/usr/local/bin/tailmix' dns routes set --profile work --accept-all=false")
        #expect(ConnectionAdmin.runningCommand(cli: Self.cli, on: true) == "'/usr/local/bin/tailmix' up")
        #expect(ConnectionAdmin.runningCommand(cli: Self.cli, on: false) == "'/usr/local/bin/tailmix' down")
    }

    @Test func refusesAnUnsafeNameInEveryCommand() {
        #expect(throws: ConnectionInputError.self) { try ConnectionAdmin.renameCommand(cli: Self.cli, from: "work", to: "a;b") }
        #expect(throws: ConnectionInputError.self) { try ConnectionAdmin.removeCommand(cli: Self.cli, name: "a b") }
        #expect(throws: ConnectionInputError.self) { try ConnectionAdmin.logoutCommand(cli: Self.cli, name: "$(id)") }
    }

    @Test func escapesTheCommandForAppleScript() {
        #expect(ConnectionAdmin.appleScript(for: "'/usr/local/bin/tailmix' up")
            == "do shell script \"'/usr/local/bin/tailmix' up\" with administrator privileges")
        #expect(ConnectionAdmin.appleScript(for: "a \"b\" \\c") == "do shell script \"a \\\"b\\\" \\\\c\" with administrator privileges")
    }
}
