import Foundation

/// What the app knows about the other devices in a connection's tailnet. The
/// service is asked when the connection's menu opens, not with every reading
/// of the status.
public enum DeviceList: Equatable {
    /// Not asked yet, or the answer is on its way.
    case loading
    /// The service is older than the call (see ControlClient.devices).
    case serviceTooOld
    /// The service did not answer, or refused.
    case unavailable
    case devices([Device])

    /// What an answer makes of what was known. A list that was read stays
    /// when a later reading fails: an older list says more than none.
    public init(answer: Result<[Device]?, Error>, known: DeviceList?) {
        switch answer {
        case .success(.some(let devices)):
            self = .devices(devices)
        case .success(.none):
            self = .serviceTooOld
        case .failure:
            if let known, case .devices = known { self = known } else { self = .unavailable }
        }
    }
}

/// One device in the "Devices" submenu.
public struct DeviceLine: Equatable {
    public static let copyNameTitle = "Copy Name"
    public static let copyAddressTitle = "Copy Address"

    /// The device's short name.
    public var title: String
    /// The grey line below it: the address this Mac reaches it at, whether
    /// it is online, and that it offers an exit node when it does.
    public var detail: String
    public var isOnline: Bool
    /// What "Copy Name" copies: the full name in the tailnet.
    public var fullName: String
    /// What "Copy Address" copies; nil while tailmix has given the device no
    /// address on this Mac.
    public var address: String?

    /// The grey line under "Copy Address": what is copied, or why nothing is.
    public var copyAddressDetail: String {
        address ?? "tailmix has not given this device an address yet"
    }

    public init(_ device: Device) {
        title = device.name.isEmpty ? MenuModel.shortName(device.dnsName, fallback: device.nodeID) : device.name
        fullName = device.dnsName.isEmpty ? title : device.dnsName
        address = device.addresses.first { !$0.isEmpty }
        isOnline = device.online
        var parts = [address ?? "no address yet", device.online ? "online" : "offline"]
        if device.exitNodeOption { parts.append("offers an exit node") }
        detail = parts.joined(separator: " · ")
    }

    /// Online devices first, then by name, with "node2" before "node10".
    static func comesFirst(_ a: DeviceLine, _ b: DeviceLine) -> Bool {
        if a.isOnline != b.isOnline { return a.isOnline }
        let order = a.title.localizedStandardCompare(b.title)
        if order != .orderedSame { return order == .orderedAscending }
        return a.fullName < b.fullName
    }
}

/// "Devices" in a connection's menu: how many other devices its tailnet has
/// and, as a submenu, the devices themselves.
public struct DevicesItem: Equatable {
    /// More devices than this are not listed; a last line says how many.
    public static let limit = 50

    /// The number the status reports.
    public var count: Int
    /// False: the row is greyed out and opens nothing; `detail` says why.
    public var isEnabled = true
    /// The grey line below the row when it cannot be opened.
    public var detail = ""
    public var devices: [DeviceLine] = []
    /// A line after the devices that is not one: how many more there are,
    /// that there are none, or that the list is not here.
    public var note: String?

    public init(count: Int, list: DeviceList) {
        self.count = count
        let none = "No other devices in this tailnet"
        switch list {
        case .devices(let all) where !all.isEmpty:
            let sorted = all.map(DeviceLine.init).sorted(by: DeviceLine.comesFirst)
            devices = Array(sorted.prefix(Self.limit))
            if sorted.count > Self.limit { note = "and \(sorted.count - Self.limit) more" }
        case .devices:
            note = none
        case .loading, .serviceTooOld, .unavailable:
            if count == 0 {
                // The status said so already; there is nothing to wait for.
                note = none
            } else if list == .serviceTooOld {
                isEnabled = false
                detail = "Update the service to see them"
            } else {
                note = list == .loading ? "Loading…" : "The devices could not be read"
            }
        }
    }
}
