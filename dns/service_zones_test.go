package dns

import (
	"net/netip"
	"slices"
	"testing"

	"golang.org/x/net/dns/dnsmessage"
	"tailscale.com/types/dnstype"
	"tailscale.com/util/dnsname"
)

// A root route without resolvers is what the daemon's plan holds while the
// root suffix is bound to a profile that offers no resolvers for it. It must
// compile to zones only, so that the OS keeps every other name.
func TestConfigForServiceRootRouteWithoutResolversLeavesZonesOnly(t *testing.T) {
	dnsCfg, err := configForService(ServiceConfig{
		Domains: []Domain{
			{ProfileID: "home", Suffix: "home.example", AuthoritativeOnly: true},
			{ProfileID: "work", Suffix: "work.example", AuthoritativeOnly: true},
		},
		Routes: []Route{
			{Suffix: ".", ProfileID: "home"},
			{Suffix: "corp.example", ProfileID: "work", Resolvers: []*dnstype.Resolver{{Addr: "127.0.0.1:5353"}}},
			{Suffix: "home.example", ProfileID: "home"},
			{Suffix: "work.example", ProfileID: "work"},
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(dnsCfg.DefaultResolvers) != 0 {
		t.Fatalf("default resolvers = %v, want none", dnsCfg.DefaultResolvers)
	}
	if len(dnsCfg.Routes) != 3 {
		t.Fatalf("routes = %v, want the three zones", dnsCfg.Routes)
	}
	for suffix, wantResolvers := range map[string]int{"corp.example": 1, "home.example": 0, "work.example": 0} {
		fqdn, err := dnsname.ToFQDN(suffix)
		if err != nil {
			t.Fatal(err)
		}
		if resolvers, ok := dnsCfg.Routes[fqdn]; !ok || len(resolvers) != wantResolvers {
			t.Fatalf("route %q = %v, present=%v; want %d resolvers", fqdn, resolvers, ok, wantResolvers)
		}
	}
	if _, ok := dnsCfg.Routes[dnsname.FQDN(".")]; ok {
		t.Fatal("root suffix was compiled as a zone")
	}
}

func TestReverseZonesCoverExactlyThePool(t *testing.T) {
	for _, test := range []struct {
		pool        string
		count       int
		first, last string
	}{
		{pool: "100.127.0.0/16", count: 1, first: "127.100.in-addr.arpa."},
		{pool: "10.250.0.0/24", count: 1, first: "0.250.10.in-addr.arpa."},
		{pool: "10.250.16.0/20", count: 16, first: "16.250.10.in-addr.arpa.", last: "31.250.10.in-addr.arpa."},
		{pool: "10.250.0.128/25", count: 128, first: "128.0.250.10.in-addr.arpa.", last: "255.0.250.10.in-addr.arpa."},
		{pool: "fd6d:6e65:7400::/56", count: 1, first: "0.0.0.0.4.7.5.6.e.6.d.6.d.f.ip6.arpa."},
		{pool: "fd6d:6e65:7400:80::/58", count: 4, first: "8.0.0.0.0.4.7.5.6.e.6.d.6.d.f.ip6.arpa.", last: "b.0.0.0.0.4.7.5.6.e.6.d.6.d.f.ip6.arpa."},
		{pool: "fd6d:6e65:7400::/120", count: 1, first: "0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.4.7.5.6.e.6.d.6.d.f.ip6.arpa."},
		{pool: "0.0.0.0/0"},
	} {
		zones := reverseZones(netip.MustParsePrefix(test.pool))
		if len(zones) != test.count {
			t.Fatalf("%s: %d zones %v, want %d", test.pool, len(zones), zones, test.count)
		}
		if test.count == 0 {
			continue
		}
		if string(zones[0]) != test.first {
			t.Fatalf("%s: first zone = %q, want %q", test.pool, zones[0], test.first)
		}
		if test.last != "" && string(zones[len(zones)-1]) != test.last {
			t.Fatalf("%s: last zone = %q, want %q", test.pool, zones[len(zones)-1], test.last)
		}
		for _, zone := range zones {
			if _, err := dnsname.ToFQDN(string(zone)); err != nil {
				t.Fatalf("%s: zone %q: %v", test.pool, zone, err)
			}
		}
	}
}

func TestConfigForServiceServesReverseZonesOfPoolsInUse(t *testing.T) {
	const (
		zoneV4 = dnsname.FQDN("127.100.in-addr.arpa.")
		zoneV6 = dnsname.FQDN("0.0.0.0.4.7.5.6.e.6.d.6.d.f.ip6.arpa.")
	)
	pools := []netip.Prefix{netip.MustParsePrefix("100.127.0.0/16"), netip.MustParsePrefix("fd6d:6e65:7400::/56")}
	recordV4 := Record{ProfileID: "home", Name: "peer.home.example", EffectiveIP: netip.MustParseAddr("100.127.0.7")}
	recordV6 := Record{ProfileID: "home", Name: "peer.home.example", EffectiveIP: netip.MustParseAddr("fd6d:6e65:7400::7")}
	for _, test := range []struct {
		name    string
		records []Record
		routes  []Route
		want    map[dnsname.FQDN]int // zone to its number of resolvers
	}{{
		name:    "both families",
		records: []Record{recordV4, recordV6},
		want:    map[dnsname.FQDN]int{zoneV4: 0, zoneV6: 0},
	}, {
		name:    "IPv4 only",
		records: []Record{recordV4},
		want:    map[dnsname.FQDN]int{zoneV4: 0},
	}, {
		name: "no records",
		want: map[dnsname.FQDN]int{},
	}, {
		name:    "address outside the pools",
		records: []Record{{ProfileID: "home", Name: "peer.home.example", EffectiveIP: netip.MustParseAddr("100.64.0.7")}},
		want:    map[dnsname.FQDN]int{},
	}, {
		name:    "tailnet routes the zone itself",
		records: []Record{recordV4},
		routes: []Route{{
			Suffix: "127.100.in-addr.arpa", ProfileID: "home", Resolvers: []*dnstype.Resolver{{Addr: "127.0.0.1:5353"}},
		}},
		want: map[dnsname.FQDN]int{zoneV4: 1},
	}} {
		t.Run(test.name, func(t *testing.T) {
			dnsCfg, err := configForService(ServiceConfig{
				Domains:        []Domain{{ProfileID: "home", Suffix: "home.example", AuthoritativeOnly: true}},
				Records:        test.records,
				Routes:         test.routes,
				EffectivePools: pools,
			})
			if err != nil {
				t.Fatal(err)
			}
			if len(dnsCfg.Routes) != len(test.want) {
				t.Fatalf("routes = %v, want %v", dnsCfg.Routes, test.want)
			}
			for zone, resolvers := range test.want {
				if got, ok := dnsCfg.Routes[zone]; !ok || len(got) != resolvers {
					t.Fatalf("zone %q = %v, present=%v; want %d resolvers", zone, got, ok, resolvers)
				}
			}
		})
	}
}

// Under split DNS the OS asks tailmix only for the zones it is given, so the
// reverse zone must be among them for a reverse lookup to be answered.
func TestManagerAnswersReverseLookupOfEffectiveAddressUnderSplitDNS(t *testing.T) {
	dnsCfg, err := configForService(ServiceConfig{
		Domains: []Domain{{ProfileID: "home", Suffix: "home.example", AuthoritativeOnly: true}},
		Records: []Record{
			{ProfileID: "home", Name: "peer.home.example", EffectiveIP: netip.MustParseAddr("100.127.0.7")},
			{ProfileID: "home", Name: "peer.home.example", EffectiveIP: netip.MustParseAddr("fd6d:6e65:7400::7")},
		},
		Routes:         []Route{{Suffix: "home.example", ProfileID: "home"}},
		EffectivePools: []netip.Prefix{netip.MustParsePrefix("100.127.0.0/16"), netip.MustParsePrefix("fd6d:6e65:7400::/56")},
	})
	if err != nil {
		t.Fatal(err)
	}
	configurator := &standInOSConfigurator{splitDNS: true}
	manager := newStandInManager(t, configurator, "linux")
	if err := manager.Set(dnsCfg); err != nil {
		t.Fatal(err)
	}
	want := []dnsname.FQDN{"0.0.0.0.4.7.5.6.e.6.d.6.d.f.ip6.arpa.", "127.100.in-addr.arpa.", "home.example."}
	if !slices.Equal(configurator.config.MatchDomains, want) {
		t.Fatalf("OS match domains = %v, want %v", configurator.config.MatchDomains, want)
	}

	for _, name := range []string{
		"7.0.127.100.in-addr.arpa.",
		"7.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.4.7.5.6.e.6.d.6.d.f.ip6.arpa.",
	} {
		covered := false
		for _, zone := range configurator.config.MatchDomains {
			covered = covered || zone.Contains(dnsname.FQDN(name))
		}
		if !covered {
			t.Fatalf("no OS match domain covers %s", name)
		}
		answer := queryManager(t, manager, name, dnsmessage.TypePTR)
		if answer.RCode != dnsmessage.RCodeSuccess || len(answer.Answers) != 1 {
			t.Fatalf("reverse lookup of %s = %v with %d answers, want one", name, answer.RCode, len(answer.Answers))
		}
		ptr, ok := answer.Answers[0].Body.(*dnsmessage.PTRResource)
		if !ok || ptr.PTR.String() != "peer.home.example." {
			t.Fatalf("reverse lookup of %s = %v, want peer.home.example.", name, answer.Answers[0].Body)
		}
	}
	if missing := queryManager(t, manager, "8.0.127.100.in-addr.arpa.", dnsmessage.TypePTR); missing.RCode != dnsmessage.RCodeNameError {
		t.Fatalf("reverse lookup of an unused pool address = %v, want NXDOMAIN", missing.RCode)
	}
}
