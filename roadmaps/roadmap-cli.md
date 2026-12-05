# CLI roadmap — `seed-libs/cli` on the current language

Status: planned, demand-driven · Baseline: `0.1.5-alpha` · Depends on
`text`, `fs`, `cli` in `seed-libs` and the process primitives exposed by the
runtime/FFI boundary.

The old CLI roadmap described a mature Grove stack (Clap replacement,
completion, config, prompts, streaming processes, man pages, i18n) built on
generics, traits and callbacks. The current language has none of those. This
version reimplements the useful product in a smaller shape: a schema, a parser,
help/version, completion, config precedence and safe process execution, with
dispatch by stable handler IDs instead of closures.

## Objective

Make a real Seed CLI easy to write without repeating argv parsing, help
formatting, exit-code policy and child-process plumbing. The target is a small,
auditable base used by the repository's own tools and one reference app — not a
framework that competes with every CLI library.

## Current baseline

- `args()`/argument access exists at the runtime boundary; examples show file
  and network CLIs.
- `seed-libs/cli` is the starter package; its current surface is small.
- `print`, file I/O, `Result`/`Option`, `match`, `List`, `Map`, `Buf` and
  `spawn` are the available tools.
- There is no registry-dependent CLI product and no function-value dispatch
  requirement; a handler-ID table works with the current language.

## Package boundary

| Package | Responsibility |
|---|---|
| `cli` | command/option/positional schema, tokenization, validation, help, version, handler-ID dispatch |
| `cli_completion` | bash/zsh/fish output derived from the same schema (optional first cut) |
| `cli_config` | `default < config < env < flag` precedence for known keys (optional) |
| `command` | structured argv execution, capture, timeout, cwd, environment overlay |
| `terminal` | TTY detection, width, `NO_COLOR`, color mode, stdout/stderr policy |

Packages are separate because a program may need parsing without process
execution, or process execution without config.

## Gates

### CLI0 — Contract

- Define exit codes: `0` success, `1` runtime error, `2` usage error, `126`
  found-not-executable, `127` not-found, `124` timeout.
- Define output rules: results to stdout; diagnostics, progress and errors to
  stderr; `--quiet`/`--verbose` semantics.
- Define limits: max commands, options, positionals, token length and total
  argv bytes.
- Define the handler model: integer IDs, a user-owned dispatch function, no
  closures or dynamic function values required.
- Define the failure contract for allocation and malformed UTF-8.

**Exit:** the contract is in `seed-libs/cli/README.md`; a stub compiles on
Linux.

### CLI1 — Schema and parser

- Register commands, aliases, boolean/string/integer options, defaults,
  required flags and choice validation.
- Support `--name=value`, `--name value`, `-n value`, `--`, repeated flags and
  interspersed operands as documented.
- Reject unknown commands/options, missing values, duplicate non-repeatable
  options and invalid choices with exit `2`.
- Parse without allocation in the token scanner; own only what the schema
  requires.

**Exit:** deterministic argv tests cover every accepted/rejected form; a
fuzzed input does not panic.

### CLI2 — Help and version

- Generate usage, option descriptions, command list and per-command help from
  the registered schema.
- Respect a caller-selected width; wrap deterministically.
- `--help`/`-h` and `--version`/`-V` exit `0`; unknown usage exits `2`.
- No help text is stored separately from the schema.

**Exit:** golden help output for a reference app; changing a schema changes the
help.

### CLI3 — Dispatch and app lifecycle

- One `cli_run` path performs tokenization, command lookup, validation and
  handler dispatch.
- The handler receives parsed values without reparsing argv.
- Nested subcommands use a flat command table with parent IDs; lookup walks the
  path.
- A reference app (`seed-cli-demo`) uses the stack end to end.

**Exit:** the app builds, runs and tests through the installed workflow.

### CLI4 — Safe process execution

- `command_run_args` runs an executable without a shell.
- Capture stdout/stderr with a bounded limit; return status.
- Timeout kills the child and reports `124`; cwd and a child-only environment
  overlay are supported.
- A shell-string form remains an explicit escape hatch, not the default.
- Descriptor leaks and partial reads have tests.

**Exit:** tests cover missing command, non-zero exit, large output, timeout,
cwd, environment set/replace/remove and cleanup.

### CLI5 — Completion and config (optional)

Only with a real consumer.

- Completion derives bash/zsh/fish from the same schema; nested commands,
  choices and already-present non-repeatable flags are handled; shell escaping
  is tested.
- Config loads TOML/YAML/dotenv for known keys; precedence is
  `default < file < env < flag`; source reporting is available in verbose mode.
- No second schema and no app-specific parser.

**Exit:** one example app demonstrates completion and config; no official app
duplicates the parser.

### CLI6 — Test harness and cookbook

- A `cli_test`-style helper (or test pattern) drives argv deterministically,
  captures stdout/stderr and asserts exit codes without a real terminal.
- The cookbook contains minimal, subcommand, config, completion, prompt and
  process examples that compile with the release.
- Official tools use the stack where applicable.

**Exit:** two apps use the shared tests; cookbook examples are in CI.

### CLI7 — Hardening

- 10k randomized argv inputs without panic.
- Bounded schema capacity and overflow errors without mutation.
- Stress `command` with hundreds of short-lived children and repeated
  timeouts.
- Terminal detection and `NO_COLOR` behavior tested with fake descriptors.

**Exit:** the stress suite completes within the CI budget; every discovered
panic becomes a regression.

## Non-goals

- POSIX parser perfection in the first cut.
- Macros, code generation or closures for dispatch.
- A full TUI; prompts remain a small linear layer (see `roadmap-tui.md`).
- Man-page generation and i18n until a real consumer asks.
- A package registry or network-dependent CLI behavior.

## Risks

| Risk | Mitigation |
|---|---|
| Framework grows before a real app | One reference app; gates add only what it needs |
| Parser and completion drift | One schema; completion is a projection |
| Handler model fights the language | Integer IDs + user dispatch; no closures required |
| Process execution hides unsafe details | Structured argv, bounded buffers, explicit shell escape |
| Help becomes prettier than validation | Help gate after parser gate |
