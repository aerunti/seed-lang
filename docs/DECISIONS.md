# Design decisions

This document keeps only decisions that still constrain the design. Details
of superseded proposals and dated experiments live in Git history.

## Language shape

- Keep the core small. Add a feature only when a consumer needs it and its
  teaching, implementation and runtime costs are understood.
- Do not add garbage collection, manual deallocation in safe code, a general
  borrow checker, lifetimes, traits, generics, closures or inheritance to the
  current core.
- A reference is a borrow valid for the duration of one call. It cannot be
  stored or returned.
- `unsafe` is the explicit boundary for raw pointers, MMIO and FFI.
- The event-loop substrate adds no language shape beyond one raw trap:
  `syscall(num, a1, a2, a3, a4, a5, a6)` inside `unsafe`, returning the kernel's
  value (a negative `errno` on failure). Syscall numbers, `epoll` event bits and
  socket families are library constants, not language names, so the core gains
  one builtin and no registry; the checker still refuses the call outside
  `unsafe`, outside a target with the Linux x86-64 ABI, and for arguments that
  are not `int` or `ptr`.
- `bytes_ptr(buf)` is the address of byte storage, and a view — the slice of a
  `ref bytes` — is a window into the caller's buffer rather than a copy. The
  checker accepts only a variable or a view, because a copying slice's
  descriptor is released when the statement ends. That window is what lets one
  fixed arena back every connection slot with no per-slot allocation.
- Budget caps describe the surface the compiler actually accepts, so
  `unsafe_builtins` 5 → 7 and `safe_builtins` 34 → 45 is a reconciliation, not
  permission: the `net_*`/`clock_*` builtins arrived without a budget update and
  `bytes_ptr`/`file_fd` were implemented and consumed by `seed-libs/http` without
  ever being listed. Any name beyond the listed set still needs a consumer,
  semantic evidence and a decision here.
- Add `aesni_encrypt_blocks(ref states, ref round_keys) -> bool` as one safe
  compiler intrinsic because pure-Seed AES-256 remained over 1,000x slower than
  OpenSSL. The backend performs CPUID once per packed batch, interleaves four
  independent states, requires a nonempty
  array of 16-byte states and a schedule of 176, 208 or 240 round-key bytes
  (AES-128, -192, -256), and returns false without mutation when the CPU or
  lengths are unsupported. The round keys are walked at run time instead of
  unrolled, which is what brought AES-128 -- the suite TLS actually negotiates --
  onto the hardware path at all: while the check demanded 240 bytes, a 128-bit
  record cost 1,525 ns per block on the reference host against 4 ns for the same
  keystream now. The rewrite is confined to the fast path: the 90 corpus images
  the differential gate anchors come out byte-identical before and after it, on
  two different hosts, which is what makes the recorded sha a real control.
  The crypto module keeps the Seed AES path as its portable
  fallback; no key schedule or AES/GCM logic moves out of Seed.
- Add `xor_bytes16_at(ref dst, ref src, offset) -> bool` for the GHASH hot loop.
  Its backend lowering checks both byte ranges before using two unaligned 64-bit
  XORs; the crypto module keeps its checked byte-loop fallback. This
  reduces 16 byte loads and XORs to one vector operation without moving GHASH
  table construction or multiplication out of Seed.

## Ownership and memory

- Add `clmul64(ref out, a, b) -> bool` as a checked, CPU-gated 64-bit
  carryless multiplication operation for Seed GHASH. It writes a 128-bit
  little-endian product into a 16-byte output; unsupported CPUs and short
  outputs return false without mutation. Polynomial reduction and the GHASH
  algorithm remain in Seed.

- Copyable values copy; resources move. Scope exit performs resource cleanup.
- Strings are immutable UTF-8 values; `bytes` and buffers are mutable byte
  storage. Byte and rune iteration remain distinct.
- The runtime uses arenas and scope cleanup rather than general `free`.
  Reclamation changes require lifetime proofs and memory-safety controls as
  well as performance evidence.
- Task-shared mutable state is rejected by the checker. Parallel work must
  have disjoint writes; task failure ends the process rather than isolating a
  failed task.

## Platforms and release

These are accepted directions, not support claims. The target matrix and
sequencing are in [PLATFORMS.md](PLATFORMS.md); `REQUIREMENTS.md` remains the
list of what works today.

- Linux x86-64 is the reference target; Windows x86-64 is a supported subset
  (beta), not full parity. The next native target is macOS arm64, then macOS
  x86-64. Android and iOS are vertical slices after desktop, not compiler-only
  ports. Target support is classified as reference, supported subset, host port,
  planned or experimental; "supported subset" must not be reported as complete.
  See [PLATFORMS.md](PLATFORMS.md#support-levels).
- The compiler is the owner of the ELF and PE/COFF writers and the planned
  Mach-O writer. Seed-only programs do not invoke an external linker, require
  the Apple SDK or require Xcode. An explicit external-linker mode is the escape
  hatch for C/static libraries and frameworks; it is not the default.
- macOS desktop builds must work without Xcode. macOS signing/notarization and
  iOS builds use a macOS host; that is a release dependency, not a compiler
  dependency for Seed-only macOS programs.
- C dependencies are prebuilt per target into a versioned Seed SDK. `osxcross`
  is not a supported path.
- CI uses Linux as the build farm, one macOS arm64 gate for signing and iOS, one
  macOS x86-64 gate for Intel validation, and a Windows gate for native tests
  and signing.
- `seed-libs` is the portability layer. The compiler exposes target ABI names;
  `seed-libs` implements packages on top of them. A target is supported only
  when compiler, runtime, libraries, installation and a real consumer pass.
- Games use SDL3 + SDL3_GPU; desktop apps use native UI or a webview. Do not
  build a general UI toolkit or game engine into the core.

## Compiler and evidence

- Imports flatten source into one program in declaration order. `pub` controls
  cross-module visibility. Internal compiler modules may expose helpers to
  each other, but the installed language contract remains the authority.
- The stage-0 compiler and native Seed compiler must agree on the supported
  subset. Self-hosting alone is not proof of semantic correctness.
- Performance changes must preserve output and be attributed to the language,
  compiler, backend/runtime or workload implementation. Keep negative controls
  for safety and optimization gates.
- The web library consumer needs socket read failures as values so it can
  return an HTTP error response instead of terminating the process. Add the
  bounded `net_try_read` operation for this use; retain `net_read` as the
  fatal convenience form. Its 1 MiB per-call bound makes the allocation cost
  explicit and keeps the failure contract testable.
- Hostname HTTP needs a small transport primitive rather than a resolver
  dependency in the compiler. Add one IPv4 UDP exchange with a two-second
  receive timeout, a 64 KiB response bound and caller-selected destination.
  Keep DNS parsing in `seed-libs/net`; the initial API supports one A query and
  does not read system resolver configuration or chase CNAMEs. The raw UDP
  response uses the existing string result carrier as opaque bytes, accessed
  with `byte_at`, because `Result[bytes, string]` payloads are outside the
  current enum subset.

## Revisiting a decision

Propose a change in [ROADMAP.md](../ROADMAP.md) with a concrete consumer,
affected concepts, compatibility impact and evidence plan. Update this page
only after the change is implemented and its relevant gates pass.

- Add `ghash_table_rows_xor16(ref acc, ref scratch, ref table, offset) -> bool` as a safe backend intrinsic after the GCM profile showed GHASH/table dispatch dominating the record path. The lowering validates the 16-byte accumulator/scratch buffers and complete 8 KiB nibble-table range once, snapshots the input accumulator into scratch, then XORs the 32 selected rows directly into the accumulator. The Seed implementation retains its per-row fallback. It does not perform field multiplication or move GCM logic out of Seed.
- Add `sar64(x, n) -> int` as a safe signed arithmetic-shift primitive after X25519 profiling identified the Seed `sar` helper as repeated call overhead in every field carry. It lowers to one x86-64 SAR instruction, keeps the arithmetic inside Seed and defines the shift count as the low six bits. Keep the portable Seed formula available as the fallback on other targets if/when the compiler gains them.
- Add `clmul64x3(out, a0, b0, a1, b1, a2, b2) -> bool` after the checked single-product GHASH prototype measured slower than the nibble-table path. Fusing the three Karatsuba products into one PCLMUL dispatch reduces calls and feature checks; Seed still assembles the polynomial product and performs GCM field reduction. Retain the nibble-table fallback when PCLMULQDQ is unavailable. Re-measured on 2026-11-28 with the fused call routed from the library by buffer length: 129-143 ns per block against 20-23 ns for the table fold on the same host, and a 16 KiB record that got slower rather than faster, so the routing was reverted and the table fold stays the default.
- Add checked unaligned `load64le`, `load64be` and `store64be` builtins for byte buffers. They replace dynamic byte-at-a-time loops when Seed's GHASH prototype converts limbs and product lanes. Loads use the standard bounds panic, while stores report an invalid range without mutation.
- Add `xor_bytes3(ref out, ref a, ref b, count) -> bool` after the GCM record profile showed the final CTR XOR still doing one checked Seed byte access per byte. The backend validates lengths and aliasing before mutation, then uses SSE2 for full 16-byte blocks and a byte tail. Seed retains the fallback loop and owns counter construction, AES dispatch, GHASH and tag assembly.
- Add `gcm_counter_blocks(ref states, ref nonce, initial) -> bool` as a backend data-movement primitive after profiling found Seed copying the same 12-byte nonce into every AES counter state. It validates the whole output and 32-bit counter range before writing; Seed keeps the fallback loop and still owns the GCM flow, AES, GHASH and tag.
- Add `umul128(ref lo, ref hi, a, b) -> bool` as a target primitive for a Seed-authored radix-2^51 X25519 field. The backend exposes the two words of an unsigned 64×64 product; all field representation, reduction, ladder and encoding remain in Seed. Keep the existing radix-2^25.5 implementation until the new field passes differential vectors and benchmark gates.
- Recontract `ghash_table_rows_xor16` as `ghash_table_rows_xor_window(ref acc, ref scratch, ref table, table_off, ref window, window_off, blocks) -> bool` after measuring that GHASH's record cost is call cost and not arithmetic: folding one block per dispatch cost 35 ns per block, and folding a 32-block window inside one dispatch costs 18 ns. `blocks = 0` multiplies the current accumulator alone, so the lengths block and a partial tail keep the old single-block cost. `scratch` is no longer snapshotted, because no consumer read it. Consumer: `ghash_window_mul` in `seed-libs/crypto`, used by `gcm_tag` for the AAD run and the ciphertext run; the per-block Seed loop stays the fallback for any refused extent. Measured afterwards on this host: the fold shape went from 39 ns to 18 ns per block (32-block and 1024-block windows), and end to end through the public `gcm_encrypt_ctx` and `gcm_decrypt_ctx` pair a 16 KiB record went from 135 us to 104 us and a 128 KiB record from 1.09 ms to 0.80 ms with byte-identical digests, so a record is 1.3x faster and the GHASH-bound work 2.1x. Coverage: `examples/83_ghash_window.sd` runs the builtin against an independent Seed model of the same 32-row fold and against six refusal cases, which moves the name off the listed-but-never-run list that `surface_coverage.sh` reports (15 names before, 14 after). Only buffer identity is refused, not a partial view overlap, exactly as the arity-4 shape it replaced; the extent checks still make every accepted read in-bounds. The name count in `spec/surface.txt` did not move, which is precisely why this entry is required: `concept_budget.sh` counts names, so a contract change passes it silently, and the reviewed surface edit, the §7.1 row, the semantic test and this record are the gate.
- Make the task wait a park instead of a spin on Linux x86-64. Consumer: the MeshProxies Seed client, where every `spawn`/`join`, `task_join_last` and both scoped-pool flushes re-read the record's finished word in a `pause` loop, so a scope waiting on a worker burned a core for as long as it waited — measured at 1.10 CPU-s per 1.10 wall-s in `seed-libs/sync/tests/wait_cost.sd`. The wait address is the record's own finished word (`record+32`, the word the stub already lifts 0 to 1), so no record or desk field and no waiters counter was added: one `FUTEX_WAKE_PRIVATE` at the stub exit, four `FUTEX_WAIT_PRIVATE` parks at the wait sites. `FUTEX_WAIT` re-checks the word against 0 under the futex bucket lock, so a completion landing between a waiter's load and its syscall returns `-EAGAIN` at once and the loop takes the finished branch; no finished task can have a sleeping waiter. The record is spilled to the stack across the syscall because the futex arguments take rdi/rsi/rdx and the syscall writes rax, rcx and r11, which keeps the bytes after each wait the bytes that were there before. Windows keeps its thread-handle wait and bare metal keeps the spin, so only Linux bytes move, and `spec/surface.txt` does not change because the park is emitted by the backend rather than exposed as a builtin. Measured after: joining a 1000 ms task costs `real 1.101 s / user 0.012 s / sys 0.043 s` (88x less CPU) and a spawn/join round trip went from 16 us to 19 us, the price of one wake per completion; the library half of the same gate is `handoff_us 4` in `seed-libs/sync`. Evidence that the change is confined to the wait: of the `examples` corpus only the eight task-using ones re-emit, their stdout and exit codes are unchanged, and a non-task example is byte-identical between the two compilers. `tests/tasks_threads.sh`, `tests/parallel_for.sh` and `tests/parked.sh` are green; `experiments/r8` is green on every stdout golden, negative and opt contract, and its one red item was the recorded `lir3.oracle.dump`, whose two dumps differ only in label numbers (166 lines both sides, identical after `s/@L[0-9]+/@L/g`) because each park site consumes loop labels — re-recorded deliberately. The `bootstrap/tests/goldens/corpus` ELF-sha gate was not usable as evidence here: in this checkout it is red for all ninety examples both at HEAD (`01_hello` measures `efc0b490` against a recorded `b2dee4f3`) and with this change (`88ba3771`), while the same tree compiles `01_hello` to the same bytes through the native and the stage-0 paths, so that gate was already stale before the park and is left untouched.
- Make a task reuse a segment whose allocations are all dead before it carves another. Consumer: the MeshProxies Seed client's pool workers, which never exit. A task arena is a chain of segments carved from the parent, `max(64 KiB, round_up(request + 16, 4096))` each, capped at 8 MiB cumulatively and returned only when the task exits (N5.2 §11), so for a worker that budget was a lifetime cap and not a working-set cap: it died with `seedc: out of memory or invalid size` at a 23 MB resident set after about 41 minutes while allocating one buffer per loop turn. The carve path bumps the desk's region word, and a region difference is exactly what makes an outstanding scope mark refuse to rewind, so no mark on the worker's own scope could ever pull the cursor back. The fix is inside `rt_alloc`, on the grow path before any carve: walk the headers of the CURRENT segment with the same proof the scope scan uses (size ≥ 16, 16-aligned, inside the segment and not past the cursor, `state == -1`), and if every one of them is dead set the cursor to that segment's usable start and retry the bump. It is one-shot — if the segment already starts at or past the cursor nothing is rewound, so a failed reuse cannot loop against the carve. It does not bump the region word, because the rewind stays inside one mapped range, so older marks keep their existing refusal. At the `grow` label `rt_alloc` has already popped rdx and rdi back to the caller's values, so the desk is re-loaded from TLS and the walk runs in rax/rcx/r8/r9/r10/r11 with those four saved and restored around it and the arena lock released before the retry. Measured before, in a task: 200 turns of `buffer(70000)` panics between turns 100 and 200 (8 MiB is 114 of those segments). Measured after: exit 0 with the task's own `mem_peak()` equal to one allocation — 70000 for 200×70 KiB, 200000 for 200×200 KiB, 1000 for 60000×1 KiB, 65000 for 400×65 KiB — and `mem_live()` back to 0 at the end. Two segment-sized buffers live in the same scope still cost two segments and never a third (peak 140000 over 200 turns of 70 KiB beside one held for the whole loop), which is the live set rather than a leak, so the planned follow-ups were closed as measured-not-needed instead of implemented: returning a dead segment to the parent free list (B4) would only help a shape no client workload has, and task stacks are already pooled per desk by the task pools (B1), whose `tests/tasks_threads.sh` 2000-spawn reuse is the gate. Coverage: the new `seed-libs/mem` package carries the arithmetic (`arena_chunk`/`arena_fits`/`arena_slots`) and the two water-mark reads, and its `mem_test.sd` gate is the 600×70 KiB and 200×200 KiB task churns, which do not fail an assertion before this change, they die; `segment_probe.sd` beside it is the measurement tool. `seed-libs/run-tests.sh` is green with `mem` in its list (pass=40 fail=0), `experiments/r8` is green on every stdout golden, negative and opt contract, and its `lir3.oracle.dump` was re-recorded because the walk adds labels inside `rt_alloc`: 166 lines on both sides, 18 lines differing, and 0 lines differing after `s/@L[0-9]+/@L/g`, so the recorded change is label numbering and nothing else. `tests/tasks_threads.sh`, `tests/parallel_for.sh` and `tests/parked.sh` are green. One limitation surfaced while measuring and is not changed here: the ELF entry records four argv elements, so `args()` reports `len` 4 for any longer command line and `get` past that panics.

- Add `atomic_load(ref g)`, `atomic_store(ref g, v)` and `atomic_add(ref g, v)` as `std.isa` target names for the macOS arm64 pthread runtime. Two tasks may now share one `int` global safely: the checker still refuses ordinary mutable-global reads/writes inside a spawned function, but exempts these calls and requires the operand to be a global `int`. The arm64 backend uses `ldar`, `stlr` and `ldaddal`; the writer materializes int globals at an aligned area after the runtime heap and the initializer comes from the parser's global table. A program with a non-int global is refused by this backend. Consumer: `seed-libs/fs/tests/macos_arm64_atomic_smoke.sd`, where two pthreads add 500 each and the parent reads 1000; `tests/macos_arm64_smoke.sh` also runs a plain int-global read/write probe. Budget: target_abi 35 -> 38.

- Wire the existing `net_listen`/`net_connect`/`net_accept`/`net_read`/`net_try_write` target names to libSystem on macOS arm64 through non-lazy dyld binds: `_socket`, `_bind`, `_listen`, `_accept`, `_connect`, `_read`, `_write` and `_setsockopt` in `__DATA` GOT slots. The supported shape is IPv4 127.0.0.1 with the one-argument port form; the two-argument address form, IPv6, DNS, TLS, UDP and non-loopback routing stay Linux-only until implemented. `_setsockopt(SO_REUSEADDR)` keeps the gate reproducible. Consumer: `seed-libs/net/tests/macos_arm64_loopback_smoke.sd`, where one pthread connects and exchanges `ping`/`pong` with the main-thread listener; `tests/macos_arm64_smoke.sh` runs it. No language or target-ABI name was added.

- Extend the arm64 loopback socket slice to IPv6 and the two-argument address form. `net_listen(address, port)`/`net_connect(address, port)` accept 4 network-order IPv4 bytes or a string, `net_listen6`/`net_connect6` accept 16 IPv6 bytes or a string, and string addresses are converted with libSystem `_inet_pton` into `sockaddr_in`/`sockaddr_in6`; byte addresses are copied directly and length-checked at run time. The dyld bind table gains `_inet_pton` in `__DATA+0x350`. `SO_REUSEADDR` remains on listeners. Consumers: `seed-libs/net/tests/macos_arm64_loopback_smoke.sd` (IPv4) and `macos_arm64_ipv6_loopback_smoke.sd` (IPv6 `::1`), both exchanging a short message between a spawned pthread and the main-thread listener; the smoke gate also runs an inline IPv4 `buffer(4)` address-form probe. DNS, TLS, UDP and non-loopback routing remain Linux-only.

- Extend the arm64 globals slice from `int` to `string`, `List[int]`, `Buf` and `Map[string,int]`. The writer reserves 8 bytes for an int and 16 for a container/string descriptor after the runtime heap; the parser records each global string literal so the arm64 emitter can append it to `__TEXT` and materialize `(ptr,len)` at image build. Because the Mach-O is PIE, the pointer word of a string global is listed in an `LC_DYLD_INFO_ONLY` rebase table (segment `__DATA`, one pointer rebase per string global) next to the existing bind table, so dyld slides it correctly. Container globals start empty; `push`/`get`/`len`, `append_u8`/`append_bytes`, `set`/`get`/`len` now accept a global descriptor through the same load/store path as a local, and the entry stub releases global List/Buf/Map storage against `mem_live` after `main` returns. Only `List[int]` globals are accepted; other element types are refused by the backend. Consumer: `seed-libs/fs/tests/macos_arm64_globals_smoke.sd`; `tests/macos_arm64_smoke.sh` runs it after the atomic consumer. No language or target-ABI name was added.

- Add `sync_mutex_new/lock/unlock` and `sync_cond_new/wait/signal/broadcast` as `std.isa` target names for macOS arm64. They allocate 64-byte `pthread_mutex_t` and 48-byte `pthread_cond_t` storage in the runtime heap, initialise it through libSystem, and pass handles as ints; the checker requires int handles and no `ref`. `sync_cond_wait` releases and reacquires the mutex as POSIX does. This closes the mutex/condvar gap for shared-state tasks without adding language builtins: the task rule still refuses ordinary mutable-global access, so a consumer guards a counter with the mutex and uses atomics for the flags. Consumers: `seed-libs/sync/tests/macos_arm64_mutex_cond_smoke.sd` (two pthreads, a condvar handshake and 1000 guarded increments), run by `tests/macos_arm64_smoke.sh`. Budget: target_abi 38 -> 45.

- Add `chan_new(cap)`, `chan_send(ch, v)`, `chan_recv(ch)`, `chan_close(ch)` and `chan_pending(ch)` as `std.isa` target names for macOS arm64. A channel is a bounded ring of eight-byte int slots in the shared runtime heap with an embedded 64-byte pthread mutex and 48-byte condition variable; `chan_send` blocks while the ring is full, `chan_recv` blocks while it is empty, and `chan_close` broadcasts so both wake. This is deliberately narrower than `seed-libs/channel`: the payload is one non-negative int and there is no `channel` type or syntax, so the language surface is unchanged and the Linux futex/eventfd library stays the reference implementation. Consumers: `seed-libs/channel/tests/macos_arm64_channel_smoke.sd`, where a capacity-4 channel carries 1000 values between two pthreads and a drained closed receive answers -1; `tests/macos_arm64_smoke.sh` runs it. Budget: target_abi 45 -> 50.

- Bind libSystem `_getaddrinfo`/`_freeaddrinfo` as `net_resolve(host)` for macOS arm64, plus `_clock_gettime` for `clock_monotonic_ms()` and `_arc4random` for `net_random_u16()`. `net_resolve` builds `AF_INET`/`SOCK_STREAM` hints on the stack (so the call site is re-entrant), copies the host into a 256-byte stack C string, returns the four `sin_addr` bytes as `bytes`, and frees the result list before returning; failure returns empty bytes. `net_connect(address, port)` already accepts those bytes. `clock_monotonic_ms` reads `CLOCK_MONOTONIC` (Darwin id 6) and folds seconds/milliseconds; `net_random_u16` masks `arc4random()` to 16 bits in the usual `Ok` result. Consumers: `seed-libs/net/tests/macos_arm64_dns_loopback_smoke.sd` resolves `localhost` twice and connects by name, and an inline gate probe checks the clock and random bounds. Budget: target_abi 50 -> 51. TLS, UDP, IPv6 DNS and non-loopback routing remain unimplemented.
