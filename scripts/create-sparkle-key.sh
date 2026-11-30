#!/bin/bash
# Create one fork-only Sparkle key without writing its private seed to disk.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
mkdir -p "$ROOT/.build/sparkle-module-cache"
if PUBLIC_KEY="$(swift -module-cache-path "$ROOT/.build/sparkle-module-cache" "$SCRIPT_DIR/sparkle-keychain.swift" public 2>/dev/null)"; then
    printf '%s\n' "$PUBLIC_KEY"
else
    openssl rand -base64 32 | swift -module-cache-path "$ROOT/.build/sparkle-module-cache" \
        "$SCRIPT_DIR/sparkle-keychain.swift" create
fi
echo "fork Sparkle public key ready"
