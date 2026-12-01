#!/bin/sh
# Install or update the tailmix service from the files beside this script: the archive with tailmix and
# tailmixd, install.sh and VERSION. The menu bar app runs it as root through the administrator prompt:
#   install-service.sh <uid of the user who asked>
# A first install starts the service paused (no route and no DNS change until a connection is added or tailmix
# is turned on) and makes that user the operator, so the app may switch connections without a password. An
# update keeps state, connections and operator.
set -eu
[ "$(id -u)" -eq 0 ] || { echo "the service is installed as administrator" >&2; exit 1; }
[ "$(uname -s)" = Darwin ] || { echo "macOS only" >&2; exit 1; }
uid=${1:-}
case $uid in ''|*[!0-9]*) echo "usage: install-service.sh <uid>" >&2; exit 2 ;; esac
PATH=/usr/bin:/bin:/usr/sbin:/sbin
here=$(cd "$(dirname "$0")" && pwd)
case $(uname -m) in arm64) arch=arm64 ;; x86_64) arch=amd64 ;; *) echo "unsupported architecture" >&2; exit 1 ;; esac
archive="$here/tailmix_darwin_$arch.tar.gz"
[ -f "$archive" ] && [ -f "$here/VERSION" ] && [ -f "$here/install.sh" ] || {
	echo "this copy of the app does not contain the service for this Mac" >&2; exit 1; }
version=$(cat "$here/VERSION")

state_dir='/Library/Application Support/tailmix/state'
first=0
if [ ! -e "$state_dir/state.json" ]; then
	first=1
	install -d -m 0755 '/Library/Application Support/tailmix'
	install -d -m 0700 "$state_dir"
	printf '{"down":true}\n' > "$state_dir/state.json"
	chmod 0600 "$state_dir/state.json"
fi

sh "$here/install.sh" --archive "$archive" --version "$version"

waited=0
while [ ! -S /var/run/tailmix/tailmixd.sock ]; do
	[ "$waited" -lt 40 ] || { echo "the service did not start; see /var/log/tailmixd.log" >&2; exit 1; }
	sleep 0.5
	waited=$((waited + 1))
done
if [ "$first" -eq 1 ] && [ "$uid" != 0 ]; then
	/usr/local/bin/tailmix operator set "$uid"
fi
