#!/usr/bin/env bash
# Adapta o build do Seed ao layout do repositório:
#   - compilador: <repo>/.build/seedc (make toolchain), override SEEDC
#   - bibliotecas: <repo>/../seed-libs (checkout irmão), override SEED_LIBS
# Os imports fs/text/cli são resolvidos por links simbólicos temporários,
# sem criar arquivos dentro do checkout.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../../.." && pwd)
seedc=${SEEDC:-$root/.build/seedc}
libs=${SEED_LIBS:-$root/../seed-libs}
out=$here/logstats
src=$here/logstats.sd

if [ "${BUILD_CLEAN:-0}" = "1" ]; then
  rm -f "$out"
fi

if [ -x "$out" ] && [ "$out" -nt "$src" ] && [ "${BUILD_CLEAN:-0}" != "1" ]; then
  exit 0
fi

if [ ! -x "$seedc" ]; then
  echo "error: seedc not found or not executable: $seedc" >&2
  echo "       run 'make toolchain' at the repository root, or set SEEDC." >&2
  exit 1
fi
if [ ! -d "$libs/fs" ] || [ ! -d "$libs/text" ] || [ ! -d "$libs/cli" ]; then
  echo "error: seed-libs not found at $libs (keep the sibling checkout)" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$src" "$tmp/logstats.sd"
ln -s "$libs/fs" "$tmp/fs"
ln -s "$libs/text" "$tmp/text"
ln -s "$libs/cli" "$tmp/cli"

"$seedc" "$tmp/logstats.sd" "$out"
chmod +x "$out"
