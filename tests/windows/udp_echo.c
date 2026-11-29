#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
  if (argc != 4) return 2;
  int family = strcmp(argv[1], "6") == 0 ? AF_INET6 : AF_INET;
  unsigned short port = (unsigned short)atoi(argv[2]);
  WSADATA data;
  if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return 3;
  SOCKET s = socket(family, SOCK_DGRAM, IPPROTO_UDP);
  if (s == INVALID_SOCKET) return 4;
  int rc;
  if (family == AF_INET6) {
    struct sockaddr_in6 a;
    memset(&a, 0, sizeof(a));
    a.sin6_family = AF_INET6;
    a.sin6_port = htons(port);
    a.sin6_addr = in6addr_loopback;
    rc = bind(s, (struct sockaddr *)&a, sizeof(a));
  } else {
    struct sockaddr_in a;
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_port = htons(port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    rc = bind(s, (struct sockaddr *)&a, sizeof(a));
  }
  if (rc == SOCKET_ERROR) return 5;
  FILE *ready = fopen(argv[3], "wb");
  if (!ready) return 6;
  fclose(ready);
  char buf[64];
  struct sockaddr_storage peer;
  int peer_len = sizeof(peer);
  int n = recvfrom(s, buf, sizeof(buf), 0, (struct sockaddr *)&peer, &peer_len);
  if (n != 4 || memcmp(buf, "ping", 4) != 0) { fprintf(stderr, "unexpected datagram n=%d bytes=%02x %02x %02x %02x\\n", n, (unsigned char)buf[0], (unsigned char)buf[1], (unsigned char)buf[2], (unsigned char)buf[3]); return 7; }
  n = sendto(s, "pong", 4, 0, (struct sockaddr *)&peer, peer_len);
  closesocket(s);
  WSACleanup();
  return n == 4 ? 0 : 8;
}
