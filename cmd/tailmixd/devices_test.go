package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/netip"
	"slices"
	"strings"
	"testing"

	"github.com/maisem/tailmix/controlapi"
	tailmixprofile "github.com/maisem/tailmix/profile"
)

func devicesTestStatus() tailmixprofile.Status {
	addrs := func(values ...string) []netip.Addr {
		out := make([]netip.Addr, 0, len(values))
		for _, value := range values {
			out = append(out, netip.MustParseAddr(value))
		}
		return out
	}
	return tailmixprofile.Status{
		ProfileID: "p_work", BackendState: "Running", MagicDNSSuffix: "work.example",
		SelfNodeID: "self", SelfDNSName: "mac.work.example", SelfIPs: addrs("100.64.0.1", "fd7a:115c:a1e0::1"),
		Peers: []tailmixprofile.PeerStatus{
			{NodeID: "n3", DNSName: "printer.work.example", TailscaleIPs: addrs("100.64.0.30")},
			{NodeID: "n2", DNSName: "gateway.work.example", TailscaleIPs: addrs("fd7a:115c:a1e0::20", "100.64.0.20"),
				Online: true, ExitNodeOption: true},
			{NodeID: "n1", DNSName: "build.work.example", TailscaleIPs: addrs("100.64.0.10"), Online: true},
		},
	}
}

// devicesTestSupervisor holds the status and the state of a reconcile that
// has seen it, as a running supervisor does.
func devicesTestSupervisor(t *testing.T, status tailmixprofile.Status) (*supervisor, tunPlan) {
	t.Helper()
	plan, err := buildTUNPlan(testPolicyState(), []tailmixprofile.Status{status})
	if err != nil {
		t.Fatal(err)
	}
	engine := &exitPreferenceEngine{status: status}
	return &supervisor{
		ctx: context.Background(), st: plan.State,
		runtimes: map[string]*managedProfile{
			"p_work": {runtime: runtimeProfile{State: plan.State.Profiles[0], Engine: engine}, status: status},
		},
		lastErrors: map[string]string{},
	}, plan
}

func TestProfileDevicesCarryTheAddressesOfTheDNSRecords(t *testing.T) {
	s, plan := devicesTestSupervisor(t, devicesTestStatus())
	got, err := s.ProfileDevices(context.Background(), "work")
	if err != nil {
		t.Fatal(err)
	}
	if got.ProfileID != "p_work" || got.ProfileName != "work" || len(got.Devices) != 3 {
		t.Fatalf("devices = %+v", got)
	}
	type facts struct {
		dnsName, name          string
		online, exitNodeOption bool
		addresses              int
	}
	want := []facts{
		{"build.work.example", "build", true, false, 1},
		{"gateway.work.example", "gateway", true, true, 2},
		{"printer.work.example", "printer", false, false, 1},
	}
	pool4 := netip.MustParsePrefix(plan.State.SyntheticPool)
	pool6 := netip.MustParsePrefix(plan.State.SyntheticPoolV6)
	for i, device := range got.Devices {
		if (facts{device.DNSName, device.Name, device.Online, device.ExitNodeOption, len(device.Addresses)}) != want[i] ||
			device.AddressState != "assigned" {
			t.Fatalf("device %d = %+v, want %+v", i, device, want[i])
		}
		// The addresses are the ones tailmix's DNS answers the name with.
		var records []netip.Addr
		for _, record := range plan.Records {
			if record.Name == device.DNSName {
				records = append(records, record.EffectiveIP)
			}
		}
		sorted := slices.Clone(device.Addresses)
		slices.SortFunc(sorted, netip.Addr.Compare)
		slices.SortFunc(records, netip.Addr.Compare)
		if !slices.Equal(sorted, records) {
			t.Fatalf("%s addresses = %v, DNS records = %v", device.Name, device.Addresses, records)
		}
		// IPv4 first, and from tailmix's own pools, not the tailnet's.
		if !device.Addresses[0].Is4() || !pool4.Contains(device.Addresses[0]) {
			t.Fatalf("%s first address = %v, want one in %v", device.Name, device.Addresses[0], pool4)
		}
		if len(device.Addresses) == 2 && !pool6.Contains(device.Addresses[1]) {
			t.Fatalf("%s second address = %v, want one in %v", device.Name, device.Addresses[1], pool6)
		}
	}
}

func TestProfileDevicesReportADeviceWithoutLeaseAsWaiting(t *testing.T) {
	s, _ := devicesTestSupervisor(t, devicesTestStatus())
	// Two devices appear after the reconcile: no lease exists for them yet.
	// One of them has no DNS name.
	late := s.runtimes["p_work"]
	late.status.Peers = append(late.status.Peers,
		tailmixprofile.PeerStatus{NodeID: "n4", DNSName: "camera.work.example",
			TailscaleIPs: []netip.Addr{netip.MustParseAddr("100.64.0.40")}, Online: true},
		tailmixprofile.PeerStatus{NodeID: "n5", TailscaleIPs: []netip.Addr{netip.MustParseAddr("100.64.0.50")}},
	)
	got, err := s.ProfileDevices(context.Background(), "work")
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, device := range got.Devices {
		names = append(names, device.Name)
	}
	if want := []string{"build", "camera", "gateway", "n5", "printer"}; !slices.Equal(names, want) {
		t.Fatalf("names = %v, want %v", names, want)
	}
	for _, index := range []int{1, 3} {
		device := got.Devices[index]
		if device.AddressState != "waiting" || len(device.Addresses) != 0 {
			t.Fatalf("device without lease = %+v", device)
		}
	}
	if camera := got.Devices[1]; !camera.Online || camera.DNSName != "camera.work.example" {
		t.Fatalf("camera = %+v", camera)
	}
	if unnamed := got.Devices[3]; unnamed.DNSName != "" || unnamed.NodeID != "n5" {
		t.Fatalf("device without a name = %+v", unnamed)
	}
	encoded, err := json.Marshal(got.Devices[1])
	if err != nil {
		t.Fatal(err)
	}
	if text := string(encoded); !strings.Contains(text, `"addressState":"waiting"`) || strings.Contains(text, "addresses") {
		t.Fatalf("encoded device without lease = %s", text)
	}
}

func TestProfileDevicesOfAProfileThatIsNotRunning(t *testing.T) {
	for _, test := range []struct {
		name   string
		change func(*supervisor)
	}{
		{"switched off", func(s *supervisor) { s.st.Profiles[0].Disabled = true }},
		{"removed", func(s *supervisor) { s.st.Profiles[0].Removed = true; s.st.Profiles[0].Disabled = true }},
		{"tailmix down", func(s *supervisor) { s.st.Down = true }},
		{"not started", func(s *supervisor) { delete(s.runtimes, "p_work") }},
	} {
		t.Run(test.name, func(t *testing.T) {
			s, _ := devicesTestSupervisor(t, devicesTestStatus())
			test.change(s)
			got, err := s.ProfileDevices(context.Background(), "work")
			if err != nil {
				t.Fatal(err)
			}
			encoded, err := json.Marshal(got)
			if err != nil {
				t.Fatal(err)
			}
			if got.ProfileName != "work" || !strings.Contains(string(encoded), `"devices":[]`) {
				t.Fatalf("devices = %s", encoded)
			}
		})
	}

	s, _ := devicesTestSupervisor(t, devicesTestStatus())
	_, err := s.ProfileDevices(context.Background(), "home")
	var apiErr *controlapi.Error
	if !errors.As(err, &apiErr) || apiErr.Code != "profile_not_found" {
		t.Fatalf("unknown profile error = %v", err)
	}
}
