#!/bin/sh
# Builds Swirl in release mode and wraps it in Swirl.app, next to this package.
# Usage: Scripts/make-app.sh   (run from the Client folder)
set -e

cd "$(dirname "$0")/.."
swift build -c release --product Swirl

APP="Swirl.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Swirl" "$APP/Contents/MacOS/Swirl"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Swirl</string>
    <key>CFBundleDisplayName</key>
    <string>Swirl</string>
    <key>CFBundleIdentifier</key>
    <string>com.swirl.client</string>
    <key>CFBundleExecutable</key>
    <string>Swirl</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.social-networking</string>
</dict>
</plist>
PLIST

# Ad-hoc signature so Gatekeeper lets it run locally on Apple silicon.
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $(pwd)/$APP"
