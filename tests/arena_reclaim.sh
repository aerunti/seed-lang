#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FIX="$ROOT/tests/arena_reclaim"
TMP=$(mktemp -d)
trap 'rc=$?; if [ "$rc" -eq 0 ]; then rm -rf "$TMP"; else printf "arena-reclaim: failure artifacts: %s\n" "$TMP" >&2; fi' EXIT
[ -x "$ROOT/bootstrap/seed0" ] || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1
NC_ERR="$TMP/native.err"
NC_PATH="$(SEED_ROOT="$ROOT" "${SEED0:-$ROOT/bootstrap/seed0}" \
  "$ROOT/tools/seed/native_compiler.sd" 2>"$NC_ERR")" || true
NC_NOTE="$(cat "$NC_ERR")"
[ -n "$NC_PATH" ] && [ -x "$NC_PATH" ] \
  || { printf '%s\n' "arena-reclaim: ${NC_NOTE:-native compiler unavailable}" >&2; exit 1; }
"${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$FIX/trace.c" -o "$TMP/trace"
mkdir -p "$TMP/compiler" "$TMP/plain-run" "$TMP/traced-run" "$TMP/mutant-run"
cp "$ROOT"/compiler/*.sd "$TMP/compiler/"

build_probe() {
    local mutant=$1
    local mode=${2:-}
    awk -v unit=runtime -v mutant="$mutant" -v mode="$mode" -f "$FIX/instrument.awk" \
        "$ROOT/compiler/runtime.sd" > "$TMP/compiler/runtime.sd"
    cat "$ROOT/compiler/cg_helpers.sd" \
        "$ROOT/compiler/cg_expr.sd" \
        "$ROOT/compiler/cg_memory.sd" \
        "$ROOT/compiler/cg_aggregates.sd" \
        "$ROOT/compiler/cg_io_tasks.sd" \
        "$ROOT/compiler/cg_control.sd" \
        "$ROOT/compiler/cg_function.sd" > "$TMP/codegen.raw.sd"
    awk -v unit=codegen -v mutant="$mutant" -v mode="$mode" -f "$FIX/instrument.awk" \
        "$TMP/codegen.raw.sd" > "$TMP/compiler/codegen.sd"
    timeout 600 "$NC_PATH" "$TMP/compiler/seedc.sd" "$TMP/probe" > "$TMP/build.out" 2> "$TMP/build.err" || {
        printf 'arena-reclaim: probe compiler failed (%s)\n' "$mutant" >&2
        return 1
    }
    chmod +x "$TMP/probe"
}

compile_case() {
    local compiler=$1 name=$2 output=$3
    timeout 60 "$compiler" "$FIX/$name.sd" "$output" > "$TMP/compile.out" 2> "$TMP/compile.err"
    chmod +x "$output"
}

build_probe ""
for name in containers maps structs strings transfers consumers early ref_returns assignments assignments_fields assignments_maps paths; do
    compile_case "$NC_PATH" "$name" "$TMP/plain"
    (cd "$TMP/plain-run" && timeout 30 "$TMP/plain" alpha beta gamma delta) > "$TMP/plain.out" 2> "$TMP/plain.err"
    cmp "$FIX/$name.out" "$TMP/plain.out"
    test ! -s "$TMP/plain.err"
    compile_case "$TMP/probe" "$name" "$TMP/traced"
    poison=0
    case "$name" in assignments*) poison=1;; esac
    (cd "$TMP/traced-run" && ARENA_POISON_RELEASE="$poison" timeout 60 "$TMP/trace" "$TMP/$name.report" "$TMP/traced" alpha beta gamma delta) > "$TMP/traced.out" 2> "$TMP/traced.err" || {
        printf 'arena-reclaim: trace failed (%s)\n' "$name" >&2
        while IFS= read -r line; do printf '%s\n' "$line" >&2; done < "$TMP/$name.report"
        exit 1
    }
    cmp "$FIX/$name.out" "$TMP/traced.out"
    cmp "$TMP/plain.err" "$TMP/traced.err"
    if [ "$name" = strings ]; then
        printf 'arena-file' > "$TMP/file.expected"
        cmp "$TMP/file.expected" "$TMP/plain-run/arena-string.txt"
        cmp "$TMP/file.expected" "$TMP/traced-run/arena-string.txt"
    fi
    if [ "$name" = consumers ]; then
        printf 'abcabc' > "$TMP/file.expected"
        cmp "$TMP/file.expected" "$TMP/plain-run/arena-consumer.txt"
        cmp "$TMP/file.expected" "$TMP/traced-run/arena-consumer.txt"
    fi
    if [ "$name" = paths ]; then
        printf '\000\000\000\000\000\000\000\000' > "$TMP/file.expected"
        cmp "$TMP/file.expected" "$TMP/plain-run/arena-probe.txt"
        cmp "$TMP/file.expected" "$TMP/traced-run/arena-probe.txt"
    fi
    awk -v name="$name" '
        name == "containers" && /bytes=[1-9][0-9]* buf=[1-9][0-9]* list=[1-9][0-9]*/ { found=1 }
        name == "maps" && /map=[1-9][0-9]*/ { found=1 }
        name == "structs" && /list=[1-9][0-9]*/ { found=1 }
        name == "strings" && /heap=[1-9][0-9]* immortal=[1-9][0-9]* args=4 slices=[1-9][0-9]* empty=[1-9][0-9]*/ { found=1 }
        name == "transfers" && /^moves bytes=4 list=3 adoptions_bytes=4 adoptions_list=3 empty_bytes=2 empty_list=2$/ { found=1 }
        name == "consumers" && /^moves bytes=[1-9][0-9]* list=[1-9][0-9]* adoptions_bytes=[1-9][0-9]* adoptions_list=[1-9][0-9]*/ { found=1 }
        name == "early" && /^payload_transfers=5$/ { found=1 }
        name ~ /^assignments/ && /^poisoned=[1-9][0-9]*$/ { found=1 }
        name == "assignments_maps" && /^map_replacements heap=3 static=4$/ { maps=1 }
        name == "ref_returns" && /^moves bytes=0 list=2 adoptions_bytes=0 adoptions_list=2 empty_bytes=0 empty_list=0$/ { found=1 }
        name == "paths" && /^strings=[0-9][0-9]* heap=1 immortal=[0-9][0-9]*/ { found=1 }
        /^release descriptor=0x[0-9a-f]+ kind=1 id=[0-9][0-9]* base=0x[0-9a-f]+$/ { pathrel = 1 }
        name == "containers" && /^alloc / { regions[$6]=1 }
        END {
            if (name == "containers") {
                for (region in regions) region_count++
                if (region_count < 2) exit 1
            }
            if (name == "assignments_maps" && !maps) exit 1
            if (name == "paths") exit !(found && pathrel)
            exit !found
        }
    ' "$TMP/$name.report"
    printf 'arena-reclaim: %s exact bases and payloads verified\n' "$name"
done
for mutant in offset-plus offset-minus map-plus map-minus map-count map-cap shallow-struct string-slice-interior string-owner-omitted string-static-owner return-pointer-omitted adopt-pointer-omitted map-copy-omitted map-static-release; do
    build_probe "$mutant"
    name=maps
    reason='base mismatch'
    case "$mutant" in
        offset-*) name=containers;;
        shallow-struct) name=structs; reason='shared exclusive backing';;
        string-*) name=strings; reason='string owner mismatch';;
        return-pointer-omitted|adopt-pointer-omitted) name=transfers; reason='transfer source not invalidated';;
        map-copy-omitted) name=assignments_maps; reason='Map replacement payload mismatch';;
        map-static-release) name=assignments_maps; reason='descriptor refers to unrecorded/static address';;
    esac
    compile_case "$TMP/probe" "$name" "$TMP/mutant"
    rc=0
    (cd "$TMP/mutant-run" && timeout 60 "$TMP/trace" "$TMP/mutant.report" "$TMP/mutant" alpha beta gamma delta) > "$TMP/mutant.out" 2> "$TMP/mutant.err" || rc=$?
    test "$rc" = 1
    awk -v reason="$reason" 'index($0, "arena-reclaim: FAIL: " reason) { found=1 } END { exit !found }' "$TMP/mutant.report"
    if [ "$name" = transfers ]; then
        test ! -s "$TMP/mutant.out"
        test ! -s "$TMP/mutant.err"
    fi
    if [ "$name" = assignments_maps ]; then
        if [ "$mutant" = map-static-release ]; then
            awk 'NR <= 15' "$FIX/assignments_maps.out" > "$TMP/map-mutant.expected"
        else
            printf '84\n' > "$TMP/map-mutant.expected"
        fi
        cmp "$TMP/map-mutant.expected" "$TMP/mutant.out"
        test ! -s "$TMP/mutant.err"
    fi
    printf 'arena-reclaim: rejected applied mutant %s\n' "$mutant"
done
build_probe assignment-release-first
compile_case "$TMP/probe" assignments "$TMP/mutant"
(cd "$TMP/mutant-run" && ARENA_POISON_RELEASE=1 timeout 60 "$TMP/trace" "$TMP/mutant.report" "$TMP/mutant" alpha beta gamma delta) > "$TMP/mutant.out" 2> "$TMP/mutant.err"
{
    printf '\245\245\245\n\245\245\245\n3\n0\n11\n0\n4\n4\n0\n'
    awk 'NR > 9' "$FIX/assignments.out"
} > "$TMP/early.expected"
cmp "$TMP/early.expected" "$TMP/mutant.out"
test ! -s "$TMP/mutant.err"
if cmp -s "$FIX/assignments.out" "$TMP/mutant.out"; then
    printf '%s\n' 'arena-reclaim: early release mutant unexpectedly preserved its payload' >&2
    exit 1
fi
printf '%s\n' 'arena-reclaim: rejected applied mutant assignment-release-first with exact poisoned payload'
build_probe "" scan
for name in reuse nested regions sizes io_rounds tasks_scan; do
    compile_case "$TMP/probe" "$name" "$TMP/traced"
    rc=0
    (cd "$TMP/traced-run" && timeout 60 "$TMP/trace" "$TMP/$name.report" "$TMP/traced") > "$TMP/traced.out" 2> "$TMP/traced.err" || rc=$?
    probe=scan
    if [ "$name" = tasks_scan ] && [ "$rc" != 0 ]; then
        printf 'arena-reclaim: %s died under the scan probe; retrying with the scantask probe\n' "$name" >&2
        build_probe "" scantask
        compile_case "$TMP/probe" "$name" "$TMP/traced"
        probe=scantask
        (cd "$TMP/traced-run" && ARENA_SCAN_ONLY=1 timeout 60 "$TMP/trace" "$TMP/$name.report" "$TMP/traced") > "$TMP/traced.out" 2> "$TMP/traced.err" || rc=$?
    fi
    [ "$rc" = 0 ] || {
        printf 'arena-reclaim: scan trace failed (%s)\n' "$name" >&2
        while IFS= read -r line; do printf '%s\n' "$line" >&2; done < "$TMP/$name.report"
        exit 1
    }
    cmp "$FIX/$name.out" "$TMP/traced.out"
    test ! -s "$TMP/traced.err"
    awk -v name="$name" '
        /^reset / {
            resets++
            cur = $3
            sub(/^cursor=/, "", cur)
            if (last != "" && cur + 0 > last + 0) order = 1
            last = cur
        }
        /^scan / {
            if ($NF == "result=decline_walk") walk++
            if ($NF == "result=decline_region") region++
        }
        /^alloc / {
            split($NF, reused_kv, "=")
            if (reused_kv[2] + 0 > 0) reused++
            split($4, size_kv, "=")
            if (size_kv[2] == 0) zero = 1
        }
        END {
            if (name == "reuse") exit !(resets >= 3 && reused >= 1)
            if (name == "nested") exit !(resets >= 2 && walk >= 2 && !order)
            if (name == "regions") exit !(resets >= 2 && region >= 2)
            if (name == "sizes") exit !(resets >= 1 && reused >= 1 && zero)
            if (name == "io_rounds") exit !(resets >= 4 && walk == 0 && reused >= 1)
            if (name == "tasks_scan") exit !(resets >= 1 && region >= 1)
            exit 1
        }
    ' "$TMP/$name.report"
    printf 'arena-reclaim: %s scan and reset invariants verified (%s probe)\n' "$name" "$probe"
done
build_probe scan-state-omitted scan
compile_case "$TMP/probe" nested "$TMP/mutant"
rc=0
(cd "$TMP/mutant-run" && timeout 60 "$TMP/trace" "$TMP/scan-mutant.report" "$TMP/mutant") > "$TMP/scan-mutant.out" 2> "$TMP/scan-mutant.err" || rc=$?
test "$rc" = 1
awk 'index($0, "scan reset reclaimed a live allocation") { found=1 } END { exit !found }' "$TMP/scan-mutant.report"
printf '%s\n' 'arena-reclaim: rejected applied mutant scan-state-omitted with a deterministic live-allocation failure'
build_probe reset-store-omitted scan
compile_case "$TMP/probe" reuse "$TMP/mutant"
rc=0
(cd "$TMP/mutant-run" && timeout 60 "$TMP/trace" "$TMP/scan-mutant.report" "$TMP/mutant") > "$TMP/scan-mutant.out" 2> "$TMP/scan-mutant.err" || rc=$?
test "$rc" = 0
cmp "$FIX/reuse.out" "$TMP/scan-mutant.out"
test ! -s "$TMP/scan-mutant.err"
if awk '/^reset / { resets++ } END { exit !(resets >= 3) }' "$TMP/scan-mutant.report"; then
    printf '%s\n' 'arena-reclaim: reset-store-omitted mutant unexpectedly recorded resets' >&2
    exit 1
fi
printf '%s\n' 'arena-reclaim: rejected applied mutant reset-store-omitted with no reset recorded'
printf '%s\n' 'arena-reclaim: bases, exclusive copies, provenance, transfers, assignment survivors, scan/reset invariants and buffer zeroing verified (seventeen mutants)'
