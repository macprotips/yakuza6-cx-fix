#!/bin/zsh
set -euo pipefail
SOURCE_DIR="${0:A:h}"
OUTPUT_DIR="${SOURCE_DIR:h}"
APP="$OUTPUT_DIR/Yakuza 6 CX Fix.app"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp/}yakuza6fix-build.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT
SDK="$(xcrun --sdk macosx --show-sdk-path)"
MINGW="$(command -v x86_64-w64-mingw32-gcc)"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
"$MINGW" -shared -O2 -static-libgcc "$SOURCE_DIR/Resources/y6-texture-fix.c" -o "$APP/Contents/Resources/dinput8.dll"
for ARCH in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -O -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macos13.0" \
    "$SOURCE_DIR"/Sources/*.swift -o "$BUILD_DIR/Yakuza6Fix-$ARCH"
done
lipo -create "$BUILD_DIR/Yakuza6Fix-arm64" "$BUILD_DIR/Yakuza6Fix-x86_64" -output "$APP/Contents/MacOS/Yakuza6Fix"
cp "$SOURCE_DIR/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "$SOURCE_DIR/Resources/AppIcon.icns" ]]; then
  cp "$SOURCE_DIR/Resources/AppIcon.icns" "$APP/Contents/Resources/FighterIcon.icns"
  rm -f "$APP/Contents/Resources/AppIcon.icns"
fi
codesign --force --deep --sign - "$APP"
print "Built $APP"
