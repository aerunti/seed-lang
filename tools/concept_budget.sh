#!/usr/bin/env bash
# Concept budget gate.
#
# Two reviewed baselines are counted:
#   spec/surface.txt     the language: keywords, types and builtins
#   spec/target-abi.txt  target/ISA names the compiler knows but the language
#                        does not own (std.isa, std.os, std.bare)
#
# The split is what keeps "the language is small" honest while the compiler
# still implements OS and crypto fast paths. A name in one file must not appear
# in the other.
#   SEED_SURFACE SEED_TARGET_ABI SEED_BUDGET  override inputs (mutation controls)
set -u
cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd)

target_names() { sed -n 's/^std\.[a-z]* //p' "$1" | sort -u; }

run_checks() {
    local surface=$1 target=$2 budget=$3 failed=0
    local cats=(keywords types safe_builtins unsafe_builtins diagnostic_builtins)
    printf '%-22s %6s %10s\n' dimension current budget
    for c in "${cats[@]}"; do
        local actual limit
        actual=$(sed -n "s/^$c //p" "$surface" | sort -u | wc -l)
        limit=$(jq -r ".$c" "$budget")
        local mark=ok
        if [ "$actual" -gt "$limit" ]; then mark=OVER; failed=1; fi
        printf '%-22s %6s %10s  %s\n' "$c" "$actual" "$limit" "$mark"
    done

    local tactual tlimit
    tactual=$(target_names "$target" | wc -l)
    tlimit=$(jq -r '.target_abi' "$budget")
    local tmark=ok
    if [ "$tactual" -gt "$tlimit" ]; then tmark=OVER; failed=1; fi
    printf '%-22s %6s %10s  %s\n' "target_abi" "$tactual" "$tlimit" "$tmark"

    for pair in "safe_builtins unsafe_builtins" "safe_builtins diagnostic_builtins" \
                "unsafe_builtins diagnostic_builtins" "keywords types"; do
        set -- $pair
        local overlap
        overlap=$(comm -12 <(sed -n "s/^$1 //p" "$surface" | sort -u) \
                           <(sed -n "s/^$2 //p" "$surface" | sort -u))
        if [ -n "$overlap" ]; then
            failed=1
            echo "overlap $1/$2: $(echo "$overlap" | tr '\n' ' ')"
        fi
    done

    # A target name is not a language name. If the same spelling appears in both
    # files the split is a lie and the budget undercounts the language.
    local cross
    cross=$(comm -12 <(sed -n 's/^[a-z_]* //p' "$surface" | sort -u) \
                       <(target_names "$target"))
    if [ -n "$cross" ]; then
        failed=1
        echo "overlap language/target_abi: $(echo "$cross" | tr '\n' ' ')"
    fi

    # Every target line must name its module, and no name may be declared twice.
    local bad dup
    bad=$(grep -v '^#' "$target" | sed '/^$/d' | grep -vE '^std\.(isa|mem|os|bare) [a-z_0-9]+$' || true)
    if [ -n "$bad" ]; then
        failed=1
        echo "target-abi: malformed line(s): $(echo "$bad" | tr '\n' ' ')"
    fi
    dup=$(target_names "$target" | uniq -d)
    if [ -n "$dup" ]; then
        failed=1
        echo "target-abi: duplicate name(s): $(echo "$dup" | tr '\n' ' ')"
    fi

    [ "$failed" = 0 ]
}

TARGET="${SEED_TARGET_ABI:-$ROOT/spec/target-abi.txt}"
fails=0
if run_checks "${SEED_SURFACE:-$ROOT/spec/surface.txt}" "$TARGET" \
              "${SEED_BUDGET:-$ROOT/spec/budget.json}"; then
    echo "budget: ok"
else
    echo "budget: FAIL" >&2; fails=$((fails + 1))
fi

# ------------------------------------------------------------ mutation control
# The gate must refuse an over-budget category, an overlapping pair and an
# overlapping language/target name; if a control passes, the counting is broken.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
limit=$(jq -r .safe_builtins "${SEED_BUDGET:-$ROOT/spec/budget.json}")
# The generator must exceed the cap: a fixed count at or under it makes the control vacuous.
seq 1 $((limit + 1)) | awk -v n=$((limit + 1)) 'NR<=n {print "safe_builtins b" $1}' > "$TMP/over.txt"
if run_checks "$TMP/over.txt" "$TARGET" "${SEED_BUDGET:-$ROOT/spec/budget.json}" >/dev/null 2>&1; then
    fails=$((fails + 1)); echo "budget self-test: over-budget control passed" >&2
fi
printf 'safe_builtins x\nunsafe_builtins x\n' > "$TMP/dup.txt"
if run_checks "$TMP/dup.txt" "$TARGET" "${SEED_BUDGET:-$ROOT/spec/budget.json}" >/dev/null 2>&1; then
    fails=$((fails + 1)); echo "budget self-test: overlap control passed" >&2
fi

# A target list with one name more than the cap must be refused.
cp "$TARGET" "$TMP/target-over.txt"
tlimit=$(jq -r .target_abi "${SEED_BUDGET:-$ROOT/spec/budget.json}")
seq 1 $((tlimit + 1)) | awk -v n=$((tlimit + 1)) 'NR<=n {print "std.isa extra" $1}' >> "$TMP/target-over.txt"
if run_checks "${SEED_SURFACE:-$ROOT/spec/surface.txt}" "$TMP/target-over.txt" \
              "${SEED_BUDGET:-$ROOT/spec/budget.json}" >/dev/null 2>&1; then
    fails=$((fails + 1)); echo "budget self-test: target over-budget control passed" >&2
fi

# A target name that is also a language name must be refused.
printf 'safe_builtins print\n' > "$TMP/target-cross.txt"
if run_checks "${SEED_SURFACE:-$ROOT/spec/surface.txt}" "$TMP/target-cross.txt" \
              "${SEED_BUDGET:-$ROOT/spec/budget.json}" >/dev/null 2>&1; then
    fails=$((fails + 1)); echo "budget self-test: language/target overlap control passed" >&2
fi

[ "$fails" = 0 ] || exit 1
