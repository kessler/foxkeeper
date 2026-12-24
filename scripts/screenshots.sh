#!/usr/bin/env bash
# Rebuilds the README's pictures in docs/images, with made-up profiles.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=debug ./scripts/build-app.sh
D="$(mktemp -d)"
trap 'rm -rf "$D"' EXIT
./scripts/demo-home.sh "$D/home"
sqlite3 "$D/home/Library/Application Support/Firefox/Profile Groups/demo.sqlite" \
  "UPDATE Profiles SET name='Personal' WHERE name='Home'; UPDATE Profiles SET name='Testing' WHERE name='Lab';"
FOXKEEPER_HOME="$D/home" FOXKEEPER_SHOTS="$D/shots" FOXKEEPER_SHOTS_FRAMED=1 build/Foxkeeper.app/Contents/MacOS/Foxkeeper -autoApply NO
mkdir -p docs/images
cp "$D/shots/details.png" docs/images/window-dark.png
cp "$D/shots/details-light.png" docs/images/window-light.png
# Only the part each picture is about. Sizes are in pixels, at two per point.
crop() { sips -c "$2" "$1" --cropOffset "$4" "$3" "$D/shots/$5.png" --out "docs/images/$6.png" >/dev/null; }  # width height x y from to
crop 620 790 1664 142 details-changed changed
crop 1620 1005 632 142 search search
crop 1620 380 632 142 telemetry telemetry
rsvg-convert -w 256 -h 256 Resources/Icon/AppIcon.svg -o docs/images/icon.png
echo "rebuilt docs/images"
