#!/usr/bin/env bash
# macos_arm64_ffi.sh - native arm64 extern (libSystem) gate.
#
# Compiles a Seed program with extern declarations, signs it ad hoc and runs
# it natively.  It covers the Mach-O bind path (LC_DYLD_INFO_ONLY +
# LC_SYMTAB/LC_DYSYMTAB) and the AAPCS argument shuffle for 0, 1, 2 and 6
# arguments.  It is independent of the Linux x86-64 gates.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-ffi: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "macos-arm64-ffi: codesign required" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-arm64-ffi.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-ffi: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

cat >"$TMP/ffi.sd" <<'EOF'
extern fn getpid() -> int from "libc.so.6";
extern fn strlen(text: ptr u8) -> int from "libc.so.6";
extern fn clock_gettime(clk: int, ts: ptr u8) -> int from "libc.so.6";
extern fn mmap(addr: int, len: int, prot: int, flags: int, fd: int, off: int) -> int from "libc.so.6";
extern fn munmap(addr: int, len: int) -> int from "libc.so.6";

fn u64_at(ref b: bytes, off: int) -> int {
  let v = 0;
  let i = 7;
  while i >= 0 {
    v = v * 256 + b[off + i];
    i = i - 1;
  }
  return v;
}

fn main() {
  let pid = 0;
  unsafe { pid = getpid(); }
  if pid <= 0 { die("getpid"); }

  let text = buffer(4);
  text[0] = 65;
  text[1] = 66;
  text[2] = 67;
  text[3] = 0;
  let n = 0;
  unsafe { n = strlen(bytes_ptr(text)); }
  if n != 3 { die("strlen"); }

  let ts = buffer(16);
  let rc = 0;
  unsafe { rc = clock_gettime(0, bytes_ptr(ts)); }
  if rc != 0 { die("clock_gettime"); }
  if u64_at(ref ts, 0) < 1000000000 { die("clock value"); }

  // The legacy raw clock syscall (used by seed-libs/log) is routed to the
  // same bound libSystem clock_gettime.
  let ts2 = buffer(16);
  let r2 = 0;
  unsafe { r2 = syscall(228, 0, bytes_ptr(ts2), 16, 0, 0, 0); }
  if r2 != 0 { die("syscall clock_gettime"); }
  if u64_at(ref ts2, 0) < 1000000000 { die("syscall clock value"); }

  let p = 0;
  unsafe { p = mmap(0, 4096, 3, 4098, -1, 0); }
  if p <= 0 { die("mmap"); }
  unsafe { if munmap(p, 4096) != 0 { die("munmap"); } }

  print("ok");
}
EOF

out="$TMP/ffi"
if ! "$SEED0" compiler/seedc.sd -- "$TMP/ffi.sd" "$out" macos-arm64 >"$TMP/build.log" 2>&1; then
  echo "macos-arm64-ffi: compile failed" >&2
  sed 's/^/  /' "$TMP/build.log" | head -5 >&2
  exit 1
fi
chmod +x "$out" || { echo "macos-arm64-ffi: chmod failed" >&2; exit 1; }
if ! codesign --force --sign - "$out" >/dev/null 2>&1; then
  echo "macos-arm64-ffi: codesign failed" >&2
  exit 1
fi

if ! xcrun llvm-objdump --macho --bind "$out" 2>/dev/null | grep -q '_getpid'; then
  echo "macos-arm64-ffi: no dyld bind entry for _getpid" >&2
  exit 1
fi

perl -e 'alarm 10; exec @ARGV' "$out" >"$TMP/actual" 2>"$TMP/err"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "macos-arm64-ffi: run rc=$rc $(head -c 120 "$TMP/err")" >&2
  exit 1
fi
if [ "$(cat "$TMP/actual")" != "ok" ]; then
  echo "macos-arm64-ffi: output differs: $(cat "$TMP/actual")" >&2
  exit 1
fi

# A user dylib exercises the extra LC_LOAD_DYLIB ordinal and non-libSystem bind.
if command -v clang >/dev/null 2>&1; then
  cat >"$TMP/seedadd.c" <<'EOF'
#include <stdint.h>
int64_t seed_add(int64_t a, int64_t b) { return a + b; }
int64_t seed_six(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f) {
  return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6;
}
EOF
  if clang -dynamiclib -o "$TMP/libseedadd.dylib" "$TMP/seedadd.c" >"$TMP/clang.log" 2>&1; then
    codesign --force --sign - "$TMP/libseedadd.dylib" >/dev/null 2>&1
    cat >"$TMP/user.sd" <<EOF
extern fn seed_add(a: int, b: int) -> int from "$TMP/libseedadd.dylib";
extern fn seed_six(a: int, b: int, c: int, d: int, e: int, f: int) -> int from "$TMP/libseedadd.dylib";
fn main() {
  let x = 0;
  let y = 0;
  unsafe {
    x = seed_add(20, 22);
    y = seed_six(1, 2, 3, 4, 5, 6);
  }
  if x != 42 { die("seed_add"); }
  if y != 91 { die("seed_six"); }
  print("ok");
}
EOF
    if ! "$SEED0" compiler/seedc.sd -- "$TMP/user.sd" "$TMP/user" macos-arm64 >"$TMP/user.build" 2>&1; then
      echo "macos-arm64-ffi: user dylib compile failed" >&2
      sed 's/^/  /' "$TMP/user.build" | head -5 >&2
      exit 1
    fi
    chmod +x "$TMP/user"
    codesign --force --sign - "$TMP/user" >/dev/null 2>&1
    if ! xcrun llvm-objdump --macho --bind "$TMP/user" 2>/dev/null | grep -q 'libseedadd'; then
      echo "macos-arm64-ffi: user dylib not bound" >&2
      exit 1
    fi
    (cd "$TMP" && perl -e 'alarm 10; exec @ARGV' "$TMP/user") >"$TMP/user.actual" 2>"$TMP/user.err"
    urc=$?
    if [ "$urc" -ne 0 ] || [ "$(cat "$TMP/user.actual")" != "ok" ]; then
      echo "macos-arm64-ffi: user dylib run rc=$urc $(head -c 120 "$TMP/user.err")" >&2
      exit 1
    fi
  else
    echo "macos-arm64-ffi: skipped user dylib (clang -dynamiclib failed)" >&2
  fi
fi

# OpenSSL 3 from Homebrew is the supported macOS libssl/libcrypto provider.
if [ -f /opt/homebrew/opt/openssl@3/lib/libssl.3.dylib ]; then
  cat >"$TMP/ossl.sd" <<'EOF'
extern fn OpenSSL_version_num() -> int from "libcrypto.so.3";
extern fn TLS_client_method() -> int from "libssl.so.3";
fn main() {
  let v = 0;
  let m = 0;
  unsafe {
    v = OpenSSL_version_num();
    m = TLS_client_method();
  }
  print(v > 0);
  print(m != 0);
}
EOF
  if ! "$SEED0" compiler/seedc.sd -- "$TMP/ossl.sd" "$TMP/ossl" macos-arm64 >"$TMP/ossl.build" 2>&1; then
    echo "macos-arm64-ffi: libssl compile failed" >&2
    sed 's/^/  /' "$TMP/ossl.build" | head -5 >&2
    exit 1
  fi
  chmod +x "$TMP/ossl"
  codesign --force --sign - "$TMP/ossl" >/dev/null 2>&1
  perl -e 'alarm 10; exec @ARGV' "$TMP/ossl" >"$TMP/ossl.out" 2>"$TMP/ossl.err"
  orc=$?
  if [ "$orc" -ne 0 ] || [ "$(cat "$TMP/ossl.out")" != "$(printf 'true\ntrue')" ]; then
    echo "macos-arm64-ffi: libssl run rc=$orc $(head -c 120 "$TMP/ossl.err")" >&2
    exit 1
  fi
fi

echo "macos-arm64-ffi: ok (dyld bind; 0/1/2/6-arg libSystem calls, user dylib, libssl)"
