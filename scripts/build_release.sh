#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/BattWatch.app"
OUT_DIR="$ROOT/build/release"
WORK_DIR="$ROOT/build/release_work"

if [[ "${1:-}" != "--skip-build" ]]; then
  bash "$ROOT/build_app.sh"
fi

if [[ ! -d "$APP" ]]; then
  echo "Missing $APP — run build_app.sh first." >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ARCHS="$(lipo -archs "$APP/Contents/MacOS/BattWatch" 2>/dev/null || uname -m)"
if [[ "$ARCHS" == *"x86_64"* && "$ARCHS" == *"arm64"* ]]; then
  ARCH="universal"
else
  ARCH="$(uname -m)"
fi
BASENAME="BattWatch-${VERSION}-macOS-${ARCH}"

rm -rf "$OUT_DIR" "$WORK_DIR"
mkdir -p "$OUT_DIR" "$WORK_DIR/dmg" "$WORK_DIR/pkg_scripts"

# 1. Build DMG (drag-and-drop installer)
echo "Building ${BASENAME}.dmg..."
cp -R "$APP" "$WORK_DIR/dmg/BattWatch.app"
ln -s /Applications "$WORK_DIR/dmg/Applications"

DMG_OUT="$OUT_DIR/${BASENAME}.dmg"
hdiutil create \
  -volname "BattWatch ${VERSION}" \
  -srcfolder "$WORK_DIR/dmg" \
  -ov \
  -format UDZO \
  "$DMG_OUT"

# 2. Build non-relocatable PKG (one-click installer + auto-launch)
echo "Building ${BASENAME}.pkg..."
COMPONENT_PLIST="$WORK_DIR/component.plist"
cat > "$COMPONENT_PLIST" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array>
  <dict>
    <key>BundleHasStrictIdentifier</key>
    <true/>
    <key>BundleIsRelocatable</key>
    <false/>
    <key>BundleIsVersionChecked</key>
    <true/>
    <key>BundleOverwriteAction</key>
    <string>upgrade</string>
    <key>RootRelativeBundlePath</key>
    <string>BattWatch.app</string>
  </dict>
</array>
</plist>
EOF

cat > "$WORK_DIR/pkg_scripts/preinstall" << 'EOF'
#!/bin/bash
pkill -x BattWatch 2>/dev/null || true
exit 0
EOF
chmod +x "$WORK_DIR/pkg_scripts/preinstall"

cat > "$WORK_DIR/pkg_scripts/postinstall" << 'EOF'
#!/bin/bash
CONSOLE_USER="$(stat -f '%Su' /dev/console 2>/dev/null || true)"
if [ -n "$CONSOLE_USER" ] && [ "$CONSOLE_USER" != "root" ]; then
  USER_UID="$(id -u "$CONSOLE_USER" 2>/dev/null || true)"
  if [ -n "$USER_UID" ]; then
    sleep 0.4
    launchctl asuser "$USER_UID" open -a /Applications/BattWatch.app 2>/dev/null || true
  fi
fi
exit 0
EOF
chmod +x "$WORK_DIR/pkg_scripts/postinstall"

mkdir -p "$WORK_DIR/pkg_root"
cp -R "$APP" "$WORK_DIR/pkg_root/BattWatch.app"

PKG_OUT="$OUT_DIR/${BASENAME}.pkg"
pkgbuild \
  --root "$WORK_DIR/pkg_root" \
  --component-plist "$COMPONENT_PLIST" \
  --install-location /Applications \
  --scripts "$WORK_DIR/pkg_scripts" \
  --identifier "local.battwatch.app" \
  --version "$VERSION" \
  "$PKG_OUT"

rm -rf "$WORK_DIR"

echo ""
echo "Release artifacts ready:"
ls -lh "$OUT_DIR"
