#!/usr/bin/env bash
# Builds Foxkeeper and installs it to /Applications, replacing and restarting a running copy.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
RUNNING=/Applications/Foxkeeper.app/Contents/MacOS/Foxkeeper
if pgrep -f "^$RUNNING" >/dev/null; then
  pkill -TERM -f "^$RUNNING" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "^$RUNNING" >/dev/null || break; sleep 0.3; done
fi
rm -rf /Applications/Foxkeeper.app
cp -R build/Foxkeeper.app /Applications/
open /Applications/Foxkeeper.app
echo "installed /Applications/Foxkeeper.app"
