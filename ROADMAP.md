# Roadmap

This roadmap is for **Seed Core**. Other Seed projects are references for
possible directions; their plans, milestones and completion estimates do not
set this project's scope or status.

Seed Core is an alpha targeting x86-64 Linux programs, static by default. The
order below optimizes for a language people can learn, use for real work and
trust. It
prioritizes a coherent language and compiler before ecosystem breadth, then
validates the result with users before expanding targets and product areas.

## Priority order

### 1. Keep the language contract and compiler trustworthy

Keep the documented language, compiler, bootstrap compiler and tested subset
in agreement. Close safety and memory gaps before adding syntax or semantics:
ownership, borrows, nested values, resources, task boundaries, and explicit
failure limits. Preserve reproducible evidence for diagnostics, runtime
behavior and generated code.

**Acceptance:** `make docs`, positive and negative native cases, mutation
controls, compiler/bootstrap parity and the relevant memory gates pass. New
language features need a real consumer and a regression case.

### 2. Make the everyday development workflow dependable

The installed `seed` command now supports `new`, `init`, `check`, `build`,
`run`, `test` and local dependency commands under `pkg`; the single-file form
remains supported. The next work is to harden and teach that workflow: clear
errors, predictable exits, lock changes, cache behavior, installation and
first-project instructions. Keep manifests, command behavior and documentation
in sync. Local path dependencies are the current boundary; registry,
publication and workspaces are later decisions.

**Acceptance:** the installed-tool workflow passes from a clean temporary
prefix and fresh project, including invalid manifests, lock drift, missing
imports, failed programs and repeat builds. The user guide works without
requiring knowledge of the compiler repository internals.

### 3. Build a small, useful library base

Select libraries by real project needs and dependency fan-in. Current consumer
evidence selects `text`, `cli` and `fs` as the starter set: the `sortfield`
program uses all three for text processing, argument parsing and recoverable
file I/O. `scan` is a specialized view-based library; `json` remains
experimental while its parsing and error contract mature. Expand the starter
set only when a real consumer needs another package. Prefer a small set with
stable interfaces and end-to-end examples over many thin packages. Use actual
consumers to identify language or runtime gaps; do not add core features to
avoid a library-level design choice.

**Acceptance:** each promoted library has documented behavior, focused tests,
an installed-project consumer and a clear statement of platform support. The
current consumer evidence is `make libs` in a checkout with the optional
`../seed-libs`; it runs each package test and builds/checks/tests/runs
`sortfield` through the installed `seed` CLI. The current support statement is
static x86-64 Linux.

### 4. Establish a release contract and learn from users

Before inviting external users, define the alpha compatibility policy,
installation and upgrade expectations, known limitations, and how regressions
will be handled. Run a small onboarding pilot with people who did not build the
compiler. Record whether they can install Seed, complete a useful project, find
answers in the docs and report actionable failures. Fix the observed blockers
before broadening the audience.

**Acceptance:** a fresh-machine walkthrough succeeds using published
instructions; compiler and install gates are repeatable; no known release-
blocking correctness or data-loss defects remain; pilot findings have owners
and dispositions.

### 5. Expand platforms against demonstrated demand

Keep Linux x86-64 as the reference target; Windows x86-64 remains supported.
The accepted order is macOS arm64, macOS x86-64, Linux arm64, Android and iOS;
WebAssembly remains a candidate. Define each target's ABI, runtime, library
support, installation and CI gates as one vertical slice. Do not claim general
portability from a compiler-only smoke test.

The target matrix, CI topology, signing policy and `seed-libs` port plan are in
[docs/PLATFORMS.md](docs/PLATFORMS.md). macOS desktop must build without Xcode;
iOS is a macOS-plus-Xcode slice. Linux is the build farm, the Mac mini is the
Apple arm64 signing/iOS gate, and the Intel MacBook validates x86-64.

**Acceptance:** a documented target matrix, clean builds, runtime and library
tests, installation, and a real consumer all pass for the selected target.

Shared Seed libraries, versioned source/binary stores and the static exception
are planned separately in
[docs/SHARED_LIBS_PLAN.md](docs/SHARED_LIBS_PLAN.md). The plan is not scheduled
until its phase 0 contract is accepted.

### 6. Use applications and specialized tooling as validation

Maintain one or two small reference projects that exercise the supported
language and libraries. Larger directions—GUI, games, mobile, server stacks,
AI tooling or native model inference—are optional product tracks. Start one
when there is a user or concrete use case, and let it expose gaps in the core;
do not make it a prerequisite for a useful general-purpose language.

**Acceptance:** each reference project can be built and tested through the
documented installed workflow, with its dependencies and platform limits
visible.

The optional web stack is a vertical slice under this priority, not a new core
language commitment. `seed-libs/net` provides IPv4/IPv6 parsing, bounded DNS A
and AAAA lookup through caller-selected or system-configured resolvers. System
nameservers preserve `/etc/resolv.conf` order across both address families. The
Core UDP exchange sends one datagram and limits its
response and receive time. `net_try_write` now exposes socket write failures and
partial writes as `Result`; the HTTP library loops until the full message is
sent. `seed-libs/http` parses bounded `Content-Length` and chunked HTTP/1.x
bodies, builds responses, and serves one exact-path text route or static text
files beneath a root directory per accepted connection, with a bounded
exact-path route table. A one-shot HTTP GET client for numeric IPv4 addresses
and a bounded same-host HTML crawler are also available. `http_get_host`
resolves through an explicit resolver and `http_get` uses system-configured
IPv4 and IPv6 nameservers.

The web stack's next support sequence is:

1. **Dual stack:** IPv6 parsing/formatting, explicit IPv6 TCP/UDP loopback
   sockets, A/AAAA queries over either resolver family and bounded CNAME
   following are implemented. A local UDP integration now checks A/AAAA
   decoding, CNAME following and loop bounds, plus QR, question-name,
   oversized-label and looping-compression-pointer validation; it also
   resolves an IPv6-only HTTP test host and fetches a close-delimited response.
   Still add a tagged IP value, broaden client
   fallback coverage and exercise system resolver behavior against varied
   configurations. DNS transaction IDs use kernel `getrandom`; connected UDP
   sockets limit replies to the selected resolver. Continue adversarial packet
   testing for malformed compression pointers and oversized records.
2. **System resolver behavior:** parse IPv4 and IPv6 nameservers and resolver
   options from system configuration, apply `search`, `domain`, and `ndots`
   candidate ordering, plus configured timeout/retry policy, are implemented
   for Linux `/etc/resolv.conf`. System lookup also reads `/etc/hosts` and
   follows `files`/`dns` order from `nsswitch.conf`; other NSS modules and
   action clauses remain unsupported. Still support and document resolver
   sources beyond Linux files. Keep explicit-resolver APIs for deterministic
   applications and tests.
3. **Reliable HTTP transport:** partial writes, recoverable write errors,
  monotonic total write deadlines (30-second defaults, configurable server
  deadlines), and chunked request/response decoding, bounded URL parsing, same-origin redirect
  limits, a fixed 10-second TCP connect timeout, and configurable socket I/O
  timeouts are implemented. Static file serving now resolves beneath a root
  with Linux `openat2` (Linux 5.6+) and rejects non-regular files and files over
  1 MiB before reading. HTTP response readers also support close-delimited
  bodies and wait for EOF before returning them; responses with explicit
  `Content-Length` or chunked framing remain strict. The route server can now
  process bounded sequential HTTP/1.1 requests, plus HTTP/1.0 keep-alive when
  requested, on one connection and honors `Connection: close`; pipelining
  remains unsupported.
  `http_serve_routes_pool` now owns a listener, accepts a finite number of
  connections and caps in-flight connection tasks at a caller-selected limit
  (1..64). When full, it stops accepting until a task completes, so excess
  clients wait in the kernel backlog. Route configuration is copied through a
  bounded 1 MiB encoding; every accepted socket is closed and all tasks are
  joined before return. The compiler supports statement-form `spawn` with
  scoped task marks, pending counts and join-last; task functions cannot mutate
  that shared pool. `task_join_any(mark)` reaps whichever task finishes first
  using swap-remove, so a slow newest connection no longer causes
  head-of-line blocking. It sleeps for 1 ms between scans, keeping the accept
  loop from consuming a core while all workers wait on network I/O. These
  finite-connection APIs remain bounded per-connection task dispatch. The
  controlled-shutdown APIs additionally use a fixed set of reusable accept
  workers with duplicated listener handles and supervisor recycling. Client
  disconnects and request socket errors are isolated to
  their workers; the HTTPS pool validates credentials before it starts and a
  bad client handshake or reset client does not stop later accepts. TLS setup
  ignores SIGPIPE process-wide so OpenSSL write failures stay connection-local.
  The server drives
  SSL_accept nonblockingly under one 10-second monotonic handshake deadline,
  including slow-drip peers. Request bodies retain their separate total
  deadline. Slow-reader integration tests verify total write deadlines for
  HTTP and HTTPS. HTTP and HTTPS parser regressions now exercise the exact 1 MiB
  `Content-Length` boundary and reject 1 MiB + 1; more large chunked-message
  coverage remains. HTTP and HTTPS readers enforce a total header/body
  deadline and route servers return 408 for expired requests;
  integration tests cover slow headers, slow bodies and idle keep-alive
  expiration. The `*_pool_with_limits` HTTP and HTTPS APIs let callers set
  requests per connection and a 1..600,000 ms deadline; the shorter APIs keep
  defaults of 100 requests and 30 seconds. The `*_pool_with_limits_stats`
  variants report accepted connections, completed client handlers, isolated
  worker failures and server-level errors. HTTP and HTTPS also expose
  controlled-stop pool APIs: a second listener provides the stop signal, both
  listeners close on stop, and accepted workers drain before stats return. The
  shutdown listener must stay on loopback or a trusted administrative network.
  Integration coverage verifies an in-flight request completes after the stop
  signal for both HTTP and TLS; each path holds one partial request while the
  other worker serves two complete connections, then drains the in-flight
  request. Repeated integration runs pass with the same aggregate counters.
  Listener polling, nonblocking task readiness and signal handling are
  Linux-specific. Deterministic HTTP and HTTPS supervisor tests force invalid-
  listener EINVAL and descriptor-exhaustion EMFILE failures during listener
  duplication, then verify cleanup. The HTTPS pool also rejects mismatched
  credentials before accepting clients. Broader repeatable failure injection
  remains future production work.
  The chunk decoder appends into a bounded `Buf` instead of repeatedly copying
  the decoded prefix, and chunk-size extension scans stay within the current
  line to keep 16,384 one-byte chunks linear; a parser regression covers that
  case. The HTTP route-pool integration
  also sends a TCP reset after the HTTP worker consumes partial headers,
  checks one isolated client failure in the stats, and confirms later clients
  complete. TLS coverage resets a partial ClientHello during handshake, then
  confirms the server continues accepting later clients.
  The controlled HTTP supervisor has a deterministic accept-error test: it
  receives data on a connected socket supplied as a listener, observes EINVAL,
  reports the server error, and exits instead of hanging.
4. **HTTPS:** an optional OpenSSL 3 client now builds dynamically while
   preserving Seed's static default. IPv4 and IPv6 GET paths require TLS 1.2 or
   newer, system trust roots, hostname validation and DNS-only SNI; they accept
   an additional PEM CA bundle. URL requests follow bounded same-origin
   redirects. HTTPS route serving loads a certificate chain and PEM key; it
   supports bounded HTTP/1.1 keep-alive and HTTP/1.0 keep-alive requests on a
   single TLS connection, plus bounded sequential and pooled listener loops.
   The HTTPS pool caps tasks at 64, applies accept backpressure at the caller's
   worker limit, reaps any completed worker, and joins all accepted TLS workers
   before returning.
   Pipelining is not supported. FFI programs now start spawned tasks with pthreads, which
   provide isolated libc thread-local storage. Integration tests run two
   verified OpenSSL clients concurrently inside Seed tasks. Local
   coverage checks IPv4/IPv6 clients, verified server requests, trusted and
   untrusted issuers, hostname mismatch, redirect
   loops, cross-origin redirect rejection and expired certificates. HTTPS
   close-delimited bodies require a clean TLS `close_notify`, so abrupt TLS EOF
   remains an error. Server tests also reject plaintext handshakes and a
   certificate/key mismatch, then verify later accepts still work; the client
   rejects an abrupt TLS EOF. The TLS server also rejects malformed chunk
  framing and returns 408 when a slow header or body exceeds its total request
  deadline. HTTP and HTTPS integration tests also confirm an idle keep-alive
  request expires with 408 and closes the connection. An
   installed-tool consumer gate now
   resolves, installs, verifies, checks, and builds a local HTTPS project, then
   exercises its client and server over IPv4 and IPv6 loopback against a local
   CA when IPv6 loopback is available.
   Verification cannot be disabled on clients.
5. **Consumer gate:** the installed HTTPS vertical slice resolves, installs,
   verifies, checks and builds a local project, then tests client and server
   traffic over IPv4 and IPv6 loopback against a local CA. Extend it to
   IPv6-only environments and repeatable failure injection before broadening
   the support claim; document system dependencies and limits.

For a production-oriented web release, finish these in order:

1. **Measure and tune reusable workers:** the controlled-shutdown HTTP and
   HTTPS APIs now run fixed sets of reusable accept workers with bounded
   recycling, backpressure through the kernel listener, completion-aware
   reaping, and in-flight drain. Measure thread churn and throughput against
   the finite per-connection pool before changing defaults.
2. **Close protocol and resource gaps:** HTTP disconnect and TLS handshake
   failures are now isolated per client. Expand adversarial tests for large and
   malformed messages, inject accept/read/write/TLS failures deterministically,
   and verify cleanup and connection reuse over IPv4 and IPv6.
3. **Prove consumer behavior:** exercise installed projects with IPv6-only
   resolution, unavailable DNS, refused and reset connections, bad TLS
   certificates, slow peers, and server shutdown. An isolated HTTP client
   test now forces DNS A to return NXDOMAIN and AAAA to return `::1`, then
   verifies `http_get` reaches the IPv6-only server. The full suite, including the IPv6-only test, passed 37/37 in Void Linux and
   Ubuntu 24.04.5 under QEMU/KVM, spanning kernels 7.2.15 and 6.8.0 and two
   glibc/OpenSSL combinations. Ubuntu rootless userspace passed the prior
   33-test suite; its nested namespace restrictions skip the isolated resolver
   case. The README records these boundaries; expand the matrix to more
   distributions and kernels before broadening the support claim.

Treat this as a production candidate only after the bounded concurrency and
failure-path gates pass on the documented support matrix. HTTP/2, HTTP/3,
QUIC, proxies and browser JavaScript remain separate scope decisions.

This sequence targets practical HTTP/1.1 client/server support. HTTP/2, HTTP/3,
QUIC, proxies and browser JavaScript remain separate scope decisions. Keep the
static executable contract unless a consumer case justifies changing it; TLS
provider evaluation must compare static-link feasibility, distribution
requirements, maintenance burden and certificate validation behavior.

## Active focus

1. Maintain language/compiler agreement and close safety or memory defects.
2. Harden the installed project workflow and make onboarding instructions
   accurate.
3. Stabilize `text`, `cli` and `fs` as the starter set through the
   `sortfield` installed-project consumer; keep `scan` specialized and `json`
   experimental until their contracts are ready.
4. Keep the web track experimental until its bounded worker pool, adversarial
   failure-path coverage and supported-platform consumer matrix are complete.

Platform expansion and larger application tracks remain behind these items.
Performance work continues where measurements identify a user-visible gap;
benchmark ranking is not a roadmap objective by itself.

## Working rules

- Attribute each limitation to language design, compiler, backend/runtime,
  library or tool before choosing a fix.
- Require correctness evidence for semantic changes and matching outputs for
  performance claims.
- Freeze public behavior before a release or user cohort; avoid changing the
  contract mid-pilot.
- Keep the smallest useful tool and library surface. Add broader package
  resolution, editor services or platform support only for a demonstrated
  consumer.
- Treat self-hosting as compiler evidence and a maintenance tool, not as a
  substitute for user workflows or semantic tests.

## Composition track

The composition work is specified in
[`docs/COMPOSITION_SPEC.md`](docs/COMPOSITION_SPEC.md) and sequenced in
[`docs/COMPOSITION_ROADMAP.md`](docs/COMPOSITION_ROADMAP.md). It covers
`bytes`/nested containers, element lvalues, target imports and qualified names,
non-capturing function references, `sort_by` and the library migration.

It runs on `feat/composition-foundations` and is **not** part of the release
contract until each milestone gate passes. The current checkouts remain the
reference until then; a feature that does not remove a measured workaround is
reverted rather than promoted.

## Commands

- `make gates-fast` — routine compiler, safety and tooling gates.
- `make gates` — fast gates plus compiler, self-host and build-chain checks.
- `make install-check` — installed compiler and project workflow.
- `make seed-deps` — dependency lock and store checks.

See [DEVELOPMENT](docs/DEVELOPMENT.md) for gate details,
[TOOLS](docs/TOOLS.md) for the user workflow and
[BENCHMARKS](docs/BENCHMARKS.md) for measurement methods and records.
