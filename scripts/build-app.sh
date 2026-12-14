#!/bin/sh
# Builds .build/apps/EarHop.app (hidden, so Spotlight does not list a second copy), sandboxed, for local use. Signs with $SIGN_IDENTITY, else the first
# Apple Development certificate (so macOS remembers permissions across builds), else ad-hoc.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
app=.build/apps/EarHop.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/EarHop" "$app/Contents/MacOS/EarHop"
cp Support/Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp Support/AppIcon.icns "$app/Contents/Resources/"
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')}
codesign --force --sign "${identity:--}" --options runtime --entitlements Support/EarHop.entitlements "$app"
echo "Built $app"
