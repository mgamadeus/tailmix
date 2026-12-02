//go:build !darwin

package main

// installDeviceName does nothing where the system's host name does not
// follow the network: the profiles report it as tailscaled does.
func installDeviceName() (source string) { return "" }
