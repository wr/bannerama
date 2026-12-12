#!/usr/bin/env bash
#
# Cuts a release of Bannerama: a signed, notarized app in a DMG (a disk image), published as a
# GitHub release that copies of the app already out there update themselves to.
#
# Usage:  Tools/release.sh <version>            e.g. Tools/release.sh 0.1
#         Tools/release.sh <version> --no-notarize
#             signs and packages but skips Apple's check and publishes nothing. Such
#             a DMG is only for trying the script: other Macs will refuse to open it.
#
# What it does:
#   1. Builds .build/Bannerama.app for Apple silicon and Intel (Tools/bundle.sh).
#   2. Signs it with the Developer ID certificate and the hardened runtime.
#   3. Sends it to Apple to be notarized (checked for malware) and staples the
#      result to the app, so it opens on a Mac that is offline.
#   4. Wraps the app in dist/Bannerama.dmg, signs that, and notarizes and
#      staples it too.
#   5. Checks that Gatekeeper accepts the app and the DMG.
#   6. Signs the DMG with the Sparkle key. Sparkle is the app's updater, and it
#      refuses a download that this key did not sign.
#   7. Makes the GitHub release v<version>, tagged at the commit it was built
#      from, with the DMG attached and the notes from CHANGELOG.md.
#   8. Adds the release to appcast.xml on the gh-pages branch. That file is the
#      list of releases the app reads to find out there is a newer one.
#
# To publish, it must run on a clean `main` that matches origin, and
# CHANGELOG.md must have a `## v<version>` section.
#
# Set up once:
#   - A "Developer ID Application" certificate in the login keychain.
#   - Notary credentials saved in the keychain under the name AC_PASSWORD:
#       xcrun notarytool store-credentials AC_PASSWORD \
#           --apple-id <Apple ID> --team-id <team ID> --password <app-specific password>
#   - The Sparkle signing key in the login keychain. It is the one Mojito's
#     releases use; its public half is in Tools/bundle.sh. With the key in a file
#     instead, set SPARKLE_PRIVATE_KEY_PATH to it.
#   - brew install create-dmg gh, and `gh auth login`.
# Nothing secret lives in this repo; the certificate, password and key stay in the keychain.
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
GITHUB_REPO="${BANNERAMA_GITHUB_REPO:-wr/bannerama}"
RELEASE_BRANCH="main"
MIN_SYSTEM="26.0"

command -v create-dmg >/dev/null || { echo "error: create-dmg is missing. Run: brew install create-dmg" >&2; exit 1; }
security find-identity -v -p codesigning | grep -q "$SIGN_IDENTITY" || {
    echo "error: no \"$SIGN_IDENTITY\" certificate in the keychain." >&2; exit 1; }

# Everything that could stop the release from being published is checked now, before the
# minutes of building and waiting for Apple.
if [[ $NOTARIZE == 1 ]]; then
    command -v gh >/dev/null || { echo "error: gh is missing. Run: brew install gh" >&2; exit 1; }

    # A release should be exactly what a commit on main holds, so the tag describes the DMG.
    if [[ -n "$(git status --porcelain)" ]]; then
        echo "error: there are uncommitted changes. Commit them first:" >&2
        git status --short >&2
        exit 1
    fi
    BRANCH="$(git rev-parse --abbrev-ref HEAD)"
    if [[ "$BRANCH" != "$RELEASE_BRANCH" ]]; then
        echo "error: on branch '$BRANCH'. Releases are cut from '$RELEASE_BRANCH'." >&2; exit 1
    fi
    if [[ "$(git remote get-url origin)" != *"$GITHUB_REPO"* ]]; then
        echo "error: origin is not $GITHUB_REPO." >&2; exit 1
    fi
    git fetch --quiet origin "$RELEASE_BRANCH"
    if [[ "$(git rev-parse HEAD)" != "$(git rev-parse "origin/$RELEASE_BRANCH")" ]]; then
        echo "error: $RELEASE_BRANCH does not match origin. Pull or push first." >&2; exit 1
    fi
    if git ls-remote --exit-code --tags origin "refs/tags/v$VERSION" >/dev/null 2>&1 \
        || gh release view "v$VERSION" --repo "$GITHUB_REPO" >/dev/null 2>&1; then
        echo "error: v$VERSION is already released. Pick a higher version." >&2; exit 1
    fi
fi

# The notes for this version: its `## v<version>` section in CHANGELOG.md, up to the next one.
mkdir -p .build
NOTES_MD=".build/release-notes.md"
awk -v header="## v$VERSION" '
    $0 == header { capture = 1; next }
    capture && /^## v[0-9]/ { exit }
    capture { print }
' CHANGELOG.md > "$NOTES_MD"
if [[ $NOTARIZE == 1 ]] && ! grep -q '[^[:space:]]' "$NOTES_MD"; then
    echo "error: CHANGELOG.md has no '## v$VERSION' section. Write one first." >&2; exit 1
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
# Sparkle compares this number, not the version, to decide whether a release is newer.
BUILD="$(git rev-list --count HEAD)"
BANNERAMA_VERSION="$VERSION" BANNERAMA_BUILD="$BUILD" BANNERAMA_UNIVERSAL=1 BANNERAMA_UPDATES=1 Tools/bundle.sh

echo "→ Signing the app"
# Sparkle's helpers arrive signed by the Sparkle project, which Apple's notary turns down.
# Each is signed again with our certificate, innermost first, and the app last.
SPARKLE="$APP_PATH/Contents/Frameworks/Sparkle.framework"
for helper in \
    "$SPARKLE/Versions/B/XPCServices/Downloader.xpc" \
    "$SPARKLE/Versions/B/XPCServices/Installer.xpc" \
    "$SPARKLE/Versions/B/Updater.app" \
    "$SPARKLE/Versions/B/Autoupdate" \
    "$SPARKLE"; do
    [[ -e "$helper" ]] || { echo "error: $helper is missing; has Sparkle's layout changed?" >&2; exit 1; }
    codesign --force --sign "$SIGN_IDENTITY" --timestamp --options runtime "$helper"
done
# The thumbnail extension, which draws banner files' icons in Finder, keeps the sandbox it needs.
THUMBNAIL="$APP_PATH/Contents/PlugIns/BanneramaThumbnail.appex"
[[ -e "$THUMBNAIL" ]] || { echo "error: $THUMBNAIL is missing" >&2; exit 1; }
codesign --force --sign "$SIGN_IDENTITY" --timestamp --options runtime \
    --entitlements Thumbnail/Thumbnail.entitlements "$THUMBNAIL"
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

echo "→ Signing the DMG for Sparkle"
SIGN_UPDATE=".build/artifacts/sparkle/Sparkle/bin/sign_update"     # comes with the Sparkle package
if [[ -n "${SPARKLE_PRIVATE_KEY_PATH:-}" ]]; then
    SIGN_OUTPUT="$("$SIGN_UPDATE" -f "$SPARKLE_PRIVATE_KEY_PATH" "$DMG_PATH")"
else
    SIGN_OUTPUT="$("$SIGN_UPDATE" "$DMG_PATH")"
fi
ED_SIGNATURE="$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' <<<"$SIGN_OUTPUT")"
[[ -n "$ED_SIGNATURE" ]] || { echo "error: sign_update gave no signature: $SIGN_OUTPUT" >&2; exit 1; }

# From here on the release is public.
echo "→ Creating the GitHub release"
gh release create "v$VERSION" "$DMG_PATH" \
    --repo "$GITHUB_REPO" \
    --target "$(git rev-parse HEAD)" \
    --title "v$VERSION" \
    --notes-file "$NOTES_MD"

echo "→ Adding it to appcast.xml on gh-pages"
NOTES_HTML=".build/release-notes.html"
python3 Tools/md_to_release_notes.py --title "$APP_NAME $VERSION" < "$NOTES_MD" > "$NOTES_HTML"
PAGES=".build/gh-pages"
rm -rf "$PAGES"
REMOTE="$(git remote get-url origin)"
if git ls-remote --exit-code --heads origin gh-pages >/dev/null 2>&1; then
    git clone --quiet --depth 1 --branch gh-pages "$REMOTE" "$PAGES"
else
    # The first release: gh-pages starts as an empty branch holding only the appcast.
    git init --quiet --initial-branch gh-pages "$PAGES"
    git -C "$PAGES" remote add origin "$REMOTE"
fi
python3 Tools/update_appcast.py \
    --appcast "$PAGES/appcast.xml" \
    --version "$VERSION" \
    --build "$BUILD" \
    --min-system "$MIN_SYSTEM" \
    --url "https://github.com/$GITHUB_REPO/releases/download/v$VERSION/$APP_NAME.dmg" \
    --length "$(stat -f%z "$DMG_PATH")" \
    --signature "$ED_SIGNATURE" \
    --notes-html "$NOTES_HTML"
git -C "$PAGES" add appcast.xml
git -C "$PAGES" commit --quiet -m "$APP_NAME $VERSION"
git -C "$PAGES" push --quiet origin gh-pages

echo "✅ Released $APP_NAME $VERSION"
echo "   DMG:    $DMG_PATH"
echo "   GitHub: https://github.com/$GITHUB_REPO/releases/tag/v$VERSION"
