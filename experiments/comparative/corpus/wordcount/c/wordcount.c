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

  unsigned long long lines = 0, words = 0;
  int in_word = 0;
  for (size_t i = 0; i < len; ++i) {
    unsigned char c = buf[i];
    if (c == '\n') lines += 1;
    if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
      in_word = 0;
    } else if (!in_word) {
      words += 1;
      in_word = 1;
    }
  }
  if (len > 0 && buf[len - 1] != '\n') lines += 1;
  printf("%llu %llu %zu\n", lines, words, len);
  return 0;
}
