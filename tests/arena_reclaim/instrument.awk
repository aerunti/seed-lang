function trap_event(kind) {
    if (mode == "scantask") return
    print "  eb(ref em, 0xcc); eb(ref em, 0xeb); eb(ref em, 6);"
    print "  eb(ref em, 65); eb(ref em, 82); eb(ref em, 69);"
    print "  eb(ref em, 78); eb(ref em, 65); eb(ref em, " kind ");"
}
# 2026-11-19: P4 S3 probes keep the scope-scan call, so the scan's own traps
# must fire even when every allocation-side probe is suppressed (scantask:
# task threads share the instrumented text and run untraced).
function scan_trap(kind) {
    print "  eb(ref em, 0xcc); eb(ref em, 0xeb); eb(ref em, 6);"
    print "  eb(ref em, 65); eb(ref em, 82); eb(ref em, 69);"
    print "  eb(ref em, 78); eb(ref em, 65); eb(ref em, " kind ");"
    scan_traps++
}
/^pub fn emit_rt_alloc\(/ { in_alloc = 1 }
in_alloc && /let retry = nlabel\(ref labels\);/ {
    trap_event(1)
    enter++
}
in_alloc && /\/\/ ret$/ && !returned {
    print "  lower_push(ref em, REG_RDX);"
    print "  emit_desk_load(ref em, ref patches, 0x48, 0x15);"
    trap_event(2)
    print "  lower_pop(ref em, REG_RDX);"
    returned++
}
/^pub fn emit_str_owner\(/ { in_string_owner = 1; print; trap_event(7); string_enter++; next }
in_string_owner && /eb\(ref em, 0x48 \+ 4 \* \(owner \/ 8\)\);/ && mutant == "string-owner-omitted" {
    mutations++
    next
}
in_string_owner && /eb\(ref em, 0x40 \+ 8 \* \(owner % 8\)\);/ && mutant == "string-owner-omitted" { next }
in_string_owner && /e32\(ref em, 0\);/ && mutant == "string-static-owner" {
    sub(/e32\(ref em, 0\)/, "e32(ref em, 1)")
    mutations++
}
in_string_owner && /^}/ { trap_event(8); string_return++ }
/lower_ld8\(ref em, REG_RDX, REG_POOL_B, 16\);/ {
    trap_event(9)
    slices++
    if (mutant == "string-slice-interior") {
        print "    lower_mov(ref em, REG_RDX, REG_R9);"
        mutations++
        next
    }
}
/lower_mov\(ref em, REG_DIV, REG_ACC\);.*\/\/ mov rbx, desc$/ {
    trap_event(10)
    consumers++
}
/^(pub )?fn emit_owned_base\(/ { in_base = 1 }
in_base && /lower_ld\(ref em, REG_ACC, REG_ARG0, 0 - 8\);/ {
    if (mutant == "offset-plus") { sub(/0 - 8/, "0"); mutations++ }
    if (mutant == "offset-minus") { sub(/0 - 8/, "0 - 16"); mutations++ }
}
in_base && /e32\(ref em, 8 \* MAP_SLOTS\);/ {
    if (mutant == "map-plus") { sub(/8 \* MAP_SLOTS/, "8 * MAP_SLOTS + 8"); mutations++ }
    if (mutant == "map-minus") { sub(/8 \* MAP_SLOTS/, "8 * MAP_SLOTS - 8"); mutations++ }
    if (mutant == "map-count" || mutant == "map-cap") {
        print "  lower_ld(ref em, REG_IDX, REG_ACC, " (mutant == "map-cap" ? 8 : 0) ");"
        print "  eb(ref em, 0x48); eb(ref em, 0xc1); eb(ref em, 0xe1); eb(ref em, 4);"
        print "  eb(ref em, 0x48); eb(ref em, 0x29); eb(ref em, 0xc8);"
        mutations++
        next
    }
}
/^(pub )?fn emit_struct_copy\(/ { in_copy = 1 }
# 2026-11-19: emit_struct_copy now reaches list fields through the typed
# emit_list_copy helper; the raw g_rt_list_copy call moved inside it.
in_copy && mutant == "shallow-struct" && /emit_list_copy\(ref em, ref labels, ref patches,/ {
    print "  lower_ld(ref em, REG_ACC, REG_ARG1, 0);"
    print "  lower_st(ref em, REG_ACC, REG_ARG0, 0);"
    print "  lower_ld(ref em, REG_ACC, REG_ARG1, 0 - 8);"
    print "  lower_st(ref em, REG_ACC, REG_ARG0, 0 - 8);"
    mutations++
    next
}
mutant == "assignment-release-first" && /let temp = next_slot \* TAG_SCALE \+ TAG_BYTES;/ {
    print "          mem_release_site(ref em, ref labels, ref patches, enc, RK_BYTES);"
    early_assignment = 1
    mutations++
}
early_assignment && /mem_release_site\(ref em, ref labels, ref patches, enc, RK_BYTES\);/ {
    early_assignment = 0
    next
}
function move_event(event, returning) {
    print "  lower_push(ref em, REG_ARG0); lower_push(ref em, REG_ARG1); lower_push(ref em, REG_RDX); lower_push(ref em, REG_IDX);"
    if (returning) {
        print "  lea_rdi_disp(ref em, slot_addr(enc));"
        print "  lower_mov(ref em, REG_RDX, REG_ACC);"
    } else {
        print "  lower_mov(ref em, REG_ARG0, REG_ACC);"
        print "  lea_var_rcx(ref em, ref patches, dest);"
        print "  if offset != 0 { lower_lea(ref em, REG_IDX, REG_IDX, offset); }"
        print "  lower_mov(ref em, REG_RDX, REG_IDX);"
    }
    print "  lower_movi(ref em, REG_ARG1, kind, 0);"
    trap_event(event)
    print "  lower_pop(ref em, REG_IDX); lower_pop(ref em, REG_RDX); lower_pop(ref em, REG_ARG1); lower_pop(ref em, REG_ARG0);"
}
/^(pub )?fn emit_map_replace_in_place\(/ { in_map_replace = 1 }
in_map_replace && /lea_map_rdi\(ref em, ref patches, dest\);/ && mutant == "map-static-release" {
    print
    print "  if is_gslot(dest) {"
    print "    lower_st32(ref em, REG_ARG0, REG_FP, slot_addr(temp));"
    print "    lea_rdi_disp(ref em, slot_addr(temp));"
    print "    lower_movi(ref em, REG_ARG1, RK_MAP, 0);"
    print "    lower_call(ref em, ref patches, g_rt_mem_release);"
    print "  }"
    mutations++
    next
}
in_map_replace && /lower_ld32\(ref em, REG_ARG1, REG_FP, slot_addr\(temp\)\);/ {
    print
    print "  lower_push(ref em, REG_RDX);"
    print "  lower_lea(ref em, REG_RDX, REG_FP, slot_addr(temp));"
    trap_event(16)
    print "  lower_pop(ref em, REG_RDX);"
    map_enter++
    next
}
in_map_replace && /lower_st\(ref em, REG_ACC, REG_RDX, 0\);/ && mutant == "map-copy-omitted" {
    mutations++
    next
}
in_map_replace && /^}/ { trap_event(17); map_return++ }
/^(pub )?fn emit_return_transfer\(/ { in_transfer = 1 }
in_transfer && /lower_movi\(ref em, REG_RDX, 0, 0\);/ { move_event(11, 1); transfer_enter++ }
in_transfer && /lower_st8\(ref em, REG_RDX, REG_IDX, 0 - 8\);/ && mutant == "return-pointer-omitted" {
    mutations++
    next
}
in_transfer && /^}/ { move_event(12, 1); transfer_return++ }
/^(pub )?fn emit_adopt_return\(/ { in_adopt = 1; print; move_event(13, 0); adopt_enter++; next }
in_adopt && /lower_st8\(ref em, REG_IDX, REG_ACC, ptr_off\);/ && mutant == "adopt-pointer-omitted" {
    mutations++
    next
}
in_adopt && /^}/ { move_event(14, 0); adopt_return++ }
/^pub fn emit_rt_args_init\(/ { in_args_init = 1 }
in_args_init && /cache base\)/ {
    print
    print "  lower_mov(ref em, REG_ARG0, REG_LIVE);"
    trap_event(23)
    next
}
/^pub fn emit_rt_mem_hold\(/ { in_hold = 1 }
in_hold && /lower_call\(ref em, ref patches, g_rt_mem_size\);/ {
    trap_event(5)
    holds++
}
/^pub fn emit_rt_mem_release\(/ { in_release = 1 }
in_release && /lower_call\(ref em, ref patches, g_rt_mem_size\);/ {
    print
    trap_event(15)
    release_end++
    next
}
# 2026-11-19: P4 made the owned-base resolution permanent in
# emit_rt_mem_release (the scope scan needs the dead mark at the resolved
# base), so the gate wraps its traps around the real emission instead of
# injecting a second resolver copy.
in_release && /lower_push\(ref em, REG_ACC\);/ { trap_event(3); print; next }
in_release && /emit_owned_base\(ref em, ref labels, ref patches\);/ {
    print
    trap_event(4)
    releases++
    next
}
# 2026-11-19: P4 S3 — the scan's own probes. Entry (18) fires before the
# pushes, exit (19) right at the done label where r8 still holds the desk
# pointer (the pops below restore the caller's r8), and the reset probe (20)
# sits after the cursor rewind, where r8/rdi name the desk and the mark.
/^pub fn emit_rt_scope_scan\(/ { in_scan = 1; sig_open = 1; print; next }
in_scan && sig_open && /\) \{/ { sig_open = 0; print; scan_trap(18); scan_enter++; next }
in_scan && mutant == "scan-state-omitted" && /eb\(ref em, 0x83\); eb\(ref em, 0x79\);/ {
    skip_state = 1
    mutations++
    next
}
in_scan && skip_state && /eb\(ref em, 0x08\); eb\(ref em, 0xff\);/ { next }
in_scan && skip_state && /pjcc\(ref em, ref patches, 0x85, done\);/ { skip_state = 0; next }
in_scan && mutant == "reset-store-omitted" && /eb\(ref em, 0x4d\); eb\(ref em, 0x89\); eb\(ref em, 0x08\);/ {
    mutations++
    next
}
in_scan && /eb\(ref em, 0x4d\); eb\(ref em, 0x89\); eb\(ref em, 0x08\);/ {
    print
    scan_trap(20)
    resets++
    next
}
in_scan && /bindl\(ref em, ref labels, done\);/ {
    print
    scan_trap(19)
    scan_exit++
    next
}
# 2026-11-19: the gate's ledger assumes pure bump allocation — the plan runs
# this probe "com cursor inicialmente sem reset" — so the traced probe drops
# the P4 scope-scan call in plain mode. Address reuse is verified by the
# slice-3 gate extensions, not by this ledger; the assertion in END keeps the
# drop honest. scan/scantask modes keep the call and verify reuse instead.
/lower_call\(ref em, ref patches, g_rt_scope_scan\);/ {
    if (mode == "" || mode == "plain") { scans++; next }
    keepscan++
}
/^pub fn emit_rt_block_alloc\(/ { in_block_alloc = 1 }
in_block_alloc && /eb\(ref em, 0xc3\);                                         \/\/ ret/ {
    trap_event(21)
    print
    next
}
/^pub fn emit_rt_block_free\(/ { in_block_free = 1 }
in_block_free && !bf_started && /\) \{/ {
    bf_started = 1
    print
    trap_event(22)
    next
}
{ print }
/^}/ { in_alloc = 0; in_base = 0; in_release = 0; in_hold = 0; in_copy = 0; in_transfer = 0; in_adopt = 0; in_string_owner = 0; in_map_replace = 0; in_scan = 0; in_block_alloc = 0; in_block_free = 0; bf_started = 0; in_args_init = 0 }
END {
    if (unit == "runtime" && (enter != 1 || returned != 1 || string_enter != 1 || string_return != 1)) exit 1
    if (unit == "runtime" && (scan_enter != 1 || scan_exit != 1)) exit 1
    if (unit == "runtime" && (mutant == "reset-store-omitted" ? resets != 0 : resets != 1)) exit 1
    if (unit == "codegen" && (releases != 1 || release_end != 1 || holds != 1 || transfer_enter != 1 || transfer_return != 1 || adopt_enter != 1 || adopt_return != 1 || slices != 1 || consumers != 1 || map_enter != 1 || map_return != 1)) exit 1
    if (unit == "codegen") {
        if (mode == "scan" || mode == "scantask") { if (keepscan != 1 || scans != 0) exit 1 }
        else if (scans != 1) exit 1
    }
    mutation_unit = mutant == "string-owner-omitted" || mutant == "string-static-owner" || mutant == "scan-state-omitted" || mutant == "reset-store-omitted" ? "runtime" : "codegen"
    if (unit == mutation_unit && mutant != "" && mutations != 1) exit 1
}
