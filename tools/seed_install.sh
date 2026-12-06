#!/usr/bin/env bash
# Install the Seed toolchain: the native compiler plus a `seed` wrapper.
#
#   bash tools/seed_install.sh DIR [--cache DIR]
#
# Layout under DIR:
#   DIR/lib/seed/          compiler and helpers for project commands
#   DIR/bin/seed           unified command wrapper plus legacy FILE.sd mode
#
# `make install-check` runs this into a temporary DIR and compiles+runs hello
# with the installed tool, which is the N7a "reproducible installation and first
# use" evidence.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${1:-}"
[ -n "$DEST" ] || { echo "usage: seed_install.sh DIR [--cache DIR]" >&2; exit 2; }
shift || true
CACHE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --cache) [ $# -ge 2 ] || { echo "seed_install: --cache needs a directory" >&2; exit 2; }
             CACHE="$2"; shift 2 ;;
    *) echo "seed_install: unknown argument $1" >&2; exit 2 ;;
  esac
done
# A fixed /tmp cache is shared by every user and breaks when another account
# created it. Keep the default in the invoking user's profile.
[ -n "$CACHE" ] || CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/seed"

mkdir -p "$DEST/bin" "$DEST/lib/seed" || exit 1

# Build the compiler through the normal cached path: seed0 interprets
# seedbuild.sd, which compiles compiler/seedc.sd into the compiler itself.
if [ ! -x "$ROOT/bootstrap/seed0" ]; then
  make -C "$ROOT/bootstrap" seed0 || { echo "seed_install: seed0 build failed" >&2; exit 1; }
fi
TARGET_ARG=""
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64) TARGET_ARG="--target macos-arm64" ;;
esac
if ! "$ROOT/bootstrap/seed0" "$ROOT/tools/seed/seedbuild.sd" -- build \
     "$ROOT/compiler/seedc.sd" --out "$DEST/lib/seed/seedc" --cache "$CACHE" $TARGET_ARG; then
  echo "seed_install: the compiler build failed" >&2
  exit 1
fi
chmod 755 "$DEST/lib/seed/seedc"
if [ "$(uname -s)" = "Darwin" ] && command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$DEST/lib/seed/seedc" >/dev/null 2>&1 || true
fi
install -m 755 "$ROOT/tools/seed_project.sh" "$DEST/lib/seed/seed_project.sh"
install -m 755 "$ROOT/tools/seed_run.sh" "$DEST/lib/seed/seed_run.sh"
install -m 755 "$ROOT/tools/seed_test.sh" "$DEST/lib/seed/seed_test.sh"
install -m 644 "$ROOT/tools/seed_doc.sd" "$DEST/lib/seed/seed_doc.sd"
install -m 644 "$ROOT/tools/seed_doc_markdown.sd" "$DEST/lib/seed/seed_doc_markdown.sd"
install -m 755 "$ROOT/tools/seeddeps.sh" "$DEST/lib/seed/seeddeps.sh"
install -m 755 "$ROOT/bootstrap/seed0" "$DEST/lib/seed/seed0"
install -m 644 "$ROOT/tools/seed/seed_units.sd" "$DEST/lib/seed/seed_units.sd"

cat > "$DEST/bin/seed" <<'WRAPPER'
#!/usr/bin/env bash
set -u
self=$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")
libdir=$(dirname "$self")/../lib/seed
compiler="$libdir/seedc"
helper="$libdir/seed_project.sh"
if [ ! -x "$compiler" ]; then echo "seed: compiler not found at $compiler" >&2; exit 1; fi
if [ ! -x "$helper" ]; then echo "seed: project tools not found at $helper" >&2; exit 1; fi
export SEEDC_BIN="$compiler" SEEDDEPS="$libdir/seeddeps.sh" SEED_UNITS_SD="$libdir/seed_units.sd" SEED0_BIN="$libdir/seed0"
if [ $# -eq 0 ]; then echo "usage: seed <command> ... | seed FILE.sd [-- args...] [-o OUT]" >&2; exit 2; fi
case "$1" in
  --version|-V) echo "seed VERSION_PLACEHOLDER"; exit 0 ;;
  --help|-h|help) exec bash "$helper" --help ;;
  new|init|check|build|run|test|doc|pkg|cache) exec bash "$helper" "$@" ;;
esac
# Single-file mode: `seed FILE.sd [args...]` runs through the script cache;
# `seed FILE.sd -o OUT` keeps the compile-only behavior.
src=""; out=""; script_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    -o) [ $# -ge 2 ] || { echo "seed: -o needs a path" >&2; exit 2; }; out="$2"; shift 2 ;;
    -o*) out="${1#-o}"; shift ;;
    -h|--help) echo "usage: seed FILE.sd [-- args...] [-o OUT]" >&2; exit 0 ;;
    -*) if [ -z "$src" ]; then echo "seed: unknown option $1" >&2; exit 2; fi
        script_args+=("$1"); shift ;;
    *) if [ -z "$src" ]; then src="$1"; else script_args+=("$1"); fi; shift ;;
  esac
done
[ -n "$src" ] || { echo "usage: seed FILE.sd [-- args...] [-o OUT]" >&2; exit 2; }
if [ -z "$out" ]; then
  exec bash "$libdir/seed_run.sh" "$src" ${script_args[@]+"${script_args[@]}"}
fi
"$compiler" "$src" "$out" || exit $?
chmod +x "$out" 2>/dev/null || true
WRAPPER
# the release tag the manual and the quickstart quote (A6)
VERSION="$(cat "$ROOT/VERSION" 2>/dev/null || echo "unknown")"
sed -i "s/VERSION_PLACEHOLDER/$VERSION/" "$DEST/bin/seed" 2>/dev/null \
  || perl -pi -e "s/\QVERSION_PLACEHOLDER\E/$VERSION/" "$DEST/bin/seed"
chmod 755 "$DEST/bin/seed"
echo "seed_install: installed into $DEST (bin/seed, lib/seed/seedc)"
