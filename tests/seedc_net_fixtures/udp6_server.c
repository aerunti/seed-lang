/* udp6_server.c — IPv6 UDP fixture for the seedc-net gate.
 *
 * Mirrors udp6_server.py: binds ::1:PORT, writes the readiness marker,
 * echoes two datagrams with the "v6:" prefix, then serves seven crafted
 * DNS queries (A, AAAA with web/target/alias/truncated/wrong cases) and a
 * spoofed reply from a second socket for localhost/AAAA.
 *
 *   udp6_server PORT MARKER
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
  if (argc != 3) {
    fprintf(stderr, "usage: udp6_server PORT MARKER\n");
    return 2;
  }
  int port = atoi(argv[1]);
  const char *marker = argv[2];
  int fd = socket(AF_INET6, SOCK_DGRAM, 0);
  if (fd < 0) { perror("socket"); return 1; }
  struct sockaddr_in6 addr;
  memset(&addr, 0, sizeof addr);
  addr.sin6_family = AF_INET6;
  addr.sin6_port = htons((unsigned short)port);
  addr.sin6_addr = in6addr_loopback;
  if (bind(fd, (struct sockaddr *)&addr, sizeof addr) < 0) {
    perror("bind");
    return 1;
  }
  FILE *ready = fopen(marker, "w");
  if (ready == NULL) { perror("marker"); return 1; }
  fclose(ready);

  char buf[4096];
  char reply[4096];
  for (int i = 0; i < 2; i++) {
    struct sockaddr_in6 peer;
    socklen_t peer_len = sizeof peer;
    ssize_t got = recvfrom(fd, buf, sizeof buf, 0,
                           (struct sockaddr *)&peer, &peer_len);
    if (got < 0) { perror("recvfrom"); return 1; }
    reply[0] = 'v';
    reply[1] = '6';
    reply[2] = ':';
    memcpy(reply + 3, buf, (size_t)got);
    if (sendto(fd, reply, (size_t)got + 3, 0,
               (struct sockaddr *)&peer, peer_len) < 0) {
      perror("sendto");
      return 1;
    }
  }

  for (int round = 0; round < 7; round++) {
    unsigned char query[4096];
    struct sockaddr_in6 peer;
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
    if (!is_a && !is_aaaa) {
      fprintf(stderr, "unexpected DNS query type\n");
      return 1;
    }
    int is_name = label_count == 2 && strcmp(labels[1], "test") == 0;
    int wrong = is_name && strcmp(labels[0], "wrong") == 0;
    int truncated = is_name && strcmp(labels[0], "truncated") == 0;
    int alias = is_name && strcmp(labels[0], "alias") == 0;
    int target = is_name && strcmp(labels[0], "target") == 0;
    int web = is_name && strcmp(labels[0], "web") == 0;
    int localhost = label_count == 1 && strcmp(labels[0], "localhost") == 0;

    unsigned char out[4096];
    int at = 0;
    unsigned char question[4096];
    int qlen = 0;
    memcpy(question, query + 12, (size_t)(qend - 12));
    qlen = qend - 12;
    if (wrong) {
      /* first label "wrong" (6+1) becomes "other" (6+1): same length */
      memcpy(question, "\x05other", 6);
    }
    const unsigned char *answer = NULL;
    int alen = 0;
    unsigned char a6[16];
    unsigned char abuf[64];
    int acount = 1;
    unsigned char flags_hi = 0x81;
    unsigned char flags_lo = 0x80;
    if (is_a) {
      static const unsigned char a_rec[] = {
          0xc0, 0x0c, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
          0x00, 0x3c, 0x00, 0x04, 0x7f, 0x00, 0x00, 0x01};
      answer = a_rec;
      alen = (int)sizeof a_rec;
    } else if (truncated) {
      flags_hi = 0x83;
      acount = 0;
      answer = NULL;
      alen = 0;
    } else if (alias) {
      static const unsigned char cname[] = {0x06, 't', 'a', 'r', 'g', 'e', 't',
                                            0xc0, 0x12};
      int b = 0;
      abuf[b++] = 0xc0; abuf[b++] = 0x0c;
      abuf[b++] = 0x00; abuf[b++] = 0x05;
      abuf[b++] = 0x00; abuf[b++] = 0x01;
      abuf[b++] = 0x00; abuf[b++] = 0x00;
      abuf[b++] = 0x00; abuf[b++] = 0x3c;
      abuf[b++] = 0x00; abuf[b++] = (unsigned char)sizeof cname;
      memcpy(abuf + b, cname, sizeof cname);
      alen = b + (int)sizeof cname;
      answer = abuf;
    } else {
      const char *address = "2001:db8::1";
      if (wrong) address = "2001:db8::9";
      else if (target) address = "2001:db8::2";
      else if (web) address = "::1";
      if (inet_pton(AF_INET6, address, a6) != 1) {
        fprintf(stderr, "inet_pton failed\n");
        return 1;
      }
      int b = 0;
      abuf[b++] = 0xc0; abuf[b++] = 0x0c;
      abuf[b++] = 0x00; abuf[b++] = 0x1c;
      abuf[b++] = 0x00; abuf[b++] = 0x01;
      abuf[b++] = 0x00; abuf[b++] = 0x00;
      abuf[b++] = 0x00; abuf[b++] = 0x3c;
      abuf[b++] = 0x00; abuf[b++] = 0x10;
      memcpy(abuf + b, a6, 16);
      alen = b + 16;
      answer = abuf;
    }
    at = append(out, at, query, 2);
    unsigned char flags[2] = {flags_hi, flags_lo};
    at = append(out, at, flags, 2);
    at = append(out, at, query + 4, 2);
    unsigned char an[2] = {0, (unsigned char)(acount ? 1 : 0)};
    at = append(out, at, an, 2);
    unsigned char zeros[4] = {0, 0, 0, 0};
    at = append(out, at, zeros, 4);
    at = append(out, at, question, qlen);
    if (answer != NULL) at = append(out, at, answer, alen);

    if (localhost && is_aaaa) {
      int rogue = socket(AF_INET6, SOCK_DGRAM, 0);
      if (rogue >= 0) {
        unsigned char spoof[4096];
        int sat = 0;
        sat = append(spoof, sat, query, 2);
        unsigned char sf[2] = {0x81, 0x80};
        sat = append(spoof, sat, sf, 2);
        sat = append(spoof, sat, query + 4, 2);
        unsigned char sa[2] = {0, 1};
        sat = append(spoof, sat, sa, 2);
        sat = append(spoof, sat, zeros, 4);
        sat = append(spoof, sat, question, qlen);
        static const unsigned char rec[] = {
            0xc0, 0x0c, 0x00, 0x1c, 0x00, 0x01, 0x00, 0x00,
            0x00, 0x3c, 0x00, 0x10};
        sat = append(spoof, sat, rec, sizeof rec);
        unsigned char dead[16];
        inet_pton(AF_INET6, "2001:db8::dead", dead);
        sat = append(spoof, sat, dead, 16);
        struct sockaddr_in6 local;
        memset(&local, 0, sizeof local);
        local.sin6_family = AF_INET6;
        local.sin6_addr = in6addr_loopback;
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
