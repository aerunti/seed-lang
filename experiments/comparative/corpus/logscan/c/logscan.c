#include <stdio.h>
#include <stdlib.h>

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

  unsigned long long lines = 0, errors = 0, warns = 0;
  for (size_t i = 0; i < len; ++i) {
    if (buf[i] == '\n') lines += 1;
    if (i + 4 < len && buf[i] == 'E' && buf[i + 1] == 'R' &&
        buf[i + 2] == 'R' && buf[i + 3] == 'O' && buf[i + 4] == 'R') {
      errors += 1;
    }
    if (i + 3 < len && buf[i] == 'W' && buf[i + 1] == 'A' &&
        buf[i + 2] == 'R' && buf[i + 3] == 'N') {
      warns += 1;
    }
  }
  if (len > 0 && buf[len - 1] != '\n') lines += 1;
  printf("%llu %llu %llu\n", lines, errors, warns);
  return 0;
}
