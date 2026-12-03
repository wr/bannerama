#!/usr/bin/env bash
#
# Cuts a release of Bannerama: a signed, notarized app in a DMG (a disk image).
#
# Usage:  Tools/release.sh <version>            e.g. Tools/release.sh 0.1
#         Tools/release.sh <version> --no-notarize
#             signs and packages but skips Apple's check. Such a DMG is only for
#             trying the script: other Macs will refuse to open it.
#
# What it does:
#   1. Builds .build/Bannerama.app for Apple silicon and Intel (Tools/bundle.sh).
#   2. Signs it with the Developer ID certificate and the hardened runtime.
#   3. Sends it to Apple to be notarized (checked for malware) and staples the
#      result to the app, so it opens on a Mac that is offline.
#   4. Wraps the app in dist/Bannerama.dmg, signs that, and notarizes and
#      staples it too.
#   5. Checks that Gatekeeper accepts the app and the DMG.
#
# It publishes nothing: no tag, no GitHub release. Hand out dist/Bannerama.dmg.
#
# Set up once:
#   - A "Developer ID Application" certificate in the login keychain.
#   - Notary credentials saved in the keychain under the name AC_PASSWORD:
#       xcrun notarytool store-credentials AC_PASSWORD \
#           --apple-id <Apple ID> --team-id <team ID> --password <app-specific password>
#   - brew install create-dmg
# Nothing secret lives in this repo; the certificate and password stay in the keychain.
#
set -euo pipefail

VERSION="${1:-}"
NOTARIZE=1
[[ "${2:-}" == "--no-notarize" ]] && NOTARIZE=0
if [[ -z "$VERSION" || "$VERSION" == -* ]]; then
    echo "usage: $0 <version> [--no-notarize]   (e.g. 0.1)" >&2
    exit 1
fi

cd "$(dirname "$0")/.."

APP_NAME="Bannerama"
SIGN_IDENTITY="${BANNERAMA_SIGN_IDENTITY:-Developer ID Application}"
NOTARY_PROFILE="${BANNERAMA_NOTARY_PROFILE:-AC_PASSWORD}"
APP_PATH=".build/$APP_NAME.app"
DMG_PATH="dist/$APP_NAME.dmg"

command -v create-dmg >/dev/null || { echo "error: create-dmg is missing. Run: brew install create-dmg" >&2; exit 1; }
security find-identity -v -p codesigning | grep -q "$SIGN_IDENTITY" || {
    echo "error: no \"$SIGN_IDENTITY\" certificate in the keychain." >&2; exit 1; }

# A release should be exactly what a commit holds, so the DMG can be traced back to it.
if [[ $NOTARIZE == 1 && -n "$(git status --porcelain)" ]]; then
    echo "error: there are uncommitted changes. Commit them first:" >&2
    git status --short >&2
    exit 1
fi

notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait | tee .build/notary.log
    grep -q "status: Accepted" .build/notary.log || {
        echo "error: Apple did not accept $1. For the reasons, run:" >&2
        echo "       xcrun notarytool log <id above> --keychain-profile $NOTARY_PROFILE" >&2
        exit 1
    }
}

echo "→ Building $APP_NAME $VERSION"
# The build number is the count of commits, so it rises with every release.
BANNERAMA_VERSION="$VERSION" BANNERAMA_BUILD="$(git rev-list --count HEAD)" BANNERAMA_UNIVERSAL=1 Tools/bundle.sh

echo "→ Signing the app"
codesign --force --sign "$SIGN_IDENTITY" --timestamp --options runtime "$APP_PATH"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

if [[ $NOTARIZE == 1 ]]; then
    echo "→ Notarizing the app"
    ditto -c -k --keepParent "$APP_PATH" ".build/$APP_NAME.zip"
    notarize ".build/$APP_NAME.zip"
    rm ".build/$APP_NAME.zip"
    xcrun stapler staple "$APP_PATH"
fi

echo "→ Creating the DMG"
mkdir -p dist
rm -f "$DMG_PATH"
create-dmg \
    --volname "$APP_NAME" \
    --window-pos 200 120 \
    --window-size 540 360 \
    --icon-size 96 \
    --icon "$APP_NAME.app" 140 180 \
    --hide-extension "$APP_NAME.app" \
    --app-drop-link 400 180 \
    "$DMG_PATH" \
    "$APP_PATH"
codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH"

if [[ $NOTARIZE == 0 ]]; then
    echo "✅ Built $DMG_PATH, signed but NOT notarized. Do not hand it out."
    exit 0
fi

echo "→ Notarizing the DMG"
notarize "$DMG_PATH"
xcrun stapler staple "$DMG_PATH"

echo "→ Checking that Gatekeeper accepts both"
spctl --assess --type execute --verbose "$APP_PATH"
spctl --assess --type open --context context:primary-signature --verbose "$DMG_PATH"

echo "✅ $APP_NAME $VERSION is in $DMG_PATH"
