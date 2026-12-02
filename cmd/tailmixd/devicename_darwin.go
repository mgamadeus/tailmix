//go:build darwin

package main

import (
	"context"
	"os/exec"
	"time"
)

// installDeviceName gives the daemon's profiles a device name that does not
// change with the network. On macOS the kernel's host name, which Tailscale
// reports by default, follows the network unless an administrator fixed it:
// the same Mac is "mac" behind one router and its own name behind another,
// and each start of the daemon renamed the device in its tailnets. It
// returns the setting the name came from, or "" when the system's host name
// stays in use. Every Mac has a local host name, so an empty answer means the
// settings were not readable yet (the daemon starts early at boot): it asks
// again before it gives up.
func installDeviceName() (source string) {
	name, source := fixedDeviceNameWithRetry(scutilHostName, 3, func() { time.Sleep(time.Second) })
	useDeviceName(name)
	return source
}

// scutilHostName reads one of the host-name settings of System
// Configuration. A setting that is not set makes scutil fail.
func scutilHostName(key string) string {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "/usr/sbin/scutil", "--get", key).Output()
	if err != nil {
		return ""
	}
	return string(out)
}
