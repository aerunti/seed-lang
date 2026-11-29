# std — target modules shipped with the language

This directory is the home of the names the compiler implements for **one
target or one instruction set**, but which are **not part of the Seed
language**. They are listed in [`../spec/target-abi.txt`](../spec/target-abi.txt)
and counted separately from the language surface.

The split exists because the language budget was being consumed by a libc
(`net_*`, `read_dir`, `clock_*`) and by crypto fast paths (`aesni_*`,
`clmul*`, `ghash_*`, `xor_*`). The language is the part a beginner must learn;
a target module is the part a program opts into.

## Modules

| Module | Contents | Status |
|---|---|---|
| `std.isa` | AES-NI, PCLMULQDQ, carryless multiply, signed shift, unaligned 64-bit loads/stores | provisional: global builtins |
| `std.mem` | bulk copy/fill/XOR/compare and big-endian load/store, lowered to SSE2/AVX2 | planned: currently part of `std.isa` names |
| `std.os` | sockets, UDP, DNS primitives, directory listing, monotonic clock, `openat2` | provisional: global builtins |
| `std.bare` | ATA sector read/write for the bare-metal target | provisional: global builtins |

## Rules

1. A name in this directory never enters `spec/surface.txt` or the §10 concept
   budget. It is counted in `spec/target-abi.txt` instead.
2. Every target name must have a portable fallback in the library that uses it,
   unless the library refuses that target by name.
3. A target name with no library and no test is dead surface. `make
   surface-audit` reports it; `--strict` fails on it.
4. A target module is not a place for opinionated APIs. `http`, `json`,
   `crypto` and the rest stay in `seed-libs/`.
5. `unsafe` stays the only way to reach raw memory, FFI and `syscall`. A target
   module may wrap them in a safe API, but it must document the contract and
   the fallback.

## Provisional shape

The compiler still accepts the names globally. The end state is:

```seed
import "std/isa";        // resolves seed-lang/std/isa.sd
unsafe { isa.aes_encrypt_blocks(ref states, ref keys); }
```

When the import-path resolver lands, the global names are removed from the
checker in the same slice that moves the last consumer. Until then, this file
and `spec/target-abi.txt` are the reviewed contract that keeps the language
small.

## SIMD position

There is no source-level `v128`/`simd[N]T` type in the plan. SIMD is a
**lowering** decision for `std.mem` operations and, later, for simple loops.
AES rounds and carryless multiplication are not SIMD: they need their own
instructions (`std.isa`). Systems that lack them use the portable Seed fallback
or the optional OpenSSL FFI backend in `seed-libs/crypto`.
