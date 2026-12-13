#!/bin/sh
# Build "tailmix.app", the menu bar app, from this Swift package. Run on
# macOS with Xcode or the Command Line Tools installed.
#
#   ./build-app.sh                 # build for this Mac's architecture
#   UNIVERSAL=1 ./build-app.sh     # arm64 + x86_64 (requires Xcode)
#   OUTPUT_DIR=/Applications ./build-app.sh
set -eu

cd "$(dirname "$0")"
output_dir=${OUTPUT_DIR:-build}
app="$output_dir/tailmix.app"
# CFBundleShortVersionString allows only numbers, so drop any prerelease suffix.
version=${VERSION:-$(sed -n '1p' ../../version/VERSION.txt 2>/dev/null || echo 0.0.0)}
version=${version%%-*}

if [ "${UNIVERSAL:-0}" = 1 ]; then
	swift build -c release --arch arm64 --arch x86_64
	bin_dir=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
else
	swift build -c release
	bin_dir=$(swift build -c release --show-bin-path)
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/TailmixMenu" "$app/Contents/MacOS/TailmixMenu"
sed "s|@VERSION@|$version|g" Resources/Info.plist > "$app/Contents/Info.plist"

# Compile the Icon Composer document: Assets.car (CFBundleIconName) for macOS 26 and later, which draw the
# icon's shape themselves, and AppIcon.icns (CFBundleIconFile) for older systems. A hand-made .icns with its own
# tile is shown small on a grey plate since macOS 26. The deployment target is Info.plist's LSMinimumSystemVersion.
min_macos=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)
icon_out=$(mktemp -d "${TMPDIR:-/tmp}/tailmix-icon.XXXXXX")
xcrun actool Resources/AppIcon.icon --compile "$icon_out" --app-icon AppIcon --platform macosx \
	--minimum-deployment-target "$min_macos" --output-partial-info-plist "$icon_out/partial.plist" >/dev/null
cp "$icon_out/Assets.car" "$icon_out/AppIcon.icns" "$app/Contents/Resources/"
rm -r "$icon_out"
# With SERVICE_ARCHIVE and SERVICE_VERSION the app carries the tailmix service
# (tailmix, tailmixd, the installer) and installs or updates it from its menu.
# SERVICE_ARCHIVE names one archive, or one per architecture separated by ':'.
if [ -n "${SERVICE_ARCHIVE:-}" ]; then
	service="$app/Contents/Resources/service"
	mkdir -p "$service"
	old_ifs=$IFS
	IFS=:
	for archive in $SERVICE_ARCHIVE; do
		cp "$archive" "$service/"
	done
	IFS=$old_ifs
	cp ../../scripts/install.sh Resources/install-service.sh "$service/"
	printf '%s\n' "${SERVICE_VERSION:?SERVICE_VERSION is required with SERVICE_ARCHIVE}" > "$service/VERSION"
fi
# Ad-hoc signing is enough to run locally and to register as a login item.
# CODESIGN_IDENTITY names a "Developer ID Application" identity for other Macs:
# Apple's notary service asks for the hardened runtime and a signed timestamp
# (scripts/release-macos.sh does the whole release build).
if [ -n "${CODESIGN_IDENTITY:-}" ] && [ "$CODESIGN_IDENTITY" != - ]; then
	codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$app"
else
	codesign --force --sign - "$app"
fi
echo "Built $app"
