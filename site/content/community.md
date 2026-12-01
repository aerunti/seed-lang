---
title: "Community"
description: "Contribute to Seed: source, issues, DCO, code of conduct and security."
weight: 50
---

Seed is developed in the open under the MIT license. Contributions use the
Developer Certificate of Origin (DCO): sign off each commit with `git commit
-s`; there is no separate CLA.

## Repositories

- Compiler, runtime, spec and docs:
  [aerunti/seed-lang](https://github.com/aerunti/seed-lang)
- Libraries:
  [aerunti/seed-libs](https://github.com/aerunti/seed-libs)
- Issues and feature requests:
  [seed-lang issues](https://github.com/aerunti/seed-lang/issues)

## Before you send a change

- Read [`CONTRIBUTING.md`](https://github.com/aerunti/seed-lang/blob/main/CONTRIBUTING.md)
  and the design constraints in the README.
- Keep the surface small: a new feature needs a real consumer, tests and a
  measurement.
- Run the gates that match the change: `make gates-fast` on Linux/macOS,
  `tests/gates.ps1` on Windows, `make docs` for documentation.
- Sign off every commit (`git commit -s`).

## Policies

- [Code of conduct](https://github.com/aerunti/seed-lang/blob/main/CODE_OF_CONDUCT.md)
- [Security policy](https://github.com/aerunti/seed-lang/blob/main/SECURITY.md)
- [License (MIT)](https://github.com/aerunti/seed-lang/blob/main/LICENSE)
- [Code signing policy](/signing/)

## Roadmap

The [roadmap](https://github.com/aerunti/seed-lang/blob/main/ROADMAP.md) lists
the current priorities and the evidence required before a target is called
supported. The alpha does not imply production readiness.
