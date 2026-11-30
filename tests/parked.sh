#!/bin/sh
# parked.sh — the parked decisions are still parked.
#
# ROADMAP §2.1 closes items with "no consumer, no slice", and four items are parked
# that way (C1 in ROADMAP: `bytes + bytes`, a filesystem on bare metal, N4 caller
# storage, N10 L5). A decision that is parked is only honest if a slice that lands
# anyway *trips* here: the tripwire is not that the feature is missing, it is that
# implementing it without revisiting the decision is a silent surface change.
#
# Each case is one refusal the checker or the target makes today, with the message it
# makes. When a case starts failing, the answer is to open the decision card, not to
# delete the case.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

. "$ROOT/tests/lib/prebuilt.sh"
if prebuilt_seedc; then
  echo "parked: using prebuilt compiler"
else
  if ! cc -O2 -o "$TMP/seed0" "$ROOT"/bootstrap/*.c 2>"$TMP/cc.err"; then
    echo "parked: FAIL — seed0 did not build" >&2
    sed 's/^/  /' "$TMP/cc.err" >&2
    exit 1
  fi
  if ! (cd "$ROOT" && timeout 1800 "$TMP/seed0" "$ROOT/compiler/seedc.sd" -- \
        "$ROOT/compiler/seedc.sd" "$TMP/seedc") 2>"$TMP/build.err"; then
    echo "parked: FAIL — the compiler did not build" >&2
    sed 's/^/  /' "$TMP/build.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
fi

# refusal <name> <expected substring> <source on stdin>
refusal() {
  local name="$1" want="$2"
  cat >"$TMP/$name.sd"
  if "$TMP/seedc" "$TMP/$name.sd" "$TMP/$name.elf" >"$TMP/$name.out" 2>&1; then
    echo "parked: FAIL — $name compiled: a parked decision was implemented without" >&2
    echo "  revisiting its card (ROADMAP §2.1 C1)" >&2
    return 1
  fi
  if ! grep -qF "$want" "$TMP/$name.out"; then
    echo "parked: FAIL — $name was refused, but not for the recorded reason:" >&2
    echo "  want a message containing [$want], got [$(cat "$TMP/$name.out")]" >&2
    return 1
  fi
  echo "parked: $name still refused ($want)"
}

refusal bytes_plus_bytes "bytes support only == and !=" <<'EOF'
fn f() -> bytes {
  let b = buffer(2);
  return b;
}

fn main() {
  let a = f();
  let b = f();
  print(a + b);
}
EOF

refusal str_f64 "str() of an f64 is not in the subset" <<'EOF'
fn main() {
  let x: f64 = 1.5;
  print(str(x));
}
EOF

# A file on bare metal is a decision, not a gap: every file builtin is refused by
# name on that target (docs/DECISIONS "What is a file on a machine with no
# kernel?"). `make boot` checks the wording; here the tripwire is that the refusal
# still exists at all for one builtin.
cat >"$TMP/bare_file.sd" <<'EOF'
fn main() {
  let f = open("/tmp/x", "r");
  print(f);
}
EOF
if "$TMP/seedc" "$TMP/bare_file.sd" "$TMP/bare_file.img" bare >"$TMP/bare_file.out" 2>&1; then
  echo "parked: FAIL — a file builtin was accepted on bare metal" >&2
  exit 1
fi
if ! grep -qF "filesystem" "$TMP/bare_file.out"; then
  echo "parked: FAIL — the bare file builtin was refused for another reason: $(cat "$TMP/bare_file.out")" >&2
  exit 1
fi
echo "parked: file builtins are still refused on bare metal"

echo "parked: ok (bytes+bytes, str(f64) and a bare-metal file are all still refused with their recorded reasons)"
