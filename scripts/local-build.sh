#!/bin/sh
# Build this fork for the Mac it runs on: tailmix, tailmixd, a release-shaped archive for scripts/install.sh, and
# the menu bar app (ad hoc signature: accepted only on this Mac). Run as a normal user from anywhere:
#   scripts/local-build.sh
# Then copy dist/local/app.noindex/tailmix.app to /Applications and start it: it installs or updates the service itself.
# From a terminal the same is done by: sudo scripts/local-install.sh
set -eu
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "macOS only" >&2; exit 1; }
case $(uname -m) in arm64) arch=arm64 ;; x86_64) arch=amd64 ;; *) echo "unsupported architecture" >&2; exit 1 ;; esac
out=dist/local
rm -rf "$out"
mkdir -p "$out/pack/service"
ldflags=$(go run ./cmd/mkversion)
go build -ldflags "$ldflags" -o "$out/pack/tailmix" ./cmd/tailmix
go build -ldflags "$ldflags" -o "$out/pack/tailmixd" ./cmd/tailmixd
cp launchd/io.github.maisem.tailmixd.plist.in "$out/pack/service/io.github.maisem.tailmixd.plist.in"
cp systemd/tailmixd.service.in "$out/pack/service/tailmixd.service.in"
"$out/pack/tailmix" version | awk 'NR==1 {print $2}' > "$out/VERSION"
tar -czf "$out/tailmix_darwin_$arch.tar.gz" -C "$out/pack" tailmix tailmixd service
# The app is built into a folder Spotlight skips (.noindex): a second tailmix beside the installed one confuses.
# The app carries the service and installs it itself (Install, Repair, Update in its menu).
SERVICE_ARCHIVE="$PWD/$out/tailmix_darwin_$arch.tar.gz" SERVICE_VERSION="$(cat "$out/VERSION")" \
	OUTPUT_DIR="$PWD/$out/app.noindex" ./macos/TailmixMenu/build-app.sh
echo "Built $(cat "$out/VERSION") in $out"
