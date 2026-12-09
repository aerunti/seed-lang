# Native SSH roadmap — `wsh` on current Seed

Status: conditional · Baseline: `0.1.5-alpha` · Depends on `seed-libs/net`,
`crypto`, `bignum`, `asn1`, `x509`, `fs`, `text` and the runtime target ABI.

The old SSH roadmap described a mature `std-ssh` plus `wsh` implementation with
channels, forwarding, agents and a large package inventory. This version
reimplements a narrow, auditable SSHv2 client on the current language and
libraries. Protocol, packet codec, key exchange, authentication and key parsing
stay in Seed; only OS services (sockets, DNS, clocks, entropy, files, terminal)
cross the runtime/FFI boundary.

## Objective

Deliver a client that can connect, verify the host, authenticate, execute a
command and stream its output, then add an interactive PTY shell. It must fail
closed on malformed, oversized, reordered, downgraded or unauthenticated data.

## Initial scope (version 1)

- SSH protocol 2, client only, one connection and one session channel per
  client object.
- Command execution before interactive shell.
- Compression `none`.
- Strict `known_hosts`; explicit `accept-new`, never silent trust-on-first-use.
- Narrow algorithm set:
  - KEX `curve25519-sha256`;
  - host key and user key `ssh-ed25519`;
  - cipher `chacha20-poly1305@openssh.com`;
  - KEX hash SHA-256, Ed25519 signature hash SHA-512;
  - `ext-info-c` and strict KEX.
- Password authentication only when explicitly selected and no key/agent
  identity succeeded.

## Non-goals (version 1)

SSHv1, server/`sshd`, SFTP/SCP, port forwarding, jump hosts, X11, agent
forwarding, GSSAPI, FIDO, certificates, PKCS#11, RSA/DSA/ECDSA/NIST KEX,
SHA-1, CBC, unauth encrypted transport, `ssh_config` parity, post-quantum KEX.

## Current baseline and gaps

| Area | Current state | Gap |
|---|---|---|
| `net` | IPv4/IPv6 TCP/UDP, listeners, DNS A/AAAA, timeouts, `net_try_read/write`, `net_accept_wait`; Linux-specific poll/signal paths | Nonblocking queued writes, general cancellation, IPv6 listeners on every target |
| `crypto` | Seed AES/CTR/GCM, SHA-256/512, HMAC, random; x86 intrinsics with fallbacks | Verify ChaCha20-Poly1305, X25519 and Ed25519 primitives; add constant-time review |
| `bignum`/`rsa`/`ecdsa`/`x509`/`asn1` | Available for key/certificate parsing where applicable | SSH key formats and Ed25519 encoding need their own tested codec |
| `fs`/`text` | Bounded file reads, path handling | Strict permissions and atomic known_hosts update |
| Terminal | No raw-mode/PTY package yet | `roadmap-tui.md` TUI1 or a dedicated terminal substrate |

If a primitive is missing, the gate is blocked; it is not replaced by a
third-party SSH library.

## Gates

### SSH0 — Contract and limits

- Freeze packet sizes, name-list/string limits, channel window, queue caps,
  timeout policy and error taxonomy.
- Define secret ownership: private scalars, derived keys, one-time keys and
  passwords are nominal owners that cannot be cloned as ordinary `bytes`.
- Define diagnostics redaction and the `wsh` exit-code contract (`2` local
  usage/config, `255` connection/auth/protocol, `0..254` remote status).
- Build a deterministic frame corpus and a negative corpus.

**Exit:** the contract is reviewed; malformed-length and unknown-message tests
exist before network code.

### SSH1 — Crypto substrate

- Verify/implement SHA-256/512, HMAC, ChaCha20-Poly1305, X25519, Ed25519 and
  the SSH wire encodings.
- Constant-time rules for secret-dependent branches, tables and comparisons.
- Test vectors from the specifications and independent implementations.
- Zeroize/cleanup on all error paths; no secret in normal logs.

**Exit:** vector suite passes; a fault-injected allocation failure never
releases plaintext.

### SSH2 — Wire codec and transport state machine

- SSH identification exchange, binary packet protocol, padding, sequence
  numbers, rekey thresholds.
- Explicit states: version, KEX, encrypted transport, service, auth,
  connection; illegal transitions fail closed.
- Bound every peer-controlled size before allocation.

**Exit:** a local mock peer drives state transitions and negative cases; no
network required.

### SSH3 — Key exchange and host verification

- Curve25519 KEX, strict KEX extension, key derivation.
- Verify the host key before any user secret is sent.
- Parse `known_hosts`; changed/revoked key is always an error; `accept-new`
  writes atomically with restrictive permissions.

**Exit:** loopback test against OpenSSH negotiates the narrow profile and rejects
a wrong host key before auth.

### SSH4 — User authentication

- Ed25519 key file (including encrypted OpenSSH container where supported),
  SSH agent over a Unix socket, and password from a no-echo terminal.
- Three bounded passphrase attempts in interactive mode; batch mode refuses
  prompts.
- No secret in argv, environment, config or history.

**Exit:** key, agent and password paths pass against a local OpenSSH server;
wrong credentials fail without leaking material.

### SSH5 — Command execution

- Open a session, `exec`, stream stdin/stdout/stderr, report exit status and
  signal.
- Exact I/O and partial-write handling; cancellation and keepalive.
- Remote arguments are transmitted as an exec string without local shell
  evaluation.

**Exit:** redirected stdin, large output, non-zero status and SIGTERM cases
pass; no local shell interpolation.

### SSH6 — Interactive shell and PTY

- Request a PTY with dimensions, enter raw mode, forward window resize and
  signals, restore the local terminal on every exit path.
- Escape handling; suspend/resume; remote channel close.
- Keep the terminal substrate in the TUI/terminal package, not in SSH.

**Exit:** a real OpenSSH PTY session proves input, resize, SIGINT, restore and
normal exit; SIGKILL is documented as unrestorable.

### SSH7 — Hardening and `wsh` product gate

- Loopback interoperability matrix across supported OpenSSH versions.
- Malformed/hostile peer tests: oversized packets, reorder, bad tag, rekey
  storm, slow drip.
- Resource bounds, deadline propagation and descriptor cleanup.
- `wsh` help, completion, reference, example config, install/uninstall.
- Documentation states preview vs stable; no gate is called closed on partial
  evidence.

**Exit:** `wsh` performs strict Curve25519/Ed25519/ChaCha20-Poly1305 login and
command execution against a loopback server; PTY and failure matrix pass; the
release note lists the supported subset.

## Explicit deferrals

- Forwarding (`-L`, `-R`, `-D`), jump hosts and connection multiplexing.
- Server mode, SFTP/SCP, X11, agent forwarding, certificates, GSSAPI.
- `ssh_config` beyond a documented bounded subset.
- AES-GCM transport and RSA/ECDSA algorithms if a real target rejects the
  narrow profile.

## Risks

| Risk | Mitigation |
|---|---|
| Crypto side channel | Constant-time review and vectors; no table lookups on secrets |
| Missing Ed25519/X25519 | Block the gate; do not delegate the protocol to libssh |
| Host-key policy bypass | Verify before auth; changed key is fatal |
| Terminal broken after SIGTERM | TUI session restore + PTY tests |
| Scope creep into OpenSSH parity | Version-1 non-goals are normative |
| Streaming deadlocks | Bounded queues, nonblocking writes, explicit cancellation |
