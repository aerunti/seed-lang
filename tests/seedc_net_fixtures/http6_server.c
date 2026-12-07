/* http6_server.c — IPv6 HTTP fixture for the seedc-net gate.
 *
 * Mirrors http6_server.py: binds ::1:PORT with SO_REUSEADDR, writes the
 * readiness marker, accepts one connection, reads the request headers and
 * answers 200 with the "ipv6-http-ok" body.
 *
 *   http6_server PORT MARKER
 */
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>

static int send_all(int fd, const char *data, size_t len) {
  size_t sent = 0;
  while (sent < len) {
    ssize_t n = send(fd, data + sent, len - sent, 0);
    if (n <= 0) return -1;
    sent += (size_t)n;
  }
  return 0;
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: http6_server PORT MARKER\n");
    return 2;
  }
  int port = atoi(argv[1]);
  const char *marker = argv[2];
  int fd = socket(AF_INET6, SOCK_STREAM, 0);
  if (fd < 0) { perror("socket"); return 1; }
  int one = 1;
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
  struct sockaddr_in6 addr;
  memset(&addr, 0, sizeof addr);
  addr.sin6_family = AF_INET6;
  addr.sin6_port = htons((unsigned short)port);
  addr.sin6_addr = in6addr_loopback;
  if (bind(fd, (struct sockaddr *)&addr, sizeof addr) < 0) {
    perror("bind");
    return 1;
  }
  if (listen(fd, 1) < 0) { perror("listen"); return 1; }
  FILE *ready = fopen(marker, "w");
  if (ready == NULL) { perror("marker"); return 1; }
  fclose(ready);

  int c = accept(fd, NULL, NULL);
  if (c < 0) { perror("accept"); return 1; }
  char data[4096];
  size_t have = 0;
  while (have < sizeof data - 1) {
    ssize_t n = recv(c, data + have, sizeof data - 1 - have, 0);
    if (n <= 0) break;
    have += (size_t)n;
    data[have] = 0;
    if (strstr(data, "\r\n\r\n") != NULL) break;
  }
  const char *body = "ipv6-http-ok";
  char response[256];
  int at = snprintf(response, sizeof response,
                    "HTTP/1.1 200 OK\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n%s",
                    strlen(body), body);
  if (at < 0 || at >= (int)sizeof response) { close(c); return 1; }
  if (send_all(c, response, (size_t)at) != 0) { perror("send"); return 1; }
  close(c);
  close(fd);
  return 0;
}
