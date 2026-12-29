#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$ROOT/build"

echo "Compiling battwatch-cli..."
swiftc \
  "$ROOT/Sources/BatteryMonitor.swift" \
  "$ROOT/CLI/main.swift" \
  -framework IOKit \
  -framework Foundation \
  -o "$ROOT/build/battwatch-cli"

echo "Built: $ROOT/build/battwatch-cli"
