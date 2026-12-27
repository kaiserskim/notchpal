#!/bin/bash
# Builds build/NotchPal.app. Needs only the Command Line Tools:
#   xcode-select --install
#
# SIGN_IDENTITY  code signing identity; default is an ad-hoc signature
# VERSION        version number to put in the app
set -euo pipefail
cd "$(dirname "$0")/.."

[ "$(uname)" = Darwin ] || { echo "NotchPal can only be built on macOS." >&2; exit 1; }

IDENTITY="${SIGN_IDENTITY:--}"
if [[ -n "${VERSION:-}" && ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
    echo "VERSION must look like 1.2.3" >&2; exit 1
fi
APP=build/NotchPal.app
CONTENTS="$APP/Contents"
ADAPTER=Vendor/mediaremote-adapter
FRAMEWORK="$CONTENTS/Frameworks/MediaRemoteAdapter.framework"

echo "Building NotchPal"
# Every MacBook with a notch has Apple silicon.
swift build -c release --arch arm64 --product NotchPal
BIN="$(swift build -c release --arch arm64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources/Licenses" "$FRAMEWORK/Versions/A/Resources"
cp "$BIN/NotchPal" "$CONTENTS/MacOS/"
cp Resources/Info.plist "$CONTENTS/Info.plist"
cp Resources/AppIcon.icns "$CONTENTS/Resources/"
cp LICENSE "$CONTENTS/Resources/Licenses/NotchPal.txt"
cp "$ADAPTER/LICENSE" "$CONTENTS/Resources/Licenses/mediaremote-adapter.txt"
cp "$ADAPTER/bin/mediaremote-adapter.pl" "$CONTENTS/Resources/"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS/Info.plist"
fi

echo "Building the media helper"
SOURCES=()
while IFS= read -r file; do SOURCES+=("$file"); done \
    < <(find "$ADAPTER/src/adapter" "$ADAPTER/src/private" "$ADAPTER/src/utility" -name '*.m')
clang -dynamiclib -fobjc-arc -fvisibility=default -O2 \
    -fstack-protector-strong -D_FORTIFY_SOURCE=2 -arch arm64 -mmacosx-version-min=14.0 \
    -I"$ADAPTER/include" -I"$ADAPTER/src" \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
    "${SOURCES[@]}" -o "$FRAMEWORK/Versions/A/MediaRemoteAdapter"
cat > "$FRAMEWORK/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
	<key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
	<key>CFBundleName</key><string>MediaRemoteAdapter</string>
	<key>CFBundlePackageType</key><string>FMWK</string>
	<key>CFBundleShortVersionString</key><string>0.1</string>
	<key>CFBundleVersion</key><string>0.1.0</string>
</dict>
</plist>
PLIST
ln -s A "$FRAMEWORK/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$FRAMEWORK/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$FRAMEWORK/Resources"

echo "Signing"
# The hardened runtime keeps other programs from loading code into NotchPal and
# so from using its permission to move windows.
OPTIONS=(--force --sign "$IDENTITY" --options runtime)
if [ "$IDENTITY" != - ]; then OPTIONS+=(--timestamp); fi
codesign "${OPTIONS[@]}" "$FRAMEWORK"
codesign "${OPTIONS[@]}" --entitlements Resources/NotchPal.entitlements "$APP"
codesign --verify --strict --deep "$APP"

echo "Done: $APP"
