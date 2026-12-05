#!/usr/bin/env bash
# Diagnostic repros for the friction points found by the development-time bench.
# This is not a gate: the observed behavior is expected to change when a gap is
# fixed. Exit status is 0 unless the compiler is missing.
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
seedc=${SEEDC:-$root/.build/seedc}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if [ ! -x "$seedc" ]; then
  echo "error: seedc not found: $seedc (run 'make toolchain')" >&2
  exit 2
fi

probe() {
  name=$1; shift
  bin=$tmp/$name
  if "$seedc" "$here/$name.sd" "$bin" 2>"$tmp/$name.compile.err"; then
    chmod +x "$bin"
    "$bin" "$@" >"$tmp/$name.out" 2>"$tmp/$name.run.err"
    rc=$?
    echo "PROBE $name: compiled; exit=$rc"
    echo "  stdout: $(tr '\n' '|' < "$tmp/$name.out")"
    echo "  stderr: $(tr '\n' '|' < "$tmp/$name.run.err")"
  else
    echo "PROBE $name: compile error"
    sed 's/^/  /' "$tmp/$name.compile.err"
    echo
  fi
}

echo "seedc=$seedc"
probe args_more_than_four a b c d e f
probe map_many_keys
probe stderr_die
probe stderr_exit
probe struct_list_set
probe int_from_non_string
