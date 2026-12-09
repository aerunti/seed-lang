# Web automation roadmap — HTTP, crawler and headless browser

Status: conditional · Baseline: `0.1.5-alpha` · Depends on `seed-libs/net`,
`http`, `web`, `tls`, `json`, `fs`, `text` and structured `spawn`.

The old roadmap proposed a Grove stack (`http_fetch`, `browser_protocol`,
`headless_browser`, `web_test`, `crawler`). The current repository has a small
native HTTP/1.1 client/server and TLS, but no browser driver. This version
reimplements the practical layer: fast native HTTP first, browser driving only
where JavaScript rendering is required, and no claim to implement a browser.

## Objective

Support:

- fetching HTTP/HTTPS pages and APIs with bounded redirects, timeouts, bodies
  and clear errors;
- crawling static sites with a URL frontier, dedupe and per-origin limits;
- driving an installed headless Chromium through the Chrome DevTools Protocol
  over WebSocket for rendered pages and end-to-end tests;
- deterministic local fixtures for HTTP, redirects, cookies, TLS and browser
  protocol behavior.

## Current baseline and gaps

| Area | Current state | Gap |
|---|---|---|
| HTTP client | `seed-libs/http` GET, bounded headers/body, chunked and close-delimited responses, same-origin redirects, timeouts, TLS 1.2+ with verification | Cookie jar, gzip, connection pool, full URL parsing |
| HTTP server | exact-path routes, static files beneath root, keep-alive, bounded worker pool, TLS | Not needed for this track except test fixtures |
| WebSocket | Not a general client in the core set | Needed for CDP |
| JSON | Experimental | Protocol messages need a stable parser/serializer |
| Process | No structured `command` package yet | Browser launch/cleanup needs `roadmap-cli.md` CLI4 |
| Browser driver | None | New work |

No JavaScript VM or DOM is implemented in Seed; browser automation controls an
external browser process.

## Packages

| Package | Responsibility |
|---|---|
| `http_fetch` | Ergonomic native request/response over `http`, with cookies, decompression, limits and errors |
| `http_cookie_jar` | RFC 6265 storage and request matching |
| `websocket` | Client adequate for CDP; framing, text/binary, ping/pong, close |
| `browser_protocol` | CDP transport, command IDs, events, sessions, JSON codecs |
| `browser_driver` | Executable discovery, headless launch, debugging port, shutdown |
| `headless_browser` | `goto`, `content`, `title`, `text`, `attr`, `click`, `type`, `wait_for_selector`, `eval`, `screenshot` |
| `web_test` | Local server + browser lifecycle, assertions, diagnostics |
| `crawler` | Frontier, dedupe, depth/page limits, per-origin rate limit, extraction |
| `rendered_crawler` | Crawler plus optional browser rendering |

## Gates

### WA0 — Native HTTP contract

- Freeze request/response limits, redirect policy, timeout behavior, TLS
  verification and the error taxonomy (DNS, connect, timeout, TLS,
  certificate, malformed response, body limit, unsupported scheme).
- URL parsing/normalization is one implementation, not per-call string work.
- No silent fallback to an unverified connection.

**Exit:** `http_fetch` retrieves a static HTTPS page with redirect, chunked
body and a deliberate timeout; every failure has a typed error.

### WA1 — Fetch ergonomics and cookies

- `fetch_get/post`, headers, body, timeout, redirect limit, gzip, bounded
  response size.
- Cookie jar: domain/path/secure/expiry matching, redirect-aware request
  cookies, atomic persistence if needed.
- Connection reuse is optional; correctness first.

**Exit:** local fixture server covers redirects, cookies, gzip, truncated body
and oversized response.

### WA2 — WebSocket and CDP foundation

- WebSocket client handshake, framing, fragmentation, control frames, close
  and bounded message size.
- CDP command/response correlation, event subscription, target/page sessions,
  protocol errors distinct from page errors.
- Deterministic mock transport for protocol tests; no browser required.

**Exit:** a scripted mock server drives commands/events; a simple CDP
`Browser.getVersion`/`Target.createTarget` succeeds against a real Chromium.

### WA3 — Browser process driver

- Discover Chromium/Chrome by explicit path, environment override and common
  install locations.
- Launch headless with a temporary user-data dir and remote debugging port;
  read the WS endpoint; clean shutdown on success, timeout and error.
- Connect-to-existing mode for CI.
- Document system dependencies.

**Exit:** Seed launches, connects to and closes a local headless browser
without leaking a process or temp directory.

### WA4 — Page API and web tests

- Page lifecycle and ownership; navigation wait modes; selector queries;
  timeout defaults and overrides; console/error capture; screenshot.
- `web_test` starts a local app, allocates a port, opens a page, asserts
  status/url/title/text/attribute/console and cleans up.
- Failure output includes final URL, HTML excerpt, screenshot path and console
  messages.

**Exit:** an end-to-end test against a local Seed HTTP app passes; failure
diagnostics are actionable.

### WA5 — Crawler

- URL frontier, visited set, depth/page limits, per-origin rate limit, link
  extraction and fetched/failed/rendered stats.
- Native HTTP by default; rendered mode only for selected pages.
- Robots/sitemap and retries are later additions, not the first cut.
- Bounded queue and body sizes; cancellation.

**Exit:** a fixture site is crawled with stable counts; no unbounded memory
growth.

### WA6 — Hardening and promotion

- Protocol fuzzing, malformed frames, oversized messages, browser crash
  recovery, timeouts.
- Browser pool (max browsers/pages, idle cleanup) only if a consumer needs it.
- Document compatible browsers and the CDP subset.
- Keep HTTP usable without the browser stack.

**Exit:** the failure matrix passes; documentation states the supported
subset; a real consumer (test or scrape) runs in CI.

## Non-goals

- A browser engine, DOM/CSSOM or JavaScript VM in Seed.
- Playwright API parity.
- WebDriver BiDi or Firefox in the first cut.
- Browser installation/caching in the compiler.
- Making `http` responsible for browser automation.

## Risks

| Risk | Mitigation |
|---|---|
| Browser protocol scope grows | Mock-first CDP, bounded command subset, one browser |
| JSON instability blocks CDP | Stabilise the JSON package or isolate codecs |
| Process leaks | Driver owns pid/temp dir and tests cleanup on every path |
| Crawler unbounded | Queue/body/page limits and cancellation |
| HTTPS trust mistakes | Verification cannot be disabled; explicit CA bundle only |
