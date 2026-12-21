# Design decisions

This document keeps only decisions that still constrain the design. Details
of superseded proposals and dated experiments live in Git history.

## Language shape

- 2026-12-16 `args()` is a normal owned List-returning call with no fixed cap.
  The static 64-slot argv tables and the entry copy loop are gone. When the
  program uses `args()`, the entry calls `rt_args_init` once before `main`: it
  mmaps a process-lifetime cache of `argc-1` immortal 40-byte descriptors
  (`ptr,len,owner=0,rc=0,category=1`) pointing at `argv[1..]` and stores the
  base in `g_argcache_off`. Each `args()` call allocates a fresh 16-byte
  descriptor plus a backing block of capacity `n`, copies the cached descriptor
  pointers, charges the normal List creation hold, and returns it through the
  ordinary List transfer/adoption path. The owned list can be pushed, returned,
  assigned and released normally. Descriptor memory is untracked like the old
  static data, so `mem_live` accounting for the backing (for example 48 bytes
  for four arguments) is unchanged. Windows `win_args` decodes UTF-16 -> UTF-8
  into `argbuf` without the 64 cap and publishes a dynamically sized `char**`
  in `g_argc_off`/`g_argv_off`; bare metal returns an empty list. No language
  surface name or budget count changed.

- `?` can propagate `Result[A, E]` from a function returning `Result[B, E]`.
  The error type is identical and no implicit error conversion occurs. The
  returned error uses the destination layout and active scopes are cleaned up.
  `fs_try_read_lines` consumes this rule when converting file text into lines.
- List indexing reads or replaces a copyable element with existing List bounds
  and copy semantics. Assignment evaluates its value before its index, matching
  the language's assignment order. The parser's node update is a consumer.
- Copyable struct literals can be passed by value to functions. A temporary
  owns the constructed value through the call and is released afterward or on
  early return. Resource literals and `ref` arguments retain their existing
  ownership restrictions. The parser uses this in its indexed assignment node.
- E3.1 adds generic functions with explicit type arguments and monomorphization.
  The template is not emitted; each concrete tuple produces one specialized
  function, and type parameters substitute into parameter/return types and
  `let` annotations. Inference, recursive generic functions and type parameters
  inside container constructors remain outside this slice. This supersedes the
  blanket "no generics" exclusion for functions only.
- E3.2 extends monomorphization to generic `struct` and `enum` declarations with
  explicit type arguments. Layout, copy/move and drop are computed after field
  or payload substitution. Generic resources, inference, recursive generic
  types and nested generic type parameters in templates remain outside this
  slice.
- E3.3 adds inference for generic function calls from literal/direct argument
  types and `List[T]()` arguments, and recursive generic specialization by
  reusing the concrete tuple. Variable arguments require explicit type
  arguments; generic `struct`/`enum` construction inference and generic
  resources remain outside this slice.
- E3.4 allows generic `resource` declarations and infers type arguments for
  generic `struct`/resource literals and enum constructors from their field or
  payload values. A no-payload variant or a variable argument still requires
  explicit type arguments.
- E4.1 adds named function values with the `fn(T,...) -> R` type for the scalar
  `int`/`bool`/`string` subset on x86-64. Dispatch compares the stored function
  id against same-signature named functions, so no indirect-call ABI is needed.
  A local function value needs an explicit annotation. The arm64 backend runs
  the same dispatch through its x86-64 translator (the closing `ud2` trap maps
  to `brk`), so `macos-arm64` accepts function values too. Closures (E5), `ref`
  parameters, multi-word returns and anonymous function literals stay out.
- The `fn(T,...) -> R` type form raises the documented Type forms budget from 7
  to 8. `docs/LANGUAGE.md` §10, `spec/grammar.ebnf` and the budget notes were
  updated in the same slice; keywords and data type names do not change. E5.1
  reuses this form, so closures add no second type form.
- E5.1 adds local closures with capture-by-value for the int subset. A closure
  literal is only a `let` initializer; its body is expanded at each direct call
  site with captured and parameter slots bound, so it reuses the inline frame
  and the private epilogue label instead of a new ABI. Closures cannot be
  reassigned, passed, returned, stored, nested or recursive. The expansion is
  target-independent, so `macos-arm64` runs them like x86-64.
- C3.1 completes the first indexing extensions: `m[k]`/`m[k] = v` canonicalize
  to `get`/`set` after the checker knows the container type, and a scalar List
  element can be borrowed for a call with `ref l[i]`. The borrow is only for the
  call, is bounds-checked once, and any other argument that mentions the same
  List root is refused. `l[i].field` and nested index assignment stay outside
  this slice.
- C3.2 adds writes to an int/bool field of a struct List element
  (`l[i].field = x`). The right side is evaluated before the index, matching
  `l[i] = x`; the element address is bounds-checked once. String, bytes, List,
  Buf, Map, f64, struct and file fields of a list element stay refused, and
  nested index assignment for `List[List[T]]` waits for C2. Nested index
  assignment for fixed arrays already worked and is covered by `index_field`.
- C4.1 allows `for x in List[S]` when `S` is a non-owning struct (no List,
  string or resource field). The loop variable is a full copy; mutating it does
  not mutate the list. Owning structs, enums and resources remain refused.
- C4.2 adds `for k, v in m` over `Map[string,int]`: the key and value are
  copied into fresh loop slots in insertion order, read from the same 16-byte
  entry layout `key_at`/`value_at` use. A value binding over a non-Map is
  refused.
- C2.1 adds `List[List[T]]` for scalar, string and f64 inner elements with
  move-only rows: `push(ref grid, row)` transfers row's descriptor (source set
  to the moved sentinel) and the outer list's walker releases each inner list on
  drop. Reading an element by value, copying/assigning the outer list, struct or
  resource inner elements and `Map[K,List[T]]` stay refused. This is the
  bounded slice before a deep-copy/Map design.
- C2.2 adds deep-copy reads: `let r = grid[i]` and `len(grid[i])` materialize an
  independent copy of the inner list in a frame descriptor (tracked as a
  `RK_LIST_FRAME` temp and released by the statement drain). Mutating the copy
  does not touch the outer list. Nested element assignment
  (`grid[i][j] = ...`), outer copies/assignments, struct/resource inner
  elements and `Map[K,List[T]]` remain refused. Returning a `List[List[T]]`
  from a function is a transfer, so `let g = make_grid()` and `return grid`
  are accepted; the outer copy rule still applies to existing bindings.
- C2.3 adds `grid[i][j] = x` for `int`/`bool` inner elements. The value is
  evaluated first, then the outer index, then the inner index; both bounds are
  checked once and the store is direct (no copy). String/f64 writes, outer
  copies and `Map[K,List[T]]` remain refused.
- C2.4 adds `Map[string,List[T]]` through a per-map hidden `List[List[T]]`
  value store: the Map keeps its 16-byte entry ABI and stores the row index.
  `set` moves the row into the store, `get`/`m[k]` materializes a deep copy, and
  the store's recursive drop releases every row at scope exit.
  `value_at(ref m, i)` materializes a deep copy of the row at that insertion
  index, and `for k, v` yields the key plus a deep copy of the row (the binding
  is one owned list overwritten per iteration and released at loop exit, so
  `break`/`continue` are safe). Copying the Map and returning it by value are
  outside this bounded slice; the diagnostic points at rebuilding with
  `for k, v in m { set(ref copy, k, v); }`, which is also a deep copy because
  `v` is materialized per iteration. The old row is released with the store.
- C1.1 adds `bytes` as a struct/resource field: two words, deep copy on
  construction and on `let c = s.b`, release on scope exit, and use by `len`,
  `print`, `str`, `write` and `bytes()`. Field assignment and whole-struct
  copies are refused until a field-copy emitter lands; `mem_live` returns to the
  baseline.
- C7.1 resolves an import by target without a new keyword: `import "a/b.sd"`
  tries `a/b/<target>.sd` first, then `a/b.sd`, where the target is `linux`,
  `windows`, `macos` or `bare`. The target file overrides the portable one.
  Missing imports report the target and both tried paths; the same logical
  module resolving to two different files is refused as ambiguous. Namespaces
  (`import ... as`), qualified access and enforced `pub` remain C7.2.
- C7.2 adds `import "path" as alias` (default alias: the file stem) and
  `alias.name(args)` for exported functions. `as` is contextual and does not
  enter the keyword budget. A qualified call is resolved in that module only:
  an unexported or unknown name is refused before codegen, and a duplicate
  alias for two files is refused. Unqualified names keep the existing flattened
  compatibility window and duplicate declarations are still global errors, so
  cross-module private-name isolation and qualified type access stay out.
- E3/E4/E5 were re-measured against the real consumers in
  `tests/pilots/real` (FsOut, flat_tree, sortfield). **E3.2 is kept and
  validated**: `pub struct Stack[T]` reused by two modules over `int` and
  `FsOut` measures 53 → 32 production lines (−40%) with `mem_live` at the
  baseline, so `pub` on struct/enum/const/let is accepted as the grammar
  already said. Generic *functions* over the stack remain out
  (`unknown generic type argument 'T'`) and no consumer needs them. **E4.1 and
  E5.1 stay frozen**: the real flat_tree fold needs a closure in callback
  position (refused) and the sortfield key closure is refused for string
  parameters and for passing the value; the shipped sort already computes each
  key once. Phase 4 (E4.2/E5.2/E3.5) still does not start.
- C4.3 closes the iteration rule: a `for-in` body may not mutate the container
  it walks. `push`/`pop`/`remove_at`/`set` on that container, an indexed
  assignment (`l[i] = x`, `m[k] = v`) and assignment to the container are
  refused. Reductions that read with `get`/`m[k]` stay valid. Mutation through
  a user function that takes the container by `ref` is not detected; that
  needs an effect summary and is left out.
- Phase 5 adoption (CSV): building `List[List[T]]` rows inside a loop is now
  accepted when the moved row is rebound before the next use
  (`push(ref rows, row); row = List[T]();`). The loop join checks live moves,
  and assigning a fresh value clears the move in the current scope; moving
  without rebinding still fails. `examples/91_csv.sd` parses a small CSV into
  rows, indexes them and builds a `Map[string,List[string]]`, all with
  `mem_live` at baseline. C2.4 also fixes the element tag/width of
  `Map[string,List[string]]` reads (`get`/`value_at`), which previously used a
  one-word stride for two-word string elements.
- Nested values cross a function boundary through `ref`
  (`fn fill(ref rows: List[List[T]])`): the parameter now carries the `TAG_LIST`
  element tag and the two-word stride instead of calling `type_tag` on a list
  type. A function may also **return** `List[List[T]]` by value (transfer); a
  `Map[string,List[T]]` still only crosses by `ref`, because its hidden value
  store has no return channel. `examples/92_json.sd` demonstrates both
  directions: the matrix is filled by `ref` and the `parse_matrix` helper is
  reusable; `nested_list_return` covers the by-value return.
- Phase 5 HTTP is covered by a dedicated loopback gate instead of the corpus:
  `tests/http_adoption/server.sd` imports `seed-libs/http` as `h`, builds the
  response body from `List[List[int]]` and `Map[string,List[int]]`, and serves
  one request; `tests/http_adoption.sh` checks `200` and `{"sum":13}` on
  Linux/macOS and `tests/http_adoption.ps1` on Windows. It is registered in
  `gates-broad` (Linux), `gates-broad-macos` and `gates.ps1`. The gate is
  intentionally one-request/loopback: a full HTTP server lifecycle belongs to
  `seed-libs`' own tests, and the corpus stays deterministic.


- Keep the core small. Add a feature only when a consumer needs it and its
  teaching, implementation and runtime costs are understood.
- Do not add garbage collection, manual deallocation in safe code, a general
  borrow checker, lifetimes, traits, closures beyond the E5.1 int subset, or
  inheritance to the current core. Generic structs/enums and inference are
  limited to E3.1–E3.4, and function values to the scalar E4.1 subset.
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

- 2026-12-14 dual-path runtime allocator and reclaim fixes. Strings, list/Buf
  backings and other explicitly released blocks up to 4 KiB move off the bump
  arena onto a 16-class recyclable heap (per-desk lock-free free lists, global
  class lists under a heap lock, 64 KiB mmap slabs, task-exit splice), while
  the bump arena and scope scan stay for temporaries and larger blocks. The
  scope scan rewinds to the topmost live block rather than declining on any
  survivor, and hosted task arenas best-fit reused segments and `mmap` a
  segment instead of failing when the parent is exhausted. String/list
  ownership was made exact for the new path: `List[string]` copies retain each
  element once (`g_rt_list_copy_str`), list hold only charges backing memory
  while release drops the element holds, nested-list reads and Map/List
  `get`/`value_at` keep their materialized temp alive for the consumer, and
  `emit_adopt_return` marks the actual header state word (at `-8` for bytes,
  `-16` for list descriptors). String literals are emitted as static
  descriptors in the data image (category 1, owner 0) instead of allocating a
  40-byte heap descriptor on each evaluation; retain/release are no-ops for
  them and no temporary frame slot is needed for literal arguments, which also
  keeps the parser's deep-recursion frame size below the 7 MiB stack floor
  (`limits`: 1000 nested parentheses pass, 1200 overflow). Returning a global
  or `ref` string alias now retains its descriptor for the caller (local
  returns still move by zeroing the source slot), fixing caller release of a
  global string's descriptor. Accepted limits:
  allocations >4 KiB still use
  the arena (ping-pong of two large buffers can grow a segment until the scan
  rewinds), explicit heap blocks are recycled rather than returned to the OS,
  and `mem_live` remains charged bytes/open files rather than an object count.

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
- Make the task wait a park instead of a spin on Linux x86-64. Consumer: the MeshProxies Seed client, where every `spawn`/`join`, `task_join_last` and both scoped-pool flushes re-read the record's finished word in a `pause` loop, so a scope waiting on a worker burned a core for as long as it waited — measured at 1.10 CPU-s per 1.10 wall-s in `seed-libs/sync/tests/wait_cost.sd`. The wait address is the record's own finished word (`record+32`, the word the stub already lifts 0 to 1), so no record or desk field and no waiters counter was added: one `FUTEX_WAKE_PRIVATE` at the stub exit, four `FUTEX_WAIT_PRIVATE` parks at the wait sites. `FUTEX_WAIT` re-checks the word against 0 under the futex bucket lock, so a completion landing between a waiter's load and its syscall returns `-EAGAIN` at once and the loop takes the finished branch; no finished task can have a sleeping waiter. The record is spilled to the stack across the syscall because the futex arguments take rdi/rsi/rdx and the syscall writes rax, rcx and r11, which keeps the bytes after each wait the bytes that were there before. Windows keeps its thread-handle wait and bare metal keeps the spin, so only Linux bytes move, and `spec/surface.txt` does not change because the park is emitted by the backend rather than exposed as a builtin. Measured after: joining a 1000 ms task costs `real 1.101 s / user 0.012 s / sys 0.043 s` (88x less CPU) and a spawn/join round trip went from 16 us to 19 us, the price of one wake per completion; the library half of the same gate is `handoff_us 4` in `seed-libs/sync`. Evidence that the change is confined to the wait: of the `examples` corpus only the eight task-using ones re-emit, their stdout and exit codes are unchanged, and a non-task example is byte-identical between the two compilers. `tests/tasks_threads.sh`, `tests/parallel_for.sh` and `tests/parked.sh` are green; `tests/compiler` is green on every stdout golden, negative and opt contract, and its one red item was the recorded `lir3.oracle.dump`, whose two dumps differ only in label numbers (166 lines both sides, identical after `s/@L[0-9]+/@L/g`) because each park site consumes loop labels — re-recorded deliberately. The `tests/bootstrap/goldens/corpus` ELF-sha gate was not usable as evidence here: in this checkout it is red for all ninety examples both at HEAD (`01_hello` measures `efc0b490` against a recorded `b2dee4f3`) and with this change (`88ba3771`), while the same tree compiles `01_hello` to the same bytes through the native and the stage-0 paths, so that gate was already stale before the park and is left untouched.
- Make a task reuse a segment whose allocations are all dead before it carves another. Consumer: the MeshProxies Seed client's pool workers, which never exit. A task arena is a chain of segments carved from the parent, `max(64 KiB, round_up(request + 16, 4096))` each, capped at 8 MiB cumulatively and returned only when the task exits (N5.2 §11), so for a worker that budget was a lifetime cap and not a working-set cap: it died with `seedc: out of memory or invalid size` at a 23 MB resident set after about 41 minutes while allocating one buffer per loop turn. The carve path bumps the desk's region word, and a region difference is exactly what makes an outstanding scope mark refuse to rewind, so no mark on the worker's own scope could ever pull the cursor back. The fix is inside `rt_alloc`, on the grow path before any carve: walk the headers of the CURRENT segment with the same proof the scope scan uses (size ≥ 16, 16-aligned, inside the segment and not past the cursor, `state == -1`), and if every one of them is dead set the cursor to that segment's usable start and retry the bump. It is one-shot — if the segment already starts at or past the cursor nothing is rewound, so a failed reuse cannot loop against the carve. It does not bump the region word, because the rewind stays inside one mapped range, so older marks keep their existing refusal. At the `grow` label `rt_alloc` has already popped rdx and rdi back to the caller's values, so the desk is re-loaded from TLS and the walk runs in rax/rcx/r8/r9/r10/r11 with those four saved and restored around it and the arena lock released before the retry. Measured before, in a task: 200 turns of `buffer(70000)` panics between turns 100 and 200 (8 MiB is 114 of those segments). Measured after: exit 0 with the task's own `mem_peak()` equal to one allocation — 70000 for 200×70 KiB, 200000 for 200×200 KiB, 1000 for 60000×1 KiB, 65000 for 400×65 KiB — and `mem_live()` back to 0 at the end. Two segment-sized buffers live in the same scope still cost two segments and never a third (peak 140000 over 200 turns of 70 KiB beside one held for the whole loop), which is the live set rather than a leak, so the planned follow-ups were closed as measured-not-needed instead of implemented: returning a dead segment to the parent free list (B4) would only help a shape no client workload has, and task stacks are already pooled per desk by the task pools (B1), whose `tests/tasks_threads.sh` 2000-spawn reuse is the gate. Coverage: the new `seed-libs/mem` package carries the arithmetic (`arena_chunk`/`arena_fits`/`arena_slots`) and the two water-mark reads, and its `mem_test.sd` gate is the 600×70 KiB and 200×200 KiB task churns, which do not fail an assertion before this change, they die; `segment_probe.sd` beside it is the measurement tool. `seed-libs/run-tests.sh` is green with `mem` in its list (pass=40 fail=0), `tests/compiler` is green on every stdout golden, negative and opt contract, and its `lir3.oracle.dump` was re-recorded because the walk adds labels inside `rt_alloc`: 166 lines on both sides, 18 lines differing, and 0 lines differing after `s/@L[0-9]+/@L/g`, so the recorded change is label numbering and nothing else. `tests/tasks_threads.sh`, `tests/parallel_for.sh` and `tests/parked.sh` are green. (The old ELF entry cap on argv elements was later replaced by the dynamic `args()` cache below.)

- 2026-12-21 task segments are reclaimed, superseding the B4 conclusion above. The 8 MiB task budget was a lifetime cap: `rt_alloc` could only reuse the CURRENT segment, so a task needing several segments per turn (one live buffer plus three 70 KiB buffers) died after about 35 turns while its live set stayed under 300 KiB. Task segments now carry a 32-byte header `{link, size, saved cursor}` (usable start +32) and, before a grow would push `used` over `TASK_CHUNK_MAX`, the allocator walks the chain below the current segment, proves each candidate's blocks dead (state -1, sane in-segment sizes up to its saved cursor), returns it to the parent free list and subtracts its size from `used`. The walk stops at the first live block and skips malformed segments, so it never returns a segment that could hold live data; older marks are unaffected because reclaimed segments lie entirely above the current segment. Measured: 300 turns of three 70 KiB buffers beside a live 300 KiB buffer finish where the previous build panicked, and 400 renders of the benchmarks page in one task finish where about 35 did before. Gates: `make gates-fast` (372/372), task-arena, task-allocator (both mutants), arena-reclaim (seventeen mutants), tasks-threads, parallel-for, runtime-limits, limits and `seed-libs/mem` mem_test.

- M5: add the macOS x86-64 target by reusing the x86-64 walker, not by writing a second backend. The container is a dynamic Mach-O (`target_macos_x86_64.sd`) with `__PAGEZERO`, `__TEXT`/`__text`, `__DATA`, `__LINKEDIT`, libSystem, `LC_MAIN` and a self-contained SHA-256 ad-hoc signature. Three adaptations are target-specific: (1) Darwin syscall numbers are the Linux service | `0x2000000`, so the entry jumps over a trampoline that maps `read`/`write`/`exit`/`exit_group` and saves the argument registers around the trap, because Darwin returns a second value in `rdx` that the Linux-shaped runtime expects preserved; (2) the walker's `gs` desk becomes a static RIP-relative desk, and the stack-floor guard reads `desk+8`, because Darwin owns `gs`; (3) the image is non-PIE at `0x10000000`/`0x20000000` because the walker emits 32-bit absolute data moves, and the signature uses 4 KiB pages. The slice is the core subset: hello, ints/control/calls, structs, fixed arrays, buffers/`mem_live` and strings (including concat/`bytes`/`str`). Files, sockets, tasks, `syscall()`, `args()` and mmap-backed growth are refused or absent. Gate: `make macos-x86-64-smoke`, which runs natively on Intel and through Rosetta 2 on Apple Silicon; the arm64 and native gates stay green.

- M5 files and sockets: extend the Darwin x86-64 trampoline from read/write/exit to `open`/`close`/`fstat`/`poll` and the TCP socket path (`socket`/`bind`/`listen`/`accept`/`connect`/`sendto`/`setsockopt`/`fcntl`). The translations are the two places the ABIs disagree: `open` flag bits (Linux O_CREAT 0x40/O_TRUNC 0x200/O_APPEND 0x400 vs Darwin 0x200/0x400/0x8, with mode 0644 when the caller passes 0), and `struct stat`, whose `st_size` Darwin keeps at +96 while the runtime reads +48. Sockets differ only in the leading two bytes: Linux stores a 16-bit family at 0, Darwin a 1-byte `sin_len` then the family at 1; port/address/flowinfo stay at the same offsets, so bind/connect rewrite bytes 0..1 in place and leave the rest. `AF_INET6` is 30 on Darwin (10 on Linux) both in `socket` and in the sockaddr, and `SO_REUSEADDR`/`SO_SNDTIMEO`/`SO_RCVTIMEO` and `MSG_NOSIGNAL` take Darwin values. `sendto` is the write path used by `net_try_write`; `poll` is the readiness path. Consumers: the gate's `write_file`/`read_file` round-trip and a two-process TCP ping/pong; `make macos-x86-64-smoke` also runs a signed `lipo` universal hello on Apple Silicon (arm64 translator slice + this x86-64 slice). Tasks, FFI, `read_dir`, `try_read_file_beneath`, UDP and `args()` stay refused. Gate portability: `tests/run_tests_native.sh` now finds `timeout` as `gtimeout` (Homebrew coreutils, probed at the standard prefixes) or runs unbounded, and `tests/lib/macos_seedc.sh` is tracked executable because the seed-libs unit runner executes it directly. Verified with `make macos-arm64-gates` (smoke, 42-case corpus, fs, net, FFI, TLS, 25-package libs) and `make macos-x86-64-smoke` in a clean clone.

- M5 FFI: the x86-64 writer now emits a classic non-lazy `LC_DYLD_INFO_ONLY` bind stream. `SET_DYLIB_ORDINAL_IMM(1)` + `SET_SYMBOL_TRAILING_FLAGS_IMM("_name")` + `SET_TYPE_IMM(POINTER)` + `SET_SEGMENT_AND_OFFSET_ULEB(__DATA, g_ext_got)` + `DO_BIND`, one entry per `extern fn`, placed in `__LINKEDIT` before the code signature. The extern GOT slots were already allocated by the walker, so the existing `call qword [rip+GOT]` needs no codegen change. Only libSystem-backed library names are accepted (`libc.so.6`, `libpthread.so.0`, `libm.so.6`, `libdl.so.2`, `libSystem*`); any other `from "..."` is refused at compile time rather than silently left unbound. The gate calls libSystem `abs` (`extern fn abs(x: int) -> int from "libc.so.6"`), checks `LC_DYLD_INFO_ONLY`, verifies `otool -dyld_info` reports `__DATA ... pointer libSystem _abs`, asserts the result and asserts that a libcrypto extern is refused. Universal coverage in the same gate now extends past `01_hello`: a file round-trip and the single-process loopback socket pattern (the form the arm64 translator gate proves) are compiled for both targets, combined with `lipo`, signed and run. Tasks remain refused: a pthread start routine cannot switch the arena because the Darwin target's desk is a static word (no `gs` base), so thread-local desk support is the prerequisite, not the bind table.

- M5 tasks: the x86-64 target runs `spawn` on libSystem pthreads. Darwin has no user `gs` base, so the Linux `ARCH_SET_GS` desk switch cannot work; instead the entry creates a `pthread_key_t` (`pthread_key_create`), the task start routine calls `pthread_setspecific(key, desk-frame)`, and a `desk_get` helper emitted before the entry returns `pthread_getspecific(key)` or the static desk for the main thread. `desk_get` saves rbx/rdi/rsi/rdx/rcx/r8/r9/r10/r11 around the call and returns in rax, so `emit_desk_load` still changes only the requested register; the call is patched by code offset like the syscall trampoline. Tasks are created with `pthread_create` and detached; `join` waits on the record's finished word. The Linux futex opcode is mapped by the Darwin trampoline: `FUTEX_WAKE_PRIVATE` is a no-op and `FUTEX_WAIT_PRIVATE` calls Darwin `nanosleep` for 1 ms, after which the join re-checks the word. This avoids a hot spin; a condvar/ulock-backed wait is a later refinement. The stack-floor guard is disabled on this target because its floor is per-desk and reading it at every entry would add a `desk_get` call; overflow hits the OS guard page instead of a Seed panic. Bytes-returning tasks are refused at compile time: their arena lives in the pthread stack frame, which does not outlive the join, so the moved buffer would point at a dead desk. `parallel for` is refused too (its task pools assume the Linux frame/desk model; the spawn examples cover the supported shape). The gate adds `25_spawn`, `27_join_implicit`, `35_task_lexical_scope`, a spawn+FFI program (`soma` and an `abs` call inside a task) and a universal spawn binary, and asserts both refusals. Verified with `make macos-x86-64-smoke`, `make macos-arm64-gates` and `make gates-fast` in clean clones.

- M5 corpus: the x86-64 target now runs the shared 293-case corpus through the compiler-owned Mach-O. Two real ABI bugs had to be fixed first. (1) Darwin reports a failed syscall in the carry flag with a positive errno in rax, while the Linux-shaped runtime tests the sign; the trampoline's raw-syscall epilogue now folds CF into `neg rax`, which fixes `try_open`, `try_read_file` and every Result error path (`43_try_open`, `46_io_pair`, `49_try_read_file`, `53_count_lines`, `61_try_out`). (2) Darwin has no `clock_gettime` syscall; the trampoline maps the Linux service to the libSystem function through its GOT slot and translates `CLOCK_MONOTONIC` 1 -> 6 (`82_clock_monotonic`). The stack guard is back on the static desk floor: task stacks sit above it, `stack_overflow` panics again, and the task examples are unaffected. `tests/run_tests_native.sh` learns `SEED_TEST_TARGET=macos-x86-64` (no external codesign; the writer signs), and `tests/macos_x86_64_corpus.sh` plus `make macos-x86-64-corpus`/`macos-x86-64-gates` expose it. Four cases are named as target skips: `26_spawn_buffer` (bytes-returning task arena) and `24_parallel_for`/`28_par_matrix`/`79_parallel_reduce` (`parallel for`). Result in a clean clone: pass=289 fail=0 skip=4, next to `gates-fast` 293/293 and the full arm64 gate set.

- M5 read_dir, args, UDP and accept4: (1) `read_dir` now runs on the Darwin pair `getdirentries64` (344) and `fstatat64` (470). The trampoline keeps the Darwin reclen at +16 but moves the type from +20 to +18 and the name from +21 to +19 in place, so the shared walker steps and reads the Linux layout; `AT_FDCWD` -100 becomes -2 and `st_mode` +4 -> +24 and `st_size` +96 -> +48. (2) `args()` uses the `argc`/`argv` that `LC_MAIN` passes in `rdi`/`rsi`; the entry saves them before the pthread key call and the shared scan reads argv[1]/argv[2] from the saved pointer. (3) UDP: `recvfrom` maps to 29 with a NULL source; Darwin returns EISCONN when a connected UDP socket is given a destination, and the only Seed sendto with a destination is `net_udp_exchange` after connect(), so the trampoline drops it. (4) `accept4` (288) maps to `accept` (30) plus `fcntl(F_SETFD, FD_CLOEXEC)`; `net_accept_wait` uses it. `net_accept_wait_signal` stays refused (Linux signalfd), as do `try_read_file_beneath`, `syscall()`, bytes-returning tasks and `parallel for`. `tests/macos_x86_64_corpus.sh` gains args(), read_dir(), a UDP echo exchange and a net_accept_wait pair on top of the 293-case shared corpus (289 pass, 4 documented skips), and the smoke gate replaces its args/read_dir/UDP refusals with positive cases. Verified with both gates plus `gates-fast` and `macos-arm64-gates`.

- M5 bytes-returning tasks: the task desk moved off the pthread stack into a `TASK_DESK_BYTES` heap block allocated by the spawn site and stored in the task record (`record_base + 8*n`). The start routine loads it into `rbp`, uses `rbp` for every desk field and count word, and keeps the record at `desk+120`; the pthread stack only carries the saved registers and call arguments. The block is arena-allocated and never freed, so the owner pointer in a returned `bytes` value stays valid after the thread exits, which is what `26_spawn_buffer` needs. `tests/run_tests_native.sh` keeps only the three `parallel for` skips; the x86-64 corpus is 290 shared pass, 3 documented skips. The smoke gate's spawn+FFI case still passes, and a bytes-task probe ran five times with `ABCD`/`4`.

- M5 parallel for: the block runner now starts on pthreads. `emit_thread_start` allocates a 64-byte record (the caller frame pointer at +48, the heap desk pointer at +56), publishes it on the per-desk task pool, and calls `pthread_create(&record+40, NULL, stub, record)` + `pthread_detach` instead of mmap/clone. The checker marks `g_use_pthread_tasks` for x86-64 when the AST contains an explicit `spawn` or a `parallel for` (the latter only reaches `g_spawn_list` during codegen, so the node scan is what makes the pthread path and the pthread imports available). The normal task stub loads the heap desk, calls the runner with the caller's frame pointer, and the scope flush joins it. `tests/run_tests_native.sh`'s x86-64 skip list is now empty; `24_parallel_for`, `28_par_matrix` and `79_parallel_reduce` match their goldens (`49/140/0`, `15/120`, `2016/0`), and the corpus is 293/293 (no skips). Refused on x86-64: `try_read_file_beneath`, `net_accept_wait_signal`, `syscall()` and mmap-backed growth.

- M5 self-host: the x86-64 compiler now compiles itself to a byte-identical fixed point. Getting there exposed four runtime bugs that only appeared when the compiler's own workload outgrew the small examples. (1) The entry wrote the stack floor to `desk+8`, which is the arena end; every `end` became a stack address, so the bump allocator walked past `__DATA` into `__LINKEDIT`. The floor now lives in the dedicated `g_desk_ptr_off+8` slot and the guard reads it there. (2) `emit_desk_load` called the pthread-key helper, which returns the desk in `rax`; the arena grow and the task carve both keep a freshly mapped/carved base in `rax` and then stored it as the cursor, so both were corrupted. The helper now pushes/pops `rax` for every non-`rax` target, matching the Linux `gs` load. (3) `mmap` service 9 was unmapped; the trampoline maps it to Darwin 197 and rewrites `MAP_PRIVATE|MAP_ANONYMOUS` 34 -> 0x1002, so growth past 64 MiB works. (4) `fstat` was mapped to 189 (legacy struct stat, `st_size` read as 0) and the grow-to-EOF copy used `rcx=fd` instead of `rcx=r13`; files of 1 page or more were truncated to the fd number of bytes. Now `fstat64` is 339 and the copy uses the byte total. `tests/macos_x86_64_selfhost.sh` + `make macos-x86-64-selfhost` drive seed0 -> gen1 -> gen2 -> gen3, assert gen2 == gen3, and run the self-hosted `01_hello`; the smoke gate also allocates a 100 MB buffer to exercise growth. Result in the current tree: 293/293 corpus, smoke, self-host fixed point. Still refused: `try_read_file_beneath`, `net_accept_wait_signal`, `syscall()`.

- M5 contained reads: Darwin has no openat2, so `try_read_file_beneath` now has a target-specific stub. It validates the relative path before any open (rejecting a leading `/`, any `..` component and empty components) and then opens the root as a directory and each component with `openat` (`O_NOFOLLOW`, plus `O_DIRECTORY` for every non-final component). A symlink anywhere in the chain therefore fails with ELOOP instead of escaping, which is stricter than Linux `RESOLVE_BENEATH` but never leaks. The trampoline maps Linux `openat` 257 to Darwin 463, translates the option bits (including `O_NOFOLLOW` 0x20000 -> 0x100 and `O_CLOEXEC` 0x80000 -> 0x1000000) and rewrites `AT_FDCWD` -100 -> -2. The stub fstat64's the final fd (the trampoline now copies `st_mode` +4 -> +24 as well as `st_size`), requires a regular file no larger than 1 MiB, reads it, closes and returns the shared string descriptor; negative errnos are sign-extended to 64 bits so the Result wrapper takes the Err path. Coverage: the smoke gate and the x86-64 corpus extras read `ok.txt` and `sub/nested.txt` and assert that `../outside`, `/etc/hosts`, a file symlink and a directory symlink are all Err. Verified with `make macos-x86-64-gates`; `net_accept_wait_signal` and `syscall()` remain refused.

- M5 raw syscall(): `cap_syscall` now accepts macOS x86-64. The builtin already keeps the Linux x86-64 number and argument order, so it enters the same BSD trampoline the runtime uses; the trampoline translates the service set it maps (read/write/open/openat/close/fstat/poll/mmap/fcntl, the socket family, clock_gettime, getdents64/fstatat64, futex, exit/exit_group) and returns -ENOSYS for anything else. That keeps portable probes from trapping blindly: they can detect an unsupported service instead of executing an unknown Darwin syscall. The gate opens `examples/01_hello.sd` with `syscall(2, path, O_RDONLY)`, closes the fd with `syscall(3, fd)`, and asserts `syscall(150, ...) == -38`; the program is in both the smoke gate and the x86-64 corpus extras. `net_accept_wait_signal` remains the only refused network form (its signal arm is Linux signalfd).

- M5 signal wait: Darwin has no signalfd, but `net_accept_wait_signal` never called signalfd itself; the shared stub polls the main listener, the control listener and the third descriptor. The third argument is therefore documented as any readable handle: a Linux signalfd, or on Darwin a listener, pipe or kqueue fd the caller feeds. A readable control descriptor or signal handle returns `Err(-1)`, the same contract as Linux. No new service was needed (`poll` 7 -> 230 and the socket family were already mapped); the trampoline now also translates F_SETFL's O_NONBLOCK bit (0x800 -> 0x4) so the listener is actually non-blocking on Darwin. The gate program exercises all three arms in one process: a connection to the listener is accepted and read (`hi`), a connection to the control listener returns `-1`, and a connection to a third listener used as the signal handle returns `-1`. `net_accept_wait_signal` was the last refused file/network surface on macOS x86-64.

- M5 per-thread floor: the x86-64 stack guard compared against the static main-thread floor, so every pthread task panicked at its first call (`spawn`/`parallel for` printed `seedc: stack overflow`). `desk_get` now returns this thread's `{desk, floor}` pair instead of the desk alone: the main thread gets the static pair (desk pointer at +0, floor at +8) and a task gets the pair at `desk+104` (`[0] = desk`, `[8] = floor`), which `pthread_setspecific` stores. `emit_desk_load` loads the desk from the pair's first word, and `emit_floor_guard` calls `desk_get`, compares against the pair's second word and restores the argument-bearing `rax` from `r11`. Tasks therefore panic on their own stack limit and the main thread keeps its 7 MiB guard. Verified on the Intel MacBook (macOS 14.8.9): `24_parallel_for` prints `49/140/0`, `25_spawn` prints `main/45/4950/fim`, the recursion probe still exits 1 with `seedc: stack overflow`, and `make macos-x86-64-smoke` is green including the tasks arm; `make macos-x86-64-selfhost` keeps the three-generation fixed point and Linux `gates-fast` stays green.

- Gates: `tests/surface_exists.sh` carried the same `timeout(1)` portability bug the native runner had. macOS has no `timeout`, so every probe failed with 127 and the fallback that treats an unexpected diagnostic as "the name exists" marked all 69 names known: the main check passed trivially and the invented-name control failed. The script now probes `timeout`/`gtimeout`/Homebrew paths and runs unbounded when none exists, so `make gates-fast-macos` really checks the surface and the control is refused. Also added `make macos-x86-64-intel` (`tests/macos_x86_64_intel_evidence.sh`): it prints host-arch, host-cpu, host-os and the commit before running the x86-64 gate, so a log from the physical Intel Mac proves native execution rather than Rosetta 2.

- 2026-12-09 audit fixes (compiler gate, MMIO window, monolith split). (1) Target-ABI names are gated by import: `import "std.os";` / `"std.isa"` / `"std.bare"` are virtual modules resolved by the parser; the checker (`ck_target_module`) refuses a target name when its module was not imported, with a diagnostic naming the import to add. Enabling is program-wide in this slice (any file's import enables it), names stay unqualified, and a user function shadowing a builtin still wins. The 43-name list in `spec/target-abi.txt` and the checker lists must move together. (2) The boot-time MMIO window `[0x1000,0x5000)` is best-effort on hosted targets: kernels with `mmap_min_addr` above 0x1000 refuse the fixed mapping, and absolute accesses (a program's own mappings, e.g. `seed-libs/sync`) never depended on it, so only bare metal keeps the hard panic (there the window is the contract). This un-breaks `sync`/`channel`/`task` on stock Debian/Ubuntu. Gate: `target_name_no_import` negative case plus the three library tests. (3) `checker.sd` (7.3k lines) and `runtime.sd` (6.2k) were split by job into `ck_*.sd`, `rt_*.sd`, `emit_boot_image.sd`, `ffi_image.sd` and `compile_driver.sd`, imported in the old order from `seedc.sd`; 82 helpers became `pub` where a call crosses the new module boundary. Corpus goldens are byte-identical after the split (gates-fast green).
- 2026-12-09 manifest system libraries and benchmark harness. `[package] system_requires = [...]` in `seed.toml` declares loader SONAMEs a package's binaries need (both manifest parsers accept it as a string list, malformed lists refused); the seed-libs runner SKIPs a package by name when one is absent instead of failing with a loader error, and CI installs the declared libraries. The comparative benchmark harness (`experiments/comparative/`, removed 2026-11-25) was restored in-tree from the pre-split tree and adapted to `tools/seed/seedbuild.sd`; a full 72-row run on the maintainer host passed with all negative controls, while the 2026-12-01 out-of-tree record remains the current baseline until a clean-worktree `--write-doc` run replaces it. The Hugo tree in `seed-lang/site/` was removed by maintainer decision; the canonical site is the workspace-level Seed server in `site/`.

- 2026-12-11 HTTP-layer loop (A6): keep the task-pool HTTP server, adopt the epoll substrate for the edge. The M0 harness in `seed-bench/crypto/load` measured a single-thread epoll echo server written in Seed at about 80k requests/s with 200 concurrent connections, 2,000 idle connections held, and a 1-2 ms probe while 1,000 half-open (slowloris) connections were open; the 100k idle gate still needs a host with a high descriptor limit. The existing HTTP server stays a task pool over blocking accept until the edge replaces it, because the proxy needs per-connection state (an upstream pair, keep-alive in both directions, a drain) and the process model it needs is already proven (N processes, SO_REUSEPORT, socket activation, start-then-stop reload). No language change; the record is `seed-bench/crypto/load.json` and the gate is `make bench-load`.

- 2026-12-12 G1 measured on the reference host (`evolua`, 8 vCPU i7-6700): pure-Seed AES-256-GCM is 16 ms against OpenSSL's 1 ms for the 8 MiB record gate (ratio 0.0625) and X25519 is 919 ms against 62 ms for 2000 scalar multiplications (ratio 0.0675). Both remain below the 0.25 parity threshold, so the parity gate stays open and no C crypto exception is taken (D17): the crypto stays in Seed and the next levers are the byte-helper inliner, the 51-bit representation and record-batched CLMUL, each measured against the corrected OpenSSL baseline. Capacity, not parity, is what M1 needs: 8 MiB of records in 16 ms is about 512 MiB/s of AEAD and 0.46 ms per scalar multiplication, which covers 10k keep-alive requests/s (about 10 MiB/s plus ~100 handshakes/s) with room; the end-to-end 10k measurement is still the gate that has not run. Record: `seed-bench/crypto/gates.json` (host `evolua`), gate `make bench`.

- 2026-12-12 M1 measured end to end: 10,000 keep-alive requests over 8 TLS 1.3 handshakes between the pure-Seed client and the pure-Seed server in 729 ms on `evolua` (13,717 req/s, above the 10k gate) and 566 ms on host `x` (17,667 req/s). The server is one connection at a time, so this is a per-core number, not the capacity ceiling; the N-process model is the scaling answer and is not wired to TLS yet. Record: `seed-bench/tls/m1.json`, gate `make m1-tls-load`.

- 2026-12-13 aggregate return blocks are reclaimed. The allocator puts a 16-byte `{size, state}` header before every payload and the compiler's struct address points at the last field, so a k-word aggregate returned by a call has its state word at `q - 8*k`. The `N_LET` struct path copied the fields and never wrote that word, and `alloc_walk` did not count `N_STRUCTLIT`/`N_VARIANT` as allocating, so the scope scan (which rewinds only over a fully dead range) never reclaimed anything: 32 bytes leaked per iteration (`tests/known_gaps/loop_aggregate_return_arena.sd` showed ~600 MB over 20M turns and an OOM in a task). Fix: (1) `aggret_walk` computes, to a fixpoint, which functions hand the caller a fresh block (`return P{...}`, `return M.X(...)`, or `return f()` where f is one of them); a `return p` hands back a frame address and stays out. (2) the caller saves that address, copies, then marks the state word dead at `q - 8*k`; (3) both allocation walkers treat such a call and a struct/variant literal as allocating, so the enclosing block is armed. Regression: `examples/arena_aggret_loop.sd` (200k turns, `mem_live` delta 0). Measured: the reproducer drops from 624 MB to 448 KB, the buffer+struct loop from 312 MB to 436 KB, corpus 372/372.

- 2026-12-14 clock_monotonic_us: the target-ABI list gains `std.os clock_monotonic_us` (44 -> 45) so QUIC loss-recovery, PTO and pacing timers use a monotonic microsecond clock instead of mixing wall time (`clock_epoch_ms`) with monotonic milliseconds. Consumer: `seed-libs/quic` (`conn.sd`, `quic.sd`) and the HTTP/3 edge; the language budget and safe-builtin count did not move. `spec/target-abi.txt`, `spec/budget.json` and the §10 table in `docs/LANGUAGE.md` move together, with the doc-consistency and concept-budget gates as evidence.

- 2026-12-16 P1: `read(f, n)` and `pid()` enter the core budget as the 28th and 29th safe builtins (27 -> 29, with the cap raised in `spec/budget.json`). `read` is the bounded incremental read the contract had reserved: it borrows the `file` handle, returns up to `n` bytes as a string, returns `""` at EOF, and dies on an I/O error like `read_file`. Its emission reuses the existing `net_read` runtime stub under `g_rt_read` (fd in `rdi`, max in `rsi`, string descriptor out), so no second read loop exists. `pid()` uses the syscall number 39 already mapped by the Linux emitter and the macOS x86-64 trampoline/arm64 translator (Darwin getpid 20), and a new `GetCurrentProcessId` import on Windows (`SVC_GET_CURRENT_PID = 1063`). Both are refused on bare metal by name. Consumers: `seed-libs/fs` temp naming uses `pid()` in the unpredictable suffix, and `tests/compiler/read_handle.sd` exercises `read` on a real file plus EOF. `spec/surface.txt`, `budget.json`, `docs/LANGUAGE.md` §7/§10 and `README.md` move together; `make docs`, `make budget` and the native corpus are the evidence.
