#!/usr/bin/env bash
# Assemble (and sign) RoostDraw.app from the SwiftPM binary.
#
#   ./build-app.sh                      # ad-hoc signed (free; runs locally + via npm/curl)
#   DEVELOPER_ID="Developer ID Application: NAME (TEAMID)" ./build-app.sh
#                                       # Developer ID signed (hardened runtime; ready to notarize)
#
# Output: dist/RoostDraw.app
set -euo pipefail
cd "$(dirname "$0")"

APP="dist/RoostDraw.app"
VERSION="${VERSION:-1.0.0}"

echo "→ swift build -c release"
swift build -c release

echo "→ assembling $APP"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/RoostDraw" "$APP/Contents/MacOS/RoostDraw"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "Resources/RoostDraw.icns" ]; then
  cp "Resources/RoostDraw.icns" "$APP/Contents/Resources/RoostDraw.icns"
else
  echo "  (no Resources/RoostDraw.icns yet — bundle ships without a custom icon)"
fi

if [ -n "${DEVELOPER_ID:-}" ]; then
  echo "→ codesign with Developer ID: $DEVELOPER_ID (hardened runtime)"
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
else
  echo "→ codesign ad-hoc (set DEVELOPER_ID=… to sign for distribution + notarization)"
  codesign --force --deep --sign - "$APP"
fi

echo "→ verifying signature"
codesign --verify --strict --verbose=2 "$APP"

echo "✓ built $APP  (version $VERSION)"
echo "  run it:   open \"$PWD/$APP\""
