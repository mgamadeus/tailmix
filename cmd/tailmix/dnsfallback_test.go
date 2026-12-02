package main

import (
	"bytes"
	"strings"
	"testing"

	"github.com/maisem/tailmix/controlapi"
)

func TestDNSRouteListShowsFallbackSource(t *testing.T) {
	offered := controlapi.AvailableDNSRoute{
		Domain: ".", ProfileID: "work-id", ProfileName: "work",
		Source: "fallback", Resolvers: []controlapi.DNSResolver{{Addr: "192.0.2.1"}},
	}
	rootLine := func(routes controlapi.DNSRoutes) string {
		t.Helper()
		var output bytes.Buffer
		writeDNSRoutes(&output, routes, false)
		var lines []string
		for _, line := range strings.Split(output.String(), "\n") {
			if strings.HasPrefix(line, ".") {
				lines = append(lines, line)
			}
		}
		if len(lines) != 1 {
			t.Fatalf("root route appears on %d lines, want one:\n%s", len(lines), output.String())
		}
		return strings.Join(strings.Fields(lines[0]), " ")
	}

	// Offered only: listed with its source and no state.
	if got, want := rootLine(controlapi.DNSRoutes{
		AcceptAllProfiles: []controlapi.AcceptAllProfile{{ProfileID: "work-id", ProfileName: "work", State: "installed"}},
		Available:         []controlapi.AvailableDNSRoute{offered},
	}), ". work fallback 192.0.2.1"; got != want {
		t.Fatalf("offered fallback line = %q, want %q", got, want)
	}

	// Bound: the same route, installed.
	if got, want := rootLine(controlapi.DNSRoutes{
		Bindings: []controlapi.DNSRouteBinding{{
			Domain: ".", ProfileID: "work-id", ProfileName: "work", Policy: "bound",
			Source: "fallback", State: "installed", Resolvers: offered.Resolvers,
		}},
		Available: []controlapi.AvailableDNSRoute{offered},
	}), ". work fallback ✓ 192.0.2.1"; got != want {
		t.Fatalf("bound fallback line = %q, want %q", got, want)
	}

	if !strings.Contains(dnsRoutesHelp, `"fallback"`) {
		t.Fatalf("DNS route help does not explain the fallback source:\n%s", dnsRoutesHelp)
	}
}
