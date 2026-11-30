#!/bin/bash
# Packs build/PullTimer.app into build/PullTimer.dmg with the usual
# "drag PullTimer into Applications" layout. Run build.sh first.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/PullTimer.app"
DMG="build/PullTimer.dmg"
STAGE="build/dmg"

[[ -d "$APP" ]] || { echo "build/PullTimer.app not found — run: bash build.sh --no-install"; exit 1; }

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/PullTimer.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "PullTimer" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
echo "✓ Created $DMG"
