---
title: "Showcase"
description: "Projects built in Seed: the self-hosted compiler, the libraries, a federated data mesh and the site itself."
weight: 25
---

Seed is a language with a small surface, but it is not a toy. Everything on
this page is built with the current toolchain and the
[`seed-libs`](https://github.com/aerunti/seed-libs) packages. Each project is
also a consumer: it uses the compiler for real work and exposes the gaps that
matter.

## Projects at a glance

| Project | Repository | What it shows |
|---|---|---|
| **DBMesh** | [`aerunti/dbmesh`](https://github.com/aerunti/dbmesh) | A federated data mesh over SQLite, PostgreSQL, MySQL and MariaDB, with offline writes, grants and a pg-api-shaped SQL CRUD surface. |
| **seed-libs** | [`aerunti/seed-libs`](https://github.com/aerunti/seed-libs) | The shared library set: HTTP/TLS, JSON, SQL drivers, crypto, JWT, X.509, text, filesystem, CLI and more. |
| **Seed toolchain** | [`aerunti/seed-lang`](https://github.com/aerunti/seed-lang) | A self-hosted compiler written in Seed, a C11 bootstrap, the runtime, the specification and the target `std` modules. |
| **seed-lang.com** | [`site/`](https://github.com/aerunti/seed-lang/tree/main/site) | This site: Hugo content generated from the canonical repository docs, with a generated library catalog and search-friendly `llms.txt`. |
| **sortfield** | [`seed-libs/sortfield.sd`](https://github.com/aerunti/seed-libs/blob/main/sortfield.sd) | A small CLI that sorts the lines of a file by field, with recoverable errors and a package layout that stays inside the tree. |
| **Examples and tests** | [`examples/`](https://github.com/aerunti/seed-lang/tree/main/examples), [`tests/`](https://github.com/aerunti/seed-lang/tree/main/tests) | The learning programs and the executable corpus used by the gates. |

## DBMesh

[DBMesh](https://github.com/aerunti/dbmesh) is the largest application built on
Seed. It is a federated mesh of SQL datasets: a provider publishes a table or a
view over HTTP, consumers sync it into a local database, and a registry
discovers and queries providers. It is not a database, an ORM or a generic SQL
proxy; it publishes declared datasets and declared operations.

It runs on **SQLite, PostgreSQL, MySQL and MariaDB** and covers:

- signed manifests, schema discovery and a paginated snapshot streamed per row
  with an incremental SHA-256 checksum;
- a CDC change feed, structured queries and a restricted read-only SQL endpoint
  over the published view;
- central-first writes with idempotency and `expected_version`, plus atomic
  `local-write` (record and outbox in one transaction);
- offline grants (HMAC-SHA256 or Ed25519) with allowlists, validity, event and
  value limits, an outbox with lease/retry/dead-letter, `needs_review` and
  contingency audit;
- a metadata registry, read-only edge placement and federation across two or
  more datasets with pushdown, equi-joins, `count`/`sum` and `group_by`;
- API key or OIDC JWT access (HS256/RS256, PEM, JWKS file or remote JWKS URL),
  row/column policies, rate limiting, CORS, structured JSON logs, metrics and
  configurable alerts;
- a pg-api-shaped SQL CRUD surface: `POST /v1/exec` with `?`/`$n` parameters,
  `/v1/batch`, `/v1/transaction`, interactive sessions with a held connection,
  `/openapi.json`, `/docs`, `/pg/v1/query` and dataset mounts.

```sh
git clone https://github.com/aerunti/seed-libs.git libs
git clone https://github.com/aerunti/dbmesh.git dbmesh
cd dbmesh
seedc src/main.sd out/dbmesh
```

The repository documents the full matrix in `USAGE.md`, and every feature has
an end-to-end suite under `tests/` that runs on Linux, Windows and macOS arm64.

## seed-libs

The libraries are deliberately a consumer of the language: if a package cannot
be written without a feature, that feature becomes the next compiler slice.
Current packages include:

- **Text and data:** `text`, `json`, `buf`, `markdown`, `template`, `i18n`.
- **Networking:** `net`, `http`, `http_tls`, `web`, `channel`.
- **Databases:** `db`, `sqlite`, `postgres`, `mysql`.
- **Crypto and identity:** `crypto`, `ed25519`, `ecdsa`, `rsa`, `asn1`,
  `bignum`, `x509`, `jwt`.
- **CLI and runtime:** `cli`, `fs`, `io`, `log`, `guard`.

The package catalog on the [Libraries](/libs/) page is generated from
`catalog.json` and each package's `seed.toml`, so the compatibility matrix is
part of the build rather than a promise in prose.

## The toolchain and this site

The compiler is written in Seed and bootstraps from a small C11 stage-0. The
targets are static x86-64 Linux ELF, macOS arm64 and Windows x86-64. The
surface is measured: 23 keywords, 12 type names and 25 safe builtins, tracked in
the repository's `spec/`.

This site is part of the showcase too. The pages under [Docs](/docs/) are
generated from the canonical Markdown in the repository, the library catalog is
generated from `seed-libs`, and the build runs an internal link gate before a
release is published.

## Add your project

A project belongs here when it:

1. is written in Seed and builds with a released toolchain;
2. uses `seed-libs` instead of vendoring a private copy;
3. does not add a name to `spec/surface.txt` or `spec/target-abi.txt`;
4. ships a reproducible build command and at least a smoke test.

The repository keeps the same list in
[`SHOWCASE.md`](https://github.com/aerunti/seed-lang/blob/main/SHOWCASE.md).
Open a pull request that adds a row to the table and a short section.
