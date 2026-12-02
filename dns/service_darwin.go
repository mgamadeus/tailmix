//go:build darwin

package dns

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"maps"
	"os"
	"slices"
	"strings"
	"sync"

	tailscaledns "tailscale.com/net/dns"
	"tailscale.com/types/logger"
	"tailscale.com/util/dnsname"
)

const platformGOOS = "darwin"

const (
	defaultResolverDir        = "/etc/resolver"
	tailmixSearchResolverFile = "search.tailmix"
	tailmixResolverFileHeader = "# This file is managed by tailmix.\n"

	// tailscaleResolverFileHeader starts every per-zone file the wrapped
	// configurator writes. It overwrites any file named after a zone, and
	// later removes the files that start with this header.
	tailscaleResolverFileHeader = "# Added by tailscaled\n"

	zoneSkippedInvalidName  = "its name cannot be a file name"
	zoneSkippedExistingFile = "a file tailmix did not write already exists for it"
)

// splitDNSConfigurator makes Manager compile MagicDNS as native split DNS.
// The stock Darwin Manager blends the machine's base resolvers into quad-100
// because some Apple DNS APIs cannot express selective local records. tailmix only
// serves complete tailnet suffixes, so /etc/resolver is the better fit here.
type splitDNSConfigurator struct {
	tailscaledns.OSConfigurator
	resolverDir string
	logf        logger.Logf

	mu      sync.Mutex
	skipped map[dnsname.FQDN]string // zone kept out of the OS configuration, and why
}

func (c *splitDNSConfigurator) SetDNS(cfg tailscaledns.OSConfig) error {
	global := len(cfg.Nameservers) > 0 && len(cfg.MatchDomains) == 0
	osCfg := cfg
	var skipped map[dnsname.FQDN]string
	if global {
		// The synthetic global resolver's SearchDomains do not reliably
		// expand single-label names. Keep using the /etc/resolver search
		// mechanism that macOS uses for tailmix's split-DNS configuration.
		osCfg.SearchDomains = nil
	} else if len(cfg.MatchDomains) > 0 {
		osCfg.MatchDomains, skipped = c.installableMatchDomains(cfg.MatchDomains)
		if len(osCfg.MatchDomains) == 0 {
			// Nameservers without match domains would be installed as
			// the resolver for every name.
			osCfg.Nameservers = nil
		}
	}
	c.setSkipped(skipped)
	if err := c.OSConfigurator.SetDNS(osCfg); err != nil {
		return err
	}
	if global && len(cfg.SearchDomains) > 0 {
		return c.writeSearchDomains(cfg.SearchDomains)
	}
	return c.removeSearchDomains()
}

func (*splitDNSConfigurator) GetBaseConfig() (tailscaledns.OSConfig, error) {
	return tailscaledns.OSConfig{}, tailscaledns.ErrGetBaseConfigNotSupported
}

func (c *splitDNSConfigurator) Close() error {
	return errors.Join(c.OSConfigurator.Close(), c.removeSearchDomains())
}

// installableMatchDomains returns the zones the wrapped configurator can
// write a file for. It leaves out a zone whose name is not a file name,
// which would fail the whole configuration half-applied, and a zone that
// already has a file from someone else, which would be overwritten now and
// removed later.
func (c *splitDNSConfigurator) installableMatchDomains(domains []dnsname.FQDN) ([]dnsname.FQDN, map[dnsname.FQDN]string) {
	root, err := os.OpenRoot(c.resolverDirectory())
	if err != nil {
		// No directory, no existing files. Any other failure is left for
		// the wrapped configurator to report.
		root = nil
	} else {
		defer root.Close()
	}
	install := make([]dnsname.FQDN, 0, len(domains))
	var skipped map[dnsname.FQDN]string
	for _, domain := range domains {
		name := domain.WithoutTrailingDot()
		reason := ""
		switch {
		case name == "" || strings.ContainsAny(name, `/\:`):
			reason = zoneSkippedInvalidName
		case root != nil && hasForeignResolverFile(root, name):
			reason = zoneSkippedExistingFile
		}
		if reason == "" {
			install = append(install, domain)
			continue
		}
		if skipped == nil {
			skipped = map[dnsname.FQDN]string{}
		}
		skipped[domain] = reason
	}
	return install, skipped
}

// hasForeignResolverFile reports whether name exists in the resolver
// directory and is not a file the wrapped configurator wrote.
func hasForeignResolverFile(root *os.Root, name string) bool {
	file, err := root.Open(name)
	if errors.Is(err, fs.ErrNotExist) {
		return false
	}
	if err != nil {
		return true
	}
	defer file.Close()
	header := make([]byte, len(tailscaleResolverFileHeader))
	_, err = io.ReadFull(file, header)
	return err != nil || string(header) != tailscaleResolverFileHeader
}

func (c *splitDNSConfigurator) setSkipped(skipped map[dnsname.FQDN]string) {
	c.mu.Lock()
	changed := !maps.Equal(c.skipped, skipped)
	c.skipped = skipped
	c.mu.Unlock()
	if !changed || c.logf == nil {
		return
	}
	// Names stay out of the log; Warnings carries them.
	byReason := map[string]int{}
	for _, reason := range skipped {
		byReason[reason]++
	}
	if len(byReason) == 0 {
		c.logf("every DNS zone is installed in %s again", c.resolverDirectory())
		return
	}
	for _, reason := range slices.Sorted(maps.Keys(byReason)) {
		c.logf("%d DNS zone(s) not installed in %s: %s", byReason[reason], c.resolverDirectory(), reason)
	}
}

// Warnings implements WarningReporter. It names the zones that macOS does
// not ask tailmix for although a profile routes them.
func (c *splitDNSConfigurator) Warnings() []string {
	c.mu.Lock()
	defer c.mu.Unlock()
	warnings := make([]string, 0, len(c.skipped))
	for _, domain := range slices.Sorted(maps.Keys(c.skipped)) {
		warnings = append(warnings, fmt.Sprintf("DNS zone %q is not installed in %s: %s.",
			domain.WithoutTrailingDot(), c.resolverDirectory(), c.skipped[domain]))
	}
	return warnings
}

func (c *splitDNSConfigurator) writeSearchDomains(domains []dnsname.FQDN) error {
	dir := c.resolverDirectory()
	if err := os.MkdirAll(dir, 0755); err != nil {
		return err
	}
	root, err := os.OpenRoot(dir)
	if err != nil {
		return err
	}
	defer root.Close()

	var content strings.Builder
	content.WriteString(tailmixResolverFileHeader)
	content.WriteString("search")
	for _, domain := range domains {
		content.WriteByte(' ')
		content.WriteString(string(domain.WithoutTrailingDot()))
	}
	content.WriteByte('\n')
	return root.WriteFile(tailmixSearchResolverFile, []byte(content.String()), 0644)
}

func (c *splitDNSConfigurator) removeSearchDomains() error {
	root, err := os.OpenRoot(c.resolverDirectory())
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	defer root.Close()
	if err := root.Remove(tailmixSearchResolverFile); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	return nil
}

func (c *splitDNSConfigurator) resolverDirectory() string {
	if c.resolverDir != "" {
		return c.resolverDir
	}
	return defaultResolverDir
}

func platformOSConfigurator(configurator tailscaledns.OSConfigurator, logf logger.Logf) tailscaledns.OSConfigurator {
	return &splitDNSConfigurator{
		OSConfigurator: configurator,
		resolverDir:    defaultResolverDir,
		logf:           logf,
	}
}
