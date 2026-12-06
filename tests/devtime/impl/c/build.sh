#!/usr/bin/env bash
# Build logstats. With BUILD_CLEAN=1 the artifacts are removed first.
set -euo pipefail
cd "$(dirname "$0")"

CC="${CC:-gcc}"

if [ "${BUILD_CLEAN:-0}" = "1" ]; then
    rm -f logstats ./*.o
fi

$CC -O2 -std=c11 -Wall -Wextra -o logstats ./*.c
