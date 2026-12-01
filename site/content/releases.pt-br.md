---
title: "Releases"
description: "Baixe o toolchain atual do Seed e verifique os checksums."
weight: 40
---

{{< release-table >}}

## O que vem no arquivo

Cada arquivo contém o wrapper `seed`, `lib/seed/seedc` (ou `seedc.exe`), o
interpretador de estágio-0, `share/seed/docs`, `share/seed/examples` e
`share/seed/spec`. O compilador reporta `seed 0.1.3-alpha`; o registro do
release guarda o commit e o resultado do smoke `hello, world`.

## Verificar

```sh
sha256sum -c SHA256SUMS
```

```powershell
Get-FileHash .\seed-0.1.3-alpha-windows-x86_64.zip -Algorithm SHA256
```

Os artefatos são **não assinados** no alpha. O SmartScreen do Windows pode
avisar; o instalador recusa uma instalação para toda a máquina até que um
certificado Authenticode confiável seja configurado. Veja
[assinatura de código](/pt-br/signing/).

## Changelog

Veja o [CHANGELOG.md](https://github.com/aerunti/seed-lang/blob/main/CHANGELOG.md)
para as notas e limitações conhecidas.
