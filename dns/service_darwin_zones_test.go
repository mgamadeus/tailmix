//go:build darwin

package dns

import (
	"fmt"
	"net/netip"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"unsafe"

	tailscaledns "tailscale.com/net/dns"
	"tailscale.com/types/dnstype"
	"tailscale.com/types/logger"
	"tailscale.com/util/dnsname"
)

const (
	foreignResolverFile = "nameserver 192.0.2.53\n"
	// A DNS label may hold a slash, so a login server can send this zone.
	unwritableZone = dnsname.FQDN("bad/zone.example.")
)

func writeResolverFile(t *testing.T, dir, name, content string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(dir, name), []byte(content), 0644); err != nil {
		t.Fatal(err)
	}
}

func requireResolverFile(t *testing.T, dir, name, want string) {
	t.Helper()
	got, err := os.ReadFile(filepath.Join(dir, name))
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != want {
		t.Fatalf("resolver file %s = %q, want %q", name, got, want)
	}
}

func TestSplitDNSConfiguratorLeavesOutZonesItCannotInstall(t *testing.T) {
	dir := t.TempDir()
	writeResolverFile(t, dir, "corp.example", foreignResolverFile)
	writeResolverFile(t, dir, "home.example", tailscaleResolverFileHeader+"nameserver 100.100.100.100\n")
	var logs []string
	capture := new(captureOSConfigurator)
	configurator := &splitDNSConfigurator{
		OSConfigurator: capture,
		resolverDir:    dir,
		logf:           func(format string, args ...any) { logs = append(logs, fmt.Sprintf(format, args...)) },
	}
	nameservers := []netip.Addr{ServiceIP()}
	set := func(zones ...dnsname.FQDN) {
		t.Helper()
		if err := configurator.SetDNS(tailscaledns.OSConfig{Nameservers: nameservers, MatchDomains: zones}); err != nil {
			t.Fatal(err)
		}
	}

	set(unwritableZone, "corp.example.", "home.example.", "work.example.")
	if want := []dnsname.FQDN{"home.example.", "work.example."}; !slices.Equal(capture.config.MatchDomains, want) {
		t.Fatalf("installed zones = %v, want %v", capture.config.MatchDomains, want)
	}
	if !slices.Equal(capture.config.Nameservers, nameservers) {
		t.Fatalf("nameservers = %v, want %v", capture.config.Nameservers, nameservers)
	}
	requireResolverFile(t, dir, "corp.example", foreignResolverFile)
	warnings := configurator.Warnings()
	if len(warnings) != 2 ||
		!strings.Contains(warnings[0], `"bad/zone.example"`) || !strings.Contains(warnings[0], zoneSkippedInvalidName) ||
		!strings.Contains(warnings[1], `"corp.example"`) || !strings.Contains(warnings[1], zoneSkippedExistingFile) {
		t.Fatalf("warnings = %q, want the unwritable zone and the zone with an existing file", warnings)
	}
	if len(logs) != 2 {
		t.Fatalf("logs = %q, want one line per reason", logs)
	}
	for _, line := range logs {
		if strings.Contains(line, "corp") || strings.Contains(line, "bad/zone") {
			t.Fatalf("log line names a zone: %q", line)
		}
	}

	// The same configuration again says nothing new.
	set(unwritableZone, "corp.example.", "home.example.", "work.example.")
	if len(logs) != 2 {
		t.Fatalf("logs after an unchanged configuration = %q, want no new line", logs)
	}

	// Once the other file is gone, its zone is installed.
	if err := os.Remove(filepath.Join(dir, "corp.example")); err != nil {
		t.Fatal(err)
	}
	set("corp.example.", "home.example.")
	if want := []dnsname.FQDN{"corp.example.", "home.example."}; !slices.Equal(capture.config.MatchDomains, want) {
		t.Fatalf("installed zones = %v, want %v", capture.config.MatchDomains, want)
	}
	if warnings := configurator.Warnings(); len(warnings) != 0 {
		t.Fatalf("warnings = %q, want none", warnings)
	}
	if len(logs) != 3 {
		t.Fatalf("logs = %q, want a line for the zones being installed again", logs)
	}

	// With every zone left out, the nameservers must not be passed down
	// alone: that is the configuration for every name.
	writeResolverFile(t, dir, "corp.example", foreignResolverFile)
	set("corp.example.")
	if len(capture.config.MatchDomains) != 0 || len(capture.config.Nameservers) != 0 {
		t.Fatalf("OS config with no installable zone = %+v, want neither zones nor nameservers", capture.config)
	}
	if warnings := configurator.Warnings(); len(warnings) != 1 {
		t.Fatalf("warnings = %q, want one", warnings)
	}

	// The configuration for every name writes no per-zone file.
	if err := configurator.SetDNS(tailscaledns.OSConfig{Nameservers: nameservers}); err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(capture.config.Nameservers, nameservers) || len(configurator.Warnings()) != 0 {
		t.Fatalf("global OS config = %+v with warnings %q, want it passed down unchanged", capture.config, configurator.Warnings())
	}
	requireResolverFile(t, dir, "corp.example", foreignResolverFile)
}

func TestManagerAppliesConfigWithZonesMacOSCannotInstall(t *testing.T) {
	dir := t.TempDir()
	writeResolverFile(t, dir, "corp.example", foreignResolverFile)
	dnsCfg, err := configForService(ServiceConfig{
		Domains: []Domain{{ProfileID: "home", Suffix: "home.example", AuthoritativeOnly: true}},
		Routes: []Route{
			{Suffix: "bad/zone.example", ProfileID: "home", Resolvers: []*dnstype.Resolver{{Addr: "127.0.0.1:5353"}}},
			{Suffix: "corp.example", ProfileID: "home", Resolvers: []*dnstype.Resolver{{Addr: "127.0.0.1:5354"}}},
			{Suffix: "home.example", ProfileID: "home"},
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	capture := new(captureOSConfigurator)
	configurator := &splitDNSConfigurator{OSConfigurator: capture, resolverDir: dir}
	manager := newStandInManager(t, configurator, "darwin")
	if err := manager.Set(dnsCfg); err != nil {
		t.Fatal(err)
	}
	if want := []dnsname.FQDN{"home.example."}; !slices.Equal(capture.config.MatchDomains, want) {
		t.Fatalf("installed zones = %v, want %v", capture.config.MatchDomains, want)
	}
	if len(configurator.Warnings()) != 2 {
		t.Fatalf("warnings = %q, want two", configurator.Warnings())
	}
}

// setTailscaleConfiguratorField redirects an unexported field of Tailscale's
// Darwin configurator. Its resolver directory and its scutil runner have no
// other seam, and a test must never reach the real ones.
func setTailscaleConfiguratorField(t *testing.T, configurator tailscaledns.OSConfigurator, name string, value any) {
	t.Helper()
	target := reflect.ValueOf(configurator)
	if target.Kind() != reflect.Pointer || target.Elem().Kind() != reflect.Struct {
		t.Fatalf("Tailscale's Darwin DNS configurator is a %T, want a struct pointer; update this test", configurator)
	}
	field := target.Elem().FieldByName(name)
	if !field.IsValid() || field.Type() != reflect.TypeOf(value) {
		t.Fatalf("Tailscale's Darwin DNS configurator has no field %s of type %T; update this test", name, value)
	}
	reflect.NewAt(field.Type(), unsafe.Pointer(field.UnsafeAddr())).Elem().Set(reflect.ValueOf(value))
	// Read it back through the configurator itself before anything runs.
	field = reflect.ValueOf(configurator).Elem().FieldByName(name)
	redirected := false
	switch want := reflect.ValueOf(value); field.Kind() {
	case reflect.String:
		redirected = field.String() == want.String()
	case reflect.Func:
		redirected = field.Pointer() == want.Pointer()
	}
	if !redirected {
		t.Fatalf("field %s of Tailscale's Darwin DNS configurator was not redirected", name)
	}
}

// newRedirectedDarwinConfigurator returns Tailscale's real Darwin
// configurator writing into dir and handing its scutil scripts to scutil.
func newRedirectedDarwinConfigurator(t *testing.T, dir string, scutil func(script string) (string, error)) tailscaledns.OSConfigurator {
	t.Helper()
	configurator, err := tailscaledns.NewOSConfigurator(logger.Discard, nil, nil, nil, nil, "utun-test")
	if err != nil {
		t.Fatal(err)
	}
	// All three before any call: a field left alone points at the system.
	setTailscaleConfiguratorField(t, configurator, "resolverDir", dir)
	setTailscaleConfiguratorField(t, configurator, "resolvConfPath", filepath.Join(dir, "resolv.conf"))
	setTailscaleConfiguratorField(t, configurator, "runScutil", scutil)
	return configurator
}

func TestSplitDNSConfiguratorKeepsExistingResolverFilesFromTailscale(t *testing.T) {
	const resolverLine = "nameserver 100.127.0.53\n"
	nameservers := []netip.Addr{netip.MustParseAddr("100.127.0.53")}
	var scripts []string
	scutil := func(script string) (string, error) {
		scripts = append(scripts, script)
		return "", nil
	}
	exists := func(dir, name string) bool {
		_, err := os.Stat(filepath.Join(dir, name))
		return err == nil
	}

	t.Run("wrapped", func(t *testing.T) {
		dir := t.TempDir()
		writeResolverFile(t, dir, "corp.example", foreignResolverFile)
		scripts = nil
		configurator := &splitDNSConfigurator{
			OSConfigurator: newRedirectedDarwinConfigurator(t, dir, scutil),
			resolverDir:    dir,
		}
		set := func(zones ...dnsname.FQDN) {
			t.Helper()
			if err := configurator.SetDNS(tailscaledns.OSConfig{Nameservers: nameservers, MatchDomains: zones}); err != nil {
				t.Fatal(err)
			}
		}

		set(unwritableZone, "corp.example.", "home.example.")
		requireResolverFile(t, dir, "home.example", tailscaleResolverFileHeader+resolverLine)
		requireResolverFile(t, dir, "corp.example", foreignResolverFile)
		if entries, err := os.ReadDir(dir); err != nil || len(entries) != 2 {
			t.Fatalf("resolver directory = %v, %v; want only the two zone files", entries, err)
		}

		// A zone that leaves takes its file with it; the other file stays.
		set("corp.example.", "work.example.")
		if exists(dir, "home.example") {
			t.Fatal("file of a withdrawn zone remains")
		}
		requireResolverFile(t, dir, "work.example", tailscaleResolverFileHeader+resolverLine)
		requireResolverFile(t, dir, "corp.example", foreignResolverFile)

		// No installable zone left: no file, and no resolver for every name.
		set("corp.example.")
		if exists(dir, "work.example") {
			t.Fatal("file of a withdrawn zone remains")
		}
		requireResolverFile(t, dir, "corp.example", foreignResolverFile)
		for _, script := range scripts {
			if strings.Contains(script, "ServerAddresses") {
				t.Fatalf("a resolver for every name was installed:\n%s", script)
			}
		}

		set("corp.example.", "work.example.")
		if err := configurator.Close(); err != nil {
			t.Fatal(err)
		}
		if exists(dir, "work.example") {
			t.Fatal("file remains after close")
		}
		requireResolverFile(t, dir, "corp.example", foreignResolverFile)
	})

	// What the wrapper guards against: the reason it exists. When Tailscale's
	// configurator stops doing either, the wrapper's filter can go.
	t.Run("unwrapped", func(t *testing.T) {
		dir := t.TempDir()
		writeResolverFile(t, dir, "corp.example", foreignResolverFile)
		configurator := newRedirectedDarwinConfigurator(t, dir, scutil)
		if err := configurator.SetDNS(tailscaledns.OSConfig{
			Nameservers: nameservers, MatchDomains: []dnsname.FQDN{"corp.example."},
		}); err != nil {
			t.Fatal(err)
		}
		requireResolverFile(t, dir, "corp.example", tailscaleResolverFileHeader+resolverLine)
		if err := configurator.SetDNS(tailscaledns.OSConfig{Nameservers: nameservers, MatchDomains: []dnsname.FQDN{"home.example."}}); err != nil {
			t.Fatal(err)
		}
		if exists(dir, "corp.example") {
			t.Fatal("Tailscale's configurator kept a file it had overwritten")
		}
		if err := configurator.SetDNS(tailscaledns.OSConfig{
			Nameservers: nameservers, MatchDomains: []dnsname.FQDN{unwritableZone, "work.example."},
		}); err == nil {
			t.Fatal("Tailscale's configurator accepted a zone that is not a file name")
		}
	})
}
