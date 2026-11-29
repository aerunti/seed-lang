/* seed0 — shared utilities: interning, fatal diagnostics, source loading. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "seed0.h"

void *xmalloc(size_t n) {
    void *p = malloc(n ? n : 1);
    if (!p) {
        fprintf(stderr, "seed: out of memory\n");
        exit(1);
    }
    return p;
}

void *xrealloc(void *p, size_t n) {
    void *q = realloc(p, n ? n : 1);
    if (!q) {
        fprintf(stderr, "seed: out of memory\n");
        exit(1);
    }
    return q;
}

char *xfmt(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    va_list ap2;
    va_copy(ap2, ap);
    int n = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);
    char *buf = xmalloc((size_t)n + 1);
    vsnprintf(buf, (size_t)n + 1, fmt, ap2);
    va_end(ap2);
    return buf;
}

_Noreturn void die_syntax(const char *path, int line, int col, const char *msg) {
    fprintf(stderr, "%s:%d:%d: syntax error: %s\n", path, line, col, msg);
    exit(1);
}

_Noreturn void die_type(const char *path, int line, int col, const char *msg) {
    fprintf(stderr, "%s:%d:%d: type error: %s\n", path, line, col, msg);
    exit(1);
}

/* ------------------------------------------------------------------ intern */

#define INTERN_BUCKETS 4096
static Interned *intern_buckets[INTERN_BUCKETS];

static uint64_t fnv1a(const char *data, int len) {
    uint64_t h = 1469598103934665603ULL;
    for (int i = 0; i < len; i++) {
        h ^= (unsigned char)data[i];
        h *= 1099511628211ULL;
    }
    return h;
}

Interned *intern_text(const char *data, int len) {
    uint64_t h = fnv1a(data, len);
    Interned *e = intern_buckets[h % INTERN_BUCKETS];
    for (; e; e = e->next) {
        if (e->len == len && memcmp(e->text, data, (size_t)len) == 0)
            return e;
    }
    e = xmalloc(sizeof(Interned));
    char *copy = xmalloc((size_t)len + 1);
    memcpy(copy, data, (size_t)len);
    copy[len] = '\0';
    e->text = copy;
    e->len = len;
    e->id = intern_count++;
    e->next = intern_buckets[h % INTERN_BUCKETS];
    intern_buckets[h % INTERN_BUCKETS] = e;
    return e;
}

int intern_count = 0;

Interned *intern_cstr(const char *s) {
    return intern_text(s, (int)strlen(s));
}

/* ------------------------------------------------------------- source load */

static bool utf8_seq(const unsigned char *s, int len, int i, int *size) {
    unsigned char c = s[i];
    if (c < 0x80) { *size = 1; return true; }
    if (c < 0xC2) return false;
    if (c < 0xE0) {
        if (i + 1 >= len || (s[i+1] & 0xC0) != 0x80) return false;
        *size = 2; return true;
    }
    if (c < 0xF0) {
        if (i + 2 >= len) return false;
        unsigned char a = s[i+1], b = s[i+2];
        if ((a & 0xC0) != 0x80 || (b & 0xC0) != 0x80) return false;
        if (c == 0xE0 && a < 0xA0) return false;
        if (c == 0xED && a > 0x9F) return false;
        *size = 3; return true;
    }
    if (c < 0xF5) {
        if (i + 3 >= len) return false;
        unsigned char a = s[i+1], b = s[i+2], d = s[i+3];
        if ((a & 0xC0) != 0x80 || (b & 0xC0) != 0x80 || (d & 0xC0) != 0x80)
            return false;
        if (c == 0xF0 && a < 0x90) return false;
        if (c == 0xF4 && a > 0x8F) return false;
        *size = 4; return true;
    }
    return false;
}

/* Read the whole file as raw bytes. The prototype decodes with strict UTF-8;
 * an invalid byte is the same fatal read_file-style diagnostic there, so
 * reject it here as well. */
char *load_file(const char *path, int *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) die_syntax(path, 0, 0, "file not found");
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); die_syntax(path, 0, 0, "seek error"); }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); die_syntax(path, 0, 0, "read error"); }
    rewind(f);
    char *buf = xmalloc((size_t)sz + 1);
    size_t got = fread(buf, 1, (size_t)sz, f);
    buf[got] = '\0';
    fclose(f);
    if ((long)got != sz) die_syntax(path, 0, 0, "read error");
    int size;
    for (int64_t i = 0; i < (int64_t)got; ) {
        if (!utf8_seq((const unsigned char *)buf, (int)got, (int)i, &size))
            die_syntax(path, 0, 0, "source is not valid UTF-8");
        i += size;
    }
    *out_len = (int)got;
    return buf;
}
