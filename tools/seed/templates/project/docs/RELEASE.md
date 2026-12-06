# Release checklist

A tag is a promise. Do not create one until every item below is true.

## 1. Code and tests

- [ ] `seed check` passes.
- [ ] `seed build` produces the artifact from a clean tree.
- [ ] `seed test` passes (unit and case tests).
- [ ] The e2e suite passes; record the command and the result.
- [ ] No skipped tests or known-gap cases that affect the release.
- [ ] `seed.lock` is committed and resolves from a clean checkout.

## 2. Documentation

- [ ] `README.md` matches the behavior.
- [ ] `docs/PRD.md` goals and metrics are current.
- [ ] `docs/SPECS.md` interfaces, errors and compatibility are current.
- [ ] `docs/ROADMAP.md` marks what shipped.
- [ ] `docs/CHANGELOG.md` has a dated `[X.Y.Z]` section.
- [ ] `docs/DECISIONS.md` records decisions made since the last tag.
- [ ] `seed doc --check --strict` passes for code docs and guides.
- [ ] `AGENTS.md` workflow still matches the repository.

## 3. Version and compatibility

- [ ] `seed.toml` version equals the tag (`vX.Y.Z`).
- [ ] Breaking changes are documented with a migration path.
- [ ] Deprecations have a removal version.
- [ ] API/schema/format changes have compatibility notes.

## 4. Security and supply chain

- [ ] No secrets or credentials in the tree or history.
- [ ] Dependencies reviewed; lockfile updated intentionally.
- [ ] Threat model/security notes updated if the surface changed.

## 5. Release

- [ ] Tag created from a reviewed, clean commit (prefer signed).
- [ ] Release notes generated from the changelog.
- [ ] Artifacts/checksums published where applicable.
- [ ] Rollback plan and owner documented.

## 6. After the tag

- [ ] Post-release smoke check.
- [ ] Close the milestone and update the roadmap.
- [ ] Open the next `Unreleased` section.
