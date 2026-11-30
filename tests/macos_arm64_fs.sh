#!/usr/bin/env bash
# macos_arm64_fs.sh - native arm64 filesystem gate.
#
# Exercises the BSD syscall translations that back the portable file slice:
# open/write/close, read_file/write_file, fstat size, getdents (read_dir) and
# fstatat (entry size/kind).  It is independent of the Linux x86-64 gates.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-fs: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "macos-arm64-fs: codesign required" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-arm64-fs.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-fs: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

DIR="$TMP/tree"
mkdir -p "$DIR/sub"
printf 'alpha' > "$DIR/a.txt"
printf 'bravo!' > "$DIR/b.txt"

cat >"$TMP/fs.sd" <<EOF
fn contains(text: string, want: string) -> bool {
  let n = len(want);
  let i = 0;
  while i + n <= len(text) {
    let j = 0;
    let ok = true;
    while j < n {
      if byte_at(text, i + j) != byte_at(want, j) {
        ok = false;
        j = n;
      } else {
        j = j + 1;
      }
    }
    if ok { return true; }
    i = i + 1;
  }
  return false;
}

fn main() {
  write_file("$DIR/c.txt", "charlie");
  let round = read_file("$DIR/c.txt");
  if round != "charlie" { die("write_file/read_file roundtrip"); }
  match read_dir("$DIR") {
    Result.Ok(listing) => {
      if !contains(listing, "a.txt\t5\tf\n") { die("a.txt entry"); }
      if !contains(listing, "b.txt\t6\tf\n") { die("b.txt entry"); }
      if !contains(listing, "c.txt\t7\tf\n") { die("c.txt entry"); }
      if !contains(listing, "sub\t") { die("sub entry"); }
      if !contains(listing, "\td\n") { die("directory kind"); }
      match read_dir("tree") {
        Result.Ok(rel) => {
          if !contains(rel, "a.txt\t5\tf\n") { die("relative read_dir"); }
        }
        Result.Err(e) => { die("relative read_dir: " + e); }
      }
      print("ok");
    }
    Result.Err(e) => { die("read_dir: " + e); }
  }
}
EOF

out="$TMP/fs"
if ! "$SEED0" compiler/seedc.sd -- "$TMP/fs.sd" "$out" macos-arm64 >"$TMP/build.log" 2>&1; then
  echo "macos-arm64-fs: compile failed" >&2
  sed 's/^/  /' "$TMP/build.log" | head -5 >&2
  exit 1
fi
chmod +x "$out" || { echo "macos-arm64-fs: chmod failed" >&2; exit 1; }
if ! codesign --force --sign - "$out" >/dev/null 2>&1; then
  echo "macos-arm64-fs: codesign failed" >&2
  exit 1
fi

(cd "$TMP" && perl -e 'alarm 10; exec @ARGV' "$out") >"$TMP/actual" 2>"$TMP/err"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "macos-arm64-fs: run rc=$rc $(head -c 120 "$TMP/err")" >&2
  exit 1
fi
if [ "$(cat "$TMP/actual")" != "ok" ]; then
  echo "macos-arm64-fs: output differs: $(cat "$TMP/actual")" >&2
  exit 1
fi

echo "macos-arm64-fs: ok (write_file, read_file, read_dir sizes and kinds)"
