#!/bin/sh
# Builds Bannerama.app in .build, with the icon from Icon/Bannerama.icon (an Icon Composer file),
# the bitmap fonts from Fonts/homage.json and the thumbnail extension from Thumbnail/ inside it.
# The app is not signed: Tools/release.sh does that. Only the extension is, for this Mac alone,
# because the Mac runs no extension without a signature. `swift run Bannerama` still works, but
# only an app bundle can carry the icon and draw banner files' icons in Finder.
# Run from the package folder:  Tools/bundle.sh   then   open .build/Bannerama.app
#
# Optional settings, which Tools/release.sh fills in:
#   BANNERAMA_VERSION    the version people see (default 1.0)
#   BANNERAMA_BUILD      the build number (default 1)
#   BANNERAMA_UNIVERSAL  set to 1 to build for both Apple silicon and Intel Macs
#   BANNERAMA_UPDATES    set to 1 to turn the updater on: the app then checks the appcast (the
#                        list of releases) for a newer version. Off by default, so a build
#                        made here is never offered the released app in its place.
#   BANNERAMA_APPSTORE   set to 1 to build for the Mac App Store: without Sparkle, the updater,
#                        because the store updates the app, and signed with the app sandbox
#                        (Tools/AppStore.entitlements), which the store requires. The signature
#                        is an ad hoc one, good for trying the app on this Mac only, unless
#                        BANNERAMA_SIGN_IDENTITY names a certificate to sign with.
# For a build to send to the store, with BANNERAMA_APPSTORE=1, set all three:
#   BANNERAMA_SIGN_IDENTITY       the certificate that signs the app: "Apple Distribution"
#   BANNERAMA_PROFILE             the provisioning profile, the file from Apple that ties the
#                                 app to the developer account. It goes inside the app.
#   BANNERAMA_INSTALLER_IDENTITY  the certificate that signs the installer package:
#                                 "3rd Party Mac Developer Installer". The package, which is
#                                 what the store takes, is then .build/Bannerama.pkg.
# and, for TestFlight, the thumbnail extension's own profile, for ee.wells.bannerama.thumbnail:
#   BANNERAMA_THUMBNAIL_PROFILE
set -e
cd "$(dirname "$0")/.."
version="${BANNERAMA_VERSION:-1.0}"
build="${BANNERAMA_BUILD:-1}"
if [ "${BANNERAMA_UNIVERSAL:-}" = 1 ]; then
    set -- -c release --arch arm64 --arch x86_64
    archs="arm64 x86_64"
else
    set -- -c release
    archs="$(uname -m)"
fi
appstore="${BANNERAMA_APPSTORE:-}"
if [ "$appstore" = 1 ]; then
    export BANNERAMA_APPSTORE                        # Package.swift reads it and leaves Sparkle out
    if [ "${BANNERAMA_UPDATES:-}" = 1 ]; then
        echo "BANNERAMA_UPDATES and BANNERAMA_APPSTORE cannot both be set: the App Store build has no updater" >&2
        exit 1
    fi
else
    unset BANNERAMA_APPSTORE
fi
swift build "$@"
bin="$(swift build "$@" --show-bin-path)"
app=.build/Bannerama.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Bannerama" "$app/Contents/MacOS/Bannerama"
cp Fonts/homage.json "$app/Contents/Resources/homage.json"
# the privacy manifest, the same file the iPhone app carries
cp iOS/PrivacyInfo.xcprivacy "$app/Contents/Resources/PrivacyInfo.xcprivacy"
# Sparkle, the updater. SwiftPM builds it next to the binary; the app looks in Contents/Frameworks.
# An App Store build has none.
if [ "$appstore" != 1 ]; then
    mkdir -p "$app/Contents/Frameworks"
    ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
fi
updates=""
if [ "${BANNERAMA_UPDATES:-}" = 1 ]; then
    # SUPublicEDKey is the public half of the key Tools/release.sh signs each DMG with; Sparkle
    # refuses an update that is not signed by it. The private half stays in the login keychain.
    updates="    <key>SUFeedURL</key><string>https://raw.githubusercontent.com/wr/bannerama/gh-pages/appcast.xml</string>
    <key>SUPublicEDKey</key><string>NUW/cpxaKEqfwn2Uca4Zz9n01EmxhN0RRwhdma8GIuM=</string>"
fi
# The thumbnail extension, which draws each banner file's icon in Finder: the picture inside the
# file. It is not part of the Swift package: it is one file, built here for each kind of Mac
# and put inside the app. An extension starts in the system's NSExtensionMain, not a main of its own.
appex="$app/Contents/PlugIns/BanneramaThumbnail.appex"
mkdir -p "$appex/Contents/MacOS"
for arch in $archs; do
    xcrun swiftc -O -parse-as-library -application-extension -module-name BanneramaThumbnail \
        -target "$arch-apple-macos26.0" Thumbnail/ThumbnailProvider.swift \
        -Xlinker -application_extension -Xlinker -e -Xlinker _NSExtensionMain \
        -o ".build/BanneramaThumbnail-$arch"
done
lipo -create $(for arch in $archs; do echo ".build/BanneramaThumbnail-$arch"; done) \
    -output "$appex/Contents/MacOS/BanneramaThumbnail"
# Thumbnail/Info.plist says what it draws; the rest is what every bundle says about itself
cp Thumbnail/Info.plist "$appex/Contents/Info.plist"
/usr/libexec/PlistBuddy \
    -c "Add :CFBundleName string BanneramaThumbnail" \
    -c "Add :CFBundleDisplayName string Bannerama" \
    -c "Add :CFBundleExecutable string BanneramaThumbnail" \
    -c "Add :CFBundleIdentifier string ee.wells.bannerama.thumbnail" \
    -c "Add :CFBundlePackageType string XPC!" \
    -c "Add :CFBundleInfoDictionaryVersion string 6.0" \
    -c "Add :CFBundleShortVersionString string $version" \
    -c "Add :CFBundleVersion string $build" \
    -c "Add :LSMinimumSystemVersion string 26.0" \
    "$appex/Contents/Info.plist" >/dev/null
xcrun actool Icon/Bannerama.icon --compile "$app/Contents/Resources" --app-icon Bannerama \
    --platform macosx --minimum-deployment-target 26.0 \
    --output-partial-info-plist .build/icon-info.plist --output-format human-readable-text >/dev/null
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Bannerama</string>
    <key>CFBundleExecutable</key><string>Bannerama</string>
    <key>CFBundleIdentifier</key><string>ee.wells.bannerama</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$build</string>
    <key>CFBundleIconName</key><string>Bannerama</string>
    <key>CFBundleIconFile</key><string>Bannerama</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.graphics-design</string>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Wells Riley. GPL-3.0-or-later.</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleDocumentTypes</key>
    <array><dict>
        <key>CFBundleTypeName</key><string>Bannerama Banner</string>
        <key>CFBundleTypeRole</key><string>Editor</string>
        <key>LSHandlerRank</key><string>Owner</string>
        <key>LSItemContentTypes</key><array><string>ee.wells.bannerama.banner</string></array>
    </dict></array>
    <key>UTExportedTypeDeclarations</key>
    <array><dict>
        <key>UTTypeIdentifier</key><string>ee.wells.bannerama.banner</string>
        <key>UTTypeDescription</key><string>Bannerama Banner</string>
        <key>UTTypeConformsTo</key><array><string>public.png</string></array>
        <key>UTTypeTagSpecification</key><dict>
            <key>public.filename-extension</key><array><string>bannerama</string></array>
        </dict>
    </dict></array>
    <key>NSBluetoothAlwaysUsageDescription</key><string>Bannerama uses Bluetooth to find your receipt printer and print banners on it.</string>
    <key>ITSAppUsesNonExemptEncryption</key><false/>
$updates
</dict>
</plist>
PLIST
if [ "$appstore" = 1 ]; then
    entitlements=Tools/AppStore.entitlements
    if [ -n "${BANNERAMA_PROFILE:-}" ]; then
        # The store wants the profile inside the app, and the app's signature to name the same
        # app and team as the profile does.
        cp "$BANNERAMA_PROFILE" "$app/Contents/embedded.provisionprofile"
        security cms -D -i "$BANNERAMA_PROFILE" > .build/profile.plist
        team="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' .build/profile.plist)"
        entitlements=.build/AppStore.entitlements
        cp Tools/AppStore.entitlements "$entitlements"
        /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $team.ee.wells.bannerama" \
            -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
    fi
    # The thumbnail extension takes a profile of its own, for its own identifier. The store
    # takes it without one, but TestFlight does not.
    thumbnail_entitlements=Thumbnail/Thumbnail.entitlements
    if [ -n "${BANNERAMA_THUMBNAIL_PROFILE:-}" ]; then
        cp "$BANNERAMA_THUMBNAIL_PROFILE" "$appex/Contents/embedded.provisionprofile"
        security cms -D -i "$BANNERAMA_THUMBNAIL_PROFILE" > .build/thumbnail-profile.plist
        team="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' .build/thumbnail-profile.plist)"
        thumbnail_entitlements=.build/Thumbnail.entitlements
        cp Thumbnail/Thumbnail.entitlements "$thumbnail_entitlements"
        /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $team.ee.wells.bannerama.thumbnail" \
            -c "Add :com.apple.developer.team-identifier string $team" "$thumbnail_entitlements"
    fi
    # A file downloaded in a browser, as the profile is, carries the quarantine mark, and cp
    # copies the mark along. The store turns away a package with it inside, so clear it.
    xattr -cr "$app"
    # the extension first: signing the app seals what is inside it
    codesign --force --options runtime --entitlements "$thumbnail_entitlements" \
        --sign "${BANNERAMA_SIGN_IDENTITY:--}" "$appex"
    codesign --force --options runtime --entitlements "$entitlements" \
        --sign "${BANNERAMA_SIGN_IDENTITY:--}" "$app"
    echo "built $app for the Mac App Store"
    if [ -n "${BANNERAMA_INSTALLER_IDENTITY:-}" ]; then
        if [ -z "${BANNERAMA_PROFILE:-}" ] || [ -z "${BANNERAMA_SIGN_IDENTITY:-}" ]; then
            echo "the installer package also needs BANNERAMA_PROFILE and BANNERAMA_SIGN_IDENTITY" >&2
            exit 1
        fi
        rm -f .build/Bannerama.pkg
        productbuild --component "$app" /Applications --sign "$BANNERAMA_INSTALLER_IDENTITY" .build/Bannerama.pkg
        echo "built .build/Bannerama.pkg, the package to send to the store"
    fi
else
    # Signed for this Mac alone, in the sandbox, without which the Mac will not run an
    # extension. Tools/release.sh signs it again with the Developer ID certificate.
    codesign --force --entitlements Thumbnail/Thumbnail.entitlements --sign - "$appex"
    echo "built $app"
fi
