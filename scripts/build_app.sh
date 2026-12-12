#!/bin/bash
# Builds MyPhotos and assembles a runnable .app bundle.
# Usage: scripts/build_app.sh [debug|release]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-debug}"
APP_NAME="MyPhotos"
BUILD_DIR="$ROOT/.build"
CACHE_DIR="$BUILD_DIR/cache"
APP="$ROOT/build/MyPhotos.app"

mkdir -p "$CACHE_DIR/tmp"
export TMPDIR="$CACHE_DIR/tmp"
export SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_DIR/modulecache"
export CLANG_MODULE_CACHE_PATH="$CACHE_DIR/clangcache"

cd "$ROOT"
swift build --disable-sandbox -c "$CONFIG" --product "$APP_NAME"
BIN_DIR="$(swift build --disable-sandbox -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/$APP_NAME"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Copy any loose app resources (localized strings, demo assets, ...).
if [ -d "$ROOT/Resources/App" ]; then
  cp -R "$ROOT/Resources/App/." "$APP/Contents/Resources/"
fi

# SwiftPM resource bundles (Bundle.module) must sit in Contents/Resources.
for bundle in "$BIN_DIR"/${APP_NAME}_*.bundle; do
  [ -e "$bundle" ] || continue
  cp -R "$bundle" "$APP/Contents/Resources/"
done

/usr/bin/codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || true

echo "Built: $APP"
