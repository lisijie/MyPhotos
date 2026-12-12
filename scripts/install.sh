#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

./scripts/build_app.sh release

pkill -f "MyPhotos.app/Contents/MacOS/MyPhotos" 2>/dev/null || true
sleep 1

# Replace the installed copy so Dock/Launchpad always opens the latest build.
ditto build/MyPhotos.app /Applications/MyPhotos.app
open /Applications/MyPhotos.app
echo "Installed and opened /Applications/MyPhotos.app"
