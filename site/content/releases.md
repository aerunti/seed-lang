---
title: "Releases"
description: "Download the current Seed toolchain and verify its checksums."
weight: 40
---

{{< release-table >}}

## What is in the archive

Each archive contains the `seed` wrapper, `lib/seed/seedc` (or `seedc.exe`),
the stage-0 interpreter, `share/seed/docs`, `share/seed/examples` and
`share/seed/spec`. The compiler reports `seed 0.1.2-alpha`; the release
record captures the commit and the `hello, world` smoke result.

## Verify

```sh
sha256sum -c SHA256SUMS
```

```powershell
Get-FileHash .\seed-0.1.2-alpha-windows-x86_64.zip -Algorithm SHA256
```

The artifacts are **unsigned** in the alpha. Windows SmartScreen may warn; the
installer refuses a machine-wide install until a trusted Authenticode
certificate is configured. See [code signing](/signing/).

## Changelog

See [CHANGELOG.md](https://github.com/aerunti/seed-lang/blob/main/CHANGELOG.md)
for the release notes and known limitations.
