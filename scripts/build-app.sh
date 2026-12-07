#!/bin/bash
# Builds build/Offhand.app from the Swift package and signs it.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG" --product Offhand
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Offhand.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Offhand" "$APP/Contents/MacOS/Offhand"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# macOS ties the Accessibility grant to the code signature. Signing with a real
# certificate keeps the grant across rebuilds; ad-hoc signing loses it every time.
IDENTITY="${OFFHAND_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ {print $2; exit}')"
fi

if [ -n "$IDENTITY" ]; then
  codesign --force --sign "$IDENTITY" "$APP"
  echo "Built $APP (signed with your development certificate)"
else
  codesign --force --sign - "$APP"
  echo "Built $APP (ad-hoc signed: you'll need to re-grant Accessibility after each rebuild)"
fi
