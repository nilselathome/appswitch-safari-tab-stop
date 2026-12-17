#!/bin/bash
# Builds build/TabStop.app from Sources/ with swiftc (no Xcode project needed).
set -euo pipefail
cd "$(dirname "$0")"

APP=build/TabStop.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Resources/Info.plist "$APP/Contents/Info.plist"

swiftc -O -swift-version 5 \
    -target "$(uname -m)-apple-macos14.0" \
    -o "$APP/Contents/MacOS/TabStop" \
    Sources/*.swift

# Signing with a stable identity keeps the Accessibility grant across rebuilds.
# Ad-hoc signing ("-") works too, but macOS forgets the permission on every rebuild.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
codesign --force --sign "$IDENTITY" "$APP"

echo "Built $APP (signed with: $IDENTITY)"
