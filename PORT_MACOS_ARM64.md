# macOS arm64 port

**Branch:** `main` (M1 + M2 core + M3 file/task/network slice)

**Target machine:** Mac mini, macOS 26.6.2, Apple silicon arm64, Xcode CLT 21
(Apple clang 21.0.0).  
**Source:** `seed-lang` 0.1.5-alpha, sibling `seed-libs`.

> **Status (2026-12-11): historical port log.** The current support matrix is
> `docs/PLATFORMS.md`. Gate scripts named below with `.sh` have been replaced by
> Seed gates under `tests/gates/`, and corpus counts here predate the current
> 370-case shared list.

## Reproducible native self-host (2026-12-03)

The compiler now bootstraps itself on macOS arm64 to a byte-identical fixed
point. The comparisons are on raw unsigned images: `codesign --sign -` appends
an ad-hoc signature whose identifier includes the output filename and a UUID,
so it is excluded from byte comparisons.

```text
gen2 = seed0(seedc.sd)      hello + clock + 8 libs: ok
gen3 = gen2(seedc.sd)       hello + 8 libs: ok
gen4 = gen3(seedc.sd)       byte-identical to gen3   (FIXED_AT_G3)
gen5 = gen4(seedc.sd)       byte-identical to gen4   (FIXED_AT_G4)

seed0(seedc.sd) twice       identical
gen2(seedc.sd) twice        identical
gen2 hello twice            identical, both ELF and Mach-O
```

The `varint checksum random format hash pool flat_tree datetime` suite passes
8/8 under gen2, gen3 and gen4. The same eight packages pass unmodified under
the 0.1.5 release compiler on Windows x86-64 and Linux x86-64, and under a
compiler built from the updated source on Linux.

The last bug was in `macos_arm64.sd`: `ma_mov_imm_reg` treated any immediate
whose numeric value fell inside the x86 image's address range as an address.
Compiling the compiler itself produces a multi-megabyte image, so the literals
7340032 (0x700000) and 8388608 (0x800000) were emitted as `adrp+add` computing
`image_base + literal`; compiling hello produces a small image, so small user
programs never collided. `patch_code` now records the kind-3 mova sites in
`g_mova_sites`, `ma_translate_one` notes the current movabs immediate's site,
and `ma_mov_imm_reg` relocates only those recorded mova immediates. Every other
literal and ALU immediate stays a number.

## Current status (M1 + M2 core + M3 slice)

M1 is complete: the compiler-owned writer emits a dynamic arm64 Mach-O that
prints a string literal and exits. The M2 core is now native: int literals,
`let`, assignment, arithmetic, comparisons, `if/else`, `while`, `for`,
functions (including recursion and multiple arguments), `print(int)`, structs,
fixed arrays with bounds panics, string locals, string concatenation,
`bytes`/`str`, enums, `Result`/`Option`, lists, maps and the portable
`open`/`write`/`close`/`read_file`/`write_file` file slice.

`make macos-arm64-gates` is the native gate. It runs the M1 smoke test, a
42-case corpus, a filesystem gate and a loopback socket gate through the
compiler, ad-hoc signing and native execution:

```text
$ make macos-arm64-gates
macos-arm64-smoke: ok (hello, two prints, 03_structs, 08_arrays, strings,
                     bounds panic, 02_fib, arithmetic, load commands, checker)
macos-arm64-corpus: 42 passed, 0 failed
macos-arm64-fs: ok (write_file, read_file, read_dir sizes and kinds)
macos-arm64-net: ok (listen, connect, accept, write, read, close)
macos-arm64-ffi: ok (dyld bind; 0/1/2/6-arg libSystem calls, user dylib)
macos-arm64-libs: 24 passed, 0 failed
macos-arm64-gates: ok
```

The corpus includes `01_hello`, `02_fib`, `03_structs`, `08_arrays`,
`05_file_io`, `09_strings`, `14_control`, `16_const`, `19_widths`,
`20_lines`, `21_fizzbuzz`, `23_swap`, `24_parallel_for`, `25_spawn`,
`26_spawn_buffer`, `27_join_implicit`, `28_par_matrix`, `30_containers`,
`33_ptr`, `35_task_lexical_scope`, `36_assignment_order_array`,
`36_storage_widths`, `44_container_params`, `47_enum_copy`, `54_average`,
`68_for_list`, `69_for_list_field`, `71_match_ref`, `72_for_map`,
`73_string_order`, `74_long_chain`, `76_f64_abi`, `77_f64_format`,
`78_view`, `79_parallel_reduce`, `80_stored_result`,
`81_string_slice_copies`, `85_shared_file_handles`, `rune_arith`,
`result_file_bind` and `try_open_bind`.

M3 is a working vertical slice: the BSD syscall translation covers
write/read/open/close, `fstat64` and `fstatat64` with the Darwin stat layout,
`getdirentries64` converted to the Linux `dirent64` layout for `read_dir`,
mmap/munmap, poll, select-based `nanosleep`, the TCP socket calls
(`socket`/`connect`/`bind`/`listen`/`accept`/`setsockopt`/`getsockopt`/`fcntl`)
with `sockaddr_in` translation, and `clone`/`futex` through a cooperative
serial scheduler (parked tasks suspend to a slot, `futex_wake` marks them
runnable, and `join`/scope flush runs them; a timed wait with nothing runnable
sleeps in `select`). `eventfd2` is emulated with a non-blocking pipe whose write
end is selected for eventfd writes. FFI is live: `extern` calls emit `LC_DYLD_INFO_ONLY` bind opcodes plus
`LC_SYMTAB`/`LC_DYSYMTAB`, bind each `__DATA` GOT slot to libSystem (or an extra
`LC_LOAD_DYLIB`), and shuffle the x86 argument registers to AAPCS `x0..x5`.
The raw clock syscall is routed through the bound `_clock_gettime`, and
`__atomic_*_4` becomes inline LSE atomics on arm64. Tasks, `read_dir`, f64,
containers, crypto's portable AES/GCM path, `json`, `i18n`, `log`, `sync`, `channel`, `task` and the
25-package seed-libs set run natively. `libssl.so.3`/`libcrypto.so.3` map to
Homebrew OpenSSL 3, so the TLS adapter has a macOS binding, and the whole
`gates-fast` case list is evidenced natively (370/370).

M4 is the native gates above plus `tests/macos_arm64_smoke.sh`,
`tests/macos_arm64_corpus.sh`, `tests/macos_arm64_fs.sh`,
`tests/macos_arm64_net.sh`, `tests/macos_arm64_ffi.sh` and
`tests/macos_arm64_libs.sh`. These reuse the shared runners with a target
switch instead of duplicating case lists: the corpus slice calls
`tests/gates/seed_native.sd` with `SEED_TEST_SUBSET` and the libs gate calls the
`seed-libs/tests/lib/units.sh` driver; the Mach-O structural checks (load
commands, dyld binds, codesign) are the arm64-specific parts.
The gates-fast corpus also runs natively: `make gates-fast-macos` drives the
same `tests/gates/seed_native.sd` case list and goldens through
`SEED_TEST_TARGET=macos-arm64` (each case is an arm64 Mach-O, signed ad hoc and
run, not an ELF), and `surface-exists` checks the declared builtins through
seed0. Result: 370 cases pass, 0 fail, 0 skips, including the defined
stack-overflow error (`seedc: stack overflow` on stderr, exit 1) for unbounded
recursion. `make gates-broad-macos` adds the behavior half of the broad
matrix natively (`tests/run_broad_macos.sh`): truncation (720 cut sources),
35 pairwise intersections, the nine diagnostic classes, the parked-decision
tripwires and surface coverage all compile, sign and run through the arm64
Mach-O backend, driven by `tests/lib/macos_seedc.sh` (the `seedc SOURCE OUTPUT`
CLI over `seed0 compiler/seedc.sd -- ... macos-arm64`). The remaining broad
targets inspect x86-64 ELF headers, `readelf`/`objdump` output, byte patterns,
`gdb` or a self-hosted compiler (`install-check`, `symbols`, `mutation`,
`limits`, `codegen-*`, `seed0-diff`, `seedc-*`, `compiler-control`, `seed-deps`,
`fuzz-native`, `beginner-kit`); they describe the Linux target and are not
ported.
`extern` libraries named with Linux SONAMEs are mapped to macOS
providers: `libssl.so.3`/`libcrypto.so.3` load Homebrew OpenSSL 3. The FFI
gate exercises `OpenSSL_version_num` and `TLS_client_method`, and
`tests/macos_arm64_tls.sh` completes a real TLS handshake through the
seed-libs `http_tls.sd` adapter against a private CA, so the binding is
covered end to end. The seed-libs gate runs the portable `text`, `cli`,
`json`, `i18n`, `scan`, `log`, `asn1`, `bignum`, `rsa`, `ecdsa`, `x509`,
`crypto`, `fs`, `guard`, `net`, `http`, `web`, `tls`, `sync`, `channel`,
`task`, `markdown`, `template`, `mem` and `io` unit tests natively. The
event-loop package has a macOS backend in `seed-libs/io/src/io_macos.sd` with
the same API: readiness comes from `poll(2)` (level-triggered like epoll) with
a registration table, and `signalfd` is `EVFILT_SIGNAL` over a kqueue with a
synthetic descriptor, so the shared `io_test.sd` passes unchanged. Tasks on
macOS are a cooperative futex scheduler inside `compiler/macos_arm64.sd`, not
kernel threads, so `sync`, `channel` and `task` keep their semantics but not
Linux's parallel speedup.
The writer still expects an external `codesign --force --sign -` for the
ad-hoc signature.

The host side also works on arm64:

- `make -C bootstrap seed0` builds the C11 stage-0 interpreter with clang in
  ~1 s.
- `seed0` runs `compiler/seedc.sd` on arm64 and the front end accepts
  `--check examples/01_hello.sd`.
- `seed0` can drive the compiler to emit an **x86-64 Linux ELF**.
- `tools/seedbuild.sh` uses portable `stat` helpers for macOS.
- On Darwin, `make toolchain` builds the stage-0 interpreter and the cross
  x86-64 `seedc`; it skips `seedc-self` because arm64 macOS cannot execute the
  generated ELF.

## Port decision (2026-11-29)

The release path is a **dynamic Mach-O writer owned by the compiler**, not an
external clang or `ld` dependency. The writer emits `LC_LOAD_DYLINKER`,
`LC_LOAD_DYLIB` for libSystem and, as the runtime grows,
`LC_SYMTAB`/`LC_DYSYMTAB` plus dyld bind metadata and an ad-hoc signature. This
keeps the promise that a Seed-only macOS desktop program builds without Xcode,
the same way Go's internal linker does.

M1 does not use clang as a bridge at all. It emits the dynamic load commands,
the `__TEXT`/`__LINKEDIT` layout and the arm64 code itself; libSystem is loaded
for platform validity, while the first slice uses XNU `write`/`exit` syscalls.
`osxcross` is not a supported path: it reintroduces the Apple SDK and still
needs a Mac for signing and notarization.

macOS signing/notarization and iOS builds do use a macOS host. That is a release
gate, not a compiler dependency for Seed-only macOS desktop programs. The full
target, CI and `seed-libs` plan is in [`docs/PLATFORMS.md`](docs/PLATFORMS.md).

## What is missing for native arm64 (historical M1/M2 list)

The list below is the original M1/M2 gap analysis and is kept for history; the
M3/M4 gates and the reproducible self-host above cover items 1-5 by the time of
the 2026-12-03 checkpoint.

1. **arm64 code generation.** The M2 slice covers `main`, int/string `print`,
   arithmetic, comparisons, `if/else`, `while`, `for i in a..b`, calls,
   recursion, struct locals/fields/copy, fixed arrays with
   `a[i]`/`len`/bounds panic, and string locals with
   `print`/`len`/`byte_at`. The full backend still needs string
   concatenation/`bytes`/`str`, ownership cleanup, `match`, tasks, atomics and
   the rest of the ABI.
2. **Mach-O writer/linker.** The writer emits `__PAGEZERO`, `__TEXT`/`__text`,
   `__LINKEDIT`, `LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB`, `LC_UUID`, `LC_MAIN` and
   `LC_BUILD_VERSION`. The full writer needs `__DATA`, symbols, dyld bindings
   for libSystem calls, and in-writer ad-hoc signing.
3. **macOS runtime and ABI.** File I/O, mmap/arena growth, process spawn/join,
   task threads, signals, DNS/network and FFI must use the macOS libSystem/POSIX
   ABI instead of Linux syscalls or Win32.
4. **Test and gate portability.** `make macos-arm64-smoke` covers hello,
   `03_structs`, `08_arrays`, string locals, the bounds panic, `02_fib`,
   arithmetic and load commands. The full native corpus still needs arm64
   Mach-O goldens and portable gate scripts; macOS has BSD `stat`, `otool`/`nm`,
   and no `flock` by default.
5. **`seed-libs` macOS port.** `seed-libs/io` is epoll/Linux-only; the HTTP,
   TLS, DNS and task packages need a macOS backend or a documented subset.

## M1 probe result

A standalone probe (`tests/macos/macho_arm64_probe.c`) writes a static
Mach-O arm64 hello with the XNU syscall ABI. On macOS 26.6 arm64 the file is
recognized and `codesign --verify` succeeds, but execution is killed with
SIGKILL. `clang -nostdlib` confirms the platform constraint: a dynamic
executable must link with `libSystem.dylib`.

The dynamic probe (`tests/macos/macho_arm64_dynamic_probe.c`) adds
`LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB` libSystem, `LC_UUID` and `MH_PIE`, and
executes successfully. The compiler writer uses the same layout. It reserves
16 bytes for the `LC_CODE_SIGNATURE` command that `codesign` appends, so the
new load command cannot overwrite the first instruction. The static probe is
kept as the negative result; the dynamic probe is the layout reference.

## Milestones

| Milestone | Scope | Exit |
|---|---|---|
| M0 host | bootstrap/seed0 on arm64; portable `seedbuild.sh`; cross-compiler builds | **done**: `seed0` checks and compiles the front end; toolchain builds on macOS |
| M1 hello | `target_macos_arm64` descriptor, Mach-O writer, arm64 encoder for `main`/`print`/`exit` | **done**: a signed ad-hoc Mach-O arm64 binary prints `hello, world`; `make macos-arm64-smoke` is the gate |
| M2 core | arithmetic, control flow, functions, structs, arrays, strings, ownership | **done**: `tests/macos_arm64_corpus.sh` runs a 42-case native corpus (int/control/calls/recursion, structs, fixed arrays + bounds panic, string locals/`bytes`/`str`, containers, enums, Result/Option, f64) |
| M3 runtime | files, arena growth, tasks/pthreads, FFI, network subset | **done**: `make macos-arm64-gates` covers files (`getdirentries64`/`fstatat64`), loopback sockets, FFI (libSystem + user dylib + OpenSSL 3, including a real `http_tls.sd` handshake) and a 25-package `seed-libs` gate including the poll/kqueue `io` backend; tasks use the cooperative futex scheduler |
| M4 gates | arm64 goldens, Mach-O header/instruction checks, portable gate scripts | **done**: `make gates-fast-macos` runs the shared case list natively (370/370) and `make macos-arm64-gates` runs smoke, corpus, fs, net, FFI, TLS and the 25-package libs gate; `make gates-broad-macos` covers the host-agnostic broad subset |
| M5 x86-64 | x86-64 Mach-O slice, `lipo` universal binary, Intel MacBook validation | **tasks/FFI/universal done**: `make macos-x86-64-smoke` runs hello, ints/control/calls, structs, arrays, buffers, strings, `write_file`/`read_file`, a TCP loopback pair, a libSystem `abs` extern and pthread-backed `spawn`/`join` (including FFI inside a task) from a non-PIE x86-64 Mach-O (native on Intel, Rosetta 2 on Apple Silicon); it signs in-writer, builds arm64+x86-64 universal hello/task/file/socket binaries (int and bytes tasks), runs the shared 370-case corpus plus args(), read_dir(), UDP and accept4 cases (`make macos-x86-64-corpus`: 370 cases, no skips), grows the arena past 64 MiB through Darwin `mmap`, and self-hosts to a byte-identical fixed point (`make macos-x86-64-selfhost`); raw `syscall()` routes through the same BSD trampoline (unknown services return `-ENOSYS`), and `net_accept_wait_signal` polls a listener, a control fd and any readable signal handle |

## Commands on the Mac mini

```sh
cd ~/seed/seed-lang
make -C bootstrap seed0
./bootstrap/seed0 compiler/seedc.sd -- --check examples/01_hello.sd
./bootstrap/seed0 compiler/seedc.sd -- examples/01_hello.sd /tmp/hello macos-arm64
chmod +x /tmp/hello
codesign --force --sign - /tmp/hello
/tmp/hello
./bootstrap/seed0 compiler/seedc.sd -- examples/02_fib.sd /tmp/fib macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/03_structs.sd /tmp/structs macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/08_arrays.sd /tmp/arrays macos-arm64
chmod +x /tmp/fib /tmp/structs /tmp/arrays
codesign --force --sign - /tmp/fib
codesign --force --sign - /tmp/structs
codesign --force --sign - /tmp/arrays
/tmp/fib
/tmp/structs
/tmp/arrays
make macos-arm64-smoke  # hello, structs, arrays, 02_fib, arithmetic, checker
make macos-x86-64-smoke # M5: core, file I/O, TCP, FFI, tasks (int/bytes), universal
make macos-x86-64-corpus # shared 370-case corpus through the x86-64 Mach-O
make macos-x86-64-selfhost # seed0 -> gen1 -> gen2 -> gen3 fixed point
make macos-x86-64-gates  # smoke + corpus + self-host
make macos-x86-64-intel  # same gate plus host arch/CPU/commit (run on Intel)
make toolchain          # native Mach-O seed0 + seedc + self-host on this host
```

### M5: the x86-64 sibling

The x86-64 target reuses the existing x86-64 walker rather than a second
backend. Three target-specific pieces make it run:

- **BSD syscalls**: Darwin numbers are the Linux service | `0x2000000`. A
  trampoline maps `read`/`write`/`open`/`close`/`fstat`/`poll`,
  `socket`/`bind`/`listen`/`accept`/`connect`/`sendto`/`setsockopt`/`fcntl`
  and `exit`/`exit_group`, and saves `rdi`/`rsi`/`rdx`/`r8`/`r9`/`r10` around
  the trap, because Darwin returns a second value in `rdx` (Linux preserves
  it). It translates what differs: `open` flag bits, `struct stat` (Darwin
  `st_size` moves from +96 to the Linux +48), `sockaddr_in`/`sockaddr_in6`
  (Darwin adds `sin_len` and numbers `AF_INET6` 30, while port/address stay at
  the same offsets), `AF_INET6` in `socket`, `SO_REUSEADDR`/`SO_*TIMEO` and
  `MSG_NOSIGNAL`. Unknown services return `-ENOSYS`. The `syscall()` builtin
  keeps the Linux number and argument registers and enters the same
  trampoline, so exactly this service set (plus `mmap`, `openat`,
  `getdents64`, `fstatat64`, the futex join and `clock_gettime`) is callable;
  everything else reports `-ENOSYS` instead of trapping blindly.
- **Static desk**: Darwin owns `gs`, so the desk is reached through a
  pthread-key helper (`desk_get`) that returns the per-thread desk or the
  static one; the stack floor lives in the dedicated `g_desk_ptr_off+8` word
  (not `desk+8`, which is the arena end) and the guard reads it there.
- **Low non-PIE image**: the walker emits 32-bit absolute data moves, so the
  Mach-O loads at `0x10000000`/`0x20000000` with `MH_PIE` clear; all pointers
  stay below 4 GiB. The in-writer signature uses 4 KiB pages.
- **FFI**: `extern fn` GOT slots are already filled by the x86-64 walker; the
  writer adds a classic `LC_DYLD_INFO_ONLY` non-lazy bind stream that binds
  each slot to libSystem (ordinal 1). Only libSystem-backed libraries are
  accepted (`libc.so.6`, `libpthread.so.0`, `libm.so.6`, `libdl.so.2`,
  `libSystem*`); anything else is refused at compile time. `_abs` is exercised
  by the gate, and `otool -dyld_info` shows the bind.
- **Darwin errno**: a failed Darwin syscall reports a positive errno in `rax`
  with the carry flag set, while the Linux-shaped runtime tests the sign. The
  trampoline folds every mapped syscall through one `jnc`/`neg rax` epilogue,
  so `try_open`, `try_read_file` and the Result paths see `-errno`.
- **Arena growth**: a request past the 64 MiB static heap uses the shared
  growth path. The trampoline maps Linux `mmap` (9) to Darwin 197 and rewrites
  `MAP_PRIVATE|MAP_ANONYMOUS` 34 -> `0x1002`; `emit_desk_load` preserves `rax`
  so the freshly mapped base is published as the new cursor exactly as the
  Linux `gs` load does. `fstat` is Darwin `fstat64` (339), whose `st_size` is
  the +96 field the trampoline moves to the Linux +48; the legacy 189 call
  fills a different struct and reported size 0, which sent every file through
  the grow-to-EOF path. The grow copy now uses the byte total (`r13`), not the
  fd number.
- **Clock**: Darwin has no `clock_gettime` syscall; the trampoline maps the
  Linux `clock_gettime` service to the libSystem function through its GOT slot
  and translates `CLOCK_MONOTONIC` 1 -> 6.
- **Stack floor**: the floor lives in the dedicated static word
  (`g_desk_ptr_off + 8`), not at `desk+8` — that word is the arena end, and
  writing a stack address there disabled the bounds check and let the bump
  allocator walk into `__LINKEDIT`. Task stacks sit above the static floor, so
  `spawn` bodies keep the guard and `stack_overflow` still panics with the
  Seed message.
- **Directories and argv**: `read_dir` runs on `getdirentries64` (344) and
  `fstatat64` (470). The trampoline relayouts each dirent in place (Darwin
  namlen at +18, type at +20, name at +21 -> Linux type at +18, name at +19,
  keeping the Darwin reclen so the walker still steps correctly) and converts
  `AT_FDCWD` -100 -> -2, `st_mode` +4 -> +24 and `st_size` +96 -> +48. `args()`
  reads the `argc`/`argv` that `LC_MAIN` passes in `rdi`/`rsi`; the entry saves
  them before the `pthread_key_create` call and the shared argv scan reads
  `argv[1]`/`argv[2]` from the saved pointer.
- **Contained reads**: `try_read_file_beneath` validates the relative path (no
  leading `/`, no `..`, no empty component) and then opens it one component at
  a time with `openat` (Linux 257 -> Darwin 463) and `O_NOFOLLOW`, so a symlink
  at any component fails with ELOOP instead of escaping the root. The open
  translation covers `O_NOFOLLOW` (0x20000 -> 0x100) and `O_CLOEXEC`
  (0x80000 -> 0x1000000); `fstat64` now copies `st_mode` +4 -> +24 as well as
  the size, so the regular-file check reads the right field.
- **parallel for**: the block runner reuses the task machinery. `emit_thread_start`
  allocates a 64-byte record (argument at +48, heap desk pointer at +56),
  publishes it on the per-desk task pool, and starts the normal task stub with
  `pthread_create` + `pthread_detach`; the stub loads the heap desk and calls
  the block runner with the caller's frame pointer, so the workers pull indices
  from the atomic cursor and write `a[i]` in the caller's frame. The join is
  the same scope-flush wait as `spawn`.
- **UDP and accept4**: `recvfrom` is syscall 29 with a NULL source; the only
  Seed `sendto` with a destination is `net_udp_exchange`, which connects first,
  and Darwin rejects a destination on a connected UDP socket, so the
  trampoline drops it. `net_accept_wait` uses `accept4` (288), mapped to
  `accept` (30) plus `fcntl(F_SETFD, FD_CLOEXEC)`. `net_accept_wait_signal`
  uses the same three-fd poll: the third argument is any readable handle (a
  Linux `signalfd`, or on Darwin a listener, pipe or kqueue fd the caller
  feeds), and a readable control fd or signal handle returns `Err(-1)`. The
  trampoline also translates the `F_SETFL` O_NONBLOCK bit (0x800 -> 0x4).
- **Tasks**: `spawn` uses libSystem `pthread_create` + `pthread_detach` through
  the same bind table. Because Darwin has no user `gs` base, the desk is
  per-thread through a `pthread_key_t`: the entry creates the key, the task
  stub calls `pthread_setspecific` with its own desk, and `desk_get`
  (a register-preserving helper emitted before the entry) calls
  `pthread_getspecific`, falling back to the static desk for the main thread.
  The desk itself is a `TASK_DESK_BYTES` heap block allocated by the spawn
  site and stored in the record; the pthread start routine uses `rbp` as its
  base and never frees it. That is what makes bytes-returning tasks work: the
  returned value's owner still points at a live desk after the pthread stack
  is gone (`26_spawn_buffer`).
  `join` waits on the record's finished word; the Linux futex opcode is mapped to
  a 1 ms Darwin `nanosleep` (wake is a no-op) and the word is re-checked, so the
  join polls instead of spinning.
- **Self-host**: `make macos-x86-64-selfhost` drives the fixed point in a clean
  tree: the C bootstrap emits `gen1`, `gen1` checks the compiler source and
  emits `gen2`, and `gen2` emits `gen3`. `gen2` and `gen3` are byte-identical,
  and the self-hosted compiler emits and runs `01_hello`. No clang, SDK or
  external linker is involved.

No file or network surface remains refused by the checker on this target.
`make macos-x86-64-smoke`
runs natively on an Intel Mac and through Rosetta 2 on Apple Silicon; on Apple
Silicon it also combines the arm64 translator slice and this x86-64 slice with
`lipo` and runs universal hello, int- and bytes-task, file and socket programs.
**Intel hardware remains the one open validation step**: run
`make macos-x86-64-intel` on the Intel MacBook. It prints `host-arch`,
`host-cpu`, `host-os` and the commit before running the same gate, so the log
proves the binaries ran natively rather than under Rosetta 2.

The sibling is at `~/seed/seed-libs` (`../seed-libs` from the language tree).

## Non-goals

- Running the x86-64 ELF under Rosetta or a Linux VM is not a language port.
- Claiming general native macOS support from the M1 string-literal slice.
- Changing the language semantics or the existing Linux/Windows contracts as
  part of the port.
