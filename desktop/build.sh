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
  <key>LSUIElement</key><false/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
swiftc -O -swift-version 5 main.swift Agents.swift Editor.swift -o "$APP/Contents/MacOS/OrbCrew" -framework Cocoa -framework WebKit
cp mascot.html crew.json orbcrew-hook.py "$APP/Contents/Resources/"
# Dock icon
rm -rf build/AppIcon.iconset
swift icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
# editor.html shares the character renderer with mascot.html
sed -n '/---------- color helpers/,/---------- desktop behaviour/p' mascot.html | sed '$d' > build/renderer.js
awk 'FNR==NR { r = r $0 "\n"; next } /\/\*__RENDERER__\*\// { printf "%s", r; next } { print }' build/renderer.js editor.html > "$APP/Contents/Resources/editor.html"
# team agent sources, used when ~/design-agents is not cloned
mkdir -p "$APP/Contents/Resources/agents"
cp ../agents/*.md "$APP/Contents/Resources/agents/"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
