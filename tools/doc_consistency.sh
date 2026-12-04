#!/usr/bin/env bash
# Consistency gate for the normative documentation (port of
# tools/doc_consistency.py without the Python prototype). The norm of seed-lang
# is the document: this gate fails when docs/LANGUAGE.md, docs/DEVELOPMENT.md,
# spec/grammar.ebnf, spec/budget.json and the reviewed surface baseline
# (spec/surface.txt) diverge, or when the r8 corpora point at missing fixtures.
#   SEED_LANGUAGE SEED_VALIDATION SEED_GRAMMAR SEED_BUDGET SEED_SURFACE
#   SEED_R8_DIR   input overrides (used by the mutation controls)
set -u
cd "$(dirname "$0")/.." || exit 1
# budget.json is read through jq, so without it every limit compares against an
# empty string and the gate reports a content divergence that is not there.
command -v jq >/dev/null || { echo "docs: jq is required to read spec/budget.json" >&2; exit 2; }
ROOT=$(pwd)
TARGET="${SEED_TARGET_ABI:-$ROOT/spec/target-abi.txt}"
errors=""

err() { errors="$errors  - $1
"; }

surface_count() { sed -n "s/^$1 //p" "$SURFACE" | sort -u | wc -l | awk '{print $1}'; }
target_count()  { sed -n 's/^std\.[a-z]* //p' "$TARGET" | sort -u | wc -l | awk '{print $1}'; }

# corpus_fixtures LINE -> one fixture name per line
corpus_fixtures() {
    printf '%s\n' "$1" | sed 's/^CORPUS="\${R8_CORPUS:-//' | sed 's/}"$//' \
        | tr ' \t' '\n\n' | sed '/^$/d'
}

run_checks() {
    LANGUAGE=$1 VALIDATION=$2 GRAMMAR=$3 BUDGET=$4 SURFACE=$5 R8DIR=$6
    errors=""

    # 1. Budget table in LANGUAGE.md §10 vs budget.json and surface.txt.
    local rows=("Keywords|keywords" \
                "Data type names|types" \
                "Safe builtins|safe_builtins" \
                "Target ABI names|target_abi" \
                "Unsafe builtins|unsafe_builtins" \
                "Diagnostic builtins|diagnostic_builtins")
    local r label key actual limit surface_n
    for r in "${rows[@]}"; do
        IFS='|' read -r label key <<< "$r"
        local line
        line=$(awk -F'|' -v l="$label" '
            { gsub(/[ \t]/,"",l); f2=$2; gsub(/[ \t]/,"",f2) }
            f2==l {print; exit}' "$LANGUAGE")
        if [ -z "$line" ]; then
            err "LANGUAGE.md §10: row '$label' not found"; continue
        fi
        limit=$(printf '%s\n' "$line" | awk -F'|' '{if (match($3,/[0-9]+/)) print substr($3,RSTART,RLENGTH)}')
        actual=$(printf '%s\n' "$line" | awk -F'|' '{if (match($4,/[0-9]+/)) print substr($4,RSTART,RLENGTH)}')
        local blimit
        blimit=$(jq -r ".$key" "$BUDGET")
        if [ "$key" = "target_abi" ]; then
            surface_n=$(target_count)
        else
            surface_n=$(surface_count "$key")
        fi
        [ "$limit" = "$blimit" ] || err "LANGUAGE.md §10: $label limit $limit != budget.json $blimit"
        [ "$actual" = "$surface_n" ] || err "LANGUAGE.md §10: $label current $actual != surface $surface_n"
    done

    # 2. The grammar covers every type and keyword in the surface.
    local type_block for_block kw t
    type_block=$(sed -n '/^[[:space:]]*type[[:space:]]*=/,/;/p' "$GRAMMAR")
    if [ -z "$type_block" ]; then
        err "grammar.ebnf: rule 'type' not found"
    else
        while read -r t; do
            grep -qF "\"$t\"" <<<"$type_block" || err "grammar.ebnf: type '$t' missing from rule 'type'"
        done < <(sed -n 's/^types //p' "$SURFACE")
    fi
    while read -r kw; do
        grep -qF "\"$kw\"" "$GRAMMAR" || err "grammar.ebnf: keyword '$kw' missing"
    done < <(sed -n 's/^keywords //p' "$SURFACE")
    for_block=$(sed -n '/^[[:space:]]*for_stmt[[:space:]]*=/,/;/p' "$GRAMMAR")
    if [ -z "$for_block" ]; then
        err "grammar.ebnf: rule 'for_stmt' not found"
    else
        grep -q '|' <<<"$for_block" && grep -q 'expr' <<<"$for_block" \
            || err "grammar.ebnf: for_stmt does not accept the form 'for x in expr'"
    fi

    # 2b. Every name in the §7.1 builtin table must exist in the surface baseline.
    # This is the check that keeps the table from promising names the compiler does
    # not have: `read(f, n)` and `assert(cond, msg)` sat in that table for weeks
    # while the compiler refused them, and the budget gate only compared COUNTS, so
    # nothing noticed. A name in the table is a name that compiles.
    local table_names n
    table_names=$(sed -n '/^## 7\. Core builtins/,/^### 7\.2 Unsafe/p' "$LANGUAGE" \
        | sed -n 's/^| `\([a-z_0-9]*\)(.*/\1/p' | sort -u)
    if [ -z "$table_names" ]; then
        err "LANGUAGE.md §7.1: no builtin table rows found (the extractor broke)"
    fi
    while read -r n; do
        [ -n "$n" ] || continue
        { sed -n 's/^[a-z_]* //p' "$SURFACE"; sed -n 's/^std\.[a-z]* //p' "$TARGET"; } \
            | grep -qxF "$n" \
            || err "LANGUAGE.md §7: builtin '$n' is in the table but not in spec/surface.txt or spec/target-abi.txt"
    done <<< "$table_names"

    # 3. The minimum semantic contract must be written down.
    grep -qF '### 7.1.1 Ownership of builtins' "$LANGUAGE" \
        || err "LANGUAGE.md: missing the builtin ownership table (§7.1.1)"
    grep -qF 'live bytes + open files' "$LANGUAGE" \
        || err "LANGUAGE.md: mem_live is not defined as bytes + files"
    grep -qF '`str(x)`' "$LANGUAGE" && grep -qF 'numeric' "$LANGUAGE" \
        || err "LANGUAGE.md: str(x) signature does not cover numbers/rune/bool"
    grep -qF 'texto[i]' "$LANGUAGE" \
        && err "LANGUAGE.md: example uses string indexing, forbidden in §3.3"
    grep -qF 'live bytes + open files' "$VALIDATION" \
        || err "DEVELOPMENT.md: mem_live is still described as an object count"

    # 4. The r8 corpora must be consistent across stages and point at files.
    local sh_count run_count sh_first sh_second run_first line fixtures r8_fixtures missing f seen dup
    sh_count=0 sh_first="" sh_second="" run_count=0 run_first=""
    while IFS= read -r line; do
        sh_count=$((sh_count + 1))
        if [ "$sh_count" = 1 ]; then sh_first=$line; fi
        if [ "$sh_count" = 2 ]; then sh_second=$line; fi
    done < <(grep -F 'CORPUS="${R8_CORPUS:-' "$R8DIR/selfhost.sh" 2>/dev/null)
    if [ "$sh_count" != 2 ]; then
        err "selfhost.sh: expected one corpus per stage (got $sh_count)"
    else
        [ "$sh_first" = "$sh_second" ] || err "selfhost.sh: stage corpora diverge"
        fixtures=$(corpus_fixtures "$sh_first")
        [ -n "$fixtures" ] || err "selfhost.sh: empty corpus"
        dup=$(sort <<<"$fixtures" | uniq -d)
        [ -z "$dup" ] || err "selfhost.sh: duplicate fixture"
        for f in $fixtures; do
            [ -f "$R8DIR/$f.sd" ] || err "selfhost.sh: missing fixture: $f"
        done
    fi
    if [ ! -f "$R8DIR/run.sh" ]; then
        err "run.sh: missing"
    else
        while IFS= read -r line; do
            run_count=$((run_count + 1))
            if [ "$run_count" = 1 ]; then run_first=$line; fi
        done < <(grep -F 'CORPUS="${R8_CORPUS:-' "$R8DIR/run.sh")
        [ "$run_count" = 1 ] || err "run.sh: expected one corpus (got $run_count)"
    fi
    if [ "$sh_count" = 2 ] && [ "$run_count" = 1 ]; then
        missing=""
        r8_fixtures=$(corpus_fixtures "$run_first")
        while read -r f; do
            grep -qx "$f" <<<"$fixtures" || missing="$missing $f"
        done <<<"$r8_fixtures"
        [ -z "$missing" ] || err "selfhost.sh: R8 fixtures missing from self-host:$missing"
    fi
    local negatives
    if [ -f "$R8DIR/negative_cases.txt" ]; then
        negatives=$(sed '/^$/d' "$R8DIR/negative_cases.txt")
    else
        negatives=""
    fi
    [ -n "$negatives" ] || err "negative_cases.txt: missing or empty corpus"
    dup=$(sort <<<"$negatives" | uniq -d)
    [ -z "$dup" ] || err "negative_cases.txt: duplicate fixture"
    for f in $negatives; do
        [[ "$f" =~ ^[a-z0-9_]+$ ]] || err "negative_cases.txt: invalid name: '$f'"
        [ -f "$R8DIR/$f.sd" ] || err "negative_cases.txt: missing fixture: $f"
    done

    [ -z "$errors" ]
}

fails=0
if run_checks "${SEED_LANGUAGE:-$ROOT/docs/LANGUAGE.md}" \
              "${SEED_VALIDATION:-$ROOT/docs/DEVELOPMENT.md}" \
              "${SEED_GRAMMAR:-$ROOT/spec/grammar.ebnf}" \
              "${SEED_BUDGET:-$ROOT/spec/budget.json}" \
              "${SEED_SURFACE:-$ROOT/spec/surface.txt}" \
              "${SEED_R8_DIR:-$ROOT/experiments/r8}"; then
    echo "docs: ok"
else
    printf 'docs: FAIL\n%s' "$errors" >&2
    fails=$((fails + 1))
fi

# ------------------------------------------------------------ mutation control
# Each mutation below breaks one invariant; if a control still passes, the
# corresponding check is not load-bearing and this gate is weak.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
L=$ROOT/docs/LANGUAGE.md V=$ROOT/docs/DEVELOPMENT.md
G=$ROOT/spec/grammar.ebnf B=$ROOT/spec/budget.json S=$ROOT/spec/surface.txt

control() { # control NAME CMD... -> CMD must fail
    local name=$1; shift
    if run_checks "$@" >/dev/null 2>&1; then
        fails=$((fails + 1)); echo "docs self-test: control '$name' passed" >&2
    fi
}

sed '/| Keywords |/s/≤ 23/≤ 99/' "$L" > "$TMP/lang_limit.md"
control "§10 limit diverges from budget" \
    "$TMP/lang_limit.md" "$V" "$G" "$B" "$S" "$ROOT/experiments/r8"

grep -v '^keywords break$' "$S" > "$TMP/surf_short.txt"
control "surface count below §10 current" \
    "$L" "$V" "$G" "$B" "$TMP/surf_short.txt" "$ROOT/experiments/r8"

sed 's/"break"/"brk"/g' "$G" > "$TMP/gram.md"
control "keyword missing from grammar" \
    "$L" "$V" "$TMP/gram.md" "$B" "$S" "$ROOT/experiments/r8"

sed '/### 7.1.1 Ownership of builtins/d' "$L" > "$TMP/lang_sec.md"
control "ownership section missing" \
    "$TMP/lang_sec.md" "$V" "$G" "$B" "$S" "$ROOT/experiments/r8"

{ echo "Use texto[i] para indexar."; cat "$L"; } > "$TMP/lang_texto.md"
control "string indexing example present" \
    "$TMP/lang_texto.md" "$V" "$G" "$B" "$S" "$ROOT/experiments/r8"

mkdir -p "$TMP/r8a"
echo 'touch' > "$TMP/r8a/a.sd"; echo 'touch' > "$TMP/r8a/b.sd"; echo 'touch' > "$TMP/r8a/c.sd"
{ echo 'CORPUS="${R8_CORPUS:-a b}"'; echo 'CORPUS="${R8_CORPUS:-a c}"'; } > "$TMP/r8a/selfhost.sh"
echo 'CORPUS="${R8_CORPUS:-a b}"' > "$TMP/r8a/run.sh"
printf 'a\nb\n' > "$TMP/r8a/negative_cases.txt"
control "selfhost stage corpora diverge" \
    "$L" "$V" "$G" "$B" "$S" "$TMP/r8a"

{ cat "$TMP/r8a/negative_cases.txt"; echo 'a'; } > "$TMP/r8a/neg_dup.txt"
cp "$TMP/r8a/neg_dup.txt" "$TMP/r8a/negative_cases.txt"
control "duplicate negative fixture" \
    "$L" "$V" "$G" "$B" "$S" "$TMP/r8a"

[ "$fails" = 0 ] || exit 1
