import Foundation
import Testing
@testable import TailmixKit

@Suite struct ConnectionActionsTests {
    private func rows(_ profiles: [Profile], state: String = "up", exitNodes: ExitNodes = ExitNodes(),
                      dnsRoutes: DNSRoutes = DNSRoutes()) -> [ProfileRow] {
        let snapshot = Snapshot(status: Status(state: state, profiles: profiles, dnsRoutes: dnsRoutes), exitNodes: exitNodes,
                                operatorInfo: Operator(uid: "501", username: "alice"), serviceVersion: "v0.2.0-dev.96")
        return MenuModel.build(snapshot: snapshot, error: nil, currentUID: "501", remembered: nil).profiles
    }

    private func row(_ profile: Profile, state: String = "up") -> ProfileRow { rows([profile], state: state)[0] }

    private func action(_ kind: ConnectionAction.Kind, of row: ProfileRow) -> ConnectionAction? {
        row.actions.first { $0.kind == kind }
    }

    private let on = Profile(id: "p1", name: "work", enabled: true, runtimeState: "running", peerCount: 3,
                             acceptAllRoutes: true, acceptAllDNSRoutes: true, routesInEffect: true)
    private let off = Profile(id: "p1", name: "work", enabled: false, runtimeState: "disabled")
    private let wireGuard = Profile(id: "p9", name: "lab", kind: "wireguard", enabled: true, runtimeState: "running")

    private func located(current: String, override: String = "", routesInEffect: Bool, onHome: Bool) -> Profile {
        Profile(id: "p1", name: "work", enabled: true, runtimeState: "running", acceptAllRoutes: true, acceptAllDNSRoutes: true,
                routesInEffect: routesInEffect,
                location: ProfileLocation(supported: true, enabled: true, current: current, override: override,
                                          homeNetworks: onHome ? ["aa:bb:cc:dd:ee:ff"] : [], networkAvailable: true,
                                          onHomeNetwork: onHome))
    }

    /// Every state of a connection the menu can be opened in.
    private func everyRow() throws -> [ProfileRow] {
        var all: [ProfileRow] = []
        for fixture in [Fixtures.status, Fixtures.locationStatus, Fixtures.keyStatus, Fixtures.dnsStatus] {
            let status = try JSONDecoder().decode(Status.self, from: Data(fixture.utf8))
            for state in ["up", "down"] {
                all += rows(status.profiles, state: state, dnsRoutes: status.dnsRoutes)
            }
        }
        let exitNodes = try JSONDecoder().decode(ExitNodes.self, from: Data(Fixtures.exitNodes.utf8))
        all += rows([Profile(id: "p1", name: "home", enabled: true, runtimeState: "running"), off], exitNodes: exitNodes)
        let connections = [
            on, off, wireGuard,
            Profile(id: "p8", name: "lab", kind: "wireguard", enabled: false, runtimeState: "disabled"),
            Profile(id: "p2", name: "new", enabled: true, runtimeState: "needs-login", authURL: "https://login.example/a"),
            Profile(id: "p3", name: "slow", enabled: true, runtimeState: "starting"),
            Profile(id: "p4", name: "broken", enabled: true, runtimeState: "error", lastError: "boom"),
            located(current: "home", routesInEffect: false, onHome: true),
            located(current: "away", routesInEffect: true, onHome: false),
            located(current: "home", override: "on", routesInEffect: true, onHome: true),
            located(current: "away", override: "off", routesInEffect: false, onHome: false),
            located(current: "unknown", routesInEffect: true, onHome: false),
        ]
        for state in ["up", "down"] {
            all += connections.map { row($0, state: state) }
        }
        return all
    }

    @Test func testEveryActionOfAConnectionsMenuHasALine() throws {
        var seen: [ConnectionAction.Kind] = []
        for row in try everyRow() {
            let actions = row.actions
            #expect(!actions.isEmpty)
            for action in actions {
                #expect(!action.title.isEmpty, "\(row.name): \(action.kind)")
                #expect(!action.detail.trimmingCharacters(in: .whitespaces).isEmpty, "\(row.name): \(action.title) has no line")
                if !seen.contains(action.kind) { seen.append(action.kind) }
            }
            // No action is in the menu twice.
            #expect(Set(actions.map(\.kind)).count == actions.count)
            #expect(Set(actions.map(\.title)).count == actions.count)
        }
        // Every kind of action was looked at.
        #expect(ConnectionAction.Kind.allCases.allSatisfy(seen.contains))
    }

    @Test func testTheActionsOfAConnectionInTheMenusOrder() {
        #expect(row(on).actions.map(\.title) == [
            "Turn Off", "Use This Tailnet’s Routes", "Use This Tailnet’s Names", "Look Up Everything Through This Tailnet",
            "Send All Traffic Through This Tailnet", "Sign In Again…", "Sign Out…", "Rename…", "Remove…",
        ])
        #expect(row(on).actions.map(\.group) == [.power, .use, .use, .use, .use, .signIn, .signIn, .manage, .manage])
        // A WireGuard connection has no sign-in.
        #expect(row(wireGuard).actions.map(\.kind) == [.toggle, .useRoutes, .useNames, .lookUpEverything, .allTraffic, .rename, .remove])
        // The location actions follow the switch.
        let home = row(located(current: "home", routesInEffect: false, onHome: true))
        #expect(home.actions.prefix(3).map(\.kind) == [.toggle, .overrideRoutes, .forgetHome])
        #expect(home.actions.prefix(3).map(\.group) == [.power, .location, .location])
    }

    @Test func testSignOutAndRemoveSayHowTheyDiffer() throws {
        let row = row(on)
        #expect(action(.toggle, of: row)?.detail == "Disconnects this tailnet. You stay signed in")
        #expect(action(.signInAgain, of: row)?.detail == "Opens the sign-in page again, to renew the sign-in or use another account")
        #expect(action(.signOut, of: row)?.detail == "Ends your sign-in. The connection stays in this list")
        #expect(action(.rename, of: row)?.detail == "Changes the name shown here. Sign-in and settings stay")
        #expect(action(.remove, of: row)?.detail == "Takes it off this list. The sign-in stays on this Mac; sign out first to forget it")
        // All can be used but the two this tailnet does not offer; their lines say so.
        #expect(row.actions.filter { !$0.isEnabled }.map(\.kind) == [.lookUpEverything, .allTraffic])
        #expect(action(.allTraffic, of: row)?.detail == "This tailnet has no exit node, so this is not available")
        // The switches carry their checkmark, the others none.
        #expect(action(.useRoutes, of: row)?.isOn == true)
        #expect(action(.useNames, of: row)?.isOn == true)
        #expect(action(.lookUpEverything, of: row)?.isOn == false)
        #expect(action(.remove, of: row)?.isOn == nil)
        #expect(action(.toggle, of: row)?.isOn == nil)
    }

    @Test func testTurnOnSaysThatItLeadsToTheSignIn() {
        let row = row(off)
        #expect(action(.toggle, of: row)?.title == "Turn On")
        #expect(action(.toggle, of: row)?.detail == "Connects this tailnet. Opens the sign-in page if it is not signed in")
        #expect(action(.toggle, of: row)?.isEnabled == true)
        // A WireGuard connection has no sign-in to open or to keep.
        let lab = Profile(id: "p8", name: "lab", kind: "wireguard", enabled: false, runtimeState: "disabled")
        #expect(action(.toggle, of: self.row(lab))?.detail == "Connects this tailnet")
        #expect(action(.toggle, of: self.row(wireGuard))?.detail == "Disconnects this tailnet. Its settings stay")
        #expect(action(.rename, of: self.row(wireGuard))?.detail == "Changes the name shown here. Its settings stay")
        #expect(action(.remove, of: self.row(wireGuard))?.detail == "Takes it off this list. Its settings stay on this Mac")
    }

    @Test func testSignInAndSignOutOfAConnectionThatIsOffSayWhyNot() {
        // The service signs in and out only a connection that is on.
        let row = row(off)
        for kind in [ConnectionAction.Kind.signInAgain, .signOut] {
            #expect(action(kind, of: row)?.isEnabled == false)
            #expect(action(kind, of: row)?.detail == "Turn this connection on to use this")
        }
        // Renaming and removing do not need it on.
        #expect(action(.rename, of: row)?.isEnabled == true)
        #expect(action(.remove, of: row)?.isEnabled == true)
        // On but not signed in: a new sign-in can be started.
        let needsLogin = Profile(id: "p2", name: "new", enabled: true, runtimeState: "needs-login")
        #expect(action(.signInAgain, of: self.row(needsLogin))?.isEnabled == true)
    }

    @Test func testWithTailmixOffEveryActionIsGreyedOutAndKeepsItsLine() {
        let paused = row(on, state: "down")
        #expect(paused.actions.allSatisfy { !$0.isEnabled })
        #expect(action(.toggle, of: paused)?.detail == "Disconnects this tailnet. You stay signed in")
        #expect(action(.signOut, of: paused)?.detail == "Ends your sign-in. The connection stays in this list")
        #expect(action(.remove, of: paused)?.detail == action(.remove, of: row(on))?.detail)
        // The two switches that say what is in effect say what is missing.
        #expect(action(.lookUpEverything, of: paused)?.detail == "Turn on tailmix to use this")
        #expect(action(.allTraffic, of: paused)?.detail == "Turn on tailmix to use this")
    }

    @Test func testTheLocationActionsSayWhatTheyDo() {
        let home = row(located(current: "home", routesInEffect: false, onHome: true))
        #expect(home.actions.filter { $0.group == .location }.map(\.title) == ["Use work routes now", "Forget this network"])
        #expect(action(.overrideRoutes, of: home)?.detail
            == "Ignores the location until it changes: its routes and names are used as set below")
        #expect(action(.forgetHome, of: home)?.detail == "This network is no longer home, so its routes and names are used here")

        let away = row(located(current: "away", routesInEffect: true, onHome: false))
        #expect(away.actions.filter { $0.group == .location }.map(\.title) == ["Skip work routes now", "This network is home"])
        #expect(action(.overrideRoutes, of: away)?.detail == "Ignores the location until it changes: its routes and names stay unused")
        #expect(action(.markHome, of: away)?.detail == "Remembers this network as home. At home, its routes and names are not used")

        let overridden = row(located(current: "away", override: "off", routesInEffect: false, onHome: false))
        #expect(overridden.actions.filter { $0.group == .location }.map(\.kind) == [.markHome, .clearOverride])
        #expect(action(.clearOverride, of: overridden)?.title == "Return to automatic")
        #expect(action(.clearOverride, of: overridden)?.detail
            == "Ends the override: home or away decides again whether routes and names are used")

        // A connection that does not use location has none of them.
        #expect(row(on).actions.allSatisfy { $0.group != .location })
    }

    @Test func testTheTwoSwitchesThatSayWhatIsInEffectTakeTheirLineFromTheirState() throws {
        let status = try JSONDecoder().decode(Status.self, from: Data(Fixtures.dnsStatus.utf8))
        let exitNodes = try JSONDecoder().decode(ExitNodes.self, from: Data(Fixtures.exitNodes.utf8))
        for row in rows(status.profiles, exitNodes: exitNodes, dnsRoutes: status.dnsRoutes) {
            let lookUp = try #require(action(.lookUpEverything, of: row))
            #expect(lookUp.detail == row.lookUpEverything.detail)
            #expect(lookUp.isOn == row.lookUpEverything.isOn)
            #expect(lookUp.isEnabled == row.lookUpEverything.isEnabled)
            let traffic = try #require(action(.allTraffic, of: row))
            #expect(traffic.detail == row.allTraffic.detail)
            #expect(traffic.isOn == row.allTraffic.isOn)
            #expect(traffic.isEnabled == row.allTraffic.isEnabled)
        }
    }
}
