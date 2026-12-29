#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$ROOT/build"
MIN_MACOS="12.0"

echo "Compiling battwatch-cli (Universal, macOS ${MIN_MACOS}+)..."
swiftc -target "x86_64-apple-macos${MIN_MACOS}" \
  "$ROOT/Sources/BatteryMonitor.swift" \
  "$ROOT/CLI/main.swift" \
  -framework IOKit \
  -framework Foundation \
  -o "$ROOT/build/battwatch-cli-x86_64"

swiftc -target "arm64-apple-macos${MIN_MACOS}" \
  "$ROOT/Sources/BatteryMonitor.swift" \
  "$ROOT/CLI/main.swift" \
  -framework IOKit \
  -framework Foundation \
  -o "$ROOT/build/battwatch-cli-arm64"

lipo -create -output "$ROOT/build/battwatch-cli" \
  "$ROOT/build/battwatch-cli-x86_64" \
  "$ROOT/build/battwatch-cli-arm64"
rm -f "$ROOT/build/battwatch-cli-x86_64" "$ROOT/build/battwatch-cli-arm64"
lipo -info "$ROOT/build/battwatch-cli"
echo "Built: $ROOT/build/battwatch-cli"
