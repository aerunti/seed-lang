---
title: "Assinatura de código"
description: "Como os artefatos Windows do Seed são assinados e como verificá-los."
weight: 60
---

Os artefatos Windows do `0.1.3-alpha` são **não assinados**. O Windows mostra
um publicador desconhecido e o SmartScreen pode avisar. O instalador também
recusa uma instalação para toda a máquina (`/ALLUSERS`) até que o setup tenha
uma assinatura Authenticode válida e confiável; uma instalação por usuário é
permitida.

Esse é o estado alpha deliberado, não uma etapa de verificação ausente no
download. Cada release publica um SHA-256 para cada arquivo:

```powershell
Get-FileHash .\seed-0.1.3-alpha-windows-x86_64.zip -Algorithm SHA256
```

Compare com o `SHA256SUMS` do mesmo release.

## Verificação quando houver release assinado

```powershell
Get-AuthenticodeSignature .\seed-0.1.3-alpha-windows-x86_64\lib\seed\seedc.exe
signtool verify /pa /all .\seed-0.1.3-alpha-setup.exe
```

Uma assinatura confiável reporta `Status = Valid`; um arquivo adulterado reporta
`HashMismatch` e deve ser descartado. A assinatura cobre o payload comprimido do
instalador, então um setup alterado não passa pelo preflight.

## Publicador e política

O certificado de produção é uma identidade da empresa Aerun, não um certificado
de teste autoassinado. As opções e o processo estão em
[`docs/CODE_SIGNING.md`](https://github.com/aerunti/seed-lang/blob/main/docs/CODE_SIGNING.md).
A rota gratuita para open source é a SignPath Foundation; o certificado é emitido
para a fundação, então o publicador é “SignPath Foundation”. Até um certificado
de produção ser configurado, as páginas de release mostram `signing: unsigned`.

## Instalação para toda a máquina

O instalador gerado verifica a própria assinatura antes de copiar arquivos:

- `Valid` (cadeia confiável): permitido, inclusive `/ALLUSERS`;
- `NotSigned` ou assinante não confiável: somente por usuário;
- `HashMismatch` ou ilegível: recusado em qualquer escopo.

É por isso que um build de desenvolvimento autoassinado pode ser instalado por
usuário, mas não para todos os usuários.
