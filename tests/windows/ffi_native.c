#include <stdint.h>
#include <stdbool.h>
#include <windows.h>

__declspec(dllexport) int64_t seed_add(int64_t a, int64_t b) {
  return a + b;
}

__declspec(dllexport) bool seed_six(int64_t a, int64_t b, int64_t c,
                                    int64_t d, int64_t e, int64_t f) {
  return a == 1 && b == 2 && c == 3 && d == 4 && e == 5 && f == 6;
}

__declspec(dllexport) int64_t seed_byte(const uint8_t *p) {
  return p ? p[0] : -1;
}

static _Thread_local int64_t seed_tls_value;

__declspec(dllexport) bool seed_tls_isolated(int64_t value) {
  seed_tls_value = value;
  Sleep(20);
  return seed_tls_value == value;
}
