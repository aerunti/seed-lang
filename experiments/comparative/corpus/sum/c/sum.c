/* sum.c — Σ i for i in [0,n). n arrives on stdin so no compiler can close the
 * form: every target does the same per-iteration work.
 */
#include <stdio.h>

static long long read_number(void) {
  long long value = 0, c;
  while ((c = getchar()) != EOF) {
    if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
  }
  return value;
}

int main(void) {
  long long n = read_number();
  long long total = 0;
  for (long long i = 0; i < n; ++i) total += i;
  printf("%lld\n", total);
  return 0;
}
