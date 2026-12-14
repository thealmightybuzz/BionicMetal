#!/bin/bash
# Compiles scripts/Shaders.metal into a default.metallib using the Xcode Metal
# toolchain. Safe to run without the toolchain: prints a warning and exits 0
# (the app falls back to embedded-source compilation).
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-.build/default.metallib}"

# Allow the installed Xcode toolchain even when xcode-select still points at
# the Command Line Tools (no sudo required).
if ! xcrun -f metal >/dev/null 2>&1 && [ -x /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild ]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi

if ! xcrun -f metal >/dev/null 2>&1; then
  echo "metallib: metal compiler unavailable (install via: xcodebuild -downloadComponent MetalToolchain);" >&2
  echo "metallib: app will use embedded-source shader compilation instead" >&2
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
xcrun -sdk macosx metal -c scripts/Shaders.metal -o "$TMP/Shaders.air"
xcrun -sdk macosx metallib "$TMP/Shaders.air" -o "$OUT"
echo "metallib: wrote $OUT"
