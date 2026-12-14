#!/bin/sh
# Builds the app, replaces the copy in /Applications and opens it.
set -eu
cd "$(dirname "$0")/.."
./scripts/build-app.sh
pkill -x EarHop || true
rm -rf /Applications/EarHop.app
ditto .build/apps/EarHop.app /Applications/EarHop.app
open /Applications/EarHop.app
echo "Installed /Applications/EarHop.app"
