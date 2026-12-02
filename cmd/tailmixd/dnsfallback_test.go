package main

import (
	"net/netip"
	"testing"

	tailmixdns "github.com/maisem/tailmix/dns"
	tailmixprofile "github.com/maisem/tailmix/profile"
	"github.com/maisem/tailmix/state"
	"tailscale.com/types/dnstype"
)

func fallbackTestStatuses(workRootSource string) []tailmixprofile.Status {
	work := tailmixprofile.Status{
		ProfileID:      "work",
		BackendState:   "Running",
		MagicDNSSuffix: "work.example",
		SelfNodeID:     "work-self",
		SelfDNSName:    "tailmix-work.work.example",
		SelfIPs:        []netip.Addr{netip.MustParseAddr("100.64.0.2")},
		DNSRoutes: []tailmixprofile.DNSRouteStatus{{
			Domain: "corp.example", Source: "split-dns", Resolvers: []*dnstype.Resolver{{Addr: "10.0.0.53"}},
		}},
	}
	if workRootSource != "" {
		work.DNSRoutes = append(work.DNSRoutes, tailmixprofile.DNSRouteStatus{
			Domain: ".", Source: workRootSource, Resolvers: []*dnstype.Resolver{{Addr: "9.9.9.9"}},
		})
	}
	return []tailmixprofile.Status{{
		ProfileID:      "home",
		BackendState:   "Running",
		MagicDNSSuffix: "home.example",
		SelfNodeID:     "home-self",
		SelfDNSName:    "tailmix-home.home.example",
		SelfIPs:        []netip.Addr{netip.MustParseAddr("100.64.0.1")},
		Peers: []tailmixprofile.PeerStatus{{
			// Shared in from another tailnet: its name is outside home.example.
			NodeID:       "shared-node",
			DNSName:      "external-node.shared.example",
			TailscaleIPs: []netip.Addr{netip.MustParseAddr("100.64.0.9")},
		}},
	}, work}
}

func fallbackTestState(bindings ...state.DNSRouteBinding) state.State {
	return state.State{
		SyntheticPool:   "10.250.0.0/16",
		SyntheticPoolV6: "fd6d:6e65:7400::/120",
		Profiles: []state.Profile{
			{ID: "home", Name: "home", AcceptAllDNSRoutes: true},
			{ID: "work", Name: "work", AcceptAllDNSRoutes: true},
		},
		DNSRouteBindings: bindings,
	}
}

func dnsRouteBySuffix(routes []tailmixdns.Route, suffix string) (tailmixdns.Route, bool) {
	for _, route := range routes {
		if route.Suffix == suffix {
			return route, true
		}
	}
	return tailmixdns.Route{}, false
}

func requireTailnetZones(t *testing.T, routes []tailmixdns.Route) {
	t.Helper()
	for _, suffix := range []string{"home.example", "work.example"} {
		if route, ok := dnsRouteBySuffix(routes, suffix); !ok || len(route.Resolvers) != 0 {
			t.Fatalf("MagicDNS zone %q = %+v, %v; want a local zone", suffix, route, ok)
		}
	}
	if route, ok := dnsRouteBySuffix(routes, "corp.example"); !ok || route.ProfileID != "work" || len(route.Resolvers) != 1 {
		t.Fatalf("split-DNS zone = %+v, %v; want corp.example through work", route, ok)
	}
}

func TestTUNPlanDoesNotInstallFallbackAsRootRoute(t *testing.T) {
	plan, err := buildTUNPlan(fallbackTestState(), fallbackTestStatuses("fallback"))
	if err != nil {
		t.Fatal(err)
	}
	if route, ok := dnsRouteBySuffix(plan.DNSConfig.Routes, "."); ok {
		t.Fatalf("root DNS route = %+v, want none for an unbound fallback", route)
	}
	requireTailnetZones(t, plan.DNSConfig.Routes)

	// With the root route gone, a shared-in name is no longer claimed by
	// another profile's resolvers and is answered by exact name.
	const sharedName = "external-node.shared.example"
	found := false
	for _, record := range plan.Records {
		if record.Name == sharedName && record.ProfileID == "home" {
			found = true
		}
	}
	if !found {
		t.Fatalf("shared-in record was dropped: %v", plan.Records)
	}
	if route, ok := dnsRouteBySuffix(plan.DNSConfig.Routes, sharedName); !ok || len(route.Resolvers) != 0 {
		t.Fatalf("shared-in route = %+v, %v; want an exact local route", route, ok)
	}
}

func TestTUNPlanInstallsBoundFallbackAsRootRoute(t *testing.T) {
	plan, err := buildTUNPlan(
		fallbackTestState(state.DNSRouteBinding{Domain: ".", ProfileID: "work"}),
		fallbackTestStatuses("fallback"),
	)
	if err != nil {
		t.Fatal(err)
	}
	route, ok := dnsRouteBySuffix(plan.DNSConfig.Routes, ".")
	if !ok || route.ProfileID != "work" || len(route.Resolvers) != 1 || route.Resolvers[0].Addr != "9.9.9.9" {
		t.Fatalf("root DNS route = %+v, %v; want work's fallback resolvers", route, ok)
	}
	requireTailnetZones(t, plan.DNSConfig.Routes)
}

func TestTUNPlanWaitingRootBindingLeavesZonesOnly(t *testing.T) {
	// The root suffix is bound to a profile that offers no resolvers for it,
	// while another profile orders an override. The binding waits and keeps
	// the override out, so no profile's resolvers answer other names.
	plan, err := buildTUNPlan(
		fallbackTestState(state.DNSRouteBinding{Domain: ".", ProfileID: "home"}),
		fallbackTestStatuses("default"),
	)
	if err != nil {
		t.Fatal(err)
	}
	if len(plan.DNSPolicy.Exact) != 1 || plan.DNSPolicy.Exact[0].Active ||
		plan.DNSPolicy.Exact[0].Reason != "dns_route_not_advertised" {
		t.Fatalf("root binding = %+v, want waiting for an advertised route", plan.DNSPolicy.Exact)
	}
	route, ok := dnsRouteBySuffix(plan.DNSConfig.Routes, ".")
	if !ok || len(route.Resolvers) != 0 || route.ProfileDNS {
		t.Fatalf("root DNS route = %+v, %v; want one without resolvers", route, ok)
	}
	requireTailnetZones(t, plan.DNSConfig.Routes)
}

func TestTUNPlanPassesEffectivePoolsToDNS(t *testing.T) {
	plan, err := buildTUNPlan(fallbackTestState(), fallbackTestStatuses(""))
	if err != nil {
		t.Fatal(err)
	}
	want := []netip.Prefix{netip.MustParsePrefix("10.250.0.0/16"), netip.MustParsePrefix("fd6d:6e65:7400::/120")}
	if len(plan.DNSConfig.EffectivePools) != 2 ||
		plan.DNSConfig.EffectivePools[0] != want[0] || plan.DNSConfig.EffectivePools[1] != want[1] {
		t.Fatalf("effective pools for DNS = %v, want %v", plan.DNSConfig.EffectivePools, want)
	}
	for _, record := range plan.Records {
		if !want[0].Contains(record.EffectiveIP) && !want[1].Contains(record.EffectiveIP) {
			t.Fatalf("record %+v is outside the pools whose reverse zones are served", record)
		}
	}
}
