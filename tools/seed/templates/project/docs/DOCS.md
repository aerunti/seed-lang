# Documentation standard

## Code comments

- `///` documents the next top-level item: `fn`, `struct`, `enum`, `resource`,
  `const` or `let`.
- `//!` documents the module and goes at the top of the file.
- Markdown is allowed inside both.
- Document every `pub` item, every struct field and every enum variant.

### Required sections

| Item | Sections |
|---|---|
| function with parameters | `# Arguments` |
| function with a non-void return | `# Returns` |
| function returning `Result`/`Option` | `# Errors` |
| `unsafe fn` | `# Safety` |
| resource, or move/ownership that is not obvious | `# Ownership` |
| non-trivial algorithm | `# Complexity` |
| deprecated item | `@deprecated X.Y.Z: name the replacement` |

### Links and examples

Link API items by name in square brackets and backticks:

```text
[`add`] [`Point`] [`module::add`]
```

Link guides with normal Markdown: `[the PRD](../docs/PRD.md)`.
- Examples use a fenced `sd` block and must be real code, not pseudocode.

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

## Generate the site

```sh
seed doc                  # writes build/doc
seed doc --check          # validates docs, sections, links and guides
seed doc --check --strict # warnings are errors; use before a tag
seed doc --out docs/html  # publish the generated site
seed doc --open           # generate and open index.html
```

`seed doc` compiles `tools/seed_doc.sd` on demand with the Seed toolchain; the
output is deterministic and works offline.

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

## Rules

- API facts live in `///`; product/why/roadmap live in the `.md` guides.
- Do not duplicate signatures in `SPECS.md`; link to the generated API.
- Run `seed doc --check` before every commit that changes code docs or guides.
- Run `seed doc --check --strict` before creating a tag.
