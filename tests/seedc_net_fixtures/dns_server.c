/* dns_server.c — DNS fixture for the seedc-net gate.
 *
 * Mirrors dns_server.py: binds 127.0.0.1:PORT, writes the readiness
 * marker, then answers six queries: alias.test gets a CNAME to
 * target.test, AAAA gets ::1 and A gets 127.0.0.1; a localhost A query
 * also receives a spoofed 10.0.0.1 answer from a second socket.
 *
 *   dns_server PORT MARKER
 */
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>

static int append(unsigned char *out, int at, const void *src, int n) {
  memcpy(out + at, src, (size_t)n);
  return at + n;
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: dns_server PORT MARKER\n");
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

  for (int round = 0; round < 6; round++) {
    unsigned char query[4096];
    struct sockaddr_in peer;
    socklen_t peer_len = sizeof peer;
    ssize_t got = recvfrom(fd, query, sizeof query, 0,
                           (struct sockaddr *)&peer, &peer_len);
    if (got < 0) { perror("recvfrom"); return 1; }
    int end = 12;
    char labels[32][64];
    int label_count = 0;
    while (end < got && query[end] != 0) {
      int size = query[end];
      int n = size < 63 ? size : 63;
      for (int k = 0; k < n; k++) {
        unsigned char c = query[end + 1 + k];
        if (c >= 'A' && c <= 'Z') c = (unsigned char)(c + 32);
        labels[label_count][k] = (char)c;
      }
      labels[label_count][n] = 0;
      label_count++;
      end += size + 1;
    }
    int qend = end + 5;
    int hi = query[qend - 4];
    int lo = query[qend - 3];
    int is_a = (hi == 0 && lo == 1);
    int is_aaaa = (hi == 0 && lo == 28);
    int alias = label_count == 2 && strcmp(labels[0], "alias") == 0 &&
                strcmp(labels[1], "test") == 0;
    int localhost = label_count == 1 && strcmp(labels[0], "localhost") == 0;

    unsigned char out[4096];
    int at = 0;
    at = append(out, at, query, 2);
    static const unsigned char flags[] = {0x81, 0x80};
    at = append(out, at, flags, 2);
    at = append(out, at, query + 4, 2);
    static const unsigned char counts[] = {0x00, 0x01, 0x00, 0x00, 0x00, 0x00};
    at = append(out, at, counts, 6);
    at = append(out, at, query + 12, qend - 12);
    if (alias) {
      static const unsigned char cname[] = {0x06, 't', 'a', 'r', 'g', 'e', 't',
                                            0x04, 't', 'e', 's', 't', 0x00};
      unsigned char rec[32];
      int b = 0;
      rec[b++] = 0xc0; rec[b++] = 0x0c;
      rec[b++] = 0x00; rec[b++] = 0x05;
      rec[b++] = 0x00; rec[b++] = 0x01;
      rec[b++] = 0x00; rec[b++] = 0x00;
      rec[b++] = 0x00; rec[b++] = 0x3c;
      rec[b++] = 0x00; rec[b++] = (unsigned char)sizeof cname;
      memcpy(rec + b, cname, sizeof cname);
      at = append(out, at, rec, b + (int)sizeof cname);
    } else if (is_aaaa) {
      static const unsigned char rec[] = {
          0xc0, 0x0c, 0x00, 0x1c, 0x00, 0x01, 0x00, 0x00,
          0x00, 0x3c, 0x00, 0x10, 0, 0, 0, 0, 0, 0, 0, 0,
          0, 0, 0, 0, 0, 0, 0, 1};
      at = append(out, at, rec, sizeof rec);
    } else {
      static const unsigned char rec[] = {
          0xc0, 0x0c, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
          0x00, 0x3c, 0x00, 0x04, 0x7f, 0x00, 0x00, 0x01};
      at = append(out, at, rec, sizeof rec);
    }

    if (localhost && is_a) {
      int rogue = socket(AF_INET, SOCK_DGRAM, 0);
      if (rogue >= 0) {
        unsigned char spoof[4096];
        int sat = 0;
        sat = append(spoof, sat, query, 2);
        sat = append(spoof, sat, flags, 2);
        sat = append(spoof, sat, query + 4, 2);
        sat = append(spoof, sat, counts, 6);
        sat = append(spoof, sat, query + 12, qend - 12);
        static const unsigned char rec[] = {
            0xc0, 0x0c, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
            0x00, 0x3c, 0x00, 0x04, 0x0a, 0x00, 0x00, 0x01};
        sat = append(spoof, sat, rec, sizeof rec);
        struct sockaddr_in local;
        memset(&local, 0, sizeof local);
        local.sin_family = AF_INET;
        local.sin_addr.s_addr = htonl(0x7f000001u);
        bind(rogue, (struct sockaddr *)&local, sizeof local);
        sendto(rogue, spoof, (size_t)sat, 0, (struct sockaddr *)&peer, peer_len);
        close(rogue);
      }
    }
    if (sendto(fd, out, (size_t)at, 0, (struct sockaddr *)&peer, peer_len) < 0) {
      perror("sendto");
      return 1;
    }
  }
  close(fd);
  return 0;
}
