#!/bin/bash
# Builds FontAutoInstaller.app with the free Xcode Command Line Tools (xcode-select --install).
# No Xcode project, no packages. Output: mac/build/FontAutoInstaller.app (Apple Silicon + Intel).
set -euo pipefail
cd "$(dirname "$0")"

OUT=build
APP="$OUT/FontAutoInstaller.app"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -sdk "$SDK" -target "$ARCH-apple-macos13.0" \
    Sources/*.swift -o "$OUT/FontAutoInstaller-$ARCH"
done
lipo -create -output "$APP/Contents/MacOS/FontAutoInstaller" "$OUT/FontAutoInstaller-arm64" "$OUT/FontAutoInstaller-x86_64"
rm "$OUT"/FontAutoInstaller-arm64 "$OUT"/FontAutoInstaller-x86_64
cp Info.plist "$APP/Contents/Info.plist"

# App icon: every size macOS wants, made from the 1024 px master (source: Resources/icon.html).
ICONSET="$OUT/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET" "$APP/Contents/Resources"
for S in 16 32 128 256 512; do
  sips -z $S $S Resources/AppIcon-1024.png --out "$ICONSET/icon_${S}x${S}.png" >/dev/null
  sips -z $((S*2)) $((S*2)) Resources/AppIcon-1024.png --out "$ICONSET/icon_${S}x${S}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

# Ad-hoc signature: free, lets macOS run it locally. Not notarized (that needs a paid Apple account).
codesign --force --deep -s - "$APP"
echo "Built $APP"
