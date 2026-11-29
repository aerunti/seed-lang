#!/usr/bin/env bash
# N9 P6 — seedbuild without Python on the required path.
# `seedbuild.sh build SOURCE --out OUTPUT [--cache DIR]`
#
# Same contract as tools/seedbuild.py minus the Python interpreter and the
# Python-side key parts (prototype bytes, stdlib, version, executable,
# runtime libraries): the cache key binds the build policy, the source, the
# seedc snapshot, the C toolchain banner and flags, the stage-0 sources, the
# platform and SEED_ALLOC/SEED_STACK. The native compiler runs the Seed
# checker before every emission, so a cache hit was accepted by the same
# checker (the key binds the compiler bytes); the artifact is produced by the
# native compiler validated for this tree, bootstrapped through the cold chain
# cc -> seed0 -> S1 when the compiler cache misses.
# Entries carry their own magic, so this namespace never consumes (or is
# consumed by) the Python tool's cache files.
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEEDC="$ROOT/compiler/seedc.sd"
BOOTSTRAP="$ROOT/bootstrap"
BUILD_POLICY="seedbuild-sh-v1"
ENTRY_MAGIC='seed-sh-cache-v1'
STAGE0_CFLAGS="${STAGE0_CFLAGS:--std=c11 -O2 -Wall -Wextra}"

die() {
  echo "seed build: $1" >&2
  exit 1
}

# stripped_env: drop interposition (LD_/DYLD_) and PYTHON* variables, as the
# Python tool does; the toolchain the key describes must be the one that runs.
stripped_env() {
  local pair keep=()
  while IFS= read -r -d '' pair; do
    case "$pair" in
      LD_*|DYLD_*|PYTHON*) ;;
      *) keep+=("$pair") ;;
    esac
  done < <(env -0)
  env "${keep[@]}" "$@"
}

hash_stdin() { sha256sum | cut -d' ' -f1; }

# macOS ships BSD stat; Linux ships GNU stat. The build cache uses the same
# three questions on both: size, owner uid and permission bits.
file_size() { stat -c%s "$1" 2>/dev/null || stat -f%z "$1"; }
file_uid()  { stat -c%u "$1" 2>/dev/null || stat -f%u "$1"; }
file_mode() { stat -c%a "$1" 2>/dev/null || stat -f%Lp "$1"; }

# Part framing: one manifest line per part (label, byte length, sha256 of
# the bytes), then the digest of the manifest. Binary content never enters
# the framing itself, so trailing bytes cannot alias.
feed_part() {
  printf '%s %s %s\n' "$1" "$(file_size "$2")" \
    "$(hash_stdin < "$2")"
}

feed_text() {
  printf '%s %s %s\n' "$1" "${#2}" "$(printf '%s' "$2" | hash_stdin)"
}

compiler_key() {
  local seedc_snap="$1" cc_bin="$2" cc_version="$3" f
  {
    feed_text "build-policy" "$BUILD_POLICY"
    for u in $SEEDC_UNITS; do feed_part "seedc-bootstrap/$u" "$TMPDIR_SH/$u"; done
    feed_text "c-compiler" "$cc_bin"
    feed_text "c-compiler-version" "$cc_version"
    feed_text "c-flags" "$STAGE0_CFLAGS"
    feed_text "platform" "$(uname -s)/$(uname -m)"
    feed_text "SEED_ALLOC" "${SEED_ALLOC:-}"
    feed_text "SEED_STACK" "${SEED_STACK:-}"
    for f in $(ls "$BOOTSTRAP" | grep -E '\.(c|h)$|^Makefile$' | sort); do
      feed_part "stage0/$f" "$BOOTSTRAP/$f"
    done
  } | hash_stdin
}

source_key() {
  local seedc_snap="$1" source_snap="$2" cc_bin="$3" cc_version="$4" f
  {
    feed_text "build-policy" "$BUILD_POLICY"
    for u in $SOURCE_UNITS; do feed_part "source/$u" "$TMPDIR_SH/$u"; done
    for u in $SEEDC_UNITS; do feed_part "seedc/$u" "$TMPDIR_SH/$u"; done
    feed_text "c-compiler" "$cc_bin"
    feed_text "c-compiler-version" "$cc_version"
    feed_text "c-flags" "$STAGE0_CFLAGS"
    feed_text "platform" "$(uname -s)/$(uname -m)"
    feed_text "SEED_ALLOC" "${SEED_ALLOC:-}"
    feed_text "SEED_STACK" "${SEED_STACK:-}"
    for f in $(ls "$BOOTSTRAP" | grep -E '\.(c|h)$|^Makefile$' | sort); do
      feed_part "stage0/$f" "$BOOTSTRAP/$f"
    done
  } | hash_stdin
}

cache_read() {
  # cache_read DIR KEY OUT_FILE — 0 when a trusted entry payload was written
  local dir="$1" key="$2" out="$3" entry want have
  entry="$dir/$key"
  [ -f "$entry" ] || return 1
  [ "$(file_size "$entry")" -gt 100 ] || return 1
  [ "$(head -c "${#ENTRY_MAGIC}" "$entry")" = "$ENTRY_MAGIC" ] || return 1
  have="$(tail -c +"$(( ${#ENTRY_MAGIC} + 1 ))" "$entry" | head -c 64)"
  want="$({
    printf '%s' "$key"; printf '\0'
    tail -c +"$(( ${#ENTRY_MAGIC} + 65 ))" "$entry"
  } | hash_stdin)"
  [ "$want" = "$have" ] || return 1
  tail -c +"$(( ${#ENTRY_MAGIC} + 65 ))" "$entry" > "$out"
  [ -s "$out" ] || return 1
  return 0
}

cache_write() {
  local dir="$1" key="$2" src="$3" entry digest
  entry="$dir/.seed-sh-$key.tmp.$$"
  {
    printf '%s' "$key"; printf '\0'
    cat "$src"
  } | hash_stdin > "$TMPDIR_SH/d"
  digest="$(cat "$TMPDIR_SH/d")"
  {
    printf '%s' "$ENTRY_MAGIC"
    printf '%s' "$digest"
    cat "$src"
  } > "$entry"
  mv "$entry" "$dir/$key"
}

bootstrap_compiler() {
  # cc -> seed0 -> S1 on the seedc snapshot; result bytes into $1
  local out="$1" seedc_snap="$2" cc_bin="$3" s sources=()
  for s in "$BOOTSTRAP"/*.c; do sources+=("$s"); done
  [ "${#sources[@]}" -gt 0 ] || die "stage-0 sources not found in $BOOTSTRAP"
  stripped_env "$cc_bin" $STAGE0_CFLAGS -I "$BOOTSTRAP" "${sources[@]}" \
    -o "$TMPDIR_SH/seed0" 2>"$TMPDIR_SH/stage0.err" \
    || { sed 's/^/  /' "$TMPDIR_SH/stage0.err" >&2; die "the stage-0 (seed0) build failed"; }
  stripped_env "$TMPDIR_SH/seed0" "$seedc_snap" -- "$seedc_snap" "$out" \
    2>"$TMPDIR_SH/chain.err" \
    || { sed 's/^/  /' "$TMPDIR_SH/chain.err" >&2; die "seedc did not compile under seed0"; }
  [ -s "$out" ] || die "the cold chain did not produce a native compiler"
}

usage() {
  echo "usage: seedbuild.sh build SOURCE --out OUTPUT [--cache DIR]" >&2
  exit 2
}

[ "${1:-}" = "build" ] || usage
shift
SOURCE="${1:-}"; [ -n "$SOURCE" ] || usage; shift
OUT=""; CACHE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --cache) CACHE="$2"; shift 2 ;;
    *) usage ;;
  esac
done
[ -n "$OUT" ] || usage
if [ -z "$CACHE" ]; then
  CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/seed"
fi
[ -f "$SOURCE" ] || die "source not found: $SOURCE"
if [ -e "$OUT" ] && [ "$(realpath "$SOURCE")" = "$(realpath "$OUT")" ]; then
  die "output cannot be the source file"
fi

mkdir -p -m 700 "$CACHE" || die "cannot create the cache directory"
[ "$(file_uid "$CACHE")" -eq "$(id -u)" ] \
  || die "cache must belong to the user"
if [ $(( 8#$(file_mode "$CACHE") & 022 )) -ne 0 ]; then
  die "cache must not be group or world writable"
fi

TMPDIR_SH="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_SH"' EXIT
# shellcheck source=seed_units.sh
. "$ROOT/tools/seed_units.sh"
SEEDC_DIR="$(dirname "$SEEDC")"; SEEDC_BASE="$(basename "$SEEDC")"
SOURCE_DIR="$(dirname "$SOURCE")"; SOURCE_BASE="$(basename "$SOURCE")"
if [ "$SEEDC_BASE" = "$SOURCE_BASE" ] \
   && [ "$(realpath "$SEEDC")" != "$(realpath "$SOURCE")" ]; then
  die "source and seedc snapshots would share the basename $SOURCE_BASE"
fi
SEEDC_UNITS="$(seed_units "$SEEDC_DIR" "$SEEDC_BASE")" \
  || die "the seedc module closure is broken"
SOURCE_UNITS="$(seed_units "$SOURCE_DIR" "$SOURCE_BASE")" \
  || die "the source module closure is broken"
# Each unit is snapshotted under its own name so imports resolve with the
# build running inside the snapshot directory.
copy_unit() { # copy_unit SRCDIR REL — keep the relative layout in the snapshot
  mkdir -p -- "$TMPDIR_SH/$(dirname -- "$2")"
  cp -- "$1/$2" "$TMPDIR_SH/$2"
}
for u in $SEEDC_UNITS; do copy_unit "$SEEDC_DIR" "$u"; done
if [ "$(realpath "$SOURCE")" != "$(realpath "$SEEDC")" ]; then
  for u in $SOURCE_UNITS; do
    [ -e "$TMPDIR_SH/$u" ] && die "source module shadows seedc unit: $u"
    copy_unit "$SOURCE_DIR" "$u"
  done
fi
SEEDC_SNAP="$TMPDIR_SH/$SEEDC_BASE"
SOURCE_SNAP="$TMPDIR_SH/$SOURCE_BASE"

CC_BIN="$(command -v "${CC:-cc}" || echo "${CC:-cc}")"
CC_VERSION="$(stripped_env "$CC_BIN" --version 2>/dev/null)" \
  || die "C compiler not usable: $CC_BIN"
CKEY="$(compiler_key "$SEEDC_SNAP" "$CC_BIN" "$CC_VERSION")"
NATIVE=""
if cache_read "$CACHE" "$CKEY" "$TMPDIR_SH/compiler.elf"; then
  NATIVE="$TMPDIR_SH/compiler.elf"
else
  bootstrap_compiler "$TMPDIR_SH/compiler.elf" "$SEEDC_SNAP" "$CC_BIN"
  cache_write "$CACHE" "$CKEY" "$TMPDIR_SH/compiler.elf"
  NATIVE="$TMPDIR_SH/compiler.elf"
fi
chmod +x "$NATIVE"

KEY="$(source_key "$SEEDC_SNAP" "$SOURCE_SNAP" "$CC_BIN" "$CC_VERSION")"

if cache_read "$CACHE" "$KEY" "$TMPDIR_SH/artifact"; then
  # verify the key is stable against concurrent tree edits
  KEY2="$(source_key "$SEEDC_SNAP" "$SOURCE_SNAP" "$CC_BIN" "$CC_VERSION")"
  [ "$KEY2" = "$KEY" ] || die "source or toolchain changed while reading the cache"
  state="hit"
else
  (cd "$TMPDIR_SH" && stripped_env "$NATIVE" "$SOURCE_SNAP" "$TMPDIR_SH/artifact") \
    || die "the native compiler failed"
  KEY2="$(source_key "$SEEDC_SNAP" "$SOURCE_SNAP" "$CC_BIN" "$CC_VERSION")"
  [ "$KEY2" = "$KEY" ] || die "source or toolchain changed during compilation"
  [ -s "$TMPDIR_SH/artifact" ] || die "compiler did not produce an artifact"
  cache_write "$CACHE" "$KEY" "$TMPDIR_SH/artifact"
  state="miss"
fi
chmod 755 "$TMPDIR_SH/artifact"
mv -f "$TMPDIR_SH/artifact" "$OUT"
echo "seed build: $state ($(basename "$OUT"))"
