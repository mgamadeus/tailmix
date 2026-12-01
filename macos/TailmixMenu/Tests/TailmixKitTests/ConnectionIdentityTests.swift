import Foundation
import Testing
@testable import TailmixKit

@Suite struct ConnectionIdentityTests {
    private func running(_ id: String, login: String = "ada@example.com", control: String = "https://vpn.example.com",
                         picture: String = "https://pictures.example.com/a.png") -> Profile {
        Profile(id: id, name: id, enabled: true, runtimeState: "running",
                loginName: login, profilePicURL: picture, controlURL: control)
    }

    @Test func readsAccountServerAndPicture() throws {
        let identity = try #require(ConnectionIdentity(running("p1")))
        #expect(identity.account == "ada@example.com")
        #expect(identity.server == "vpn.example.com")
        #expect(identity.pictureURL == "https://pictures.example.com/a.png")
        #expect(identity.summary == "ada@example.com · vpn.example.com")
        #expect(ConnectionIdentity(Profile(id: "p2", name: "off", enabled: false, runtimeState: "disabled")) == nil)
    }

    @Test func namesTheServer() {
        #expect(ConnectionIdentity.serverName("https://controlplane.tailscale.com") == "Tailscale")
        #expect(ConnectionIdentity.serverName("https://hs.example.org:8443") == "hs.example.org:8443")
        #expect(ConnectionIdentity.serverName("") == "")
    }

    @Test func takesPicturesOverHTTPSOnly() {
        #expect(ConnectionIdentity.checkedPictureURL("http://pictures.example.com/a.png") == "")
        #expect(ConnectionIdentity.checkedPictureURL("file:///etc/passwd") == "")
        #expect(ConnectionIdentity.checkedPictureURL("") == "")
        #expect(ConnectionIdentity.checkedPictureURL("https://pictures.example.com/a.png") == "https://pictures.example.com/a.png")
    }

    @Test func remembersAConnectionThatIsOffAndForgetsARemovedOne() {
        let known = ["p1": ConnectionIdentity(account: "ada@example.com", server: "vpn.example.com"),
                     "gone": ConnectionIdentity(account: "old@example.com", server: "old.example.com")]
        let off = Profile(id: "p1", name: "work", enabled: false, runtimeState: "disabled")
        let merged = ConnectionIdentity.merged(known, with: [off, running("p3", login: "bob@example.net")])
        #expect(merged["p1"] == known["p1"])
        #expect(merged["p3"]?.account == "bob@example.net")
        #expect(merged["gone"] == nil)
    }

    @Test func decodesTheDaemonsFields() throws {
        let json = #"{"id":"p1","name":"work","enabled":true,"runtimeState":"running","loginName":"ada@example.com","profilePicUrl":"https://pictures.example.com/a.png","controlUrl":"https://vpn.example.com"}"#
        let profile = try JSONDecoder().decode(Profile.self, from: Data(json.utf8))
        #expect(profile.loginName == "ada@example.com")
        #expect(profile.profilePicURL == "https://pictures.example.com/a.png")
        #expect(profile.controlURL == "https://vpn.example.com")
    }

    @Test func buildsRowsAndTheHeaderSwitch() {
        let off = Profile(id: "p1", name: "work", enabled: false, runtimeState: "disabled")
        let login = Profile(id: "p2", name: "lab", enabled: true, runtimeState: "needs-login")
        let snapshot = Snapshot(status: Status(state: "up", profiles: [off, login, running("p3")]),
                                exitNodes: ExitNodes(), operatorInfo: nil)
        let known = ["p1": ConnectionIdentity(account: "ada@example.com", server: "vpn.example.com")]
        let model = MenuModel.build(snapshot: snapshot, error: nil, currentUID: "501", remembered: nil, identities: known)
        #expect(model.header.isOn == true)
        #expect(model.profiles[0].identity == known["p1"])
        #expect(model.profiles[0].indicator == .off)
        #expect(model.profiles[1].identity == nil)
        #expect(model.profiles[1].indicator == .attention)
        #expect(model.profiles[2].identity?.server == "vpn.example.com")
        #expect(model.profiles[2].indicator == .connected)

        let paused = Snapshot(status: Status(state: "down", profiles: [off]), exitNodes: ExitNodes(), operatorInfo: nil)
        #expect(MenuModel.build(snapshot: paused, error: nil, currentUID: "501", remembered: nil).header.isOn == false)
        #expect(MenuModel.build(snapshot: nil, error: nil, currentUID: "501", remembered: nil).header.isOn == nil)
    }
}
