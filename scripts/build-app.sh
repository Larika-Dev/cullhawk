#!/bin/sh
# Builds Cullhawk.app into .build/app. Needs only the Command Line Tools.
# Usage: scripts/build-app.sh [--open]
set -e
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/.*static let number = "\(.*\)".*/\1/p' Sources/CullhawkCore/Version.swift)
APP=.build/app/Cullhawk.app
WORK=.build/app-work

swift build -c release --product CullhawkApp
BIN="$(swift build -c release --show-bin-path)/CullhawkApp"

rm -rf "$APP" "$WORK"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK"
cp "$BIN" "$APP/Contents/MacOS/Cullhawk"

swift scripts/make-icon.swift "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
# Roboto Condensed and its licence (SIL OFL 1.1), registered by the app at launch.
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Cullhawk</string>
    <key>CFBundleDisplayName</key><string>Cullhawk</string>
    <key>CFBundleIdentifier</key><string>app.cullhawk.Cullhawk</string>
    <key>CFBundleExecutable</key><string>Cullhawk</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Larika-Dev. Free for personal and commercial use.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Folder of Photos</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>None</string>
            <key>LSItemContentTypes</key><array><string>public.folder</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS will run it locally. Distribution needs a
# Developer ID signature and notarization instead.
codesign --force --sign - "$APP"
rm -rf "$WORK"
echo "Built $APP"

if [ "$1" = "--open" ]; then open "$APP"; fi
