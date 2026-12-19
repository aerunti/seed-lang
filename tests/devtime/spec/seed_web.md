---
name: seed-web
description: Practical guide for using the SeedWeb framework and the Seed runtime in small Seed programs and web services: available packages/APIs, imports/links, validation helpers, routing/auth/persistence overview, and known Seed pitfalls.
---

# SeedWeb skill

Use this when implementing a program in Seed with SeedWeb available. SeedWeb is
a modular Seed framework: pick only the packages you need; the HTTP server and
scaffold are optional. The framework source lives in `seed-web/src/` (packages
are copies of `seed-libs` plus `seed_web.sd` as the aggregator).

## Workspace and imports

- In the devtime workspace, `impl/seed/` has symlinks:
  - `seed_web -> ../../toolchain/seed-web/src`
  - `fs/`, `text/`, `cli/` (and usually other `seed-libs` packages via
    `../../toolchain/seed-libs/<pkg>`; create a relative symlink inside
    `impl/seed/` if a package is needed, e.g. `sort`)
- Compile with `seedc <input.sd> <output>` then `chmod +x <output>`.
  `seedc --check <input.sd>` type-checks without producing a binary.
- Imports resolve relative to the source file. Prefer minimal imports:
  - `import "seed_web/web_framework/src/web_framework.sd";` — routing,
    validation/parsing helpers, middleware, responses, modules. Pulls
    `i18n` and `http` only.
  - `import "seed_web/web_template/src/web_template.sd";` — escaped `{{key}}`
    HTML templates.
  - `import "seed_web/seed_web.sd";` — aggregator for full web apps; it also
    pulls postgres/libpq, crypto/ssl/sodium, auth, OIDC, templates, etc.
    Avoid it for small CLI tools unless those packages are needed.
  - Base packages: `text/src/text.sd`, `sort/src/sort.sd`, `fs/src/fs.sd`.
- `web_framework` is a valid SeedWeb package for non-HTTP programs too: call
  its reusable parsing/validation helpers and document the SeedWeb API used.

## SeedWeb API cheat sheet

### Validation, parsing, locale, messages (`web_framework`)
- `web_framework_parse_positive_integer(raw: string, ref value: int) -> bool`:
  strict decimal positive int64 (rejects empty, non-digits, zero, overflow).
  Check upper bounds after it returns true.
- `web_framework_validate_required(value, field, message, ref fields,
  ref messages)`, `web_framework_validate_positive_integer(...)`,
  `web_framework_validate_max_length(value, max_bytes, field, message,
  ref fields, ref messages)` append aligned field/message errors.
- `web_framework_validation_errors_json(fields, messages)` builds
  `{"errors":{...}}` (empty string for misaligned/repeated fields),
  `web_framework_json_field_string/positive_integer/bool(body, key, ref ...)`.
- `web_framework_media_type_is(value, expected)`,
  `web_framework_content_type_is(headers, expected)`.
- `web_framework_select_locale(...)`, `web_framework_message(catalog, key)`.

### Request/route handling
- Routes use parallel lists:
  `web_framework_route_add(ref methods, ref paths, ref handlers,
  ref permissions, method, path, handler, permission)`.
  Static routes beat `:name` parameters; invalid/duplicate routes fail closed.
- `web_framework_route_resolve(methods, paths, handlers, permissions, method,
  target, granted)` returns route index, `-1` missing, `-2` forbidden.
- `web_framework_request_context(request, request_id)`,
  `web_framework_request_resolve(ref context, ...)`,
  `web_framework_request_parameter(context, name)`,
  `web_framework_request_query_parameter(context, name, ref value)` (`1`
  found, `0` absent, `-1` duplicate/invalid),
  `web_framework_request_set_identity(ref context, ...)`.
- Middleware: `web_framework_middleware_chain()`,
  `web_framework_middleware_add(ref chain, key)`,
  `web_framework_middleware_run/next`, `web_framework_request_reject`.
- Responses: `web_framework_response(status, reason, content_type, body)` (200–599),
  `web_framework_response_header(ref response, name, value)`,
  `web_framework_response_security_headers(ref response, secure)`,
  `web_framework_response_encode(response) -> Result[string, string]`.
  Duplicate application headers fail except `Set-Cookie`.
- Request logs: `web_framework_request_log_json(request_id, method, route, status)`
  (credential-free).

### Modules and registries
- `web_framework_module_order(...)`,
  `web_framework_registry_module_add`, `..._permission_add`, `..._route_add`,
  `..._navigation_add`, `web_framework_registry_validate` validate dependency
  order, permissions, routes and navigation. Application handlers remain
  ordinary named functions (no dynamic dispatch).

### Templates, auth, persistence (only if the task needs them)
- `web_template_render(template, keys, values, ref output) -> bool`: uses
  `{{key}}`; values are HTML-escaped; max 1 page, bounded output.
- `web_auth`: `web_auth_token_new/hash/matches`, `web_auth_csrf_token`,
  `web_auth_cookie_token`, `web_auth_session_cookie` (HttpOnly, SameSite=Lax,
  `Secure` when true), `web_auth_clear_session_cookie`.
- OIDC config/verifier packages: `web_auth_oidc` / `web_auth_oidc_config`;
  link identities explicitly by issuer+subject (never by email) and keep
  state/PKCE/JWKS fail-closed.
- Persistence: `persist` gives one neutral SQL contract over SQLite,
  PostgreSQL, and MySQL/MariaDB (parameterized SQL, no ORM); migrations use a
  SHA-256 ledger and reject edits to applied SQL.
- Full starter: `bash tools/new-project.sh ../app name` generates config,
  migrations (`tools/migrate.sh`), bootstrap (`tools/auth-bootstrap.sh`), and
  server wrapper (`tools/auth-server.sh`). See `seed-web/README.md`,
  `docs/PACKAGES.md`, `docs/FIRST_MODULE.md`, `docs/DEPLOYMENT.md`, and
  `src/web_framework/README.md`.

## Minimal CLI pattern

```seed
import "text/src/text.sd";
import "seed_web/web_framework/src/web_framework.sd";

fn fail(msg: string, code: int) {
  let b = bytes(msg + "\n");
  unsafe { syscall(1, 2, bytes_ptr(b), len(b), 0, 0, 0); }
  exit(code);
}

fn main() {
  let av = args();
  if len(av) == 2 && av[0] == "--top" {
    let n = 0;
    if !web_framework_parse_positive_integer(av[1], ref n) || n > 1000000 {
      fail("error: invalid --top", 2);
    }
    print(str(n));
  }
}
```

## Seed runtime gotchas (save time)

- **stderr / exit codes:** there is no stderr builtin. `die(msg)` exits 1;
  for usage errors (exit 2) or non-1 codes, write fd 2 with
  `unsafe { syscall(1, 2, bytes_ptr(b), len(b), 0, 0, 0); }` and `exit(code)`.
- **`Map` cap:** `Map[string,int]` is fixed at 8192 entries and has no
  `for (k, v)` iteration. For unbounded distinct keys use an open-addressed
  table over parallel `List[string]`/`List[int]` with dynamic growth, or sort
  and count with `sort_keys_by_count` from `seed-libs/sort`.
- **Strings are bytes:** `len(s)`, `byte_at(s, i)`, slices `s[a..b]`, `+`
  concatenation, `str(int)`. ASCII byte comparisons (`48..57`, etc.) are fast;
  no UTF-8 character indexing.
- **Line splitting:** `text_lines(s)` splits on LF, drops one CR immediately
  before LF, keeps a final line without trailing LF, and returns an empty list
  for an empty file. A CR at EOF without LF is preserved as data.
- **No function values/generics/closures:** use named functions, parallel
  lists, and explicit dispatch (`if`/`while`). Lists of owning structs with
  string fields are not supported; keep string metadata in parallel lists.
- **`args()`:** returns arguments without the program name. On older snapshots
  `args()` truncated after four entries; if your program accepts more than four
  arguments and duplicate/extra detection matters, verify or read the full
  NUL-separated `/proc/self/cmdline` with `try_read_file` and skip argv[0].
- **File I/O:** `try_read_file(path)` returns `Result.Ok(text)` / `Result.Err(...)`;
  `match` on it. A missing path, directory, or read error must map to the
  specified error code, not an uncaught crash.
- **Native linkage:** packages using crypto/postgres pull `libsodium`,
  `libssl`, `libpq`. Prefer minimal imports when they are not needed and check
  runtime libraries are available on the host.
- **Isolation:** do not modify `spec/`, `toolchain/`, or other languages'
  directories. `build.sh` must clean artifacts with `BUILD_CLEAN=1`, compile
  from scratch to `./logstats`, and support incremental builds otherwise.
