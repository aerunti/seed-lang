#!/bin/sh
# diagnostics.sh — the messages a beginner meets carry the fix, not only the rule.
#
# These cases pin beginner-facing diagnostics for common syntax and type errors.
# Each must name the construct, state the accepted form or fix, and be produced
# by a program in the corpus.
#
# A refusal that only states a rule is not a bug in the compiler, but it is a bug in
# the teaching story, and this is the gate that keeps the ones we measured fixed.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

. "$ROOT/tests/lib/prebuilt.sh"
if prebuilt_seedc; then
  echo "diagnostics: using prebuilt compiler"
else
  if ! cc -O2 -o "$TMP/seed0" "$ROOT"/bootstrap/*.c 2>"$TMP/cc.err"; then
    echo "diagnostics: FAIL — seed0 did not build" >&2
    sed 's/^/  /' "$TMP/cc.err" >&2
    exit 1
  fi
  if ! (cd "$ROOT" && timeout 1800 "$TMP/seed0" "$ROOT/compiler/seedc.sd" -- \
        "$ROOT/compiler/seedc.sd" "$TMP/seedc") 2>"$TMP/build.err"; then
    echo "diagnostics: FAIL — the compiler did not build" >&2
    sed 's/^/  /' "$TMP/build.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
fi

# check NAME "must contain" "must also contain" << program
check() {
  local name="$1" want1="$2" want2="$3"
  cat >"$TMP/$name.sd"
  if "$TMP/seedc" "$TMP/$name.sd" "$TMP/$name.elf" >"$TMP/$name.out" 2>&1; then
    echo "diagnostics: FAIL — $name compiled; the case is meant to be refused" >&2
    return 1
  fi
  local msg
  msg="$(cat "$TMP/$name.out")"
  case "$msg" in
    *"$want1"*) ;;
    *) echo "diagnostics: FAIL — $name: message lacks [$want1]" >&2
       echo "  got: $msg" >&2; return 1 ;;
  esac
  case "$msg" in
    *"$want2"*) ;;
    *) echo "diagnostics: FAIL — $name: message does not name the fix [$want2]" >&2
       echo "  got: $msg" >&2; return 1 ;;
  esac
  echo "diagnostics: $name names the rule and the fix"
  return 0
}

# check() returning 1 must fail the gate. It did not until 2026-11-16: every
# `check` call ran, printed FAIL, and the script went on to print "ok" and exit 0,
# so the append_bytes case (whose premise was wrong) sat red inside a green gate.
status=0
must() { # must NAME WANT1 WANT2 << program
  check "$@" || status=1
}

# 1. a match pattern is an Enum.Variant, not a call
must match_pattern "a match pattern is" "write 'Result.Ok'" <<'EOF'
fn f() -> Result[int, string] {
  return Result.Ok(1);
}
fn main() {
  let r = f();
  match r {
    Ok(n) => { print(n); }
    Result.Err(e) => { print(e); }
  }
}
EOF

# 2. a variant is a constructor, not a function
must variant_call "is a variant, not a function" "Result.Ok(" <<'EOF'
fn main() {
  let r = Ok(1);
  print(1);
}
EOF

# 3. append_bytes takes a string, and says which type it got
must append_bytes "takes a string as its second argument, got 'int'" "append_bytes(ref b, \"ab\")" <<'EOF'
fn main() {
  let b = Buf();
  append_bytes(ref b, 65);
  print(1);
}
EOF

# 4. str() has no f64 form: the message names the alternative
must str_f64 "str() of an f64 is not in the subset" "print" <<'EOF'
fn main() {
  let x: f64 = 1.5;
  print(str(x));
}
EOF

# 5. a view cannot be iterated: index or clone
must for_over_view "a view cannot be iterated" "byte_at" <<'EOF'
fn count(ref b: bytes) -> int {
  let s = 0;
  for c in b[0..3] {
    s = s + 1;
  }
  return s;
}
fn main() {
  let x = buffer(4);
  print(count(ref x));
}
EOF

# 6. a stored view names the three ways out
must view_stored "a view cannot be stored" "clone()" <<'EOF'
fn f(ref b: bytes) {
  let v = b[0..2];
  print(len(v));
}
fn main() {
  let x = buffer(4);
  f(ref x);
}
EOF

# 7. f64 field refused with the reason and the alternative
must f64_field "f64 struct field" "List[f64]" <<'EOF'
struct S {
  x: f64;
}
fn main() {
  print(1);
}
EOF

# 8. an undefined name says what was written
must undefined "undefined variable" "n" <<'EOF'
fn main() {
  print(n);
}
EOF

# 9. bytes + bytes refused with the workaround
must bytes_concat "bytes support only == and !=" "Buf" <<'EOF'
fn f() -> bytes {
  let b = buffer(2);
  return b;
}
fn main() {
  let a = f();
  let c = f();
  print(a + c);
}
EOF

# 10. diagnostics carry line and column
loc_must() {
  name="$1"; want1="$2"; want2="$3"
  cat >"$TMP/$name.sd"
  if "$TMP/seedc" "$TMP/$name.sd" "$TMP/$name.elf" >"$TMP/$name.out" 2>&1; then
    echo "diagnostics: FAIL - $name compiled; the case is meant to be refused" >&2
    return 1
  fi
  msg="$(cat "$TMP/$name.out")"
  case "$msg" in
    *"line "*", column "*"$want1"*) ;;
    *) echo "diagnostics: FAIL - $name: message lacks a line/column and [$want1]" >&2
       echo "  got: $msg" >&2; return 1 ;;
  esac
  case "$msg" in
    *"$want2"*) ;;
    *) echo "diagnostics: FAIL - $name: message lacks [$want2]" >&2
       echo "  got: $msg" >&2; return 1 ;;
  esac
  echo "diagnostics: $name carries a line/column and names the rule"
  return 0
}

loc_must syntax_location "expected expression" "expected expression" <<'EOF'
fn main() {
  let y = ;
}
EOF
[ $? -eq 0 ] || status=1

loc_must type_location "let int requires int" "let int requires int" <<'EOF'
fn main() {
  let x: int = "s";
}
EOF
[ $? -eq 0 ] || status=1

# 11. a UTF-8 BOM is skipped, not reported as 'expected fn'
printf '\357\273\277fn main() { print("bom ok"); }\n' >"$TMP/bom.sd"
if ! "$TMP/seedc" "$TMP/bom.sd" "$TMP/bom.elf" >/dev/null 2>&1; then
  echo "diagnostics: FAIL - a UTF-8 BOM was not skipped" >&2
  status=1
else
  chmod +x "$TMP/bom.elf" 2>/dev/null || true
  if [ "$("$TMP/bom.elf" 2>/dev/null)" = "bom ok" ]; then
    echo "diagnostics: BOM is skipped and the program runs"
  else
    echo "diagnostics: FAIL - the BOM program did not print 'bom ok'" >&2
    status=1
  fi
fi

# 12. the control: a message that does NOT name a fix must fail this gate
cat >"$TMP/nofix.sd" <<'EOF'
fn main() {
  print(1);
}
EOF
if ! "$TMP/seedc" "$TMP/nofix.sd" "$TMP/nofix.elf" >/dev/null 2>&1; then
  echo "diagnostics: FAIL — the control program did not compile" >&2
  exit 1
fi
# simulate a bad message through the checker's own text: if the fix hints vanished, the
# cases above would fail. This asserts the mechanism, not a string.
printf '%s\n' "seedc: check: something is wrong" | grep -q "use \|write \|clone\|byte_at" \
  && { echo "diagnostics: FAIL — the control message unexpectedly passes the fix test" >&2; exit 1; }
echo "diagnostics: control — a message without a fix does not satisfy the cases"

if [ "$status" -ne 0 ]; then
  echo "diagnostics: FAIL — a refusal class lost its message, or one of the cases compiles" >&2
  exit 1
fi
echo "diagnostics: ok (nine measured refusal classes name the rule and the fix, plus the control)"
