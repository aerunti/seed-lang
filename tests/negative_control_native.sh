#!/usr/bin/env bash
# Negative controls for the native (Seed) checker, run through the stage-0
# cocoon: each control mutates ONE checker rule in a copy of seedc.sd and
# executes the mutant as the checker (seed0 interpreting seedc — no Python,
# no compiler rebuild). The mutant must no longer produce the expected
# diagnostic; the unmutated checker must still reject with the exact text.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
CASE_TIMEOUT="${SEED_TEST_CASE_TIMEOUT:-120}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
status=0

STAGE0="${SEED0:-$ROOT/bootstrap/seed0}"
if [ ! -x "$STAGE0" ]; then
  STAGE0="$TMP/seed0"
  if ! "$CC" -std=c11 -O2 -Wall -Wextra -I "$ROOT/bootstrap" \
       "$ROOT"/bootstrap/*.c -o "$STAGE0" 2>"$TMP/stage0.err"; then
    echo "control-native: FAIL — the stage-0 (seed0) build failed:"
    sed 's/^/  /' "$TMP/stage0.err"
    exit 1
  fi
fi

SEEDC="$ROOT/compiler/seedc.sd"
# (M2 split) seedc.sd is a module closure; mutants get the whole closure.

mutate() {
  local path="$1" old="$2" new="$3"
  # Literal first-occurrence substring replacement (single line, so awk can
  # scan by index without regex quoting); no Python in the required path.
  if ! awk -v old="$old" -v new="$new" '
      {
        if (!found) {
          i = index($0, old)
          if (i > 0) {
            $0 = substr($0, 1, i - 1) new substr($0, i + length(old))
            found = 1
          }
        }
        print
      }
      END { if (!found) exit 3 }' "$path" > "$TMP/mutate.out"; then
    echo "mutation target not found in $path" >&2
    return 1
  fi
  mv "$TMP/mutate.out" "$path"
}

control_native() {
  local name="$1" old="$2" new="$3" case="$4"
  local stem
  stem="$(basename "$case" .sd)"
  local expected
  expected="$(cat "$ROOT/tests/negative_native/$stem.err")"
  # The mutant is the whole module closure in its own directory; seed0
  # resolves its imports there. The mutated rule may live in any unit.
  local mdir="$TMP/m-$name/compiler"
  mkdir -p "$mdir"
  cp "$ROOT"/compiler/*.sd "$mdir/"
  local target=""
  if [ "$name" = "file-field-assign" ] || [ "$name" = "resource-assign" ] ||
     [ "$name" = "try-error-type" ] || [ "$name" = "list-resource-index" ] ||
     [ "$name" = "structlit-resource-argument" ]; then
    # These fragments also appear in the code generator; mutate checker rules.
    target="$mdir/checker.sd"
  else
    for u in "$mdir"/*.sd; do
      if grep -qF -- "$old" "$u"; then target="$u"; break; fi
    done
  fi
  if [ -z "$target" ]; then
    echo "control-native FAIL: $name (mutation target not found in any unit)"
    status=1
    return
  fi
  local mutant="$mdir/seedc.sd"
  if ! mutate "$target" "$old" "$new"; then
    echo "control-native FAIL: $name (mutation not applied)"
    status=1
    return
  fi

  # 1. The mutant checker can no longer reproduce the expected diagnostic.
  #    Accepting the program or failing another way counts as detected; what
  #    cannot happen is the rule still firing with the same message.
  local err="$TMP/$name.err"
  local rc=0
  "$STAGE0" "$mutant" -- --check "$case" >/dev/null 2>"$err" || rc=$?
  sed -E 's/line [0-9]+, column [0-9]+: //; s/line [0-9]+: //' "$err" > "$err.norm"
  local expected_norm
  expected_norm="$(printf '%s\n' "$expected" | sed -E 's/line [0-9]+, column [0-9]+: //; s/line [0-9]+: //')"
  if [ "$rc" -eq 0 ]; then
    echo "control-native ok: $name mutant accepted the bad program"
  elif ! grep -F -q "$expected_norm" "$err.norm"; then
    echo "control-native ok: $name mutant no longer produces the expected diagnostic"
  else
    echo "control-native FAIL: $name mutation did not change the checker"
    status=1
  fi

  # 2. The unmutated checker must keep rejecting, with the exact diagnostic.
  local orig="$TMP/$name.orig"
  local rc2=0
  "$STAGE0" "$SEEDC" -- --check "$case" >/dev/null 2>"$orig" || rc2=$?
  sed -E 's/line [0-9]+, column [0-9]+: //; s/line [0-9]+: //' "$orig" > "$orig.norm"
  if [ "$rc2" -eq 0 ]; then
    echo "control-native FAIL: original checker accepted $case"
    status=1
  elif ! grep -F -q "$expected_norm" "$orig.norm"; then
    echo "control-native FAIL: original checker gave a different diagnostic for $case"
    status=1
  else
    echo "control-native ok: original checker rejects $case"
  fi
}

control_native "undefined" \
  $'fn ck_undef(name: string) {' \
  $'fn ck_undef(name: string) {\n  return;' \
  "$ROOT/tests/negative/undefined.sd"

control_native "const-assign" \
  $'      if has(ref g_const, target.name) {' \
  $'      if false {' \
  "$ROOT/tests/negative/const_assign.sd"

control_native "ref-alias" \
  $'            if other.kind == N_VAR && other.name == arg.name {' \
  $'            if false {' \
  "$ROOT/tests/negative/ref_alias.sd"

control_native "ref-temp" \
  $'        if arg.kind != N_VAR {' \
  $'        if false {' \
  "$ROOT/tests/negative/ref_temp.sd"

control_native "string-immutable" \
  $'    if enc_tag(ckenc) != TAG_BYTES {' \
  $'    if false {' \
  "$ROOT/tests/negative/string_immutable.sd"

control_native "list-wrong-element" \
  $'    die("seedc: check: push of value incompatible with the List element");' \
  $'    if false { die("seedc: check: push of value incompatible with the List element"); }' \
  "$ROOT/tests/negative/list_wrong_element.sd"

control_native "array-elem-resource" \
  $'fn ck_arr_elem_type(et: string) {' \
  $'fn ck_arr_elem_type(et: string) {\n  return;' \
  "$ROOT/tests/negative/array_resource_local.sd"

control_native "array-elem-struct" \
  $'fn ck_arr_elem_type(et: string) {' \
  $'fn ck_arr_elem_type(et: string) {\n  return;' \
  "$ROOT/tests/negative/array_struct_local.sd"

control_native "result-param-unconsumed" \
  $'fn ck_result_params(f: Fn, refmask: int, ref nodes: List[Node]) {' \
  $'fn ck_result_params(f: Fn, refmask: int, ref nodes: List[Node]) {\n  return;' \
  "$ROOT/tests/negative/result_param_unconsumed.sd"

control_native "close-type" \
  $'        if atag != TAG_FILE &&' \
  $'        if false &&' \
  "$ROOT/tests/negative/close_plain_struct.sd"

control_native "file-field-move" \
  $'        if ptf == "file" && arg.kind == N_FIELD {' \
  $'        if false && arg.kind == N_FIELD {' \
  "$ROOT/tests/negative/file_field_move.sd"

control_native "close-field" \
  $'        if harg.kind != N_VAR {' \
  $'        if false && harg.kind != N_VAR {' \
  "$ROOT/tests/negative/close_field.sd"

control_native "file-field-assign" \
  $'      if ft == "file" {' \
  $'      if false && ft == "file" {' \
  "$ROOT/tests/negative/file_field_assign.sd"

control_native "struct-field-assign" \
  $'      if has(ref g_sindex, ft) {' \
  $'      if false && has(ref g_sindex, ft) {' \
  "$ROOT/tests/negative/struct_field_assign.sd"

control_native "file-field-let" \
  $'      if vmv.kind == N_FIELD {' \
  $'      if false && vmv.kind == N_FIELD {' \
  "$ROOT/tests/negative/file_field_let.sd"

control_native "file-field-return" \
  $'    if (expected == TAG_FILE || actual == TAG_FILE) && rvr.kind == N_FIELD {' \
  $'    if false && rvr.kind == N_FIELD {' \
  "$ROOT/tests/negative/file_field_return.sd"

control_native "ref-container-return" \
  $'    if rvr.kind == N_VAR && ck_is_refparam(rvr.name) &&' \
  $'    if false && ck_is_refparam(rvr.name) &&' \
  "$ROOT/tests/negative/ref_buf_return.sd"

control_native "ref-container-local" \
  $'    if vn.kind == N_VAR && ck_is_refparam(vn.name) &&' \
  $'    if false && ck_is_refparam(vn.name) &&' \
  "$ROOT/tests/negative/ref_buf_local.sd"

control_native "ref-container-assign" \
  $'    if aval.kind == N_VAR && ck_is_refparam(aval.name) {' \
  $'    if false && ck_is_refparam(aval.name) {' \
  "$ROOT/tests/negative/ref_buf_assign.sd"

control_native "ref-list-local" \
  $'        vt == TAG_LIST) {' \
  $'        vt == TAG_LIST && false) {' \
  "$ROOT/tests/negative/ref_list_local.sd"

control_native "ref-list-field" \
  $'      if vn.kind == N_VAR && ck_is_refparam(vn.name) {' \
  $'      if false && ck_is_refparam(vn.name) {' \
  "$ROOT/tests/negative/ref_list_field.sd"

control_native "result-ignored" \
  $'    if exs > 0 && enum_variants(exs) > 0 {' \
  $'    if false && enum_variants(exs) > 0 {' \
  "$ROOT/tests/negative/result_ignored.sd"

control_native "resource-assign" \
  $'    if target.kind == N_VAR && has(ref slots, target.name) &&' \
  $'    if false && has(ref slots, target.name) &&' \
  "$ROOT/tests/negative/resource_assign.sd"

control_native "use-after-close" \
  $'    if ck_var_moved(node.name) {' \
  $'    if false && ck_var_moved(node.name) {' \
  "$ROOT/tests/negative/use_after_close.sd"

control_native "double-close" \
  $'    if ck_var_moved(node.name) {' \
  $'    if false && ck_var_moved(node.name) {' \
  "$ROOT/tests/negative/double_close.sd"

control_native "missing-return" \
  $'    if f.ret != "" && !ck_always_returns(f.body, ref nodes) {' \
  $'    if false && !ck_always_returns(f.body, ref nodes) {' \
  "$ROOT/tests/negative/missing_return_branch.sd"

control_native "literal-range" \
  $'  if (w == 1 && (lv < 0 || lv > 255)) ||' \
  $'  if false && (w == 1 && (lv < 0 || lv > 255)) ||' \
  "$ROOT/tests/negative/literal_range.sd"

control_native "field-borrow-not-list" \
  $'          if !is_list_type(get(ref bft, field_index(bidx, first.name))) {' \
  $'          if false && !is_list_type(get(ref bft, field_index(bidx, first.name))) {' \
  "$ROOT/tests/negative/field_borrow_not_list.sd"

control_native "par-read-before-write" \
  $'    if has(ref g_par_written, rn) && get(ref g_par_written, rn) == 1 &&' \
  $'    if false && get(ref g_par_written, rn) == 1 &&' \
  "$ROOT/tests/negative/par_read_before_write.sd"

control_native "par-break" \
  $'      die("seedc: check: \'break\'/\'continue\' is not allowed inside a parallel loop");' \
  $'      if false { die("seedc: check: \'break\'/\'continue\' is not allowed inside a parallel loop"); }' \
  "$ROOT/tests/negative/par_break.sd"

control_native "str-f64" \
  $'        if expr_tag(get(ref kids, 0), ref nodes, ref slots) == TAG_F64 {' \
  $'        if false && expr_tag(get(ref kids, 0), ref nodes, ref slots) == TAG_F64 {' \
  "$ROOT/tests/negative/str_f64.sd"

control_native "bytes-concat" \
  $'    if ltag == TAG_BYTES || rtag == TAG_BYTES {' \
  $'    if false && rtag == TAG_BYTES {' \
  "$ROOT/tests/negative/bytes_concat.sd"

control_native "structlit-field-base" \
  $'    if fbase0.kind == N_STRUCTLIT {' \
  $'    if false && fbase0.kind == N_STRUCTLIT {' \
  "$ROOT/tests/negative/structlit_field_base.sd"

control_native "array-elem-int" \
  $'  if !(et == "int" || et == "i32" || et == "u32" || et == "u64" ||' \
  $'  if false && !(et == "int" || et == "i32" || et == "u32" || et == "u64" ||' \
  "$ROOT/tests/negative/array_string_element.sd"

control_native "use-after-move" \
  $'    if ck_var_moved(node.name) {' \
  $'    if false && ck_var_moved(node.name) {' \
  "$ROOT/tests/negative/use_after_move.sd"

control_native "resource-use-after-move" \
  $'    if ck_var_moved(node.name) {' \
  $'    if false && ck_var_moved(node.name) {' \
  "$ROOT/tests/negative/resource_use_after_move.sd"

control_native "rune-constant-range" \
  $'          if rarg.ival > 1114111 || (rarg.ival >= 55296 && rarg.ival <= 57343) {' \
  $'          if false && (rarg.ival >= 55296 && rarg.ival <= 57343) {' \
  "$ROOT/tests/negative/rune_constant_range.sd"

control_native "try-error-type" \
  $'       !try_result_compatible(tsidx, g_current_ret_tag - 1) {' \
  $'       false && !try_result_compatible(tsidx, g_current_ret_tag - 1) {' \
  "$ROOT/tests/negative/try_enum_mismatch.sd"

control_native "list-resource-index" \
  $'      if !ck_copyable_tag(etag) {' \
  $'      if false && !ck_copyable_tag(etag) {' \
  "$ROOT/tests/negative/list_resource_index.sd"

control_native "structlit-argument-type" \
  $'      if expr_tag(get(ref kids, ai), ref nodes, ref slots) != type_tag(expected_type) {' \
  $'      if false && expr_tag(get(ref kids, ai), ref nodes, ref slots) != type_tag(expected_type) {' \
  "$ROOT/tests/negative/structlit_arg_wrong_type.sd"

control_native "list-index-argument-type" \
  $'      if expr_tag(get(ref kids, ai), ref nodes, ref slots) != type_tag(expected_type) {' \
  $'      if false && expr_tag(get(ref kids, ai), ref nodes, ref slots) != type_tag(expected_type) {' \
  "$ROOT/tests/negative/list_index_arg_wrong_type.sd"

control_native "list-resource-set" \
  $'    die("seedc: check: List resource elements are not supported by native set");' \
  $'    if false { die("seedc: check: List resource elements are not supported by native set"); }' \
  "$ROOT/tests/negative/list_set_resource_native.sd"

exit "$status"


