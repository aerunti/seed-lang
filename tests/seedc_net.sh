#!/usr/bin/env bash
# Exercises read_dir and TCP builtins through the emitted runtime.
# The compiler runs through the C stage-0, so the subject is a binary produced
# by the compiler this tree contains, not a cached artifact.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
http_pid=""
udp_pid=""
silent_udp_pid=""
dns_pid=""
udp6_pid=""
http6_pid=""
trap 'if [ -n "$http_pid" ]; then kill "$http_pid" 2>/dev/null || true; fi; if [ -n "$udp_pid" ]; then kill "$udp_pid" 2>/dev/null || true; fi; if [ -n "$silent_udp_pid" ]; then kill "$silent_udp_pid" 2>/dev/null || true; fi; if [ -n "$dns_pid" ]; then kill "$dns_pid" 2>/dev/null || true; fi; if [ -n "$udp6_pid" ]; then kill "$udp6_pid" 2>/dev/null || true; fi; if [ -n "$http6_pid" ]; then kill "$http6_pid" 2>/dev/null || true; fi; if [ "${KEEP_SEEDC_NET_TMP:-0}" = 1 ]; then echo "seedc-net: preserved $TMP"; else rm -rf "$TMP"; fi' EXIT

fail() { echo "seedc-net: FAIL $*" >&2; exit 1; }

SEED0="${SEED0:-$ROOT/bootstrap/seed0}"
if [ ! -x "$SEED0" ]; then
    built="$TMP/seed0"
    cc -std=c11 -O2 -Wall -Wextra -I "$ROOT/bootstrap" \
        $(ls "$ROOT"/bootstrap/*.c | sort) -o "$built" \
        || fail "stage-0 build failed"
    SEED0="$built"
fi

LIBS="${SEED_LIBS:-$ROOT/../seed-libs}"
if [ -z "${SEED_LIBS:-}" ] && [ ! -d "$LIBS" ] && [ -d "$ROOT/../libs" ]; then
  LIBS="$ROOT/../libs"
fi
[ -d "$LIBS" ] || fail "missing sibling seed-libs checkout at $LIBS"
mkdir -p "$TMP/dir/sub" "$TMP/net/src" "$TMP/http/src" "$TMP/web/src"
mkdir -p "$TMP/www"
printf 'static-data' > "$TMP/www/page.txt"
cp "$LIBS/http/src/http.sd" "$TMP/http/src/http.sd"
cp "$LIBS/web/src/web.sd" "$TMP/web/src/web.sd"
cp "$LIBS/net/src/net.sd" "$TMP/net/src/net.sd"
printf 'abc' > "$TMP/dir/a.txt"
printf '12345' > "$TMP/dir/b.txt"

port=$((20000 + $$ % 20000))
http_client_port=$((port + 3))
udp_port=$((port + 4))
silent_udp_port=$((port + 9))
dns_port=$((port + 5))
ipv6_port=$((port + 6))
udp6_port=$((port + 7))
http6_port=$((port + 8))
cat > "$TMP/http_server.py" <<'PY'
import socket, sys
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.listen(4)
open(sys.argv[2], "w").close()
for _ in range(10):
    c, _ = s.accept()
    data = b""
    while b"\r\n\r\n" not in data:
        part = c.recv(4096)
        if not part:
            break
        data += part
    path = data.split(b" ", 2)[1]
    if path == b"/redirect" or path == b"/cross-redirect":
        body = b"redirecting"
        location = b"../remote" if path == b"/redirect" else b"http://outside.test/"
        response = b"HTTP/1.1 302 Found\r\nLocation: " + location + b"\r\nContent-Length: " + str(len(body)).encode() + b"\r\nConnection: close\r\n\r\n" + body
    elif path == b"/remote":
        body = b"remote-ok"
    elif path == b"/start":
        body = b"<a href='/next'>next</a><a href='https://outside.test/'>outside</a><a href='/next'>again</a>"
    else:
        body = b"<p>last page</p>"
    if path != b"/redirect" and path != b"/cross-redirect":
        response = b"HTTP/1.1 200 OK\r\nContent-Length: " + str(len(body)).encode() + b"\r\nConnection: close\r\n\r\n" + body
    c.sendall(response)
    c.close()
s.close()
PY
python3 "$TMP/http_server.py" "$http_client_port" "$TMP/http-ready" "$TMP/http-accepted" "$TMP/http-request" "$TMP/http-sent" &
http_pid=$!
for _ in $(seq 1 100); do
    [ -f "$TMP/http-ready" ] && break
    sleep 0.01
done
[ -f "$TMP/http-ready" ] || fail "HTTP fixture server did not start"
cat > "$TMP/udp_server.py" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
for request_index in range(2):
    data, peer = s.recvfrom(2048)
    if request_index == 0:
        open(sys.argv[2] + ".request", "wb").write(data)
    s.sendto(b"\x12\x34" + data, peer)
s.close()
PY
python3 "$TMP/udp_server.py" "$udp_port" "$TMP/udp-ready" &
udp_pid=$!
for _ in $(seq 1 100); do
    [ -f "$TMP/udp-ready" ] && break
    sleep 0.01
done
[ -f "$TMP/udp-ready" ] || fail "UDP fixture server did not start"
cat > "$TMP/silent_udp_server.py" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
s.recvfrom(2048)
time.sleep(2)
PY
python3 "$TMP/silent_udp_server.py" "$silent_udp_port" "$TMP/silent-udp-ready" &
silent_udp_pid=$!
for _ in $(seq 1 100); do
    [ -f "$TMP/silent-udp-ready" ] && break
    sleep 0.01
done
[ -f "$TMP/silent-udp-ready" ] || fail "silent UDP fixture server did not start"
cat > "$TMP/udp6_server.py" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
s.bind(("::1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
data, peer = s.recvfrom(2048)
s.sendto(b"v6:" + data, peer)
data, peer = s.recvfrom(2048)
s.sendto(b"v6:" + data, peer)
for _ in range(7):
    query, peer = s.recvfrom(4096)
    end = 12
    labels = []
    while query[end] != 0:
        size = query[end]
        labels.append(query[end + 1:end + 1 + size].lower())
        end += size + 1
    end += 5
    qtype = query[end - 4:end - 2]
    if qtype not in (b"\x00\x01", b"\x00\x1c"):
        raise SystemExit("unexpected DNS query type")
    question = query[12:end]
    if qtype == b"\x00\x01":
        answer = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x7f\x00\x00\x01"
        flags = b"\x81\x80"
    elif labels == [b"wrong", b"test"]:
        question = b"\x05other\x04test\x00" + question[len(b"\x05wrong\x04test\x00"):]
        answer = (b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                  socket.inet_pton(socket.AF_INET6, "2001:db8::9"))
        flags = b"\x81\x80"
    elif labels == [b"truncated", b"test"]:
        answer = b""
        flags = b"\x83\x80"
    elif labels == [b"alias", b"test"]:
        cname = b"\x06target\xc0\x12"
        answer = (b"\xc0\x0c\x00\x05\x00\x01\x00\x00\x00\x3c" +
                  len(cname).to_bytes(2, "big") + cname)
        flags = b"\x81\x80"
    else:
        address = "2001:db8::2" if labels == [b"target", b"test"] else "::1" if labels == [b"web", b"test"] else "2001:db8::1"
        answer = (b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                  socket.inet_pton(socket.AF_INET6, address))
        flags = b"\x81\x80"
    response = (query[:2] + flags + query[4:6] +
                (b"\x00\x00" if labels == [b"truncated", b"test"] else b"\x00\x01") +
                b"\x00\x00\x00\x00" +
                question + answer)
    if labels == [b"localhost"] and qtype == b"\x00\x1c":
        spoof = (query[:2] + b"\x81\x80" + query[4:6] + b"\x00\x01\x00\x00\x00\x00" +
                 question + b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                 socket.inet_pton(socket.AF_INET6, "2001:db8::dead"))
        rogue = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
        rogue.bind(("::1", 0))
        rogue.sendto(spoof, peer)
        rogue.close()
    s.sendto(response, peer)
s.close()
PY
python3 "$TMP/udp6_server.py" "$udp6_port" "$TMP/udp6-ready" &
udp6_pid=$!
for _ in $(seq 1 100); do
    [ -f "$TMP/udp6-ready" ] && break
    sleep 0.01
done
[ -f "$TMP/udp6-ready" ] || fail "IPv6 UDP fixture server did not start"
cat > "$TMP/http6_server.py" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("::1", int(sys.argv[1])))
s.listen(1)
open(sys.argv[2], "w").close()
c, _ = s.accept()
data = b""
while b"\r\n\r\n" not in data:
    part = c.recv(4096)
    if not part:
        break
    data += part
body = b"ipv6-http-ok"
c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: " + str(len(body)).encode() +
          b"\r\nConnection: close\r\n\r\n" + body)
c.close()
s.close()
PY
python3 "$TMP/http6_server.py" "$http6_port" "$TMP/http6-ready" &
http6_pid=$!
for _ in $(seq 1 100); do
    [ -f "$TMP/http6-ready" ] && break
    sleep 0.01
done
[ -f "$TMP/http6-ready" ] || fail "IPv6 HTTP fixture server did not start"
cat > "$TMP/dns_server.py" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
for _ in range(6):
    query, peer = s.recvfrom(4096)
    end = 12
    labels = []
    while query[end] != 0:
        size = query[end]
        labels.append(query[end + 1:end + 1 + size].lower())
        end += size + 1
    end += 5
    question = query[12:end]
    qtype = query[end - 4:end - 2]
    if labels == [b"alias", b"test"]:
        cname = b"\x06target\x04test\x00"
        answer = (b"\xc0\x0c\x00\x05\x00\x01\x00\x00\x00\x3c" +
                  len(cname).to_bytes(2, "big") + cname)
    elif qtype == b"\x00\x1c":
        answer = (b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                  socket.inet_pton(socket.AF_INET6, "::1"))
    else:
        answer = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x7f\x00\x00\x01"
    response = (query[:2] + b"\x81\x80" + query[4:6] + b"\x00\x01\x00\x00\x00\x00" +
                question + answer)
    if labels == [b"localhost"] and qtype == b"\x00\x01":
        spoof = (query[:2] + b"\x81\x80" + query[4:6] + b"\x00\x01\x00\x00\x00\x00" +
                 question + b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x0a\x00\x00\x01")
        rogue = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        rogue.bind(("127.0.0.1", 0))
        rogue.sendto(spoof, peer)
        rogue.close()
    s.sendto(response, peer)
s.close()
PY
python3 "$TMP/dns_server.py" "$dns_port" "$TMP/dns-ready" &
dns_pid=$!
for _ in $(seq 1 100); do
    [ -f "$TMP/dns-ready" ] && break
    sleep 0.01
done
[ -f "$TMP/dns-ready" ] || fail "DNS fixture server did not start"
cat > "$TMP/net.sd" <<'SD'
import "web/src/web.sd";

fn contains(t: string, w: string) -> bool {
  if len(w) > len(t) {
    return false;
  }
  let i = 0;
  while i + len(w) <= len(t) {
    let j = 0;
    let ok = true;
    while j < len(w) {
      if byte_at(t, i + j) != byte_at(w, j) {
        ok = false;
        j = len(w);
      } else {
        j = j + 1;
      }
    }
    if ok {
      return true;
    }
    i = i + 1;
  }
  return false;
}

fn wire_request(line: string, headers: string, body: string) -> string {
  let crlf = str(rune(13)) + "\n";
  return line + crlf + headers + crlf + crlf + body;
}

fn main() {
  match net_random_u16() {
    Result.Ok(value) => {
      if value >= 0 && value <= 65535 { print("net random ok"); }
      else { print("net random out of range"); }
    }
    Result.Err(e) => { print("net random failed: " + e); }
  }
  let dir = "DIR_PLACEHOLDER";
  let write_only = open("/dev/null", "w");
  match net_try_read(write_only, 16) {
    Result.Ok(unexpected) => { print("net try accepted unreadable fd"); }
    Result.Err(e) => { print("net try returned read error"); }
  }
  close(write_only);
  match read_dir(dir) {
    Result.Ok(t) => {
      let lines = 0;
      for r in t {
        if r == '\n' {
          lines = lines + 1;
        }
      }
      print(lines);
      if contains(t, "a.txt\t3\tf") {
        print("yes");
      } else {
        print("no");
      }
      if contains(t, "b.txt\t5\tf") {
        print("yes");
      } else {
        print("no");
      }
    }
    Result.Err(e) => { print("read_dir failed"); }
  }
  match read_dir("/no/such/dir/for/seedtest") {
    Result.Ok(t) => { print("unexpected"); }
    Result.Err(e) => { print("err"); }
  }
  match net_listen(PORT_PLACEHOLDER) {
    Result.Ok(l) => {
      match net_connect(PORT_PLACEHOLDER) {
        Result.Ok(c) => {
          match net_accept(l) {
            Result.Ok(s) => {
              match net_set_timeout(s, 30000) {
                Result.Ok(value) => { }
                Result.Err(e) => { print("net timeout setup failed"); }
              }
              match net_set_timeout(s, 0) {
                Result.Ok(value) => { print("net accepted invalid timeout"); }
                Result.Err(e) => { }
              }
              match net_try_read(c, -1) {
                Result.Ok(unexpected) => { print("net try accepted invalid size"); }
                Result.Err(e) => { print("net try rejected invalid size"); }
              }
              match net_try_write(c, "ping") {
                Result.Ok(count) => {
                  if count != 4 { print("net try write count failed"); }
                }
                Result.Err(e) => { print("net try write failed"); }
              }
              print(net_read(s, 64));
              close(c);
              match net_try_read(s, 64) {
                Result.Ok(chunk) => {
                  if chunk == "" { print("try eof"); }
                  else { print("try more"); }
                }
                Result.Err(e) => { print("net try eof error"); }
              }
              close(s);
            }
            Result.Err(e) => { print("accept failed"); }
          }
        }
        Result.Err(e) => { print("connect failed"); }
      }
      close(l);
    }
    Result.Err(e) => { print("listen failed"); }
  }
  let loopback6 = buffer(16);
  loopback6[15] = 1;
  match net_listen6(loopback6, IPV6_PORT) {
    Result.Ok(l) => {
      match net_connect6(loopback6, IPV6_PORT) {
        Result.Ok(c) => {
          match net_accept(l) {
            Result.Ok(s) => {
              match net_try_write(c, "v6") {
                Result.Ok(count) => { }
                Result.Err(e) => { print("ipv6 write failed"); }
              }
              if net_read(s, 8) == "v6" { print("ipv6 loopback ok"); }
              else { print("ipv6 loopback failed"); }
              close(s);
            }
            Result.Err(e) => { print("ipv6 accept failed"); }
          }
          close(c);
        }
        Result.Err(e) => { print("ipv6 connect failed"); }
      }
      close(l);
    }
    Result.Err(e) => { print("ipv6 unavailable"); }
  }
  let any = buffer(4);
  let loopback = buffer(4);
  loopback[0] = 127;
  loopback[3] = 1;
  let fetched = http_get_ipv4(loopback, HTTP_CLIENT_PORT, "localhost", "/remote");
  if http_response_ok(fetched) && fetched.status == 200 && fetched.body == "remote-ok" {
    print("http client ok");
  } else { print("http client failed"); print(fetched.error); print(fetched.status); }
  let redirected = http_get_url("http://127.0.0.1:HTTP_CLIENT_PORT/redirect", 3);
  if http_response_ok(redirected) && redirected.status == 200 &&
     redirected.body == "remote-ok" {
    print("http redirect ok");
  } else { print("http redirect failed"); print(redirected.error); }
  let no_follow = http_get_url("http://127.0.0.1:HTTP_CLIENT_PORT/redirect", 0);
  if !http_response_ok(no_follow) && no_follow.error == "redirect limit exceeded" {
    print("http redirect limit ok");
  } else { print("http redirect limit failed"); }
  let cross_origin = http_get_url("http://127.0.0.1:HTTP_CLIENT_PORT/cross-redirect", 3);
  if !http_response_ok(cross_origin) &&
     cross_origin.error == "cross-origin redirects are disabled" {
    print("http cross-origin blocked");
  } else { print("http cross-origin allowed"); }
  let crawled = web_crawl_ipv4(loopback, HTTP_CLIENT_PORT, "localhost", "/start", 8);
  if len(crawled) == 2 {
    let first_page = get(ref crawled, 0);
    let second_page = get(ref crawled, 1);
    if first_page.path == "/start" && second_page.path == "/next" &&
       contains(second_page.body, "last page") {
      print("web crawl ok");
    } else { print("web crawl order bad"); }
  } else { print("web crawl count bad"); }
  let bad_fetch = http_get_ipv4(loopback, HTTP_CLIENT_PORT, "localhost", "relative");
  if !http_response_ok(bad_fetch) && bad_fetch.error == "invalid HTTP origin-form request target" {
    print("http client path checked");
  } else { print("http client path accepted"); }
  match net_connect(buffer(3), PORT_PLACEHOLDER) {
    Result.Ok(bad) => { print("bad address accepted"); close(bad); }
    Result.Err(e) => { print("bad address rejected"); }
  }
  let udp_addr = buffer(4);
  udp_addr[0] = 127;
  udp_addr[1] = 0;
  udp_addr[2] = 0;
  udp_addr[3] = 1;
  let payload_builder = Buf();
  append_u8(ref payload_builder, 86);
  let payload = bytes(payload_builder);
  match net_udp_exchange(udp_addr, UDP_PORT, payload, 512) {
    Result.Ok(reply) => {
      if len(reply) == 3 && byte_at(reply, 0) == 18 &&
         byte_at(reply, 1) == 52 && byte_at(reply, 2) == 86 {
        print("udp exchange ok");
      } else { print("udp exchange payload mismatch"); }
    }
    Result.Err(e) => { print("udp exchange failed: " + e); }
  }
  match net_udp_exchange_timeout(udp_addr, UDP_PORT, payload, 512, 1000) {
    Result.Ok(reply) => {
      if len(reply) == 3 && byte_at(reply, 2) == 86 {
        print("udp timeout exchange ok");
      } else { print("udp timeout exchange payload mismatch"); }
    }
    Result.Err(e) => { print("udp timeout exchange failed: " + e); }
  }
  match net_udp_exchange_timeout(udp_addr, UDP_PORT, payload, 512, 0) {
    Result.Ok(unexpected) => { print("udp exchange accepted invalid timeout"); }
    Result.Err(e) => { print("udp exchange rejected invalid timeout"); }
  }
  match net_udp_exchange(udp_addr, UDP_PORT, payload, 0) {
    Result.Ok(unexpected) => { print("udp exchange accepted invalid size"); }
    Result.Err(e) => { print("udp exchange rejected invalid size"); }
  }
  let udp_addr6 = buffer(16);
  udp_addr6[15] = 1;
  match net_udp_exchange6(udp_addr6, UDP6_PORT, payload, 512) {
    Result.Ok(reply) => {
      if len(reply) == 4 && byte_at(reply, 0) == 118 &&
         byte_at(reply, 1) == 54 && byte_at(reply, 2) == 58 &&
         byte_at(reply, 3) == 86 {
        print("udp6 exchange ok");
      } else { print("udp6 exchange payload mismatch"); }
    }
    Result.Err(e) => { print("udp6 exchange failed: " + e); }
  }
  match net_udp_exchange6_timeout(udp_addr6, UDP6_PORT, payload, 512, 1000) {
    Result.Ok(reply) => {
      if len(reply) == 4 && byte_at(reply, 3) == 86 {
        print("udp6 timeout exchange ok");
      } else { print("udp6 timeout exchange payload mismatch"); }
    }
    Result.Err(e) => { print("udp6 timeout exchange failed: " + e); }
  }
  match net_dns_ipv6("localhost", udp_addr6, UDP6_PORT) {
    Result.Ok(groups) => {
      if len(groups) == 8 && get(ref groups, 0) == 8193 &&
         get(ref groups, 1) == 3512 && net_ipv6_format(ref groups) == "2001:db8::1" {
        print("dns AAAA lookup ok");
      } else { print("dns AAAA lookup wrong address"); }
    }
    Result.Err(e) => { print("dns AAAA lookup failed: " + e); }
  }
  match net_dns_ipv6("alias.test", udp_addr6, UDP6_PORT) {
    Result.Ok(groups) => {
      if len(groups) == 8 && net_ipv6_format(ref groups) == "2001:db8::2" {
        print("dns CNAME follow ok");
      } else { print("dns CNAME follow wrong address"); }
    }
    Result.Err(e) => { print("dns CNAME follow failed: " + e); }
  }
  match net_dns_ipv4("localhost", udp_addr6, UDP6_PORT) {
    Result.Ok(ip) => {
      if ip == 2130706433 { print("dns A over IPv6 resolver ok"); }
      else { print("dns A over IPv6 resolver wrong address"); }
    }
    Result.Err(e) => { print("dns A over IPv6 resolver failed: " + e); }
  }
  let ipv6_http = http_get_host6("web.test", HTTP6_PORT, "/remote",
                                 udp_addr6, UDP6_PORT);
  if http_response_ok(ipv6_http) && ipv6_http.body == "ipv6-http-ok" {
    print("HTTP IPv6 hostname request ok");
  } else { print("HTTP IPv6 hostname request failed"); print(ipv6_http.error); }
  match net_dns_ipv6("wrong.test", udp_addr6, UDP6_PORT) {
    Result.Ok(groups) => { print("DNS accepted a mismatched question"); }
    Result.Err(error) => {
      if error == "DNS response question name mismatch" { print("DNS question mismatch rejected"); }
      else { print("DNS wrong mismatch error: " + error); }
    }
  }
  match net_dns_ipv6("truncated.test", udp_addr6, UDP6_PORT) {
    Result.Ok(groups) => { print("DNS accepted a truncated response"); }
    Result.Err(error) => {
      if error == "DNS response is truncated" { print("DNS truncated response rejected"); }
      else { print("DNS wrong truncation error: " + error); }
    }
  }
  let resolver = buffer(4);
  resolver[0] = 127;
  resolver[1] = 0;
  resolver[2] = 0;
  resolver[3] = 1;
  match net_dns_ipv4("localhost", resolver, DNS_PORT) {
    Result.Ok(ip) => {
      if ip == 2130706433 { print("dns A lookup ok"); }
      else { print("dns A lookup wrong address"); }
    }
    Result.Err(e) => { print("dns lookup failed: " + e); }
  }
  match net_dns_ipv6("localhost", resolver, DNS_PORT) {
    Result.Ok(groups) => {
      if len(groups) == 8 && net_ipv6_format(ref groups) == "::1" {
        print("dns AAAA over IPv4 resolver ok");
      } else { print("dns AAAA over IPv4 resolver wrong address"); }
    }
    Result.Err(e) => { print("dns AAAA over IPv4 resolver failed: " + e); }
  }
  match net_dns_ipv4("alias.test", resolver, DNS_PORT) {
    Result.Ok(ip) => {
      if ip == 2130706433 { print("dns A CNAME follow ok"); }
      else { print("dns A CNAME follow wrong address"); }
    }
    Result.Err(e) => { print("dns A CNAME follow failed: " + e); }
  }
  let host_response = http_get_host("localhost", HTTP_CLIENT_PORT,
                                    "/remote", resolver, DNS_PORT);
  if http_response_ok(host_response) && host_response.body == "remote-ok" {
    print("HTTP hostname request ok");
  } else { print("HTTP hostname request failed"); print(host_response.error); }
  match web_crawl_host("localhost", HTTP_CLIENT_PORT, "/start", 8,
                       resolver, DNS_PORT) {
    Result.Ok(host_pages) => {
      if len(host_pages) == 2 {
        let hostname_second = get(ref host_pages, 1);
        if hostname_second.path == "/next" { print("web hostname crawl ok"); }
        else { print("web hostname crawl wrong pages"); }
      } else { print("web hostname crawl wrong pages"); }
    }
    Result.Err(e) => { print("web hostname crawl failed: " + e); }
  }
  match net_listen(any, PORT_PLACEHOLDER) {
    Result.Ok(l) => {
      match net_connect(loopback, PORT_PLACEHOLDER) {
        Result.Ok(c) => {
          match net_accept(l) {
            Result.Ok(s) => {
              write(c, "ipv4");
              print(net_read(s, 64));
              close(c);
              close(s);
            }
            Result.Err(e) => { print("address accept failed"); }
          }
        }
        Result.Err(e) => { print("address connect failed"); }
      }
      close(l);
    }
    Result.Err(e) => { print("address listen failed: " + e); }
  }
  let web_port = PORT_PLACEHOLDER + 1;
  let routes = http_routes();
  http_routes_add(ref routes, "/echo", "world");
  match net_listen(any, web_port) {
    Result.Ok(l) => {
      match net_connect(loopback, web_port) {
        Result.Ok(c) => {
          write(c, wire_request("POST /echo HTTP/1.1", "Host: localhost" + str(rune(13)) + "\nContent-Length: 5", "hello"));
          match net_accept(l) {
            Result.Ok(s) => {
              match http_serve_routes_once(s, ref routes) {
                Result.Ok(sent) => {
                  if sent > 0 { print("http request served"); }
                  else { print("http response failed"); }
                }
                Result.Err(e) => { print("http response failed"); }
              }
              let received = http_read_response(c);
              if http_response_ok(received) && received.status == 405 &&
                 received.body == "method not allowed" {
                print("http response parsed");
              } else {
                print("http response bad");
              }
            }
            Result.Err(e) => { print("http accept failed"); }
          }
        }
        Result.Err(e) => { print("http connect failed"); }
      }
      match net_connect(loopback, web_port) {
        Result.Ok(c) => {
          write(c, wire_request("GET /echo HTTP/1.1", "Host: localhost", ""));
          match net_accept(l) {
            Result.Ok(s) => {
              match http_serve_routes_once(s, ref routes) {
                Result.Ok(sent) => { }
                Result.Err(e) => { print("route table response failed"); }
              }
              let response = http_read_response(c);
              if http_response_ok(response) && response.status == 200 &&
                 response.body == "world" {
                print("route table response parsed");
              } else { print("route table response bad"); }
            }
            Result.Err(e) => { print("route table accept failed"); }
          }
        }
        Result.Err(e) => { print("route table connect failed"); }
      }
      close(l);
    }
    Result.Err(e) => { print("http listen failed"); }
  }
  match net_listen(any, web_port + 1) {
    Result.Ok(l) => {
      match net_connect(loopback, web_port + 1) {
        Result.Ok(c) => {
          write(c, wire_request("GET /page.txt?download=1 HTTP/1.1", "Host: localhost", ""));
          match net_accept(l) {
            Result.Ok(s) => {
              match http_serve_static_text_once(s, "WWW_ROOT_PLACEHOLDER") {
                Result.Ok(sent) => {
                  if sent > 0 { print("static response sent"); }
                }
                Result.Err(e) => { print("static response failed"); }
              }
              let response = http_read_response(c);
              if http_response_ok(response) && response.status == 200 && response.body == "static-data" {
                print("static response parsed");
              } else { print("static response bad"); }
            }
            Result.Err(e) => { print("static accept failed"); }
          }
        }
        Result.Err(e) => { print("static connect failed"); }
      }
      match net_connect(loopback, web_port + 1) {
        Result.Ok(c) => {
          write(c, wire_request("GET /../secret HTTP/1.1", "Host: localhost", ""));
          match net_accept(l) {
            Result.Ok(s) => {
              match http_serve_static_text_once(s, "WWW_ROOT_PLACEHOLDER") {
                Result.Ok(sent) => { }
                Result.Err(e) => { print("traversal response failed"); }
              }
              let response = http_read_response(c);
              if http_response_ok(response) && response.status == 400 {
                print("traversal rejected");
              } else { print("traversal accepted"); }
            }
            Result.Err(e) => { print("traversal accept failed"); }
          }
        }
        Result.Err(e) => { print("traversal connect failed"); }
      }
      close(l);
    }
    Result.Err(e) => { print("static listen failed"); }
  }
}
SD
sed -i "s|WWW_ROOT_PLACEHOLDER|$TMP/www|g" "$TMP/net.sd"
sed -i "s/HTTP_CLIENT_PORT/$http_client_port/g" "$TMP/net.sd"
sed -i "s/HTTP6_PORT/$http6_port/g" "$TMP/net.sd"
sed -i "s/UDP_PORT/$udp_port/g" "$TMP/net.sd"
sed -i "s/UDP6_PORT/$udp6_port/g" "$TMP/net.sd"
sed -i "s/DNS_PORT/$dns_port/g" "$TMP/net.sd"
sed -i "s/PORT_PLACEHOLDER/$port/g" "$TMP/net.sd"
sed -i "s/IPV6_PORT/$ipv6_port/g" "$TMP/net.sd"
sed -i "s|DIR_PLACEHOLDER|$TMP/dir|g" "$TMP/net.sd"

(cd "$ROOT" && timeout 300 "$SEED0" compiler/seedc.sd -- \
    "$TMP/net.sd" "$TMP/net.elf") >"$TMP/build.out" 2>"$TMP/build.err" \
    || fail "compile failed: $(cat "$TMP/build.err")"
cat > "$TMP/timeout_probe.sd" <<'SD'
fn main() {
  let address = buffer(4);
  address[0] = 127;
  address[1] = 0;
  address[2] = 0;
  address[3] = 1;
  match net_udp_exchange_timeout(address, SILENT_UDP_PORT,
                                bytes("probe"), 64, 100) {
    Result.Ok(reply) => { die("unexpected UDP response"); }
    Result.Err(error) => { print("timeout bounded"); }
  }
}
SD
sed -i "s/SILENT_UDP_PORT/$silent_udp_port/g" "$TMP/timeout_probe.sd"
(cd "$ROOT" && timeout 300 "$SEED0" compiler/seedc.sd -- \
    "$TMP/timeout_probe.sd" "$TMP/timeout_probe.elf") \
    >"$TMP/timeout-build.out" 2>"$TMP/timeout-build.err" \
    || fail "timeout probe compile failed: $(cat "$TMP/timeout-build.err")"
chmod +x "$TMP/timeout_probe.elf"
python3 - "$TMP/timeout_probe.elf" <<'PY' || fail "configured UDP timeout was not enforced"
import subprocess, sys, time
start = time.monotonic()
try:
    result = subprocess.run([sys.argv[1]], capture_output=True, text=True,
                            timeout=1.2)
except subprocess.TimeoutExpired:
    raise SystemExit("100 ms UDP timeout exceeded 1.2 seconds")
elapsed = time.monotonic() - start
if result.returncode != 0 or result.stdout != "timeout bounded\n":
    raise SystemExit(f"probe failed: rc={result.returncode}, out={result.stdout!r}, err={result.stderr!r}")
if elapsed > 0.8:
    raise SystemExit(f"configured UDP timeout took too long: {elapsed:.3f}s")
PY
chmod +x "$TMP/net.elf"

timeout 20 "$TMP/net.elf" >"$TMP/out" 2>"$TMP/err"
rc=$?
[ "$rc" -eq 0 ] || fail "run: exit $rc ($(cat "$TMP/err")); output=$(cat "$TMP/out"); fixture=$(cat "$TMP/http-accepted" "$TMP/http-request" "$TMP/http-sent" 2>/dev/null)"

printf 'net random ok\nnet try returned read error\n3\nyes\nyes\nerr\nnet try rejected invalid size\nping\ntry eof\nipv6 loopback ok\nhttp client ok\nhttp redirect ok\nhttp redirect limit ok\nhttp cross-origin blocked\nweb crawl ok\nhttp client path checked\nbad address rejected\nudp exchange ok\nudp timeout exchange ok\nudp exchange rejected invalid timeout\nudp exchange rejected invalid size\nudp6 exchange ok\nudp6 timeout exchange ok\ndns AAAA lookup ok\ndns CNAME follow ok\ndns A over IPv6 resolver ok\nHTTP IPv6 hostname request ok\nDNS question mismatch rejected\nDNS truncated response rejected\ndns A lookup ok\ndns AAAA over IPv4 resolver ok\ndns A CNAME follow ok\nHTTP hostname request ok\nweb hostname crawl ok\nipv4\nhttp request served\nhttp response parsed\nroute table response parsed\nstatic response sent\nstatic response parsed\ntraversal rejected\n' > "$TMP/want"
cmp -s "$TMP/out" "$TMP/want" || {
    echo "seedc-net: got:" >&2
    cat "$TMP/out" >&2
    fail "read_dir or TCP output differs"
}

echo "seedc-net: ok (read_dir, TCP/UDP, HTTP framing, writes and redirects)"
bash "$ROOT/tests/net_wait_readable.sh" "$SEED0" || fail "net_wait_readable(a, b, ms) runtime probe failed"
