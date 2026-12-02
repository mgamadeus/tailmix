package main

import (
	"context"
	"net/netip"
	"sort"
	"strings"

	"github.com/maisem/tailmix/controlapi"
	"github.com/maisem/tailmix/effectiveip"
	tailmixprofile "github.com/maisem/tailmix/profile"
	"github.com/maisem/tailmix/state"
)

var _ controlapi.DevicesBackend = (*supervisor)(nil)

// ProfileDevices lists the other devices in a profile's tailnet. It reads
// what the supervisor already holds: the profile status it last read and the
// effective leases of the last reconcile, the two things the DNS records and
// the packet map are built from. A profile that is not running has none.
func (s *supervisor) ProfileDevices(_ context.Context, name string) (controlapi.ProfileDevices, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	configured, err := s.configuredByNameLocked(name)
	if err != nil {
		return controlapi.ProfileDevices{}, err
	}
	result := controlapi.ProfileDevices{
		ProfileID:   configured.ID,
		ProfileName: profileName(*configured),
		Devices:     []controlapi.Device{},
	}
	managed := s.runtimes[configured.ID]
	if s.st.Down || configured.Disabled || configured.Removed || managed == nil {
		return result, nil
	}
	result.Devices = profileDevices(managed.status, s.st.Leases)
	return result, nil
}

// profileDevices turns a profile's peers into devices, each with the
// effective addresses leased to it. A peer seen since the last reconcile has
// no lease yet: it is reported as waiting rather than with an address that
// nothing routes.
func profileDevices(status tailmixprofile.Status, leases []state.EffectiveLease) []controlapi.Device {
	effective := make(map[effectiveip.NodeKey]netip.Addr, len(leases))
	for _, lease := range leasesFromState(leases) {
		effective[lease.NodeKey] = lease.EffectiveIP
	}
	devices := make([]controlapi.Device, 0, len(status.Peers))
	for _, peer := range status.Peers {
		dnsName := strings.TrimSuffix(peer.DNSName, ".")
		device := controlapi.Device{
			NodeID:         peer.NodeID,
			DNSName:        dnsName,
			Name:           peer.NodeID,
			AddressState:   "waiting",
			Online:         peer.Online,
			ExitNodeOption: peer.ExitNodeOption,
		}
		if label, _, _ := strings.Cut(dnsName, "."); label != "" {
			device.Name = label
		}
		for _, canonical := range peer.TailscaleIPs {
			key := effectiveip.NodeKey{ProfileID: status.ProfileID, NodeID: peer.NodeID, CanonicalIP: canonical}
			if address, ok := effective[key]; ok {
				device.Addresses = append(device.Addresses, address)
			}
		}
		if len(device.Addresses) > 0 {
			device.AddressState = "assigned"
			sort.Slice(device.Addresses, func(i, j int) bool {
				a, b := device.Addresses[i], device.Addresses[j]
				if a.Is4() != b.Is4() {
					return a.Is4()
				}
				return a.Compare(b) < 0
			})
		}
		devices = append(devices, device)
	}
	sort.Slice(devices, func(i, j int) bool {
		a, b := devices[i], devices[j]
		if a.Name != b.Name {
			return a.Name < b.Name
		}
		if a.DNSName != b.DNSName {
			return a.DNSName < b.DNSName
		}
		return a.NodeID < b.NodeID
	})
	return devices
}
