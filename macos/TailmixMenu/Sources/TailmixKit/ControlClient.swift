import Foundation

/// The daemon state the menu shows, read in one refresh.
public struct Snapshot: Equatable {
    public var status: Status
    public var exitNodes: ExitNodes
    /// nil when the daemon predates operator support.
    public var operatorInfo: Operator?

    public init(status: Status, exitNodes: ExitNodes, operatorInfo: Operator?) {
        self.status = status
        self.exitNodes = exitNodes
        self.operatorInfo = operatorInfo
    }
}

/// A client for tailmixd's local control API (see controlapi/client.go).
public struct ControlClient: Sendable {
    public static let defaultSocketDirectory = "/var/run/tailmix"
    public static let socketName = "tailmixd.sock"

    public var transport: UnixHTTPTransport

    public init(socketDirectory: String = ControlClient.defaultSocketDirectory, timeout: TimeInterval = 30) {
        let path = (socketDirectory as NSString).appendingPathComponent(ControlClient.socketName)
        transport = UnixHTTPTransport(socketPath: path, timeout: timeout)
    }

    public func status() throws -> Status {
        try request("GET", "/v1/status")
    }

    public func exitNodes() throws -> ExitNodes {
        try request("GET", "/v1/exit-node")
    }

    public func operatorInfo() throws -> Operator {
        try request("GET", "/v1/operator")
    }

    public func snapshot() throws -> Snapshot {
        let status = try status()
        let exitNodes = try exitNodes()
        var operatorInfo: Operator?
        do {
            operatorInfo = try self.operatorInfo()
        } catch let error as APIError where error.code == "unsupported" || error.code == "http_404" {
            operatorInfo = nil
        }
        return Snapshot(status: status, exitNodes: exitNodes, operatorInfo: operatorInfo)
    }

    /// Turns tailmix as a whole on or off. Root and the operator may; a
    /// daemon older than this app refuses the operator.
    /// With force, tailmix is turned on although another Tailscale client is
    /// connected, which the daemon refuses otherwise (other_client_connected).
    @discardableResult
    public func setRunning(_ on: Bool, force: Bool = false) throws -> DaemonState {
        try request("POST", on ? (force ? "/v1/up?force=1" : "/v1/up") : "/v1/down")
    }

    // MARK: Managing connections (root and the operator)

    /// Adds a connection, switched on. It uses the subnet routes and the DNS
    /// names its tailnet offers, as the Tailscale app on a Mac does. The
    /// daemon then offers the sign-in link in the profile's status.
    @discardableResult
    public func addProfile(_ connection: NewConnection) throws -> Profile {
        var fields: [String: Any] = ["name": connection.name, "acceptAllRoutes": true, "acceptAllDnsRoutes": true]
        if let server = connection.loginServer { fields["loginServer"] = server }
        return try request("POST", "/v1/profiles", body: try JSONSerialization.data(withJSONObject: fields))
    }

    @discardableResult
    public func renameProfile(_ name: String, to newName: String) throws -> Profile {
        let body = try JSONSerialization.data(withJSONObject: ["name": newName])
        return try request("PATCH", Self.profilePath(name), body: body)
    }

    /// Takes the connection off the list; its sign-in stays on this Mac.
    @discardableResult
    public func removeProfile(_ name: String) throws -> Profile {
        try request("DELETE", Self.profilePath(name))
    }

    /// Asks for a new sign-in link; it appears in the profile's status.
    @discardableResult
    public func startSignIn(_ name: String) throws -> Profile {
        try request("POST", Self.profilePath(name) + "/login")
    }

    @discardableResult
    public func signOut(_ name: String) throws -> Profile {
        try request("POST", Self.profilePath(name) + "/logout")
    }

    /// Whether the connection uses the subnet routes its tailnet offers.
    public func setUsesRoutes(_ name: String, _ use: Bool) throws {
        let body = try JSONSerialization.data(withJSONObject: ["acceptAll": [name: use]])
        let _: Ignored = try request("PATCH", "/v1/routes", body: body)
    }

    /// Whether the connection uses the DNS names its tailnet offers.
    public func setUsesDNS(_ name: String, _ use: Bool) throws {
        let body = try JSONSerialization.data(withJSONObject: ["acceptAll": [name: use]])
        let _: Ignored = try request("PATCH", "/v1/dns/routes", body: body)
    }

    /// A response whose content the caller does not need.
    private struct Ignored: Decodable {
        init(from decoder: Decoder) throws {}
    }

    @discardableResult
    public func setProfileConnected(_ name: String, _ connected: Bool) throws -> Profile {
        try request("POST", Self.profilePath(name) + (connected ? "/enable" : "/disable"))
    }

    /// Records the current default gateway(s) as one of the profile's home networks.
    @discardableResult
    public func markCurrentNetworkHome(_ name: String) throws -> Profile {
        try request("POST", Self.profilePath(name) + "/location/home-networks/current")
    }

    /// Removes the current default gateway(s) from the profile's home networks.
    @discardableResult
    public func forgetCurrentNetwork(_ name: String) throws -> Profile {
        try request("DELETE", Self.profilePath(name) + "/location/home-networks/current")
    }

    /// Forces the profile's routes "on" or "off" regardless of its location.
    @discardableResult
    public func setLocationOverride(_ name: String, routes: String) throws -> Profile {
        let body = try JSONEncoder().encode(SetLocationOverrideRequest(routes: routes))
        return try request("PUT", Self.profilePath(name) + "/location/override", body: body)
    }

    @discardableResult
    public func clearLocationOverride(_ name: String) throws -> Profile {
        try request("DELETE", Self.profilePath(name) + "/location/override")
    }

    @discardableResult
    public func setExitNode(profileName: String, nodeID: String) throws -> ExitNodes {
        let body = try JSONEncoder().encode(SetExitNodeRequest(profileName: profileName, peer: nodeID))
        return try request("PUT", "/v1/exit-node", body: body)
    }

    @discardableResult
    public func clearExitNode() throws -> ExitNodes {
        try request("DELETE", "/v1/exit-node")
    }

    /// Escapes a profile name like Go's url.PathEscape.
    static func profilePath(_ name: String) -> String {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
        allowed.insert(charactersIn: "-._~")
        return "/v1/profiles/by-name/" + (name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name)
    }

    private func request<T: Decodable>(_ method: String, _ path: String, body: Data? = nil) throws -> T {
        let response = try transport.send(method: method, path: path, body: body)
        guard (200..<300).contains(response.status) else {
            if let apiError = try? JSONDecoder().decode(APIError.self, from: response.body), !apiError.code.isEmpty {
                throw apiError
            }
            throw APIError(code: "http_\(response.status)", message: "tailmix daemon returned HTTP \(response.status)")
        }
        do {
            return try JSONDecoder().decode(T.self, from: response.body)
        } catch {
            throw TransportError("decode tailmix daemon response: \(error)")
        }
    }
}
