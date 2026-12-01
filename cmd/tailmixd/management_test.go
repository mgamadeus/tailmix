package main

import (
	"context"
	"errors"
	"net/netip"
	"testing"

	"github.com/maisem/tailmix/controlapi"
)

func TestCheckedLoginServer(t *testing.T) {
	for _, tc := range []struct {
		in, want string
		ok       bool
	}{
		{"", "", true},
		{"  https://headscale.example.com  ", "https://headscale.example.com", true},
		{"http://[fd00::1]:8080", "http://[fd00::1]:8080", true},
		{"headscale.example.com", "", false},
		{"ftp://headscale.example.com", "", false},
		{"https://user:secret@headscale.example.com", "", false},
		{"https://headscale.example.com/?x=1", "", false},
		{"https://", "", false},
	} {
		got, err := checkedLoginServer(tc.in)
		if (err == nil) != tc.ok || got != tc.want {
			t.Errorf("checkedLoginServer(%q) = %q, %v; want %q, ok=%v", tc.in, got, err, tc.want, tc.ok)
		}
	}
}

func otherClient() ([]interfaceAddrs, error) {
	return []interfaceAddrs{
		{Name: "en0", Addrs: []netip.Prefix{netip.MustParsePrefix("192.168.1.20/24")}},
		{Name: "utun8", Addrs: []netip.Prefix{netip.MustParsePrefix("100.64.0.9/32")}},
	}, nil
}

func TestSetDaemonUpRefusedBesideAnotherClient(t *testing.T) {
	st := lifecycleTestState()
	st.Down = true
	s := newLifecycleTestSupervisor(t, st)
	s.cfg.Interfaces = otherClient

	_, err := s.SetDaemonUp(context.Background(), true)
	var apiErr *controlapi.Error
	if !errors.As(err, &apiErr) || apiErr.Code != "other_client_connected" {
		t.Fatalf("SetDaemonUp(true) beside another client: err = %v, want other_client_connected", err)
	}
	if !s.st.Down {
		t.Fatal("tailmix turned on beside another client")
	}
	status, err := s.Status(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if len(status.OtherClients) != 1 || status.OtherClients[0] != "utun8" {
		t.Fatalf("OtherClients = %v, want [utun8]", status.OtherClients)
	}

	// Turning off is never refused.
	if _, err := s.SetDaemonUp(context.Background(), false); err != nil {
		t.Fatalf("SetDaemonUp(false): %v", err)
	}
}

func TestConflictGuardTurnsTailmixOff(t *testing.T) {
	s := newLifecycleTestSupervisor(t, lifecycleTestState())
	ctx := context.Background()
	if s.yieldToOtherClient(ctx) {
		t.Fatal("yielded without another client")
	}
	s.cfg.Interfaces = otherClient
	if !s.yieldToOtherClient(ctx) || !s.st.Down {
		t.Fatalf("did not yield to another client: down = %v", s.st.Down)
	}
	status, err := s.Status(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if status.State != "down" || status.OffReason != "other_client" {
		t.Fatalf("status = %q, offReason = %q", status.State, status.OffReason)
	}
	persisted, err := s.store.Load()
	if err != nil || !persisted.Down {
		t.Fatalf("off state not persisted: %+v, %v", persisted.Down, err)
	}

	// Turned on with force it runs beside the other client and is left alone.
	if _, err := s.SetDaemonUp(controlapi.WithForce(ctx), true); err != nil {
		t.Fatalf("forced up: %v", err)
	}
	if s.yieldToOtherClient(ctx) || s.st.Down {
		t.Fatal("yielded although it was turned on with force")
	}
	status, _ = s.Status(ctx)
	if status.OffReason != "" {
		t.Fatalf("offReason after turning on = %q", status.OffReason)
	}
}

func TestAddProfileKeepsLoginServerAndRoutes(t *testing.T) {
	st := lifecycleTestState()
	s := newLifecycleTestSupervisor(t, st)
	ctx := context.Background()

	if _, err := s.AddProfile(ctx, controlapi.AddProfileRequest{Name: "lab", LoginServer: "not a url"}); err == nil {
		t.Fatal("AddProfile accepted an invalid login server")
	}
	// The node stores its login server at its first start, so a profile that
	// is added switched off cannot carry one.
	if _, err := s.AddProfile(ctx, controlapi.AddProfileRequest{Name: "lab", LoginServer: "https://headscale.example.com", Disabled: true}); err == nil {
		t.Fatal("AddProfile accepted a login server for a profile that does not start")
	}
	added, err := s.AddProfile(ctx, controlapi.AddProfileRequest{
		Name: "lab", Disabled: true, AcceptAllRoutes: true, AcceptAllDNSRoutes: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	if !added.AcceptAllRoutes || !added.AcceptAllDNSRoutes {
		t.Fatalf("added profile = %+v, want both accept-all values on", added)
	}
	if len(s.firstLoginServer) != 0 {
		t.Fatalf("firstLoginServer = %v, want empty", s.firstLoginServer)
	}

	// The operator adds profiles but does not choose where their state lives.
	operator := context.WithValue(ctx, peerUIDContextKey{}, "501")
	_, err = s.AddProfile(operator, controlapi.AddProfileRequest{Name: "other", StateDir: "/tmp/elsewhere", Disabled: true})
	var apiErr *controlapi.Error
	if !errors.As(err, &apiErr) || apiErr.Code != "permission_denied" {
		t.Fatalf("operator with a state directory: err = %v, want permission_denied", err)
	}
	if _, err := s.AddProfile(operator, controlapi.AddProfileRequest{Name: "other", Disabled: true}); err != nil {
		t.Fatalf("operator without a state directory: %v", err)
	}
}

func TestSignInNeedsARunningTailscaleProfile(t *testing.T) {
	s := newLifecycleTestSupervisor(t, lifecycleTestState())
	_, err := s.StartProfileLogin(context.Background(), "home")
	var apiErr *controlapi.Error
	if !errors.As(err, &apiErr) || apiErr.Code != "profile_unavailable" {
		t.Fatalf("StartProfileLogin on a switched-off profile: err = %v, want profile_unavailable", err)
	}
	if _, err := s.LogoutProfile(context.Background(), "nobody"); err == nil {
		t.Fatal("LogoutProfile accepted an unknown profile")
	}
}
