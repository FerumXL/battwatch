#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/build/BattWatch.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP"
mkdir -p "$MACOS" "$RESOURCES"

echo "Generating AppIcon.icns..."
swift "$ROOT/scripts/generate_icon.swift" "$RESOURCES/AppIcon.icns"

echo "Compiling BattWatch.app..."
swiftc \
  "$ROOT/Sources/BatteryMonitor.swift" \
  "$ROOT/Sources/Localization.swift" \
  "$ROOT/Sources/UpdateChecker.swift" \
  "$ROOT/App/PowerGraphView.swift" \
  "$ROOT/App/PopoverViewController.swift" \
  "$ROOT/App/main.swift" \
  -framework AppKit \
  -framework IOKit \
  -framework Foundation \
  -o "$MACOS/BattWatch"

cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>BattWatch</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>local.battwatch.app</string>
    <key>CFBundleName</key>
    <string>BattWatch</string>
    <key>CFBundleDisplayName</key>
    <string>BattWatch</string>
    <key>CFBundleVersion</key>
    <string>1.2.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.2.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP"
echo "Built & signed: $APP"
