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
VERSION="${VERSION:-1.0}"
[ -d "$APP" ] || { echo "build first: ./build-app.sh"; exit 1; }

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "→ notarizing via keychain profile '$NOTARY_PROFILE'"
  ditto -c -k --keepParent "$APP" "dist/RoostDraw-notary.zip"
  xcrun notarytool submit "dist/RoostDraw-notary.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  rm -f "dist/RoostDraw-notary.zip"
else
  echo "→ skipping notarization (ad-hoc). Set NOTARY_PROFILE=… after a Developer ID build to notarize."
fi

echo "→ building dist/RoostDraw-$VERSION.dmg"
rm -f "dist/RoostDraw-$VERSION.dmg"
hdiutil create -volname "RoostDraw" -srcfolder "$APP" -ov -format UDZO "dist/RoostDraw-$VERSION.dmg" >/dev/null
[ -n "${NOTARY_PROFILE:-}" ] && xcrun stapler staple "dist/RoostDraw-$VERSION.dmg" || true

echo "→ building dist/RoostDraw-$VERSION-mac.zip"
rm -f "dist/RoostDraw-$VERSION-mac.zip"
ditto -c -k --keepParent "$APP" "dist/RoostDraw-$VERSION-mac.zip"

echo "✓ artifacts:"
ls -1 dist/*.dmg dist/*-mac.zip 2>/dev/null | sed 's/^/    /'
echo "    dmg sha256: $(shasum -a 256 "dist/RoostDraw-$VERSION.dmg" | cut -d' ' -f1)"
echo "→ Gatekeeper assessment (expected: rejected for ad-hoc, accepted once notarized):"
spctl -a -vv "$APP" 2>&1 | sed 's/^/    /' || true
