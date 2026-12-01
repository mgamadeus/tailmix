#!/bin/sh
# Build the menu bar app for other Macs: Apple silicon and Intel in one app, signed with a "Developer ID Application"
# identity, checked by Apple's notary service, the ticket attached. Run as a normal user from anywhere:
#   CODESIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=name scripts/release-macos.sh
# CODESIGN_IDENTITY names an identity in the keychain (security find-identity -v -p codesigning). NOTARY_PROFILE names
# credentials for the notary service, stored once with: xcrun notarytool store-credentials name
# Without NOTARY_PROFILE the app is signed but not submitted: another Mac refuses to open it.
# Result in dist/release: tailmix-macos.zip (unpack, move tailmix.app to Applications, open it: it installs the service
# itself), the two service archives for scripts/install.sh and "tailmix update", and checksums.txt. Published as a
# release, the zip has one address for every version: …/releases/latest/download/tailmix-macos.zip
#   gh release create "$version" --repo mgamadeus/tailmix --target "$(git rev-parse HEAD)" --title "tailmix $version" \
#     dist/release/tailmix-macos.zip dist/release/tailmix_darwin_arm64.tar.gz dist/release/tailmix_darwin_amd64.tar.gz \
#     dist/release/checksums.txt
# Every step before and after, and what must be checked: docs/fork.md, "Release".
set -eu
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "macOS only" >&2; exit 1; }
identity=${CODESIGN_IDENTITY:?CODESIGN_IDENTITY is required, see the head of this script}
case $(uname -m) in arm64) host=arm64 ;; x86_64) host=amd64 ;; *) echo "unsupported architecture" >&2; exit 1 ;; esac
out=dist/release
rm -rf "$out"
mkdir -p "$out"

# The service for both architectures, built like the releases of the command-line parts (.goreleaser.yaml).
ldflags="-s -w $(go run ./cmd/mkversion)"
archives=
for arch in arm64 amd64; do
	pack="$out/pack-$arch"
	mkdir -p "$pack/service"
	for program in tailmix tailmixd; do
		CGO_ENABLED=0 GOOS=darwin GOARCH=$arch go build -trimpath -ldflags "$ldflags" -o "$pack/$program" "./cmd/$program"
		# The notary service refuses a program without the hardened runtime and a signed timestamp.
		codesign --force --options runtime --timestamp --sign "$identity" "$pack/$program"
	done
	cp launchd/io.github.maisem.tailmixd.plist.in systemd/tailmixd.service.in "$pack/service/"
	COPYFILE_DISABLE=1 tar -czf "$out/tailmix_darwin_$arch.tar.gz" -C "$pack" tailmix tailmixd service
	archives="${archives:+$archives:}$PWD/$out/tailmix_darwin_$arch.tar.gz"
done
version=$("$out/pack-$host/tailmix" version | awk 'NR==1 {print $2}')

# The app in a folder Spotlight skips (.noindex): a second tailmix beside the installed one confuses.
UNIVERSAL=1 CODESIGN_IDENTITY="$identity" SERVICE_ARCHIVE="$archives" SERVICE_VERSION="$version" \
	OUTPUT_DIR="$PWD/$out/app.noindex" ./macos/TailmixMenu/build-app.sh
app="$out/app.noindex/tailmix.app"
codesign --verify --deep --strict "$app"

if [ -n "${NOTARY_PROFILE:-}" ]; then
	ditto -c -k --keepParent "$app" "$out/submit.zip"
	result=$(xcrun notarytool submit "$out/submit.zip" --keychain-profile "$NOTARY_PROFILE" \
		--wait --no-progress --output-format json)
	rm "$out/submit.zip"
	case $(printf '%s' "$result" | tr -d ' \t\n') in
	*'"status":"Accepted"'*) ;;
	*)
		echo "the notary service did not accept the app: $result" >&2
		id=$(printf '%s' "$result" | sed -n 's/.*"id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
		[ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
		exit 1 ;;
	esac
	xcrun stapler staple "$app"
	xcrun stapler validate "$app"
else
	echo "NOTARY_PROFILE is not set: signed, not checked by Apple; another Mac refuses to open this build" >&2
fi

zip=tailmix-macos.zip
ditto -c -k --keepParent "$app" "$out/$zip"
(cd "$out" && shasum -a 256 "$zip" tailmix_darwin_arm64.tar.gz tailmix_darwin_amd64.tar.gz > checksums.txt)
rm -rf "$out/pack-arm64" "$out/pack-amd64"
echo "Built $version in $out"
