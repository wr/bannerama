#!/bin/sh
# Builds Bannerama.app in .build, with the icon from Icon/Bannerama.icon (an Icon Composer file)
# and the bitmap fonts from Fonts/apple.json inside it. The app is not signed: Tools/release.sh
# does that. `swift run Bannerama` still works, but only an app bundle can carry the icon.
# Run from the package folder:  Tools/bundle.sh   then   open .build/Bannerama.app
#
# Optional settings, which Tools/release.sh fills in:
#   BANNERAMA_VERSION    the version people see (default 0.1)
#   BANNERAMA_BUILD      the build number (default 1)
#   BANNERAMA_UNIVERSAL  set to 1 to build for both Apple silicon and Intel Macs
set -e
cd "$(dirname "$0")/.."
version="${BANNERAMA_VERSION:-0.1}"
build="${BANNERAMA_BUILD:-1}"
if [ "${BANNERAMA_UNIVERSAL:-}" = 1 ]; then
    set -- -c release --arch arm64 --arch x86_64
else
    set -- -c release
fi
swift build "$@"
bin="$(swift build "$@" --show-bin-path)"
app=.build/Bannerama.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Bannerama" "$app/Contents/MacOS/Bannerama"
cp Fonts/apple.json "$app/Contents/Resources/apple.json"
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
</dict>
</plist>
PLIST
echo "built $app"
