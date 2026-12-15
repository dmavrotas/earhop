#!/bin/sh
# Builds the app, replaces the copy in /Applications and opens it.
set -eu
cd "$(dirname "$0")/.."
./scripts/build-app.sh
# The app turns this into a normal quit and closes its Bluetooth channel; wait for that.
pkill -x EarHop || true
for _ in {1..50}; do pgrep -xq EarHop || break; sleep 0.2; done
if pgrep -xq EarHop; then echo "EarHop did not quit; quit it and run this again." >&2; exit 1; fi
rm -rf /Applications/EarHop.app
ditto .build/apps/EarHop.app /Applications/EarHop.app
open /Applications/EarHop.app
echo "Installed /Applications/EarHop.app"
