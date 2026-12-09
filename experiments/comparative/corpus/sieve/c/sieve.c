/* sieve.c — Eratosthenes over one byte per candidate. n arrives on stdin.
 * The structure is fixed so that every target does the same three passes:
 * zeroed allocation, fill ones, mark composites, count ones.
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

int main(void) {
  long long n = read_number();
  unsigned char *flags = calloc((size_t)n, 1);
  if (flags == NULL) { fprintf(stderr, "alloc\n"); return 1; }
  for (long long i = 2; i < n; ++i) flags[i] = 1;
  for (long long p = 2; p * p < n; ++p) {
    if (flags[p] == 1) {
      for (long long m = p * p; m < n; m += p) flags[m] = 0;
    }
  }
  long long count = 0;
  for (long long i = 2; i < n; ++i) {
    if (flags[i] == 1) count += 1;
  }
  printf("%lld\n", count);
  free(flags);
  return 0;
}
