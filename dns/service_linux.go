//go:build linux

package dns

import (
	tailscaledns "tailscale.com/net/dns"
	"tailscale.com/types/logger"
)

const platformGOOS = "linux"

func platformOSConfigurator(configurator tailscaledns.OSConfigurator, _ logger.Logf) tailscaledns.OSConfigurator {
	return configurator
}
