#!/usr/bin/env bash
# Script-mode acceptance: shebang, argv, stdin, env, stderr/exit, imports,
# the compiled-binary cache (hit/touch/edit/concurrency/TTL) and paths with
# spaces. POSIX only; tests/scripting/run.ps1 covers Windows.
set -u
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SEEDC_BIN="${SEEDC_BIN:-$ROOT/.build/seedc}"
RUN="$ROOT/tools/seed_run.sh"
TMP="${TMPDIR:-/tmp}/seed-scripting.$$"
FAILS=0
CHECKS=0

die() { printf 'scripting: %s\n' "$*" >&2; exit 1; }
ok() { CHECKS=$((CHECKS + 1)); }
bad() { CHECKS=$((CHECKS + 1)); FAILS=$((FAILS + 1)); printf 'FAIL: %s\n' "$*" >&2; }
eq() { if [ "$2" = "$3" ]; then ok; else bad "$1: expected [$3], got [$2]"; fi; }

[ -x "$SEEDC_BIN" ] || die "compiler not found: $SEEDC_BIN (set SEEDC_BIN)"
[ -f "$RUN" ] || die "runner not found: $RUN"

mkdir -p "$TMP/cache" "$TMP/bin" || die "cannot create $TMP"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/seedc-log" <<EOS
#!/bin/bash
printf '%s\n' "\$*" >> "$TMP/compile.log"
exec "$SEEDC_BIN" "\$@"
EOS
chmod +x "$TMP/seedc-log"
export SEEDC_BIN="$TMP/seedc-log"
export SEED_BIN="$TMP/cache"

cat > "$TMP/bin/seed" <<EOS
#!/bin/bash
exec bash "$ROOT/tools/seed_project.sh" "\$@"
EOS
chmod +x "$TMP/bin/seed"

compiles() { if [ -f "$TMP/compile.log" ]; then wc -l < "$TMP/compile.log" | tr -d ' '; else printf 0; fi; }
reset_cache() { rm -rf "$TMP/cache"; mkdir -p "$TMP/cache"; rm -f "$TMP/compile.log"; }

# 1. shebang through the installed-style dispatcher
cp "$HERE/hello.sd" "$TMP/hello.sd"
chmod +x "$TMP/hello.sd"
out=$(cd "$TMP" && PATH="$TMP/bin:$PATH" ./hello.sd)
eq "hello via shebang" "$out" "hello-script"

# 2. seed run
out=$(bash "$RUN" "$HERE/hello.sd")
eq "hello via seed run" "$out" "hello-script"

# 3. argv: 0, spaces, 64 cap
reset_cache
eq "args 0" "$(bash "$RUN" "$HERE/args.sd" | head -n 1)" "0"
got=()
while IFS= read -r line; do
  got+=("$line")
done < <(bash "$RUN" "$HERE/args.sd" alpha "beta gamma" delta)
eq "args count" "${got[0]}" "3"
eq "args spaced" "${got[2]}" "beta gamma"
eq "args 64 cap" "$(bash "$RUN" "$HERE/args.sd" $(seq 1 70) | head -n 1)" "64"

# 4. stdin (LF and CRLF)
out=$(printf 'one\ntwo\n' | bash "$RUN" "$HERE/stdin.sd")
eq "stdin lf" "$out" "first=one
second=two
eof_len=0"
out=$(printf 'one\r\ntwo\r\n' | bash "$RUN" "$HERE/stdin.sd")
eq "stdin crlf" "$out" "first=one
second=two
eof_len=0"

# 5. env
out=$(HOME=/tmp/seed-home bash "$RUN" "$HERE/env.sd")
eq "env" "$out" "home=/tmp/seed-home
missing=[]"

# 6. stderr and exit code
err=$(bash "$RUN" "$HERE/exit.sd" 2>&1 >/dev/null); rc=$?
eq "exit code" "$rc" "7"
eq "stderr" "$err" "diagnostic"

# 7. imports
eq "import" "$(bash "$RUN" "$HERE/import.sd")" "hi script"

# 8. error keeps the real line number with a shebang on line 1
msg=$(bash "$RUN" "$HERE/error.sd" 2>&1 >/dev/null || true)
case "$msg" in
  *"line 3"*) ok ;;
  *) bad "diagnostic line: $msg" ;;
esac

# 9. cache: compile once, reuse, touch keeps, edit invalidates
reset_cache
cp "$HERE/hello.sd" "$TMP/cachetest.sd"
bash "$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache first compile" "$(compiles)" "1"
bash "$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache hit" "$(compiles)" "1"
sleep 1.1
touch "$TMP/cachetest.sd"
bash "$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache touch" "$(compiles)" "1"
printf '\n// cache edit\n' >> "$TMP/cachetest.sd"
bash "$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache edit" "$(compiles)" "2"

# 10. concurrent first runs compile once
reset_cache
bash "$RUN" "$HERE/hello.sd" >/dev/null &
p1=$!
bash "$RUN" "$HERE/hello.sd" >/dev/null &
p2=$!
wait "$p1" "$p2"
eq "cache concurrency" "$(compiles)" "1"

# 11. path with a space
mkdir -p "$TMP/dir with space"
cp "$HERE/hello.sd" "$TMP/dir with space/hello.sd"
eq "space path" "$(bash "$RUN" "$TMP/dir with space/hello.sd")" "hello-script"

# 11b. BOM + CRLF source in a Unicode directory
mkdir -p "$TMP/dir ç"
printf '\xef\xbb\xbf' > "$TMP/dir ç/bom.sd"
sed 's/$/\r/' "$HERE/hello.sd" >> "$TMP/dir ç/bom.sd"
eq "bom crlf path" "$(bash "$RUN" "$TMP/dir ç/bom.sd")" "hello-script"

# 11c. cwd/chdir
eq "cwd chdir" "$(bash "$RUN" "$HERE/cwd.sd")" "before_ok=true
chdir=0
chdir_back=0
at_before=true
chdir_bad_negative=true"

# 11d. mutable filesystem
eq "fs mkdir rename remove" "$(bash "$RUN" "$HERE/fs.sd")" "mkdir=0
file_exists=true
stat_dir=1
stat_file=0
rename=0
moved=true
old_gone=true
rm_file=0
file_gone=true
stat_gone=-1
rm_dir=0
recreate=0
rm_dir2=0"

# 11e. process run/capture (Linux and macOS arm64; Windows is fail-closed)
if [ "$(uname -s)" = "Linux" ]; then
  eq "process run/capture" "$(bash "$RUN" "$HERE/process.sd")" "out=hello-capture
capture_status=0
run=7
run_status=7
missing=127"
elif [ "$(uname -s)" = "Darwin" ]; then
  # posix_spawn reports ENOENT before a child exists, so the failure status is
  # -1 instead of the Linux child's 127.
  eq "process run/capture" "$(bash "$RUN" "$HERE/process.sd")" "out=hello-capture
capture_status=0
run=7
run_status=7
missing=-1"
fi

if [ "$(uname -s)" = "Linux" ] || [ "$(uname -s)" = "Darwin" ]; then
  eq "process timeout" "$(bash "$RUN" "$HERE/timeout.sd")" "rc=124
fast=true
status=124"
fi

# 12. cache stat and TTL clean
n=$(bash "$RUN" cache stat | sed -n 's/^scripts=\([0-9]*\).*/\1/p')
[ "${n:-0}" -ge 1 ] && ok || bad "cache stat: $n"
SEED_SCRIPT_TTL=1 bash -c "sleep 2; bash '$RUN' cache clean" >/dev/null 2>&1
n=$(bash "$RUN" cache stat | sed -n 's/^scripts=\([0-9]*\).*/\1/p')
eq "cache ttl clean" "${n:-x}" "0"

# 12b. hardening: metrics, size cap/LRU and symlink refusal
reset_cache
bash "$RUN" "$HERE/hello.sd" >/dev/null
stat=$(bash "$RUN" cache stat)
case "$stat" in *hits=0*misses=1*compiles=1*) ok ;; *) bad "cache stats: $stat" ;; esac
bash "$RUN" "$HERE/hello.sd" >/dev/null
stat=$(bash "$RUN" cache stat)
case "$stat" in *hits=1*) ok ;; *) bad "cache hit stats: $stat" ;; esac
SEED_SCRIPT_TTL=0 SEED_SCRIPT_MAX_BYTES=1 bash "$RUN" "$HERE/args.sd" >/dev/null
n=$(bash "$RUN" cache stat | sed -n 's/^scripts=\([0-9]*\).*/\1/p')
eq "cache size cap keeps active" "${n:-x}" "1"
mkdir -p "$TMP/real"
if ln -s "$TMP/real" "$TMP/link" 2>/dev/null; then
  if SEED_BIN="$TMP/link" bash "$RUN" "$HERE/hello.sd" >/dev/null 2>&1; then
    bad "cache symlink was accepted"
  else
    ok
  fi
fi

printf 'scripting: %d checks, %d failures\n' "$CHECKS" "$FAILS"
[ "$FAILS" -eq 0 ]
