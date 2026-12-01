import Foundation
import Testing
@testable import TailmixKit

/// A connection's row: its state in words, what sits at its right end, and
/// the single menu bar icon.
@Suite struct ConnectionRowTests {
    private func model(_ profiles: [Profile], state: String = "up", otherClients: [String] = [], offReason: String = "",
                       signingIn: String? = nil, identities: [String: ConnectionIdentity] = [:]) -> MenuModel {
        let status = Status(state: state, profiles: profiles, otherClients: otherClients, offReason: offReason)
        return MenuModel.build(
            snapshot: Snapshot(status: status, exitNodes: ExitNodes(), operatorInfo: Operator(uid: "501", username: "ada")),
            error: nil, currentUID: "501", remembered: nil, identities: identities, signingIn: signingIn)
    }

    private let running = Profile(
        id: "p1", name: "Work", enabled: true, runtimeState: "running", selfDNSName: "ada-macbook.work.example.",
        peerCount: 11, loginName: "ada@example.com", controlURL: "https://vpn.example.com", selfIPs: ["fd7a::9", "100.64.0.9"])
    private let needsLogin = Profile(id: "p2", name: "Home", enabled: true, runtimeState: "needs-login", authURL: "https://login.example/a")
    private let off = Profile(id: "p3", name: "Lab", enabled: false, runtimeState: "disabled")

    @Test func theSecondLineStartsWithTheStateInWords() {
        let rows = model([running, needsLogin, off], identities: ["p3": ConnectionIdentity(account: "ada@example.org", server: "hs.example.org")]).profiles
        #expect(rows.map(\.stateLine) == ["Connected · vpn.example.com", "Sign-in needed", "Off · hs.example.org"])
        #expect(rows.map(\.stateIsWarning) == [false, true, false])
    }

    @Test func aConnectionWithoutAKnownServerShowsTheStateAlone() {
        #expect(model([off]).profiles[0].stateLine == "Off")
        #expect(model([Profile(name: "New", enabled: true, runtimeState: "starting")]).profiles[0].stateLine == "Connecting…")
    }

    @Test func aConnectionThatNeedsASignInShowsAButtonInPlaceOfItsSwitch() {
        #expect(model([running, needsLogin, off]).profiles.map(\.accessory) == [.toggle, .signIn, .toggle])
        let waiting = model([needsLogin], signingIn: "Home").profiles[0]
        #expect(waiting.accessory == .openAgain)
        #expect(waiting.stateLine == "Waiting for sign-in in your browser…")
        #expect(!waiting.stateIsWarning)
    }

    @Test func whileTailmixIsOffEveryRowIsOffAndKeepsItsSwitch() {
        let rows = model([running, needsLogin], state: "down").profiles
        #expect(rows.map(\.stateLine) == ["Off · vpn.example.com", "Off"])
        #expect(rows.map(\.accessory) == [.toggle, .toggle])
        #expect(rows.allSatisfy { !$0.isActionable })
    }

    @Test func aProblemIsNamedAndKeepsTheSwitch() {
        var broken = running
        broken.lastError = "boom"
        let row = model([broken]).profiles[0]
        #expect(row.stateLine == "Problem — see details")
        #expect(row.stateIsWarning)
        #expect(row.accessory == .toggle)
    }

    @Test func aRunningConnectionSaysWhoThisMacIsAndHowManyDevicesItSees() {
        let row = model([running]).profiles[0]
        #expect(row.thisMac == "ada-macbook · 100.64.0.9")
        #expect(row.deviceCount == 11)
        let stopped = model([off]).profiles[0]
        #expect(stopped.thisMac == nil)
        #expect(stopped.deviceCount == nil)
    }

    @Test func theIconHasFourStates() {
        #expect(model([off]).glyph == .off)
        #expect(model([running, off]).glyph == .connected(1))
        var second = running
        second.id = "p9"
        second.name = "Other"
        #expect(model([running, second]).glyph == .connected(2))
        #expect(model([running, needsLogin]).glyph == .attention(connected: 1))
        #expect(model([running, needsLogin], state: "down").glyph == .off)
        // A connection that is switched off asks for nothing.
        var offWithOldError = off
        offWithOldError.runtimeState = "needs-login"
        #expect(model([running, offWithOldError]).glyph == .connected(1))
    }

    @Test func saysWhatIsInTheWay() {
        let blocked = model([off], state: "down", otherClients: ["utun8"])
        #expect(blocked.isPaused && blocked.otherClientConnected)
        let yielded = model([off], state: "down", offReason: "other_client")
        #expect(!yielded.otherClientConnected)
        #expect(yielded.offReason == "other_client")
        #expect(!model([running]).otherClientConnected)
    }
}
