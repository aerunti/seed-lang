# @NAME@

> Status: early development.

@NAME@ is a Seed project. Replace this paragraph with the product
summary; the source of truth is [docs/PRD.md](docs/PRD.md).

## Quickstart

```sh
seed check
seed build
seed run
seed test
```

`seed check` type-checks, `seed build` publishes `build/<package>`,
`seed run` executes it, and `seed test` runs `tests/*.sd` and `tests/<case>/`.

## Layout

```
seed.toml        package name, version and dependencies
seed.lock        resolved dependency lock (commit it)
src/main.sd      program entry point
tests/           unit tests (simple files) and case tests
docs/            PRD, specs, roadmap, changelog, decisions, release checklist
```

## Documentation

- [docs/PRD.md](docs/PRD.md) — product requirements
- [docs/SPECS.md](docs/SPECS.md) — technical specification
- [docs/ROADMAP.md](docs/ROADMAP.md) — roadmap and milestones
- [docs/CHANGELOG.md](docs/CHANGELOG.md) — changes by version
- [docs/DECISIONS.md](docs/DECISIONS.md) — architecture decisions
- [docs/DOCS.md](docs/DOCS.md) — code documentation standard
- [docs/RELEASE.md](docs/RELEASE.md) — pre-tag checklist

Agents must read [AGENTS.md](AGENTS.md) first.

## Tests

```sh
seed test
```

Add a `tests/<name>.sd` file for a simple test (exit 0 passes) or a
`tests/<name>/` directory with `test.sd`, `args`, `mode` and `expected.*` for
a case test. See the Seed `docs/TESTING.md`.

## License

Add a license before distributing this project.
