#!/bin/sh
# Builds the Mac app for another Mac: Release, signed with Developer ID, notarized
# by Apple and stapled, so Gatekeeper lets it start without further steps.
#
#   Scripts/release-mac.sh              build, notarize, staple
#   Scripts/release-mac.sh --no-notarize   build and sign only (nothing is uploaded)
#
# Needs Config/Local.xcconfig with DEVELOPMENT_TEAM, a "Developer ID Application"
# certificate in the keychain and, for notarization, stored credentials:
#
#   xcrun notarytool store-credentials kelpie-notary \
#     --apple-id <apple id> --team-id <team id> --password <app-specific password>
#
# Another profile name can be passed in NOTARY_PROFILE.
set -eu

cd "$(dirname "$0")/.."
PROFILE="${NOTARY_PROFILE:-kelpie-notary}"
DERIVED=.build/Release
APP="$DERIVED/Build/Products/Release/Kelpie.app"
OUT=.build/dist
NOTARIZE=1
[ "${1:-}" = "--no-notarize" ] && NOTARIZE=0

xcodegen generate
xcodebuild -scheme KelpieMac -configuration Release -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Developer ID Application" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS=--timestamp \
  clean build | grep -E 'error|warning: .*sign|BUILD' || true

codesign --verify --deep --strict --verbose=2 "$APP"
mkdir -p "$OUT"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
COMMIT="$(/usr/libexec/PlistBuddy -c 'Print :KelpieCommit' "$APP/Contents/Info.plist")"
ZIP="$OUT/Kelpie-$VERSION.zip"
rm -f "$ZIP"

if [ "$NOTARIZE" = 1 ]; then
  ditto -c -k --keepParent "$APP" "$OUT/Kelpie-upload.zip"
  xcrun notarytool submit "$OUT/Kelpie-upload.zip" --keychain-profile "$PROFILE" --wait
  rm "$OUT/Kelpie-upload.zip"
  xcrun stapler staple "$APP"
  spctl --assess --type execute --verbose=2 "$APP"
fi

ditto -c -k --keepParent "$APP" "$ZIP"
echo "Written: $ZIP (version $VERSION, commit $COMMIT)"
echo "SHA-256: $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
[ "$NOTARIZE" = 1 ] || echo "Not notarized: Gatekeeper on another Mac will refuse this build."
