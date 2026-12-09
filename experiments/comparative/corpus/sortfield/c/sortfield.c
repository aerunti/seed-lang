#include <stdio.h>
#include <stdlib.h>

static int cmp(const void *pa, const void *pb) {
  long long a = *(const long long *)pa;
  long long b = *(const long long *)pb;
  return (a > b) - (a < b);
}

int main(void) {
  size_t cap = 1 << 16, len = 0;
  unsigned char *buf = malloc(cap);
  if (buf == NULL) return 1;
  for (;;) {
    if (len == cap) {
      cap *= 2;
      unsigned char *next = realloc(buf, cap);
      if (next == NULL) return 1;
      buf = next;
    }
    size_t got = fread(buf + len, 1, cap - len, stdin);
    len += got;
    if (got == 0) break;
  }

  long long count = 0;
  for (size_t i = 0; i < len; ++i) if (buf[i] == '\n') count += 1;
  if (len > 0 && buf[len - 1] != '\n') count += 1;

  long long *keys = malloc((size_t)count * sizeof(long long));
  if (keys == NULL && count > 0) return 1;
  long long line = 0;
  size_t pos = 0;
  while (line < count) {
    long long key = 0;
    while (pos < len && buf[pos] != '\t') {
      unsigned char c = buf[pos];
      if (c >= '0' && c <= '9') key = key * 10 + (c - '0');
      pos += 1;
    }
    keys[line++] = key;
    while (pos < len && buf[pos] != '\n') pos += 1;
    pos += 1;
  }

  if (count == 0) {
    puts("0 0 0 0 0");
    return 0;
  }
  qsort(keys, (size_t)count, sizeof(long long), cmp);
  long long sum = 0;
  for (long long i = 0; i < count; i += 100) sum += keys[i];
  printf("%lld %lld %lld %lld %lld\n", count, keys[0], keys[count - 1],
         keys[count / 2], sum);
  return 0;
}
