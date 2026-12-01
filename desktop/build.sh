#!/bin/sh
# Builds OrbCrew.app (floating desktop mascots) into ./build. Requires Xcode command-line tools.
set -e
cd "$(dirname "$0")"
APP="build/OrbCrew.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Orb Crew</string>
  <key>CFBundleDisplayName</key><string>Orb Crew</string>
  <key>CFBundleIdentifier</key><string>io.github.design-agents.orbcrew</string>
  <key>CFBundleExecutable</key><string>OrbCrew</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
swiftc -O -swift-version 5 main.swift -o "$APP/Contents/MacOS/OrbCrew" -framework Cocoa -framework WebKit
cp mascot.html crew.json orbcrew-hook.py "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
