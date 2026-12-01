# Windows code signing

Status: the signing pipeline is implemented (`tools/seed_pack.ps1 -Sign`,
`tools/release_windows.ps1`, `tests/pack.ps1`, `tests/release.ps1`); the
production credential is the remaining external dependency. This page records
how to obtain one, with emphasis on the free open-source route.

## What "production certificate" means

An Authenticode code-signing certificate (X.509, Code Signing EKU) whose chain
ends in a root trusted by Windows, with the private key kept in hardware or a
cloud HSM. It proves the publisher and the integrity of the `.exe`/`.dll`/setup.
A timestamp (RFC 3161) keeps signatures valid after the certificate expires.

The certificate created by `New-SelfSignedCertificate` in the gates is a
throwaway: it exercises the pipeline but is not trusted on other machines.
Without a production certificate Windows shows "Unknown publisher", SmartScreen
warns, and the installer policy refuses `/ALLUSERS` (which requires `Valid`).

## Free route: SignPath Foundation

[SignPath Foundation](https://signpath.org) provides free code signing to
qualifying open-source projects. Signing happens on SignPath's HSM through
their GitHub Action or API; the project never holds a private key.

Important: the certificate is issued to **SignPath Foundation**, so the
publisher shown by Windows is "SignPath Foundation", not the project author.
Every release needs a manual approval. SignPath keeps the keys and enforces
that the binary comes from the project's public build.

### Eligibility (from the Foundation terms)

- OSI-approved license, without commercial dual-licensing, for all components.
- No proprietary/non-open-source component (system libraries excepted).
- Actively maintained, already released in the form to be signed, and
  documented on the download page.
- No malware, unwanted programs or hacking tools; respect privacy and provide
  uninstallation.
- Multi-factor authentication for every team member, and explicit roles:
  authors, reviewers, approvers (one approver per signing request).
- A **Code signing policy** section on the project home/release page with the
  exact phrase and team roles (template below).
- Artifact metadata restricted: product name and version consistent across the
  signed files. Seed PE images already carry `ProductName`, `FileVersion` and
  `ProductVersion` in VERSIONINFO.
- Builds must be verifiable from public source in CI.

SignPath also requires "a certain verifiable reputation". A brand-new
repository with no releases or users may be deferred until the project has a
public release history.

### Roles and MFA

SignPath asks for a named team with three responsibilities. One person may
hold more than one role, but the policy must say who does what:

| Role | Responsibility | In a small Seed team |
|---|---|---|
| **Authors** | write access to the repository; may change source without an additional review | the maintainer(s) with push rights |
| **Reviewers** | review every change proposed by someone without commit access (pull requests) | the same maintainers, or a second reviewer |
| **Approvers** | approve each signing request and take responsibility for that release | the owner; stronger with a second maintainer |

MFA is mandatory for every team member on **both** SignPath and the source
repository (GitHub). The reason is account takeover: an attacker who controls
a maintainer account could otherwise submit and approve a malicious build
under the foundation's certificate.

- GitHub: enable 2FA in *Settings → Password and authentication* (TOTP app,
  passkey or security key), store the recovery codes, and enforce 2FA in the
  organization if one is used.
- SignPath: enable MFA on each account and invite only the team members who
  need a role.
- Per release, an approver signs in to SignPath, checks the source revision and
  the artifact hashes of the request, and approves it. CI cannot approve a
  request automatically; that manual step is deliberate.

With a single maintainer, all three roles can point to the same account, but
separation of duties is only real with a second approver. People who only open
pull requests without write access do not need a role, but their changes still
need review.

### Application checklist for this repository

1. **Publish a release** on GitHub (installer + portable ZIP), unsigned or
   self-signed. The project must already be distributed in the form to sign.
2. **Add the policy** below to `README.md` (or a page linked from it), filling
   in the real maintainer/approver links.
3. **Enable MFA** on GitHub for every maintainer and decide the approver(s).
4. **Apply** at <https://signpath.org/apply> with the repository URL, the
   release/download URL and a short project description.
5. After approval, configure the SignPath project, signing policy and artifact
   configuration, then add the SignPath GitHub Action to the release workflow.
6. Each release: build in CI, submit the unsigned artifacts, approve the
   request, download the signed files, verify and publish.

Policy template (required wording):

```markdown
## Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io),
certificate by [SignPath Foundation](https://signpath.org).

- Committers and reviewers: [maintainers](https://github.com/aerunti)
- Approvers: [repository owner](https://github.com/aerunti)

Privacy: this program will not transfer any information to other networked
systems unless specifically requested by the user or the person installing or
operating it.
```

### Integration shape

The current `seed pack` signs the payload and then the setup with a local
certificate. With SignPath the flow becomes:

1. CI builds `seedc.exe` and the app, runs the Windows gates, and packs the
   payload **without** signing.
2. The payload ZIP goes to SignPath; the signed ZIP comes back.
3. The setup is built from the signed payload and submitted as a second signing
   request (the setup embeds the payload, so it must be signed last).
4. CI verifies every signature with `Get-AuthenticodeSignature`, runs the
   per-user install/smoke test and publishes the signed artifacts.

This needs a "pack unsigned, sign externally, finalize" mode in
`tools/seed_pack.ps1`; the local `-Sign` path stays for the self-signed gates.
No private key ever enters the repository or a build artifact.

## Alternatives

| Route | Cost | Publisher | Notes |
|---|---|---|---|
| SignPath Foundation | free | SignPath Foundation | Best fit for MIT OSS; shared certificate; manual approval per release |
| Certum Open Source Code Signing | ~EUR 25/year + card/reader (or cloud) | the developer | Cheap but not free; public non-commercial project, identity documents |
| Azure Trusted Signing | ~USD 10/month | your verified identity | Microsoft-managed key/HSM; good CI integration; eligibility varies by region |
| OV/EV certificate | ~USD 200+/year | your organization | Full control; key on FIPS token/HSM; EV usually builds SmartScreen reputation faster |
| Microsoft Store (MSIX) | developer account | Microsoft Store | Store re-signs the package; different distribution channel |
| Internal enterprise CA | free inside the org | your organization | Only machines that trust the internal CA; not for public distribution |

Since 2023 the CA/Browser Forum requires code-signing private keys in hardware
or a cloud HSM, so most CAs no longer hand out a bare `.pfx`.

## Current behavior without a production certificate

- Gates use a self-signed certificate and remove it afterwards.
- Per-user install works, with an unknown-publisher/SmartScreen warning.
- Machine-wide install is refused by design:
  "A machine-wide install requires a valid, trusted signature."
- `tests/machine.ps1 -Elevate` can run the real `/ALLUSERS` check once a
  trusted certificate (or a locally trusted test certificate) is available.
