#!/bin/sh
# Builds build/EarHop.app, sandboxed and ad-hoc signed for local use.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
app=build/EarHop.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/EarHop" "$app/Contents/MacOS/EarHop"
cp Support/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --options runtime --entitlements Support/EarHop.entitlements "$app"
echo "Built $app"
