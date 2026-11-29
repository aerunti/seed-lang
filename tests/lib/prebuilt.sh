#!/bin/sh
# Reuse the compiler built once by the gate harness.
#
# A test that sources this file and calls prebuilt_seedc() gets the prebuilt
# compiler at $TMP/seedc. It returns 1 when COLD_CHAIN_ONLY is set or when no
# usable SEEDC is provided, so the caller runs its original cold-chain build.
# The full gate keeps the cold chain in the dedicated cold-chain target; the
# behavior gates reuse this binary instead of rebuilding seedc in every test.

prebuilt_seedc() {
    if [ "${COLD_CHAIN_ONLY:-0}" = "1" ]; then
        return 1
    fi
    if [ -z "${SEEDC:-}" ] || [ ! -x "${SEEDC}" ]; then
        return 1
    fi
    cp "${SEEDC}" "$TMP/seedc" || return 1
    chmod +x "$TMP/seedc" || return 1
    return 0
}
