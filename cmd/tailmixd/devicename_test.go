package main

import (
	"testing"

	"tailscale.com/hostinfo"
)

func TestFixedDeviceNamePrefersTheSetHostNameThenTheLocalOne(t *testing.T) {
	tests := []struct {
		name          string
		settings      map[string]string
		want, wantSrc string
	}{
		{name: "neither set", settings: map[string]string{}},
		{name: "local host name only", settings: map[string]string{"LocalHostName": "Work-Laptop\n"}, want: "Work-Laptop", wantSrc: "LocalHostName"},
		{name: "host name set by an administrator wins", settings: map[string]string{"HostName": "laptop.example.com", "LocalHostName": "Work-Laptop"}, want: "laptop.example.com", wantSrc: "HostName"},
		{name: "an unusable host name is skipped", settings: map[string]string{"HostName": "HostName: not set", "LocalHostName": "Work-Laptop"}, want: "Work-Laptop", wantSrc: "LocalHostName"},
		{name: "nothing usable", settings: map[string]string{"HostName": " ", "LocalHostName": "-bad-"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, source := fixedDeviceName(func(key string) string { return test.settings[key] })
			if got != test.want || source != test.wantSrc {
				t.Fatalf("fixedDeviceName = %q from %q, want %q from %q", got, source, test.want, test.wantSrc)
			}
		})
	}
}

func TestFixedDeviceNameWithRetryAsksAgainUntilTheHostAnswers(t *testing.T) {
	for _, test := range []struct {
		name        string
		answersFrom int // the attempt from which the setting is readable; 0: never
		want        string
		wantAsked   int
		wantPauses  int
	}{
		{name: "readable at once", answersFrom: 1, want: "Work-Laptop", wantAsked: 1},
		{name: "readable at the third attempt", answersFrom: 3, want: "Work-Laptop", wantAsked: 3, wantPauses: 2},
		{name: "never readable", wantAsked: 3, wantPauses: 2},
	} {
		t.Run(test.name, func(t *testing.T) {
			asked, pauses := 0, 0
			get := func(key string) string {
				if key != "LocalHostName" {
					return ""
				}
				asked++
				if test.answersFrom != 0 && asked >= test.answersFrom {
					return "Work-Laptop"
				}
				return ""
			}
			got, _ := fixedDeviceNameWithRetry(get, 3, func() { pauses++ })
			if got != test.want || asked != test.wantAsked || pauses != test.wantPauses {
				t.Fatalf("got %q after %d attempts and %d pauses, want %q after %d and %d", got, asked, pauses, test.want, test.wantAsked, test.wantPauses)
			}
		})
	}
}

func TestIsHostName(t *testing.T) {
	for value, want := range map[string]bool{
		"mac": true, "Work-Laptop": true, "laptop.example.com": true, "a1": true,
		"": false, "two words": false, "-lead": false, "trail-": false, "dot..dot": false, "under_score": false, "name\n": false,
	} {
		if got := isHostName(value); got != want {
			t.Errorf("isHostName(%q) = %v, want %v", value, got, want)
		}
	}
}

// A profile's engine takes its device name from Tailscale's host info. The
// fixed name must reach it, and taking it back must restore the system's.
func TestUseDeviceNameReachesHostInfo(t *testing.T) {
	t.Cleanup(func() { useDeviceName("") })
	system := hostinfo.New().Hostname

	useDeviceName("Work-Laptop.example.com")
	if got := hostinfo.New().Hostname; got != "Work-Laptop" {
		t.Fatalf("host info reports %q, want the first label of the fixed name", got)
	}
	useDeviceName("")
	if got := hostinfo.New().Hostname; got != system {
		t.Fatalf("host info reports %q after the fixed name was taken back, want the system's %q", got, system)
	}
}
