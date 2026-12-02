package main

import (
	"context"
	"slices"
	"testing"

	tailmixdns "github.com/maisem/tailmix/dns"
)

type warningDNSService struct {
	tailmixdns.Service
	warnings []string
}

func (s *warningDNSService) Warnings() []string { return s.warnings }

func TestStatusCarriesDNSServiceWarnings(t *testing.T) {
	interfaces := func() ([]interfaceAddrs, error) { return nil, nil }
	s := &supervisor{ctx: context.Background(), lastErrors: map[string]string{}}
	s.cfg.Interfaces = interfaces
	s.dnsService = &warningDNSService{warnings: []string{"DNS zone \"corp.example\" is not installed."}}
	got, err := s.Status(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if want := []string{"DNS zone \"corp.example\" is not installed."}; !slices.Equal(got.Warnings, want) {
		t.Fatalf("warnings = %q, want %q", got.Warnings, want)
	}

	// A DNS service without warnings to report, or none at all, adds nothing.
	for _, service := range []tailmixdns.Service{nil, &lifecycleDNSService{}, &warningDNSService{}} {
		s := &supervisor{ctx: context.Background(), lastErrors: map[string]string{}}
		s.cfg.Interfaces = interfaces
		s.dnsService = service
		got, err := s.Status(context.Background())
		if err != nil {
			t.Fatal(err)
		}
		if got.Warnings != nil {
			t.Fatalf("warnings with DNS service %T = %q, want none", service, got.Warnings)
		}
	}
}
