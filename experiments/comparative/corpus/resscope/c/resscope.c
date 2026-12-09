/* resscope.c — C control for resscope.sd: open, write, close of a 4 KiB
 * buffer each round; the checksum is read back before the buffer dies.
 * n arrives on stdin: rounds. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static long long read_number(void) {
  long long value = 0, c;
  while ((c = getchar()) != EOF) {
    if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
  }
  return value;
}

int main(void) {
  long long rounds = read_number();
  unsigned char *b = malloc(4096);
  if (b == NULL) { fprintf(stderr, "alloc\n"); return 1; }
  memset(b, 0, 4096);
  long long v = 1, acc = 0;
  for (long long i = 0; i < rounds; ++i) {
    for (int j = 0; j < 16; ++j) {
      v = (v * 1103515245 + 12345) % 2147483647;
      b[j] = (unsigned char)(v % 251);
    }
    FILE *f = fopen("/dev/null", "wb");
    if (f == NULL) { fprintf(stderr, "open\n"); return 1; }
    if (fwrite(b, 1, 4096, f) != 4096) { fprintf(stderr, "write\n"); return 1; }
    fclose(f);
    acc += b[0] + b[15];
  }
  printf("%lld\n", acc);
  free(b);
  return 0;
}
