# seed-lang.com

Static Hugo site for Seed. This replaces the old Seed web application from the
previous language variant; the site content is written for the current
`seed-lang` repository.

## Build

Hugo **0.171.0 extended** (pinned in CI):

```powershell
hugo -s site --minify
```

```sh
hugo -s site --minify
```

The output is `site/public/`. The page content is in `site/content/`; the
release table reads `site/data/releases.json` (generated from `dist/release.json`
by the release job).

## Deploy

The production target is the existing `seed-lang.com` Caddy vhost on `evolua`:

1. build `site/public/` (`sync_docs.ps1`, Hugo, `seed_check_links`);
2. copy it to `/var/www/seed-lang.com/releases/<git-sha>/`;
3. switch `/var/www/seed-lang.com/current` atomically;
4. keep the previous release for rollback;
5. smoke `GET /`, `/docs/`, `/install/`, `/releases/`, `/downloads/latest/` and the old-URL redirects.

The releases are mirrored under `/var/www/seed-lang.com/downloads/<version>/` and
served by the `handle /downloads/*` block; `latest` is a symlink. Caddy runs
with `admin off`, so `caddy reload` cannot reach the admin API: validate the
Caddyfile and use `systemctl restart caddy` (the restart is the cutover).

The Caddy block changes from `reverse_proxy localhost:8090` (the old
`seed-site` app) to `root * <current>` + `file_server`. HAProxy, TLS and
`git.seed-lang.com` are unchanged. The ready-to-apply vhost, including the old
URL redirects, is [`caddy.conf`](caddy.conf). The old site is archived, not
served.

A preview can be served from `/var/www/seed-lang-preview` on
`127.0.0.1:8092` without touching the production vhost.

## Generated data

The build runs, in order:

- `tools/seed/seed_sync_docs.sd` — canonical Markdown → `/docs/`;
- `tools/seed/seed_generate_libs.sd --seed-libs <checkout>` — catalog and
  compatibility matrix from `seed-libs/catalog.json` + `*/seed.toml`;
- `tools/seed/seed_generate_llms.sd` — `llms.txt` and `llms-full.txt`;
- `tools/seed/seed_check_links.sd` — internal link gate.

`data/libs.json`, the generated docs and the llms files are ignored by git; the
site workflow regenerates them.

## Docs

Canonical documentation stays in `seed-lang/docs/` and the root Markdown. The
site build runs `site/scripts/sync_docs.ps1`, which copies the selected files,
adds front matter, strips the leading H1 and rewrites relative links to
`/docs/<slug>/` or GitHub. Generated pages are ignored by git; edit the
canonical source, then rebuild. `_index.md` is hand-written.

## Redirects

`redirects.txt` lists the old paths and their replacements (301). The old
site's sitemap had 225 URLs, mostly `/docs`, `/docs/ridge*` and the
`/es`, `/fr`, `/it` locales.
