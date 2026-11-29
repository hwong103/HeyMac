#!/bin/bash
# Signs and verifies a harmless temporary payload with the fork update key.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
SIGN_UPDATE="$ROOT/.build/artifacts/sparkle/Sparkle/bin/sign_update"
PAYLOAD="$(mktemp "${TMPDIR:-/tmp}/heymac-sparkle-test.XXXXXX")"
trap 'rm -f "$PAYLOAD"' EXIT
printf 'HeyMac fork Sparkle signing self-check\n' > "$PAYLOAD"
ATTRS="$("$SCRIPT_DIR/sign-sparkle-update.sh" -p "$PAYLOAD")"
SIGNATURE="$(printf '%s' "$ATTRS" | sed -E 's/.*sparkle:edSignature="([^"]+)".*/\1/')"
[[ "$SIGNATURE" =~ ^[A-Za-z0-9+/=]+$ ]] || { echo "Sparkle did not emit a signature" >&2; exit 1; }
swift -module-cache-path "$ROOT/.build/sparkle-module-cache" \
    "$SCRIPT_DIR/sparkle-keychain.swift" verify "$SIGN_UPDATE" "$PAYLOAD" "$SIGNATURE"
echo "fork Sparkle signing verification passed"
