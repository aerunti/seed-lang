# macOS arm64 port

**Branch:** `main` (M1/M2 core + M3 file I/O/Result/drop/fs slice; port in progress)

**Target machine:** Mac mini, macOS 26.6.2, Apple silicon arm64, Xcode CLT 21
(Apple clang 21.0.0).  
**Source:** `seed-lang` 0.1.2-alpha, sibling `seed-libs`.

## Current status (M1/M2 core + M3 file I/O/Result/drop/fs slice)

M1 is complete: the compiler-owned writer emits a dynamic arm64 Mach-O that
prints a string literal and exits. M2 now covers int literals, `let`,
assignment, `+ - * / %`, comparisons, `if/else`, `while`, `for i in a..b`,
function calls with up to eight arguments, recursion, `print(int)`, struct
locals/field access/copy, fixed arrays with `a[i]`/`len(a)`/bounds panic, and
strings: local literals, runtime concatenation on the bump heap, `print(s)`,
`len(s)`, `byte_at(s,i)`, `bytes(s)` into a mutable frame buffer, `b[i] = v`
and UTF-8-validating `str(b)`.

M3 has its first vertical slice:

- a materialized, writable `__DATA` segment (128 KiB static arena);
- `write_file(path, text)` and `read_file(path)` via XNU
  `open/read/write/close` syscalls;
- `buffer(n)` backed by the `__DATA` arena, `mem_live()` and block-scope
  release of buffer locals;
- string parameters and string returns, runtime `string + string`
  concatenation on the bump heap, and UTF-8 validation in `str(bytes)`
  (invalid input writes `seedc: invalid UTF-8` and exits 1);
- `Result`/`Option` and general enums as tag + payload words, `match` by
  variant with typed bindings, the `?` operator and
  `try_open`/`write`/`try_close` for `file`;
- `List[int]`, `Buf` and `Map[string,int]` with a runtime bump allocator,
  constructors, their core operations (`push`/`get`/`len`, `append_u8`/
  `append_bytes`/`len`, `set`/`get`/`len`), `mem_live` and `mem_peak`;
- heap growth: when the current bump region is full, the allocator calls XNU
  `mmap` (`MAP_PRIVATE|MAP_ANON`) for a new 64 KiB-or-larger region and keeps
  old allocations valid;
- task runtime: `spawn f(args)` creates a real thread with libSystem
  `pthread_create` (bound through the `__DATA` GOT at 0x300), and `join(t)`
  reaps it with `pthread_join` (GOT at 0x308); the child returns `int` or
  `bytes` through a shared task record, unjoined task locals are joined at
  block/function exit, failures surface as `seedc: task failed`, and
  `25_spawn.sd` passes natively;
- automatic close of block-scoped `file` locals, `file` fields in `resource`
  structs, and `file`, `List[int]`, `Buf` or `Map[string,int]` payloads held by
  `Result`/`Option`/enums, including on early return; a matching arm moves the
  payload out and invalidates the source tag; `try_close`/`close` mark the
  handle consumed so the generated drop cannot close it twice;
- the front end now accepts `Buf` and `Map[string,int]` as enum payloads;
- reachability-based function emission, so a consumer importing `fs.sd` emits
  only the functions it uses;
- twelve `seed-libs/fs` consumers:
  `fs/tests/macos_arm64_smoke.sd` calling `fs_read_text`,
  `fs/tests/macos_arm64_write_smoke.sd` calling `fs_write_text` then
  `fs_read_text`, `fs/tests/macos_arm64_ownership_smoke.sd` exercising
  generic `Option`/`match` plus 500 scope-owned resource handles,
  `fs/tests/macos_arm64_enum_drop_smoke.sd` storing 500
  `Result[file,string]` values, `fs/tests/macos_arm64_list_drop_smoke.sd`
  moving/returning `Result[List[int],string]` 500 times,
  `fs/tests/macos_arm64_bufmap_drop_smoke.sd` matching
  `Result[Buf,string]` and `Result[Map[string,int],string]`,
  `fs/tests/macos_arm64_string_smoke.sd` concatenating runtime strings,
  round-tripping through `bytes`/`str`, and rejecting invalid UTF-8, and
  `fs/tests/macos_arm64_growth_smoke.sd` allocating a 60,000-byte Buf to force
  `mmap` growth and check `mem_live`/`mem_peak`, and
  `fs/tests/macos_arm64_task_smoke.sd` spawning two `int` tasks, joining both,
  reading through `fs`, and leaving a third task to the implicit scope join,
  and `fs/tests/macos_arm64_task_bytes_smoke.sd` joining two concurrent
  `bytes` task results from the shared address space, and
  `fs/tests/macos_arm64_atomic_smoke.sd` incrementing one int global from two
  pthreads with `atomic_add` and reading it with `atomic_load`, and
  `fs/tests/macos_arm64_globals_smoke.sd` initializing and mutating a global
  string, `List[int]`, `Buf` and `Map[string,int]` and reading them back;
- three `seed-libs/net` consumers: `net/tests/macos_arm64_loopback_smoke.sd`,
  where a spawned client connects to a 127.0.0.1 listener and exchanges
  `ping`/`pong`, `net/tests/macos_arm64_ipv6_loopback_smoke.sd`, where
  `net_listen6("::1", port)`/`net_connect6("::1", port)` go through
  `inet_pton` and `sockaddr_in6` and exchange `ping6`/`pong6`, and
  `net/tests/macos_arm64_dns_loopback_smoke.sd`, where both sides call
  `net_resolve("localhost")` (libSystem `getaddrinfo`) and listen/connect with
  the returned address bytes;
- the first `seed-libs/sync` consumer:
  `sync/tests/macos_arm64_mutex_cond_smoke.sd`, where one pthread waits on a
  condition variable and main wakes it with `sync_cond_signal` while a second
  pthread performs 1000 mutex-protected increments and main wakes it with
  `sync_cond_broadcast`;
- the first `seed-libs/channel` consumer:
  `channel/tests/macos_arm64_channel_smoke.sd`, a capacity-4 int channel where
  one pthread produces 1000 values and another consumes them, and a drained
  closed receive answers -1.

The core examples now run natively:

```text
$ ./bootstrap/seed0 compiler/seedc.sd -- examples/02_fib.sd /tmp/fib macos-arm64
$ chmod +x /tmp/fib && /tmp/fib
88
75025

$ ./bootstrap/seed0 compiler/seedc.sd -- examples/03_structs.sd /tmp/structs macos-arm64
$ chmod +x /tmp/structs && /tmp/structs
7
10
4
20

$ ./bootstrap/seed0 compiler/seedc.sd -- examples/08_arrays.sd /tmp/arrays macos-arm64
$ chmod +x /tmp/arrays && /tmp/arrays
15
20
3

$ ./bootstrap/seed0 compiler/seedc.sd -- examples/09_strings.sd /tmp/strings macos-arm64
$ chmod +x /tmp/strings && /tmp/strings
5
104
hello world
Hello world

$ ./bootstrap/seed0 compiler/seedc.sd -- examples/04_memory_scope.sd /tmp/mem macos-arm64
$ chmod +x /tmp/mem && /tmp/mem
0
8
65
0

$ ./bootstrap/seed0 compiler/seedc.sd -- examples/50_result_list.sd /tmp/rl macos-arm64
$ chmod +x /tmp/rl && /tmp/rl
3
4
0
none
0
```

An out-of-range array index writes `seedc: array index out of bounds` to
stderr and exits 1.

The `fs_write_text` consumer prints the written length, the read-back text and
leaves exactly `hello fs\n` in the file:

```text
9
hello fs

```

The ownership consumer prints the generic `Option` result, performs 500
scope-owned open/write cycles, and then drops a `resource` wrapper without an
explicit close. `500` proves every iteration's descriptor was closed: without
the generated drop the process exhausts its descriptor limit and the write sum
falls below the iteration count.

```text
7
500
x
drop ok

```

The enum-drop consumer stores 500 `Result[file,string]` values and never
matches them. It then moves one through `match`, consumes it with `try_close`,
and finally opens and writes through `fs`. The last `2` proves the stored
payloads released their descriptors; otherwise the descriptor table is
exhausted and the final write fails.

```text
1
0
2
```

The List-drop consumer reads through `fs`, matches a
`Result[List[int],string]`, then calls a function returning the same enum 500
times. `mem_live()` is `0` after the match and after the loop, and the final
`seed` is the file read back through `fs`.

```text
5
1
7
0
124750
0
seed

```

The Buf/Map consumer matches `Result[Buf,string]` and
`Result[Map[string,int],string]`, prints the container lengths and a Map value,
and checks `mem_live()` after each arm.

```text
5
2
0
2
2
0
seed

```

The string consumer concatenates three runtime string variables, converts the
result with `bytes`, validates and prints it with `str`, then feeds invalid
UTF-8 to `str`. The final program exits 1 with the exact diagnostic.

```text
stdout:
prefix | seed

prefix | seed

stderr:
seedc: invalid UTF-8
exit: 1
```

The growth consumer reads a 60,000-byte file into a Buf. That is larger than
the initial ~53 KiB bump region, so the allocator must call `mmap`:

```text
60000
60000
60000
60000
0
60000
```

The last `0` is live bytes after the Buf leaves scope; the final `60000` is
the retained peak.

The task consumer starts two pthread-backed tasks, joins both, reads through
`fs`, and leaves a third task unjoined so scope exit must reap it:

```text
main
45
4950
5
fim
```

A second task consumer runs two pthreads concurrently on the same address
space. Each returns a `bytes` payload held in the shared data/heap arena, and
the parent observes both after `pthread_join` without a pipe copy:

```text
ABCD
4
xy
2
5
```

`make macos-arm64-smoke` covers `01_hello`, a two-`print` program,
`03_structs`, `04_memory_scope`, `08_arrays`, `50_result_list`, `09_strings`,
string locals, runtime concatenation, UTF-8 validation, heap growth,
`mem_peak`, tasks, a general three-variant enum `match`, the bounds panic,
`02_fib`, an arithmetic/negative/division/remainder program, M3 file I/O, all
ten `seed-libs/fs` consumers, the Mach-O load commands and the checker path.

The host side also works on arm64:

- `make -C bootstrap seed0` builds the C11 stage-0 interpreter with clang in
  ~1 s.
- `seed0` runs `compiler/seedc.sd` on arm64 and the front end accepts
  `--check examples/01_hello.sd`.
- `seed0` can drive the compiler to emit an **x86-64 Linux ELF**:
  `file hello-x86-64` reports `ELF 64-bit LSB executable, x86-64`.
- `tools/seedbuild.sh` uses portable `stat` helpers for macOS (`stat -f%z`,
  `stat -f%u`, `stat -f%Lp`), so its cache logic is host-portable.
- `make toolchain` completed in **22 s** on the Mac mini and produced
  `.build/seedc-cross`, an x86-64 ELF (3,492,664 bytes), while `.build/seed0` is
  a native Mach-O arm64 executable.
- On Darwin, `make toolchain` builds the stage-0 interpreter and a **cross
  x86-64 `seedc`** (`.build/seedc-cross`) directly with `seed0`; it skips
  `seedc-self` because the generated compiler is an x86-64 ELF and arm64 macOS
  cannot execute it.

This is **M1/M2 plus an M3 file-I/O/Result/drop/fs slice, not a general native
macOS port**. The arm64 writer supports the examples above, but task support is
the first slice: `spawn` uses libSystem `pthread_create`, tasks return `int`
or `bytes`, arguments are scalar `int`/`bool`, and joins happen explicitly or
at block/function exit. Threads share the process address space. `int` globals
carry their initial value, and `atomic_load`/`atomic_store`/`atomic_add` are the
sanctioned shared-state path inside a task; `string`, `List[int]`, `Buf` and
`Map[string,int]` globals are initialized and dropped at program exit.
libSystem `pthread_mutex`/`pthread_cond` handles synchronize shared state, and
the `chan_*` target names provide a bounded int channel on top of them; a
language-level `channel` type, message bytes and channel syntax are still
pending. The network slice is
IPv4/IPv6 loopback: `net_listen(port)`, `net_listen(address, port)`,
`net_listen6(address, port)`, the matching `net_connect` forms, `net_accept`,
`net_read` and `net_try_write` go through libSystem; string addresses are
lowered with `inet_pton` and byte addresses are copied into `sockaddr_in`/
`sockaddr_in6`. `net_resolve(host)` adds libSystem `getaddrinfo` for IPv4 names,
and `clock_monotonic_ms`/`net_random_u16` use `clock_gettime`/`arc4random`.
TLS, UDP, IPv6 DNS and non-loopback routing are still pending. Most of the
runtime/`seed-libs` surface is still outside this slice. `match` is generic over enum
variants up to three words, and `file`, `List[int]`, `Buf` and
`Map[string,int]` payloads in resource-bearing enums are released at
arm/block exit and on early return; wider enums and `List` element types beyond
`int` are still outside this slice. `Buf` is append-only and `Map` supports
`string -> int`; copying those containers and the rest of their APIs remain
pending. Direct `file` locals and `resource` struct fields are closed too.
String concatenation now allocates on the runtime bump heap and `str(bytes)`
validates UTF-8. `bytes(s)` still copies into a 63-byte frame buffer. The heap
grows through `mmap` and `mem_peak` is available, but mmap regions are not
reused or returned, and heap strings are not individually reclaimed. The
initial static region is 128 KiB `__DATA`; `read_file` has a 64 KiB cap.
`buffer` sizes are compile-time literals and only buffer locals are released at
block exit. The stage-0 interpreter still
executes only the bootstrap subset. The writer emits its own ad-hoc signature
(`LC_CODE_SIGNATURE` with a `CodeDirectory`, Requirements and BlobWrapper
SuperBlob), so Seed-produced arm64 binaries run without an external `codesign`
step.

## Port decision (2026-11-29)

The release path is a **dynamic Mach-O writer owned by the compiler**, not an
external clang or `ld` dependency. The writer emits `LC_LOAD_DYLINKER`,
`LC_LOAD_DYLIB` for libSystem and, as the runtime grows,
`LC_SYMTAB`/`LC_DYSYMTAB` plus dyld bind metadata and an ad-hoc signature. This
keeps the promise that a Seed-only macOS desktop program builds without Xcode,
the same way Go's internal linker does.

M1 does not use clang as a bridge at all. It emits the dynamic load commands,
the `__TEXT`/`__DATA`/`__LINKEDIT` layout and the arm64 code itself; libSystem is
loaded for platform validity, while the current slices use XNU
`write`/`exit`/`open`/`read`/`close` syscalls.
`osxcross` is not a supported path: it reintroduces the Apple SDK and still
needs a Mac for signing and notarization.

macOS signing/notarization and iOS builds do use a macOS host. That is a release
gate, not a compiler dependency for Seed-only macOS desktop programs. The full
target, CI and `seed-libs` plan is in [`docs/PLATFORMS.md`](docs/PLATFORMS.md).

## What is missing for native arm64

1. **arm64 code generation.** The M2 slice covers `main`, int/string `print`,
   arithmetic, comparisons, `if/else`, `while`, `for i in a..b`, calls,
   recursion, struct locals/fields/copy, fixed arrays with
   `a[i]`/`len`/bounds panic, and strings with local literals,
   runtime concat, `print`/`len`/`byte_at`, `bytes`, UTF-8-validating `str`,
   initial `List[int]`, `Buf` and `Map[string,int]`, int and non-int globals,
   the `atomic_load`/`atomic_store`/`atomic_add` primitives, the
   mutex/condvar handles and the int `chan_*` target names; generic enum `match`,
   file/List/Buf/Map payload drop, and pthread-backed int/bytes tasks with
   implicit join are also covered. The full backend still needs string
   allocation reclamation, `List` element types beyond `int`, container
   copy/parity, a language-level channel and the rest of the ABI.
2. **Mach-O writer/linker.** The writer emits `__PAGEZERO`, `__TEXT`/`__text`,
   a materialized `__DATA`, `__LINKEDIT`, `LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB`,
   `LC_UUID`, `LC_MAIN`, `LC_BUILD_VERSION`, a classic `LC_DYLD_INFO_ONLY`
   bind table for `_pthread_create`/`_pthread_join`, the pthread mutex/condvar
   calls, the IPv4/IPv6 socket calls (`_socket`, `_bind`, `_listen`, `_accept`,
   `_connect`, `_read`, `_write`, `_setsockopt`, `_inet_pton`),
   `_getaddrinfo`/`_freeaddrinfo`, `_clock_gettime` and `_arc4random` through
   `__DATA` GOT slots, and a SHA-256 ad-hoc `LC_CODE_SIGNATURE` SuperBlob. The
   full writer still needs symbols and general dyld bindings for the rest of
   libSystem.
3. **macOS runtime and ABI.** `write_file`/`read_file`, `buffer`/`mem_live`,
   block-scope buffer release, `List[int]`, `Buf`, `Map[string,int]`,
   `try_open`/`write`/`try_close`, mmap heap growth, `mem_peak`, payload drop,
   pthread tasks, int/non-int globals, atomics, mutex/condvar, int channels,
   IPv4/IPv6 loopback sockets, `net_resolve` (IPv4 `getaddrinfo`),
   `clock_monotonic_ms`, `net_random_u16`, the twelve `seed-libs/fs` consumers,
   the three `seed-libs/net` consumers, the first `seed-libs/sync` consumer and
   the first `seed-libs/channel` consumer work, but
   non-literal buffer sizes, mmap-region reuse, string reclamation, `List`
   beyond `int`, container copy/parity, a language-level channel,
   TLS/UDP/IPv6-DNS/non-loopback networking and FFI still need the macOS
   libSystem/POSIX ABI instead of Linux syscalls or Win32.
4. **Test and gate portability.** `make macos-arm64-smoke` covers hello,
   `03_structs`, `04_memory_scope`, `08_arrays`, `50_result_list`, `09_strings`,
   string locals, runtime concat, UTF-8 validation, heap growth, `mem_peak`,
   int/non-int globals, atomics, tasks, IPv4/IPv6 net loopback and the address
   forms, `getaddrinfo` name resolution, the clock/random binds,
   general enum match, the bounds panic, `02_fib`, arithmetic, M3 file I/O and
   all twelve `seed-libs/fs` consumers. The full native corpus still needs arm64
   Mach-O goldens and portable gate scripts;
   macOS has BSD `stat`, `otool`/`nm`, and no `flock` by default.
5. **`seed-libs` macOS port.** `seed-libs/io` is epoll/Linux-only; the HTTP and
   TLS packages still need a macOS backend or a documented subset. The raw
   IPv4/IPv6 loopback socket slice and IPv4 `getaddrinfo` are present.

## M1 probe result

A standalone probe (`experiments/macos/macho_arm64_probe.c`) writes a static
Mach-O arm64 hello with the XNU syscall ABI. On macOS 26.6 arm64 the file is
recognized and `codesign --verify` succeeds, but execution is killed with
SIGKILL. `clang -nostdlib` confirms the platform constraint: a dynamic
executable must link with `libSystem.dylib`.

The dynamic probe (`experiments/macos/macho_arm64_dynamic_probe.c`) adds
`LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB` libSystem, `LC_UUID` and `MH_PIE`, and
executes successfully. The compiler writer uses the same layout and now emits
its own ad-hoc signature: it reserves 16 bytes for `LC_CODE_SIGNATURE`, fills
the command and appends a SHA-256 `CodeDirectory` SuperBlob, so no external
`codesign` step is needed to execute. The static probe is kept as the negative
result; the dynamic probe is the layout reference.

## Milestones

| Milestone | Scope | Exit |
|---|---|---|
| M0 host | bootstrap/seed0 on arm64; portable `seedbuild.sh`; cross-compiler builds | **done**: `seed0` checks and compiles the front end; toolchain builds on macOS |
| M1 hello | `target_macos_arm64` descriptor, Mach-O writer, arm64 encoder for `main`/`print`/`exit` | **done**: a signed ad-hoc Mach-O arm64 binary prints `hello, world`; `make macos-arm64-smoke` is the gate |
| M2 core | arithmetic, control flow, functions, structs, arrays, strings, containers, ownership | **in progress**: int/control/calls/recursion, structs, fixed arrays + bounds panic, strings/`bytes` with runtime concat and UTF-8 validation, `List[int]`, `Buf`, `Map[string,int]`, generic enum `match`, and enum file/List/Buf/Map-payload drop done; string reclamation and container/API parity pending |
| M3 runtime | files, arena growth, tasks/pthreads, FFI, network subset | **in progress**: `write_file`/`read_file`, `buffer`/`mem_live`, List/Buf/Map/string bump allocation, mmap heap growth, `mem_peak`, block cleanup, 128 KiB `__DATA` base, `Result`/`match`, `try_open`/`write`/`try_close`, payload drop, int/non-int globals, atomic load/store/add, pthread mutex/condvar, int channels, pthread-backed int/bytes tasks with implicit join, IPv4/IPv6 loopback sockets (port and address forms), IPv4 `getaddrinfo`, clock/random binds, the twelve `fs`, three `net`, one `sync` and one `channel` consumers are green; region reuse/language-level channel/TLS/UDP/IPv6-DNS/FFI/container parity remain |
| M4 gates | arm64 goldens, Mach-O header/instruction checks, portable gate scripts | `gates-fast`/`gates-broad` run natively on macOS arm64 |
| M5 x86-64 | x86-64 Mach-O slice, `lipo` universal binary, Intel MacBook validation | a signed universal binary runs on both Apple silicon and Intel |

## Commands on the Mac mini

```sh
cd ~/seed/seed-lang
make -C bootstrap seed0
./bootstrap/seed0 compiler/seedc.sd -- --check examples/01_hello.sd
./bootstrap/seed0 compiler/seedc.sd -- examples/01_hello.sd /tmp/hello macos-arm64
chmod +x /tmp/hello
/tmp/hello
./bootstrap/seed0 compiler/seedc.sd -- examples/02_fib.sd /tmp/fib macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/03_structs.sd /tmp/structs macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/04_memory_scope.sd /tmp/mem macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/08_arrays.sd /tmp/arrays macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/09_strings.sd /tmp/strings macos-arm64
chmod +x /tmp/fib /tmp/structs /tmp/mem /tmp/arrays /tmp/strings
/tmp/fib
/tmp/structs
/tmp/mem
/tmp/arrays
/tmp/strings
SEED_LIBS=../seed-libs make macos-arm64-smoke  # core, memory, fs, tasks, signature, checker
make toolchain          # builds seed0 + .build/seedc-cross; skips self-host
```

The sibling is at `~/seed/seed-libs` (`../seed-libs` from the language tree).

## Non-goals

- Running the x86-64 ELF under Rosetta or a Linux VM is not a language port.
- Claiming general native macOS support from the M1 string-literal slice.
- Changing the language semantics or the existing Linux/Windows contracts as
  part of the port.
