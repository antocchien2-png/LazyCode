#!/bin/bash
# Builds build/LazyCode.app (release). Usage: scripts/build-app.sh [--install]
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/LazyCode.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/LazyCode "$APP/Contents/MacOS/LazyCode"
cp -R .build/release/*.bundle "$APP/Contents/Resources/" 2>/dev/null || true

ICONSET=build/AppIcon.iconset
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  .build/release/LazyCode --render-icon "$ICONSET/icon_${s}x${s}.png" $s
  .build/release/LazyCode --render-icon "$ICONSET/icon_${s}x${s}@2x.png" $((s * 2))
done
iconutil -c icns "$ICONSET" -o build/AppIcon.icns
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Lazy Code</string>
  <key>CFBundleDisplayName</key><string>Lazy Code</string>
  <key>CFBundleIdentifier</key><string>dev.lazycode.app</string>
  <key>CFBundleExecutable</key><string>LazyCode</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
chmod -R u+w "$APP"
xattr -cr "$APP"
codesign --force --deep -s - "$APP" >/dev/null
echo "Built $APP"
if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/LazyCode.app"
  cp -R "$APP" /Applications/
  echo "Installed /Applications/LazyCode.app"
fi
