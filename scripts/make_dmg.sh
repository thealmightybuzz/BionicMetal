#!/bin/bash
# Builds a drag-to-Applications DMG from the packaged app bundle.
# Usage: scripts/make_dmg.sh [output.dmg]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(cat VERSION 2>/dev/null || echo 0.0.0)"
APP="BionicMetal.app"
OUT="${1:-BionicMetal-${VERSION}-macOS-arm64.dmg}"

if [ ! -d "$APP" ]; then
  echo "missing $APP — run scripts/make_app.sh first" >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/BionicMetal.app"
# Drag target: install by dropping the app on this symlink.
ln -s /Applications "$STAGE/Applications"

rm -f "$OUT"
diskutil image create from --volumeName "BionicMetal ${VERSION}" --format UDZO \
  "$STAGE" "$OUT" >/dev/null
echo "Built $OUT"
echo "Verify with: hdiutil verify '$OUT'"
