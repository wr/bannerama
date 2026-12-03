#!/bin/sh
# Builds Bannerama.app in .build, with the icon from Icon/Bannerama.icon (an Icon Composer file).
# `swift run Bannerama` still works, but only an app bundle can carry the icon.
# Run from the package folder:  Tools/bundle.sh   then   open .build/Bannerama.app
set -e
cd "$(dirname "$0")/.."
swift build -c release
app=.build/Bannerama.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Bannerama "$app/Contents/MacOS/Bannerama"
xcrun actool Icon/Bannerama.icon --compile "$app/Contents/Resources" --app-icon Bannerama \
    --platform macosx --minimum-deployment-target 26.0 \
    --output-partial-info-plist .build/icon-info.plist --output-format human-readable-text >/dev/null
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Bannerama</string>
    <key>CFBundleExecutable</key><string>Bannerama</string>
    <key>CFBundleIdentifier</key><string>ee.wells.bannerama</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleIconName</key><string>Bannerama</string>
    <key>CFBundleIconFile</key><string>Bannerama</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
echo "built $app"
