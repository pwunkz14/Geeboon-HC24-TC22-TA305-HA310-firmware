#!/bin/bash
# Build native arm64 GBN Maker.app (ad-hoc signed). Run from this directory.
set -euo pipefail
APP="GBN Maker.app"
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
/usr/bin/swiftc -O -target arm64-apple-macos12.0 Sources/GBNCore.swift Sources/ImageTools.swift Sources/main.swift -o "$APP/Contents/MacOS/gbnmaker"
cp Sources/help.png "$APP/Contents/Resources/help.png"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>GBN Maker</string>
<key>CFBundleIdentifier</key><string>local.gbnmaker.mac</string>
<key>CFBundleExecutable</key><string>gbnmaker</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
echo built "$APP"
