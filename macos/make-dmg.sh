#!/bin/bash
# Build GBN-Maker.dmg (universal app + /Applications shortcut). Run ./build.sh first or let this do it.
set -euo pipefail
cd "$(dirname "$0")"
[ -d "GBN Maker.app" ] || ./build.sh
VOL="GBN Maker"; OUT="GBN-Maker.dmg"
S="$(mktemp -d)"; trap 'rm -rf "$S"' EXIT
cp -R "GBN Maker.app" "$S/"
ln -s /Applications "$S/Applications"
rm -f "$OUT"
hdiutil create -quiet -volname "$VOL" -srcfolder "$S" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$OUT"
hdiutil verify -quiet "$OUT"
echo "built $OUT ($(du -h "$OUT" | cut -f1)); sha256 $(shasum -a 256 "$OUT" | cut -d' ' -f1)"
