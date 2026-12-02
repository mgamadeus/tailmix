import Foundation
import Testing
@testable import TailmixKit

@Suite struct DeviceListTests {
    private func device(_ name: String, online: Bool = true, address: String? = "100.127.0.2", exitNode: Bool = false) -> Device {
        Device(nodeID: "n-\(name)", dnsName: "\(name).work.example", name: name,
               addresses: address.map { [$0, "fd6d:6e65:7400::2"] } ?? [], online: online, exitNodeOption: exitNode)
    }

    @Test func testOnlineDevicesComeFirstThenByName() {
        let item = DevicesItem(count: 5, list: .devices([
            device("printer", online: false), device("node10"), device("Build"), device("camera", online: false), device("node2"),
        ]))
        #expect(item.isEnabled)
        #expect(item.detail.isEmpty)
        #expect(item.note == nil)
        #expect(item.devices.map(\.title) == ["Build", "node2", "node10", "camera", "printer"])
        #expect(item.devices.map(\.isOnline) == [true, true, true, false, false])
    }

    @Test func testADeviceSaysItsAddressAndWhetherItIsOnline() {
        let lines = DevicesItem(count: 4, list: .devices([
            device("build", address: "100.127.0.7"),
            device("gateway", address: "100.127.0.8", exitNode: true),
            device("printer", online: false, address: "100.127.0.9"),
            device("waiting", address: nil),
        ])).devices
        #expect(lines.map(\.detail) == [
            "100.127.0.7 · online",
            "100.127.0.8 · online · offers an exit node",
            "no address yet · online",
            "100.127.0.9 · offline",
        ])
        // What the two copy items take: the full name and the first address.
        #expect(lines[0].fullName == "build.work.example")
        #expect(lines[0].address == "100.127.0.7")
        #expect(lines[0].copyAddressDetail == "100.127.0.7")
        // Nothing to copy says why, instead of offering an empty address.
        #expect(lines[2].address == nil)
        #expect(lines[2].copyAddressDetail == "tailmix has not given this device an address yet")
    }

    @Test func testADeviceWithoutANameInItsTailnet() {
        // A WireGuard peer without a DNS suffix: the service names it by its id.
        let line = DeviceLine(Device(nodeID: "office", name: "office", addresses: ["100.127.0.3"]))
        #expect(line.title == "office")
        #expect(line.fullName == "office")
        // An answer without the short name still gets one.
        #expect(DeviceLine(Device(nodeID: "n1", dnsName: "build.work.example.", name: "")).title == "build")
        #expect(DeviceLine(Device(nodeID: "n1", name: "")).title == "n1")
    }

    @Test func testAtMostFiftyDevicesAreListed() {
        let many = (1...63).map { device("node\($0)", online: $0 % 2 == 0) }
        let item = DevicesItem(count: 63, list: .devices(many))
        #expect(item.devices.count == 50)
        #expect(item.note == "and 13 more")
        // The cap cuts after the order: every online device is listed.
        #expect(item.devices.map(\.isOnline) == Array(repeating: true, count: 31) + Array(repeating: false, count: 19))
        #expect(item.devices.prefix(3).map(\.title) == ["node2", "node4", "node6"])
        #expect(item.devices.last?.title == "node37")

        let exactly = DevicesItem(count: 50, list: .devices(Array(many.prefix(50))))
        #expect(exactly.devices.count == 50)
        #expect(exactly.note == nil)
    }

    @Test func testNoOtherDevice() {
        let item = DevicesItem(count: 0, list: .devices([]))
        #expect(item.isEnabled)
        #expect(item.devices.isEmpty)
        #expect(item.note == "No other devices in this tailnet")
        // The status said "none" already: nothing to wait for, or to update for.
        for list in [DeviceList.loading, .unavailable, .serviceTooOld] {
            let known = DevicesItem(count: 0, list: list)
            #expect(known.isEnabled)
            #expect(known.note == "No other devices in this tailnet")
        }
    }

    @Test func testAnOlderServiceLeavesTheRowGreyedOutAndSaysWhy() {
        let item = DevicesItem(count: 7, list: .serviceTooOld)
        #expect(item.count == 7)
        #expect(!item.isEnabled)
        #expect(item.detail == "Update the service to see them")
        #expect(item.devices.isEmpty)
        #expect(item.note == nil)
    }

    @Test func testTheListWhileItIsNotThere() {
        #expect(DevicesItem(count: 7, list: .loading).note == "Loading…")
        #expect(DevicesItem(count: 7, list: .loading).isEnabled)
        #expect(DevicesItem(count: 7, list: .unavailable).note == "The devices could not be read")
        #expect(DevicesItem(count: 7, list: .unavailable).isEnabled)
    }

    @Test func testWhatAnAnswerMakesOfWhatWasKnown() {
        let known = DeviceList.devices([device("build")])
        let fresh = [device("build"), device("camera")]
        #expect(DeviceList(answer: .success(fresh), known: known) == .devices(fresh))
        #expect(DeviceList(answer: .success([]), known: known) == .devices([]))
        // Decided by the answer: the service does not know the call.
        #expect(DeviceList(answer: .success(nil), known: known) == .serviceTooOld)
        // A reading that failed keeps the list that was read before.
        let failure = Result<[Device]?, Error>.failure(TransportError("timed out"))
        #expect(DeviceList(answer: failure, known: known) == known)
        for nothing in [DeviceList?.none, .loading, .unavailable, .serviceTooOld] {
            #expect(DeviceList(answer: failure, known: nothing) == .unavailable)
        }
    }
}
