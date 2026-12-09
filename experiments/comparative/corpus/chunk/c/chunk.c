/* chunk.c — C control for chunk.sd: same answer, opposite memory policy.
 * The checksum function reads each 64-byte slice through pointer+length;
 * seed-core passes the slice by value. The measured gap is the per-call
 * copy of `bytes`, not the algorithm. n arrives on stdin.
 */
#include <stdio.h>
#include <stdlib.h>

static long long read_number(void) {
  long long value = 0, c;
  while ((c = getchar()) != EOF) {
    if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
  }
  return value;
}

static long long checksum(const unsigned char *b, int n) {
  long long acc = 0;
  for (int i = 0; i < n; ++i) acc += (long long)b[i] * ((i % 7) + 1);
  return acc;
}

int main(void) {
  long long n64 = read_number();
  int n = (int)n64;
  unsigned char *data = malloc((size_t)n);
  if (data == NULL) { fprintf(stderr, "alloc\n"); return 1; }

  long long v = 1;
  for (int i = 0; i < n; ++i) {
    v = (v * 1103515245 + 12345) % 2147483647;
    data[i] = (unsigned char)(v % 256);
  }

  long long total = 0;
  for (int off = 0; off < n; ) {
    int hi = off + 64;
    if (hi > n) hi = n;
    total += checksum(data + off, hi - off);
    off = hi;
  }
  printf("%lld\n", total);
  free(data);
  return 0;
}
