//go:build darwin

package main

import (
	"strings"
	"testing"

	"tailscale.com/hostinfo"
)

// On a real Mac the daemon's device name is the one System Configuration
// holds, whatever the kernel's host name is in the network of the moment.
// The test only reads.
func TestInstallDeviceNameReadsThisHost(t *testing.T) {
	t.Cleanup(func() { useDeviceName("") })
	want, wantSource := fixedDeviceName(scutilHostName)
	if want == "" {
		t.Skip("this host has neither a set host name nor a local host name")
	}

	source := installDeviceName()
	if source != wantSource {
		t.Fatalf("installDeviceName took the name from %q, want %q", source, wantSource)
	}
	first, _, _ := strings.Cut(want, ".")
	if got := hostinfo.New().Hostname; got != first {
		t.Fatalf("host info reports a name of %d characters, want the %d characters of the host's %s", len(got), len(first), wantSource)
	}
}
