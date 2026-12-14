#!/bin/sh
# Builds and runs the sandboxed Bluetooth probe. Read-only unless given --mode-test.
# The output holds your devices' names and addresses: redact before sharing.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product EarHopProbe
app=.build/apps/EarHopProbe.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/EarHopProbe" "$app/Contents/MacOS/"
cp Support/Probe-Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --options runtime --entitlements Support/Probe.entitlements "$app"
out=$(mktemp)
open -n -W --stdout "$out" --stderr "$out" "$app" --args "$@"
cat "$out"
rm -f "$out"
