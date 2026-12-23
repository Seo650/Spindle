#!/usr/bin/env bash
# Redraws Resources/Assets/AppIcon.icns and app-icon.png from Sources/Spindle/PinGlyph.swift.
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/AppIcon.iconset" build
swiftc -O Sources/Spindle/PinGlyph.swift scripts/make-icon/main.swift -o "$WORK/make-icon"
"$WORK/make-icon" "$WORK"
iconutil -c icns "$WORK/AppIcon.iconset" -o Resources/Assets/AppIcon.icns
cp "$WORK/app-icon.png" Resources/Assets/app-icon.png
cp "$WORK/preview.png" build/icon-preview.png
echo "Wrote Resources/Assets/AppIcon.icns, app-icon.png and build/icon-preview.png"
