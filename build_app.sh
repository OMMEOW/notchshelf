#!/bin/sh
# Builds NotchShelf.app and installs it to /Applications.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/NotchShelf.app
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/release/NotchShelf $APP/Contents/MacOS/
cp AppIcon.icns $APP/Contents/Resources/
cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
 <key>CFBundleIdentifier</key><string>com.notchshelf.app</string>
 <key>CFBundleName</key><string>NotchShelf</string>
 <key>CFBundleExecutable</key><string>NotchShelf</string>
 <key>CFBundleIconFile</key><string>AppIcon</string>
 <key>CFBundlePackageType</key><string>APPL</string>
 <key>CFBundleShortVersionString</key><string>1.0</string>
 <key>CFBundleVersion</key><string>1</string>
 <key>LSMinimumSystemVersion</key><string>13.0</string>
 <key>LSUIElement</key><true/>
 <key>NSHighResolutionCapable</key><true/>
 <key>NSAppleEventsUsageDescription</key><string>NotchShelf reads and controls Spotify and Music (track, artwork, play/pause).</string>
</dict></plist>
PL
# ad-hoc signature with a FIXED designated requirement, so macOS permissions survive rebuilds
codesign --force --sign - -r='designated => identifier "com.notchshelf.app"' $APP
rm -rf /Applications/NotchShelf.app && cp -R $APP /Applications/
echo "Installed /Applications/NotchShelf.app"
