#!/usr/bin/env bash
# Script-mode acceptance: shebang, argv, stdin, env, stderr/exit, imports,
# the compiled-binary cache (hit/touch/edit/concurrency/TTL) and paths with
# spaces. POSIX only; tests/scripting/run.ps1 covers Windows.
set -u
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SEEDC_BIN="${SEEDC_BIN:-$ROOT/.build/seedc}"
TMP="${TMPDIR:-/tmp}/seed-scripting.$$"
FAILS=0
CHECKS=0

die() { printf 'scripting: %s\n' "$*" >&2; exit 1; }
ok() { CHECKS=$((CHECKS + 1)); }
bad() { CHECKS=$((CHECKS + 1)); FAILS=$((FAILS + 1)); printf 'FAIL: %s\n' "$*" >&2; }
eq() { if [ "$2" = "$3" ]; then ok; else bad "$1: expected [$3], got [$2]"; fi; }

[ -x "$SEEDC_BIN" ] || die "compiler not found: $SEEDC_BIN (set SEEDC_BIN)"

TARGET=""
[ "$(uname -s)" = "Darwin" ] && TARGET="macos-arm64"
build_app() { # build_app SRC OUT
  "$SEEDC_BIN" "$1" "$2" $TARGET || return 1
  chmod +x "$2"
  if [ "$(uname -s)" = "Darwin" ] && command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$2" >/dev/null 2>&1 || true
  fi
  return 0
}

mkdir -p "$TMP/cache" "$TMP/bin" || die "cannot create $TMP"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/seedc-log" <<EOS
#!/bin/bash
printf '%s\n' "\$*" >> "$TMP/compile.log"
exec "$SEEDC_BIN" "\$@"
EOS
chmod +x "$TMP/seedc-log"

APP="$TMP/seed_project"
build_app "$ROOT/tools/seed/seed_project.sd" "$APP" || die "cannot compile seed_project"

RUN="$TMP/seed_run"
build_app "$ROOT/tools/seed/seed_run.sd" "$RUN" || die "cannot compile seed_run"

TEST_BIN="$TMP/seed_test"
build_app "$ROOT/tools/seed/seed_test.sd" "$TEST_BIN" || die "cannot compile seed_test"

export SEEDC_BIN="$TMP/seedc-log"
export SEED_BIN="$TMP/cache"

cat > "$TMP/bin/seed" <<EOS
#!/bin/bash
export SEED_ROOT="$ROOT"
export SEED_RUNNER="$RUN"
export SEED_TEST_RUNNER="$TEST_BIN"
export SEED_DOC_TOOL="$ROOT/tools/seed_doc.sd"
exec "$APP" "\$@"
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
out=$("$RUN" "$HERE/hello.sd")
eq "hello via seed run" "$out" "hello-script"

# 3. argv: 0, spaces, 64 cap
reset_cache
eq "args 0" "$("$RUN" "$HERE/args.sd" | head -n 1)" "0"
got=()
while IFS= read -r line; do
  got+=("$line")
done < <("$RUN" "$HERE/args.sd" alpha "beta gamma" delta)
eq "args count" "${got[0]}" "3"
eq "args spaced" "${got[2]}" "beta gamma"
# The runtime keeps 64 argument slots; the dispatcher consumes the source path,
# so `seed run` forwards at most 63 (direct execution still sees 64).
eq "args cap through the dispatcher" "$("$RUN" "$HERE/args.sd" $(seq 1 70) | head -n 1)" "63"

# 4. stdin (LF and CRLF)
out=$(printf 'one\ntwo\n' | "$RUN" "$HERE/stdin.sd")
eq "stdin lf" "$out" "first=one
second=two
eof_len=0"
out=$(printf 'one\r\ntwo\r\n' | "$RUN" "$HERE/stdin.sd")
eq "stdin crlf" "$out" "first=one
second=two
eof_len=0"

# 5. env
out=$(HOME=/tmp/seed-home "$RUN" "$HERE/env.sd")
eq "env" "$out" "home=/tmp/seed-home
missing=[]"

# 6. stderr and exit code
err=$("$RUN" "$HERE/exit.sd" 2>&1 >/dev/null); rc=$?
eq "exit code" "$rc" "7"
eq "stderr" "$err" "diagnostic"

# 7. imports
eq "import" "$("$RUN" "$HERE/import.sd")" "hi script"

# 8. error keeps the real line number with a shebang on line 1
msg=$("$RUN" "$HERE/error.sd" 2>&1 >/dev/null || true)
case "$msg" in
  *"line 3"*) ok ;;
  *) bad "diagnostic line: $msg" ;;
esac

# 9. cache: compile once, reuse, touch keeps, edit invalidates
reset_cache
cp "$HERE/hello.sd" "$TMP/cachetest.sd"
"$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache first compile" "$(compiles)" "1"
"$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache hit" "$(compiles)" "1"
sleep 1.1
touch "$TMP/cachetest.sd"
"$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache touch" "$(compiles)" "1"
printf '\n// cache edit\n' >> "$TMP/cachetest.sd"
"$RUN" "$TMP/cachetest.sd" >/dev/null
eq "cache edit" "$(compiles)" "2"

# 10. concurrent first runs compile once
reset_cache
"$RUN" "$HERE/hello.sd" >/dev/null &
p1=$!
"$RUN" "$HERE/hello.sd" >/dev/null &
p2=$!
wait "$p1" "$p2"
eq "cache concurrency" "$(compiles)" "1"

# 11. path with a space
mkdir -p "$TMP/dir with space"
cp "$HERE/hello.sd" "$TMP/dir with space/hello.sd"
eq "space path" "$("$RUN" "$TMP/dir with space/hello.sd")" "hello-script"

# 11b. BOM + CRLF source in a Unicode directory
mkdir -p "$TMP/dir ç"
printf '\xef\xbb\xbf' > "$TMP/dir ç/bom.sd"
sed 's/$/\r/' "$HERE/hello.sd" >> "$TMP/dir ç/bom.sd"
eq "bom crlf path" "$("$RUN" "$TMP/dir ç/bom.sd")" "hello-script"

# 11c. cwd/chdir
eq "cwd chdir" "$("$RUN" "$HERE/cwd.sd")" "before_ok=true
chdir=0
chdir_back=0
at_before=true
chdir_bad_negative=true"

# 11d. mutable filesystem
eq "fs mkdir rename remove" "$("$RUN" "$HERE/fs.sd")" "mkdir=0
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
  eq "process run/capture" "$("$RUN" "$HERE/process.sd")" "out=hello-capture
capture_status=0
run=7
run_status=7
missing=127"
elif [ "$(uname -s)" = "Darwin" ]; then
  # posix_spawn reports ENOENT before a child exists, so the failure status is
  # -1 instead of the Linux child's 127.
  eq "process run/capture" "$("$RUN" "$HERE/process.sd")" "out=hello-capture
capture_status=0
run=7
run_status=7
missing=-1"
fi

if [ "$(uname -s)" = "Linux" ] || [ "$(uname -s)" = "Darwin" ]; then
  eq "process timeout" "$("$RUN" "$HERE/timeout.sd")" "rc=124
fast=true
status=124"
fi

# 11g. basic signals: the child shares the parent's process group, so a group
# SIGINT/SIGTERM reaches both. The parent dies with 128+signal and the child is
# gone.
if command -v perl >/dev/null 2>&1; then
  SIG_TARGET=""
  [ "$(uname -s)" = "Darwin" ] && SIG_TARGET="macos-arm64"
  SIG_BIN="$TMP/signals-bin"
  if "$SEEDC_BIN" "$HERE/signals.sd" "$SIG_BIN" $SIG_TARGET >/dev/null 2>&1; then
    chmod +x "$SIG_BIN" 2>/dev/null || true
    if [ "$(uname -s)" = "Darwin" ] && command -v codesign >/dev/null 2>&1; then
      codesign --force --sign - "$SIG_BIN" >/dev/null 2>&1 || true
    fi
    signal_case() {
      sig="$1" want="$2" tag="$3" pf="$TMP/signals-$tag.pid"
      rm -f "$pf"
      perl -e '$SIG{INT}="DEFAULT"; $SIG{TERM}="DEFAULT"; setpgrp(0,0) or die; exec @ARGV' \
        "$SIG_BIN" "$pf" >/dev/null 2>&1 &
      spid=$!
      tries=0
      while [ ! -s "$pf" ] && [ "$tries" -lt 50 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      if [ ! -s "$pf" ]; then
        bad "signal $sig: child did not start"
        kill -KILL -"$spid" 2>/dev/null || kill -KILL "$spid" 2>/dev/null || true
        wait "$spid" 2>/dev/null || true
        return
      fi
      cpid=$(cat "$pf")
      if ! kill -"$sig" -"$spid" 2>/dev/null; then
        bad "signal $sig: cannot signal process group $spid"
        kill -KILL -"$spid" 2>/dev/null || true
        wait "$spid" 2>/dev/null || true
        return
      fi
      wait "$spid" 2>/dev/null
      rc=$?
      eq "signal $sig parent status" "$rc" "$want"
      sleep 0.2
      if kill -0 "$cpid" 2>/dev/null; then
        bad "signal $sig: child $cpid survived"
        kill -KILL -"$spid" 2>/dev/null || true
      else
        ok
      fi
    }
    signal_case INT 130 int
    signal_case TERM 143 term
  else
    bad "signal probe did not compile"
  fi
fi
# 12. cache stat and TTL clean
n=$("$RUN" cache stat | sed -n 's/^scripts=\([0-9]*\).*/\1/p')
[ "${n:-0}" -ge 1 ] && ok || bad "cache stat: $n"
SEED_SCRIPT_TTL=1 bash -c "sleep 2; \"$RUN\" cache clean" >/dev/null 2>&1
n=$("$RUN" cache stat | sed -n 's/^scripts=\([0-9]*\).*/\1/p')
eq "cache ttl clean" "${n:-x}" "0"

# 12b. hardening: metrics, size cap/LRU and symlink refusal
reset_cache
"$RUN" "$HERE/hello.sd" >/dev/null
stat=$("$RUN" cache stat)
case "$stat" in *hits=0*misses=1*compiles=1*) ok ;; *) bad "cache stats: $stat" ;; esac
"$RUN" "$HERE/hello.sd" >/dev/null
stat=$("$RUN" cache stat)
case "$stat" in *hits=1*) ok ;; *) bad "cache hit stats: $stat" ;; esac
SEED_SCRIPT_TTL=0 SEED_SCRIPT_MAX_BYTES=1 "$RUN" "$HERE/args.sd" >/dev/null
n=$("$RUN" cache stat | sed -n 's/^scripts=\([0-9]*\).*/\1/p')
eq "cache size cap keeps active" "${n:-x}" "1"
mkdir -p "$TMP/real"
if ln -s "$TMP/real" "$TMP/link" 2>/dev/null; then
  if SEED_BIN="$TMP/link" "$RUN" "$HERE/hello.sd" >/dev/null 2>&1; then
    bad "cache symlink was accepted"
  else
    ok
  fi
fi

# 13. seed_compile CLI: the build itself is covered by `make ffi`; here the
# argument and error contract is checked without paying a cold compiler build.
SC="$TMP/seed_compile"
if build_app "$ROOT/tools/seed/seed_compile.sd" "$SC" >"$TMP/seed_compile.build" 2>&1; then
  chmod +x "$SC"
  "$SC" >/dev/null 2>&1; eq "seed_compile no args" "$?" "2"
  "$SC" -x >/dev/null 2>&1; eq "seed_compile dash source" "$?" "2"
  "$SC" "$TMP/no-such.sd" >/dev/null 2>&1; eq "seed_compile missing source" "$?" "1"
  "$SC" "$HERE/hello.sd" --timeout nope >/dev/null 2>&1; eq "seed_compile bad timeout" "$?" "1"
  cp "$HERE/hello.sd" "$TMP/same.sd"
  "$SC" "$TMP/same.sd" -o "$TMP/same.sd" >/dev/null 2>&1; eq "seed_compile source==out" "$?" "1"
else
  bad "seed_compile did not build: $(tail -1 "$TMP/seed_compile.build")"
fi

printf 'scripting: %d checks, %d failures\n' "$CHECKS" "$FAILS"
[ "$FAILS" -eq 0 ]
