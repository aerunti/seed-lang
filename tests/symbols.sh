#!/usr/bin/env bash
# Symbols gate: the ELF the compiler writes must carry function names.
#
# Why this exists: the compiler wrote no section headers at all, so `gdb` and
# `readelf` saw bare addresses — a crash was a hex number, and nothing could say
# which Seed function it came from. The compiler now appends .symtab/.strtab/
# .shstrtab *outside* every LOAD segment (nothing is mapped or loaded), which
# gives the names back without touching the code, the data or the layout.
#
# The control is a mutated compiler whose symbol block is disabled: it must build
# and run, and the gate must go red. A control that stays green proves nothing.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
if ! TMP="$(mktemp -d)"; then
  echo "symbols: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

build_compiler() { # build_compiler SRC_TREE OUT
  local src=$1 out=$2
  "$CC" -std=c11 -O2 -I "$src/bootstrap" "$src"/bootstrap/*.c -o "$TMP/seed0" \
    2>"$TMP/s0.err" || { echo "symbols: FAIL — stage-0 build" >&2; sed 's/^/  /' "$TMP/s0.err" >&2; return 1; }
  ( cd "$src" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- \
      compiler/seedc.sd "$out" ) 2>"$TMP/self.err" || {
      echo "symbols: FAIL — seedc did not compile" >&2; sed 's/^/  /' "$TMP/self.err" >&2; return 1; }
  chmod +x "$out"
}

# The probe program: two functions, so one name is not a fluke.
cat >"$TMP/probe.sd" <<'EOF'
fn twice(x: int) -> int {
  return x + x;
}

fn main() {
  print(twice(21));
}
EOF

check_symbols() { # check_symbols COMPILER EXPECT  (EXPECT = yes|no)
  local cc=$1 expect=$2 got
  if ! "$cc" "$TMP/probe.sd" "$TMP/probe.elf" 2>"$TMP/probe.err"; then
    echo "symbols: FAIL — the probe did not compile" >&2
    sed 's/^/  /' "$TMP/probe.err" >&2
    return 1
  fi
  chmod +x "$TMP/probe.elf"
  got="$(readelf -s --wide "$TMP/probe.elf" 2>/dev/null | awk '$4=="FUNC" {print $8}' | sort | tr '\n' ' ')"
  if [ "$expect" = yes ]; then
    case "$got" in
      *main*twice*|*twice*main*) : ;;
      *) echo "symbols: FAIL — readelf sees [$got], want main and twice" >&2; return 1 ;;
    esac
    # gdb must resolve the name, and land inside the code segment.
    local out
    out="$(gdb -batch -ex "break main" -ex run -ex "info registers rip" \
           "$TMP/probe.elf" 2>&1)"
    case "$out" in
      *"Breakpoint 1 at 0x"*) : ;;
      *) echo "symbols: FAIL — gdb could not resolve 'break main'" >&2
         printf '%s\n' "$out" | head -5 >&2; return 1 ;;
    esac
    case "$out" in
      *"in main ()"*) : ;;
      *) echo "symbols: FAIL — gdb did not report the breakpoint in main" >&2
         printf '%s\n' "$out" | head -6 >&2; return 1 ;;
    esac
  else
    if [ -n "${got// /}" ]; then
      echo "symbols: FAIL — the control compiler still emits [$got]" >&2
      return 1
    fi
    # The block is host tooling: with it gone the program must still run. A
    # control whose output stops working mutated something that is not inert.
    local ran
    if ! ran="$("$TMP/probe.elf" 2>&1)"; then
      echo "symbols: FAIL — the control program does not run: $ran" >&2
      return 1
    fi
    if [ "$ran" != "42" ]; then
      echo "symbols: FAIL — the control program printed [$ran], want 42" >&2
      return 1
    fi
  fi
  return 0
}

echo "symbols: building the compiler"
build_compiler "$ROOT" "$TMP/seedc" || exit 1
echo "symbols: checking the real compiler has names"
check_symbols "$TMP/seedc" yes || exit 1

echo "symbols: control — a compiler with the symbol block disabled must lose them"
mkdir -p "$TMP/mut/compiler"
cp -r "$ROOT/bootstrap" "$TMP/mut/bootstrap"
cp "$ROOT"/compiler/*.sd "$TMP/mut/compiler/"
# The block opens right after its banner comment, so the mutation is anchored to
# the banner and takes the first `if g_bare == 0` guard below it -- whatever the
# rest of the condition says. Matching the whole line instead let the control
# drift onto the entry stub's guard 200 lines later, which removes the
# arch_prctl that sets gs and makes every program the mutated compiler writes
# crash on a corrupted thread pointer.
BANNER='  // ---- symbols (host tooling only'
if ! awk -v banner="$BANNER" '
  index($0, banner) == 1 { insym = 1; start = NR }
  insym && /^  if g_bare == 0/ {
    if (NR - start > 12) { bad = 1 }
    sub(/g_bare == 0/, "g_bare == 3"); insym = 0
  }
  END { if (bad || insym) exit 1 }
  { print }
' "$ROOT/compiler/checker.sd" >"$TMP/mut/compiler/checker.sd"; then
  echo "symbols: FAIL — could not write the mutated source" >&2
  exit 1
fi
if cmp -s "$ROOT/compiler/checker.sd" "$TMP/mut/compiler/checker.sd"; then
  echo "symbols: FAIL — the mutation did not apply (the control would prove nothing)" >&2
  exit 1
fi
build_compiler "$TMP/mut" "$TMP/seedc_mut" || exit 1
check_symbols "$TMP/seedc_mut" no || exit 1

echo "symbols: ok (.symtab names the functions, gdb breaks by name, and the control loses them)"
