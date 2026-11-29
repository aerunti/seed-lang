#!/usr/bin/env bash
# Runtime limits: paths no corpus case reaches.
#
# Allocator: the two rt_alloc paths nothing else exercises.
#
#   1. growth past ARENA_FLOOR (256 MiB): the arena is grown by mmap and the
#      request retried. A 36M-element List (288 MiB of payload) forces it.
#   2. exhaustion: under an address-space limit the second mmap returns
#      MAP_FAILED, which must be a defined runtime failure (`seedc: out of
#      memory or invalid size`, exit 1), not a SIGSEGV.
#
# Neither is covered by test-native: the corpus never allocates more than a few
# KiB.
#
# Output: every print path must check the write result. Writing to a full device
# or a closed descriptor used to exit 0 with the output dropped -- a program that
# reports success while losing its output. Both must now die with
# `seedc: I/O error or file too large` and exit 1.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
if ! TMP="$(mktemp -d)"; then
  echo "runtime-limits: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
. "$ROOT/tests/lib/prebuilt.sh"

if prebuilt_seedc; then
  echo "runtime-limits: using prebuilt compiler"
else
  echo "runtime-limits: building the compiler from the cold chain"
  if ! "$CC" -std=c11 -O2 -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
       -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
    echo "runtime-limits: FAIL — stage-0 build failed" >&2
    sed 's/^/  /' "$TMP/stage0.err" >&2
    exit 1
  fi
  if ! (cd "$ROOT" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- \
         compiler/seedc.sd "$TMP/seedc") 2>"$TMP/self.err"; then
    echo "runtime-limits: FAIL — seedc did not compile under seed0" >&2
    sed 's/^/  /' "$TMP/self.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
fi

fail=0
check() {
  local name="$1" src="$2"
  if ! "$TMP/seedc" "$src" "$TMP/$name.elf" 2>"$TMP/$name.err"; then
    echo "runtime-limits: FAIL — $name did not compile" >&2
    sed 's/^/  /' "$TMP/$name.err" >&2
    fail=1
    return
  fi
  chmod +x "$TMP/$name.elf"
}

# 1. growth: 36M pushes = 288 MiB, past the 256 MiB floor. The arena must grow
#    and the run must still be exact at the last index.
cat > "$TMP/grow.sd" <<'SD'
fn main() {
  let l = List[int]();
  let i = 0;
  while i < 36000000 {
    push(ref l, i);
    i = i + 1;
  }
  print(len(l));
  print(get(ref l, 35999999));
}
SD
check grow "$TMP/grow.sd"
if [ "$fail" -eq 0 ]; then
  out="$(timeout 120 "$TMP/grow.elf")"
  rc=$?
  want=$'36000000\n35999999'
  if [ "$rc" -ne 0 ] || [ "$out" != "$want" ]; then
    echo "runtime-limits: FAIL — growth case: rc=$rc out=[$out]" >&2
    fail=1
  else
    echo "runtime-limits: ok — arena grew past the 256 MiB floor"
  fi
fi

# 2. exhaustion: 1.6 GB wanted under a 400 MB address space. Fail closed.
cat > "$TMP/oom.sd" <<'SD'
fn main() {
  let l = List[int]();
  let i = 0;
  while i < 200000000 {
    push(ref l, i);
    i = i + 1;
  }
  print(len(l));
}
SD
check oom "$TMP/oom.sd"
if [ "$fail" -eq 0 ]; then
  out="$( (ulimit -v 400000; timeout 120 "$TMP/oom.elf") 2>&1 )"
  rc=$?
  want="seedc: out of memory or invalid size"
  if [ "$rc" -ne 1 ] || [ "$out" != "$want" ]; then
    echo "runtime-limits: FAIL — exhaustion case: rc=$rc out=[$out]" >&2
    fail=1
  else
    echo "runtime-limits: ok — exhaustion is a defined failure, not a signal"
  fi
fi

# 3. output: a full device and a closed descriptor must both be defined failures.
cat > "$TMP/out.sd" <<'SD'
fn main() {
  print(1);
  print("two");
  print(true);
  print('c');
  print(2.0);
  print(bytes("zz"));
}
SD
check out "$TMP/out.sd"
if [ "$fail" -eq 0 ]; then
  if [ "$("$TMP/out.elf")" != $'1\ntwo\ntrue\nc\n2\nzz' ]; then
    echo "runtime-limits: FAIL — output case does not print normally" >&2
    fail=1
  fi
  for how in full closed; do
    if [ "$how" = full ]; then
      out="$(timeout 30 "$TMP/out.elf" 2>&1 >/dev/full)"
    else
      out="$(timeout 30 "$TMP/out.elf" 2>&1 >&-)"
    fi
    rc=$?
    want="seedc: I/O error or file too large"
    if [ "$rc" -ne 1 ] || [ "$out" != "$want" ]; then
      echo "runtime-limits: FAIL — $how stdout: rc=$rc out=[$out]" >&2
      fail=1
    fi
  done
  [ "$fail" -eq 0 ] && echo "runtime-limits: ok — a failed write is a defined failure"
fi

printf '%s\n' 'seedc: index out of bounds in List' > "$TMP/slice.expected.err"
for shape in local computed borrowed; do
  for bounds in '0..4' '-1..1' '2..1'; do
    name="slice-$shape-${bounds//./_}"
    case "$shape" in
      local) program="fn main() { let b = bytes(\"abc\"); print(str(b[0..3][$bounds])); }" ;;
      computed) program="fn main() { print(str(bytes(\"abc\")[0..3][$bounds])); }" ;;
      borrowed) program="fn probe(ref b: bytes) { print(str(b[0..3][$bounds])); } fn main() { let b = bytes(\"abc\"); probe(ref b); }" ;;
    esac
    printf '%s\n' "$program" > "$TMP/$name.sd"
    check "$name" "$TMP/$name.sd"
    if [ "$fail" -eq 0 ]; then
      timeout 10 "$TMP/$name.elf" > "$TMP/$name.out" 2> "$TMP/$name.run.err"
      rc=$?
      if [ "$rc" -ne 1 ] || [ -s "$TMP/$name.out" ] ||
         ! cmp -s "$TMP/slice.expected.err" "$TMP/$name.run.err"; then
        printf 'runtime-limits: FAIL — %s: expected bounds failure, got exit %s\n' "$name" "$rc" >&2
        fail=1
      fi
    fi
  done
done
[ "$fail" -eq 0 ] && printf '%s\n' 'runtime-limits: ok — nested local/computed/borrowed slices reject invalid bounds'

cat > "$TMP/partial-write.sd" <<'SD'
fn main() { print("partial write test"); }
SD
check partial-write "$TMP/partial-write.sd"
if ! "$CC" -std=c11 -O2 -Wall -Wextra "$ROOT/tests/partial_write_trace.c" -o "$TMP/write-trace"; then
  echo 'runtime-limits: FAIL — could not build write tracer' >&2
  fail=1
elif [ "$fail" -eq 0 ]; then
  rc=0
  timeout 10 "$TMP/write-trace" "$TMP/partial-write.elf" > "$TMP/write.out" || rc=$?
  if [ "$rc" -ne 0 ] || [ "$(cat "$TMP/write.out")" != 'partial write test' ]; then
    echo "runtime-limits: FAIL — interrupted/partial write: exit $rc" >&2
    fail=1
  else
    echo 'runtime-limits: ok — interrupted and partial writes preserve output'
  fi
fi

cat > "$TMP/partial-int.sd" <<'SD'
fn main() { print(123456789); }
SD
check partial-int "$TMP/partial-int.sd"
if [ "$fail" -eq 0 ]; then
  rc=0
  timeout 10 "$TMP/write-trace" "$TMP/partial-int.elf" > "$TMP/write-int.out" || rc=$?
  if [ "$rc" -ne 0 ] || [ "$(cat "$TMP/write-int.out")" != '123456789' ]; then
    echo "runtime-limits: FAIL — interrupted/partial integer write: exit $rc" >&2
    fail=1
  else
    echo 'runtime-limits: ok — interrupted and partial integer writes preserve output'
  fi
fi

if [ "$fail" -ne 0 ]; then
  echo "runtime-limits: FAIL" >&2
  exit 1
fi
echo "runtime-limits: ok (growth, exhaustion, output)"
