//go:build darwin || linux

package dns

import (
	"errors"
	"net/netip"
	"slices"
	"testing"

	"golang.org/x/net/dns/dnsmessage"
	tailscaledns "tailscale.com/net/dns"
	"tailscale.com/types/dnstype"
	"tailscale.com/util/dnsname"
)

// zonesOnlyConfig is what the daemon hands the DNS service when no profile
// answers other names: MagicDNS zones, a split-DNS zone and, while the root
// suffix waits for its binding, a root route without resolvers.
func zonesOnlyConfig(t *testing.T, rootResolvers ...*dnstype.Resolver) tailscaledns.Config {
	t.Helper()
	dnsCfg, err := configForService(ServiceConfig{
		Domains: []Domain{
			{ProfileID: "home", Suffix: "home.example", AuthoritativeOnly: true},
			{ProfileID: "work", Suffix: "work.example", AuthoritativeOnly: true},
		},
		Records:        []Record{{ProfileID: "home", Name: "peer.home.example", EffectiveIP: netip.MustParseAddr("100.127.0.7")}},
		EffectivePools: []netip.Prefix{netip.MustParsePrefix("100.127.0.0/16")},
		Routes: []Route{
			{Suffix: ".", ProfileID: "work", Resolvers: rootResolvers},
			{Suffix: "corp.example", ProfileID: "work", Resolvers: []*dnstype.Resolver{{Addr: "127.0.0.1:5353"}}},
			{Suffix: "home.example", ProfileID: "home"},
			{Suffix: "work.example", ProfileID: "work"},
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	return dnsCfg
}

func upstreamAddrs(manager *tailscaledns.Manager, name dnsname.FQDN) []string {
	var addrs []string
	for _, resolver := range manager.Resolver().GetUpstreamResolvers(name) {
		addrs = append(addrs, resolver.Addr)
	}
	return addrs
}

// The DNS policy is the same on every OS; what the OS can do with zones and
// no resolver for other names differs by backend. Each case stands for one
// kind of backend Tailscale's manager knows.
func TestZonesOnlyConfigByKindOfOSBackend(t *testing.T) {
	resolverIP := netip.MustParseAddr("100.127.0.53")
	hostResolver := netip.MustParseAddr("192.0.2.53")
	zones := []dnsname.FQDN{"127.100.in-addr.arpa.", "corp.example.", "home.example.", "work.example."}
	for _, test := range []struct {
		name string
		// The backend: whether it can scope a resolver to zones, and what
		// reading the host's own configuration gives.
		splitDNS bool
		base     tailscaledns.OSConfig
		baseErr  error
		root     []*dnstype.Resolver // resolvers of a bound root route, if any

		wantErr       error // Set fails with this error
		wantZones     []dnsname.FQDN
		wantOtherName []string // where a name outside every zone is sent
	}{{
		// systemd-resolved, NetworkManager with dnsmasq or resolved, macOS.
		name:      "split DNS",
		splitDNS:  true,
		baseErr:   errors.New("base config must not be read"),
		wantZones: zones,
	}, {
		// Plain resolv.conf, resolvconf, openresolv: tailmix stays the
		// resolver for every name and hands other names to the host's own.
		name:          "no split DNS, host has resolvers",
		base:          tailscaledns.OSConfig{Nameservers: []netip.Addr{hostResolver}},
		wantOtherName: []string{hostResolver.String()},
	}, {
		name:    "no split DNS, host has no resolvers",
		wantErr: tailscaledns.ErrGetBaseConfigNoResolvers,
	}, {
		name:    "no split DNS, host reports no resolvers",
		baseErr: tailscaledns.ErrGetBaseConfigNoResolvers,
		wantErr: tailscaledns.ErrGetBaseConfigNoResolvers,
	}, {
		name:    "no split DNS, host configuration not readable",
		baseErr: tailscaledns.ErrGetBaseConfigNotSupported,
		wantErr: tailscaledns.ErrGetBaseConfigNotSupported,
	}, {
		// A binding of the root suffix brings resolvers of its own, so the
		// host's configuration no longer matters.
		name:          "no split DNS, host has no resolvers, root bound",
		root:          []*dnstype.Resolver{{Addr: "127.0.0.1:5354"}},
		wantOtherName: []string{"127.0.0.1:5354"},
	}} {
		t.Run(test.name, func(t *testing.T) {
			backend := &standInOSConfigurator{splitDNS: test.splitDNS, base: test.base, baseErr: test.baseErr}
			manager := newStandInManager(t, resolverIPConfigurator{OSConfigurator: backend, resolverIP: resolverIP}, "linux")
			err := manager.Set(zonesOnlyConfig(t, test.root...))
			if test.wantErr != nil {
				if !errors.Is(err, test.wantErr) {
					t.Fatalf("Set = %v, want %v", err, test.wantErr)
				}
				// tailmix does not take DNS over: the OS keeps what it had,
				// and tailnet names do not resolve through it.
				if backend.sets != 0 {
					t.Fatalf("OS DNS was configured %d times with %+v, want it left alone", backend.sets, backend.config)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if backend.sets != 1 || !slices.Equal(backend.config.Nameservers, []netip.Addr{resolverIP}) {
				t.Fatalf("OS config = %+v after %d sets, want tailmix's resolver set once", backend.config, backend.sets)
			}
			if !slices.Equal(backend.config.MatchDomains, test.wantZones) {
				t.Fatalf("OS match domains = %v, want %v", backend.config.MatchDomains, test.wantZones)
			}
			if got := upstreamAddrs(manager, "www.example.org."); !slices.Equal(got, test.wantOtherName) {
				t.Fatalf("a name outside every zone is sent to %v, want %v", got, test.wantOtherName)
			}
			if got := upstreamAddrs(manager, "db.corp.example."); !slices.Equal(got, []string{"127.0.0.1:5353"}) {
				t.Fatalf("a name in the split-DNS zone is sent to %v, want its resolver", got)
			}
			if answer := queryManager(t, manager, "peer.home.example.", dnsmessage.TypeA); len(answer.Answers) != 1 {
				t.Fatalf("MagicDNS name got %d answers (%v), want one", len(answer.Answers), answer.RCode)
			}
			if len(test.wantOtherName) == 0 {
				// Asked all the same, tailmix has nowhere to send the name.
				if answer := queryManager(t, manager, "www.example.org.", dnsmessage.TypeA); answer.RCode != dnsmessage.RCodeServerFailure {
					t.Fatalf("a name outside every zone = %v, want SERVFAIL", answer.RCode)
				}
			}
		})
	}
}

// What tailmix writes to the OS is its own resolver address, which no guard
// in Tailscale's backends knows. A base configuration that picked it up, as a
// saved resolv.conf that is a link to the live one does, must not make the
// resolver forward to itself.
func TestResolverIPConfiguratorDropsOwnAddressFromBaseConfig(t *testing.T) {
	resolverIP := netip.MustParseAddr("100.127.0.53")
	hostResolver := netip.MustParseAddr("192.0.2.53")

	base := tailscaledns.OSConfig{
		Nameservers: []netip.Addr{resolverIP, ServiceIP(), hostResolver},
		Resolvers: []*dnstype.Resolver{
			{Addr: resolverIP.String()}, {Addr: resolverIP.String() + ":5353"}, {Addr: ServiceIP().String()},
			{Addr: hostResolver.String() + ":5353"},
		},
	}
	backend := &standInOSConfigurator{base: base}
	got, err := resolverIPConfigurator{OSConfigurator: backend, resolverIP: resolverIP}.GetBaseConfig()
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(got.Nameservers, []netip.Addr{hostResolver}) {
		t.Fatalf("base nameservers = %v, want only %v", got.Nameservers, hostResolver)
	}
	if len(got.Resolvers) != 1 || got.Resolvers[0].Addr != hostResolver.String()+":5353" {
		t.Fatalf("base resolvers = %v, want only the host's", got.Resolvers)
	}
	if len(backend.base.Nameservers) != 3 || backend.base.Nameservers[0] != resolverIP || len(backend.base.Resolvers) != 4 {
		t.Fatalf("the backend's own configuration was changed: %+v", backend.base)
	}

	for _, test := range []struct {
		name string
		base []netip.Addr
		want []string // where a name outside every zone is sent; nil when DNS is left alone
	}{
		{name: "beside the host's resolver", base: []netip.Addr{resolverIP, hostResolver}, want: []string{hostResolver.String()}},
		{name: "alone", base: []netip.Addr{resolverIP}},
		{name: "Tailscale's service address alone", base: []netip.Addr{ServiceIP()}},
	} {
		t.Run(test.name, func(t *testing.T) {
			backend := &standInOSConfigurator{base: tailscaledns.OSConfig{Nameservers: test.base}}
			manager := newStandInManager(t, resolverIPConfigurator{OSConfigurator: backend, resolverIP: resolverIP}, "linux")
			err := manager.Set(zonesOnlyConfig(t))
			if test.want == nil {
				if !errors.Is(err, tailscaledns.ErrGetBaseConfigNoResolvers) || backend.sets != 0 {
					t.Fatalf("Set = %v after %d OS configurations, want DNS left alone for lack of resolvers", err, backend.sets)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if got := upstreamAddrs(manager, "www.example.org."); !slices.Equal(got, test.want) {
				t.Fatalf("a name outside every zone is sent to %v, want %v", got, test.want)
			}
		})
	}
}
