package main

import (
	"strings"

	"tailscale.com/hostinfo"
)

// fixedDeviceName picks the name a host keeps in every network: the host
// name its administrator set, else its local host name. get returns the
// value of a host-name setting, or "" when it is not set. source names the
// setting that was used; both are empty when the host has neither.
func fixedDeviceName(get func(key string) string) (name, source string) {
	for _, key := range []string{"HostName", "LocalHostName"} {
		if value := strings.TrimSpace(get(key)); isHostName(value) {
			return value, key
		}
	}
	return "", ""
}

// fixedDeviceNameWithRetry asks up to attempts times, pausing between two
// attempts, until the host names a setting.
func fixedDeviceNameWithRetry(get func(key string) string, attempts int, pause func()) (name, source string) {
	for attempt := 1; attempt <= attempts; attempt++ {
		if name, source = fixedDeviceName(get); name != "" {
			return name, source
		}
		if attempt < attempts {
			pause()
		}
	}
	return "", ""
}

// isHostName reports whether value can stand as a host name: labels of
// letters, digits and hyphens, separated by dots.
func isHostName(value string) bool {
	if value == "" || len(value) > 253 {
		return false
	}
	for _, label := range strings.Split(value, ".") {
		if label == "" || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, r := range label {
			if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || r == '-') {
				return false
			}
		}
	}
	return true
}

// useDeviceName makes name the host name every profile's engine reports
// when the profile has no hostname of its own (tailmix ts set --hostname).
// An empty name gives the system's host name back.
func useDeviceName(name string) {
	if name == "" {
		hostinfo.SetHostnameFn(nil)
		return
	}
	hostinfo.SetHostnameFn(func() (string, error) { return name, nil })
}
