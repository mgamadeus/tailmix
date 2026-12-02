package dns

import (
	"testing"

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
