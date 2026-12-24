#!/usr/bin/env bash
# Clicks through the app on made-up profiles: import, editing, applying, the menu bar menu.
# A window opens for about 20 seconds; leave the mouse and keyboard alone meanwhile.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=debug ./scripts/build-app.sh
D="$(mktemp -d)"
trap 'rm -rf "$D"' EXIT
./scripts/demo-home.sh "$D/home"
FOXKEEPER_HOME="$D/home" FOXKEEPER_UITEST=1 build/Foxkeeper.app/Contents/MacOS/Foxkeeper -openedBefore NO -autoApply NO | tee "$D/log"
grep -q '^UI TEST PASSED' "$D/log"
