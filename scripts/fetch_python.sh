#!/bin/zsh
# Downloads a standalone CPython (python-build-standalone) for the current arch
# into .build/python-runtime so make_app.sh can embed it. Cached; safe to rerun.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/.build/python-runtime"
if [[ -x "$DEST/python/bin/python3" ]]; then
  echo "python runtime already present: $DEST"
  exit 0
fi
ARCH="$(uname -m)"
case "$ARCH" in
  arm64) TRIPLE="aarch64-apple-darwin" ;;
  x86_64) TRIPLE="x86_64-apple-darwin" ;;
  *) echo "unsupported arch: $ARCH" >&2; exit 1 ;;
esac
mkdir -p "$ROOT/.build"
# Pinned, verified-stable builds first (reproducible); the API is only a
# fallback because GitHub rate-limits anonymous release listings.
CANDIDATES=(
  "20241016/cpython-3.12.7%2B20241016-$TRIPLE-install_only_stripped.tar.gz"
  "20250115/cpython-3.13.1%2B20250115-$TRIPLE-install_only_stripped.tar.gz"
)
URL=""
for cand in "${CANDIDATES[@]}"; do
  u="https://github.com/astral-sh/python-build-standalone/releases/download/$cand"
  if [[ "$(curl -sIL -o /dev/null -w '%{http_code}' --max-time 20 "$u")" == "200" ]]; then
    URL="$u"
    break
  fi
done
if [[ -z "$URL" ]]; then echo "no matching CPython asset found" >&2; exit 1; fi
echo "fetching $URL"
TMP="$(mktemp -d)"
curl -fsSL "$URL" -o "$TMP/python.tar.gz"
tar -xzf "$TMP/python.tar.gz" -C "$TMP"
rm -rf "$DEST"
mkdir -p "$DEST"
mv "$TMP/python" "$DEST/python"
rm -rf "$TMP"
# Trim weight we never need at runtime (tests, GUI toolkits, package managers).
find "$DEST/python/lib" -maxdepth 2 -type d \( -name test -o -name idlelib \
     -o -name tkinter -o -name ensurepip -o -name lib2to3 -o -name pydoc_data \
     -o -name site-packages \) -exec rm -rf {} + 2>/dev/null || true
"$DEST/python/bin/python3" -c "import json, urllib.request, zoneinfo, concurrent.futures; print('runtime ok', __import__('sys').version.split()[0])"
du -sh "$DEST/python"
