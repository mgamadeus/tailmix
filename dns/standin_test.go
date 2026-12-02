package dns

import (
	"context"
	"net/netip"
	"testing"

	"golang.org/x/net/dns/dnsmessage"
	"tailscale.com/control/controlknobs"
	"tailscale.com/health"
	tailscaledns "tailscale.com/net/dns"
	"tailscale.com/net/netmon"
	"tailscale.com/net/tsdial"
	"tailscale.com/types/logger"
	"tailscale.com/util/eventbus"
)

// standInOSConfigurator stands in for an operating system's DNS backend. It
// records what the manager applies and answers the base-config read as told.
type standInOSConfigurator struct {
	splitDNS bool
	base     tailscaledns.OSConfig
	baseErr  error

	sets   int
	config tailscaledns.OSConfig
}

func (c *standInOSConfigurator) SetDNS(cfg tailscaledns.OSConfig) error {
	c.sets++
	c.config = cfg
	return nil
}

func (c *standInOSConfigurator) SupportsSplitDNS() bool { return c.splitDNS }

func (c *standInOSConfigurator) GetBaseConfig() (tailscaledns.OSConfig, error) {
	return c.base, c.baseErr
}

func (*standInOSConfigurator) Close() error { return nil }

// newStandInManager returns Tailscale's DNS manager on top of configurator,
// built the way StartService builds it.
func newStandInManager(t *testing.T, configurator tailscaledns.OSConfigurator, goos string) *tailscaledns.Manager {
	t.Helper()
	bus := eventbus.NewWithOptions(eventbus.BusOptions{Logf: logger.Discard})
	netMon := netmon.NewStatic()
	dialer := tsdial.NewDialer(netMon)
	dialer.Logf = logger.Discard
	dialer.SetBus(bus)
	knobs := new(controlknobs.Knobs)
	knobs.ForceRegisterMagicDNSIPv4Only.Store(true)
	manager := tailscaledns.NewManager(logger.Discard, configurator, health.NewTracker(bus), dialer, nil, knobs, goos, bus)
	if manager == nil {
		t.Fatal("this build does not include Tailscale DNS support")
	}
	t.Cleanup(func() {
		_ = manager.Down()
		_ = dialer.Close()
		_ = netMon.Close()
		bus.Close()
	})
	return manager
}

// queryManager asks manager one question the way the packet service does.
func queryManager(t *testing.T, manager *tailscaledns.Manager, name string, qtype dnsmessage.Type) dnsmessage.Message {
	t.Helper()
	query, err := (&dnsmessage.Message{
		Header: dnsmessage.Header{ID: 1, RecursionDesired: true},
		Questions: []dnsmessage.Question{{
			Name: dnsmessage.MustNewName(name), Type: qtype, Class: dnsmessage.ClassINET,
		}},
	}).Pack()
	if err != nil {
		t.Fatal(err)
	}
	response, err := manager.Query(context.Background(), query, "udp", netip.MustParseAddrPort("127.0.0.1:12345"))
	if err != nil {
		t.Fatalf("query %s: %v", name, err)
	}
	var message dnsmessage.Message
	if err := message.Unpack(response); err != nil {
		t.Fatalf("unpack response for %s: %v", name, err)
	}
	return message
}
