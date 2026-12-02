package profile

import (
	"context"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/maisem/tailmix/netns"
	"tailscale.com/envknob"
	"tailscale.com/hostinfo"
	"tailscale.com/net/stun/stuntest"
	"tailscale.com/tailcfg"
	"tailscale.com/tstest/integration/testcontrol"
	"tailscale.com/types/dnstype"
	"tailscale.com/types/logger"
	"tailscale.com/types/nettype"
)

// TestTSNetEngineReportsRootRouteSourceFromNetmap joins Tailscale's test
// login server on localhost and reads the root route from a real netmap.
func TestTSNetEngineReportsRootRouteSourceFromNetmap(t *testing.T) {
	if testing.Short() {
		t.Skip("starts a node against a local test login server")
	}
	derpMap := localRelayMap(t)
	override := []*dnstype.Resolver{{Addr: "192.0.2.1"}}
	fallback := []*dnstype.Resolver{{Addr: "192.0.2.2"}}
	for _, test := range []struct {
		name         string
		dns          tailcfg.DNSConfig
		wantSource   string
		wantResolver string
	}{
		{name: "fallback only", dns: tailcfg.DNSConfig{FallbackResolvers: fallback}, wantSource: "fallback", wantResolver: "192.0.2.2"},
		{name: "override", dns: tailcfg.DNSConfig{Resolvers: override}, wantSource: "default", wantResolver: "192.0.2.1"},
		{name: "both", dns: tailcfg.DNSConfig{Resolvers: override, FallbackResolvers: fallback}, wantSource: "default", wantResolver: "192.0.2.1"},
		{name: "neither", dns: tailcfg.DNSConfig{}},
	} {
		t.Run(test.name, func(t *testing.T) {
			test.dns.Proxied = true
			control := &testcontrol.Server{
				DERPMap:        derpMap,
				DNSConfig:      &test.dns,
				MagicDNSDomain: "example.ts.net",
			}
			control.HTTPTestServer = httptest.NewUnstartedServer(control)
			control.HTTPTestServer.Start()
			t.Cleanup(control.HTTPTestServer.Close)

			status := runNode(t, control)

			var root []DNSRouteStatus
			for _, route := range status.DNSRoutes {
				if route.Domain == "." {
					root = append(root, route)
				}
			}
			if test.wantSource == "" {
				if len(root) != 0 {
					t.Fatalf("root routes = %+v, want none", root)
				}
				return
			}
			if len(root) != 1 || root[0].Source != test.wantSource ||
				len(root[0].Resolvers) != 1 || root[0].Resolvers[0].Addr != test.wantResolver {
				t.Fatalf("root routes = %+v, want one with source %q and resolver %s", root, test.wantSource, test.wantResolver)
			}
		})
	}
}

// localRelayMap keeps a test node on localhost and returns the relay map for
// its test login server.
func localRelayMap(t *testing.T) *tailcfg.DERPMap {
	t.Helper()
	// Everything stays on localhost: no socket bound to the physical
	// interface, and no port-mapping probe to the gateway.
	netns.SetEnabled(false)
	t.Cleanup(func() { netns.SetEnabled(true) })
	envknob.Setenv("TS_DISABLE_PORTMAPPER", "true")
	t.Cleanup(func() { envknob.Setenv("TS_DISABLE_PORTMAPPER", "") })

	// A relay map of its own keeps the node from Tailscale's public relays.
	// It holds a local STUN server only; a netmap needs no relay.
	stunAddr, stopSTUN := stuntest.ServeWithPacketListener(t, nettype.Std{})
	t.Cleanup(stopSTUN)
	return &tailcfg.DERPMap{Regions: map[tailcfg.DERPRegionID]*tailcfg.DERPRegion{1: {
		RegionID:   1,
		RegionCode: "test",
		Nodes: []*tailcfg.DERPNode{{
			Name: "t1", RegionID: 1, HostName: "127.0.0.1", IPv4: "127.0.0.1", IPv6: "none",
			STUNPort: stunAddr.Port, STUNOnly: true, STUNTestIP: "127.0.0.1",
		}},
	}}}
}

// runNode starts a profile's engine against the test login server, signs it
// in and returns its status once it runs.
func runNode(t *testing.T, control *testcontrol.Server) Status {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	engine := NewTSNetEngine(TSNetConfig{
		ProfileID:  "home",
		Dir:        t.TempDir(),
		ControlURL: control.HTTPTestServer.URL,
		Logf:       logger.Discard,
		UserLogf:   logger.Discard,
	})
	if err := engine.Start(ctx); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = engine.Close() })

	loginStarted := false
	for {
		status, err := engine.Status(ctx)
		if err != nil {
			t.Fatal(err)
		}
		if status.BackendState == "Running" && status.MagicDNSSuffix != "" {
			return status
		}
		if status.BackendState == "NeedsLogin" && !loginStarted {
			if err := engine.StartLogin(ctx); err != nil {
				t.Fatal(err)
			}
			loginStarted = true
		}
		select {
		case <-ctx.Done():
			t.Fatalf("node did not come up; last state %q", status.BackendState)
		case <-time.After(50 * time.Millisecond):
		}
	}
}

// TestTSNetEngineReportsTheHostNameItIsGiven checks the seam the daemon's
// fixed device name goes through: the name a profile's engine reports to its
// login server is the one Tailscale's host info is told, not the program's
// name and not the kernel's host name.
func TestTSNetEngineReportsTheHostNameItIsGiven(t *testing.T) {
	if testing.Short() {
		t.Skip("starts a node against a local test login server")
	}
	derpMap := localRelayMap(t)
	system := hostinfo.New().Hostname
	for _, test := range []struct {
		name  string
		given string
		want  string
	}{
		{name: "the system's host name by default", want: system},
		{name: "a name it is given", given: "Work-Laptop.example.com", want: "Work-Laptop"},
	} {
		t.Run(test.name, func(t *testing.T) {
			if test.given != "" {
				hostinfo.SetHostnameFn(func() (string, error) { return test.given, nil })
				t.Cleanup(func() { hostinfo.SetHostnameFn(nil) })
			}
			control := &testcontrol.Server{DERPMap: derpMap, DNSConfig: &tailcfg.DNSConfig{Proxied: true}, MagicDNSDomain: "example.ts.net"}
			control.HTTPTestServer = httptest.NewUnstartedServer(control)
			control.HTTPTestServer.Start()
			t.Cleanup(control.HTTPTestServer.Close)

			runNode(t, control)
			nodes := control.AllNodes()
			if len(nodes) != 1 {
				t.Fatalf("the login server knows %d nodes, want one", len(nodes))
			}
			if got := nodes[0].Hostinfo.Hostname(); got != test.want {
				t.Fatalf("the node reports host name %q, want %q", got, test.want)
			}
		})
	}
}
