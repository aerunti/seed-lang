#!/bin/sh
# P2d differential gate: seed0 against reviewed goldens (contract §9).
#   SEED0_BIN=...  alternate seed0 (e.g. sanitizer build)
#   SEED0_SKIP_CORPUS=1  skip the seedc corpus (fast local loop)
# Exit 0 = every check matches the recorded goldens. The former reference
# side (the Python prototype) is gone from this gate: direct runs and the
# seedc corpus compare against tests/bootstrap/goldens, re-recorded
# deliberately with tests/record_goldens.sh.
set -u
cd "$(dirname "$0")/../.." || exit 1
ROOT=$(pwd)
SEED0=${SEED0_BIN:-$ROOT/bootstrap/seed0}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export ASAN_OPTIONS=detect_leaks=0
export UBSAN_OPTIONS=print_stacktrace=1
G=tests/bootstrap/goldens

fails=0
fail() { fails=$((fails + 1)); echo "FAIL: $1"; }

norm() {
    sed "s|$TMP|@TMP@|g" "$1" > "$1.norm"
}

# ------------------------------------------------------------ direct runs
for f in tests/bootstrap/positive/*.sd tests/bootstrap/runtime/*.sd; do
    name=$(basename "$f" .sd)
    rm -f "$TMP/o1"
    "$SEED0" "$f" -- "$TMP/o1" >"$TMP/s1" 2>"$TMP/e1"; rc1=$?
    [ "$rc1" = "$(cat "$G/$name.rc")" ] || {
        fail "$f rc $rc1/want $(cat "$G/$name.rc")"; continue; }
    norm "$TMP/s1"
    cmp -s "$TMP/s1.norm" "$G/$name.out" || { fail "$f stdout"; continue; }
    norm "$TMP/e1"
    if ! cmp -s "$TMP/e1.norm" "$G/$name.err"; then
        fail "$f stderr"
        echo "  seed0: $(cat "$TMP/e1")"
        echo "  want:  $(cat "$G/$name.err")"
        continue
    fi
    if [ -e "$G/$name.file" ]; then
        cmp -s "$TMP/o1" "$G/$name.file" || { fail "$f output file"; continue; }
    elif [ -e "$TMP/o1" ]; then
        fail "$f unexpected output file"; continue
    fi
done

# ------------------------------------------------------------ negative gate
for f in tests/bootstrap/negative/*.sd; do
    exp="${f%.sd}.err"
    out=$("$SEED0" "$f" 2>&1 >/dev/null)
    rc=$?
    [ "$rc" -ne 0 ] || { fail "$f expected rejection, got rc 0"; continue; }
    got=$(echo "$out" | sed "s|^[^ ]*$(basename "$f"):|FILE:|")
    [ "$got" = "$(cat "$exp")" ] || {
        fail "$f rejection text"
        echo "  got:  $got"
        echo "  want: $(cat "$exp")"
    }
done

# ------------------------------------------------------------ seedc corpus
# seed0 compiling seedc.sd must reproduce, per example, the recorded ELF
# (accepted) or refusal text (rejected), and must be deterministic: the
# same input compiled twice gives byte-identical output.
if [ "${SEED0_SKIP_CORPUS:-0}" != 1 ]; then
    for f in examples/*.sd; do
        name=$(basename "$f" .sd)
        rm -f "$TMP/a.elf" "$TMP/b.elf"
        "$SEED0" compiler/seedc.sd -- "$f" "$TMP/a.elf" \
            >"$TMP/s1" 2>"$TMP/e1"; rc1=$?
        [ "$rc1" = "$(cat "$G/corpus/$name.rc")" ] || {
            fail "corpus $f rc $rc1/want $(cat "$G/corpus/$name.rc")"; continue; }
        norm "$TMP/e1"
        cmp -s "$TMP/e1.norm" "$G/corpus/$name.err" || {
            fail "corpus $f stderr"; continue; }
        if [ "$rc1" = 0 ]; then
            got=$(sha256sum "$TMP/a.elf" | cut -d' ' -f1)
            [ "$got" = "$(cat "$G/corpus/$name.sha")" ] || {
                fail "corpus $f ELF sha $got"; continue; }
            "$SEED0" compiler/seedc.sd -- "$f" "$TMP/b.elf" \
                >/dev/null 2>&1 || { fail "corpus $f second compile"; continue; }
            cmp -s "$TMP/a.elf" "$TMP/b.elf" || fail "corpus $f not deterministic"
        fi
    done
fi

echo "seed0 differential: fails=$fails"
[ "$fails" = 0 ]
