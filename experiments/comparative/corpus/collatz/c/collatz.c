/* collatz.c — longest total stopping time below n. n arrives on stdin. */
#include <stdio.h>

static long long read_number(void) {
  long long value = 0, c;
  while ((c = getchar()) != EOF) {
    if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
  }
  return value;
}

static long long steps(long long value) {
  long long count = 0;
  while (value > 1) {
    if (value % 2 == 0) value = value / 2;
    else value = 3 * value + 1;
    count += 1;
  }
  return count;
}

int main(void) {
  long long n = read_number();
  long long best = 0;
  for (long long i = 1; i < n; ++i) {
    long long s = steps(i);
    if (s > best) best = s;
  }
  printf("%lld\n", best);
  return 0;
}
