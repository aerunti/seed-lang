/* silent_udp_server.c — silent UDP fixture for the seedc-net gate.
 *
 * C replacement for silent_udp_server.py: binds 127.0.0.1:PORT, writes an
 * empty readiness marker, consumes one datagram and stays quiet for two
 * seconds so the client's receive timeout is the observable behaviour.
 *
 *   silent_udp_server PORT MARKER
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
    fprintf(stderr, "usage: silent_udp_server PORT MARKER\n");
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
  struct sockaddr_in peer;
  socklen_t peer_len = sizeof peer;
  if (recvfrom(fd, request, sizeof request, 0,
               (struct sockaddr *)&peer, &peer_len) < 0) {
    perror("recvfrom");
    return 1;
  }
  sleep(2);
  close(fd);
  return 0;
}
