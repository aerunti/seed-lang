#!/usr/bin/env bash
# macos_x86_64_intel_evidence.sh - record the host and run the full x86-64 gate.
#
# Run this on the physical Intel Mac (or any Mac where the x86-64 binaries run
# natively). It prints the architecture, the OS version and the CPU string
# first, so the log proves the run was native rather than Rosetta 2, then runs
# `make macos-x86-64-gates` (smoke, 293-case corpus, self-host fixed point).
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ]; then
  echo "macos-x86-64-intel: requires macOS" >&2
  exit 1
fi

ARCH="$(uname -m)"
echo "host-arch: $ARCH"
echo "host-os: $(sw_vers -productVersion 2>/dev/null)"
echo "host-cpu: $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
if [ "$ARCH" = "arm64" ]; then
  echo "NOTE: arm64 host; x86-64 binaries will run through Rosetta 2, not natively."
fi
echo "seed-commit: $(git rev-parse HEAD 2>/dev/null)"
echo

make macos-x86-64-gates
