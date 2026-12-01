---
title: "Code signing"
description: "How Seed Windows artifacts are signed, and how to verify them."
weight: 60
---

The `0.1.2-alpha` Windows artifacts are **unsigned**. Windows shows an
unknown publisher and SmartScreen may warn. The installer also refuses a
machine-wide (`/ALLUSERS`) install until the setup has a valid, trusted
Authenticode signature; a per-user install is allowed.

This is a deliberate alpha state, not a missing verification step for the
download itself. Every release publishes a SHA-256 for each archive:

```powershell
Get-FileHash .\seed-0.1.2-alpha-windows-x86_64.zip -Algorithm SHA256
```

Compare it with `SHA256SUMS` from the same release.

## Verification when a signed release exists

```powershell
Get-AuthenticodeSignature .\seed-0.1.2-alpha-windows-x86_64\lib\seed\seedc.exe
signtool verify /pa /all .\seed-0.1.2-alpha-setup.exe
```

A trusted signature reports `Status = Valid`; a tampered file reports
`HashMismatch` and must be discarded. The signature covers the compressed
payload of the installer, so a changed setup cannot pass the installer
preflight.

## Publisher and policy

The production certificate is a company identity for Aerun, not a
self-signed test certificate. The options and the application process are
documented in
[`docs/CODE_SIGNING.md`](https://github.com/aerunti/seed-lang/blob/main/docs/CODE_SIGNING.md).
The free route for open source is SignPath Foundation; it issues the
certificate to the foundation, so the publisher name is “SignPath Foundation”.
Until a production certificate is configured, release pages state `signing:
unsigned`.

## Machine-wide installs

The generated installer checks its own signature before copying files:

- `Valid` (trusted chain): allowed, including `/ALLUSERS`;
- `NotSigned` or an untrusted signer: per-user only;
- `HashMismatch` or unreadable: refused for every scope.

This is why a self-signed development build can be installed per user but not
for all users.
