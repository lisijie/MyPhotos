#!/bin/bash
# Builds a release app and packages it for distribution.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/build_app.sh" release
VERSION="1.0.0"
DIST="$ROOT/dist"
mkdir -p "$DIST"
ZIP="$DIST/SynoPhotos-$VERSION.zip"
rm -f "$ZIP"
COPYFILE_DISABLE=1 /usr/bin/ditto -c -k --norsrc --noextattr --keepParent "$ROOT/build/SynoPhotos.app" "$ZIP"
echo "Packaged: $ZIP"
