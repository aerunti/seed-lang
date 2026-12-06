#!/bin/sh
# Re-record the goldens consumed by run_diff.sh and run_mem.sh from the
# current seed0 (contract §9). Review the resulting git diff before
# committing: a golden change means the reference behavior changed.
#
#   SEED0_BIN=...  interpreter to run seedc.sd with (default bootstrap/seed0)
#   ONLY=...       restrict the corpus leg to examples matching this pattern
set -u
cd "$(dirname "$0")/../.." || exit 1
SEED0=${SEED0_BIN:-bootstrap/seed0}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
G=tests/bootstrap/goldens
mkdir -p "$G/corpus"

norm() {
    sed "s|$TMP|@TMP@|g" "$1" > "$1.norm"
}

for f in tests/bootstrap/positive/*.sd tests/bootstrap/runtime/*.sd; do
    name=$(basename "$f" .sd)
    rm -f "$TMP/of"
    "$SEED0" "$f" -- "$TMP/of" >"$TMP/s" 2>"$TMP/e"
    rc=$?
    echo "$rc" > "$G/$name.rc"
    norm "$TMP/s"; mv "$TMP/s.norm" "$G/$name.out"
    norm "$TMP/e"; mv "$TMP/e.norm" "$G/$name.err"
    rm -f "$G/$name.file"
    if [ -e "$TMP/of" ]; then
        cp "$TMP/of" "$G/$name.file"
    fi
done

for f in examples/${ONLY:-*}.sd; do
    name=$(basename "$f" .sd)
    rm -f "$TMP/a.elf" "$TMP/b.elf"
    "$SEED0" compiler/seedc.sd -- "$f" "$TMP/a.elf" >"$TMP/s" 2>"$TMP/e"
    rc=$?
    # A recorded sha is a promise that this tree emits those exact bytes, so
    # nothing is written unless two independent compiles of the input agree.
    if ! "$SEED0" compiler/seedc.sd -- "$f" "$TMP/b.elf" >/dev/null 2>&1; then
        echo "SKIP: $f second compile failed" >&2
        continue
    fi
    if [ "$rc" = 0 ] && ! cmp -s "$TMP/a.elf" "$TMP/b.elf"; then
        echo "SKIP: $f is not deterministic, nothing recorded" >&2
        continue
    fi
    echo "$rc" > "$G/corpus/$name.rc"
    norm "$TMP/e"; mv "$TMP/e.norm" "$G/corpus/$name.err"
    rm -f "$G/corpus/$name.sha"
    if [ "$rc" = 0 ] && [ -s "$TMP/a.elf" ]; then
        sha256sum "$TMP/a.elf" | cut -d' ' -f1 > "$G/corpus/$name.sha"
    fi
done

rm -f "$TMP/o1"
if ! "$SEED0" tests/bootstrap/mem/m_loop_heavy.sd -- "$TMP/o1"; then
    echo "mem probe run failed; refusing to record" >&2
    exit 1
fi
cp "$TMP/o1" "$G/m_loop_heavy.file"

echo "recorded goldens into $G"
