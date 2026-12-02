package routingpolicy

import (
	"net/netip"
	"testing"

	"github.com/maisem/tailmix/profile"
	"github.com/maisem/tailmix/state"
	"tailscale.com/types/dnstype"
)

const (
	workRootResolver = "192.0.2.1"
	homeRootResolver = "192.0.2.2"
)

func rootDNSRoute(source, resolver string) []profile.DNSRouteStatus {
	return []profile.DNSRouteStatus{{
		Domain: ".", Source: source, Resolvers: []*dnstype.Resolver{{Addr: resolver}},
	}}
}

func findDNSEntry(entries []DNSEntry, domain string) (DNSEntry, bool) {
	for _, entry := range entries {
		if entry.Domain == domain {
			return entry, true
		}
	}
	return DNSEntry{}, false
}

// rootDNSWant describes the entry that decides who answers a name no tailnet
// routes. An empty policy means no entry covers it: it stays with the system.
type rootDNSWant struct {
	policy, profileID, source, resolver, reason string
}

func checkRootDNS(t *testing.T, plan DNSPlan, want rootDNSWant) {
	t.Helper()
	entry, matched := plan.Resolve("example.com")
	if want.policy == "" {
		if matched {
			t.Fatalf("unrouted name resolved to %+v, want no route", entry)
		}
		return
	}
	if !matched || entry.Domain != "." || entry.Policy != want.policy ||
		entry.ProfileID != want.profileID || entry.Source != want.source ||
		entry.Reason != want.reason || entry.Active != (want.reason == "") {
		t.Fatalf("root route = %+v, %v; want %+v", entry, matched, want)
	}
	if want.resolver == "" {
		if len(entry.Resolvers) != 0 {
			t.Fatalf("root resolvers = %v, want none", entry.Resolvers)
		}
		return
	}
	if len(entry.Resolvers) != 1 || entry.Resolvers[0].Addr != want.resolver {
		t.Fatalf("root resolvers = %v, want %s", entry.Resolvers, want.resolver)
	}
}

func TestDNSAcceptAllImportsOverrideButNotFallback(t *testing.T) {
	boundToWork := []state.DNSRouteBinding{{Domain: ".", ProfileID: "work-id"}}
	for _, test := range []struct {
		name           string
		work, home     []profile.DNSRouteStatus
		bindings       []state.DNSRouteBinding
		want           rootDNSWant
		importedReason string // of the imported root entry; "none" when there must be none
	}{{
		name:           "nothing for other names",
		importedReason: "none",
	}, {
		name:           "nothing for other names, bound",
		home:           rootDNSRoute("default", homeRootResolver),
		bindings:       boundToWork,
		want:           rootDNSWant{policy: "bound", profileID: "work-id", reason: "dns_route_not_advertised"},
		importedReason: "explicit_override",
	}, {
		name:           "fallback",
		work:           rootDNSRoute("fallback", workRootResolver),
		importedReason: "none",
	}, {
		name:           "fallback, bound",
		work:           rootDNSRoute("fallback", workRootResolver),
		bindings:       boundToWork,
		want:           rootDNSWant{policy: "bound", profileID: "work-id", source: "fallback", resolver: workRootResolver},
		importedReason: "none",
	}, {
		name: "override",
		work: rootDNSRoute("default", workRootResolver),
		want: rootDNSWant{policy: "accept-all", profileID: "work-id", source: "default", resolver: workRootResolver},
	}, {
		name:           "override, bound",
		work:           rootDNSRoute("default", workRootResolver),
		bindings:       boundToWork,
		want:           rootDNSWant{policy: "bound", profileID: "work-id", source: "default", resolver: workRootResolver},
		importedReason: "explicit_override",
	}, {
		name:           "two overrides",
		work:           rootDNSRoute("default", workRootResolver),
		home:           rootDNSRoute("default", homeRootResolver),
		want:           rootDNSWant{policy: "accept-all", reason: "ambiguous_route"},
		importedReason: "ambiguous_route",
	}, {
		name:           "two overrides, bound",
		work:           rootDNSRoute("default", workRootResolver),
		home:           rootDNSRoute("default", homeRootResolver),
		bindings:       boundToWork,
		want:           rootDNSWant{policy: "bound", profileID: "work-id", source: "default", resolver: workRootResolver},
		importedReason: "explicit_override",
	}, {
		name: "override beside another profile's fallback",
		work: rootDNSRoute("default", workRootResolver),
		home: rootDNSRoute("fallback", homeRootResolver),
		want: rootDNSWant{policy: "accept-all", profileID: "work-id", source: "default", resolver: workRootResolver},
	}, {
		name:           "fallback bound beside another profile's override",
		work:           rootDNSRoute("fallback", workRootResolver),
		home:           rootDNSRoute("default", homeRootResolver),
		bindings:       boundToWork,
		want:           rootDNSWant{policy: "bound", profileID: "work-id", source: "fallback", resolver: workRootResolver},
		importedReason: "explicit_override",
	}} {
		t.Run(test.name, func(t *testing.T) {
			st := state.State{
				Profiles: []state.Profile{
					{ID: "work-id", Name: "work", AcceptAllDNSRoutes: true},
					{ID: "home-id", Name: "home", AcceptAllDNSRoutes: true},
				},
				DNSRouteBindings: test.bindings,
			}
			plan := BuildDNS(st, []profile.Status{
				{ProfileID: "work-id", BackendState: "Running", MagicDNSSuffix: "work.example", DNSRoutes: test.work},
				{ProfileID: "home-id", BackendState: "Running", MagicDNSSuffix: "home.example", DNSRoutes: test.home},
			})
			checkRootDNS(t, plan, test.want)

			imported, ok := findDNSEntry(plan.Imported, ".")
			switch {
			case test.importedReason == "none":
				if ok {
					t.Fatalf("imported root route = %+v, want none", imported)
				}
				for _, resource := range plan.Resource.Imported {
					if resource.Domain == "." {
						t.Fatalf("imported root resource = %+v, want none", resource)
					}
				}
			case !ok || imported.Reason != test.importedReason || imported.Active != (test.importedReason == ""):
				t.Fatalf("imported root route = %+v, %v; want reason %q", imported, ok, test.importedReason)
			}

			// Whatever is imported, each offer stays listed with its source.
			offered := map[string]string{}
			for _, available := range plan.Resource.Available {
				if available.Domain == "." {
					offered[available.ProfileID] = available.Source
				}
			}
			for profileID, routes := range map[string][]profile.DNSRouteStatus{"work-id": test.work, "home-id": test.home} {
				want := ""
				if len(routes) != 0 {
					want = routes[0].Source
				}
				if offered[profileID] != want {
					t.Fatalf("available root route of %s has source %q, want %q", profileID, offered[profileID], want)
				}
			}
			for _, binding := range plan.Resource.Bindings {
				if binding.Source != test.want.source {
					t.Fatalf("binding resource = %+v, want source %q", binding, test.want.source)
				}
			}
			if _, matched := plan.Resolve("peer.work.example"); !matched {
				t.Fatal("MagicDNS import was lost")
			}
		})
	}
}

func TestExitNodeRootDNSRouteYieldsToOverrideAndBindingOnly(t *testing.T) {
	boundToHome := []state.DNSRouteBinding{{Domain: ".", ProfileID: "home-id"}}
	exitNode := rootDNSWant{policy: "automatic", profileID: "work-id", source: "exit-node"}
	for _, test := range []struct {
		name            string
		work, home      []profile.DNSRouteStatus
		bindings        []state.DNSRouteBinding
		homeDisabled    bool
		homeState       string
		want            rootDNSWant
		automaticReason string
	}{{
		name: "exit profile sends a fallback",
		work: rootDNSRoute("fallback", workRootResolver),
		want: exitNode,
	}, {
		name: "another profile sends a fallback",
		home: rootDNSRoute("fallback", homeRootResolver),
		want: exitNode,
	}, {
		name:            "another profile orders an override",
		home:            rootDNSRoute("default", homeRootResolver),
		want:            rootDNSWant{policy: "accept-all", profileID: "home-id", source: "default", resolver: homeRootResolver},
		automaticReason: "policy_override",
	}, {
		name:            "root bound to another profile's fallback",
		home:            rootDNSRoute("fallback", homeRootResolver),
		bindings:        boundToHome,
		want:            rootDNSWant{policy: "bound", profileID: "home-id", source: "fallback", resolver: homeRootResolver},
		automaticReason: "policy_override",
	}, {
		name:            "two profiles order an override",
		work:            rootDNSRoute("default", workRootResolver),
		home:            rootDNSRoute("default", homeRootResolver),
		want:            rootDNSWant{policy: "accept-all", reason: "ambiguous_route"},
		automaticReason: "policy_override",
	}, {
		name:            "root bound to a disabled profile",
		home:            rootDNSRoute("fallback", homeRootResolver),
		bindings:        boundToHome,
		homeDisabled:    true,
		want:            rootDNSWant{policy: "bound", profileID: "home-id", reason: "profile_unavailable"},
		automaticReason: "policy_override",
	}, {
		name:            "root bound to a signed-out profile",
		home:            rootDNSRoute("fallback", homeRootResolver),
		bindings:        boundToHome,
		homeState:       "NeedsLogin",
		want:            rootDNSWant{policy: "bound", profileID: "home-id", reason: "profile_unavailable"},
		automaticReason: "policy_override",
	}} {
		t.Run(test.name, func(t *testing.T) {
			st := state.State{
				Profiles: []state.Profile{
					{ID: "work-id", Name: "work", AcceptAllDNSRoutes: true},
					{ID: "home-id", Name: "home", AcceptAllDNSRoutes: true, Disabled: test.homeDisabled},
				},
				DNSRouteBindings: test.bindings,
				ExitNode: &state.ExitNode{
					ProfileID: "work-id",
					NodeID:    "exit-node",
					PeerIP:    netip.MustParseAddr("100.64.0.20"),
				},
			}
			homeState := "Running"
			if test.homeState != "" {
				homeState = test.homeState
			}
			plan := BuildDNS(st, []profile.Status{
				{ProfileID: "work-id", BackendState: "Running", ExitNodeID: "exit-node", DNSRoutes: test.work},
				{ProfileID: "home-id", BackendState: homeState, DNSRoutes: test.home},
			})
			checkRootDNS(t, plan, test.want)

			automatic, ok := findDNSEntry(plan.Automatic, ".")
			if !ok || automatic.Source != "exit-node" || automatic.ProfileID != "work-id" || !automatic.ProfileDNS ||
				automatic.Reason != test.automaticReason || automatic.Active != (test.automaticReason == "") {
				t.Fatalf("automatic exit-node route = %+v, %v; want reason %q", automatic, ok, test.automaticReason)
			}
		})
	}
}

func TestRootDNSBindingIgnoresLocationWhileImportDoesNot(t *testing.T) {
	atHome := &state.Location{Enabled: true, Current: state.LocationHome}
	for _, test := range []struct {
		name     string
		source   string
		bindings []state.DNSRouteBinding
		want     rootDNSWant
	}{{
		name:   "override",
		source: "default",
	}, {
		name:   "fallback",
		source: "fallback",
	}, {
		name:     "fallback, bound",
		source:   "fallback",
		bindings: []state.DNSRouteBinding{{Domain: ".", ProfileID: "work-id"}},
		want:     rootDNSWant{policy: "bound", profileID: "work-id", source: "fallback", resolver: workRootResolver},
	}} {
		t.Run(test.name, func(t *testing.T) {
			st := state.State{
				Profiles:         []state.Profile{{ID: "work-id", Name: "work", AcceptAllDNSRoutes: true, Location: atHome}},
				DNSRouteBindings: test.bindings,
			}
			plan := BuildDNS(st, []profile.Status{{
				ProfileID: "work-id", BackendState: "Running", DNSRoutes: rootDNSRoute(test.source, workRootResolver),
			}})
			checkRootDNS(t, plan, test.want)
			if len(plan.Imported) != 0 {
				t.Fatalf("imported at home = %+v, want none", plan.Imported)
			}
		})
	}
}

func TestSearchDomainCoveredOnlyByFallbackWaits(t *testing.T) {
	for _, test := range []struct {
		name      string
		source    string
		bindings  []state.DNSRouteBinding
		installed bool
	}{{
		name:      "override",
		source:    "default",
		installed: true,
	}, {
		name:   "fallback",
		source: "fallback",
	}, {
		name:      "fallback, bound",
		source:    "fallback",
		bindings:  []state.DNSRouteBinding{{Domain: ".", ProfileID: "work-id"}},
		installed: true,
	}} {
		t.Run(test.name, func(t *testing.T) {
			st := state.State{
				Profiles:         []state.Profile{{ID: "work-id", Name: "work", AcceptAllDNSRoutes: true}},
				DNSRouteBindings: test.bindings,
				SearchDomains:    []string{"corp.example"},
			}
			plan := BuildDNS(st, []profile.Status{{
				ProfileID: "work-id", BackendState: "Running", DNSRoutes: rootDNSRoute(test.source, workRootResolver),
			}})
			if test.installed {
				if len(plan.Search.Installed) != 1 || plan.Search.Installed[0].ProfileID != "work-id" || len(plan.Search.Waiting) != 0 {
					t.Fatalf("search domains = %+v, want installed through work", plan.Search)
				}
				return
			}
			if len(plan.Search.Installed) != 0 || len(plan.Search.Waiting) != 1 ||
				plan.Search.Waiting[0].Domain != "corp.example" || plan.Search.Waiting[0].Reason != "no_active_route" {
				t.Fatalf("search domains = %+v, want corp.example waiting for a route", plan.Search)
			}
		})
	}
}
