#!/bin/sh
# Seed installer: downloads the latest release for this platform, verifies its
# SHA-256 against SHA256SUMS and unpacks it under $SEED_HOME (~/.seed).
#
#   sh install.sh                 install or upgrade in place
#   SEED_VERSION=0.1.4-alpha sh install.sh   a specific release
#   SEED_HOME=/opt/seed sh install.sh        another prefix
#
# The artifacts are unsigned (alpha), so the checksum proves integrity, not
# authorship: it comes from the same origin as the archive.
set -eu

origin="${SEED_ORIGIN:-https://seed-lang.com}"
home_dir="${SEED_HOME:-$HOME/.seed}"
channel="${SEED_VERSION:-latest}"
base="$origin/downloads/$channel"

die() { echo "seed: $*" >&2; exit 1; }

os=$(uname -s 2>/dev/null || echo unknown)
arch=$(uname -m 2>/dev/null || echo unknown)
target=""
case "$os:$arch" in
  Linux:x86_64) target="linux-x86_64" ;;
  Darwin:arm64) target="macos-arm64" ;;
  *)
    die "no release for $os $arch; the targets are Linux x86-64, Windows x86-64
(use install.ps1 there) and macOS arm64 when published. Build from source:
https://github.com/aerunti/seed-lang/blob/main/BUILDING.md"
    ;;
esac

command -v curl >/dev/null 2>&1 || die "curl is required"
command -v tar >/dev/null 2>&1 || die "tar is required"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "seed: reading $base/release.json"
curl -fsSL -o "$tmp/release.json" "$base/release.json" \
  || die "cannot download release.json from $base"
version=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$tmp/release.json" | head -n 1)
[ -n "$version" ] || die "release.json has no version"
archive="seed-$version-$target.tar.gz"

echo "seed: downloading $archive"
curl -fsSL -o "$tmp/$archive" "$base/$archive" \
  || die "no $target artifact in $version; see $origin/releases/"
curl -fsSL -o "$tmp/SHA256SUMS" "$base/SHA256SUMS" \
  || die "cannot download SHA256SUMS"

grep " $archive\$" "$tmp/SHA256SUMS" > "$tmp/want" \
  || die "$archive is not in SHA256SUMS"
if command -v sha256sum >/dev/null 2>&1; then
  ( cd "$tmp" && sha256sum -c want >/dev/null ) || die "checksum mismatch"
else
  ( cd "$tmp" && shasum -a 256 -c want >/dev/null ) || die "checksum mismatch"
fi

mkdir -p "$home_dir"
tar -xzf "$tmp/$archive" -C "$home_dir"

if [ -x "$home_dir/bin/seed" ]; then
  "$home_dir/bin/seed" --version || true
fi
echo "seed: $version installed in $home_dir"
case ":$PATH:" in
  *":$home_dir/bin:"*) ;;
  *)
    echo "seed: add it to your shell profile:"
    echo "  export PATH=\"$home_dir/bin:\$PATH\""
    ;;
esac
