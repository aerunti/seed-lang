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
| `std.isa` | AES-NI, PCLMULQDQ, carryless multiply, signed shift, unaligned 64-bit loads/stores | implemented: `import "std.isa";` |
| `std.mem` | bulk copy/fill/XOR/compare and big-endian load/store, lowered to SSE2/AVX2 | planned: currently part of `std.isa` names |
| `std.os` | sockets, UDP, DNS primitives, directory listing, clocks, sleep | implemented: `import "std.os";` |
| `std.bare` | ATA sector read/write for the bare-metal target | implemented: `import "std.bare";` |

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

## Import shape (implemented)

`import "std.os";` (likewise `std.isa`, `std.bare`) is a virtual module
resolved by the compiler — there is no `std/os.sd` file. The import enables
that module's names for the whole program; calling one without the import
is a check error that names the module to add. Names stay unqualified in
this slice (`net_listen(...)`, not `os.net_listen(...)`); namespaced calls
remain a possible future tightening, as does per-file scoping of the
enable (today any file's import enables the module program-wide, so
library files carry their own import to stay honest standalone).

## SIMD position

There is no source-level `v128`/`simd[N]T` type in the plan. SIMD is a
**lowering** decision for `std.mem` operations and, later, for simple loops.
AES rounds and carryless multiplication are not SIMD: they need their own
instructions (`std.isa`). Systems that lack them use the portable Seed fallback
or the optional OpenSSL FFI backend in `seed-libs/crypto`.
