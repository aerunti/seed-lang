#!/usr/bin/env bash
# release_toolchain.sh -- build a portable Seed toolchain artifact on Unix.
#
#   bash tools/release_toolchain.sh linux-x86_64 dist
#   bash tools/release_toolchain.sh macos-arm64 dist
#
# Mirrors tools/release_toolchain.ps1. The macOS artifact is produced on the
# Mac mini with the target mode passed to seedc for the smoke test.
set -eu

TARGET=${1:-linux-x86_64}
OUT=${2:-dist}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=$(cat "$ROOT/VERSION")
NAME="seed-$VERSION-$TARGET"
STAGE="$OUT/$NAME"

fail() { echo "release: $*" >&2; exit 1; }

case "$TARGET" in
  linux-x86_64|macos-arm64) ;;
  *) fail "unsupported target: $TARGET" ;;
esac
mkdir -p "$OUT"
rm -rf "$STAGE"

echo "release: installing the $TARGET toolchain into $STAGE"
[ -x "$ROOT/bootstrap/seed0" ] \
  || make -C "$ROOT/bootstrap" seed0 \
  || fail "the stage-0 (seed0) build failed"
"$ROOT/bootstrap/seed0" "$ROOT/tools/seed/seed_install.sd" -- "$STAGE"

SHARE="$STAGE/share/seed"
mkdir -p "$SHARE"
for item in docs examples spec README.md LICENSE VERSION; do
  [ -e "$ROOT/$item" ] || fail "missing release input: $item"
  cp -R "$ROOT/$item" "$SHARE/"
done

SEED0="$ROOT/bootstrap/seed0"
if [ -f "$SEED0" ]; then
  cp "$SEED0" "$STAGE/lib/seed/seed0"
fi

SEED="$STAGE/bin/seed"
[ -x "$SEED" ] || fail "the installed wrapper is missing: $SEED"
COMPILER_VERSION=$("$SEED" --version)
echo "release: $COMPILER_VERSION"

SMOKE_OUTPUT=skipped
SMOKE_DIR="$OUT/.smoke-$TARGET"
if [ "${SKIP_SMOKE:-0}" != "1" ]; then
  rm -rf "$SMOKE_DIR"
  mkdir -p "$SMOKE_DIR"
  HELLO="$SMOKE_DIR/hello.sd"
  printf 'fn main() { print("hello, world"); }\n' > "$HELLO"
  HELLO_OUT="$SMOKE_DIR/hello"
  if [ "$TARGET" = "macos-arm64" ]; then
    "$STAGE/lib/seed/seedc" "$HELLO" "$HELLO_OUT" macos-arm64 \
      || fail "the installed compiler failed to build hello.sd for macos-arm64"
  else
    "$SEED" "$HELLO" -o "$HELLO_OUT" \
      || fail "the installed compiler failed to build hello.sd"
  fi
  chmod +x "$HELLO_OUT" 2>/dev/null || true
  SMOKE_OUTPUT=$("$HELLO_OUT")
  [ "$SMOKE_OUTPUT" = "hello, world" ] || fail "unexpected hello output: [$SMOKE_OUTPUT]"
  rm -rf "$SMOKE_DIR"
fi

ARCHIVE="$OUT/$NAME.tar.gz"
rm -f "$ARCHIVE"
tar -czf "$ARCHIVE" -C "$STAGE" .
HASH=$(sha256sum "$ARCHIVE" | awk '{print $1}')
BYTES=$(wc -c < "$ARCHIVE" | tr -d ' ')
COMMIT=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)
BUILT_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)

cat > "$OUT/release-$TARGET.json" <<EOF
{
  "schema": 1,
  "version": "$VERSION",
  "target": "$TARGET",
  "commit": "$COMMIT",
  "built_at": "$BUILT_AT",
  "archive": "$NAME.tar.gz",
  "sha256": "$HASH",
  "bytes": $BYTES,
  "compiler_version": "$COMPILER_VERSION",
  "smoke": "$SMOKE_OUTPUT",
  "signing": "unsigned"
}
EOF

echo "release: $ARCHIVE ($BYTES bytes)"
echo "release: sha256 $HASH"
echo "release: record $OUT/release-$TARGET.json"
if [ "${KEEP_STAGE:-0}" != "1" ]; then rm -rf "$STAGE"; fi
