#!/bin/bash
# Builds dist/MacBook Lively.app. Pass --universal to include Intel Macs.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-1.2.0}"
ARCHS=()
[[ "${1:-}" == "--universal" ]] && ARCHS=(--arch arm64 --arch x86_64)

swift build -c release --product MacBookLively ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release --product MacBookLively ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

# Assembled and signed outside the project: Finder tags bundles on the Desktop, and codesign rejects those tags.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/MacBook Lively.app"
OUT="dist/MacBook Lively.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MacBookLively" "$APP/Contents/MacOS/MacBookLively"
cp -R Resources/Wallpapers "$APP/Contents/Resources/Wallpapers"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>MacBook Lively</string>
<key>CFBundleDisplayName</key><string>MacBook Lively</string>
<key>CFBundleIdentifier</key><string>io.github.mwerrtt.macbook-lively</string>
<key>CFBundleExecutable</key><string>MacBookLively</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>tr</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
mkdir -p dist
rm -rf "$OUT"
ditto "$APP" "$OUT"
echo "Built $OUT"

# Release archive. Without the extra attributes, every unzip tool keeps the signature intact.
if [[ "${1:-}" == "--universal" ]]; then
  ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "dist/MacBook-Lively-$VERSION.zip"
  echo "Packed dist/MacBook-Lively-$VERSION.zip"
fi
