#!/usr/bin/env bash
# Shell twin of the retired tests/test_seedc_alloc.py: verifies allocator
# limits in binaries emitted by seedc, compiled through the C stage-0.
# Contract since the arena-growth slice: allocations past the initial
# 64 MiB arena succeed (rt_alloc maps a fresh region); only invalid sizes
# — negative or overflowing — fail closed with the memory diagnostic.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "seedc-alloc: FAIL $*" >&2; exit 1; }

SEED0="${SEED0:-$ROOT/bootstrap/seed0}"
if [ ! -x "$SEED0" ]; then
    built="$TMP/seed0"
    cc -std=c11 -O2 -Wall -Wextra -I "$ROOT/bootstrap" \
        $(ls "$ROOT"/bootstrap/*.c | sort) -o "$built" \
        || fail "stage-0 build failed"
    SEED0="$built"
fi

# run_source <code> -> sets RC/OUT/ERR for the compiled program
run_source() {
    printf '%s\n' "$1" > "$TMP/allocation.sd"
    (cd "$ROOT" && timeout 300 "$SEED0" compiler/seedc.sd -- \
        "$TMP/allocation.sd" "$TMP/allocation.elf") >/dev/null 2>&1 \
        || fail "compile failed for: $1"
    chmod +x "$TMP/allocation.elf"
    OUT="$TMP/case.out"; ERR="$TMP/case.err"
    timeout 30 "$TMP/allocation.elf" > "$OUT" 2> "$ERR"
    RC=$?
}

# 1. allocation at the initial arena limit
run_source 'fn main() { let b = buffer(67108864); print(len(b)); }'
[ "$RC" -eq 0 ] || fail "arena limit: exit $RC ($(cat "$ERR"))"
[ "$(cat "$OUT")" = "67108864" ] || fail "arena limit: stdout '$(cat "$OUT")'"

# 2. one byte past the initial arena grows
run_source 'fn main() { let b = buffer(67108865); print(len(b)); }'
[ "$RC" -eq 0 ] || fail "arena growth: exit $RC ($(cat "$ERR"))"
[ "$(cat "$OUT")" = "67108865" ] || fail "arena growth: stdout '$(cat "$OUT")'"

# 3. negative and overflowing sizes fail closed
for size in -1 9223372036854775807; do
    run_source "fn main() { let b = buffer($size); print(len(b)); }"
    [ "$RC" -eq 1 ] || fail "size $size: exit $RC, expected 1"
    grep -qF 'out of memory' "$ERR" || fail "size $size: stderr lacks 'out of memory'"
done

# 4. 34 rounds of 2 MiB are served by growth, not by an out-of-memory exit
run_source 'fn main() { let i = 0; while i < 34 { let b = buffer(2097152); i = i + 1; } }'
[ "$RC" -eq 0 ] || fail "repeated growth: exit $RC ($(cat "$ERR"))"

echo "seedc-alloc: ok"
