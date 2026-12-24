#!/usr/bin/env bash
# Clicks through the app on made-up profiles: import, editing, applying, the menu bar menu.
# Runs for about 25 seconds with invisible windows and no Dock icon; its menu bar menu may flash briefly.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=debug ./scripts/build-app.sh
D="$(mktemp -d)"
trap 'rm -rf "$D"' EXIT
./scripts/demo-home.sh "$D/home"
FOXKEEPER_HOME="$D/home" FOXKEEPER_UITEST=1 build/Foxkeeper.app/Contents/MacOS/Foxkeeper -autoApply NO | tee "$D/log"
grep -q '^UI TEST PASSED' "$D/log"
