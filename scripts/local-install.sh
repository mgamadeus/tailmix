#!/bin/sh
# Install the build made by scripts/local-build.sh on this Mac. Run from a normal user's account:
#   sudo scripts/local-install.sh
# It runs the installer inside the built app, the one the app's menu runs too. What that does: installs tailmix and tailmixd with scripts/install.sh (root-owned copies under
# /Library/Application Support/tailmix, the launchd job io.github.maisem.tailmixd), starts the daemon in the
# "down" state on a first install (no route, no DNS change until "tailmix up"), and names the user who ran sudo
# as operator, so the menu bar app may switch profiles without a password.
# Automatic updates are off in the launchd job of this fork: they would replace this build with upstream's.
set -eu
[ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }
[ "$(uname -s)" = Darwin ] || { echo "macOS only" >&2; exit 1; }
cd "$(dirname "$0")/.."
script=dist/local/app.noindex/tailmix.app/Contents/Resources/service/install-service.sh
[ -f "$script" ] || { echo "run scripts/local-build.sh first" >&2; exit 1; }
sh "$script" "${SUDO_UID:-0}"
/usr/local/bin/tailmix status
