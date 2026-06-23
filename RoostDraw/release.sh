#!/usr/bin/env bash
# Package RoostDraw.app into dist/*.dmg + *-mac.zip.
# If a notary keychain profile is provided (Developer ID build), also notarize + staple.
#
#   Ad-hoc (local/dev):
#     ./build-app.sh && ./release.sh
#
#   Developer ID (distributable, no Gatekeeper friction):
#     DEVELOPER_ID="Developer ID Application: NAME (TEAMID)" ./build-app.sh
#     NOTARY_PROFILE=roostdraw-notary ./release.sh
#
#   One-time notary credential setup (uses an app-specific password; never stored in repo):
#     xcrun notarytool store-credentials roostdraw-notary \
#       --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-pw"
set -euo pipefail
cd "$(dirname "$0")"

APP="dist/RoostDraw.app"
VERSION="${VERSION:-1.0.0}"
[ -d "$APP" ] || { echo "build first: ./build-app.sh"; exit 1; }

DMG="dist/RoostDraw-$VERSION.dmg"
ZIP="dist/RoostDraw-$VERSION-mac.zip"

# Build the dmg from the signed app FIRST, then notarize the dmg itself — one
# submission covers the .app inside it, and the ticket can be stapled to both.
echo "→ building $DMG"
rm -f "$DMG"
hdiutil create -volname "RoostDraw" -srcfolder "$APP" -ov -format UDZO "$DMG" >/dev/null

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "→ notarizing $DMG via keychain profile '$NOTARY_PROFILE' (covers the app inside)"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "→ stapling the ticket onto the dmg and the app"
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
else
  echo "→ skipping notarization (ad-hoc). Set NOTARY_PROFILE=… after a Developer ID build to notarize."
fi

echo "→ building $ZIP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "✓ artifacts:"
ls -1 dist/*.dmg dist/*-mac.zip 2>/dev/null | sed 's/^/    /'
echo "    dmg sha256: $(shasum -a 256 "dist/RoostDraw-$VERSION.dmg" | cut -d' ' -f1)"
echo "→ Gatekeeper assessment (expected: rejected for ad-hoc, accepted once notarized):"
spctl -a -vv "$APP" 2>&1 | sed 's/^/    /' || true
