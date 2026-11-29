#!/bin/sh
# surface_coverage.sh — every name the manual promises is exercised by a program
# that runs.
#
# A name in spec/surface.txt is a claim; the evidence is a program in examples/ or
# tests/intersections/ that uses it and is executed by the suite. Without this gate a
# builtin can be listed, compiled against (make surface-exists proves the compiler
# knows the name) and never actually run, which is how `exit` sat listed-but-missing
# before 2026-11-12.
#
# Bare-metal-only names are exercised by `make boot` (a different harness, one case
# per device), so they are listed here with the gate that covers them instead of a
# Seed file that cannot run on the host. Everything else must appear in a program.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SURFACE="${SEED_SURFACE:-$ROOT/spec/surface.txt}"

[ -f "$SURFACE" ] || { echo "surface-coverage: no $SURFACE" >&2; exit 1; }

# bare_covered NAME -> the gate that runs it on the bare target
bare_covered() {
  case "$1" in
    disk_byte|disk_set_byte) return 0 ;;   # make boot: ATA sector read/write cases
    *) return 1 ;;
  esac
}

missing=""
names=$(sed -n 's/^safe_builtins //p' "$SURFACE")
n=0
for name in $names; do
  n=$((n + 1))
  if bare_covered "$name"; then
    continue
  fi
  # a call site, in a program the suite executes
  hit=""
  # executed programs: examples, intersections, and the fixtures the suite lists as
  # defined runtime failures (a `die` case is a program that runs and fails on purpose).
  # seedc_net.sh and seedc_io.sh carry their runtime programs in heredocs and
  # run them under their corresponding make gates.
  for f in "$ROOT"/examples/*.sd "$ROOT"/tests/intersections/*.sd \
           "$ROOT"/tests/negative/die_message.sd "$ROOT"/tests/seedc_net.sh \
           "$ROOT"/tests/seedc_io.sh; do
    [ -f "$f" ] || continue
    if grep -qE "(^|[^A-Za-z0-9_])${name}\\(" "$f"; then
      hit="$f"
      break
    fi
  done
  if [ -z "$hit" ]; then
    missing="$missing $name"
  fi
done

if [ "$n" -eq 0 ]; then
  echo "surface-coverage: FAIL — no safe_builtins in $SURFACE (the extractor broke)" >&2
  exit 1
fi
if [ -n "$missing" ]; then
  echo "surface-coverage: FAIL — these names are in the surface but no executed program uses them:" >&2
  for m in $missing; do echo "  $m" >&2; done
  echo "  (add a case to examples/ or tests/intersections/, or make it a bare-only name" >&2
  echo "   with its gate in this script's bare_covered list)" >&2
  exit 1
fi

# control: the extractor must find a name that certainly exists
if ! printf '%s\n' "$names" | grep -qx "print"; then
  echo "surface-coverage: FAIL — 'print' is not in the surface list: the file or the extractor is wrong" >&2
  exit 1
fi

echo "surface-coverage: ok ($n safe builtins, each used by an executed program or a bare case)"
