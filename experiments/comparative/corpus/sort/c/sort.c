/* sort.c — deterministic LCG bytes in [0,250], in-place heapsort, then four
 * observations of the sorted result. n arrives on stdin.
 *
 * The sift-down is written twice on purpose: passing the buffer to a function
 * copies it in seed-core (`bytes` is a value), which would measure the copy
 * instead of the sort.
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
  unsigned char *a = malloc((size_t)n);
  if (a == NULL) { fprintf(stderr, "alloc\n"); return 1; }

  long long v = 1;
  for (long long i = 0; i < n; ++i) {
    v = (v * 1103515245 + 12345) % 2147483647;
    a[i] = (unsigned char)(v % 251);
  }

  long long start = n / 2 - 1;
  while (start >= 0) {
    long long root = start;
    while (root * 2 + 1 < n) {
      long long child = root * 2 + 1;
      if (child + 1 < n && a[child] < a[child + 1]) child += 1;
      if (a[root] >= a[child]) break;
      unsigned char t = a[root]; a[root] = a[child]; a[child] = t;
      root = child;
    }
    start -= 1;
  }

  long long end = n - 1;
  while (end > 0) {
    unsigned char t = a[0]; a[0] = a[end]; a[end] = t;
    long long root = 0;
    while (root * 2 + 1 < end) {
      long long child = root * 2 + 1;
      if (child + 1 < end && a[child] < a[child + 1]) child += 1;
      if (a[root] >= a[child]) break;
      unsigned char s = a[root]; a[root] = a[child]; a[child] = s;
      root = child;
    }
    end -= 1;
  }

  long long runs = 1;
  for (long long i = 1; i < n; ++i) {
    if (a[i] != a[i - 1]) runs += 1;
  }
  printf("%lld\n%lld\n%lld\n%lld\n",
         (long long)a[0], (long long)a[n / 2], (long long)a[n - 1], runs);
  free(a);
  return 0;
}
