#!/usr/bin/env bash
# Isolated build of the compiler, with no test gate in the path.
#
#   bash tools/seed_stage1.sh FILE.sd [-o OUT] [--cache DIR]
#                                    [--timeout SEC] [--self]
#
# It runs the cold bootstrap (cc -> seed0 -> S1, ~37 s measured here for the
# two steps), caches S1 under a key that binds the seedc closure, the stage-0
# sources and the C toolchain, and then compiles FILE.sd with it (~2 ms). The
# key is recomputed from the snapshot after the build, so a tree edited during
# a build is reported rather than cached.
#
# This is the tool `tools/seed/seedbuild.sd` does not give you: seedbuild caches the
# *artifact* of one program and is what the gates call, while this caches only
# stage-1 and is what an inner loop wants. Per-module compilation of one `.sd`
# into a `.o` + `.sai` pair is `tools/seed_compile.sh`, a different step of the
# `seed build` pipeline; neither runs a gate, a golden or the corpus.
#
# Why the timeouts are here: `tools/seed_install.sh` pays the self-host pass
# (S1 compiles `seedc.sd`) because the thing it installs is the compiler, and
# neither it nor `tools/seed/seedbuild.sd` bounds how long one compile may take. On
# 2026-11-19 an install that caught the tree half-saved spent 40 minutes of CPU
# in that pass with no output and no message. Here every step is timed and
# bounded, so a runaway compiler is a diagnostic instead of an afternoon.
#
# --self opts into the self-host pass anyway; `make compiler-selfhost` is the gate that
# proves it, but it is also the only way to tell a slow codegen change from a
# hung one.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEEDC="$ROOT/compiler/seedc.sd"
BOOTSTRAP="$ROOT/bootstrap"
STAGE0_CFLAGS="${STAGE0_CFLAGS:--std=c11 -O2 -Wall -Wextra}"

die() {
  echo "seed stage1: $1" >&2
  exit 1
}

usage() {
  echo "usage: seed_stage1.sh FILE.sd [-o OUT] [--cache DIR] [--timeout SEC] [--self]" >&2
  exit 2
}

SOURCE="${1:-}"
[ -n "$SOURCE" ] || usage
case "$SOURCE" in
  -*) usage ;;
esac
shift
[ -f "$SOURCE" ] || die "source not found: $SOURCE"
OUT=""
CACHE=""
TIMEOUT=120
SELF=0
while [ $# -gt 0 ]; do
  case "$1" in
    -o) [ $# -ge 2 ] || usage; OUT="$2"; shift 2 ;;
    --cache) [ $# -ge 2 ] || usage; CACHE="$2"; shift 2 ;;
    --timeout) [ $# -ge 2 ] || usage; TIMEOUT="$2"; shift 2 ;;
    --self) SELF=1; shift ;;
    *) usage ;;
  esac
done
[ -n "$OUT" ] || OUT="${SOURCE%.sd}"
if [ -e "$OUT" ] && [ "$(realpath "$SOURCE")" = "$(realpath "$OUT")" ]; then
  die "output cannot be the source file"
fi
case "$TIMEOUT" in
  ''|*[!0-9]*) die "--timeout wants a number of seconds" ;;
esac
if [ -z "$CACHE" ]; then
  CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/seed"
fi

# run_step LABEL CMD... — one bounded, timed step of the chain. A timeout gets
# its own message because "this change made compilation slow" and "this compile
# is stuck" need different fixes, and only the wall clock separates them here.
run_step() {
  local label="$1" started rc
  shift
  started=$(date +%s%N)
  timeout "$TIMEOUT" "$@"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    echo >&2   # seedc's own diagnostic has no trailing newline
    if [ "$rc" -eq 124 ]; then
      echo "seed stage1: $label hit the ${TIMEOUT}s timeout" >&2
      echo "  a half-saved tree or a non-linear codegen change looks like this;" >&2
      echo "  save the tree and re-run, or raise --timeout" >&2
      exit 1
    fi
    die "$label failed (rc=$rc)"
  fi
  printf 'seed stage1: %-24s %7d ms\n' "$label" \
    "$(( ($(date +%s%N) - started) / 1000000 ))"
}

mkdir -p -m 700 "$CACHE" || die "cannot create the cache directory"
[ "$(stat -c%u "$CACHE")" -eq "$(id -u)" ] \
  || die "cache must belong to the user"
if [ $(( 8#$(stat -c%a "$CACHE") & 022 )) -ne 0 ]; then
  die "cache must not be group or world writable"
fi

TMPDIR_SH="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_SH"' EXIT
# shellcheck source=seed_units.sh
. "$ROOT/tools/seed_units.sh"
SEEDC_DIR="$(dirname "$SEEDC")" SEEDC_BASE="$(basename "$SEEDC")"
UNITS="$(seed_units "$SEEDC_DIR" "$SEEDC_BASE")" \
  || die "the seedc module closure is broken"
# The closure is snapshotted so the compiler is built from one consistent state
# even while the tree is being edited; the key and the recheck both use it.
copy_unit() { # copy_unit SRCDIR REL — keep the relative layout in the snapshot
  mkdir -p -- "$TMPDIR_SH/$(dirname -- "$2")"
  cp -- "$1/$2" "$TMPDIR_SH/$2"
}
for u in $UNITS; do copy_unit "$SEEDC_DIR" "$u"; done
SEEDC_SNAP="$TMPDIR_SH/$SEEDC_BASE"

compiler_key() {
  local u f
  {
    printf 'policy seed-stage1-sh-v1\n'
    for u in $UNITS; do
      printf '%s %s %s\n' "$u" "$(stat -c%s "$TMPDIR_SH/$u")" \
        "$(sha256sum < "$TMPDIR_SH/$u" | cut -d' ' -f1)"
    done
    for f in "$BOOTSTRAP"/*.c "$BOOTSTRAP"/*.h "$BOOTSTRAP"/Makefile; do
      [ -f "$f" ] || continue
      printf '%s %s %s\n' "$(basename "$f")" "$(stat -c%s "$f")" \
        "$(sha256sum < "$f" | cut -d' ' -f1)"
    done
    printf 'c-compiler %s\n' "$CC_BIN"
    printf 'c-compiler-version %s\n' "$CC_VERSION"
    printf 'c-flags %s\n' "$STAGE0_CFLAGS"
    printf 'platform %s/%s\n' "$(uname -s)" "$(uname -m)"
  } | sha256sum | cut -d' ' -f1
}

CC_BIN="$(command -v "${CC:-cc}" || echo "${CC:-cc}")"
CC_VERSION="$("$CC_BIN" --version 2>/dev/null | head -1)" \
  || die "C compiler not usable: $CC_BIN"
KEY="$(compiler_key)"
S1="$CACHE/stage1-$KEY"

if [ -f "$S1" ] && [ -s "$S1" ]; then
  echo "seed stage1: compiler from cache ($(basename "$S1"))"
else
  STAGE0="$TMPDIR_SH/seed0"
  run_step "cc -> seed0" "$CC_BIN" $STAGE0_CFLAGS -I "$BOOTSTRAP" \
    "$BOOTSTRAP"/*.c -o "$STAGE0"
  # seed0 runs the compiler source as a program: the arguments after -- are
  # that program's argv, so this is seedc.sd compiled by seed0, i.e. S1. The
  # snapshot paths are absolute so imports resolve without moving the caller.
  run_step "seed0 -> S1 (self-compile)" "$STAGE0" "$SEEDC_SNAP" -- \
    "$SEEDC_SNAP" "$TMPDIR_SH/seedc"
  chmod +x "$TMPDIR_SH/seedc"
  # The cached bytes claim to be this tree's compiler; check the live closure
  # against the snapshot that was compiled before saying so.
  for u in $UNITS; do
    cmp -s "$SEEDC_DIR/$u" "$TMPDIR_SH/$u" \
      || die "$u changed while the compiler was building; re-run"
  done
  cp "$TMPDIR_SH/seedc" "$S1.tmp.$$"
  mv "$S1.tmp.$$" "$S1"
  echo "seed stage1: compiler cached at $S1"
fi

if [ "$SELF" -eq 1 ]; then
  run_step "S1 -> S2 (self-host)" "$S1" "$SEEDC_SNAP" "$TMPDIR_SH/seedc2"
  chmod +x "$TMPDIR_SH/seedc2"
  if cmp -s "$S1" "$TMPDIR_SH/seedc2"; then
    echo "seed stage1: self-host fixed point is byte-identical"
  else
    echo "seed stage1: self-host fixed point differs in bytes"
    cmp -l "$S1" "$TMPDIR_SH/seedc2" | head -5 | sed 's/^/  /'
  fi
fi

run_step "S1 -> program" "$S1" "$SOURCE" "$TMPDIR_SH/artifact"
chmod +x "$TMPDIR_SH/artifact"
mv -f "$TMPDIR_SH/artifact" "$OUT"
echo "seed stage1: ok ($OUT)"
