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

# Ad-hoc signature: free, lets macOS run it locally. Not notarized (that needs a paid Apple account).
codesign --force --deep -s - "$APP"
echo "Built $APP"
