#!/bin/bash
# 生成 Resources/AppIcon.icns
set -euo pipefail
cd "$(dirname "$0")/.."
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
xcrun swiftc -O -suppress-warnings Scripts/make-icon.swift -o "$SET/../make-icon"
for n in 16 32 128 256 512; do
  "$SET/../make-icon" "$SET/icon_${n}x${n}.png" "$n"
  "$SET/../make-icon" "$SET/icon_${n}x${n}@2x.png" "$((n * 2))"
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "✓ Resources/AppIcon.icns"
