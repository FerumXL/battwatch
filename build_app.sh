#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/build/BattWatch.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
BIN_X86="$ROOT/build/BattWatch-x86_64"
BIN_ARM="$ROOT/build/BattWatch-arm64"
MIN_MACOS="12.0"
VERSION="1.7.0"

rm -rf "$APP" "$BIN_X86" "$BIN_ARM"
mkdir -p "$MACOS" "$RESOURCES"

echo "Generating AppIcon.icns..."
swift "$ROOT/scripts/generate_icon.swift" "$RESOURCES/AppIcon.icns"

SRC=(
  "$ROOT/Sources/BatteryMonitor.swift"
  "$ROOT/Sources/Localization.swift"
  "$ROOT/Sources/UpdateChecker.swift"
  "$ROOT/Sources/ProcessMonitor.swift"
  "$ROOT/App/PowerGraphView.swift"
  "$ROOT/App/PopoverViewController.swift"
  "$ROOT/App/main.swift"
)
FRAMEWORKS=(-framework AppKit -framework IOKit -framework Foundation)

echo "Compiling x86_64 (macOS ${MIN_MACOS}+)..."
swiftc -target "x86_64-apple-macos${MIN_MACOS}" "${SRC[@]}" "${FRAMEWORKS[@]}" -o "$BIN_X86"

echo "Compiling arm64 (macOS ${MIN_MACOS}+)..."
swiftc -target "arm64-apple-macos${MIN_MACOS}" "${SRC[@]}" "${FRAMEWORKS[@]}" -o "$BIN_ARM"

echo "Creating Universal binary..."
lipo -create -output "$MACOS/BattWatch" "$BIN_X86" "$BIN_ARM"
rm -f "$BIN_X86" "$BIN_ARM"
lipo -info "$MACOS/BattWatch"

cat > "$CONTENTS/Info.plist" << EOF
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
    <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP"
echo "Built & signed Universal app (macOS ${MIN_MACOS}+): $APP"
