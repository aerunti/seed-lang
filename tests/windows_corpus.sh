#!/bin/sh
# WINDOWS_PORT.md M2 driver: the corpus compiled *for* Windows and run *on*
# Windows. Same shape as the positive loop of tests/run_tests_native.sh
# (compile, run in a scratch dir, compare stdout to examples/$name.out), with
# the mode word `windows` and four result classes instead of pass/fail:
#
#   ok        ran, with the expected status, stdout byte-identical to the
#             golden, and its PE header read back matches §7's table
#   refused   the checker rejected a service the target cannot express yet
#             (the M3 file surface, M4 net, the mmio window) — an expected
#             answer, listed and counted, never folded into ok
#   gap       the compile died the same way the *Linux* target dies under this
#             same seed0, and that death is what bootstrap/tests/goldens/corpus
#             records: a stage-0 bootstrap limitation, not a port break
#   break     anything else: a compile error that is not a refusal or a gap, a
#             wrong status, a hang, a header field that is not what the writer
#             claims, or stdout that differs from the golden
#
# Exit 0 only when there are no breaks. INSN=1 additionally scans each image
# that ran for the raw `0f 05` syscall opcode, which the funnel must keep out of
# a PE (WINDOWS_PORT.md §0.3, §7 M2.5).
set -u
cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd)
SEED0=${SEED0_BIN:-$ROOT/bootstrap/seed0.exe}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
COMPILE_TIMEOUT=${COMPILE_TIMEOUT:-60}
CASE_TIMEOUT=${CASE_TIMEOUT:-10}

# Three corpus examples (try_open_bind, result_file_bind, 80_stored_result) name
# an absolute "/tmp/..." path, and a native image resolves that against the root
# of the drive its working directory is on — /c/dev/... means C:\tmp. The Linux
# corpus gets to assume /tmp exists; this is the same assumption, so the drive
# root gets it. Without the directory the three die in open with ENOENT, the run
# status differs from the golden, and a host without C:\tmp reads as a compiler
# break when nothing in the compiler is wrong.
tmp_root=$(printf '%s' "$ROOT" | sed -e 's#^\([a-z]\)/.*#/\1/tmp#')
mkdir -p "$tmp_root" 2>/dev/null || true

ok=0; refused=0; gaps=0; breaks=0
ok_list=""; refused_list=""; gap_list=""; break_list=""

# The same one-line table tests/run_tests_native.sh keeps: exit(code) is a
# builtin, so a non-zero status is the answer, not a failure.
want_rc() {
    case "$1" in
        70_exit) echo 7 ;;
        *) echo 0 ;;
    esac
}

# A compile error is a bootstrap gap only when the Linux target, compiled by
# the same seed0 from the same sources, dies with exactly the same text and the
# stage-0 goldens already accept that text.
is_gap() {
    n=$1
    ref="$ROOT/bootstrap/tests/goldens/corpus/$n.err"
    [ -f "$ref" ] || return 1
    if timeout "$COMPILE_TIMEOUT" "$SEED0" compiler/seedc.sd -- \
            "examples/$n.sd" "$TMP/gap.elf" >"$TMP/g.out" 2>"$TMP/g.err"; then
        return 1
    fi
    cmp -s "$TMP/g.err" "$TMP/c.err" || return 1
    cmp -s "$TMP/g.err" "$ref"
}

# ------------------------------------------------------------ header asserts
# M2's gate in WINDOWS_PORT.md §5 is "corpus + asserts de header", not "rodou":
# the fields §7 pins are read back out of the image and compared with the
# numbers emit_pe_header claims. File offsets are that writer's own table —
# PE_OPT_HDR (the optional header) sits at 88, the section table at 328, and a
# section entry is 40 bytes.
le16() { od -An -tu1 -v -j "$2" -N 2 "$1" | awk '{print $1 + $2 * 256}'; }
le32() { od -An -tu1 -v -j "$2" -N 4 "$1" |
         awk '{print $1 + $2 * 256 + $3 * 65536 + $4 * 16777216}'; }
le64() { od -An -tu1 -v -j "$2" -N 8 "$1" | awk '{print $1 + $2 * 256 + $3 * 65536 + $4 * 16777216 + ($5 + $6 * 256 + $7 * 65536 + $8 * 16777216) * 4294967296}'; }

hdr_assert() {
    f=$1
    bad=""
    ne() { [ "$1" != "$2" ] || bad="$bad $3=$1"; }
    eq() { [ "$1" = "$2" ] || bad="$bad $3=$1/$2"; }
    v=$(le32 "$f" 60);  eq "$v" 64 e_lfanew
    v=$(le16 "$f" 68);  eq "$v" 34404 machine
    v=$(le16 "$f" 70);  eq "$v" 3 nsections
    v=$(le16 "$f" 84);  eq "$v" 240 sizeofopthdr
    v=$(le16 "$f" 86);  eq "$v" 34 coffchars
    v=$(le16 "$f" 88);  eq "$v" 523 optmagic
    v=$(le32 "$f" 104); ne "$v" 0 entry
    v=$(le64 "$f" 112); eq "$v" 5368709120 imagebase
    v=$(le32 "$f" 120); eq "$v" 4096 sectionalign
    v=$(le32 "$f" 124); eq "$v" 512 filealign
    img=$(le32 "$f" 144)
    v=$(le32 "$f" 148); eq "$v" 512 sizeofheaders
    v=$(le16 "$f" 156); eq "$v" 3 subsystem
    v=$(le16 "$f" 158); eq "$v" 320 dynamic_base_nx_dllchars
    res=$(le64 "$f" 160); com=$(le64 "$f" 168)
    eq "$res" 8388608 stackreserve
    eq "$com" 8388608 stackcommit
    v=$(le32 "$f" 196); eq "$v" 16 ndirs
    v=$(le32 "$f" 100); eq "$v" 67108864 sizeofuninitializeddata
    imp=$(le32 "$f" 208); v=$(le32 "$f" 212)
    ne "$imp" 0 importrva
    ne "$v" 0 importlen
    reloc=$(le32 "$f" 240); v=$(le32 "$f" 244)
    ne "$reloc" 0 baserelocrva
    ne "$v" 0 basereloclen
    # .text: the code the entry point runs, right after the headers
    t=$(od -An -c -v -j 328 -N 5 "$f" | tr -d ' \n')
    eq "$t" ".text" sect0name
    v=$(le32 "$f" 340); eq "$v" "$(le32 "$f" 108)" text_rva
    v=$(le32 "$f" 348); eq "$v" 512 text_foff
    v=$(le32 "$f" 364); eq "$v" 1610612768 text_flags_rx
    # .data contains initialized globals, imports and relocations.
    d=$(od -An -c -v -j 368 -N 5 "$f" | tr -d ' \n')
    eq "$d" ".data" sect1name
    dv=$(le32 "$f" 376); dr=$(le32 "$f" 384); dra=$(le32 "$f" 380)
    v=$(le32 "$f" 404); eq "$v" 3221225536 data_flags_rw
    # The base-relocation directory stays inside the initialized .data range;
    # the loader applies DIR64 fixups before the entry point runs.
    [ "$reloc" -ge "$dra" ] && [ "$reloc" -lt "$((dra + dv))" ] ||
        bad="$bad basereloc_outside_data"
    [ "$imp" -ge "$dra" ] && [ "$imp" -lt "$((dra + dv))" ] ||
        bad="$bad import_outside_data"
    # .bss is a real zero-filled section with no bytes in the EXE.
    b=$(od -An -c -v -j 408 -N 4 "$f" | tr -d ' \n')
    eq "$b" ".bss" sect2name
    bv=$(le32 "$f" 416); br=$(le32 "$f" 420)
    eq "$bv" 67108864 bss_virtual_size
    eq "$(le32 "$f" 424)" 0 bss_raw_size
    eq "$(le32 "$f" 428)" 0 bss_raw_pointer
    eq "$(le32 "$f" 444)" 3221225600 bss_flags_rw
    [ "$br" -ge "$((dra + dv))" ] || bad="$bad bss_overlaps_data"
    [ "$img" -ge "$((br + bv))" ] || bad="$bad sizeofimage=$img/$((br + bv))"
    [ -z "$bad" ] || { echo "    header:$bad"; return 1; }
    return 0
}

for src in examples/*.sd; do
    name=$(basename "$src" .sd)
    golden="examples/$name.out"
    [ -f "$golden" ] || continue
    exe="$TMP/$name.exe"
    if ! timeout "$COMPILE_TIMEOUT" "$SEED0" compiler/seedc.sd -- "$src" "$exe" \
            windows >"$TMP/c.out" 2>"$TMP/c.err"; then
        if grep -q "not available on the Windows target" "$TMP/c.err"; then
            refused=$((refused + 1)); refused_list="$refused_list $name"
        elif is_gap "$name"; then
            gaps=$((gaps + 1)); gap_list="$gap_list $name"
        else
            breaks=$((breaks + 1)); break_list="$break_list $name(compile)"
            sed 's/^/    /' "$TMP/c.err"
        fi
        continue
    fi
    wd="$TMP/run-$name"; mkdir -p "$wd"
    rc=0
    (cd "$wd" && timeout "$CASE_TIMEOUT" "$exe" >"$wd/out" 2>"$wd/err") || rc=$?
    want=$(want_rc "$name")
    if [ "$rc" != "$want" ]; then
        breaks=$((breaks + 1)); break_list="$break_list $name(run rc=$rc/$want)"
        sed 's/^/    /' "$wd/err"
        continue
    fi
    if ! cmp -s "$golden" "$wd/out"; then
        breaks=$((breaks + 1)); break_list="$break_list $name(golden)"
        echo "    want: $(cat "$golden")"
        echo "    got:  $(cat "$wd/out")"
        continue
    fi
    hdr_assert "$exe" || {
        breaks=$((breaks + 1)); break_list="$break_list $name(header)"
        continue
    }
    if [ "${INSN:-0}" = 1 ]; then
        # The M2.5 instruction gate, spelled for this toolchain: there is no
        # objdump here, so the image is scanned as bytes. `0f 05` is the syscall
        # opcode, and a scan cannot miss one (it is byte-aligned by construction)
        # even though it could in principle over-report one. The `gs:` leg is not
        # a byte scan: the import-name strings carry the same bytes as a
        # segment-prefixed mov ("GetStdHandle" contains 64 48), so what keeps
        # gs off a PE is the code, not the check — emit_desk_load and
        # emit_floor_guard both branch on g_windows, and the startup write of
        # gs:[8] sits in the else-branch of win_start.
        hex=$(od -An -tx1 -v "$exe" | tr -d ' \n')
        case $hex in
            *0f05*)
                breaks=$((breaks + 1)); break_list="$break_list $name(insn)"
                continue ;;
        esac
    fi
    ok=$((ok + 1)); ok_list="$ok_list $name"
done

echo "windows corpus: ok=$ok refused=$refused gaps=$gaps breaks=$breaks"
[ -z "$ok_list" ]      || echo "  ok:$ok_list"
[ -z "$refused_list" ] || echo "  refused:$refused_list"
[ -z "$gap_list" ]     || echo "  gaps:$gap_list"
[ -z "$break_list" ]   || echo "  breaks:$break_list"
[ "$breaks" = 0 ]
