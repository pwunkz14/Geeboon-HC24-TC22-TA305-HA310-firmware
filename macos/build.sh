#!/bin/bash
# Build universal (arm64 + x86_64) GBN Maker.app, ad-hoc signed. Run from this directory.
set -euo pipefail
cd "$(dirname "$0")"
APP="GBN Maker.app"
SRC="Sources/GBNCore.swift Sources/ImageTools.swift Sources/main.swift"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# macOS 13.0: older targets need Swift compat libs that Command Line Tools ship for arm64 only.
for arch in arm64 x86_64; do
  /usr/bin/swiftc -O -target "$arch-apple-macos13.0" $SRC -o "$T/gbnmaker-$arch"
done
lipo -create "$T/gbnmaker-arm64" "$T/gbnmaker-x86_64" -output "$APP/Contents/MacOS/gbnmaker"
cp Sources/help.png Sources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>GBN Maker</string>
<key>CFBundleDisplayName</key><string>GBN Maker</string>
<key>CFBundleIdentifier</key><string>local.gbnmaker.mac</string>
<key>CFBundleExecutable</key><string>gbnmaker</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "built $APP: $(lipo -archs "$APP/Contents/MacOS/gbnmaker")"
