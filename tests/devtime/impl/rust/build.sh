#!/usr/bin/env bash
# Build logstats with the system rustc (no external crates, offline).
set -euo pipefail

cd "$(dirname "$0")"

if [ "${BUILD_CLEAN:-0}" = "1" ]; then
    rm -rf target logstats
fi

mkdir -p target
rustc --edition 2021 -O -C debuginfo=0 -o logstats src/main.rs
chmod +x logstats
# Keep the delivered scripts executable in a fresh checkout/copy.
chmod +x build.sh tests/run_tests.sh 2>/dev/null || true
