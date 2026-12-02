package controlapi

import (
	"fmt"
	"net/netip"
	"time"

	"github.com/maisem/tailmix/wireguardcfg"
)

// DaemonState describes whether tailmix is running profile data planes.
type DaemonState struct {
	State string `json:"state"`
}

// UpdateStatus describes the daemon's automatic-update policy and most recent
// update activity.
type UpdateStatus struct {
	Enabled          bool   `json:"enabled"`
	CurrentVersion   string `json:"currentVersion"`
	AvailableVersion string `json:"availableVersion,omitempty"`
	State            string `json:"state"`
	LastChecked      string `json:"lastChecked,omitempty"`
	LastError        string `json:"lastError,omitempty"`
}

// Operator describes the non-root local user allowed to connect and
// disconnect profiles, select the exit node, and manage profile location
// (see OperatorRoutes). UID is empty when no operator is configured.
type Operator struct {
	UID      string `json:"uid,omitempty"`
	Username string `json:"username,omitempty"`
}

// SetOperatorRequest selects the operator by numeric user ID.
type SetOperatorRequest struct {
	UID string `json:"uid"`
}

type Error struct {
	Code        string `json:"code"`
	Message     string `json:"message"`
	ProfileID   string `json:"profileId,omitempty"`
	ProfileName string `json:"profileName,omitempty"`
}

func (e *Error) Error() string {
	if e == nil {
		return ""
	}
	return e.Message
}

type Profile struct {
	ID                     string                  `json:"id"`
	Name                   string                  `json:"name"`
	Kind                   string                  `json:"kind,omitempty"`
	StateDir               string                  `json:"stateDir"`
	Enabled                bool                    `json:"enabled"`
	Removed                bool                    `json:"removed"`
	AcceptAllRoutes        bool                    `json:"acceptAllRoutes"`
	AcceptAllDNSRoutes     bool                    `json:"acceptAllDnsRoutes"`
	RoutesInEffect         bool                    `json:"routesInEffect"`     // effective IP || DNS accept-all
	Location               *ProfileLocation        `json:"location,omitempty"` // set only when Enabled
	RuntimeState           string                  `json:"runtimeState"`
	BackendState           string                  `json:"backendState,omitempty"`
	MagicDNSSuffix         string                  `json:"magicDnsSuffix,omitempty"`
	SelfDNSName            string                  `json:"selfDnsName,omitempty"`
	SelfIPs                []netip.Addr            `json:"selfIps,omitempty"`
	LoginName              string                  `json:"loginName,omitempty"`     // the signed-in user, for display
	ProfilePicURL          string                  `json:"profilePicUrl,omitempty"` // that user's picture at the identity provider
	ControlURL             string                  `json:"controlUrl,omitempty"`    // the coordination (login) server
	PeerCount              int                     `json:"peerCount"`
	ShieldsUp              bool                    `json:"shieldsUp"`
	AuthURL                string                  `json:"authUrl,omitempty"`
	KeyExpiry              *time.Time              `json:"keyExpiry,omitempty"`  // nil: never expires or unknown
	KeyExpired             bool                    `json:"keyExpired,omitempty"` // needs login because the node key expired
	LocalAPISocket         string                  `json:"localApiSocket,omitempty"`
	AvailableRoutes        []AvailableIPRoute      `json:"availableRoutes,omitempty"`
	AvailableDNSRoutes     []AvailableDNSRoute     `json:"availableDnsRoutes,omitempty"`
	AvailableSearchDomains []AvailableSearchDomain `json:"availableSearchDomains,omitempty"`
	LastError              string                  `json:"lastError,omitempty"`
}

// ProfileLocation reports a profile's location-aware routing: whether the
// daemon can detect the network, whether the profile opted in, the current
// location and any manual override.
type ProfileLocation struct {
	Supported        bool     `json:"supported"`
	Enabled          bool     `json:"enabled"`
	Current          string   `json:"current"`            // "home" | "away" | "unknown"
	Override         string   `json:"override,omitempty"` // "on" | "off"
	HomeNetworks     []string `json:"homeNetworks,omitempty"`
	NetworkAvailable bool     `json:"networkAvailable"` // a gateway is seen now
	OnHomeNetwork    bool     `json:"onHomeNetwork"`    // a seen gateway is in HomeNetworks
}

// SetLocationRequest turns location-aware routing on or off for a profile.
type SetLocationRequest struct {
	Enabled bool `json:"enabled"`
}

// SetLocationOverrideRequest forces a profile's routes "on" or "off"
// regardless of its location.
type SetLocationOverrideRequest struct {
	Routes string `json:"routes"`
}

// ApplyWireGuardRequest is the transient local-control request used to apply a
// declarative WireGuard profile. Secrets are never included in profile
// responses or persisted as part of this request object by the control API.
type ApplyWireGuardRequest struct {
	Config  wireguardcfg.Config  `json:"config"`
	Secrets wireguardcfg.Secrets `json:"secrets"`
}

// WireGuardProfile is the public runtime view of a WireGuard profile.
type WireGuardProfile struct {
	Name                   string                           `json:"name"`
	Kind                   string                           `json:"kind"`
	PublicKey              string                           `json:"publicKey"`
	ListenPort             uint16                           `json:"listenPort,omitempty"`
	Addresses              []netip.Addr                     `json:"addresses,omitempty"`
	DNSSuffix              string                           `json:"dnsSuffix"`
	PacketFilter           wireguardcfg.PacketFilter        `json:"packetFilter"`
	ShieldsUp              bool                             `json:"shieldsUp"`
	GrantCount             int                              `json:"grantCount"`
	DestinationResolutions []WireGuardDestinationResolution `json:"destinationResolutions,omitempty"`
	Peers                  []WireGuardPeer                  `json:"peers,omitempty"`
}

// WireGuardDestinationResolution describes whether a configured destination
// selector is enforceable by the current local delivery path.
type WireGuardDestinationResolution struct {
	GrantIndex int    `json:"grantIndex"`
	Selector   string `json:"selector"`
	State      string `json:"state"`
	Reason     string `json:"reason,omitempty"`
}

// WireGuardShieldsUpRequest changes the persistent raw-profile override.
type WireGuardShieldsUpRequest struct {
	Enabled bool `json:"enabled"`
}

// WireGuardPeer is the public configured and effective view of one peer.
// It intentionally contains no private or preshared key material.
type WireGuardPeer struct {
	Name               string         `json:"name"`
	PublicKey          string         `json:"publicKey"`
	Endpoint           string         `json:"endpoint,omitempty"`
	Online             bool           `json:"online"`
	LastHandshake      time.Time      `json:"lastHandshake,omitzero"`
	ReceiveBytes       int64          `json:"receiveBytes,omitempty"`
	TransmitBytes      int64          `json:"transmitBytes,omitempty"`
	Addresses          []netip.Addr   `json:"canonicalAddresses,omitempty"`
	EffectiveAddresses []netip.Addr   `json:"effectiveAddresses,omitempty"`
	Routes             []netip.Prefix `json:"routes,omitempty"`
	ExitNode           bool           `json:"exitNode"`
	ExitNodeSelected   bool           `json:"exitNodeSelected"`
}

type Profiles struct {
	Profiles []Profile `json:"profiles"`
}

// Device is another device in a profile's tailnet, as this host reaches it.
type Device struct {
	NodeID string `json:"nodeId"`
	// DNSName is the device's full name in its tailnet without a trailing
	// dot. Name is its first label, or the node ID of a device without a
	// DNS name.
	DNSName string `json:"dnsName,omitempty"`
	Name    string `json:"name"`
	// Addresses are the effective addresses this host reaches the device at,
	// the ones tailmix's DNS answers its name with: IPv4 before IPv6. They
	// are not the device's addresses inside its tailnet.
	Addresses []netip.Addr `json:"addresses,omitempty"`
	// AddressState is "assigned", or "waiting" for a device that has no
	// effective address yet. Addresses is empty while it waits.
	AddressState string `json:"addressState"`
	Online       bool   `json:"online"`
	// ExitNodeOption reports whether the device offers itself as an exit node.
	ExitNodeOption bool `json:"exitNodeOption"`
}

// ProfileDevices lists the other devices in one profile's tailnet, sorted by
// name. It is empty for a profile that is not running.
type ProfileDevices struct {
	ProfileID   string   `json:"profileId"`
	ProfileName string   `json:"profileName"`
	Devices     []Device `json:"devices"`
}

// Status is a daemon-wide snapshot of active profiles and the policy selected
// from them. Available-but-unselected routes and exit nodes remain available
// through their dedicated list endpoints.
type Status struct {
	State    string   `json:"state"`
	Warnings []string `json:"warnings,omitempty"`
	// OtherClients names the interfaces on which another Tailscale client is
	// connected. tailmix does not turn on beside one.
	OtherClients []string `json:"otherClients,omitempty"`
	// OffReason says why tailmix is off when it turned itself off:
	// "other_client" after another Tailscale client connected.
	OffReason     string        `json:"offReason,omitempty"`
	Profiles      []Profile     `json:"profiles"`
	IPRoutes      IPRoutes      `json:"ipRoutes"`
	ExitNodes     ExitNodes     `json:"exitNodes"`
	DNSRoutes     DNSRoutes     `json:"dnsRoutes"`
	SearchDomains SearchDomains `json:"searchDomains"`
}

type AddProfileRequest struct {
	Name     string `json:"name"`
	StateDir string `json:"stateDir,omitempty"` // root only
	AuthKey  string `json:"authKey,omitempty"`
	Disabled bool   `json:"disabled,omitempty"`
	// LoginServer is the coordination server to sign in at, as an http(s)
	// URL; empty means Tailscale's own. The profile's node stores it at its
	// first start, so it cannot be combined with Disabled.
	LoginServer string `json:"loginServer,omitempty"`
	// AcceptAllRoutes and AcceptAllDNSRoutes switch on the tailnet's subnet
	// routes and DNS routes from the start.
	AcceptAllRoutes    bool `json:"acceptAllRoutes,omitempty"`
	AcceptAllDNSRoutes bool `json:"acceptAllDnsRoutes,omitempty"`
}

type PatchProfileRequest struct {
	Name *string `json:"name,omitempty"`
}

type AvailableIPRoute struct {
	Prefix        netip.Prefix `json:"prefix"`
	ProfileID     string       `json:"profileId"`
	ProfileName   string       `json:"profileName"`
	PrimaryRouter string       `json:"primaryRouter,omitempty"`
}

type IPRouteBinding struct {
	Prefix              netip.Prefix `json:"prefix"`
	ProfileID           string       `json:"profileId"`
	ProfileName         string       `json:"profileName"`
	Policy              string       `json:"policy"`
	State               string       `json:"state"`
	Reason              string       `json:"reason,omitempty"`
	CoveringRoute       netip.Prefix `json:"coveringRoute,omitempty"`
	PrimaryRouter       string       `json:"primaryRouter,omitempty"`
	OverriddenBy        netip.Prefix `json:"overriddenBy,omitempty"`
	OverrideProfileID   string       `json:"overrideProfileId,omitempty"`
	OverrideProfileName string       `json:"overrideProfileName,omitempty"`
}

type AcceptAllProfile struct {
	ProfileID   string `json:"profileId"`
	ProfileName string `json:"profileName"`
	State       string `json:"state"`
	Reason      string `json:"reason,omitempty"`
}

type IPRoutes struct {
	AcceptAllProfiles []AcceptAllProfile `json:"acceptAllProfiles,omitempty"`
	Bindings          []IPRouteBinding   `json:"bindings,omitempty"`
	Imported          []IPRouteBinding   `json:"imported,omitempty"`
	Available         []AvailableIPRoute `json:"available,omitempty"`
	ReconcileError    string             `json:"reconcileError,omitempty"`
}

type IPRouteMutation struct {
	Prefix      netip.Prefix `json:"prefix"`
	ProfileName string       `json:"profileName"`
}

type IPRouteUnbind struct {
	Prefix      netip.Prefix `json:"prefix"`
	ProfileName string       `json:"profileName,omitempty"`
}

type PatchIPRoutesRequest struct {
	Bind      []IPRouteMutation `json:"bind,omitempty"`
	Unbind    []IPRouteUnbind   `json:"unbind,omitempty"`
	Replace   bool              `json:"replace,omitempty"`
	AcceptAll map[string]bool   `json:"acceptAll,omitempty"`
}

type ReplaceIPRoutesRequest struct {
	Bindings  []IPRouteMutation `json:"bindings,omitempty"`
	AcceptAll []string          `json:"acceptAll,omitempty"`
}

type AvailableExitNode struct {
	ProfileID   string            `json:"profileId"`
	ProfileName string            `json:"profileName"`
	NodeID      string            `json:"nodeId"`
	DNSName     string            `json:"dnsName,omitempty"`
	IPs         []netip.Addr      `json:"ips,omitempty"`
	Online      bool              `json:"online"`
	Location    *ExitNodeLocation `json:"location,omitempty"`
}

type ExitNodeLocation struct {
	Country     string `json:"country,omitempty"`
	CountryCode string `json:"countryCode,omitempty"`
	City        string `json:"city,omitempty"`
	CityCode    string `json:"cityCode,omitempty"`
	Priority    int    `json:"priority,omitempty"`
}

type SelectedExitNode struct {
	ProfileID   string            `json:"profileId"`
	ProfileName string            `json:"profileName"`
	NodeID      string            `json:"nodeId"`
	DNSName     string            `json:"dnsName,omitempty"`
	PeerIP      netip.Addr        `json:"peerIp"`
	Online      bool              `json:"online"`
	Location    *ExitNodeLocation `json:"location,omitempty"`
	State       string            `json:"state"`
	Reason      string            `json:"reason,omitempty"`
}

type ExitNodes struct {
	Selected       *SelectedExitNode   `json:"selected,omitempty"`
	Available      []AvailableExitNode `json:"available,omitempty"`
	ReconcileError string              `json:"reconcileError,omitempty"`
}

type SetExitNodeRequest struct {
	ProfileName string `json:"profileName"`
	Peer        string `json:"peer"`
}

type DNSResolver struct {
	Addr                string       `json:"addr"`
	BootstrapResolution []netip.Addr `json:"bootstrapResolution,omitempty"`
	UseWithExitNode     bool         `json:"useWithExitNode,omitempty"`
}

type AvailableDNSRoute struct {
	Domain      string        `json:"domain"`
	ProfileID   string        `json:"profileId"`
	ProfileName string        `json:"profileName"`
	Source      string        `json:"source"`
	Resolvers   []DNSResolver `json:"resolvers,omitempty"`
}

type DNSRouteBinding struct {
	Domain              string        `json:"domain"`
	ProfileID           string        `json:"profileId"`
	ProfileName         string        `json:"profileName"`
	Policy              string        `json:"policy"`
	Source              string        `json:"source,omitempty"`
	State               string        `json:"state"`
	Reason              string        `json:"reason,omitempty"`
	CoveringRoute       string        `json:"coveringRoute,omitempty"`
	Resolvers           []DNSResolver `json:"resolvers,omitempty"`
	OverriddenBy        string        `json:"overriddenBy,omitempty"`
	OverrideProfileID   string        `json:"overrideProfileId,omitempty"`
	OverrideProfileName string        `json:"overrideProfileName,omitempty"`
}

type DNSRoutes struct {
	AcceptAllProfiles []AcceptAllProfile  `json:"acceptAllProfiles,omitempty"`
	Bindings          []DNSRouteBinding   `json:"bindings,omitempty"`
	Imported          []DNSRouteBinding   `json:"imported,omitempty"`
	Automatic         []DNSRouteBinding   `json:"automatic,omitempty"`
	Available         []AvailableDNSRoute `json:"available,omitempty"`
	ReconcileError    string              `json:"reconcileError,omitempty"`
}

type DNSRouteMutation struct {
	Domain      string `json:"domain"`
	ProfileName string `json:"profileName"`
}

type DNSRouteUnbind struct {
	Domain      string `json:"domain"`
	ProfileName string `json:"profileName,omitempty"`
}

type PatchDNSRoutesRequest struct {
	Bind      []DNSRouteMutation `json:"bind,omitempty"`
	Unbind    []DNSRouteUnbind   `json:"unbind,omitempty"`
	Replace   bool               `json:"replace,omitempty"`
	AcceptAll map[string]bool    `json:"acceptAll,omitempty"`
}

type ReplaceDNSRoutesRequest struct {
	Bindings  []DNSRouteMutation `json:"bindings,omitempty"`
	AcceptAll []string           `json:"acceptAll,omitempty"`
}

type InstalledSearchDomain struct {
	Domain      string `json:"domain"`
	ProfileID   string `json:"profileId"`
	ProfileName string `json:"profileName"`
}

type WaitingSearchDomain struct {
	Domain string `json:"domain"`
	Reason string `json:"reason"`
}

type AvailableSearchDomain struct {
	Domain      string `json:"domain"`
	ProfileID   string `json:"profileId"`
	ProfileName string `json:"profileName"`
}

type SearchDomains struct {
	Desired        []string                `json:"desired"`
	Installed      []InstalledSearchDomain `json:"installed,omitempty"`
	Waiting        []WaitingSearchDomain   `json:"waiting,omitempty"`
	Available      []AvailableSearchDomain `json:"available,omitempty"`
	ReconcileError string                  `json:"reconcileError,omitempty"`
}

type PatchSearchDomainsRequest struct {
	Add    []string `json:"add,omitempty"`
	Remove []string `json:"remove,omitempty"`
}

type ReplaceSearchDomainsRequest struct {
	Desired []string `json:"desired"`
}

func NewError(code, format string, args ...any) *Error {
	return &Error{Code: code, Message: fmt.Sprintf(format, args...)}
}
