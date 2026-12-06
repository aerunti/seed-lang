#!/usr/bin/env bash
# Surface honesty: every name in spec/surface.txt must be a builtin the compiler
# knows. The check compiles one probe per name and requires that the diagnostic
# is never "call to undefined function '<name>'"; a *wrong number of arguments*
# is fine, it proves the name exists.
#
# Why this exists: until 2026-11-12 make budget compared counts, not existence,
# and the surface listed assert, exit and read while the compiler refused all
# three, so the gate reported 26/26 with three names that did not exist.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MACOS=0
if [ "${SEED_SURFACE_HOST:-native}" = "macos" ]; then MACOS=1; fi
CC="${CC:-cc}"
COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
# macOS has no timeout(1). Homebrew coreutils installs it as gtimeout, which is
# not on a non-interactive PATH; probe the standard prefixes. If neither exists,
# run the probe unbounded instead of failing it (a missing timeout would
# otherwise look like "the name exists" and silently pass the control).
TIMEOUT_BIN=""
for cand in timeout gtimeout /opt/homebrew/bin/gtimeout /usr/local/bin/gtimeout; do
  found="$(command -v "$cand" 2>/dev/null || true)"
  if [ -n "$found" ]; then TIMEOUT_BIN="$found"; break; fi
  if [ -x "$cand" ]; then TIMEOUT_BIN="$cand"; break; fi
done
timeout() {
  secs="$1"
  shift
  if [ -n "$TIMEOUT_BIN" ]; then
    "$TIMEOUT_BIN" "$secs" "$@"
  else
    "$@"
  fi
}
if ! TMP="$(mktemp -d)"; then
  echo "surface-exists: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

if ! "$CC" -std=c11 -O2 -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
     -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
  echo "surface-exists: FAIL — stage-0 build failed" >&2
  sed 's/^/  /' "$TMP/stage0.err" >&2
  exit 1
fi
if [ "$MACOS" = "1" ]; then
  HOST_RUN=("$TMP/seed0" "$ROOT/compiler/seedc.sd" "--")
else
  if ! (cd "$ROOT" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- \
         compiler/seedc.sd "$TMP/seedc") 2>"$TMP/self.err"; then
    echo "surface-exists: FAIL — seedc did not compile under seed0" >&2
    sed 's/^/  /' "$TMP/self.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
  HOST_RUN=("$TMP/seedc")
fi

pass=0
fail=0
# --control FILE runs the check against an alternate surface (the mutant above).
SURFACE="$ROOT/spec/surface.txt"
TARGET="${SEED_TARGET_ABI:-$ROOT/spec/target-abi.txt}"
if [ "${1:-}" = "--control" ]; then
  SURFACE="$2"
  SEED_SURFACE_CONTROL=0
fi

check_name() { # check_name NAME KIND SOURCE
  name=$1
  kind=$2
  source_file=$3
  src="$TMP/$name.sd"
  # Two arities: a conversion may only be recognised with its argument, and a
  # name exists if either probe avoids "undefined function".
  known=0
  for arg in "" "1"; do
    {
      echo "fn main() {"
      [ "$kind" = "unsafe_builtins" ] && echo "  unsafe {"
      echo "    let x = $name($arg);"
      echo "    print(1);"
      [ "$kind" = "unsafe_builtins" ] && echo "  }"
      echo "}"
    } > "$src"
    if timeout "$COMPILE_TIMEOUT" "${HOST_RUN[@]}" --check "$src" >"$TMP/$name.out" 2>"$TMP/$name.err"; then
      known=1
      break
    fi
    if grep -q "call to undefined function '$name'" "$TMP/$name.err"; then
      continue
    fi
    known=1
    break
  done
  if [ "$known" -eq 0 ]; then
    echo "FAIL $name: declared in $source_file but the compiler does not know it"
    fail=$((fail + 1))
    return
  fi
  pass=$((pass + 1))
}

while read -r line; do
  case "$line" in
    "safe_builtins "*|"unsafe_builtins "*|"diagnostic_builtins "*) ;;
    *) continue ;;
  esac
  check_name "${line#* }" "${line%% *}" "spec/surface.txt"
done < "$SURFACE"

# Target ABI names are all safe builtins by construction; they are declared in
# spec/target-abi.txt and counted separately from the language budget.
while read -r name; do
  [ -n "$name" ] || continue
  check_name "$name" safe_builtins "spec/target-abi.txt"
done < <(sed -n 's/^std\.[a-z]* //p' "$TARGET" | sort -u)

# The other direction: a builtin the compiler implements but the surface does
# not declare would undercount the budget. The documented builtin table is the
# list a reader trusts, so every name there that the compiler accepts must be
# declared, unless it sits in the "not in the current native subset" paragraph.
if [ "${SEED_SURFACE_CONTROL:-1}" = "1" ]; then
  declared_missing=0
  while read -r lname; do
    grep -qx "$lname" /tmp/none 2>/dev/null
    for kind in safe_builtins unsafe_builtins diagnostic_builtins; do
      grep -qx "$kind $lname" "$SURFACE" && continue 2
    done
    grep -qx "std\\.[a-z]* $lname" "$TARGET" && continue
    case "$lname" in
      # assert/read are named in LANGUAGE §7.1 only to declare them OUT of the
      # subset (they are not in the table, and tools/seed/doc_consistency.sd enforces
      # that); exit landed and is in surface.txt, so it never takes this branch.
      assert|read|f32|f64) continue ;;
    esac
    echo "FAIL $lname: in the documented builtin table but not declared in spec/surface.txt or spec/target-abi.txt"
    declared_missing=$((declared_missing + 1))
  done < <(sed -n '/^## 7\. Core builtins/,/^### 7\.4/p' "$ROOT/docs/LANGUAGE.md" \
             | grep -oE '^\| `[a-z_0-9]+' | sed 's/^| `//' | sort -u)
  if [ "$declared_missing" -ne 0 ]; then
    echo "surface-exists: FAIL — $declared_missing documented builtin(s) undeclared"
    exit 1
  fi
fi

echo "surface-exists: pass=$pass fail=$fail"
[ "$fail" -eq 0 ] || { echo "surface-exists: FAIL"; exit 1; }
echo "surface-exists: ok (every declared name is a known builtin)"

# Negative control: the same check over a surface with one invented name must
# fail. Without this, a gate that silently stopped reading the file would look
# green.
if [ "${SEED_SURFACE_CONTROL:-1}" = "1" ]; then
  cp "$ROOT/spec/surface.txt" "$TMP/mutant.txt"
  echo "safe_builtins no_such_builtin" >> "$TMP/mutant.txt"
  if bash "$0" --control "$TMP/mutant.txt" >"$TMP/control.out" 2>&1; then
    echo "surface-exists: FAIL — the control surface with an invented name passed"
    exit 1
  fi
  grep -q "no_such_builtin" "$TMP/control.out" \
    || { echo "surface-exists: FAIL — the control failed for the wrong reason"; exit 1; }
  echo "surface-exists: ok (control: an invented name is refused)"
fi
