#!/bin/sh
set -euo pipefail
cd "$(dirname "$0")"

APP="Caffeinator.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp lid.sh "$APP/Contents/Resources/lid.sh"
chmod 755 "$APP/Contents/Resources/lid.sh"
cp sleepy.png "$APP/Contents/Resources/sleepy.png"
cp caffeinated.png "$APP/Contents/Resources/caffeinated.png"
cp sleepy-large.png "$APP/Contents/Resources/sleepy-large.png"
cp caffeinated-large.png "$APP/Contents/Resources/caffeinated-large.png"

# Universal binary: Apple Silicon and Intel, macOS 13 or later.
TMP="$(mktemp -d)"
swiftc -O -target arm64-apple-macos13 main.swift Liquid.swift -o "$TMP/arm64"
swiftc -O -target x86_64-apple-macos13 main.swift Liquid.swift -o "$TMP/x86_64"
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/Caffeinator"
rm -rf "$TMP"

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

if [ "${1:-}" = "--release" ]; then
	# Developer ID signed + notarized by Apple, so macOS opens it with no warning.
	# Needs ~/.config/apple-signing/. Makes Caffeinator.zip (the GitHub release asset).
	SIGNING="${APPLE_SIGNING:-$HOME/.config/apple-signing}"
	"$SIGNING/release.sh" "$APP" Caffeinator.dmg "" Caffeinator
	rm -f Caffeinator.zip Caffeinator.dmg
	ditto -c -k --keepParent "$APP" Caffeinator.zip
	echo "Built notarized $APP and Caffeinator.zip"
	echo "Publish: gh release upload v<version> Caffeinator.zip --clobber -R kraayenjon/caffeinator"
elif [ "${1:-}" = "--zip" ]; then
	rm -f Caffeinator.zip
	ditto -c -k --keepParent "$APP" Caffeinator.zip
	echo "Built $APP and Caffeinator.zip"
else
	echo "Built $APP"
fi
