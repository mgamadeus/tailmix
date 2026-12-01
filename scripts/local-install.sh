#!/bin/sh
# Install the build made by scripts/local-build.sh on this Mac. Run from a normal user's account:
#   sudo scripts/local-install.sh
# What it does: installs tailmix and tailmixd with scripts/install.sh (root-owned copies under
# /Library/Application Support/tailmix, the launchd job io.github.maisem.tailmixd), starts the daemon in the
# "down" state on a first install (no route, no DNS change until "tailmix up"), and names the user who ran sudo
# as operator, so the menu bar app may switch profiles without a password.
# Automatic updates are off in the launchd job of this fork: they would replace this build with upstream's.
set -eu
[ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }
[ "$(uname -s)" = Darwin ] || { echo "macOS only" >&2; exit 1; }
cd "$(dirname "$0")/.."
case $(uname -m) in arm64) arch=arm64 ;; x86_64) arch=amd64 ;; *) echo "unsupported architecture" >&2; exit 1 ;; esac
archive="dist/local/tailmix_darwin_$arch.tar.gz"
[ -f "$archive" ] && [ -f dist/local/VERSION ] || { echo "run scripts/local-build.sh first" >&2; exit 1; }
version=$(cat dist/local/VERSION)

state_dir='/Library/Application Support/tailmix/state'
if [ ! -e "$state_dir/state.json" ]; then
	install -d -m 0755 '/Library/Application Support/tailmix'
	install -d -m 0700 "$state_dir"
	printf '{"down":true}\n' > "$state_dir/state.json"
	chmod 0600 "$state_dir/state.json"
	echo "First install: tailmix starts in the down state."
fi

sh scripts/install.sh --archive "$archive" --version "$version"

waited=0
while [ ! -S /var/run/tailmix/tailmixd.sock ]; do
	[ "$waited" -lt 40 ] || { echo "tailmixd did not open its control socket; see /var/log/tailmixd.log" >&2; exit 1; }
	sleep 0.5
	waited=$((waited + 1))
done
if [ -n "${SUDO_UID:-}" ] && [ "$SUDO_UID" != 0 ]; then
	/usr/local/bin/tailmix operator set "$SUDO_UID"
fi
/usr/local/bin/tailmix status
