#!/bin/bash
# Builds an arm64 Release app, verifies its signature and packages it into dist/.
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate >/dev/null
fi

xcodebuild \
  -project Retilium.xcodeproj \
  -scheme Retilium \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY=- \
  build

APP_SRC="build/DerivedData/Build/Products/Release/Retilium.app"
APP_DST="dist/Retilium.app"
rm -rf "$APP_DST"
mkdir -p dist
cp -R "$APP_SRC" "$APP_DST"
codesign --force --deep --sign - "$APP_DST"
codesign --verify --deep --strict --verbose=2 "$APP_DST"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_DST/Contents/Info.plist")
ZIP="dist/Retilium-${VERSION}-arm64.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP_DST" "$ZIP"
echo "Packaged $APP_DST and $ZIP"
lipo -info "$APP_DST/Contents/MacOS/Retilium"
