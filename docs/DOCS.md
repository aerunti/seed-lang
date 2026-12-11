# Code documentation and `seed doc`

Project documentation has two sources:

- **`///` and `//!` comments** in Seed source: the API contract (arguments,
  returns, errors, ownership, examples).
- **Markdown guides**: in this repository `README.md`, `ROADMAP.md`,
  `CHANGELOG.md` and `docs/DECISIONS.md`; a project created by `seed new`
  also gets `docs/{PRD,SPECS,ROADMAP,CHANGELOG,DECISIONS,RELEASE}.md`.
  They carry product, architecture, history and process.

`seed doc` combines both into a static HTML site and validates the contract.
The generator is `tools/seed_doc.sd`, compiled on demand by `seed doc`; the
generated site is deterministic and works offline.

## Comments in code

- `///` documents the next top-level item: `fn`, `struct`, `enum`, `resource`,
  `const` or `let`.
- `//!` documents the module and goes at the top of the file.
- Markdown is allowed inside both.
- Document every `pub` item, every struct field and every enum variant.

Required sections:

| Item | Sections |
|---|---|
| function with parameters | `# Arguments` |
| function with a non-void return | `# Returns` |
| function returning `Result`/`Option` | `# Errors` |
| `unsafe fn` | `# Safety` |
| resource, or non-obvious move/ownership | `# Ownership` |
| non-trivial algorithm | `# Complexity` |
| deprecated item | `@deprecated X.Y.Z: name the replacement` |

Link API items by name in square brackets and backticks:

```text
[`add`] [`Point`] [`module::add`]
```

Link guides with normal Markdown (`[PRD](PRD.md)`). Examples use a fenced `sd`
block and must be real code.

```sd
/// Adds two integers.
///
/// # Arguments
/// - `a`: left operand.
/// - `b`: right operand.
///
/// # Returns
/// The sum.
pub fn add(a: int, b: int) -> int {
  return a + b;
}
```

## Commands

```sh
seed doc                  # writes build/doc
seed doc --check          # validates docs, sections, links and guides
seed doc --check --strict # warnings become errors; use before a tag
seed doc --out docs/html  # publish the generated site
seed doc --open           # generate and open index.html
```

`seed doc` fails on a public item without documentation, a broken `.md` link,
a missing guide, or (with `--strict`) a missing required section, an unknown
intra-doc link or an undocumented member.

## Output

```
build/doc/index.html          landing: summary, guides, API index, search
build/doc/api/<module>.html   items with stable anchors (#fn-add, #struct-Point)
build/doc/guide/<name>.html   rendered Markdown guides
build/doc/search-index.json   client-side search data
build/doc/static/doc.css|js   offline assets
```

`docs/html/` is a generated artifact. Publish it from CI or a release job; do
not edit it by hand. Commit it only for a release, with the generated banner.

## Division of responsibility

- Keep **API facts** in `///`: signature, errors, ownership, examples.
- Keep **why/users/metrics** in the PRD, **architecture and cross-cutting
  behavior** in the SPECS, and **history** in the CHANGELOG.
- Do not copy signatures into the guides; link to the generated API instead.
- Run `seed doc --check` before every commit that changes code docs or guides,
  and `seed doc --check --strict` before creating a tag.
