#!/bin/sh
# Builds Cullhawk.app, signs it with a Developer ID, notarizes and staples it,
# and zips it for download: .build/app/Cullhawk-<version>.zip
#
# One-time setup (needs a paid Apple Developer Program membership):
#   1. Install a "Developer ID Application" certificate in your login keychain
#      (developer.apple.com › Certificates, or Xcode › Settings › Accounts).
#   2. Save notary credentials, using an app-specific password from appleid.apple.com:
#        xcrun notarytool store-credentials cullhawk-notary \
#            --apple-id you@example.com --team-id TEAMID1234
#
# Override the defaults with CULLHAWK_SIGN_IDENTITY and CULLHAWK_NOTARY_PROFILE.
set -e
cd "$(dirname "$0")/.."

IDENTITY="${CULLHAWK_SIGN_IDENTITY:-Developer ID Application}"
PROFILE="${CULLHAWK_NOTARY_PROFILE:-cullhawk-notary}"
APP=.build/app/Cullhawk.app

if ! security find-identity -v -p codesigning | grep -q "$IDENTITY"; then
    echo "No \"$IDENTITY\" signing certificate in the keychain. See the setup notes in $0." >&2
    exit 1
fi

scripts/build-app.sh
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")

# Hardened runtime and a secure timestamp are required for notarization.
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

SUBMISSION=.build/app/Cullhawk-notarize.zip
ditto -c -k --keepParent "$APP" "$SUBMISSION"
xcrun notarytool submit "$SUBMISSION" --keychain-profile "$PROFILE" --wait
rm "$SUBMISSION"

# Staple the ticket so Gatekeeper can check it offline, then confirm it passes.
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"

ZIP=".build/app/Cullhawk-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Signed and notarized: $ZIP"
