#!/usr/bin/env bash
# Builds a signed Foxkeeper.app into ./build.
# Signed with a real certificate on purpose: an ad-hoc signature changes on every build, and macOS
# then forgets the permission to Firefox's folder.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-release}"
IDENTITY="${FOXKEEPER_SIGN_IDENTITY:-$(security find-identity -p codesigning -v | awk '/"Apple Development|"Developer ID Application/ { print $2; exit }')}"
if [ -z "$IDENTITY" ]; then
  echo "error: no code signing certificate found. Create an Apple Development certificate in Xcode > Settings > Accounts." >&2
  exit 1
fi
swift build -c "$CONFIG" --product Foxkeeper
BIN="$(swift build -c "$CONFIG" --show-bin-path)"
APP=build/Foxkeeper.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Foxkeeper" "$APP/Contents/MacOS/Foxkeeper"
cp Resources/Foxkeeper-Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
codesign --force --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "built $APP"
