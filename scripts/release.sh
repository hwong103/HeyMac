#!/bin/bash
# Builds a release and the Sparkle appcast for it.
# Usage: scripts/release.sh VERSION [--publish]
#   Without --publish: builds dist/HeyMac-VERSION.dmg and dist/appcast.xml and stops.
#   With --publish:    creates the GitHub release vVERSION with the DMG (versioned and as HeyMac.dmg)
#                      and appcast attached to this fork.
# The update signature uses the fork-specific login-Keychain key and must match SUPublicEDKey.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
VERSION="${1:?usage: release.sh VERSION [--publish]}"
PUBLISH="${2:-}"
REPO="hwong103/HeyMac"
DMG="$REPO_ROOT/dist/HeyMac-$VERSION.dmg"
LATEST_DMG="$REPO_ROOT/dist/HeyMac.dmg" # fixed name, so releases/latest/download/HeyMac.dmg always resolves
APPCAST="$REPO_ROOT/dist/appcast.xml"
NOTES_MD="$REPO_ROOT/release-notes/$VERSION.md"
NOTES_HTML="$REPO_ROOT/release-notes/$VERSION.html"
NOTES_ASSET="$REPO_ROOT/dist/release-notes.html"
NOTES_ELEMENT=""
if [ -f "$NOTES_HTML" ]; then
    NOTES_ELEMENT="<sparkle:releaseNotesLink>https://github.com/$REPO/releases/download/v$VERSION/release-notes.html</sparkle:releaseNotesLink>"
fi
"$SCRIPT_DIR/build-app.sh" "$VERSION"

echo "Signing the DMG for Sparkle..."
# Prints: sparkle:edSignature="..." length="..."
SIGNATURE_ATTRS="$("$SCRIPT_DIR/sign-sparkle-update.sh" "$DMG")"
cp "$DMG" "$LATEST_DMG"
if [ -f "$NOTES_HTML" ]; then cp "$NOTES_HTML" "$NOTES_ASSET"; fi

cat > "$APPCAST" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Hey Mac</title>
    <item>
      <title>Version $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      $NOTES_ELEMENT
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/HeyMac-$VERSION.dmg"
                 type="application/x-apple-diskimage" $SIGNATURE_ATTRS />
    </item>
  </channel>
</rss>
XML
echo "Wrote $APPCAST"

if [ "$PUBLISH" = "--publish" ]; then
    ASSETS=("$DMG" "$LATEST_DMG" "$APPCAST")
    NOTES_ARGS=(--generate-notes)
    if [ -f "$NOTES_HTML" ]; then ASSETS+=("$NOTES_ASSET"); fi
    if [ -f "$NOTES_MD" ]; then NOTES_ARGS=(--notes-file "$NOTES_MD"); fi
    gh release create "v$VERSION" "${ASSETS[@]}" --repo "$REPO" --title "Hey Mac $VERSION" \
        --target "$(git -C "$REPO_ROOT" rev-parse HEAD)" "${NOTES_ARGS[@]}"
    echo "Published v$VERSION"

else
    echo "Not published. Re-run with --publish to create the GitHub release."
fi
