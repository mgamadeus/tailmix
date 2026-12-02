import Foundation

// These types mirror the subset of github.com/maisem/tailmix/controlapi that
// the menu bar app reads. Every field is optional on the wire because the
// daemon omits empty values.

public struct APIError: Error, Equatable, Decodable, CustomStringConvertible {
    public var code: String
    public var message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case code, message }

    public var description: String { message.isEmpty ? code : message }
    public var isPermissionDenied: Bool { code == "permission_denied" }
}

public struct Profile: Equatable, Decodable {
    public var id: String
    public var name: String
    public var kind: String
    public var enabled: Bool
    public var runtimeState: String
    public var backendState: String
    public var selfDNSName: String
    public var peerCount: Int
    public var authURL: String
    public var lastError: String
    /// The configured accept-all values; location never turns them on.
    public var acceptAllRoutes: Bool
    public var acceptAllDNSRoutes: Bool
    /// Whether the profile imports routes right now (IP or DNS accept-all).
    public var routesInEffect: Bool
    /// nil when location-aware routing is off or the daemon predates it.
    public var location: ProfileLocation?
    /// When the node key expires; nil when it never does or the daemon
    /// predates the field.
    public var keyExpiry: Date?
    /// Whether the profile needs sign-in because its node key expired.
    public var keyExpired: Bool
    /// The signed-in user, that user's picture and the login server; empty
    /// while the profile is off, before the first sign-in, or from an older daemon.
    public var loginName: String
    public var profilePicURL: String
    public var controlURL: String
    /// This Mac's addresses in the connection's tailnet.
    public var selfIPs: [String]
    /// The DNS routes the connection's tailnet offers; empty while the
    /// connection is not started.
    public var availableDNSRoutes: [AvailableDNSRoute]

    public init(id: String = "", name: String, kind: String = "tailscale", enabled: Bool,
                runtimeState: String, backendState: String = "", selfDNSName: String = "",
                peerCount: Int = 0, authURL: String = "", lastError: String = "",
                acceptAllRoutes: Bool = false, acceptAllDNSRoutes: Bool = false,
                routesInEffect: Bool = false, location: ProfileLocation? = nil,
                keyExpiry: Date? = nil, keyExpired: Bool = false,
                loginName: String = "", profilePicURL: String = "", controlURL: String = "",
                selfIPs: [String] = [], availableDNSRoutes: [AvailableDNSRoute] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.enabled = enabled
        self.runtimeState = runtimeState
        self.backendState = backendState
        self.selfDNSName = selfDNSName
        self.peerCount = peerCount
        self.authURL = authURL
        self.lastError = lastError
        self.acceptAllRoutes = acceptAllRoutes
        self.acceptAllDNSRoutes = acceptAllDNSRoutes
        self.routesInEffect = routesInEffect
        self.location = location
        self.keyExpiry = keyExpiry
        self.keyExpired = keyExpired
        self.loginName = loginName
        self.profilePicURL = profilePicURL
        self.controlURL = controlURL
        self.selfIPs = selfIPs
        self.availableDNSRoutes = availableDNSRoutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        runtimeState = try c.decodeIfPresent(String.self, forKey: .runtimeState) ?? ""
        backendState = try c.decodeIfPresent(String.self, forKey: .backendState) ?? ""
        selfDNSName = try c.decodeIfPresent(String.self, forKey: .selfDNSName) ?? ""
        peerCount = try c.decodeIfPresent(Int.self, forKey: .peerCount) ?? 0
        authURL = try c.decodeIfPresent(String.self, forKey: .authURL) ?? ""
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError) ?? ""
        acceptAllRoutes = try c.decodeIfPresent(Bool.self, forKey: .acceptAllRoutes) ?? false
        acceptAllDNSRoutes = try c.decodeIfPresent(Bool.self, forKey: .acceptAllDNSRoutes) ?? false
        routesInEffect = try c.decodeIfPresent(Bool.self, forKey: .routesInEffect) ?? false
        location = try c.decodeIfPresent(ProfileLocation.self, forKey: .location)
        keyExpiry = try c.decodeIfPresent(String.self, forKey: .keyExpiry).flatMap(parseRFC3339)
        keyExpired = try c.decodeIfPresent(Bool.self, forKey: .keyExpired) ?? false
        loginName = try c.decodeIfPresent(String.self, forKey: .loginName) ?? ""
        profilePicURL = try c.decodeIfPresent(String.self, forKey: .profilePicURL) ?? ""
        controlURL = try c.decodeIfPresent(String.self, forKey: .controlURL) ?? ""
        selfIPs = try c.decodeIfPresent([String].self, forKey: .selfIPs) ?? []
        availableDNSRoutes = try c.decodeIfPresent([AvailableDNSRoute].self, forKey: .availableDNSRoutes) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, enabled, runtimeState, backendState, peerCount, lastError
        case acceptAllRoutes, routesInEffect, location, keyExpiry, keyExpired
        case selfDNSName = "selfDnsName"
        case authURL = "authUrl"
        case acceptAllDNSRoutes = "acceptAllDnsRoutes"
        case loginName
        case profilePicURL = "profilePicUrl"
        case controlURL = "controlUrl"
        case selfIPs = "selfIps"
        case availableDNSRoutes = "availableDnsRoutes"
    }
}

/// The daemon's answer to turning tailmix on or off.
public struct DaemonState: Equatable, Decodable {
    public var state: String
}

/// Parses an RFC 3339 timestamp as Go's encoding/json writes a time.Time,
/// with or without fractional seconds. Returns nil for anything else.
func parseRFC3339(_ text: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: text) { return date }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: text)
}

/// A profile's location-aware routing state.
public struct ProfileLocation: Equatable, Decodable {
    public var supported: Bool
    public var enabled: Bool
    /// "home", "away" or "unknown".
    public var current: String
    /// "on", "off", or "" when no override is set.
    public var override: String
    public var homeNetworks: [String]
    /// Whether a default gateway is seen now.
    public var networkAvailable: Bool
    /// Whether a seen gateway is one of the home networks.
    public var onHomeNetwork: Bool

    public init(supported: Bool = false, enabled: Bool = false, current: String = "", override: String = "",
                homeNetworks: [String] = [], networkAvailable: Bool = false, onHomeNetwork: Bool = false) {
        self.supported = supported
        self.enabled = enabled
        self.current = current
        self.override = override
        self.homeNetworks = homeNetworks
        self.networkAvailable = networkAvailable
        self.onHomeNetwork = onHomeNetwork
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        supported = try c.decodeIfPresent(Bool.self, forKey: .supported) ?? false
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        current = try c.decodeIfPresent(String.self, forKey: .current) ?? ""
        override = try c.decodeIfPresent(String.self, forKey: .override) ?? ""
        homeNetworks = try c.decodeIfPresent([String].self, forKey: .homeNetworks) ?? []
        networkAvailable = try c.decodeIfPresent(Bool.self, forKey: .networkAvailable) ?? false
        onHomeNetwork = try c.decodeIfPresent(Bool.self, forKey: .onHomeNetwork) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case supported, enabled, current, override, homeNetworks, networkAvailable, onHomeNetwork
    }
}

public struct ExitNodeLocation: Equatable, Decodable {
    public var country: String
    public var countryCode: String
    public var city: String
    public var priority: Int

    public init(country: String = "", countryCode: String = "", city: String = "", priority: Int = 0) {
        self.country = country
        self.countryCode = countryCode
        self.city = city
        self.priority = priority
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        country = try c.decodeIfPresent(String.self, forKey: .country) ?? ""
        countryCode = try c.decodeIfPresent(String.self, forKey: .countryCode) ?? ""
        city = try c.decodeIfPresent(String.self, forKey: .city) ?? ""
        priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 0
    }

    private enum CodingKeys: String, CodingKey { case country, countryCode, city, priority }
}

public struct AvailableExitNode: Equatable, Decodable {
    public var profileID: String
    public var profileName: String
    public var nodeID: String
    public var dnsName: String
    public var online: Bool
    public var location: ExitNodeLocation?

    public init(profileID: String = "", profileName: String, nodeID: String, dnsName: String = "",
                online: Bool = true, location: ExitNodeLocation? = nil) {
        self.profileID = profileID
        self.profileName = profileName
        self.nodeID = nodeID
        self.dnsName = dnsName
        self.online = online
        self.location = location
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileID = try c.decodeIfPresent(String.self, forKey: .profileID) ?? ""
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName) ?? ""
        nodeID = try c.decodeIfPresent(String.self, forKey: .nodeID) ?? ""
        dnsName = try c.decodeIfPresent(String.self, forKey: .dnsName) ?? ""
        online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? false
        location = try c.decodeIfPresent(ExitNodeLocation.self, forKey: .location)
    }

    private enum CodingKeys: String, CodingKey {
        case profileName, online, location
        case profileID = "profileId"
        case nodeID = "nodeId"
        case dnsName = "dnsName"
    }
}

public struct SelectedExitNode: Equatable, Decodable {
    public var profileID: String
    public var profileName: String
    public var nodeID: String
    public var dnsName: String
    public var online: Bool
    public var location: ExitNodeLocation?
    /// "installed" when traffic uses the node, otherwise "waiting".
    public var state: String
    public var reason: String

    public init(profileID: String = "", profileName: String, nodeID: String, dnsName: String = "",
                online: Bool = true, location: ExitNodeLocation? = nil, state: String = "installed",
                reason: String = "") {
        self.profileID = profileID
        self.profileName = profileName
        self.nodeID = nodeID
        self.dnsName = dnsName
        self.online = online
        self.location = location
        self.state = state
        self.reason = reason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileID = try c.decodeIfPresent(String.self, forKey: .profileID) ?? ""
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName) ?? ""
        nodeID = try c.decodeIfPresent(String.self, forKey: .nodeID) ?? ""
        dnsName = try c.decodeIfPresent(String.self, forKey: .dnsName) ?? ""
        online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? false
        location = try c.decodeIfPresent(ExitNodeLocation.self, forKey: .location)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? ""
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case profileName, online, location, state, reason
        case profileID = "profileId"
        case nodeID = "nodeId"
        case dnsName = "dnsName"
    }
}

public struct ExitNodes: Equatable, Decodable {
    public var selected: SelectedExitNode?
    public var available: [AvailableExitNode]
    public var reconcileError: String

    public init(selected: SelectedExitNode? = nil, available: [AvailableExitNode] = [], reconcileError: String = "") {
        self.selected = selected
        self.available = available
        self.reconcileError = reconcileError
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selected = try c.decodeIfPresent(SelectedExitNode.self, forKey: .selected)
        available = try c.decodeIfPresent([AvailableExitNode].self, forKey: .available) ?? []
        reconcileError = try c.decodeIfPresent(String.self, forKey: .reconcileError) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case selected, available, reconcileError }
}

/// A DNS route a connection's tailnet offers: a domain, or "." for every
/// name no other route covers.
public struct AvailableDNSRoute: Equatable, Decodable {
    public var domain: String
    /// Where the tailnet's settings name it: "magicdns", "split-dns",
    /// "default" (resolvers its admin ordered for every name) or "fallback"
    /// (resolvers named only for a device that has none). A service before
    /// v0.2.0-dev.96 says "default" for both.
    public var source: String

    public init(domain: String, source: String) {
        self.domain = domain
        self.source = source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case domain, source }
}

/// A DNS route as the service's policy placed it: bound to a connection by
/// hand, imported because the connection's names are in use, or automatic.
public struct DNSRouteBinding: Equatable, Decodable {
    public var domain: String
    /// Empty for a route two connections compete for.
    public var profileID: String
    public var profileName: String
    public var source: String
    /// "installed", "waiting" or "overridden".
    public var state: String
    /// Why it is not installed: "profile_unavailable",
    /// "dns_route_not_advertised", "ambiguous_route", "explicit_override", …
    public var reason: String

    public init(domain: String, profileID: String = "", profileName: String = "", source: String = "",
                state: String = "installed", reason: String = "") {
        self.domain = domain
        self.profileID = profileID
        self.profileName = profileName
        self.source = source
        self.state = state
        self.reason = reason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        profileID = try c.decodeIfPresent(String.self, forKey: .profileID) ?? ""
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? ""
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case domain, profileName, source, state, reason
        case profileID = "profileId"
    }
}

/// A connection whose names are in use right now: configured, and not
/// switched off by the network location.
public struct AcceptAllProfile: Equatable, Decodable {
    public var profileID: String
    public var profileName: String

    public init(profileID: String = "", profileName: String) {
        self.profileID = profileID
        self.profileName = profileName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileID = try c.decodeIfPresent(String.self, forKey: .profileID) ?? ""
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case profileName
        case profileID = "profileId"
    }
}

/// Which connection answers which names, as the status reports it. What each
/// connection offers is in its profile (availableDNSRoutes).
public struct DNSRoutes: Equatable, Decodable {
    public var acceptAllProfiles: [AcceptAllProfile]
    public var bindings: [DNSRouteBinding]
    public var imported: [DNSRouteBinding]
    public var automatic: [DNSRouteBinding]

    public init(acceptAllProfiles: [AcceptAllProfile] = [], bindings: [DNSRouteBinding] = [],
                imported: [DNSRouteBinding] = [], automatic: [DNSRouteBinding] = []) {
        self.acceptAllProfiles = acceptAllProfiles
        self.bindings = bindings
        self.imported = imported
        self.automatic = automatic
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        acceptAllProfiles = try c.decodeIfPresent([AcceptAllProfile].self, forKey: .acceptAllProfiles) ?? []
        bindings = try c.decodeIfPresent([DNSRouteBinding].self, forKey: .bindings) ?? []
        imported = try c.decodeIfPresent([DNSRouteBinding].self, forKey: .imported) ?? []
        automatic = try c.decodeIfPresent([DNSRouteBinding].self, forKey: .automatic) ?? []
    }

    private enum CodingKeys: String, CodingKey { case acceptAllProfiles, bindings, imported, automatic }
}

/// What "GET /v1/version" tells about the running service.
struct ServiceVersion: Decodable {
    /// Such as "v0.2.0-dev.96".
    var short: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        short = try c.decodeIfPresent(String.self, forKey: .short) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case short }
}

public struct Status: Equatable, Decodable {
    /// "up" or "down".
    public var state: String
    public var profiles: [Profile]
    /// What the daemon wants the user to know, such as another Tailscale
    /// client being connected.
    public var warnings: [String]
    /// The interfaces on which another Tailscale client is connected;
    /// tailmix does not turn on beside one.
    public var otherClients: [String]
    /// Why tailmix is off when it turned itself off: "other_client".
    public var offReason: String
    public var dnsRoutes: DNSRoutes

    public init(state: String = "up", profiles: [Profile] = [], warnings: [String] = [],
                otherClients: [String] = [], offReason: String = "", dnsRoutes: DNSRoutes = DNSRoutes()) {
        self.state = state
        self.profiles = profiles
        self.warnings = warnings
        self.otherClients = otherClients
        self.offReason = offReason
        self.dnsRoutes = dnsRoutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? ""
        profiles = try c.decodeIfPresent([Profile].self, forKey: .profiles) ?? []
        warnings = try c.decodeIfPresent([String].self, forKey: .warnings) ?? []
        otherClients = try c.decodeIfPresent([String].self, forKey: .otherClients) ?? []
        offReason = try c.decodeIfPresent(String.self, forKey: .offReason) ?? ""
        dnsRoutes = try c.decodeIfPresent(DNSRoutes.self, forKey: .dnsRoutes) ?? DNSRoutes()
    }

    private enum CodingKeys: String, CodingKey { case state, profiles, warnings, otherClients, offReason, dnsRoutes }
}

public struct Operator: Equatable, Decodable {
    public var uid: String
    public var username: String

    public init(uid: String = "", username: String = "") {
        self.uid = uid
        self.username = username
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uid = try c.decodeIfPresent(String.self, forKey: .uid) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case uid, username }
}

/// Another device in a connection's tailnet, as the service lists it (see
/// controlapi.Device).
public struct Device: Equatable, Decodable {
    public var nodeID: String
    /// The device's full name in its tailnet; empty when it has none.
    public var dnsName: String
    /// The first label of that name, or the node's id.
    public var name: String
    /// The addresses this Mac reaches the device at, IPv4 first. They are
    /// the ones tailmix gives it here, not its addresses inside the tailnet.
    /// Empty while it has none yet.
    public var addresses: [String]
    public var online: Bool
    /// The device offers itself as an exit node.
    public var exitNodeOption: Bool

    public init(nodeID: String = "", dnsName: String = "", name: String, addresses: [String] = [],
                online: Bool = true, exitNodeOption: Bool = false) {
        self.nodeID = nodeID
        self.dnsName = dnsName
        self.name = name
        self.addresses = addresses
        self.online = online
        self.exitNodeOption = exitNodeOption
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nodeID = try c.decodeIfPresent(String.self, forKey: .nodeID) ?? ""
        dnsName = try c.decodeIfPresent(String.self, forKey: .dnsName) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        addresses = try c.decodeIfPresent([String].self, forKey: .addresses) ?? []
        online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? false
        exitNodeOption = try c.decodeIfPresent(Bool.self, forKey: .exitNodeOption) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case dnsName, name, addresses, online, exitNodeOption
        case nodeID = "nodeId"
    }
}

/// The answer to "which other devices are in this connection's tailnet".
struct ProfileDevices: Decodable {
    var devices: [Device]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        devices = try c.decodeIfPresent([Device].self, forKey: .devices) ?? []
    }

    private enum CodingKeys: String, CodingKey { case devices }
}

struct SetExitNodeRequest: Encodable {
    var profileName: String
    var peer: String
}

struct SetLocationOverrideRequest: Encodable {
    var routes: String
}
