import Foundation
import Testing
@testable import TailmixKit

@Suite struct MenuModelTests {
    private func snapshot(
        state: String = "up",
        profiles: [Profile],
        exitNodes: ExitNodes = ExitNodes(),
        operatorInfo: Operator? = Operator(uid: "501", username: "alice")
    ) -> Snapshot {
        Snapshot(status: Status(state: state, profiles: profiles), exitNodes: exitNodes, operatorInfo: operatorInfo)
    }

    private let home = Profile(id: "p1", name: "home", enabled: true, runtimeState: "running", peerCount: 3)
    private let work = Profile(id: "p2", name: "work", enabled: false, runtimeState: "disabled")

    private func texts(_ row: ProfileRow) -> [String] { row.status?.segments.map(\.text) ?? [] }

    private func row(_ profile: Profile) -> ProfileRow {
        MenuModel.build(snapshot: snapshot(profiles: [profile]), error: nil, currentUID: "501", remembered: nil).profiles[0]
    }

    @Test func testUnreachableDaemon() {
        let model = MenuModel.build(snapshot: nil, error: TransportError("refused"), currentUID: "501", remembered: nil)
        #expect(model.icon == .unavailable)
        #expect(!model.isDaemonReachable)
        #expect(model.header == MenuHeader(title: "tailmix", status: "Not running"))

        let noError = MenuModel.build(snapshot: nil, error: nil, currentUID: "501", remembered: nil)
        #expect(noError.header.status == "Not running")
        struct Other: Error {}
        let other = MenuModel.build(snapshot: nil, error: Other(), currentUID: "501", remembered: nil)
        #expect(other.header.status == "Unavailable")
    }

    @Test func testProfilesAndHeadline() {
        let lab = Profile(id: "p3", name: "lab", enabled: true, runtimeState: "needs-login", authURL: "https://login.example/a", lastError: "boom")
        let model = MenuModel.build(snapshot: snapshot(profiles: [home, work, lab]), error: nil, currentUID: "501", remembered: nil)
        #expect(model.header.status == "1 of 3 connected")
        #expect(model.icon == .badges([
            ProfileBadge(label: "H", connected: true, routes: false, error: false),
            ProfileBadge(label: "W", connected: false, routes: false, error: false),
            ProfileBadge(label: "L", connected: false, routes: false, error: true, needsSignIn: true),
        ]))
        #expect(texts(model.profiles[0]) == ["3 peers"])
        #expect(model.profiles[1].status == nil)
        #expect(model.profiles[2].status == ProfileStatus(
            segments: [StatusSegment(text: "Error", style: .warning)], opensURL: nil, hasSubmenu: true))
        #expect(model.profiles.map(\.isOn) == [true, false, true])
        #expect(model.profiles[2].loginURL == URL(string: "https://login.example/a"))
        #expect(model.profiles[2].errorMessage == "boom")
        #expect(!model.needsOperator)
        #expect(model.operatorName == "alice")
        #expect(model.exitNode == nil)
    }

    @Test func testPausedDaemonDisablesActions() {
        let paused = Profile(id: "p1", name: "home", enabled: true, runtimeState: "down")
        let model = MenuModel.build(snapshot: snapshot(state: "down", profiles: [paused]), error: nil, currentUID: "501", remembered: nil)
        #expect(model.header.status == "Off")
        #expect(model.icon == .paused)
        #expect(model.glyph == .off)
        #expect(model.profiles[0].stateLine == "Off")
        #expect(model.profiles[0].accessory == .toggle)
        #expect(texts(model.profiles[0]) == ["Paused"])
        #expect(!model.profiles[0].isActionable)
    }

    @Test func testSingleProfileHeader() {
        func status(_ profiles: [Profile]) -> String {
            MenuModel.build(snapshot: snapshot(profiles: profiles), error: nil, currentUID: "501", remembered: nil).header.status
        }
        #expect(status([home]) == "Connected")
        #expect(status([work]) == "Not connected")
        #expect(status([]) == "No connections yet")
    }

    @Test func testOperatorPrompt() {
        let other = MenuModel.build(snapshot: snapshot(profiles: [home]), error: nil, currentUID: "502", remembered: nil)
        #expect(other.needsOperator)
        let unset = MenuModel.build(snapshot: snapshot(profiles: [home], operatorInfo: Operator()), error: nil, currentUID: "501", remembered: nil)
        #expect(unset.needsOperator)
        #expect(unset.operatorName == nil)
        let root = MenuModel.build(snapshot: snapshot(profiles: [home], operatorInfo: Operator()), error: nil, currentUID: "0", remembered: nil)
        #expect(!root.needsOperator)
        let oldDaemon = MenuModel.build(snapshot: snapshot(profiles: [home], operatorInfo: nil), error: nil, currentUID: "501", remembered: nil)
        #expect(!oldDaemon.needsOperator)
    }

    @Test func testExitNodesGroupedByProfileAndCountry() throws {
        let workOn = Profile(id: "p2", name: "work", enabled: true, runtimeState: "running")
        let nodes = ExitNodes(
            selected: SelectedExitNode(profileID: "p2", profileName: "work", nodeID: "n3", dnsName: "relay.work.ts.net.", state: "installed"),
            available: [
                AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net."),
                AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "n5", dnsName: "attic.home.ts.net.", online: false),
                AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "m2", dnsName: "us-nyc-wg-002.mullvad.ts.net.",
                                  location: ExitNodeLocation(country: "USA", city: "New York", priority: 10)),
                AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "m1", dnsName: "de-ber-wg-001.mullvad.ts.net.",
                                  location: ExitNodeLocation(country: "Germany", city: "Berlin", priority: 50)),
                AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "m3", dnsName: "de-fra-wg-001.mullvad.ts.net.",
                                  location: ExitNodeLocation(country: "Germany", city: "Frankfurt")),
                AvailableExitNode(profileID: "p2", profileName: "work", nodeID: "n3", dnsName: "relay.work.ts.net."),
            ])
        let model = MenuModel.build(snapshot: snapshot(profiles: [home, workOn], exitNodes: nodes), error: nil, currentUID: "501", remembered: nil)
        #expect(model.icon == .badges([
            ProfileBadge(label: "H", connected: true, routes: false, error: false),
            ProfileBadge(label: "W", connected: true, routes: false, error: false),
        ]))
        let section = try #require(model.exitNode)
        #expect(section.value == "relay")
        #expect(section.badge == "W")
        #expect(section.isOn)
        #expect(!section.isWarning)
        #expect(section.note == nil)
        #expect(section.lastUsed == nil)

        #expect(section.groups.map(\.profileName) == ["home", "work"])
        let homeGroup = section.groups[0]
        #expect(homeGroup.nodes.map(\.title) == ["attic", "gateway"])
        #expect(homeGroup.nodes.map(\.isOnline) == [false, true])
        #expect(homeGroup.countries.map(\.name) == ["Germany", "USA"])
        #expect(homeGroup.countries[0].nodes.map(\.title) == ["Berlin — de-ber-wg-001", "Frankfurt — de-fra-wg-001"])
        #expect(!homeGroup.countries[0].containsSelection)
        #expect(section.groups[1].nodes.map(\.isSelected) == [true])
        #expect(section.groups[1].nodes[0].ref == ExitNodeRef(profileName: "work", nodeID: "n3", label: "relay"))
    }

    // "Send All Traffic Through This Tailnet", one item per connection.

    private func allTraffic(_ profiles: [Profile], _ nodes: ExitNodes = ExitNodes(), state: String = "up") -> [AllTrafficItem] {
        MenuModel.build(snapshot: snapshot(state: state, profiles: profiles, exitNodes: nodes), error: nil,
                        currentUID: "501", remembered: nil).profiles.map(\.allTraffic)
    }

    private let gateway = AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net.")
    private let workOn = Profile(id: "p2", name: "work", enabled: true, runtimeState: "running")

    @Test func testAllTrafficSaysWhenTheTailnetHasNoExitNode() {
        let item = allTraffic([home])[0]
        #expect(!item.isOn)
        #expect(!item.isEnabled)
        #expect(item.detail == "This tailnet has no exit node, so this is not available")
        #expect(item.target == nil)
        #expect(item.choice == nil)
    }

    @Test func testAllTrafficWithOneExitNodeIsASwitch() {
        let item = allTraffic([home], ExitNodes(available: [gateway]))[0]
        #expect(!item.isOn)
        #expect(item.isEnabled)
        #expect(item.target == ExitNodeRef(profileName: "home", nodeID: "n1", label: "gateway"))
        #expect(item.detail == "Through gateway, this tailnet’s exit node")
        #expect(item.choice == nil)
    }

    @Test func testAllTrafficThatIsOnCanBeTurnedOff() {
        let nodes = ExitNodes(
            selected: SelectedExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net."),
            available: [gateway])
        let item = allTraffic([home], nodes)[0]
        #expect(item.isOn)
        #expect(item.isEnabled)
        #expect(!item.isWarning)
        #expect(item.target == nil)
        #expect(item.detail == "All traffic leaves through gateway")
    }

    @Test func testAllTrafficHeldByAnotherConnectionCanBeMoved() {
        let nodes = ExitNodes(
            selected: SelectedExitNode(profileID: "p2", profileName: "work", nodeID: "n3", dnsName: "relay.work.ts.net."),
            available: [gateway, AvailableExitNode(profileID: "p2", profileName: "work", nodeID: "n3", dnsName: "relay.work.ts.net.")])
        let items = allTraffic([home, workOn], nodes)
        #expect(!items[0].isOn)
        #expect(items[0].isEnabled)
        #expect(items[0].target?.nodeID == "n1")
        #expect(items[0].detail == "Now through work — choosing this moves it here")
        #expect(items[1].isOn)
        #expect(items[1].detail == "All traffic leaves through relay")
    }

    @Test func testAllTrafficWithSeveralExitNodesOpensAChoice() throws {
        let berlin = AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "m1", dnsName: "de-ber-wg-001.mullvad.ts.net.",
                                       location: ExitNodeLocation(country: "Germany", city: "Berlin"))
        let off = allTraffic([home], ExitNodes(available: [gateway, berlin]))[0]
        #expect(off.isEnabled)
        #expect(off.target == nil)
        #expect(off.detail == "Choose one of 2 exit nodes")
        let choice = try #require(off.choice)
        #expect(choice.nodes.map(\.title) == ["gateway"])
        #expect(choice.countries.map(\.name) == ["Germany"])

        let selected = SelectedExitNode(profileID: "p1", profileName: "home", nodeID: "m1", dnsName: "de-ber-wg-001.mullvad.ts.net.")
        let on = allTraffic([home], ExitNodes(selected: selected, available: [gateway, berlin]))[0]
        #expect(on.isOn)
        #expect(on.choice != nil)
        #expect(on.detail == "All traffic leaves through de-ber-wg-001")
    }

    @Test func testAllTrafficNeedsARunningConnection() {
        let connecting = Profile(id: "p3", name: "lab", enabled: true, runtimeState: "starting")
        let items = allTraffic([work, connecting], ExitNodes(available: [gateway]))
        #expect(!items[0].isEnabled)
        #expect(items[0].detail == "Turn this connection on to use this")
        #expect(!items[1].isEnabled)
        #expect(items[1].detail == "Available once this connection is connected")

        let paused = allTraffic([home], ExitNodes(available: [gateway]), state: "down")[0]
        #expect(!paused.isEnabled)
        #expect(paused.detail == "Turn on tailmix to use this")
    }

    @Test func testAllTrafficWaitingForItsConnectionCanStillBeTurnedOff() {
        let nodes = ExitNodes(selected: SelectedExitNode(profileID: "p2", profileName: "work", nodeID: "n3", dnsName: "",
                                                         state: "waiting", reason: "profile_unavailable"))
        let items = allTraffic([home, work], nodes)
        #expect(items[1].isOn)
        #expect(items[1].isEnabled)
        #expect(items[1].isWarning)
        #expect(items[1].detail == "Waiting for this connection to connect")
        // The other connection has no exit node of its own, and says so.
        #expect(!items[0].isEnabled)
        #expect(items[0].detail == "This tailnet has no exit node, so this is not available")
    }

    @Test func testAllTrafficWithItsOnlyExitNodeOffline() {
        var offline = gateway
        offline.online = false
        let item = allTraffic([home], ExitNodes(available: [offline]))[0]
        #expect(!item.isEnabled)
        #expect(item.target == nil)
        #expect(item.detail == "gateway, this tailnet’s exit node, is offline")
    }

    // "Look Up Everything Through This Tailnet", one item per connection.
    // The sample statuses follow what the service's policy
    // (routingpolicy.BuildDNS) reports for these states; Fixtures.dnsStatus
    // holds one such report whole.

    /// A connection that is connected and uses its tailnet's names. source
    /// is what the tailnet names for every other name: "fallback" resolvers,
    /// "default" ones (its admin's order), or nothing.
    private func connection(_ id: String, _ name: String, offers source: String? = nil, enabled: Bool = true,
                            runtimeState: String = "running", usesNames: Bool = true) -> Profile {
        var routes = [AvailableDNSRoute(domain: "\(name).example.net", source: "magicdns"),
                      AvailableDNSRoute(domain: "corp.example.com", source: "split-dns")]
        if let source { routes.append(AvailableDNSRoute(domain: ".", source: source)) }
        return Profile(id: id, name: name, enabled: enabled, runtimeState: runtimeState, acceptAllDNSRoutes: usesNames,
                       availableDNSRoutes: runtimeState == "running" ? routes : [])
    }

    private func rootRoute(_ id: String, _ name: String, source: String = "", state: String = "installed",
                           reason: String = "") -> DNSRouteBinding {
        DNSRouteBinding(domain: ".", profileID: id, profileName: name, source: source, state: state, reason: reason)
    }

    /// offAtThisLocation names connections whose names the network location
    /// switched off: the service leaves those out of acceptAllProfiles.
    private func lookUp(_ profiles: [Profile], bindings: [DNSRouteBinding] = [], imported: [DNSRouteBinding] = [],
                        automatic: [DNSRouteBinding] = [], offAtThisLocation: [String] = [], state: String = "up",
                        version: String? = "v0.2.0-dev.96") -> [LookUpEverythingItem] {
        let inUse = profiles.filter { $0.acceptAllDNSRoutes && !offAtThisLocation.contains($0.name) }
            .map { AcceptAllProfile(profileID: $0.id, profileName: $0.name) }
        // Other routes surround the root route, as in a real status.
        let other = DNSRouteBinding(domain: "corp.example.com", profileID: "p1", profileName: "home", source: "split-dns")
        let routes = DNSRoutes(acceptAllProfiles: inUse, bindings: bindings, imported: [other] + imported, automatic: automatic)
        let snapshot = Snapshot(status: Status(state: state, profiles: profiles, dnsRoutes: routes), exitNodes: ExitNodes(),
                                operatorInfo: Operator(uid: "501", username: "alice"), serviceVersion: version)
        return MenuModel.build(snapshot: snapshot, error: nil, currentUID: "501", remembered: nil).profiles.map(\.lookUpEverything)
    }

    @Test func testLookUpEverythingSaysWhenTheTailnetNamesNoServers() {
        let wireGuard = Profile(id: "p3", name: "lab", kind: "wireguard", enabled: true, runtimeState: "running")
        let wireGuardOff = Profile(id: "p4", name: "site", kind: "wireguard", enabled: false, runtimeState: "disabled")
        for item in lookUp([connection("p1", "home"), wireGuard, wireGuardOff]) {
            #expect(!item.isOn)
            #expect(!item.isEnabled)
            #expect(item.click == .nothing)
            #expect(item.detail == "This tailnet names no DNS servers for other names, so this is not available")
        }
    }

    @Test func testLookUpEverythingWithAFallbackIsASwitch() {
        let items = lookUp([connection("p1", "home"), connection("p2", "work", offers: "fallback")])
        #expect(!items[1].isOn)
        #expect(items[1].isEnabled)
        #expect(items[1].click == .bind)
        #expect(!items[1].holdsBinding)
        #expect(!items[1].isWarning)
        #expect(items[1].detail == "Off: your network’s own DNS answers other names")
        #expect(!items[0].isEnabled)

        // With an exit node on, its tailnet answers the names no route covers.
        let exitNode = DNSRouteBinding(domain: ".", profileID: "p1", profileName: "home", source: "exit-node",
                                       state: "installed", reason: "partially_overridden")
        let behindExitNode = lookUp([connection("p1", "home"), connection("p2", "work", offers: "fallback")], automatic: [exitNode])[1]
        #expect(behindExitNode.click == .bind)
        #expect(behindExitNode.detail == "Off: home, the exit node’s tailnet, answers other names")
        let itself = lookUp([connection("p1", "home", offers: "fallback")], automatic: [exitNode])[0]
        #expect(itself.click == .bind)
        #expect(itself.detail == "Off: this tailnet answers other names while all traffic goes through it")
    }

    @Test func testLookUpEverythingThatIsOnCanBeTurnedOff() {
        let items = lookUp([connection("p1", "home"), connection("p2", "work", offers: "fallback")],
                           bindings: [rootRoute("p2", "work", source: "fallback")])
        #expect(items[1].isOn)
        #expect(items[1].isEnabled)
        #expect(items[1].click == .unbind)
        #expect(items[1].holdsBinding)
        #expect(!items[1].isWarning)
        #expect(items[1].detail == "This tailnet’s DNS servers answer all other names")
        #expect(!items[0].isOn)
        #expect(!items[0].holdsBinding)
    }

    @Test func testLookUpEverythingThatWaitsSaysWhyAndCanStillBeTurnedOff() {
        // The connection it was chosen for is switched off.
        let waiting = [rootRoute("p2", "work", state: "waiting", reason: "profile_unavailable")]
        let off = lookUp([connection("p1", "home", offers: "fallback"),
                          connection("p2", "work", enabled: false, runtimeState: "disabled")], bindings: waiting)
        #expect(off[1].isOn)
        #expect(off[1].click == .unbind)
        #expect(off[1].isWarning)
        #expect(off[1].detail == "Waiting: this connection is off")
        // The choice keeps its place: the other connection says who holds it.
        #expect(!off[0].isOn)
        #expect(off[0].click == .move)
        #expect(off[0].detail == "Chosen for work, which is not connected — choosing this moves it here")

        let connecting = lookUp([connection("p2", "work", runtimeState: "starting")], bindings: waiting)[0]
        #expect(connecting.isOn)
        #expect(connecting.click == .unbind)
        #expect(connecting.detail == "Waiting for this connection to connect")

        // Chosen for a tailnet that names no servers for other names.
        let nothingOffered = [rootRoute("p2", "work", state: "waiting", reason: "dns_route_not_advertised")]
        let unserved = lookUp([connection("p1", "home", offers: "fallback"), connection("p2", "work")], bindings: nothingOffered)
        #expect(unserved[1].isOn)
        #expect(unserved[1].click == .unbind)
        #expect(unserved[1].isWarning)
        #expect(unserved[1].detail == "Waiting: this tailnet names no DNS servers for other names")
        #expect(unserved[0].click == .move)
        #expect(unserved[0].detail == "Chosen for work, whose tailnet names no DNS servers — choosing this moves it here")
    }

    @Test func testLookUpEverythingOrderedByTheAdminIsOnAndFixed() {
        let items = lookUp([connection("p1", "home", offers: "fallback"), connection("p2", "work", offers: "default")],
                           imported: [rootRoute("p2", "work", source: "default")])
        #expect(items[1].isOn)
        #expect(!items[1].isEnabled)
        #expect(items[1].click == .nothing)
        #expect(!items[1].holdsBinding)
        #expect(items[1].detail == "Set by this tailnet’s admin")
        // The other tailnet's fallback can still be chosen over it.
        #expect(!items[0].isOn)
        #expect(items[0].click == .move)
        #expect(items[0].detail == "Now through work, set by its admin — choosing this moves it here")
    }

    @Test func testLookUpEverythingHeldByAnotherConnectionCanBeMoved() {
        // "home" was chosen; the order of work's admin stands back.
        let items = lookUp([connection("p1", "home", offers: "fallback"), connection("p2", "work", offers: "default")],
                           bindings: [rootRoute("p1", "home", source: "fallback")],
                           imported: [rootRoute("p2", "work", source: "default", state: "overridden", reason: "explicit_override")])
        #expect(items[0].isOn)
        #expect(items[0].click == .unbind)
        #expect(!items[1].isOn)
        #expect(items[1].isEnabled)
        #expect(items[1].click == .move)
        #expect(!items[1].holdsBinding)
        #expect(items[1].detail == "Now through home — choosing this moves it here")
    }

    @Test func testLookUpEverythingOrderedByTwoAdminsIsUsedByNeither() {
        let undecided = [rootRoute("", "", state: "waiting", reason: "ambiguous_route")]
        let items = lookUp([connection("p1", "home", offers: "default"), connection("p2", "work", offers: "default"),
                            connection("p3", "lab", offers: "fallback")], imported: undecided)
        #expect(items.map(\.isOn) == [false, false, false])
        #expect(items.map(\.click) == [.move, .move, .move])
        #expect(items[0].detail == "Undecided between this tailnet and work — choosing this settles it here")
        #expect(items[1].detail == "Undecided between this tailnet and home — choosing this settles it here")
        #expect(items[2].detail == "Undecided between home and work — choosing this moves it here")
    }

    @Test func testLookUpEverythingNeedsTheTailnetsNames() {
        let unused = lookUp([connection("p2", "work", offers: "fallback", usesNames: false)])[0]
        #expect(!unused.isOn)
        #expect(!unused.isEnabled)
        #expect(unused.detail == "Turn on “Use This Tailnet’s Names” to use this")

        // Names that are in use, but switched off where this Mac is now.
        let atHome = lookUp([connection("p2", "work", offers: "default")], offAtThisLocation: ["work"])[0]
        #expect(!atHome.isOn)
        #expect(!atHome.isEnabled)
        #expect(atHome.detail == "This tailnet’s names are off at this location, so this is not available")

        // A choice does not depend on the names: the service keeps a binding
        // in effect without them, so the item shows it and lets it go.
        let chosenBefore = lookUp([connection("p2", "work", offers: "fallback", usesNames: false)],
                                  bindings: [rootRoute("p2", "work", source: "fallback")])[0]
        #expect(chosenBefore.isOn)
        #expect(chosenBefore.click == .unbind)
        #expect(chosenBefore.detail == "This tailnet’s DNS servers answer all other names")
    }

    @Test func testLookUpEverythingNeedsARunningConnection() {
        let items = lookUp([connection("p1", "home", enabled: false, runtimeState: "disabled"),
                            connection("p2", "work", runtimeState: "starting")])
        #expect(!items[0].isEnabled)
        #expect(items[0].detail == "Turn this connection on to use this")
        #expect(!items[1].isEnabled)
        #expect(items[1].detail == "Available once this connection is connected")

        // tailmix is off: no connection reports anything, a choice waits.
        let paused = lookUp([connection("p1", "home", runtimeState: "down"), connection("p2", "work", runtimeState: "down")],
                            bindings: [rootRoute("p2", "work", state: "waiting", reason: "profile_unavailable")], state: "down")
        #expect(paused.map(\.isEnabled) == [false, false])
        #expect(paused.map(\.isOn) == [false, true])
        #expect(paused.map(\.detail) == ["Turn on tailmix to use this", "Turn on tailmix to use this"])
    }

    @Test func testLookUpEverythingNeedsAServiceThatReportsFallbacks() {
        // An older service calls a fallback "default" and imports it: the
        // item cannot tell it from an admin's order.
        let profiles = [connection("p1", "home"), connection("p2", "work", offers: "default")]
        let imported = [rootRoute("p2", "work", source: "default")]
        for version in ["v0.2.0-dev.95", nil] {
            let item = lookUp(profiles, imported: imported, version: version)[1]
            #expect(!item.isOn)
            #expect(!item.isEnabled)
            #expect(item.detail == "Update the service to use this")
        }
        // A choice made on the command line still shows.
        let bound = lookUp(profiles, bindings: [rootRoute("p2", "work", source: "default")], version: "v0.2.0-dev.95")[1]
        #expect(bound.isOn)
        #expect(bound.holdsBinding)
        #expect(!bound.isEnabled)
        #expect(bound.detail == "Update the service to use this")
    }

    @Test(arguments: ["v0.2.0-dev.96", "0.2.0-dev.96", "v0.2.0-dev.101", "v0.2.0-dev.20261201", "v0.2.0", "0.2.0", "v0.2.1-dev.1",
                      "v0.3.0-alpha.2", "v1.0.0", " v0.2.0-dev.96\n", "v0.2.0-dev.96+build.5"])
    func testServiceReportsFallbackFrom(_ version: String) {
        #expect(MenuModel.serviceReportsFallback(version))
    }

    @Test(arguments: ["v0.2.0-dev.95", "0.2.0-dev.9", "v0.2.0-dev.82", "v0.1.22", "v0.2.0-alpha.200", "v0.2.0-dev", "v0.2.0-dev.ERR-BuildInfo",
                      "v0.2.0-dev.96.1", "v0.2", "tailmix v0.2.0", "dev", ""])
    func testServiceDoesNotReportFallbackFrom(_ version: String) {
        #expect(!MenuModel.serviceReportsFallback(version))
    }

    @Test func testServiceWithoutAVersionCountsAsOld() {
        #expect(!MenuModel.serviceReportsFallback(nil))
    }

    @Test func testLookUpEverythingFromADecodedStatus() throws {
        let status = try JSONDecoder().decode(Status.self, from: Data(Fixtures.dnsStatus.utf8))
        let snapshot = Snapshot(status: status, exitNodes: ExitNodes(), operatorInfo: nil, serviceVersion: "v0.2.0-dev.96")
        let items = MenuModel.build(snapshot: snapshot, error: nil, currentUID: "501", remembered: nil).profiles.map(\.lookUpEverything)
        #expect(items[0].isOn)
        #expect(items[0].holdsBinding)
        #expect(items[0].click == .unbind)
        #expect(items[0].detail == "This tailnet’s DNS servers answer all other names")
        #expect(!items[1].isOn)
        #expect(items[1].click == .move)
        #expect(items[1].detail == "Now through home — choosing this moves it here")
    }

    @Test func testSelectedExitNodeWaiting() {
        let nodes = ExitNodes(selected: SelectedExitNode(profileID: "p2", profileName: "work", nodeID: "n3", dnsName: "", state: "waiting", reason: "profile_unavailable"))
        let model = MenuModel.build(snapshot: snapshot(profiles: [home, work], exitNodes: nodes), error: nil, currentUID: "501", remembered: nil)
        #expect(model.icon == .badges([
            ProfileBadge(label: "H", connected: true, routes: false, error: false),
            ProfileBadge(label: "W", connected: false, routes: false, error: false),
        ]))
        #expect(model.exitNode?.value == "n3")
        #expect(model.exitNode?.badge == "W")
        #expect(model.exitNode?.isWarning == true)
        #expect(model.exitNode?.note == "Waiting for work to connect")
        #expect(model.exitNode?.isOn == true)
        #expect(model.exitNode?.lastUsed == nil)
    }

    @Test func testRememberedExitNodeCanBeTurnedBackOn() {
        let remembered = ExitNodeRef(profileName: "home", nodeID: "n1", label: "gateway")
        let available = ExitNodes(available: [AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net.")])
        let on = MenuModel.build(snapshot: snapshot(profiles: [home], exitNodes: available), error: nil, currentUID: "501", remembered: remembered)
        #expect(on.exitNode?.value == "None")
        #expect(on.exitNode?.isOn == false)
        #expect(on.exitNode?.isWarning == false)
        #expect(on.exitNode?.note == nil)
        #expect(on.exitNode?.lastUsed == LastUsedExitNode(ref: remembered, title: "Last used: gateway (home)", isActionable: true))
    }

    @Test func testLastUsedUnavailable() {
        let remembered = ExitNodeRef(profileName: "home", nodeID: "n1", label: "gateway")
        let gone = MenuModel.build(snapshot: snapshot(profiles: [home]), error: nil, currentUID: "501", remembered: remembered)
        #expect(gone.exitNode?.value == "None")
        #expect(gone.exitNode?.lastUsed == LastUsedExitNode(ref: remembered, title: "Last used: gateway (home)", isActionable: false))
        #expect(gone.exitNode?.isWarning == false)
        #expect(gone.exitNode?.note == nil)
    }

    @Test func testLastUsedWhilePaused() {
        let remembered = ExitNodeRef(profileName: "home", nodeID: "n1", label: "gateway")
        let pausedHome = Profile(id: "p1", name: "home", enabled: true, runtimeState: "down")
        let available = ExitNodes(available: [AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net.")])
        let paused = MenuModel.build(snapshot: snapshot(state: "down", profiles: [pausedHome], exitNodes: available),
                                     error: nil, currentUID: "501", remembered: remembered)
        #expect(paused.exitNode?.lastUsed?.ref == remembered)
        #expect(paused.exitNode?.lastUsed?.isActionable == false)
    }

    @Test func testLastUsedHiddenWhileSelected() {
        let remembered = ExitNodeRef(profileName: "home", nodeID: "n1", label: "gateway")
        let nodes = ExitNodes(
            selected: SelectedExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net.", state: "installed"),
            available: [AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net.")])
        let model = MenuModel.build(snapshot: snapshot(profiles: [home], exitNodes: nodes), error: nil, currentUID: "501", remembered: remembered)
        #expect(model.exitNode?.value == "gateway")
        #expect(model.exitNode?.lastUsed == nil)
    }

    @Test func testNoExitNodeChosenYet() {
        let available = ExitNodes(available: [AvailableExitNode(profileID: "p1", profileName: "home", nodeID: "n1", dnsName: "gateway.home.ts.net.")])
        let model = MenuModel.build(snapshot: snapshot(profiles: [home], exitNodes: available), error: nil, currentUID: "501", remembered: nil)
        #expect(model.exitNode?.value == "None")
        #expect(model.exitNode?.isOn == false)
        #expect(model.exitNode?.isWarning == false)
        #expect(model.exitNode?.note == nil)
        #expect(model.exitNode?.badge == nil)
        #expect(model.exitNode?.lastUsed == nil)
    }

    @Test func testBadgeLabels() {
        #expect(MenuModel.badgeLabels(["home", "work"]) == ["H", "W"])
        #expect(MenuModel.badgeLabels(["home", "hq"]) == ["Ho", "Hq"])
        #expect(MenuModel.badgeLabels(["home", "homelab"]) == ["Home", "Homel"])
        #expect(MenuModel.badgeLabels(["a"]) == ["A"])
        #expect(MenuModel.badgeLabels([]) == [])
        #expect(MenuModel.badgeLabels([""]) == [""])
    }

    private func badges(_ profiles: [Profile]) -> IconState {
        MenuModel.build(snapshot: snapshot(profiles: profiles), error: nil, currentUID: "501", remembered: nil).icon
    }

    @Test func testBadgesAtHomeWithWorkOff() {
        let atHome = Profile(name: "home", enabled: true, runtimeState: "running", routesInEffect: false)
        #expect(badges([atHome, work]) == .badges([
            ProfileBadge(label: "H", connected: true, routes: false, error: false),
            ProfileBadge(label: "W", connected: false, routes: false, error: false),
        ]))
    }

    @Test func testBadgesBothOnWithRoutes() {
        let homeOn = Profile(name: "home", enabled: true, runtimeState: "running", routesInEffect: true)
        let workOn = Profile(name: "work", enabled: true, runtimeState: "running", routesInEffect: true)
        #expect(badges([homeOn, workOn]) == .badges([
            ProfileBadge(label: "H", connected: true, routes: true, error: false),
            ProfileBadge(label: "W", connected: true, routes: true, error: false),
        ]))
    }

    @Test func testBadgesAwayWithHomeRoutesOn() {
        let away = Profile(name: "home", enabled: true, runtimeState: "running", routesInEffect: true)
        let workOn = Profile(name: "work", enabled: true, runtimeState: "running", routesInEffect: false)
        #expect(badges([away, workOn]) == .badges([
            ProfileBadge(label: "H", connected: true, routes: true, error: false),
            ProfileBadge(label: "W", connected: true, routes: false, error: false),
        ]))
    }

    @Test func testBadgesHomeError() {
        let broken = Profile(name: "home", enabled: true, runtimeState: "error", lastError: "boom", routesInEffect: true)
        #expect(badges([broken, work]) == .badges([
            ProfileBadge(label: "H", connected: false, routes: false, error: true),
            ProfileBadge(label: "W", connected: false, routes: false, error: false),
        ]))
    }

    /// Friday 2026-11-27 10:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_795_773_600)

    private func expiring(_ expiry: Date?, state: String = "running") -> Profile {
        Profile(name: "home", enabled: true, runtimeState: state, peerCount: 2, keyExpiry: expiry)
    }

    @Test func testIsExpiringSoon() {
        let window = MenuModel.expiryWarning
        #expect(window == 3 * 24 * 3600)
        #expect(MenuModel.isExpiringSoon(expiring(now.addingTimeInterval(window)), now: now))
        #expect(MenuModel.isExpiringSoon(expiring(now.addingTimeInterval(1)), now: now))
        #expect(!MenuModel.isExpiringSoon(expiring(now.addingTimeInterval(window + 1)), now: now))
        #expect(!MenuModel.isExpiringSoon(expiring(now.addingTimeInterval(-1)), now: now))
        #expect(!MenuModel.isExpiringSoon(expiring(now), now: now))
        #expect(!MenuModel.isExpiringSoon(expiring(nil), now: now))
        #expect(!MenuModel.isExpiringSoon(expiring(now.addingTimeInterval(3600), state: "starting"), now: now))
        #expect(!MenuModel.isExpiringSoon(expiring(now.addingTimeInterval(3600), state: "needs-login"), now: now))
    }

    @Test func testExpiryWeekday() {
        let utc = TimeZone(identifier: "UTC")!
        let posix = Locale(identifier: "en_US_POSIX")
        #expect(MenuModel.expiryWeekday(now, locale: posix, timeZone: utc) == "Fri")
        #expect(MenuModel.expiryWeekday(now, locale: posix, timeZone: TimeZone(identifier: "Pacific/Honolulu")!) == "Fri")
        #expect(MenuModel.expiryWeekday(now.addingTimeInterval(-11 * 3600), locale: posix, timeZone: utc) == "Thu")
    }

    @Test func testBadgeFlags() {
        let needsLogin = Profile(name: "home", enabled: true, runtimeState: "needs-login",
                                 keyExpiry: now.addingTimeInterval(3600), keyExpired: true)
        let soon = Profile(name: "work", enabled: true, runtimeState: "running", keyExpiry: now.addingTimeInterval(3600))
        let later = Profile(name: "lab", enabled: true, runtimeState: "running", keyExpiry: now.addingTimeInterval(10 * 24 * 3600))
        let model = MenuModel.build(snapshot: snapshot(profiles: [needsLogin, soon, later]), error: nil,
                                    currentUID: "501", remembered: nil, now: now)
        #expect(model.icon == .badges([
            ProfileBadge(label: "H", connected: false, routes: false, error: false, needsSignIn: true),
            ProfileBadge(label: "W", connected: true, routes: false, error: false, expiringSoon: true),
            ProfileBadge(label: "L", connected: true, routes: false, error: false),
        ]))
    }

    @Test func testExpiringRowDetail() {
        let utc = TimeZone(identifier: "UTC")!
        let posix = Locale(identifier: "en_US_POSIX")
        // now is Friday 10:00 UTC; this expiry is the same Friday at 20:00.
        let model = MenuModel.build(snapshot: snapshot(profiles: [expiring(now.addingTimeInterval(10 * 3600))]), error: nil,
                                    currentUID: "501", remembered: nil, now: now, locale: posix, timeZone: utc)
        #expect(model.profiles[0].status?.segments == [
            StatusSegment(text: "2 peers", style: .secondary),
            StatusSegment(text: "key expires Fri", style: .warning)])

        let notSoon = MenuModel.build(snapshot: snapshot(profiles: [expiring(now.addingTimeInterval(4 * 24 * 3600))]), error: nil,
                                      currentUID: "501", remembered: nil, now: now, locale: posix, timeZone: utc)
        #expect(texts(notSoon.profiles[0]) == ["2 peers"])
    }

    @Test func testSegmentOrderWithLocationAndExpiry() throws {
        let utc = TimeZone(identifier: "UTC")!
        let posix = Locale(identifier: "en_US_POSIX")
        let profile = Profile(
            name: "home", enabled: true, runtimeState: "running", peerCount: 2,
            acceptAllRoutes: true, acceptAllDNSRoutes: true, routesInEffect: false,
            location: ProfileLocation(
                supported: true, enabled: true, current: "home", override: "",
                networkAvailable: true, onHomeNetwork: true),
            keyExpiry: now.addingTimeInterval(10 * 3600))
        let model = MenuModel.build(snapshot: snapshot(profiles: [profile]), error: nil,
                                    currentUID: "501", remembered: nil, now: now, locale: posix, timeZone: utc)
        let row = try #require(model.profiles.first)
        #expect(row.status?.segments == [
            StatusSegment(text: "2 peers", style: .secondary),
            StatusSegment(text: "at home, routes off", style: .secondary),
            StatusSegment(text: "key expires Fri", style: .warning)])
    }

    @Test func testOnePeerAndZeroPeers() {
        #expect(texts(row(Profile(name: "home", enabled: true, runtimeState: "running", peerCount: 1))) == ["1 peer"])
        #expect(texts(row(Profile(name: "home", enabled: true, runtimeState: "running", peerCount: 0))) == ["Connected"])
    }

    @Test func testConnecting() {
        #expect(texts(row(Profile(name: "home", enabled: true, runtimeState: "starting"))) == ["Connecting…"])
    }

    @Test func testErrorStateWithoutMessage() {
        let profile = row(Profile(name: "home", enabled: true, runtimeState: "error", lastError: ""))
        #expect(profile.status == ProfileStatus(
            segments: [StatusSegment(text: "Error", style: .warning)], opensURL: nil, hasSubmenu: false))
    }

    @Test func testErrorShownForOffProfile() {
        let profile = row(Profile(name: "home", enabled: false, runtimeState: "disabled", lastError: "x"))
        #expect(profile.status == ProfileStatus(
            segments: [StatusSegment(text: "Error", style: .warning)], opensURL: nil, hasSubmenu: true))
        #expect(profile.errorMessage == "x")
    }

    @Test func testErrorWinsOverLogin() {
        let profile = row(Profile(name: "home", enabled: true, runtimeState: "needs-login",
                                  authURL: "https://login.example/a", lastError: "boom"))
        #expect(profile.status == ProfileStatus(
            segments: [StatusSegment(text: "Error", style: .warning)], opensURL: nil, hasSubmenu: true))
        #expect(profile.loginURL == URL(string: "https://login.example/a"))
    }

    @Test func testOtherStates() {
        #expect(texts(row(Profile(name: "home", enabled: true, runtimeState: "down"))) == ["Paused"])
        #expect(texts(row(Profile(name: "home", enabled: true, runtimeState: "disabled"))) == ["Disconnected"])
        #expect(row(Profile(name: "home", enabled: true, runtimeState: "odd")).status == ProfileStatus(
            segments: [StatusSegment(text: "odd", style: .secondary)], opensURL: nil, hasSubmenu: false))
    }

    @Test func testWaitingForLogin() {
        let waiting = Profile(name: "home", enabled: true, runtimeState: "needs-login", keyExpired: true)
        let withLink = Profile(name: "work", enabled: true, runtimeState: "needs-login", authURL: "https://login.example/a")
        let model = MenuModel.build(snapshot: snapshot(profiles: [waiting, withLink, home]), error: nil, currentUID: "501", remembered: nil)
        #expect(model.profiles.map(\.waitingForLogin) == [true, false, false])
        #expect(model.profiles[0].loginURL == nil)
        #expect(model.profiles[1].loginURL == URL(string: "https://login.example/a"))
        #expect(texts(model.profiles[0]) == ["Preparing sign-in…"])
        #expect(model.profiles[0].status?.opensURL == nil)
        #expect(model.profiles[1].status == ProfileStatus(
            segments: [StatusSegment(text: "Sign In in Browser…", style: .warning)],
            opensURL: URL(string: "https://login.example/a"), hasSubmenu: false))
    }

    private func locationRow(
        current: String = "home", override: String = "", routesInEffect: Bool = false,
        acceptAllRoutes: Bool = true, acceptAllDNSRoutes: Bool = true,
        networkAvailable: Bool = true, onHomeNetwork: Bool = false, state: String = "up"
    ) throws -> ProfileRow {
        let profile = Profile(
            name: "home", enabled: true, runtimeState: state == "down" ? "down" : "running",
            acceptAllRoutes: acceptAllRoutes, acceptAllDNSRoutes: acceptAllDNSRoutes, routesInEffect: routesInEffect,
            location: ProfileLocation(
                supported: true, enabled: true, current: current, override: override,
                networkAvailable: networkAvailable, onHomeNetwork: onHomeNetwork))
        let model = MenuModel.build(snapshot: snapshot(state: state, profiles: [profile]), error: nil, currentUID: "501", remembered: nil)
        return try #require(model.profiles.first)
    }

    @Test func testNoLocationRowWithoutLocation() {
        let model = MenuModel.build(snapshot: snapshot(profiles: [home]), error: nil, currentUID: "501", remembered: nil)
        #expect(model.profiles[0].location == nil)
    }

    @Test func testLocationSummary() throws {
        #expect(try locationRow(current: "home", routesInEffect: false).location?.summary == "at home, routes off")
        #expect(try locationRow(current: "away", routesInEffect: true).location?.summary == "away, routes on")
        #expect(try locationRow(current: "unknown", routesInEffect: true).location?.summary == "location unknown, routes on")
        #expect(try locationRow(current: "away", override: "off", routesInEffect: false).location?.summary == "away, routes off (override)")
        #expect(try locationRow(current: "home", override: "on", routesInEffect: true).location?.summary == "at home, routes on (override)")
        // Configured accept-all off everywhere: the word still follows routesInEffect.
        #expect(try locationRow(current: "away", routesInEffect: false, acceptAllRoutes: false, acceptAllDNSRoutes: false)
            .location?.summary == "away, routes off")
    }

    @Test func testLocationRowSegments() throws {
        let profile = try locationRow(current: "home", routesInEffect: false)
        #expect(texts(profile) == ["Connected", "at home, routes off"])
        #expect(profile.status?.segments.map(\.style) == [.secondary, .secondary])
        #expect(profile.location?.overrideTitle == "Use home routes now")
        #expect(profile.status?.hasSubmenu == true)
    }

    @Test func testLocationWithoutActionsIsPlain() throws {
        let profile = try locationRow(routesInEffect: false, acceptAllRoutes: false, acceptAllDNSRoutes: false,
                                      networkAvailable: false)
        #expect(profile.location?.hasActions == false)
        #expect(profile.status?.hasSubmenu == false)
    }

    @Test func testMarkAndForgetTitles() throws {
        let away = try #require(try locationRow(networkAvailable: true, onHomeNetwork: false).location)
        #expect(away.markTitle == "This network is home")
        #expect(away.forgetTitle == nil)

        let onHome = try #require(try locationRow(networkAvailable: true, onHomeNetwork: true).location)
        #expect(onHome.markTitle == nil)
        #expect(onHome.forgetTitle == "Forget this network")

        let offline = try #require(try locationRow(networkAvailable: false, onHomeNetwork: false).location)
        #expect(offline.markTitle == nil)
        #expect(offline.forgetTitle == nil)
    }

    @Test func testOverrideTitles() throws {
        let off = try #require(try locationRow(current: "home", routesInEffect: false).location)
        #expect(off.overrideTitle == "Use home routes now")
        #expect(off.overrideRoutes == "on")
        #expect(off.clearOverrideTitle == nil)

        let on = try #require(try locationRow(current: "away", routesInEffect: true).location)
        #expect(on.overrideTitle == "Skip home routes now")
        #expect(on.overrideRoutes == "off")
        #expect(on.clearOverrideTitle == nil)

        // Only one configured accept-all on is enough to offer "Use".
        let dnsOnly = try #require(try locationRow(routesInEffect: false, acceptAllRoutes: false, acceptAllDNSRoutes: true).location)
        #expect(dnsOnly.overrideTitle == "Use home routes now")
    }

    @Test func testUseRoutesHiddenWhenConfiguredOff() throws {
        let row = try #require(try locationRow(routesInEffect: false, acceptAllRoutes: false, acceptAllDNSRoutes: false).location)
        #expect(row.overrideTitle == nil)
        #expect(row.overrideRoutes == nil)
    }

    @Test func testOverrideSet() throws {
        let forcedOff = try #require(try locationRow(current: "away", override: "off", routesInEffect: false).location)
        #expect(forcedOff.overrideTitle == nil)
        #expect(forcedOff.overrideRoutes == nil)
        #expect(forcedOff.clearOverrideTitle == "Return to automatic")

        // Routes on under an override still offer "Skip".
        let forcedOn = try #require(try locationRow(current: "home", override: "on", routesInEffect: true).location)
        #expect(forcedOn.overrideTitle == "Skip home routes now")
        #expect(forcedOn.overrideRoutes == "off")
        #expect(forcedOn.clearOverrideTitle == "Return to automatic")
    }

    @Test func testLocationRowNotActionableWhilePaused() throws {
        let row = try locationRow(state: "down")
        #expect(row.location != nil)
        #expect(!row.isActionable)
    }

    @Test func testShortName() {
        #expect(MenuModel.shortName("gateway.home.ts.net.", fallback: "x") == "gateway")
        #expect(MenuModel.shortName("", fallback: "nID") == "nID")
        #expect(MenuModel.shortName("single", fallback: "x") == "single")
    }
}
