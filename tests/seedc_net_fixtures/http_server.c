/* http_server.c — HTTP fixture for the seedc-net gate.
 *
 * Mirrors http_server.py: binds 127.0.0.1:PORT with SO_REUSEADDR, writes
 * the readiness marker, then serves ten requests. /redirect and
 * /cross-redirect answer 302 with a Location; /remote, /start and any
 * other path answer 200 with the same bodies as the Python fixture.
 *
 *   http_server PORT MARKER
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
    fprintf(stderr, "usage: http_server PORT MARKER\n");
    return 2;
  }
  int port = atoi(argv[1]);
  const char *marker = argv[2];
  int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) { perror("socket"); return 1; }
  int one = 1;
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof addr);
  addr.sin_family = AF_INET;
  addr.sin_port = htons((unsigned short)port);
  addr.sin_addr.s_addr = htonl(0x7f000001u);
  if (bind(fd, (struct sockaddr *)&addr, sizeof addr) < 0) {
    perror("bind");
    return 1;
  }
  if (listen(fd, 4) < 0) { perror("listen"); return 1; }
  FILE *ready = fopen(marker, "w");
  if (ready == NULL) { perror("marker"); return 1; }
  fclose(ready);

  for (int i = 0; i < 10; i++) {
    int c = accept(fd, NULL, NULL);
    if (c < 0) { perror("accept"); return 1; }
    char data[8192];
    size_t have = 0;
    int done = 0;
    while (!done && have < sizeof data - 1) {
      ssize_t n = recv(c, data + have, sizeof data - 1 - have, 0);
      if (n <= 0) break;
      have += (size_t)n;
      data[have] = 0;
      if (strstr(data, "\r\n\r\n") != NULL) done = 1;
    }
    data[have] = 0;
    char path[512];
    path[0] = 0;
    {
      char *sp1 = strchr(data, ' ');
      if (sp1 != NULL) {
        char *sp2 = strchr(sp1 + 1, ' ');
        if (sp2 != NULL) {
          size_t n = (size_t)(sp2 - (sp1 + 1));
          if (n >= sizeof path) n = sizeof path - 1;
          memcpy(path, sp1 + 1, n);
          path[n] = 0;
        }
      }
    }
    char response[4096];
    int at = 0;
    if (strcmp(path, "/redirect") == 0 || strcmp(path, "/cross-redirect") == 0) {
      const char *body = "redirecting";
      const char *location = strcmp(path, "/redirect") == 0 ? "../remote"
                                                            : "http://outside.test/";
      at = snprintf(response, sizeof response,
                    "HTTP/1.1 302 Found\r\nLocation: %s\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n%s",
                    location, strlen(body), body);
    } else {
      const char *body = "<p>last page</p>";
      if (strcmp(path, "/remote") == 0) body = "remote-ok";
      else if (strcmp(path, "/start") == 0)
        body = "<a href='/next'>next</a><a href='https://outside.test/'>outside</a><a href='/next'>again</a>";
      at = snprintf(response, sizeof response,
                    "HTTP/1.1 200 OK\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n%s",
                    strlen(body), body);
    }
    if (at < 0 || at >= (int)sizeof response) { close(c); return 1; }
    if (send_all(c, response, (size_t)at) != 0) { perror("send"); return 1; }
    close(c);
  }
  close(fd);
  return 0;
}
