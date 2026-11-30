#!/bin/bash
# Build an arm64 local app and a transfer-safe ZIP.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
DIST="$ROOT/dist"
(cd "$ROOT" && swift build -c release --arch arm64 --product HeyMac)
"$SCRIPT_DIR/build-app.sh"
APP="$DIST/HeyMac.app"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -d --entitlements :- "$APP" 2>&1 || true
xattr -cr "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/HeyMac-arm64.zip"
echo "Built $APP and $DIST/HeyMac-arm64.zip"
