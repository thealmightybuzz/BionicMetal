#!/bin/bash
# Bumps VERSION (SemVer) and inserts a changelog section.
# Usage: scripts/bump_version.sh [patch|minor|major]
set -euo pipefail
cd "$(dirname "$0")/.."

PART="${1:-patch}"
CURRENT="$(cat VERSION)"
IFS='.' read -r MAJOR MINOR PATCH <<< "$CURRENT"

case "$PART" in
  major) MAJOR=$((MAJOR + 1)); MINOR=0; PATCH=0 ;;
  minor) MINOR=$((MINOR + 1)); PATCH=0 ;;
  patch) PATCH=$((PATCH + 1)) ;;
  *) echo "usage: $0 [patch|minor|major]" >&2; exit 2 ;;
esac

NEW="$MAJOR.$MINOR.$PATCH"
printf '%s\n' "$NEW" > VERSION

python3 - "$NEW" <<'PY'
import datetime
import sys

new_version = sys.argv[1]
today = datetime.date.today().isoformat()
path = "CHANGELOG.md"
with open(path, encoding="utf-8") as handle:
    text = handle.read()

entry = f"\n## v{new_version} — {today}\n### Changed\n- \n"
header = "Format: [Keep a Changelog](https://keepachangelog.com/) · Versioning: SemVer.\n"
marker = "## Unreleased\n"
if marker in text:
    text = text.replace(marker, marker + entry, 1)
elif header in text:
    text = text.replace(header, header + entry, 1)
else:
    text = text.replace("# Changelog\n", "# Changelog\n" + entry, 1)

with open(path, "w", encoding="utf-8") as handle:
    handle.write(text)
PY

echo "Bumped VERSION -> $NEW"
echo "Fill in the new CHANGELOG section, then run scripts/make_app.sh"
