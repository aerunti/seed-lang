#!/usr/bin/env bash
# Shell twin of measure.py: builds every corpus target for every workload,
# verifies each binary against the oracle (reference.sh) before timing,
# samples in alternating order and writes the results JSON consumed by
# report.sh/controls.sh. Every measured number comes from runner.c, not from
# this process, so the cost of the harness is never charged to a row.
#
# Sourced (not executed) by experiments/comparative/codegen.sh.
set -u
export LC_ALL=C

MHERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MROOT="$(cd "$MHERE/../.." && pwd)"
MCORPUS="$MHERE/corpus"
MSCHEMA="seed-core/comparative/1"
MSEEDC_SOURCE="$MROOT/compiler/seedc.sd"
MCONTRACT="stdin n; verified before timing; warm-up + median of samples"

MARTIFACT="$MHERE/scratch/seedc-native"
MCACHE="$MHERE/scratch/seedc-cache"

# name n parity_n timeout tier kind: the micro tier keeps the historical
# mechanism rows; the core tier reads a generated text input. `--tier` filters
# the list; `--only` overrides the filter so a fixture can still be measured.
MWL_NAMES=(sum prime sieve collatz fib sort chunk sweep resscope wordcount sortfield logscan)
MWL_N=(50000000 5000000 5000000 1000000 34 3000000 524288 50000 8000 10000000 10000000 10000000)
MWL_PARITY=(50000 5000 50000 2000 18 10000 8192 1000 200 100000 100000 100000)
MWL_TIMEOUT=(60 120 60 180 120 180 60 120 120 120 180 120)
MWL_TIERS=(micro micro micro micro micro micro micro micro micro core core core)
MWL_KINDS=(numeric numeric numeric numeric numeric numeric numeric numeric numeric text text text)

# targets, roles and descriptions in report order. The charter names two
# references: C and Rust. Go and Zig are the two rows added in 2026-11-15,
# chosen because each answers a question C and Rust cannot: Go is a
# garbage-collected runtime with a large static image (it prices seed-core's "no
# runtime" claim), Zig is the closest modern peer (no runtime, no GC, small
# binaries), so losing to it is the useful finding. The predecessor seed-lang
# column was retired on 2026-11-20; it had three workloads without sources and
# could never pass --strict. Python is deliberately absent: an interpreter is
# the old prototype row by another name, retired in 2026-11-09.
MT_TARGETS=(c-O2 rust-O go-O zig-O seed-native c-O0)
MT_ROLES=(perf perf perf perf perf diag)
MT_DESC=("C, control declared by the charter" "Rust, optimised release" \
         "Go, default build (GC runtime)" "Zig, ReleaseFast (no runtime, no GC)" \
         "seed-core native compiler" "C without optimisation, diagnostic only")

sha256_file() { sha256sum -- "$1" | cut -d' ' -f1; }

# microseconds since the epoch, as an integer bash can subtract
_micros() { printf '%s' "${EPOCHREALTIME/./}"; }

# engine_digest [root] — the bytes of the engine that builds this tree's rows.
# Names are hashed with their contents, so a rename is a new engine as well.
# Since the M2a split the seedc module closure is bound, not just seedc.sd.
engine_digest() {
    local root="${1:-$MROOT}" f u
    # Units come from the current seed_units tool run under seed0 when
    # both have been built; without them the digest binds only the named
    # files (the 2026-12-09 restoration; seed_units.sh is gone).
    {
        for f in "$root"/bootstrap/*.c "$root"/bootstrap/*.h \
                 "$root/bootstrap/Makefile" "$root/compiler/seedc.sd" \
                 "$root/tools/seed/seedbuild.sd"; do
            printf '%s\0' "${f#"$root"/}"
            cat -- "$f"
        done
        if [ -x "$root/.build/seed0" ] && [ -f "$root/tools/seed/seed_units.sd" ]; then
            for u in $(cd "$root" && ./.build/seed0 tools/seed/seed_units.sd -- compiler seedc.sd 2>/dev/null); do
                [ "$u" = seedc.sd ] && continue
                printf '%s\0' "compiler/$u"
                cat -- "$root/compiler/$u"
            done
        fi
    } | sha256sum | cut -c1-16
}

# native_compiler: builds (or finds) the seedc the rows are measured with.
# Sets NC_PATH (empty on failure) and NC_NOTE (the provenance string).
native_compiler() {
    NC_PATH=""; NC_NOTE=""
    if [ -n "${SEEDC_NATIVE:-}" ]; then
        NC_PATH="$SEEDC_NATIVE"
        NC_NOTE="named by SEEDC_NATIVE: not built from the tracked seedc source"
        return 0
    fi
    local cache="${SEED_NATIVE_CACHE:-$MCACHE}"
    mkdir -p "$(dirname "$MARTIFACT")"
    echo "comparative: resolving the native compiler from compiler/seedc.sd (a cache miss costs several minutes)" >&2
    local start out rc=0 secs state
    start=$(_micros)
    make -C "$MROOT/bootstrap" >/dev/null 2>&1 || true
    out=$(cd "$MROOT" && timeout 3600 ./bootstrap/seed0 tools/seed/seedbuild.sd -- build \
        "$MSEEDC_SOURCE" --out "$MARTIFACT" --cache "$cache" 2>&1) || rc=$?
    secs=$(awk -v a="$start" -v b="$(_micros)" 'BEGIN{printf "%d", (b-a)/1e6+0.5}')
    if [ "$rc" -ne 0 ]; then
        local detail
        detail=$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | tail -1)
        NC_NOTE="native compiler build failed: ${detail:-no output}"
        NC_PATH=""
        return 0
    fi
    if printf '%s' "$out" | grep -q hit; then state="cache hit"; else state="rebuilt"; fi
    NC_PATH="$MARTIFACT"
    NC_NOTE="built from compiler/seedc.sd ($state in ${secs}s, source sha256 $(sha256_file "$MSEEDC_SOURCE" | cut -c1-12))"
}

declare -A TC_PATH TC_FLAGS TC_VERSION TC_SHA TC_RESOLVED TC_PROV

tc_probe() { # identity of the toolchain that actually runs
    local key="$1" path="${TC_PATH[$1]}" line
    case "$key" in
        go-O) line=$(timeout 30 "$path" version 2>/dev/null | sed '/^[[:space:]]*$/d' | head -1) || true ;;
        zig-O) line=$(timeout 30 "$path" version 2>/dev/null | sed '/^[[:space:]]*$/d' | head -1) || true ;;
        *) line=$(timeout 30 "$path" --version 2>/dev/null | sed '/^[[:space:]]*$/d' | head -1) || true ;;
    esac
    TC_VERSION[$key]="${line:-version unavailable: no output}"
    TC_RESOLVED[$key]="$(realpath -- "$path")"
    TC_SHA[$key]="$(sha256_file "${TC_RESOLVED[$key]}")"
}

discover() { # resolves every toolchain once; absent tools stay empty -> SKIP
    local k cand
    for k in "${MT_TARGETS[@]}"; do
        TC_PATH[$k]=""; TC_FLAGS[$k]=""; TC_VERSION[$k]=""
        TC_SHA[$k]=""; TC_RESOLVED[$k]=""; TC_PROV[$k]=""
    done

    TC_PATH[c-O2]="$(command -v "${CC:-cc}" || true)"
    TC_FLAGS[c-O2]="-O2"
    TC_PATH[c-O0]="${TC_PATH[c-O2]}"
    TC_FLAGS[c-O0]="-O0"

    TC_PATH[rust-O]="$(command -v "${RUSTC:-rustc}" || true)"
    TC_FLAGS[rust-O]="-O"

    TC_PATH[go-O]="$(command -v "${GO:-go}" || true)"
    TC_FLAGS[go-O]="build"
    TC_PATH[zig-O]="$(command -v "${ZIG:-zig}" || true)"
    TC_FLAGS[zig-O]="build-exe -O ReleaseFast"

    native_compiler
    TC_PATH[seed-native]="$NC_PATH"
    TC_FLAGS[seed-native]="seedc"
    TC_PROV[seed-native]="$NC_NOTE"

    for k in c-O2 rust-O go-O zig-O; do
        [ -n "${TC_PATH[$k]}" ] && tc_probe "$k"
    done
    if [ -n "${TC_PATH[c-O0]}" ]; then
        TC_VERSION[c-O0]="${TC_VERSION[c-O2]}"
        TC_SHA[c-O0]="${TC_SHA[c-O2]}"
        TC_RESOLVED[c-O0]="${TC_RESOLVED[c-O2]}"
    fi
    if [ -n "${TC_PATH[seed-native]}" ]; then
        TC_RESOLVED[seed-native]="$(realpath -- "${TC_PATH[seed-native]}")"
        TC_SHA[seed-native]="$(sha256_file "${TC_RESOLVED[seed-native]}")"
        TC_VERSION[seed-native]="seedc native ${TC_SHA[seed-native]:0:12}"
    fi
}

# execute <runner> <timeout> <bin> <n> <dir>: leaves the program's stdout in
# <dir>.stdout (with the [stderr] tail on failure), wall ns in EX_WALL,
# exit code in EX_CODE, RSS KiB in EX_RSS, cpu ns in EX_CPU.
execute() {
    local runner="$1" t="$2" bin="$3" n="$4" dir="$5" input="${6:-}"
    if [ -n "$input" ]; then
        timeout $(( t + 30 )) "$runner" "$t" \
            "$dir.report" "$dir.out" "$dir.err" -- "$bin" < "$input"
    else
        printf '%s\n' "$n" | timeout $(( t + 30 )) "$runner" "$t" \
            "$dir.report" "$dir.out" "$dir.err" -- "$bin"
    fi
    local rrc=$?
    if [ "$rrc" -ne 0 ] || [ ! -f "$dir.report" ]; then
        EX_WALL=0; EX_CODE="$rrc"; EX_RSS=0; EX_CPU=0
        [ "$rrc" = 0 ] && EX_CODE=126
        printf 'runner did not report' > "$dir.stdout"
        return 0
    fi
    EX_WALL=$(awk -F= '$1=="wall_ns" {print $2}' "$dir.report")
    EX_CODE=$(awk -F= '$1=="exit" {print $2}' "$dir.report")
    EX_RSS=$(awk -F= '$1=="rss_kb" {print $2}' "$dir.report")
    EX_CPU=$(awk -F= '$1=="utime_ns" {c+=$2} $1=="stime_ns" {c+=$2} END{print c+0}' "$dir.report")
    : "${EX_CODE:=1}" "${EX_WALL:=0}" "${EX_RSS:=0}"
    cp "$dir.out" "$dir.stdout"
    if [ "$EX_CODE" -ne 0 ]; then
        printf ' [stderr] ' >> "$dir.stdout"
        tail -c 300 "$dir.err" | tr '\n' ' ' >> "$dir.stdout"
    fi
}

py_repr() { # file -> python-style single-quoted repr with \n escapes
    local t
    t=$(cat -- "$1"; printf x); t=${t%x}
    t=${t//\\/\\\\}
    t=${t//\'/\\\'}
    t=${t//$'\n'/\\n}
    printf "'%s'" "$t"
}

py_repr_str() { # string -> the same repr, without the file round trip
    local t="$1"
    t=${t//\\/\\\\}
    t=${t//\'/\\\'}
    t=${t//$'\n'/\\n}
    printf "'%s'" "$t"
}

# The detail of a failed run: the captured stdout with the whitespace at both
# ends removed and the first 200 characters kept, as measure.py strips it.
fail_detail() { # <file> <exit code>
    local t
    t=$(cat -- "$1"; printf x); t=${t%x}
    t="${t#"${t%%[![:space:]]*}"}"
    t="${t%"${t##*[![:space:]]}"}"
    printf 'exit %s: %s' "$2" "${t:0:200}"
}

# build_row <workload> <target> <scratchdir>: sets BD_BIN BD_BUILD BD_CMD,
# returns 1 with BD_WHY on a broken build, or 2 when the workload has no
# source for this target at all — a missing source is "not expressed", a
# different fact than a failing build, and it must not look like one.
build_row() {
    local w="$1" t="$2" dir="$3" path="${TC_PATH[$2]}" start
    BD_BIN="$dir/$w.${t//-/_}"; BD_WHY=""
    rm -f -- "$BD_BIN" "$BD_BIN.d"
    case "$t" in
        c-O2|c-O0) [ -f "$MCORPUS/$w/c/$w.c" ] ||
            { BD_WHY="no corpus/$w/c source"; return 2; } ;;
        rust-O) [ -f "$MCORPUS/$w/rust/$w.rs" ] ||
            { BD_WHY="no corpus/$w/rust source"; return 2; } ;;
        go-O) [ -f "$MCORPUS/$w/go/$w.go" ] ||
            { BD_WHY="no corpus/$w/go source"; return 2; } ;;
        zig-O) [ -f "$MCORPUS/$w/zig/$w.zig" ] ||
            { BD_WHY="no corpus/$w/zig source"; return 2; } ;;
        seed-native) [ -f "$MCORPUS/$w/seed/$w.sd" ] ||
            { BD_WHY="no corpus/$w/seed source"; return 2; } ;;
    esac
    local log="$dir/.buildlog" rc=0
    BD_CMD=""
    start=$(_micros)
    case "$t" in
        c-O2|c-O0)
            BD_CMD="$path ${TC_FLAGS[$t]} $MCORPUS/$w/c/$w.c -o $BD_BIN"
            timeout 600 $BD_CMD > "$log" 2>&1 || rc=$? ;;
        rust-O)
            BD_CMD="$path -O $MCORPUS/$w/rust/$w.rs -o $BD_BIN"
            timeout 600 $BD_CMD > "$log" 2>&1 || rc=$? ;;
        go-O)
            # The module caches live under the scratch directory: a measurement
            # writes nothing to $HOME, and `-trimpath` keeps the absolute path of
            # this checkout out of the binary and its size.
            mkdir -p "$dir/gocache" "$dir/gopath"
            BD_CMD="env GOCACHE=$dir/gocache GOPATH=$dir/gopath GOFLAGS= \
                $path build -trimpath -o $BD_BIN $MCORPUS/$w/go/$w.go"
            timeout 600 env GOCACHE="$dir/gocache" GOPATH="$dir/gopath" GOFLAGS= \
                "$path" build -trimpath -o "$BD_BIN" "$MCORPUS/$w/go/$w.go" \
                > "$log" 2>&1 || rc=$? ;;
        zig-O)
            mkdir -p "$dir/zigcache"
            BD_CMD="$path build-exe -O ReleaseFast --cache-dir $dir/zigcache \
                --global-cache-dir $dir/zigcache -femit-bin=$BD_BIN \
                $MCORPUS/$w/zig/$w.zig"
            timeout 600 "$path" build-exe -O ReleaseFast --cache-dir "$dir/zigcache" \
                --global-cache-dir "$dir/zigcache" -femit-bin="$BD_BIN" \
                "$MCORPUS/$w/zig/$w.zig" > "$log" 2>&1 || rc=$? ;;
        seed-native)
            BD_CMD="$path $MCORPUS/$w/seed/$w.sd $BD_BIN"
            timeout 600 $BD_CMD > "$log" 2>&1 || rc=$?
            chmod +x "$BD_BIN" 2>/dev/null ;;
        *) BD_WHY="$t"; return 1 ;;
    esac
    BD_BUILD=$(awk -v a="$start" -v b="$(_micros)" \
        'BEGIN{printf "%.3f", (b-a)/1e6}')
    if [ "$rc" -ne 0 ]; then
        local detail
        detail=$(sed '/^[[:space:]]*$/d' "$log" | tail -1)
        BD_WHY="build failed ($rc): ${detail:-no output}"
        return 1
    fi
    [ -f "$BD_BIN" ] || { BD_WHY="build produced no binary"; return 1; }
}

# emit_row <workload> <target> <role> <n> <status> <detail> <rowdir> <desc>
# <expected> -> ROW_JSON (compact). The row carries the build artifacts once
# the build got that far, and the last verified stdout once a run produced it.
emit_row() {
    local w="$1" t="$2" role="$3" n="$4" status="$5" detail="$6" dir="$7" \
          desc="$8" expected="$9" stats='{}'
    local -a args=(-n --arg workload "$w" --arg target "$t" --arg role "$role" \
        --argjson n "$n" --arg status "$status" --arg expected "$expected" \
        --arg description "$desc" --arg detail "$detail")
    if [ -f "$dir.buildcmd" ]; then
        args+=(--arg build_command "$(cat "$dir.buildcmd")" \
            --arg out_sha256 "$(sha256_file "$BD_BIN")" \
            --argjson build_s "$(cat "$dir.builds")" \
            --argjson out_bytes "$(stat -c %s "$BD_BIN")")
    else
        args+=(--arg build_command "" --arg out_sha256 "" \
            --argjson build_s 0 --argjson out_bytes 0)
    fi
    if [ -f "$dir.lastgood" ]; then
        args+=(--rawfile outputf "$dir.lastgood")
    else
        args+=(--arg outputf "")
    fi
    [ "$status" = ok ] && stats="$(row_stats "$dir")"
    ROW_JSON=$(jq -c "${args[@]}" --argjson stats "$stats" '
        {workload:$workload, target:$target, role:$role, n:$n, status:$status,
         expected:$expected, description:$description}
        + (if $detail != "" then {detail:$detail} else {} end)
        + (if $build_command != "" then
             {build_s:$build_s, out_bytes:$out_bytes,
              out_sha256:$out_sha256, build_command:$build_command}
           else {} end)
        + (if $outputf != "" then {output:$outputf} else {} end)
        + $stats')
}

# row_stats <dir> -> the ok-row statistics object as JSON
row_stats() {
    local dir="$1" stats rest med min max warm cpu rss samples spread
    stats=$(sort -n "$dir.timings" | awk '
        { v[++k] = $1 }
        END { if (k % 2) med = v[(k+1)/2]; else med = (v[k/2] + v[k/2+1]) / 2
              print med, v[1], v[k] }')
    med=${stats%% *}; rest=${stats#* }; min=${rest%% *}; max=${rest##* }
    warm=$(r3ns "$(head -1 "$dir.timings")")
    cpu=$(sort -n "$dir.cpu" | awk '
        { v[++k] = $1 }
        END { if (k % 2) med = v[(k+1)/2]; else med = (v[k/2] + v[k/2+1]) / 2
              print med }')
    rss=$(sort -n "$dir.rss" | tail -1)
    samples=$(awk '{printf "%s%.3f", (NR>1?",":""), $1/1e6}' "$dir.timings")
    jq -n --argjson warm_ms "$(r3ns "$warm")" \
        --argjson rss_kb "$rss" --argjson samples "[$samples]" \
        --argjson median_ms "$(r3ns "$med")" --argjson min_ms "$(r3ns "$min")" \
        --argjson max_ms "$(r3ns "$max")" --argjson median_cpu_ms "$(r3ns "$cpu")" \
        --argjson spread "$(awk -v mn="$(r3ns "$min")" -v mx="$(r3ns "$max")" \
            -v md="$(r3ns "$med")" 'BEGIN{printf "%.3f",(mx-mn)/md}')" \
        '{warm_ms:$warm_ms, rss_kb:$rss_kb, samples_ms:$samples,
          median_ms:$median_ms, min_ms:$min_ms, max_ms:$max_ms,
          median_cpu_ms:$median_cpu_ms, spread:$spread}'
}

r3ns() { awk -v v="$1" 'BEGIN { printf "%.3f", v / 1e6 }'; }

main_measure() {
    OUT="$MHERE/scratch/results.json"
    SAMPLES=5; QUICK=0; ONLY=""; QUIET=0; SEEDC_ONLY=0; ROLES="perf,diag"; TIER=core
    CMDLINE=("$0" "$@")
    while [ $# -gt 0 ]; do
        case "$1" in
            --out) OUT="$2"; shift ;;
            --samples) SAMPLES="$2"; shift ;;
            --quick) QUICK=1 ;;
            --only) shift
                while [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; do
                    ONLY="$ONLY $1"; shift; done
                continue ;;
            --quiet) QUIET=1 ;;
            --seedc) SEEDC_ONLY=1 ;;
            --roles) ROLES="$2"; shift ;;
            --tier) TIER="$2"; shift ;;
            *) echo "measure: unknown option: $1" >&2; return 2 ;;
        esac
        shift
    done

    if [ "$SEEDC_ONLY" = 1 ]; then
        native_compiler
        echo "measure: $NC_NOTE" >&2
        [ -n "$NC_PATH" ] || return 1
        echo "$NC_PATH"
        return 0
    fi
    if [ "$SAMPLES" -lt 5 ] && [ "$QUICK" = 0 ]; then
        echo "measure: error: docs/DEVELOPMENT.md requires at least five samples" >&2
        return 2
    fi
    case "$TIER" in micro|core|all) ;; *)
        echo "measure: unknown tier: $TIER (micro, core or all)" >&2
        return 2 ;;
    esac

    local engine_at_start
    engine_at_start="$(engine_digest)"
    mkdir -p "$(dirname "$OUT")"
    local SCRATCH
    SCRATCH="$(cd "$(dirname "$OUT")" && pwd)"

    discover
    local t ti a
    if [ "$QUIET" = 0 ]; then
        echo "comparative: toolchains"
        for t in "${MT_TARGETS[@]}"; do
            printf '  %-12s %s  %s\n' "$t" "${TC_PATH[$t]:-NOT FOUND}" "${TC_VERSION[$t]}"
        done
    fi
    if [ -z "${TC_PATH[c-O2]}" ]; then
        echo "comparative: no C compiler, so nothing can be measured or cross-checked" >&2
        return 1
    fi
    local RUNNER
    RUNNER="$SCRATCH/runner"
    if ! "${TC_PATH[c-O2]}" -O2 -Wall -Wextra "$MHERE/runner.c" -o "$RUNNER"; then
        echo "comparative: cannot build runner.c with ${TC_PATH[c-O2]}" >&2
        return 1
    fi
    chmod 755 "$RUNNER"

    local ROWS_FILE="$SCRATCH/.rows.jsonl" WLF ORDER
    : > "$ROWS_FILE"
    ORDER=$(printf '%s\n' "${MT_TARGETS[@]}" | jq -R . | jq -sc .)
    local wi w n tmo EXPECTED it INPUT
    for wi in "${!MWL_NAMES[@]}"; do
        w="${MWL_NAMES[$wi]}"
        if [ -n "$ONLY" ]; then
            printf ' %s ' "$ONLY" | grep -q " $w " || continue
        elif [ "$TIER" != all ] && [ "${MWL_TIERS[$wi]}" != "$TIER" ]; then
            continue
        fi
        n="${MWL_N[$wi]}"
        [ "$QUICK" = 1 ] && n="${MWL_PARITY[$wi]}"
        tmo="${MWL_TIMEOUT[$wi]}"
        INPUT=""
        if [ "${MWL_KINDS[$wi]}" = text ]; then
            INPUT="$SCRATCH/$w.input"
            bash "$MHERE/input.sh" "$w" "$n" > "$INPUT"
        fi
        EXPECTED="$(bash "$MHERE/reference.sh" "$w" "$n" "$INPUT"; printf x)"
        EXPECTED="${EXPECTED%x}"
        WLF="$SCRATCH/.wl.$w.jsonl"; : > "$WLF"
        [ "$QUIET" = 0 ] && echo "=== $w (n=$n)"

        local -a ACTIVE=()
        for ti in "${!MT_TARGETS[@]}"; do
            t="${MT_TARGETS[$ti]}"
            printf '%s' ",$ROLES," | grep -q ",${MT_ROLES[$ti]}," || continue
            local dir="$SCRATCH/.row.$t" desc="${MT_DESC[$ti]}" role="${MT_ROLES[$ti]}"
            rm -f "$dir".* 2>/dev/null
            if [ -z "${TC_PATH[$t]}" ]; then
                emit_row "$w" "$t" "$role" "$n" SKIP "toolchain not found for $t" \
                    "$dir" "$desc" "$EXPECTED"
                printf '%s\n' "$ROW_JSON" >> "$WLF"
                continue
            fi
            build_row "$w" "$t" "$SCRATCH"; local brc=$?
            if [ "$brc" -ne 0 ]; then
                if [ "$brc" -eq 2 ]; then
                    emit_row "$w" "$t" "$role" "$n" SKIP "not expressed: $BD_WHY" \
                        "$dir" "$desc" "$EXPECTED"
                else
                    emit_row "$w" "$t" "$role" "$n" BUILD-FAIL "$BD_WHY" \
                        "$dir" "$desc" "$EXPECTED"
                fi
                printf '%s\n' "$ROW_JSON" >> "$WLF"
                continue
            fi
            printf '%s' "$BD_CMD" > "$dir.buildcmd"
            printf '%s\n' "$BD_BUILD" > "$dir.builds"
            # the verifying run doubles as the warm-up
            execute "$RUNNER" "$tmo" "$BD_BIN" "$n" "$dir" "$INPUT"
            if [ "$EX_CODE" -ne 0 ]; then
                emit_row "$w" "$t" "$role" "$n" RUN-FAIL \
                    "$(fail_detail "$dir.stdout" "$EX_CODE")" "$dir" "$desc" "$EXPECTED"
                printf '%s\n' "$ROW_JSON" >> "$WLF"
                continue
            fi
            if ! cmp -s <(printf '%s' "$EXPECTED") "$dir.stdout"; then
                emit_row "$w" "$t" "$role" "$n" WRONG-OUTPUT \
                    "got $(py_repr "$dir.stdout") want $(py_repr_str "$EXPECTED")" \
                    "$dir" "$desc" "$EXPECTED"
                printf '%s\n' "$ROW_JSON" >> "$WLF"
                continue
            fi
            cp "$dir.stdout" "$dir.lastgood"
            printf '%s\n' "$EX_WALL" > "$dir.timings"
            printf '%s\n' "$EX_CPU" > "$dir.cpu"
            printf '%s\n' "$EX_RSS" > "$dir.rss"
            ACTIVE+=("$ti")
        done

        for ((it = 1; it < SAMPLES; it++)); do
            [ ${#ACTIVE[@]} -eq 0 ] && break
            local -a SEQ=()
            if (( it % 2 == 0 )); then SEQ=("${ACTIVE[@]}")
            else
                for ((ti = ${#ACTIVE[@]} - 1; ti >= 0; ti--)); do SEQ+=("${ACTIVE[$ti]}"); done
            fi
            local -a NEXT=()
            for a in "${SEQ[@]}"; do
                t="${MT_TARGETS[$a]}"
                local dir="$SCRATCH/.row.$t"
                BD_BIN="$SCRATCH/$w.${t//-/_}"
                execute "$RUNNER" "$tmo" "$BD_BIN" "$n" "$dir" "$INPUT"
                if [ "$EX_CODE" -ne 0 ]; then
                    emit_row "$w" "$t" "${MT_ROLES[$a]}" "$n" RUN-FAIL \
                        "$(fail_detail "$dir.stdout" "$EX_CODE")" \
                        "$dir" "${MT_DESC[$a]}" "$EXPECTED"
                    printf '%s\n' "$ROW_JSON" >> "$WLF"
                    continue
                fi
                if ! cmp -s <(printf '%s' "$EXPECTED") "$dir.stdout"; then
                    emit_row "$w" "$t" "${MT_ROLES[$a]}" "$n" WRONG-OUTPUT \
                        "got $(py_repr "$dir.stdout") want $(py_repr_str "$EXPECTED")" \
                        "$dir" "${MT_DESC[$a]}" "$EXPECTED"
                    printf '%s\n' "$ROW_JSON" >> "$WLF"
                    continue
                fi
                cp "$dir.stdout" "$dir.lastgood"
                printf '%s\n' "$EX_WALL" >> "$dir.timings"
                printf '%s\n' "$EX_CPU" >> "$dir.cpu"
                printf '%s\n' "$EX_RSS" >> "$dir.rss"
                NEXT+=("$a")
            done
            ACTIVE=("${NEXT[@]}")
        done

        for a in "${ACTIVE[@]}"; do
            t="${MT_TARGETS[$a]}"
            local dir="$SCRATCH/.row.$t"
            BD_BIN="$SCRATCH/$w.${t//-/_}"
            emit_row "$w" "$t" "${MT_ROLES[$a]}" "$n" ok "" "$dir" \
                "${MT_DESC[$a]}" "$EXPECTED"
            printf '%s\n' "$ROW_JSON" >> "$WLF"
        done

        # report order: every row of the workload sorted by target, dead or not
        jq -sc --argjson ord "$ORDER" \
            'sort_by(.target as $x | $ord | index($x)) | .[]' "$WLF" \
            >> "$ROWS_FILE"
        if [ "$QUIET" = 0 ]; then
            jq -r '
                if .status == "ok" then
                    ["ok", .target, .median_ms, .min_ms, .max_ms,
                     .median_cpu_ms, .rss_kb, .out_bytes] | @tsv
                else
                    ["row", .target, .status, (.detail // "")] | @tsv
                end' "$WLF" |
            while IFS=$'\t' read -r kind f1 f2 f3 f4 f5 f6 f7; do
                if [ "$kind" = ok ]; then
                    printf '    %-12s ok  %9.2f ms (min %.2f max %.2f) cpu=%8.2f ms rss=%8d KiB bin=%8d B\n' \
                        "$f1" "$f2" "$f3" "$f4" "$f5" "$f6" "$f7"
                else
                    printf '    %-12s %s: %s\n' "$f1" "$f2" "$f3"
                fi
            done
        fi
        rm -f "$WLF" "$SCRATCH"/.row.* 2>/dev/null
    done

    local host commit dirty
    host="$(uname -s) $(uname -r) $(uname -m)"
    commit="$(git -C "$MROOT" rev-parse HEAD 2>/dev/null || true)"
    if [ -n "$(git -C "$MROOT" status --porcelain 2>/dev/null)" ]; then
        dirty=true
    else
        dirty=false
    fi

    local sizes_json wl_list targets_json
    sizes_json=$({
        for wi in "${!MWL_NAMES[@]}"; do
            w="${MWL_NAMES[$wi]}"
            if [ -n "$ONLY" ]; then
                printf ' %s ' "$ONLY" | grep -q " $w " || continue
            elif [ "$TIER" != all ] && [ "${MWL_TIERS[$wi]}" != "$TIER" ]; then
                continue
            fi
            n="${MWL_N[$wi]}"; [ "$QUICK" = 1 ] && n="${MWL_PARITY[$wi]}"
            jq -c -n --arg k "$w" --argjson n "$n" \
                --argjson p "${MWL_PARITY[$wi]}" '{($k): {"n": $n, "parity_n": $p}}'
        done; } | jq -s 'add // {}')
    wl_list=$({
        for wi in "${!MWL_NAMES[@]}"; do
            w="${MWL_NAMES[$wi]}"
            if [ -n "$ONLY" ]; then
                printf ' %s ' "$ONLY" | grep -q " $w " || continue
            elif [ "$TIER" != all ] && [ "${MWL_TIERS[$wi]}" != "$TIER" ]; then
                continue
            fi
            printf '%s\n' "$w"
        done; } | jq -R . | jq -s .)
    targets_json=$({
        for ti in "${!MT_TARGETS[@]}"; do
            printf '%s' ",$ROLES," | grep -q ",${MT_ROLES[$ti]}," && \
                jq -c -n --arg t "${MT_TARGETS[$ti]}" --arg r "${MT_ROLES[$ti]}" '[$t,$r]'
        done; } | jq -s .)
    local toolchains_json
    toolchains_json=$({
        for t in "${MT_TARGETS[@]}"; do
            jq -c -n --arg target "$t" --arg path "${TC_PATH[$t]}" \
                --arg flags "${TC_FLAGS[$t]}" --arg version "${TC_VERSION[$t]}" \
                --arg resolved "${TC_RESOLVED[$t]}" --arg sha256 "${TC_SHA[$t]}" \
                --arg provenance "${TC_PROV[$t]}" '
                {target:$target, path:(if $path=="" then null else $path end),
                 flags:$flags, version:$version, resolved:$resolved,
                 sha256:(if $path=="" then "" else $sha256 end),
                 provenance:$provenance, present:($path!="")}'
        done; } | jq -s .)
    local source_hashes_json
    source_hashes_json=$({
        while read -r f; do
            jq -c -n --arg k "experiments/comparative/corpus/$f" \
                --arg v "$(sha256_file "$MCORPUS/$f")" '{($k): $v}'
        done < <(cd "$MCORPUS" && find . -type f | sed 's|^\./||' | sort); } | jq -s 'add // {}')
    local command_json
    command_json=$({ printf '%s\n' "${CMDLINE[@]}"; } | jq -R . | jq -s 'join(" ")')

    local moved=false
    [ "$(engine_digest)" = "$engine_at_start" ] || moved=true
    jq -S --indent 1 -n \
        --arg schema "$MSCHEMA" \
        --argjson quick "$( [ "$QUICK" = 1 ] && echo true || echo false )" \
        --argjson samples "$SAMPLES" --arg protocol "$MCONTRACT" \
        --arg host "$host" --arg machine "$(uname -m)" \
        --arg shell_version "$BASH_VERSION" \
        --arg awk_version "$(awk -W version 2>&1 | head -1)" \
        --arg commit "$commit" --argjson worktree_dirty "$dirty" \
        --arg engine "$engine_at_start" --argjson engine_moved "$moved" \
        --argjson command "$command_json" --argjson targets "$targets_json" \
        --argjson workloads "$wl_list" --argjson sizes "$sizes_json" \
        --argjson toolchains "$toolchains_json" \
        --argjson source_hashes "$source_hashes_json" \
        --arg runner_sha "$(sha256_file "$MHERE/runner.c")" \
        --arg runner_bin_sha "$(sha256_file "$RUNNER")" \
        --slurpfile rows "$ROWS_FILE" '
        {schema:$schema, not_full_closure:true, quick:$quick, samples:$samples,
         protocol:$protocol, targets:$targets, workloads:$workloads, sizes:$sizes,
         host:$host, machine:$machine, harness:"shell/awk",
         shell_version:$shell_version, awk_version:$awk_version,
         commit:$commit, worktree_dirty:$worktree_dirty, engine:$engine,
         engine_moved:$engine_moved, command:$command,
         toolchains:$toolchains, source_hashes:$source_hashes,
         runner:{source:"experiments/comparative/runner.c", sha256:$runner_sha,
                 binary:"experiments/comparative/scratch/runner",
                 binary_sha256:$runner_bin_sha},
         rows:$rows}' > "$OUT"

    local nrows nfail
    nrows=$(jq '.rows | length' "$OUT")
    nfail=$(jq '[.rows[] | select(.status != "ok")] | length' "$OUT")
    echo "comparative: wrote ${OUT#"$MROOT"/} ($nrows rows)"
    if [ "$nfail" -gt 0 ]; then
        echo "comparative: $nfail row(s) not ok ($(jq -r '[.rows[]|select(.status!="ok")]|map(.status)|unique|join(", ")' "$OUT"))"
    fi
    rm -rf "$ROWS_FILE" "$SCRATCH"/.row.* "$SCRATCH"/.wl.* \
           "$SCRATCH"/.buildlog 2>/dev/null
    return 0
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main_measure "$@"
fi
