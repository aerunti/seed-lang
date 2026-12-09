/* sweep.c — C control for sweep.sd: a fresh malloc/free of 8 values each
 * round, scored through a pointer; seed-core builds a List[int], deep-copies
 * it into `score` and destroys it at scope exit. n arrives on stdin: rounds. */
#include <stdio.h>
#include <stdlib.h>

static long long read_number(void) {
  long long value = 0, c;
  while ((c = getchar()) != EOF) {
    if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
  }
  return value;
}

static long long score(const long long *v, int n) {
  long long acc = 0;
  for (int i = 0; i < n; ++i) acc += v[i] * ((i % 8) + 1);
  return acc;
}

int main(void) {
  long long rounds = read_number();
  long long v = 1, total = 0;
  for (long long i = 0; i < rounds; ++i) {
    long long *xs = malloc(8 * sizeof *xs);
    if (xs == NULL) { fprintf(stderr, "alloc\n"); return 1; }
    for (int k = 0; k < 8; ++k) {
      v = (v * 1103515245 + 12345) % 2147483647;
      xs[k] = v % 1000;
    }
    total += score(xs, 8);
    free(xs);
  }
  printf("%lld\n", total);
  return 0;
}
