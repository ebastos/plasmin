#!/usr/bin/env bash
# Build a distributable Plasmin archive for the current host.
#
#   tools/build_release.sh [--output DIR] [--platform NAME]
#
# The archive is written to DIR (default: dist/) as
#   plasmin-v<version>-<platform>.tar.gz
# with a matching .sha256 file. The platform defaults to the current host.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/dist"
PLATFORM=""

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    -o|--output)
      [ $# -ge 2 ] || { echo "build_release: $1 needs a value" >&2; exit 2; }
      OUT="$2"
      shift 2
      ;;
    --platform)
      [ $# -ge 2 ] || { echo "build_release: $1 needs a value" >&2; exit 2; }
      PLATFORM="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "build_release: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

cd "$ROOT"
python3 tools/version.py check >/dev/null
VERSION=$(python3 tools/version.py show)

if [ -z "$PLATFORM" ]; then
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) PLATFORM=macos-arm64 ;;
    Linux-x86_64) PLATFORM=linux-x86_64 ;;
    Linux-aarch64|Linux-arm64) PLATFORM=linux-arm64 ;;
    *)
      echo "build_release: unsupported host $(uname -s) $(uname -m); pass --platform NAME" >&2
      exit 1
      ;;
  esac
fi

command -v blood >/dev/null || { echo "build_release: blood is not on PATH" >&2; exit 1; }

mkdir -p "$OUT"
BUILD_DIR=$(mktemp -d)
STAGE_DIR=$(mktemp -d)
trap 'rm -rf "$BUILD_DIR" "$STAGE_DIR"' EXIT

BIN="$BUILD_DIR/plasmin"
blood build plasmin.main -o "$BIN"

GOT=$("$BIN" --version)
WANT="plasmin $VERSION"
if [ "$GOT" != "$WANT" ]; then
  echo "build_release: binary reports '$GOT', expected '$WANT'" >&2
  exit 1
fi

NAME="plasmin-v${VERSION}-${PLATFORM}"
mkdir -p "$STAGE_DIR/$NAME"
cp "$BIN" "$STAGE_DIR/$NAME/plasmin"
chmod +x "$STAGE_DIR/$NAME/plasmin"
for file in README.md LICENSE SECURITY.md CHANGELOG.md; do
  [ -f "$ROOT/$file" ] && cp "$ROOT/$file" "$STAGE_DIR/$NAME/$file"
done

ARCHIVE="$OUT/$NAME.tar.gz"
rm -f "$ARCHIVE" "$ARCHIVE.sha256"
tar -czf "$ARCHIVE" -C "$STAGE_DIR" "$NAME"
if command -v sha256sum >/dev/null 2>&1; then
  (cd "$OUT" && sha256sum "$(basename "$ARCHIVE")" > "$(basename "$ARCHIVE").sha256")
else
  (cd "$OUT" && shasum -a 256 "$(basename "$ARCHIVE")" > "$(basename "$ARCHIVE").sha256")
fi
echo "built $ARCHIVE"
