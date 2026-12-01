package main

import (
	"os"
	"regexp"
	"strconv"
	"testing"

	"tailscale.com/tailcfg"
)

// The menu bar app asks a login server for its key before it creates a
// connection, and sends a capability version with the question. Servers
// refuse versions they no longer support, so the app must send the one this
// daemon's engine speaks.
func TestMenuAppAsksWithTheEnginesCapabilityVersion(t *testing.T) {
	const file = "../../macos/TailmixMenu/Sources/TailmixKit/ConnectionSetup.swift"
	src, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	m := regexp.MustCompile(`static let capabilityVersion = (\d+)`).FindSubmatch(src)
	if m == nil {
		t.Fatalf("capabilityVersion not found in %s", file)
	}
	got, _ := strconv.Atoi(string(m[1]))
	if want := int(tailcfg.CurrentCapabilityVersion); got != want {
		t.Fatalf("%s sends capability version %d, the engine speaks %d", file, got, want)
	}
}
