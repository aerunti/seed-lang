/* fib.c — naive recursive Fibonacci of n. n arrives on stdin. */
#include <stdio.h>

static long long read_number(void) {
  long long value = 0, c;
  while ((c = getchar()) != EOF) {
    if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
  }
  return value;
}

static long long fib(long long n) {
  if (n <= 1) return n;
  return fib(n - 1) + fib(n - 2);
}

int main(void) {
  long long n = read_number();
  printf("%lld\n", fib(n));
  return 0;
}
