#!/usr/bin/env bash
# Cut a Plasmin release: bump the version, update the changelog, verify, commit, tag,
# and push the tag so the GitHub Release workflow builds and publishes the archives.
#
#   tools/release.sh patch|minor|major|X.Y.Z [--dry-run] [--no-push] [--skip-checks] [--allow-current]
#
# The working tree must be clean and on main. Add release notes under
# `## [Unreleased]` in CHANGELOG.md before running; they move under the new version.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TARGET=""
DRY_RUN=0
PUSH=1
RUN_CHECKS=1
ALLOW_CURRENT=0

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

die() {
  echo "release: $*" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --no-push) PUSH=0; shift ;;
    --skip-checks) RUN_CHECKS=0; shift ;;
    --allow-current) ALLOW_CURRENT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --*)
      echo "release: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      [ -z "$TARGET" ] || die "multiple versions given: $TARGET and $1"
      TARGET="$1"
      shift
      ;;
  esac
done

[ -n "$TARGET" ] || { usage >&2; exit 2; }

cd "$ROOT"
BRANCH=$(git branch --show-current || true)
[ "$BRANCH" = "main" ] || die "releases must be cut from main (currently ${BRANCH:-detached HEAD})"
[ -z "$(git status --porcelain)" ] || die "working tree is not clean; commit or stash changes first"

CURRENT=$(python3 tools/version.py show)
case "$TARGET" in
  major|minor|patch) NEXT=$(python3 tools/version.py next "$TARGET") ;;
  *) NEXT=$(python3 tools/version.py validate "$TARGET") ;;
esac
if [ "$NEXT" = "$CURRENT" ] && [ "$ALLOW_CURRENT" != 1 ]; then
  die "new version equals current version $CURRENT (use --allow-current for an initial release)"
fi
if git rev-parse -q --verify "refs/tags/v$NEXT" >/dev/null; then
  die "tag v$NEXT already exists"
fi
[ -f CHANGELOG.md ] || die "CHANGELOG.md is missing"
grep -q '^## \[Unreleased\]' CHANGELOG.md || die "CHANGELOG.md needs a '## [Unreleased]' section"

if [ "$DRY_RUN" = 1 ]; then
  echo "would release v$NEXT (current $CURRENT)"
  echo "  update VERSION, pkg/engine/version.blood, app/plasmin/package.blood"
  echo "  move CHANGELOG.md [Unreleased] notes under v$NEXT"
  [ "$RUN_CHECKS" = 1 ] && echo "  run: blood test, blood check, blood lint" || true
  echo "  commit 'Release v$NEXT' and tag v$NEXT"
  [ "$PUSH" = 1 ] && echo "  push main and v$NEXT to origin" || echo "  skip push (--no-push)"
  exit 0
fi

if [ "$RUN_CHECKS" = 1 ]; then
  blood test
  blood check
  blood lint
fi

python3 tools/version.py set "$NEXT"

python3 - "$NEXT" "$(date -u +%F)" <<'PY'
from pathlib import Path
import sys

version, date = sys.argv[1], sys.argv[2]
path = Path("CHANGELOG.md")
text = path.read_text()
marker = "## [Unreleased]"
if marker not in text:
    raise SystemExit("CHANGELOG.md needs a '## [Unreleased]' section")
if f"## [v{version}]" in text or f"## [{version}]" in text:
    raise SystemExit(f"CHANGELOG.md already has a section for {version}")
text = text.replace(marker, f"{marker}\n\n## [v{version}] - {date}", 1)
path.write_text(text)
PY

python3 tools/version.py check
git add VERSION pkg/engine/version.blood app/plasmin/package.blood CHANGELOG.md
git commit -m "Release v$NEXT"
git tag -a "v$NEXT" -m "Plasmin v$NEXT"

if [ "$PUSH" = 1 ]; then
  git push origin main
  git push origin "v$NEXT"
  echo "released v$NEXT; watch the Release workflow on GitHub"
else
  echo "committed and tagged v$NEXT locally (not pushed)"
  echo "push with: git push origin main && git push origin v$NEXT"
fi
