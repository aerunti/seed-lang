# Security policy

Seed is alpha software. Only the `main` branch is supported with security
fixes; older commits and experiment branches are not.

## Reporting a vulnerability

Do **not** open a public issue. Use GitHub's private vulnerability reporting
for this repository ("Security" tab -> "Report a vulnerability"). If that is
unavailable, contact the maintainers privately through the repository before
disclosing details.

Include:

- a description of the issue and its impact;
- the affected commit or version;
- the host, target and toolchain;
- a minimal reproduction or test;
- whether the issue is already public.

## Scope

Especially relevant:

- compiler miscompilation that breaks memory safety or ownership;
- resource lifetime, use-after-close or double-close;
- `unsafe`, pointer, MMIO, syscall or FFI boundaries;
- bootstrap or self-host divergence with a safety consequence;
- generated-image or ABI defects;
- denial of service in the compiler from untrusted input;
- TLS, certificate, signature or HTTP parsing defects in `seed-libs`.

Ordinary bugs, documentation errors and missing features are normal issues, not
security reports.

## Response

Maintainers will acknowledge a report, confirm the impact, prepare a fix and
coordinate disclosure. Please give the project reasonable time before publishing
details. Credit is given if the reporter wants it.
