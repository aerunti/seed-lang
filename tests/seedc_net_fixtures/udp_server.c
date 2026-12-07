/* udp_server.c — UDP echo fixture for the seedc-net gate.
 *
 * C replacement for udp_server.py: binds 127.0.0.1:PORT, writes an empty
 * readiness marker, then answers two datagrams with 0x12 0x34 + payload.
 * The first request body is also written to MARKER.request for the gate.
 *
 *   udp_server PORT MARKER
 */
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>

int main(int argc, char **argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: udp_server PORT MARKER\n");
    return 2;
  }
  int port = atoi(argv[1]);
  const char *marker = argv[2];
  int fd = socket(AF_INET, SOCK_DGRAM, 0);
  if (fd < 0) { perror("socket"); return 1; }
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof addr);
  addr.sin_family = AF_INET;
  addr.sin_port = htons((unsigned short)port);
  addr.sin_addr.s_addr = htonl(0x7f000001u);
  if (bind(fd, (struct sockaddr *)&addr, sizeof addr) < 0) {
    perror("bind");
    return 1;
  }
  FILE *ready = fopen(marker, "w");
  if (ready == NULL) { perror("marker"); return 1; }
  fclose(ready);

  char request[2048];
  char reply[2050];
  for (int i = 0; i < 2; i++) {
    struct sockaddr_in peer;
    socklen_t peer_len = sizeof peer;
    ssize_t got = recvfrom(fd, request, sizeof request, 0,
                           (struct sockaddr *)&peer, &peer_len);
    if (got < 0) { perror("recvfrom"); return 1; }
    if (i == 0) {
      char path[4096];
      snprintf(path, sizeof path, "%s.request", marker);
      FILE *cap = fopen(path, "wb");
      if (cap == NULL) { perror("request"); return 1; }
      fwrite(request, 1, (size_t)got, cap);
      fclose(cap);
    }
    reply[0] = 0x12;
    reply[1] = 0x34;
    memcpy(reply + 2, request, (size_t)got);
    if (sendto(fd, reply, (size_t)got + 2, 0,
               (struct sockaddr *)&peer, peer_len) < 0) {
      perror("sendto");
      return 1;
    }
  }
  close(fd);
  return 0;
}
