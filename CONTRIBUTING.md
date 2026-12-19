# Contributing to seed-lang

Thanks for helping with Seed. This repository is the language, compiler,
bootstrap, runtime, specification and target `std` surface. The sibling
[`seed-libs`](https://github.com/aerunti/seed-libs) repository holds ordinary
libraries.

**Contribution license.** Every contribution is offered under the
[MIT License](LICENSE). By submitting code, tests, documentation, a patch or any
other material, you confirm that you have the right to license it under MIT.
You keep your copyright; no separate CLA is used. See [Licensing](#licensing)
for the sign-off and third-party rules.

Seed is an **alpha**. The implementation is intentionally narrower than the
language contract. Read [README.md](README.md),
[docs/LANGUAGE.md](docs/LANGUAGE.md), [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md),
[docs/PLATFORMS.md](docs/PLATFORMS.md), [docs/DECISIONS.md](docs/DECISIONS.md)
and [ROADMAP.md](ROADMAP.md) before changing behavior.

## Design rules

The project is deliberately small. A change is judged by what it removes as
much as by what it adds.

- Safe code has automatic scope cleanup. There is no GC and no manual `free`.
- `ref` borrows only for a call. Raw memory, MMIO and FFI require `unsafe`.
- The core has no traits or inheritance. Generics are monomorphized and
  closures capture by value without escaping (`docs/LANGUAGE.md` §4.1).
- A new language feature needs a real consumer, a concept-budget cost, semantic
  tests and a decision record. "It would be nice" is not a consumer.
- Measure before growing. Performance claims need the command, host, toolchain,
  outputs, time and RSS.
- A target is supported only when the compiler, runtime, `seed-libs` packages,
  installation and a real consumer pass. Emitting an image is not support.

Open an issue before working on a language change, a new target, a new builtin,
a change to the surface budget, or anything that changes the memory model. For
small fixes, a pull request is enough.

## Development setup

The reference target is **Linux x86-64**. Windows x86-64 is a **supported
subset (beta)** and uses PowerShell 7 only. macOS arm64 and macOS x86-64 are
native subsets; see [docs/PLATFORMS.md](docs/PLATFORMS.md) and
[PORT_MACOS_ARM64.md](PORT_MACOS_ARM64.md).

Required tools are listed in [REQUIREMENTS.md](REQUIREMENTS.md). The required
build path does not use Python.

### Linux and macOS

```sh
make -C bootstrap seed0
make gates-smoke
make gates-fast
make gates-broad
make gates             # broad + cold chain + compiler + self-host + seedbuild
make docs budget
make install-check
make libs              # optional: needs ../seed-libs
```

The macOS native gates are documented in
[docs/PLATFORMS.md](docs/PLATFORMS.md); the x86-64 smoke test is
`make macos-x86-64-smoke`.

### Windows

Git Bash, MSYS2 and GNU make are **not** part of the Windows path.

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd `
  --out .\.build\seedc.exe --cache .\.build\seed-cache
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
```

See [docs/WINDOWS_POWERSHELL.md](docs/WINDOWS_POWERSHELL.md) and
[docs/WINDOWS_SUPPORT.md](docs/WINDOWS_SUPPORT.md) for the supported subset.

## Making a change

1. Branch from `main`. Keep one logical change per branch and pull request.
2. Prefer small commits. Use the existing style:
   `type(scope): imperative summary`, for example
   `fix(macos): report stack overflow and gate the OpenSSL client`.
   Common types: `feat`, `fix`, `test`, `docs`, `refactor`, `chore`.
3. Add or update tests. A semantic change needs a positive case and a negative
   case; an important refusal or optimization needs a mutation control.
4. Keep bootstrap, fixed-point and generated-output invariants. If an emitted
   image changes intentionally, re-anchor the goldens and say why.
5. Update the small set of current documents. `make docs budget` must agree
   with `spec/grammar.ebnf`, `spec/budget.json`, `spec/surface.txt` and the
   language reference.
6. Do not commit build artifacts, caches, binaries or generated sources. The
   `.gitignore` and `REBUILD_ROADMAP.md` record the artifact policy.
7. Do not add Python to a required build or test path.
8. If a change affects cost, record the measurement. Do not infer a wall-time
   gain from instruction counts alone.

Run the narrowest gate while iterating, then `make gates` before calling a
compiler change complete. On Windows, run `.build\seed_gates.exe --check-instructions`; on macOS, run the
native gates named in `docs/PLATFORMS.md`.

## Pull requests

A pull request should answer:

- What changes, and why?
- Which consumer or failing case drives it?
- Which platforms did you run, with which commands and results?
- What are the compatibility, memory-model, ABI and performance risks?
- Which docs, tests and spec files changed?

Use the pull-request template. A maintainer may ask you to split a large change,
add a negative case, or provide a measurement before merging. Review is about
the contract and the evidence, not about the size of the contributor's
reputation.

Do not force-push a branch after review has started unless a maintainer asks;
it makes review comments hard to follow. Rebase on `main` when needed, and keep
the final branch history readable.

## Style

- Follow the surrounding Seed style: two-space indentation, explicit types at
  API boundaries, and comments that explain **why**.
- Keep compiler module order stable. `compiler/codegen.sd` imports its parts in
  source order; adding or reordering a part needs the bootstrap and LIR gates.
- Prefer a small, focused change over a broad cleanup in the same pull request.
- Avoid dead code and commented-out experiments. Put maintained experiments
  under `tests/` and say whether they are maintained.

## Licensing

As stated above, all contributions are offered under the [MIT
License](LICENSE). We do not use a separate CLA. Sign off commits with
`git commit -s` to record the Developer Certificate of Origin.

Do not paste code from another project unless its license is compatible with
MIT and the source is credited in the pull request. Do not add vendored
binaries. If you cannot license the material under MIT, do not submit it.

## Code of conduct

Participation is covered by [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). Report
unacceptable behavior privately to the maintainers.

## Security

Do not open a public issue for a vulnerability. Follow
[SECURITY.md](SECURITY.md) and use a private report.

## AI-assisted contributions

AI tools are allowed. The human submitter remains responsible for the change,
its tests and its license provenance. If a contribution is substantially
generated by an AI tool, say so in the pull request and verify the result
against the gates rather than assuming it is correct.

## Questions

Open an issue for a bug or a concrete proposal. For a design question, include
the consumer, the concept cost, the platforms affected and the tests you expect.
A question without a consumer is still welcome, but it may be recorded as an
open question rather than accepted as a slice.

## Scripting standard: Seed, not `.sh`/`.py`

This repository follows the workspace standard in `../AGENTS.md` and
`../COLLABORATING.md`: **avoid `.sh` and `.py` scripts**. Write tools,
fixtures and test glue as Seed `.sd` scripts using `seed`/`seedc` and
`seed-libs` (`process`, `fs`, `text`, `json`, `testkit`, ...). Do not add new
`.sh`/`.py` files; convert existing ones when touching them and update all
callers and documentation. Only `seed-lang/tools/install.sh` is a bootstrap
exception; legacy `seed-bench/devtime/` scratch is outside the migration.
Rationale: portability across supported targets and exercising Seed itself in
more real scenarios. Avoid replacing scripts with wrappers around `/bin/sh -c`
or `python3 -c`; use argv-structured `process` APIs.
