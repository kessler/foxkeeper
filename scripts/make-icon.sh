#!/usr/bin/env bash
# Rebuilds Resources/AppIcon.icns from Resources/Icon/AppIcon.svg. Only needed after changing the SVG.
# Needs rsvg-convert (brew install librsvg).
set -euo pipefail
cd "$(dirname "$0")/.."
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir "$T/AppIcon.iconset"
for s in 16 32 128 256 512; do
  rsvg-convert -w $s -h $s Resources/Icon/AppIcon.svg -o "$T/AppIcon.iconset/icon_${s}x${s}.png"
  rsvg-convert -w $((s * 2)) -h $((s * 2)) Resources/Icon/AppIcon.svg -o "$T/AppIcon.iconset/icon_${s}x${s}@2x.png"
done
iconutil -c icns "$T/AppIcon.iconset" -o Resources/AppIcon.icns
echo "built Resources/AppIcon.icns"
