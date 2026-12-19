# Showcase

Projects written in **Seed**, the small systems language in this repository.
Every entry is a real program built with the current `seed-lang` subset and the
[`seed-libs`](https://github.com/aerunti/seed-libs) libraries; each one is also a
consumer that keeps the language and the libraries honest.

The workspace is split on purpose:

```text
seed-lang/   the language: compiler, bootstrap, runtime, spec, target std
seed-libs/   ordinary Seed libraries (text, json, http, crypto, sql, ...)
seed-apps/   consumers that belong to neither
dbmesh/      a standalone application built on Seed + seed-libs
```

The showcase lives here, but the projects live in their own repositories. The
language is an alpha; see [`ROADMAP.md`](ROADMAP.md) and
[`CHANGELOG.md`](CHANGELOG.md) for the current state.

## At a glance

| Project | Repository / path | What it shows |
|---|---|---|
| **Seed toolchain** | this repository | A self-hosted compiler (written in Seed), a C11 bootstrap, the runtime, the spec and the target `std` modules. |
| **seed-libs** | [`aerunti/seed-libs`](https://github.com/aerunti/seed-libs) | The ordinary library set: HTTP/HTTPS, JSON, SQL drivers, crypto, TLS, JWT, X.509, text, fs, CLI, markdown, i18n, ... |
| **DBMesh** | [`aerunti/dbmesh`](https://github.com/aerunti/dbmesh) | A federated data mesh: provider/consumer over SQLite, PostgreSQL, MySQL and MariaDB, with offline writes, grants, outbox, registry, edge, federation and a pg-api-shaped SQL CRUD surface. |
| **nib** | [`aerunti/nib`](https://github.com/aerunti/nib) | A small cross-platform nano-like terminal editor built on the Seed TUI stack: toggleable filesystem sidebar with new/rename/delete, live search, replace-all, Save As, undo/redo, bracket paste, dirty guards, terminal restoration and pure-Seed installers. |
| **Seed website** | workspace `site/` | `seed-lang.com` served in pure Seed: HTTP server, Markdown rendering, templates, i18n and static assets. |
| **sortfield** | [`seed-libs`](https://github.com/aerunti/seed-libs) `sortfield.sd` | A small CLI text tool with recoverable errors and a package layout that stays inside the tree. |
| **Examples / corpus** | `examples/`, `tests/` | The reference programs and the compiler/runtime corpus used by the gates. |

---

## Seed toolchain (this repository)

Seed is implemented in itself. `compiler/` is a compiler written in Seed;
`bootstrap/` is the C11 `seed0` used to build it; `runtime.sd`, the target
backends and `spec/` define what a program can rely on.

- **Targets:** static x86-64 Linux ELF, macOS arm64 and Windows x86-64.
- **Surface:** 23 keywords, 12 type names and 27 safe builtins
  ([`spec/surface.txt`](spec/surface.txt)); target names are tracked separately
  in [`spec/target-abi.txt`](spec/target-abi.txt) and do not enter the budget.
- **Deterministic costs:** no hidden allocation, explicit resources (`file`,
  `resource` structs) and automatic cleanup at scope exit.

Build the compiler and run a program (Linux/macOS):

```sh
bash tools/seedbuild.sh build compiler/seedc.sd --out /tmp/seedc
chmod +x /tmp/seedc
/tmp/seedc examples/01_hello.sd /tmp/hello
```

Windows:

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd `
  --out .\.build\seedc.exe
.\.build\seedc.exe .\examples\01_hello.sd .\hello.exe windows
```

---

## seed-libs

The library set is deliberately a **consumer** of the language: if a library
cannot be written without a feature, that feature is the next compiler slice.
Current packages include:

- **Text and data:** `text`, `json`, `buf`, `markdown`, `template`, `i18n`.
- **Networking:** `net`, `http`, `http_tls`, `web`, `channel`.
- **Databases:** `db`, `sqlite`, `postgres`, `mysql`.
- **Crypto and identity:** `crypto` (SHA-1/256, HMAC, HKDF, AES-GCM, X25519),
  `ed25519`, `ecdsa`, `rsa`, `asn1`, `bignum`, `x509`, `jwt`.
- **CLI and runtime:** `cli`, `fs`, `io`, `log`, `guard`.

Run the library gate:

```sh
git clone https://github.com/aerunti/seed-libs.git libs
cd libs
../seed-lang/.build/seedc run-tests.sd run-tests && ./run-tests
```

---

## DBMesh

DBMesh is a **federated mesh of SQL datasets**: a provider publishes a table or
view over HTTP, consumers sync it into a local database, and a registry
discovers and queries providers. It is not a database, an ORM or a generic SQL
proxy: it publishes declared datasets and declared operations.

Repository: <https://github.com/aerunti/dbmesh>

### What it implements

- **Sources and sinks:** SQLite, PostgreSQL, MySQL and MariaDB.
- **Reading:** signed manifest, schema endpoint, paginated snapshot streamed per
  row with an incremental SHA-256 checksum, CDC change feed, structured query,
  and a restricted read-only SQL endpoint over the published view.
- **Writing:** central-first `POST /v1/operations` with idempotency and
  `expected_version` (`item.create/update/delete/adjust` and
  `<dataset>.create/update/delete`), plus atomic `local-write` (record + outbox
  in one transaction).
- **Offline:** HMAC-SHA256 or Ed25519 grants with allowlists, validity, event
  limits and value limits; outbox with lease, retry/backoff, dead-letter and
  `needs_review`; full offline status set; contingency audit.
- **Registry and edge:** metadata-only registry with crawl, search,
  `trust`/`rank`/`min_trust`; read-only edge placement.
- **Federation:** read-only cross-provider queries with pushdown, equi-joins
  across two or more datasets (`inner`/`left`), `count`/`sum` and `group_by`.
- **Access and safety:** API key or OIDC JWT (HS256/RS256 via PEM, JWKS file or
  remote JWKS URL), row/column policies (`expose_column`,
  `tenant_column`/`tenant_value`), rate limit, CORS, signed manifests, batch
  checksums, structured JSON logs, metrics and configurable alerts.
- **SQL CRUD (pg-api-shaped):** `POST /v1/exec` with `?`/`$n` parameters,
  `/v1/batch`, `/v1/transaction`, interactive sessions with a held connection,
  `/openapi.json`, `/docs`, `/pg/v1/query` and dataset mounts.
- **mTLS:** terminated by the separate `dbmesh-tls-proxy` binary, so the main
  binary stays portable.

### Quick start

```sh
git clone https://github.com/aerunti/seed-libs.git libs
git clone https://github.com/aerunti/dbmesh.git dbmesh
cd dbmesh
seedc src/main.sd out/dbmesh

./out/dbmesh seed /tmp/source.db
cat > /tmp/provider.conf <<'EOF'
kind=sqlite
sqlite=/tmp/source.db
port=18585
token=secret
EOF
./out/dbmesh serve /tmp/provider.conf

# in another terminal
./out/dbmesh sync 18585 /tmp/sink.db secret
./out/dbmesh dump /tmp/sink.db
```

The full matrix (registration, federation, grants, offline writes, SQL CRUD,
mTLS, edge) is documented in the repository's `USAGE.md`, and every feature has
an E2E suite under `tests/` that runs on Linux, Windows and macOS arm64.

---

## nib

[nib](https://github.com/aerunti/nib) (formerly seed-editor) is a small
nano-like full-screen terminal editor and the real consumer of the Seed TUI
stack (`pty`, `tui_input`, `tui_surface`, `tui_layout`, `tui_core`, `tui_widgets`,
`tui_test` and `vtbuf`). It has line-numbered rendering, `Shift` selection,
internal copy/paste, bracketed terminal paste, word and document navigation,
UTF-8 text entry, resize handling, explicit save and terminal restoration on
exit and caught signals. `Ctrl-T` opens a lazily loaded left filesystem sidebar
(`fs_list`/`stat`, folders first, expand/collapse, ascend, open file); in it
`n` creates a file, `m` a folder, `r` renames and `d` deletes a file or empty
folder after confirmation. `Ctrl-W` is live incremental search with
next/previous (`Ctrl-N`/`Ctrl-P`), `Ctrl-R` replaces all, `Ctrl-O` is Save As,
`Ctrl-Z`/`Ctrl-Y` undo/redo, and dirty quit/open use Save/Discard/Cancel
prompts. Saves preserve LF/CRLF and trailing-newline state; NUL files are
refused as binary. Release `v0.6.0` ships Linux, macOS and Windows binaries
plus pure-Seed installers (`tools/install.sd`).

```sh
git clone https://github.com/aerunti/nib.git nib
# inside a Seed workspace with sibling seed-lang and seed-libs checkouts:
cd nib
../../seed-lang/.build/seedc src/main.sd build/nib
./build/nib notes.txt
# or install the latest release:
../../seed-lang/.build/seedc tools/install.sd build/nib-install && ./build/nib-install
```

`tests/editor_test.sd` exercises the editing model deterministically,
`tests/pty_test.sd` drives the real binary through a PTY (save, terminal
restore, `SIGTERM`/`SIGABRT`, sidebar flow), `tests/conpty_test.sd` covers the
same sidebar flow on Windows ConPTY, and `tests/install_test.sd` covers the
offline installer flow.

---

## Seed website

`seed-lang.com` is served by a Seed program, not a static generator: the page
pipeline reads Markdown docs, renders them with the `markdown` library, fills the
chrome through `template`, localizes UI strings from a JSON catalog with `i18n`
and serves content, assets, `robots.txt` and a sitemap through `http`. TLS is
terminated by the operator's reverse proxy.

- Server: workspace `site/src/main.sd`.
- Build/run entry point: workspace `site/build.sh [PORT]`.

---

## sortfield

A small CLI consumer that sorts the lines of a file by their N-th
space-separated field:

```text
sortfield [--field N] FILE
```

It exists to exercise `text`, `cli` and `fs` together, with recoverable errors
instead of panics, and to prove that a package can live inside the library tree
without reaching outside it. Source: `seed-libs/sortfield.sd`.

---

## Examples and corpus

- `examples/*.sd` are the learning programs referenced by the language guide
  (hello, fib, structs, scope, file I/O, unsafe MMIO, imports, arrays, strings,
  references, moves, leaks, copies, control flow).
- `tests/` is the compiler and runtime corpus used by the gates; it is not an
  application, but it is the executable definition of the tested subset.

---

## Adding a project

A project belongs in this showcase when it:

1. is written in Seed and builds with a released `seed-lang` toolchain;
2. uses `seed-libs` rather than vendoring a private copy of the libraries;
3. does not add a name to `spec/surface.txt` or `spec/target-abi.txt`;
4. ships a reproducible build command and at least a smoke test.

Open a pull request against `aerunti/seed-lang` that adds a row to the table and
a short section, with the repository URL, the build command and what the project
demonstrates.
