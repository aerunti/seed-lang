#!/usr/bin/env bash
# Seed script mode: compile FILE.sd into the seed binary cache and exec it.
#
# Layout (SEED_BIN overrides the cache root):
#   <cache>/seed/bin/scripts/<name>-<hash12>[.exe]   compiled script
#   <cache>/seed/bin/scripts/index/<pathhash>.meta   source metadata
#   <cache>/seed/bin/scripts/<pathhash>.lock         compile lock
#
# The binary is content-addressed over the source, its relative import closure,
# the compiler identity, the target word and the flags. A matching size/mtime
# reuses the binary without hashing; a touch/checkout that changes only mtime
# updates the metadata and does not recompile. The idle TTL (default 24h)
# collects entries whose last_used is older, so a script used every day never
# rebuilds.
set -u
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SEEDC_BIN="${SEEDC_BIN:-$HERE/../compiler/seedc-native}"
CACHE_ROOT="${SEED_BIN:-${XDG_CACHE_HOME:-$HOME/.cache}/seed/bin}"
SCRIPTS="$CACHE_ROOT/scripts"
INDEX="$SCRIPTS/index"
TTL="${SEED_SCRIPT_TTL:-86400}"
MAX_BYTES="${SEED_SCRIPT_MAX_BYTES:-536870912}"
NO_CACHE=0
CLEAR_CACHE=0
KEEP_BIN=""
ACTION="run"
SRC=""

die() { printf 'seed: %s\n' "$*" >&2; exit 1; }
usage() {
  cat >&2 <<'EOF'
usage:
  seed run FILE.sd [--] [ARG...]
  seed run --clear-cache FILE.sd [ARG...]
  seed cache stat
  seed cache clean [--all]

Scripts are compiled into the seed binary cache (SEED_BIN, default
$XDG_CACHE_HOME/seed/bin) and reused until their content changes. The cache is
collected after SEED_SCRIPT_TTL seconds of idle time (default 86400; 0 keeps
entries forever). SEED_SCRIPT_CACHE=0 or --no-cache bypasses reuse.
EOF
  exit "${1:-2}"
}

# ---- platform helpers -----------------------------------------------------

host_target() {
  case "$(uname -s)" in
    Linux) printf '' ;;
    Darwin)
      if [ "$(uname -m)" = "arm64" ]; then printf 'macos-arm64'; else printf 'macos-x86-64'; fi
      ;;
    *) printf '' ;;
  esac
}

file_size() {
  stat -c '%s' "$1" 2>/dev/null || stat -f '%z' "$1"
}

file_mtime() {
  stat -c '%Y' "$1" 2>/dev/null || stat -f '%m' "$1"
}

path_hash() {
  printf '%s' "$1" | "${SHA[@]}" | cut -c1-16
}

sha256_of_files() {
  # $@ = files in closure order; names and contents both feed the hash.
  {
    printf 'compiler=%s\n' "$COMPILER_ID"
    printf 'target=%s\n' "$TARGET"
    printf 'flags=%s\n' "$FLAGS"
    local f
    for f in "$@"; do
      printf 'file=%s\n' "$f"
      cat "$f"
      printf '\n'
    done
  } | "${SHA[@]}" | cut -c1-16
}

compiler_id() {
  if [ -f "$SEEDC_BIN" ]; then
    printf '%s:%s' "$(file_size "$SEEDC_BIN")" "$(file_mtime "$SEEDC_BIN")"
  else
    printf 'missing'
  fi
}

meta_get() {
  sed -n "s/^$1=//p" "$2" | head -n 1
}

meta_set() {
  local meta="$1" key="$2" val="$3" tmp
  tmp="$meta.tmp.$$"
  if [ -f "$meta" ]; then
    grep -v "^$key=" "$meta" > "$tmp" || :
  else
    : > "$tmp"
  fi
  printf '%s=%s\n' "$key" "$val" >> "$tmp"
  mv -f "$tmp" "$meta"
}

check_plain_path() {
  if [ -L "$1" ]; then
    die "cache path is a symlink: $1"
  fi
}

stats_get() {
  local stats="$SCRIPTS/.stats" v
  [ -f "$stats" ] || { printf 0; return 0; }
  v=$(meta_get "$1" "$stats")
  [ -n "$v" ] || v=0
  printf '%s' "$v"
}

stats_bump() {
  local stats="$SCRIPTS/.stats" n
  n=$(stats_get "$1")
  [ -n "$n" ] || n=0
  meta_set "$stats" "$1" "$((n + 1))"
}

# Recursively collect `import "..."` targets, resolved relative to the file.
collect_closure() {
  local -a stack=("$1") seen=() out=()
  local f imp dir dep real
  while [ ${#stack[@]} -gt 0 ]; do
    f="${stack[0]}"
    stack=("${stack[@]:1}")
    if [ -d "$f" ]; then continue; fi
    real=$(cd "$(dirname "$f")" && pwd)/$(basename "$f")
    case " ${seen[*]-} " in *" $real "*) continue ;; esac
    seen+=("$real")
    out+=("$real")
    dir=$(dirname "$real")
    while IFS= read -r imp; do
      [ -n "$imp" ] || continue
      case "$imp" in
        /*) dep="$imp" ;;
        *) dep="$dir/$imp" ;;
      esac
      [ -f "$dep" ] || die "import not found: $imp (from $real)"
      stack+=("$dep")
    done < <(sed -n 's/^[[:space:]]*import[[:space:]]*"\([^"]*\)".*/\1/p' "$real")
  done
  printf '%s\n' "${out[@]}"
}

gc() {
  local stamp="$SCRIPTS/.gc" now last due
  now=$(date +%s)
  due=1
  if [ -f "$stamp" ]; then
    last=$(cat "$stamp" 2>/dev/null || printf 0)
    [ $((now - last)) -lt 3600 ] && due=0
  fi
  local meta used bin
  if [ "$due" -eq 1 ]; then
    printf '%s\n' "$now" > "$stamp" 2>/dev/null || true
    if [ "$TTL" != "0" ]; then
      for meta in "$INDEX"/*.meta; do
        [ -e "$meta" ] || continue
        used=$(meta_get last_used "$meta")
        [ -n "$used" ] || used=0
        if [ $((now - used)) -gt "$TTL" ]; then
          bin=$(meta_get binary "$meta")
          [ -n "$bin" ] && rm -f "$SCRIPTS/$bin"
          rm -f "$meta"
        fi
      done
    fi
  fi
  # Size cap: evict the least-recently-used binaries until the cache fits.
  local total=0 list="$SCRIPTS/.gc.list.$$"
  for meta in "$INDEX"/*.meta; do
    [ -e "$meta" ] || continue
    bin=$(meta_get binary "$meta")
    if [ -n "$bin" ] && [ -f "$SCRIPTS/$bin" ]; then
      total=$((total + $(file_size "$SCRIPTS/$bin")))
    fi
  done
  if [ "$total" -gt "$MAX_BYTES" ]; then
    : > "$list"
    for meta in "$INDEX"/*.meta; do
      [ -e "$meta" ] || continue
      used=$(meta_get last_used "$meta")
      [ -n "$used" ] || used=0
      bin=$(meta_get binary "$meta")
      [ -n "$bin" ] || continue
      printf '%s\t%s\t%s\n' "$used" "$meta" "$bin" >> "$list"
    done
    while IFS="$(printf '\t')" read -r used meta bin; do
      [ "$total" -le "$MAX_BYTES" ] && break
      [ -f "$SCRIPTS/$bin" ] || continue
      [ "$bin" = "$KEEP_BIN" ] && continue
      total=$((total - $(file_size "$SCRIPTS/$bin")))
      rm -f "$SCRIPTS/$bin" "$meta"
    done < <(sort -n "$list")
    rm -f "$list"
  fi
}

cache_stat() {
  local n=0 bytes=0 meta bin
  for meta in "$INDEX"/*.meta; do
    [ -e "$meta" ] || continue
    n=$((n + 1))
    bin=$(meta_get binary "$meta")
    [ -n "$bin" ] && [ -f "$SCRIPTS/$bin" ] && bytes=$((bytes + $(file_size "$SCRIPTS/$bin")))
  done
  printf 'scripts=%d bytes=%d max_bytes=%d dir=%s ttl=%s hits=%s misses=%s compiles=%s\n' \
    "$n" "$bytes" "$MAX_BYTES" "$SCRIPTS" "$TTL" "$(stats_get hits)" \
    "$(stats_get misses)" "$(stats_get compiles)"
}

cache_clean() {
  local all="${1:-}" meta bin used now
  now=$(date +%s)
  for meta in "$INDEX"/*.meta; do
    [ -e "$meta" ] || continue
    used=$(meta_get last_used "$meta")
    [ -n "$used" ] || used=0
    if [ "$all" = "--all" ] || [ "$TTL" = "0" ] || [ $((now - used)) -gt "$TTL" ]; then
      bin=$(meta_get binary "$meta")
      [ -n "$bin" ] && rm -f "$SCRIPTS/$bin"
      rm -f "$meta"
    fi
  done
  rm -f "$SCRIPTS/.gc"
  printf 'seed: cache cleaned (%s)\n' "${1:-expired entries}" >&2
}

# ---- argument handling ----------------------------------------------------

if [ "${SEED_SCRIPT_CACHE:-1}" = "0" ]; then NO_CACHE=1; fi
while [ $# -gt 0 ]; do
  case "$1" in
    cache) ACTION="cache"; shift; break ;;
    --no-cache) NO_CACHE=1; shift ;;
    --clear-cache) CLEAR_CACHE=1; shift ;;
    -h|--help) usage 0 ;;
    --) shift; break ;;
    -*) die "unknown option: $1" ;;
    *)
      if [ -z "$SRC" ]; then SRC="$1"; shift; break; else break; fi
      ;;
  esac
done

if [ "$ACTION" = "cache" ]; then
  case "${1:-stat}" in
    stat) cache_stat ;;
    clean) shift || true; cache_clean "${1:-}" ;;
    *) usage ;;
  esac
  exit 0
fi

[ -n "$SRC" ] || usage
[ "${SRC%.sd}" != "$SRC" ] || die "not a Seed source file: $SRC"
[ -f "$SRC" ] || die "no such file: $SRC"
[ -x "$SEEDC_BIN" ] || die "compiler not found: $SEEDC_BIN"
[ $# -eq 0 ] || [ "${1:-}" != "--" ] || shift

SRC_ABS=$(cd "$(dirname "$SRC")" && pwd)/$(basename "$SRC")
TARGET=$(host_target)
FLAGS="${SEED_SCRIPT_FLAGS:-}"
COMPILER_ID=$(compiler_id)

if command -v sha256sum >/dev/null 2>&1; then
  SHA=(sha256sum)
elif command -v shasum >/dev/null 2>&1; then
  SHA=(shasum -a 256)
else
  die "no SHA-256 tool (sha256sum or shasum)"
fi

mkdir -p "$INDEX" || die "cannot create cache: $INDEX"
check_plain_path "$CACHE_ROOT"
check_plain_path "$SCRIPTS"
check_plain_path "$INDEX"
chmod 700 "$CACHE_ROOT" "$SCRIPTS" 2>/dev/null || true
if [ "$CLEAR_CACHE" -eq 1 ]; then
  cache_clean --all >/dev/null 2>&1
fi

PATHKEY=$(path_hash "$SRC_ABS")
META="$INDEX/$PATHKEY.meta"
NAME=$(basename "$SRC" .sd)
SIZE=$(file_size "$SRC_ABS")
MTIME=$(file_mtime "$SRC_ABS")

# Fast path: unchanged stat + compiler + target and a cached executable.
if [ "$NO_CACHE" -eq 0 ] && [ -f "$META" ]; then
  BIN_NAME=$(meta_get binary "$META")
  BIN="$SCRIPTS/$BIN_NAME"
  if [ -n "$BIN_NAME" ] &&
     [ "$(meta_get size "$META")" = "$SIZE" ] &&
     [ "$(meta_get mtime "$META")" = "$MTIME" ] &&
     [ "$(meta_get compiler "$META")" = "$COMPILER_ID" ] &&
     [ "$(meta_get target "$META")" = "$TARGET" ] &&
     [ "$(meta_get flags "$META")" = "$FLAGS" ] &&
     [ -x "$BIN" ] && [ ! -L "$BIN" ]; then
    meta_set "$META" last_used "$(date +%s)"
    stats_bump hits
    KEEP_BIN="$BIN_NAME"
    gc
    exec "$BIN" "$@"
  fi
fi

FILES=()
while IFS= read -r line; do
  FILES+=("$line")
done < <(collect_closure "$SRC_ABS")
HASH=$(sha256_of_files "${FILES[@]}")
BIN_NAME="$NAME-$HASH"
BIN="$SCRIPTS/$BIN_NAME"

# Content hash matches: only the stat cache needs refreshing.
if [ "$NO_CACHE" -eq 0 ] && [ -f "$META" ] &&
   [ "$(meta_get hash "$META")" = "$HASH" ] &&
   [ "$(meta_get compiler "$META")" = "$COMPILER_ID" ] &&
   [ "$(meta_get target "$META")" = "$TARGET" ] &&
   [ "$(meta_get flags "$META")" = "$FLAGS" ] &&
   [ -x "$BIN" ] && [ ! -L "$BIN" ]; then
  meta_set "$META" size "$SIZE"
  meta_set "$META" mtime "$MTIME"
  meta_set "$META" last_used "$(date +%s)"
  stats_bump hits
  KEEP_BIN="$BIN_NAME"
  gc
  exec "$BIN" "$@"
fi

# Serialize compilation of the same source.
LOCK="$INDEX/$PATHKEY.lock"
tries=0
while ! mkdir "$LOCK" 2>/dev/null; do
  tries=$((tries + 1))
  [ "$tries" -gt 600 ] && die "timed out waiting for compile lock: $LOCK"
  sleep 0.1
done
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT

# Another process may have installed the binary while we waited.
if [ "$NO_CACHE" -eq 0 ] && [ -f "$META" ] &&
   [ "$(meta_get hash "$META")" = "$HASH" ] &&
   [ "$(meta_get compiler "$META")" = "$COMPILER_ID" ] &&
   [ "$(meta_get target "$META")" = "$TARGET" ] &&
   [ "$(meta_get flags "$META")" = "$FLAGS" ] &&
   [ -x "$BIN" ] && [ ! -L "$BIN" ]; then
  meta_set "$META" size "$SIZE"
  meta_set "$META" mtime "$MTIME"
  meta_set "$META" last_used "$(date +%s)"
  rmdir "$LOCK" 2>/dev/null || true
  trap - EXIT
  stats_bump hits
  KEEP_BIN="$BIN_NAME"
  gc
  exec "$BIN" "$@"
fi

stats_bump misses
stats_bump compiles
check_plain_path "$BIN"
TMP="$SCRIPTS/.tmp.$$"
rm -f "$TMP"
# shellcheck disable=SC2086
"$SEEDC_BIN" "$SRC_ABS" "$TMP" $TARGET $FLAGS ||
  { rm -f "$TMP"; die "compile failed: $SRC"; }
chmod 755 "$TMP" 2>/dev/null || true

if [ "$(uname -s)" = "Darwin" ] && command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$TMP" >/dev/null 2>&1 || true
fi

mv -f "$TMP" "$BIN" || { rm -f "$TMP"; die "cannot install $BIN"; }

{
  printf 'source=%s\n' "$SRC_ABS"
  printf 'size=%s\n' "$SIZE"
  printf 'mtime=%s\n' "$MTIME"
  printf 'hash=%s\n' "$HASH"
  printf 'binary=%s\n' "$BIN_NAME"
  printf 'compiler=%s\n' "$COMPILER_ID"
  printf 'target=%s\n' "$TARGET"
  printf 'flags=%s\n' "$FLAGS"
  printf 'created=%s\n' "$(date +%s)"
  printf 'last_used=%s\n' "$(date +%s)"
} > "$META.tmp.$$" && mv -f "$META.tmp.$$" "$META"

rmdir "$LOCK" 2>/dev/null || true
trap - EXIT
KEEP_BIN="$BIN_NAME"
gc
exec "$BIN" "$@"
