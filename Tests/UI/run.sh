#!/bin/bash
# Drives build/NotchPal.app with real mouse events. This takes over the mouse,
# grants the app Accessibility access by editing the permission database, and
# resets NotchPal's settings and shelf, so it only runs on CI machines.
set -euo pipefail
cd "$(dirname "$0")/../.."
[ "${CI:-}" = true ] || { echo "Only for throwaway CI machines, see the comment in this file." >&2; exit 1; }

SUITE="${1:?basics, features, settings, models or permission}"
WORK="$HOME/uitest"
SHOTS="$PWD/build/screenshots"
mkdir -p "$WORK/files" "$WORK/dest" "$SHOTS" "$WORK/FakePlayer.app/Contents/MacOS"
swiftc -swift-version 5 Tests/UI/Support.swift "Tests/UI/$SUITE/main.swift" -o "$WORK/driver"
swiftc -swift-version 5 Tests/UI/FakePlayer.swift -o "$WORK/FakePlayer.app/Contents/MacOS/FakePlayer"
P="$WORK/FakePlayer.app/Contents/Info.plist"
plutil -create xml1 "$P"
plutil -insert CFBundleIdentifier -string app.notchpal.FakePlayer "$P"
plutil -insert CFBundleExecutable -string FakePlayer "$P"
plutil -insert CFBundlePackageType -string APPL "$P"
codesign --force --sign - "$WORK/FakePlayer.app"
: > "$WORK/player.log"

echo "A window to move around." > "$WORK/window.txt"
printf 'Quarterly report\n\nRevenue went up.\n' > "$WORK/report.txt"
textutil -convert docx -output "$WORK/files/report.docx" "$WORK/report.txt"
sips -s format png -Z 640 Resources/AppIcon.icns --out "$WORK/files/photo.png" >/dev/null

swiftc -swift-version 5 Tests/UI/MakeFiles.swift -o "$WORK/make-files"
mkdir -p "$WORK/papers"
"$WORK/make-files" "$WORK/papers"

# A permission for another build does not count for this one.
REQUIREMENT=NULL
if [ "$SUITE" = permission ]; then
    echo 'cdhash H"0123456789abcdef0123456789abcdef01234567"' | csreq -r- -b "$WORK/other-build"
    REQUIREMENT="X'$(xxd -p "$WORK/other-build" | tr -d '\n')'"
fi
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" \
    "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq, indirect_object_identifier_type, indirect_object_identifier) \
     VALUES ('kTCCServiceAccessibility', 'app.notchpal.NotchPal', 0, 2, 4, 1, $REQUIREMENT, 0, 'UNUSED');"

# This suite makes macOS look at its permissions again. Some machines were given
# theirs for another build of the program that runs the tests, and lost them then.
if [ "$SUITE" = permission ]; then
    sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" \
        "UPDATE access SET csreq = NULL WHERE client_type = 1 AND auth_value = 2 AND service IN ('kTCCServiceAccessibility', 'kTCCServiceScreenCapture', 'kTCCServicePostEvent');"
fi

# The others start where the setup guide ends.
case "$SUITE" in basics|permission) ;; *) defaults write app.notchpal.NotchPal hasFinishedSetup -bool YES ;; esac
open --env NOTCHPAL_SIMULATE_NOTCH=1 build/NotchPal.app
sleep 4
"$WORK/driver" "$WORK" "$SHOTS"
