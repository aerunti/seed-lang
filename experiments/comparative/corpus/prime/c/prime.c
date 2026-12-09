/* prime.c — count primes below n by 6k±1 trial division. n arrives on stdin. */
#include <stdio.h>

static long long read_number(void) {
  long long value = 0, c;
  while ((c = getchar()) != EOF) {
    if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
  }
  return value;
}

static int is_prime(long long value) {
  if (value <= 1) return 0;
  if (value <= 3) return 1;
  if (value % 2 == 0) return 0;
  if (value % 3 == 0) return 0;
  for (long long d = 5; d * d <= value; d += 6) {
    if (value % d == 0) return 0;
    if (value % (d + 2) == 0) return 0;
  }
  return 1;
}

int main(void) {
  long long n = read_number();
  long long count = 0;
  for (long long i = 2; i < n; ++i) {
    if (is_prime(i)) count += 1;
  }
  printf("%lld\n", count);
  return 0;
}
