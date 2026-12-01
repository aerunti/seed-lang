---
title: "Documentation"
description: "The Seed language guide, tools, platforms and specification."
weight: 20
---

The canonical documentation is maintained in the
[`seed-lang` repository](https://github.com/aerunti/seed-lang/tree/main/docs).
The site links to the same files so there is one source of truth; the pages
here add the quickstarts and release-specific notes.

## Start here

- [Start Here](https://github.com/aerunti/seed-lang/blob/main/docs/START_HERE.md):
  the six program shapes, the memory rule, containers, `Result`/`Option` and
  the compiler refusals.
- [Windows quickstart](/docs/windows/): release install without a C compiler,
  the from-source MinGW path, projects, libraries and troubleshooting.
- [Install](/install/): Linux and Windows downloads and checksums.

## Reference

- [Language guide](https://github.com/aerunti/seed-lang/blob/main/docs/LANGUAGE.md):
  syntax, types, ownership and builtins.
- [Tools](https://github.com/aerunti/seed-lang/blob/main/docs/TOOLS.md):
  `seed new`, `check`, `build`, `run`, `test`, `pkg`, and `seed.toml`.
- [Platforms](https://github.com/aerunti/seed-lang/blob/main/docs/PLATFORMS.md):
  target matrix, support levels and CI roles.
- [Shared libraries](https://github.com/aerunti/seed-lang/blob/main/docs/SHARED_LIBS_PLAN.md):
  versioned `.so`/dylib/DLL, the store and the static exception.
- [Building](https://github.com/aerunti/seed-lang/blob/main/BUILDING.md):
  bootstrap, gates and reference measurements.
- [Specification](https://github.com/aerunti/seed-lang/tree/main/spec):
  grammar, surface and the budget table.

## Status

Seed is alpha. Linux x86-64 is the reference target; Windows x86-64 is a
supported subset (beta); macOS arm64 is a tested slice. The
[roadmap](https://github.com/aerunti/seed-lang/blob/main/ROADMAP.md) lists what
is operational, what is a tested foundation and what is next.
