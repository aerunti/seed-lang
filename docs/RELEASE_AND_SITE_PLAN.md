# Release and site plan

> **Superseded (2026-12-09):** the Hugo tree that lived in `seed-lang/site/`
> and its `site.yml` workflow were removed by decision of the maintainer.
> The canonical site is now the Seed server in the workspace-level `site/`
> (outside this repository). The `seed_*` site tools under `tools/seed/`
> remain for generating content for that server (they take `SEED_ROOT`).
> Everything below is the historical plan as implemented on 2026-12-01.
> Release status is historical too: `CHANGELOG.md` and `VERSION` carry the
> current release line.

Status: implemented, 2026-12-01. The `v0.1.4-alpha` GitHub Release is public, `seed-lang.com` serves the new static site over HTTPS, the 17 docs pages are generated from canonical Markdown, downloads and SHA-256 match the release, and the old URLs redirect. The compiler now maps the SQLite and libpq FFI libraries per target, and `seed-libs` includes the native and FFI database clients. Remaining external work: GitHub description/topics and the production Authenticode certificate. Scope: public release distribution, the
onboarding fixes from the first-contact review, the `seed-lang.com` rebuild and
the cross-links between the repositories and the site.

## 1. What exists today

- `github.com/aerunti/seed-lang`: public, MIT, 123 commits, `VERSION`
  `0.1.2-alpha`; no tags, no GitHub Release, no workflow, no downloadable
  artifact, no changelog. The GitHub page has no description, topics or
  homepage and is classified as `Shell`.
- `github.com/aerunti/seed-libs`: public, MIT, 30 packages (29 in the default
  unit list; `postgres_ffi` is opt-in because it needs libpq), tested from a
  sibling checkout; no releases, no per-package versions, no registry.
- `seed-lang.com`: served by Caddy on `127.0.0.1:8443` (TLS/ACME), behind the
  HAProxy `:443` SNI pass-through, reverse-proxying `localhost:8090`
  (`seed-site`). `git.seed-lang.com` is a separate Forgejo vhost.
- `seed-site` is a **Seed application from the previous language variant**. Its
  `seed.toml` points at `../seed-lang/seed` and `grove`, and its source uses
  `use "io"`, `result<i64, io_error>`, generics and `spawn`; the current
  compiler has none of those. Its live content claims LLVM, 252 Grove
  directories, Ridge DB, accounts, a registry, a playground and a proprietary
  pre-release. None of that describes the current MIT language.
- The site repository lives only on Forgejo (`gfadmin/seed-site`), with a
  content-addressed release tree under `/opt/prod/seed-site`, a Ridge data
  store and a waitlist. The old content, data and translations must be handled
  explicitly, not silently reused.

Consequence: the site cannot be "rebuilt" from its current source with the
current compiler; it must be rewritten. The domain, TLS, deployment host and
SEO history are worth keeping; the old application, prose and data model are
not.

## 1.1 Progress (2026-12-01)

- **Phase 0:** the old `seed-site` application is backed up at
  `/root/backups/seed-site-20261201T152035Z` (git bundle, source tar, sitemap,
  Caddy/systemd units).
- **Phase 1:** `scripts/release/seed_release_toolchain.sd` builds the Linux and
  Windows artifacts; `scripts/release/seed_release_manifest.sd` emits `release.json` and
  `SHA256SUMS`. The `v0.1.2-alpha` tag points at `420bc0b`; the release
  workflow built both artifacts and the manifest and created a **draft**
  GitHub Release. Linux and Windows artifacts report `seed 0.1.2-alpha` and
  smoke `hello, world`; the Windows zip was re-extracted and ran a fresh
  program.
- **Phase 2:** `docs/WINDOWS.md`, the corrected quickstarts, `CHANGELOG.md`,
  the README entry point, `START_HERE` facts and the library vendoring recipe
  are in. `make docs` and `gates-fast` pass on Linux; the Windows gates pass
  locally with and without Inno Setup.
- **Phase 3:** `site/` is a static Hugo 0.171.0 site for the current language
  (landing, install, releases, libs, community, signing, docs and Windows).
  The site workflow builds it, rejects template leakage and uploads the output;
  a preview is served from `/var/www/seed-lang-preview` on `127.0.0.1:8092`.
  Production cutover is still pending; `site/caddy.conf` is ready.
- **Phase 3 follow-up:** `/privacy/` (English and Portuguese),
  `llms.txt`/`llms-full.txt` generated from the 17 canonical docs, and the
  Portuguese landing, install, releases, libraries, community, signing, privacy
  and Windows pages are live. The seed-libs catalog and compatibility matrix
  are generated from `catalog.json` plus each package's `seed.toml` (30 Linux /
  30 macOS / 21 Windows packages). The site build has 37 pages and no broken
  internal links.
- **Phase 4:** `seed-libs` links the language/site and documents project
  vendoring; the stale `../libs` paths are gone.

The draft was published and the cutover applied on 2026-12-01: the public
release is `v0.1.4-alpha` (FFI target mappings and the database clients);
`v0.1.3-alpha` and `v0.1.2-alpha` remain available, `seed-lang.com` serves the
new site (Caddy
`file_server`), `/downloads/latest/` matches the release `SHA256SUMS`, the 17
documentation pages are generated, and the old paths return 301. The old
`seed-site` and `seed-site-dev` services are disabled; the source and data
backups remain. Remaining external work: GitHub description/homepage/topics and the
production Authenticode certificate.
## 2. Decisions

1. **Static site, not the old Seed web app.** Build `seed-lang.com` as static
   HTML from Markdown and deploy it behind the existing Caddy/HAProxy TLS path.
   This keeps the site independent of the alpha web stack while the language
   stabilises. A small "built with Seed" demo can be added later, separately.
2. **Hugo for generation.** One binary, Markdown, multilingual, data files and
   no runtime on the server; pin the Hugo version in CI. MkDocs Material is an
   acceptable fallback if a docs-first tool is preferred, but the default is
   Hugo.
3. **Site source lives in `seed-lang/site/`.** Canonical documentation stays in
   `seed-lang/docs/` and `spec/`; a build step syncs it into the site. One pull
   request can change code, docs and site, and there is no third repository to
   drift.
4. **GitHub Releases is the source of truth for artifacts.** The site mirrors
   the same bytes and publishes `releases.json`; it never generates its own
   binaries. Stable URLs (`/downloads/latest/...`) point at the mirrored files.
5. **The old site is archived, not migrated.** Export the repository, data and
   sitemap for history; stop the service after cutover. Rewrite all content
   from the current repository. Do not publish old-variant claims.
6. **No inherited translations.** Publish English and Brazilian Portuguese for
   the MVP; redirect or retire Spanish, French and Italian until they are
   maintained. Never ship machine-translated stale pages.
7. **Release before site.** The site needs a real release to link to; the
   release pipeline is the first deliverable, and the first tag can be made
   before the new site is live.

## 3. Workstream A — release distribution

### A1. Versioning and metadata

- Keep the `MAJOR.MINOR.PATCH-alpha` scheme; tag the current commit
  `v0.1.2-alpha` to prove the pipeline, then publish `v0.1.3-alpha`/`v0.2.0-alpha`
  as the onboarding fixes land.
- Add `CHANGELOG.md` (Keep a Changelog) and a release-notes template.
- Set the GitHub repository description, homepage (`https://seed-lang.com`),
  topics (`programming-language`, `compiler`, `systems-programming`, `seed-lang`)
  and social preview.
- Tag on GitHub (canonical) and mirror the tag on Forgejo.

### A2. Artifact contract

Each release publishes, per supported target:

| Target | Artifact |
|---|---|
| Linux x86-64 | `seed-VERSION-linux-x86_64.tar.gz` with `bin/seed`, `bin/seedc`, `lib/seed/`, docs and examples |
| Windows x86-64 | `seed-VERSION-windows-x86_64.zip` with `seed.cmd`, `seed.ps1`, `seedc.exe`, `seed0.exe`, docs and examples; plus the Inno `setup.exe` |
| macOS arm64 | `seed-VERSION-macos-arm64.tar.gz` with the current dylib-capable compiler and wrapper; no notarization claim |

Plus `SHA256SUMS`, `release.json` and, when a production certificate exists,
signature metadata. `release.json` records version, commit, build time,
targets, artifact hashes, gate results, library versions and signing state
(`unsigned`, `self-signed`, `production`).

`seed --version` must print the tagged version; the binary and the tag must
agree. Every artifact is smoke-tested: `hello, world`, a shared library and
the project workflow on the target.

### A3. CI and release workflow

- `ci.yml` on pull requests: Linux `gates-fast` + `seed0-diff`, Windows PE
  corpus/`gates.ps1` subset, macOS arm64 shared/smoke, docs and link checks.
- `release.yml` on `v*` tags: matrix build, package, smoke-test each artifact,
  create a **draft** GitHub Release, require manual approval, then publish.
- The release job deploys `downloads/<version>/` and `releases.json` to the
  site and updates the `latest` links atomically.
- Windows signing starts as the self-signed gate; production signing (OV,
  Azure Artifact Signing or SignPath Foundation) is a later switch that changes
  only the signing backend. Unsigned releases must say so on the site.
- Pin toolchains (PowerShell 7, MinGW-w64, Hugo) and cache the Seed compiler
  cache; no secrets in the repository.

### A4. `seed-libs` release

- Tag `seed-libs` per compatible compiler release and publish a compatibility
  matrix (compiler version ↔ library commit).
- Add a machine-readable catalog (`libs.json`) with package name, purpose,
  version, status and platform support, generated from package metadata.
- Link the library repository from the compiler README, the docs and the site.

## 4. Workstream B — onboarding fixes (from the first-contact review)

These are prerequisites for the site content, not parallel polish:

1. **Windows prerequisites**: document
   `winget install BrechtSanders.WinLibs.POSIX.UCRT`, the exact `mingw64\bin`
   PATH line, `gcc --version`, the PowerShell 7 requirement and the `seed.cmd`
   fallback for Windows PowerShell 5.1. Alternatively ship `seed0.exe` in the
   release so no C compiler is needed.
2. **Correct quickstarts**: `seed .\examples\01_hello.sd` writes
   `examples\01_hello.exe`; document that or use `-o .\hello.exe`. Fix every
   `.\hello.exe` reference.
3. **Single Windows document**: consolidate `BUILDING.md`, `REQUIREMENTS.md`,
   `docs/WINDOWS_*`, `docs/PLATFORMS.md` and `CONTRIBUTING.md` into one
   authoritative `docs/WINDOWS.md`; keep the historical log out of the user
   docs.
4. **Fresh facts**: `VERSION`/`START_HERE` version, 25/7 builtin counts, the
   real example count, the `hello, world` spelling. Extend `make docs` with a
   consistency check for these numbers.
5. **Library consumption**: either allow a controlled dependency store or
   document the working `src/deps/<pkg>` vendoring flow; make
   `docs/START_HERE.md`, `docs/TOOLS.md` and `seed-libs/README.md` agree.
   Replace `../libs` with `../seed-libs`.
6. **Diagnostics**: line/column and a snippet for checker errors, found vs
   expected types, skip a UTF-8 BOM, name the missing icon file, list valid
   mode words.
7. **Repository entry point**: README first screen = what/why/install/links;
   the compiler-internals material moves below. Add badges for CI and release.
8. **Name disambiguation**: "Seed Core" consistently, a "not Seed7 / SeedLang /
   GNOME Seed" note, topics and a unique homepage.

## 5. Workstream C — site rebuild

### C1. Information architecture

| Path | Content |
|---|---|
| `/` | what Seed is, honest alpha status, one compiling sample, CTAs (install, docs, GitHub), supported targets |
| `/install/` | per-OS install from the release, prerequisites, checksum verification, upgrade, uninstall, troubleshooting |
| `/docs/` | Start Here, language tour, tools, platforms, shared libraries, building, spec/reference |
| `/libs/` | `seed-libs` catalog, how to add/vendor a package, compatibility with releases |
| `/releases/` | latest and all releases, platform matrix, checksums, signatures, known issues, changelog |
| `/community/` | GitHub, issues, contributing/DCO, code of conduct, security policy, roadmap |
| `/signing/` | code signing policy, publisher identity, verification instructions |
| `/privacy/` | privacy policy; no tracking by default |
| `/404` | useful links |

Generated pages: `sitemap.xml`, `robots.txt`, RSS for releases, `llms.txt` /
`llms-full.txt` from the current docs (accurate, not the old variant).

### C2. Content rules

- Every code sample compiles with the tagged release; CI extracts and builds
  the samples.
- No old-variant claims (LLVM, Ridge, Grove, accounts, registry, playground,
  proprietary licensing, 700-line spec, `use`, generics, `spawn`).
- Status is explicit: alpha, Linux x86-64 reference, Windows beta subset,
  macOS slice; link to the known gaps.
- MIT, DCO, code of conduct and security policy are visible.
- Install commands come from `releases.json`; no hardcoded version numbers.
- Docs are rendered from `docs/`; site-only pages live in `site/content/`.
- English and Brazilian Portuguese only; other locales redirect.

### C3. Build, deploy and cutover

- `site/` in `seed-lang`, Hugo pinned, `scripts/sync_site_docs.ps1|sh` copies
  canonical docs and injects front matter/navigation at build time.
- CI builds `public/`, runs a link checker and deploys a preview; production
  deploy requires approval.
- Deploy to `/var/www/seed-lang.com/releases/<git-sha>/`, switch the `current`
  symlink atomically, then run HTTP smoke tests and keep the previous release
  for rollback.
- Caddy change: the `seed-lang.com` block serves `root * <current>` with
  `file_server` instead of `reverse_proxy localhost:8090`; HAProxy and the TLS
  path stay unchanged. `git.seed-lang.com` is untouched.
- Add `www.seed-lang.com` → apex redirect; keep HSTS and the existing security
  headers; immutable caching for hashed assets, no-cache for HTML.
- Archive the old `seed-site` repository and data; stop/disable the service
  after cutover. Keep a rollback unit and a backup bundle.
- Old URLs: 301 from `/docs` to the new docs, `/docs/projects` to `/roadmap/`,
  `/docs/ridge` and `/playground` to `/docs/`, `/subscribe` to `/community/`;
  410 or a history page for old-variant articles. Do not redirect old content
  to unrelated pages.
- Export the old waitlist/accounts data, store it securely and do not import it
  into the new site without a lawful basis and consent (LGPD).
- Monitoring: uptime check, Caddy log review, weekly link check, download
  checksum check.

## 6. Workstream D — cross-links and ecosystem

| From | To |
|---|---|
| GitHub repository homepage | `https://seed-lang.com` |
| `seed-lang` README header | site, docs, releases, `seed-libs`, security |
| site header/footer | GitHub, `seed-libs`, releases, issues, security, license |
| docs pages | "Edit this page" on GitHub; canonical URL |
| release notes | site install/docs; site release page links to the GitHub assets |
| `seed-libs` README | site `/libs/`, `seed-lang`, releases, compatibility matrix |
| GitHub topics | discoverability terms; no ambiguous "Seed" alone |

The link checker in CI validates the whole matrix, including the site and both
repositories.

## 7. Phases, effort and acceptance

| Phase | Duration | Deliverables | Acceptance |
|---|---|---|---|
| 0. Audit and decisions | 2–3 days | old-site backup, redirect map, tag/version plan, Hugo choice, deploy key | decisions recorded; rollback path exists |
| 1. Release pipeline | 1 week | `ci.yml`, `release.yml`, `v0.1.2-alpha`, artifacts, checksums, changelog, metadata | fresh user installs from the release; `seed --version` matches; gates green |
| 2. Onboarding fixes | 1 week | Windows doc, quickstart, libs vendoring, diagnostics, README entry | fresh Windows walkthrough ≤15 min; docs consistency/link checks green |
| 3. Site MVP | 1–2 weeks | `site/`, landing/install/docs/releases/community, preview deploy | site live with no old claims; links, sitemap, 404, mobile and accessibility pass |
| 4. Ecosystem | 1 week | `seed-libs` catalog, compatibility matrix, cross-links | a project uses a library following the docs; all cross-links resolve |
| 5. Launch | 1 week | Caddy cutover, redirects, pt-BR, `llms.txt`, monitoring, old-site archive | production smoke and rollback drill pass; old URLs behave as mapped |

Total: roughly **5–6 weeks for one developer**, with release and site work
overlapping. Production code signing is a separate long-lead item; it must not
block the first unsigned/self-signed release, but the release page must state
the signing state.

### First 10 working days

| Day | Work |
|---|---|
| 1 | Back up `seed-site` (git bundle, data, sitemap, logs), inventory old URLs, write the redirect map; create the release workflow skeleton |
| 2 | Tag `v0.1.2-alpha`, build Linux/Windows/macOS artifacts, publish checksums, create `CHANGELOG.md` |
| 3 | Smoke-test the artifacts on clean targets; fix the Windows prerequisite doc and the `hello.exe` path |
| 4 | Consolidate the Windows docs; add the docs/link consistency check; set GitHub metadata |
| 5 | Scaffold `site/` (Hugo), navigation, landing/install/releases skeletons |
| 6 | Sync canonical docs into the site; deploy a preview to a non-production vhost |
| 7 | Rewrite the landing and install pages against the current variant; add release data |
| 8 | Add the `seed-libs` catalog and the vendoring recipe; fix cross-repository links |
| 9 | Redirects, 404, sitemap, `llms.txt`, SEO/OpenGraph; run accessibility and link checks |
| 10 | Production cutover with smoke test and rollback drill; archive the old service |

## 8. Non-goals (for this plan)

- Rebuilding the old Seed web app, Ridge DB, accounts, registry, waitlist or
  playground for the new site.
- Importing the old content or old user data without review.
- A package registry or `seed pkg add` in the first release; document vendoring
  now and design the registry separately.
- Shipping translated pages that are not maintained.
- Signing during compilation or storing private keys in the repository.
- Publishing preview/self-signed artifacts as production.

## 9. Definition of done

- `v0.1.2-alpha` (or the next tag) is downloadable from GitHub and from
  `seed-lang.com`, with checksums, changelog and a verified smoke test per
  target.
- A new user on a clean Windows machine goes from the site to a running
  `hello, world` using only published instructions, with no undocumented GCC
  or PATH step.
- `seed-lang.com` describes the current language, not the previous variant;
  every navigation link works, old URLs redirect as mapped, and the sitemap is
  current.
- The repositories, the site and the release notes link to each other; the
  link checker is green.
- A seed-libs package can be added to a project using documented steps, and the
  library catalog and compatibility matrix are published.
- Deploy and rollback are rehearsed; the old site is archived; no old data is
  served.
