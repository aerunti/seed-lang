# Windows code signing

Status: the signing pipeline is implemented (`tools/seed/seed_pack.sd --sign`,
`scripts/release/seed_release_windows.sd`, `tests/gates/seed_pack_test_win.sd`, `tests/gates/seed_release_test_win.sd`);
the toolchain artifact signs with `SEED_SIGN_CERT` when it is set, and
`tools/install.ps1` offers to trust the shipped certificate. The production
credential is the remaining external dependency. This page records how to
obtain one, with emphasis on the free open-source route.

## Alpha distribution: the self-signed release certificate

Until a production certificate exists, `seed_release_toolchain_win.sd` signs
`bin/seed.exe`, `lib/seed/seedc.exe`, `seed0.exe`, `seed_project.exe` and
`seed_run.exe` with the certificate named by `SEED_SIGN_CERT` (its thumbprint in
the build host's store) and writes the public certificate to
`share/seed/seed-release-signing.cer` inside the archive. The archive's SHA-256
in `SHA256SUMS` covers that certificate.

`tools/install.ps1` checks the compiler signature after unpacking. When the
machine does not trust the certificate yet, it explains what the certificate
is and asks for approval; with approval it adds it to `Trusted Root` (one
administrator prompt). That is the check Smart App Control performs, so a
trusted chain is what lets a new user run the compiler at all. `-NoRoot` skips
it, `-Yes` accepts unattended.

Trade-offs of this model, all accepted for the alpha:

- the certificate is a trust anchor on every machine that installs it, and it
  is **not revocable** in practice; a leaked private key can sign anything for
  every user who trusted it, so the key must stay on the release host and be
  backed up offline;
- the trust anchor changes when the certificate rotates, so a new release needs
  a new approval;
- it does not help managed machines whose policy forbids root installs, and it
  has no macOS equivalent (Gatekeeper still requires a Developer ID and
  notarization).

To undo it on a machine: `certutil -delstore Root <thumbprint>`.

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
`tools/seed/seed_pack.sd`; the local `--sign` path stays for the self-signed gates.
No private key ever enters the repository or a build artifact.

## Alternatives

Approximate list prices checked in December 2026, before taxes, exchange and
shipping. A company certificate is issued to the legal entity and shows its
name as the publisher.

| Route | Cost (approx.) | Publisher | Notes |
|---|---|---|---|
| SignPath Foundation | free | SignPath Foundation | MIT OSS only; shared certificate; manual approval per release; reputation may delay acceptance |
| Certum Open Source Code Signing | ~EUR 25 + card/reader | the developer | Open-source project, not a company certificate |
| Azure Artifact Signing (formerly Trusted Signing) | USD 9.99/month Basic (5,000 signatures) or 99.99 Premium | the validated organization | Paid Azure subscription required; Public Trust only for entities in the US, Canada, EU, UK, Australia, New Zealand, Japan, South Korea, Singapore, Switzerland, Norway and Israel |
| SSL.com OV | USD 129/year | the organization | Cheapest OV list price; key storage extra (YubiKey USD 379 or eSigner cloud) |
| Sectigo OV (reseller) | ~USD 345/year | the organization | FIPS token usually included |
| DigiCert OV | USD 438–696/year | the organization | Token/KeyLocker extra (~USD 120) |
| Certum Cloud Standard | EUR 209/year | the organization | Cloud signing included (SimplySign), no token shipping |
| SSL.com EV | USD 349/year | the organization | Key storage extra; no instant SmartScreen advantage since 2024 |
| DigiCert EV | ~USD 617/year | the organization | Token/KeyLocker extra |
| Microsoft Store (MSIX) | developer account | Microsoft Store | Store re-signs the package; different distribution channel |
| Internal enterprise CA | free inside the org | the organization | Only machines that trust the internal CA; not for public distribution |

Since June 2023 the CA/Browser Forum requires code-signing private keys in a
FIPS 140-2 Level 2 (or Common Criteria EAL4+) hardware module or cloud HSM, so
most CAs no longer hand out a bare `.pfx`. Since February/March 2026 a publicly
trusted code-signing certificate is valid for at most about 459 days; multi-year
plans issue a new certificate and often a new token each year.

### Aerun: recommendation, cost and process

For desktop applications (not kernel-mode drivers), **OV is enough**. EV is
required for Windows driver/WHQL submissions and sometimes requested in
enterprise procurement, but since 2024 it no longer bypasses SmartScreen; OV
and EV build reputation the same way.

Realistic first-year budget:

- **Cloud, cheapest practical:** Certum Cloud Standard ~EUR 209/year with the
  key in SimplySign, or SSL.com OV USD 129/year plus an eSigner subscription
  (or a USD 379 YubiKey).
- **USB token:** Sectigo OV ~USD 345/year with the FIPS token included;
  DigiCert OV USD 438–696/year plus ~USD 120 for the token.
- **Azure Artifact Signing:** USD 120/year is the cheapest, but it is not
  available to a Brazilian legal entity today. Aerun would need a legal entity
  in one of the supported countries.
- Add taxes, IOF/exchange spread, and shipping/import duties for a token.

So the practical range is roughly **EUR 210–500 per year (cloud)** or
**USD 350–800 in the first year (token)**, depending on the CA and key storage.

Process for an OV certificate issued to Aerun:

1. Choose a CA or reseller that accepts a Brazilian CNPJ and offers the key
   storage you want (shipped token or cloud HSM).
2. Order "Code Signing" (OV). Provide the exact legal name, CNPJ, registered
   address, a monitored email on the company domain, a verified phone number
   and the representative's ID. Expect to upload the contrato social/estatuto,
   a CNPJ card and a recent proof of address; some CAs ask for translated or
   notarized documents.
3. Validation checks the legal existence of the company, control of the
   domain/email, a phone callback and the authority of the requester. Standard
   OV usually takes 3–10 business days; EV takes longer.
4. Choose key storage: a FIPS USB token shipped by the CA, or a cloud HSM
   (SSL.com eSigner, DigiCert KeyLocker, Certum SimplySign, Azure Artifact
   Signing). The private key is generated in the hardware and never exported.
5. Install the token/cloud client on the signing machine. With a token or a
   CSP-exposed HSM the certificate appears in `Cert:\CurrentUser\My`, so the
   current `seed_pack --sign --cert-thumbprint` path works.
6. Sign every `.exe`/`.dll` and the installer with SHA-256 and an RFC 3161
   timestamp (`http://timestamp.digicert.com` or the CA's server). The
   timestamp keeps existing releases valid after the certificate expires.
7. Verify with `signtool verify /pa /all` or `Get-AuthenticodeSignature`
   before publishing, and keep the hash list with the release.
8. Renew before the ~459-day expiry; the CA reissues (and may ship a new
   token). Signing is post-build: never sign and then modify the PE.

If Aerun picks a cloud HSM, add a `signtool` backend to `tools/seed/seed_pack.sd`:
the providers sign through their own client/API, not through
`Set-AuthenticodeSignature`. The local `-Sign` path stays for the self-signed
gates. Azure Artifact Signing uses `signtool` with its dlib and a metadata
file, so it needs the same kind of adapter.

## Current behavior without a production certificate

- Gates use a self-signed certificate and remove it afterwards.
- Per-user install works, with an unknown-publisher/SmartScreen warning.
- Machine-wide install is refused by design:
  "A machine-wide install requires a valid, trusted signature."
- `tests/gates/seed_machine.sd --elevate` can run the real `/ALLUSERS` check once a
  trusted certificate (or a locally trusted test certificate) is available.
