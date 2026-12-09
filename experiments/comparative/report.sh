#!/usr/bin/env bash
# Shell twin of report.py: renders the comparative evidence into tables and
# turns it into a verdict. Three jobs kept apart on purpose: the tables, the
# gate (--strict), and the one-line-per-workload summary. Nothing here runs a
# program: the evidence is the JSON from measure.sh, so the gate can be
# argued about without a machine that has to stay idle for two minutes.
set -u
export LC_ALL=C

RHERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RROOT="$(cd "$RHERE/../.." && pwd)"
# report.py imported measure for one thing: engine_digest, so a record can be
# checked against the engine in front of the reader. Source it for that alone.
. "$RHERE/measure.sh"

BEGIN='<!-- comparative:begin -->'
END='<!-- comparative:end -->'

RESULTS="$RHERE/scratch/results.json"
DOC=""
STRICT=0
TABLES=0
while [ $# -gt 0 ]; do
    case "$1" in
        --results) RESULTS="$2"; shift ;;
        --write) DOC="$2"; shift ;;
        --strict) STRICT=1 ;;
        --tables) TABLES=1 ;;
        *) echo "report: unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done
WRITING=0
[ -n "$DOC" ] && WRITING=1

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
NOW=$(engine_digest)

# ---------------------------------------------------------------- evaluate
# One TSV stream per row plus the config lines the gate reads first, so the
# awk sees exactly what evaluate() sees, in the same order.
{
    jq -r --argjson strict "$STRICT" --argjson writing "$WRITING" \
          --arg now "$NOW" '
        def bts: if . then "1" else "0" end;
        ["CFG", $strict, $writing, (.engine_moved | bts),
         (.engine // ""), $now] | @tsv
        ' "$RESULTS"
    jq -r '(.workloads // ([.rows[].workload] | unique)) as $ws |
        ["WL"] + $ws | @tsv' "$RESULTS"
    jq -r '(.targets // null) as $ts |
        ["TG"] + (if $ts then [$ts[][0]] else ([.rows[].target] | unique) end)
        | @tsv' "$RESULTS"
    jq -r '.toolchains[] | select(.target == "seed-native") |
        ["TC", (.provenance // ""), (.present | tostring)] | @tsv' "$RESULTS"
    jq -r --arg q "'" '
        def flat: (. // "") | gsub("[\n\t]"; " ");
        .rows[] |
        [ .workload, .target, .status, (.role // ""),
          ((.median_ms // empty) | tostring),
          ((.output == .expected) | tostring),
          ((.samples_ms // []) | map(tostring) | join(",")),
          (.detail | flat),
          ((.output // "") | gsub("\n"; "\u0001")),
          ((.output // "") | split("\n") | .[0:2]
             | map($q + . + $q) | "[" + join(", ") + "]") ] | @tsv' "$RESULTS"
} > "$TMPD/eval.tsv"

awk -F'\t' '
function fmt2(x) { return sprintf("%.2f", x + 0) }
function fmt1(x) { return sprintf("%.1f", x + 0) }
function med(arr, n,   s, i, j, v) {
    for (i = 1; i <= n; i++) s[i] = arr[i] + 0
    for (i = 2; i <= n; i++) {
        v = s[i]; j = i - 1
        while (j >= 1 && s[j] > v) { s[j + 1] = s[j]; j-- }
        s[j + 1] = v
    }
    if (n % 2 == 1) return s[(n + 1) / 2]
    return (s[n / 2] + s[n / 2 + 1]) / 2
}
$1 == "CFG" { strict = $2 + 0; writing = $3 + 0; moved = ($4 == "1")
              engine = $5; now = $6; next }
$1 == "WL"  { nw = NF - 1; for (i = 2; i <= NF; i++) wl[i - 1] = $i; next }
$1 == "TG"  { nt = NF - 1; for (i = 2; i <= NF; i++) tg[i - 1] = $i; next }
$1 == "TC"  { tcprov = $2; tcpresent = ($3 == "true"); next }
{
    k = $1 SUBSEP $2
    has[k] = 1; status[k] = $3; role[k] = $4; medn[k] = $5
    sameout[k] = $6; samples[k] = $7; detail[k] = $8
    outkey[k] = $9; outrepr[k] = $10
}
END {
    if (tcpresent && substr(tcprov, 1, 10) != "built from")
        print (strict ? "P" : "N") "\tseed-native: the measured compiler is not traceable to compiler/seedc.sd (" (tcprov == "" ? "no provenance recorded" : tcprov) ")"
    if (moved)
        print "P\tengine: the compiler-chain bytes changed during the run, so no single engine produced these rows"
    if (engine != "") {
        if (engine != now)
            print (strict || writing ? "P" : "N") "\tengine: measured with chain bytes `" engine "`, this tree is `" now "`: these numbers describe an engine that is not the one checked out"
    } else
        print (writing ? "P" : "N") "\tengine: no engine stamp in this evidence, so which compiler chain produced these rows is not recorded"
    for (wi = 1; wi <= nw; wi++) {
        w = wl[wi]
        na = 0
        for (ti = 1; ti <= nt; ti++) {
            t = tg[ti]
            k = w SUBSEP t
            if (!has[k]) { print "P\t" w "/" t ": row missing"; continue }
            s = status[k]
            if (s == "SKIP") {
                print (strict ? "P" : "N") "\t" w "/" t ": SKIP — " detail[k]
                continue
            }
            if (s != "ok") {
                print "P\t" w "/" t ": " s " — " detail[k]
                continue
            }
            if (sameout[k] != "true") {
                print "P\t" w "/" t ": output does not match reference.sh"
                continue
            }
            if (medn[k] + 0 >= 2.0) {
                ns = split(samples[k], arr, ",")
                if (ns >= 3 && medn[k] + 0 != 0) {
                    delete dev; mx = 0
                    for (i = 1; i <= ns; i++) {
                        d = arr[i] - medn[k]; if (d < 0) d = -d
                        dev[i] = d
                        if (arr[i] + 0 > mx) mx = arr[i] + 0
                    }
                    robust = med(dev, ns) / (medn[k] + 0)
                    if (robust > 0.10)
                        print "P\t" w "/" t ": half the samples are " fmt2(robust) " of the median apart, over bound 0.10"
                    else if (mx / (medn[k] + 0) > 3.0)
                        print "P\t" w "/" t ": a sample is " fmt1(mx / medn[k]) "x the median, over the 3.0x ceiling"
                }
            }
            if (role[k] == "perf") {
                o = outkey[k]
                found = 0
                for (i = 1; i <= na; i++) if (gout[i] == o) {
                    gwho[i] = gwho[i] "/" t; found = 1
                }
                if (!found) { na++; gout[na] = o; gwho[na] = t; grepr[na] = outrepr[k] }
            }
        }
        if (na > 1) {
            msg = w ": targets disagree on the answer: "
            for (i = 1; i <= na; i++)
                msg = msg (i > 1 ? "; " : "") gwho[i] " -> " grepr[i]
            print "P\t" msg
        }
    }
}
' "$TMPD/eval.tsv" > "$TMPD/findings.tsv"
PROBLEMS=$(grep -c '^P' "$TMPD/findings.tsv" || true)

# ------------------------------------------------------------------ render
BODY=""
if [ "$TABLES" = 1 ] || [ -n "$DOC" ]; then
    {
        jq -r '(.targets // null) as $ts | ["CFG"] +
            (if $ts then [$ts[][0]] else ([.rows[].target] | unique) end)
            | @tsv' "$RESULTS"
        # the column order the rows below are laid out in (one source of truth
        # for both, so adding a target is not a change in five places)
        jq -r '(.targets // null) as $ts | ["TG"] +
            (if $ts then [$ts[][0]] else ([.rows[].target] | unique) end)
            | @tsv' "$RESULTS"
        jq -r '
            def rowof($w; $t):
                ([.rows[] | select(.workload == $w and .target == $t
                                   and .status == "ok")] | .[0]) // null;
            (.workloads // ([.rows[].workload] | unique))[] as $w |
            (rowof($w; "c-O2")) as $c2 |
            [ "M", $w, ((.sizes[$w].n // ($c2.n // 0)) | tostring) ] +
            ((.targets // null) as $ts |
             (if $ts then [$ts[][0]] else ([.rows[].target] | unique) end) as $ord
             | [ $ord[] as $t | (rowof($w; $t)) as $r |
                 [ ($r.median_ms // "" | tostring), ($r.rss_kb // "" | tostring),
                   ($r.build_s // "" | tostring), ($r.out_bytes // "" | tostring) ]
               ])
            | flatten | @tsv' "$RESULTS"
    } > "$TMPD/matrix.tsv"

    awk -F'\t' '
function commafy(s,   p, intp, frac, out, neg) {
    neg = (substr(s, 1, 1) == "-"); if (neg) s = substr(s, 2)
    p = index(s, ".")
    if (p) { intp = substr(s, 1, p - 1); frac = substr(s, p) }
    else   { intp = s; frac = "" }
    out = ""
    while (length(intp) > 3) {
        out = "," substr(intp, length(intp) - 2, 3) out
        intp = substr(intp, 1, length(intp) - 3)
    }
    return (neg ? "-" : "") intp out frac
}
function cell(x, d,   t) {                       # python cell()
    if (x == "") return "\xe2\x80\x94"
    t = sprintf("%." d "f", x + 0)
    return commafy(t)
}
function ratio(x, base) {
    if (base == "" || x == "" || base + 0 == 0) return ""
    return (x + 0) / (base + 0)
}
function rcell(x, base,   r) {
    r = ratio(x, base)
    if (r == "") return "\xe2\x80\x94"
    return commafy(sprintf("%.2f", r)) "\xc3\x97"
}
function cellbuild(t, b) {
    if (t == "" || b == "") return "\xe2\x80\x94"
    return sprintf("%.3f", t + 0) " s / " commafy(b) " B"
}
function table(titles, cnt, left, rows, rc,   i, o) {
    o = "| "
    for (i = 1; i <= cnt; i++) o = o titles[i] (i < cnt ? " | " : " |")
    o = o "\n| "
    for (i = 1; i <= cnt; i++)
        o = o (i <= left ? "---" : "---:") (i < cnt ? " | " : " |")
    for (r = 1; r <= rc; r++) o = o "\n" rows[r]
    return o
}
$1 == "CFG" { for (i = 2; i <= NF; i++) isp[$i] = 1; next }
$1 == "TG" { nord = NF - 1; for (i = 2; i <= NF; i++) order[i - 1] = $i; next }
$1 == "M" {
    nw++
    wname[nw] = $2; wnum[nw] = $3
    for (i = 1; i <= nord; i++)
        for (j = 1; j <= 4; j++) v[order[i], j, nw] = $(3 + (i - 1) * 4 + j)
    next
}
END {
    # columns: the report targets that exist, c-O0 kept as diagnostic
    nperf = 0; ndiag = isp["c-O0"] ? 1 : 0
    for (i = 1; i <= nord; i++)
        if (isp[order[i]] && order[i] != "c-O0") perf[++nperf] = order[i]

    # ---- timings
    cnt = 2 + nperf + ndiag
    titles[1] = "workload"; titles[2] = "n"
    head = "### Median wall time, milliseconds ("
    for (i = 1; i <= nperf; i++) titles[2 + i] = perf[i]
    if (ndiag) titles[cnt] = "c-O0"
    for (i = 1; i <= cnt - 2; i++)
        head = head titles[2 + i] (i < cnt - 2 ? ", " : "")
    head = head ")"
    for (r = 1; r <= nw; r++) {
        line = "| " wname[r] " | " commafy(wnum[r])
        for (i = 1; i <= nperf; i++) line = line " | " cell(v[perf[i], 1, r], 2)
        if (ndiag) line = line " | " cell(v["c-O0", 1, r], 2)
        rows[r] = line " |"
    }
    print head "\n\n" table(titles, cnt, 2, rows, nw)
    print ""
    print "One verified warm-up run, then the samples in alternating order so no target always runs second. `c-O0` is printed as a diagnostic, not as a competitor."
    print ""

    # ---- ratios against c-O2
    delete rows; delete titles
    n2 = 0
    for (i = 1; i <= nperf; i++) if (perf[i] != "c-O2") other[++n2] = perf[i]
    cnt = 1 + n2 + ndiag
    titles[1] = "workload"
    for (i = 1; i <= n2; i++) titles[1 + i] = other[i]
    if (ndiag) titles[cnt] = "c-O0"
    for (r = 1; r <= nw; r++) {
        line = "| " wname[r]
        base = v["c-O2", 1, r]
        for (i = 1; i <= n2; i++) {
            rr = ratio(v[other[i], 1, r], base)
            line = line " | " (rr == "" ? "\xe2\x80\x94" : commafy(sprintf("%.2f", rr)) "\xc3\x97")
            if (rr != "" && rr + 0 != 0) { gsum[other[i]] += log(rr + 0); gn[other[i]]++ }
        }
        if (ndiag) {
            rr = ratio(v["c-O0", 1, r], base)
            line = line " | " (rr == "" ? "\xe2\x80\x94" : commafy(sprintf("%.2f", rr)) "\xc3\x97")
            if (rr != "" && rr + 0 != 0) { gsum["c-O0"] += log(rr + 0); gn["c-O0"]++ }
        }
        rows[r] = line " |"
    }
    summary = ""
    for (i = 1; i <= n2; i++) {
        t = other[i]
        summary = summary (i > 1 ? ", " : "") t " " (gn[t] ? sprintf("%.2f\xc3\x97", exp(gsum[t] / gn[t])) : "\xe2\x80\x94")
    }
    if (ndiag)
        summary = summary (n2 ? ", " : "") "c-O0 " (gn["c-O0"] ? sprintf("%.2f\xc3\x97", exp(gsum["c-O0"] / gn["c-O0"])) : "\xe2\x80\x94")
    print "### Against the C `-O2` control\n\n" table(titles, cnt, 1, rows, nw)
    print ""
    print "Geometric mean of the per-workload ratios: " summary "."
    print ""

    # ---- peak RSS, all targets in report order
    delete rows; delete titles
    ntg = 0
    for (i = 1; i <= nord; i++) if (isp[order[i]]) tglist[++ntg] = order[i]
    cnt = 1 + ntg
    titles[1] = "workload"
    for (i = 1; i <= ntg; i++) titles[1 + i] = tglist[i]
    for (r = 1; r <= nw; r++) {
        line = "| " wname[r]
        for (i = 1; i <= ntg; i++)
            line = line " | " cell(v[tglist[i], 2, r], 0)
        rows[r] = line " |"
    }
    print "### Peak resident set, KiB\n\n" table(titles, cnt, 1, rows, nw)
    print ""
    print "Read from the child\047s own `wait4` by `runner.c`: a fork made from this harness would report the harness\047s resident set instead. The floor is the process image plus start-up, so read differences, not absolutes."
    print ""

    # ---- build time and binary size
    delete rows; delete titles
    cnt = 1 + nperf
    titles[1] = "workload"
    for (i = 1; i <= nperf; i++) titles[1 + i] = perf[i]
    for (r = 1; r <= nw; r++) {
        line = "| " wname[r]
        for (i = 1; i <= nperf; i++)
            line = line " | " cellbuild(v[perf[i], 3, r], v[perf[i], 4, r])
        rows[r] = line " |"
    }
    print "### Build time and binary size\n\n" table(titles, cnt, 1, rows, nw)
    print ""
    print "The artifact, not a score: seed-core links nothing and Rust\047s few megabytes are mostly its prelude."
}
' "$TMPD/matrix.tsv" > "$TMPD/tables.md"

    PROV="$(
        printf '## Provenance\n\n'
        jq -r '
            def pybool: if . then "True" else "False" end;
            "- commit: `\(.commit)` (worktree dirty: \(.worktree_dirty | pybool))",
            "- engine bytes: `\((.engine // "") | if . == "" then "not recorded" else . end)` (the compiler chain this tree contains — `bootstrap/`, `compiler/seedc.sd`, `tools/seed/seedbuild.sd` — as measured, not as checked in: a dirty worktree has the same commit on both sides of an edit)",
            "- host: \(.host)",
            "- samples: \(.samples); protocol: \(.protocol)",
            "- runner: `\(.runner.source)` sha256 `\(.runner.sha256[0:12])`"
        ' "$RESULTS"
        jq -r '.toolchains[] |
            "- \(.target): `\(.path // "None")` `\(.flags)` — \(.version); sha256 `\(if (.sha256 // "") == "" then "not found" else .sha256[0:12] end)`" +
            (if (.provenance // "") != "" then "; \(.provenance)" else "" end)' "$RESULTS"
    )"
    BODY="$(printf '%s\n\n%s\n' "$(cat "$TMPD/tables.md")" "$PROV")"
    [ "$TABLES" = 1 ] && printf '%s\n' "$BODY"
fi

# ------------------------------------------------------------------ verdict
if [ -n "$DOC" ]; then
    if [ "$PROBLEMS" -gt 0 ]; then
        echo "report: keeping $DOC: this run has $PROBLEMS problem(s), so it is not written into the record" >&2
    elif ! grep -qF "$BEGIN" "$DOC" 2>/dev/null || ! grep -qF "$END" "$DOC" 2>/dev/null; then
        echo "report: $DOC has no $BEGIN/$END markers" >&2
        exit 1
    else
        STAMP=$(jq -r '
            def pybool: if . then "True" else "False" end;
            "_Generated by `bash experiments/comparative/run.sh` from commit `\(.commit[0:12])`, \(.samples) samples, quick=\(.quick | pybool). Do not edit between the markers._"' "$RESULTS")
        {
            awk -v b="$BEGIN" '{print; if (index($0, b)) exit}' "$DOC"
            printf '\n%s\n\n%s\n\n' "$STAMP" "$BODY"
            awk -v e="$END" 'f {print} index($0, e) {f = 1; print}' "$DOC"
        } > "$TMPD/doc.new"
        cp "$TMPD/doc.new" "$DOC"
        case "$DOC" in
            "$RROOT"/*) echo "report: wrote ${DOC#"$RROOT"/}" ;;
            *) echo "report: wrote $DOC" ;;
        esac
    fi
fi

grep '^N' "$TMPD/findings.tsv" | cut -f2- | while IFS= read -r n; do
    echo "comparative: note: $n"
done

# the per-workload lines: jq carries the numbers, awk prints them the way
# the C library does, exactly like python's format spec
jq -r '
    def pybool: if . then "True" else "False" end;
    (.workloads // ([.rows[].workload] | unique)) as $ws |
    (if .targets then [.targets[][0]] else ([.rows[].target] | unique) end) as $ts |
    "comparative: workloads=\($ws | length) targets=\($ts | length) " +
    "rows=\(.rows | length) ok=\([.rows[] | select(.status == "ok")] | length) " +
    "quick=\(.quick | pybool) samples=\(.samples)"' "$RESULTS"
{
    jq -r '
        (.workloads // ([.rows[].workload] | unique)) as $ws |
        $ws[] as $w |
        ([.rows[] | select(.workload == $w)] | map({key: .target, value: .}) | from_entries) as $idx |
        (($idx["c-O2"] // null) | if . and .status == "ok" then .median_ms else null end) as $base |
        [$w, (.sizes[$w].n // "?" | tostring),
         (if $base == null then "" else $base | tostring end)] +
        ((if .targets then [.targets[][0]] else ([.rows[].target] | unique) end) as $ord
         | [$ord[] as $t | ($idx[$t] // null) | select(. != null) |
            [$t, .status, ((.median_ms // 0) | tostring)]])
        | flatten | @tsv' "$RESULTS"
} | awk -F'\t' '{
    line = "comparative: " $1 " n=" $2 " "
    base = $3
    out = ""
    for (i = 4; i + 2 <= NF; i += 3) {
        if (out != "") out = out " "
        if ($(i + 1) != "ok") out = out $i "=" $(i + 1)
        else {
            out = out $i "=" sprintf("%.2fms", $(i + 2))
            if (base != "" && base + 0 != 0)
                out = out sprintf("(%.2fx)", $(i + 2) / base)
        }
    }
    print line out
}'

if [ "$PROBLEMS" -gt 0 ]; then
    LABEL=baseline
    [ "$STRICT" = 1 ] && LABEL=strict
    echo "comparative: $LABEL gate: FAIL ($PROBLEMS)" >&2
    grep '^P' "$TMPD/findings.tsv" | cut -f2- | while IFS= read -r p; do
        echo "  - $p" >&2
    done
    exit 1
fi
LABEL=baseline
[ "$STRICT" = 1 ] && LABEL=strict
echo "comparative: $LABEL gate: ok"
