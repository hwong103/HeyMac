#!/bin/bash
# Sign a Sparkle update from the fork's login-Keychain key; never put the seed in argv or a file.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
SIGN_UPDATE="$ROOT/.build/artifacts/sparkle/Sparkle/bin/sign_update"
[ -x "$SIGN_UPDATE" ] || { echo "Sparkle sign_update not found; run swift build first" >&2; exit 1; }
mkdir -p "$ROOT/.build/sparkle-module-cache"
exec swift -module-cache-path "$ROOT/.build/sparkle-module-cache" \
    "$SCRIPT_DIR/sparkle-keychain.swift" sign "$SIGN_UPDATE" "$@"
