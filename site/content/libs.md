---
title: "Libraries"
description: "The seed-libs packages, and how to use one in a project."
weight: 30
---

The libraries live in a separate MIT repository,
[`seed-libs`](https://github.com/aerunti/seed-libs). They are ordinary Seed
source: one self-contained file per package, every function prefixed, with
tests and a platform contract. The current tree has 25 packages, including
`text`, `cli`, `fs`, `json`, `http`, `tls`, `crypto`, `x509`, `markdown` and
`task`.

## Use a package in a single file

A single-file build resolves imports relative to the importing file, so a
sibling checkout works:

```sd
import "../seed-libs/text/src/text.sd";

fn main() {
  let lines = text_lines("a\nb\n");
  print(len(lines));
}
```

## Use a package in a project

A `seed build` project keeps imports inside the project. Vendor the package
under `src/deps` and declare it in `seed.toml`:

```sh
mkdir -p src/deps
cp -R ../seed-libs/text src/deps/text
```

```toml
[dependencies]
text = "src/deps/text"
```

```sd
import "deps/text/src/text.sd";

fn main() {
  print(text_trim("  hello  "));
}
```

Then:

```sh
seed pkg resolve
seed pkg install
seed build
seed run
```

There is no registry, no `seed pkg add` and no version solver yet; the lock
file records the local path and content hashes. See
[TOOLS.md](https://github.com/aerunti/seed-lang/blob/main/docs/TOOLS.md#dependencies)
for the current rules.

## Platform status

Most packages are tested on Linux x86-64; the Windows runner reports 17
passing packages plus `sortfield`, with `tls`, `rsa`, `ecdsa` and `log` opt-in
because of current compiler/runtime gaps. The library tree does not claim more
than the compiler it runs on. The exact matrix and test commands are in the
[`seed-libs` README](https://github.com/aerunti/seed-libs#readme).
