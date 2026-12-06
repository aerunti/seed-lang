/*
 * logstats — reads a log file, validates lines, aggregates messages by level
 * and prints a deterministic report.
 *
 * C11, libc only. See SPEC.md for the frozen contract.
 */
#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

/* Level indices, in report order. */
enum { LV_DEBUG = 0, LV_INFO, LV_WARN, LV_ERROR, LV_COUNT };

static const char *const LEVEL_NAMES[LV_COUNT] = {
    "DEBUG", "INFO", "WARN", "ERROR"
};

typedef struct {
    char  *msg;    /* owned copy of the message bytes */
    size_t len;    /* message length in bytes */
    size_t count;  /* occurrence count; 0 marks an empty hash slot */
} Entry;

typedef struct {
    Entry *slots;
    size_t cap;    /* power of two */
    size_t used;
} Map;

/* ------------------------------------------------------------------ */
/* Hashing and maps                                                    */
/* ------------------------------------------------------------------ */

static uint64_t hash_bytes(const char *p, size_t n)
{
    /* FNV-1a, 64-bit. Bytes are treated as unsigned. */
    uint64_t h = 1469598103934665603ULL;
    size_t i;
    for (i = 0; i < n; i++) {
        h ^= (unsigned char)p[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static int map_init(Map *m)
{
    m->cap = 16;
    m->used = 0;
    m->slots = calloc(m->cap, sizeof(Entry));
    return m->slots ? 0 : -1;
}

static int map_grow(Map *m)
{
    size_t ncap = m->cap * 2;
    Entry *ns = calloc(ncap, sizeof(Entry));
    size_t i;
    if (!ns)
        return -1;
    for (i = 0; i < m->cap; i++) {
        if (m->slots[i].count != 0) {
            uint64_t h = hash_bytes(m->slots[i].msg, m->slots[i].len);
            size_t j = (size_t)h & (ncap - 1);
            while (ns[j].count != 0)
                j = (j + 1) & (ncap - 1);
            ns[j] = m->slots[i];
        }
    }
    free(m->slots);
    m->slots = ns;
    m->cap = ncap;
    return 0;
}

/* Add one occurrence of msg[0..len). Returns 0 on success, -1 on OOM. */
static int map_add(Map *m, const char *msg, size_t len)
{
    uint64_t h;
    size_t i;
    char *copy;

    if ((m->used + 1) * 10 >= m->cap * 7) {
        if (map_grow(m) != 0)
            return -1;
    }
    h = hash_bytes(msg, len);
    i = (size_t)h & (m->cap - 1);
    while (m->slots[i].count != 0) {
        if (m->slots[i].len == len &&
            memcmp(m->slots[i].msg, msg, len) == 0) {
            m->slots[i].count++;
            return 0;
        }
        i = (i + 1) & (m->cap - 1);
    }
    copy = malloc(len ? len : 1);
    if (!copy)
        return -1;
    if (len)
        memcpy(copy, msg, len);
    m->slots[i].msg = copy;
    m->slots[i].len = len;
    m->slots[i].count = 1;
    m->used++;
    return 0;
}

static void map_free(Map *m)
{
    size_t i;
    if (!m->slots)
        return;
    for (i = 0; i < m->cap; i++)
        free(m->slots[i].msg);
    free(m->slots);
    m->slots = NULL;
    m->cap = m->used = 0;
}

/* ------------------------------------------------------------------ */
/* Line parsing                                                        */
/* ------------------------------------------------------------------ */

static int is_digit(unsigned char c)
{
    return c >= '0' && c <= '9';
}

/*
 * Validate one physical line (LF/CRLF already stripped) of length n.
 * On success store the level index, a pointer into the line to the message
 * bytes and the message length. Returns 1 if valid, 0 otherwise.
 */
static int parse_line(const char *s, size_t n, int *level,
                      const char **msg, size_t *msglen)
{
    size_t i, p;
    int lv = -1;
    size_t llen = 0;

    /* Timestamp: 19 characters, fixed shape. No calendar validation. */
    if (n < 19)
        return 0;
    for (i = 0; i < 19; i++) {
        if (i == 4 || i == 7) {
            if (s[i] != '-')
                return 0;
        } else if (i == 10) {
            if (s[i] != ' ')
                return 0;
        } else if (i == 13 || i == 16) {
            if (s[i] != ':')
                return 0;
        } else if (!is_digit((unsigned char)s[i])) {
            return 0;
        }
    }

    /* Exactly one space between timestamp and level. */
    if (n < 20 || s[19] != ' ')
        return 0;

    p = 20;
    if (n - p >= 5 && memcmp(s + p, "DEBUG", 5) == 0) {
        lv = LV_DEBUG;
        llen = 5;
    } else if (n - p >= 5 && memcmp(s + p, "ERROR", 5) == 0) {
        lv = LV_ERROR;
        llen = 5;
    } else if (n - p >= 4 && memcmp(s + p, "INFO", 4) == 0) {
        lv = LV_INFO;
        llen = 4;
    } else if (n - p >= 4 && memcmp(s + p, "WARN", 4) == 0) {
        lv = LV_WARN;
        llen = 4;
    } else {
        return 0;
    }
    p += llen;

    if (p == n) {
        /* No separator: empty message. */
        *msg = s + p;
        *msglen = 0;
    } else if (s[p] == ' ') {
        p++;
        *msg = s + p;
        *msglen = n - p;
    } else {
        return 0;
    }

    *level = lv;
    return 1;
}

/* ------------------------------------------------------------------ */
/* Sorting                                                             */
/* ------------------------------------------------------------------ */

/* Count descending, then message ascending by unsigned bytes. */
static int cmp_entry(const void *a, const void *b)
{
    const Entry *x = *(const Entry *const *)a;
    const Entry *y = *(const Entry *const *)b;
    size_t n;
    int c;

    if (x->count != y->count)
        return x->count > y->count ? -1 : 1;

    n = x->len < y->len ? x->len : y->len;
    c = memcmp(x->msg, y->msg, n);
    if (c != 0)
        return c;
    if (x->len < y->len)
        return -1;
    if (x->len > y->len)
        return 1;
    return 0;
}

/* ------------------------------------------------------------------ */
/* Argument parsing                                                    */
/* ------------------------------------------------------------------ */

static void usage_error(const char *msg)
{
    fprintf(stderr, "error: %s\n", msg);
}

/* Strict decimal parse of 1 <= value <= 1000000. Returns 1 on success. */
static int parse_top(const char *s, size_t *out)
{
    unsigned long long v = 0;
    const char *p;

    if (*s == '\0')
        return 0;
    for (p = s; *p; p++) {
        if (*p < '0' || *p > '9')
            return 0;
        v = v * 10 + (unsigned)(*p - '0');
        if (v > 1000000ULL)
            return 0;
    }
    if (v < 1)
        return 0;
    *out = (size_t)v;
    return 1;
}

static int parse_level(const char *s, int *out)
{
    int i;
    for (i = 0; i < LV_COUNT; i++) {
        if (strcmp(s, LEVEL_NAMES[i]) == 0) {
            *out = i;
            return 1;
        }
    }
    return 0;
}

int main(int argc, char **argv)
{
    const char *file = NULL;
    int file_set = 0, level_set = 0, top_set = 0;
    int filter = -1;
    size_t top = 3;
    int i;

    /* Help only when it is the single argument. */
    if (argc == 2 &&
        (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0)) {
        printf("usage: logstats --file <path> [--level <LEVEL>] [--top N]\n");
        printf("       logstats -h | --help\n");
        printf("\n");
        printf("Levels: DEBUG, INFO, WARN, ERROR (default --top 3).\n");
        return 0;
    }

    for (i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (strcmp(a, "--file") == 0) {
            if (file_set) {
                usage_error("--file given twice");
                return 2;
            }
            if (i + 1 >= argc) {
                usage_error("--file requires a value");
                return 2;
            }
            file = argv[++i];
            file_set = 1;
        } else if (strcmp(a, "--level") == 0) {
            if (level_set) {
                usage_error("--level given twice");
                return 2;
            }
            if (i + 1 >= argc) {
                usage_error("--level requires a value");
                return 2;
            }
            if (!parse_level(argv[++i], &filter)) {
                usage_error("invalid --level value");
                return 2;
            }
            level_set = 1;
        } else if (strcmp(a, "--top") == 0) {
            if (top_set) {
                usage_error("--top given twice");
                return 2;
            }
            if (i + 1 >= argc) {
                usage_error("--top requires a value");
                return 2;
            }
            if (!parse_top(argv[++i], &top)) {
                usage_error("invalid --top value");
                return 2;
            }
            top_set = 1;
        } else {
            usage_error("unknown argument");
            return 2;
        }
    }

    if (!file_set) {
        usage_error("--file is required");
        return 2;
    }

    /* -------------------------------------------------------------- */
    /* Read and aggregate                                             */
    /* -------------------------------------------------------------- */
    {
        FILE *f;
        char *line = NULL;
        size_t cap = 0;
        ssize_t got;
        size_t total = 0, valid = 0;
        size_t counts[LV_COUNT] = {0, 0, 0, 0};
        Map maps[LV_COUNT];
        int init;
        int rc = 0;

        for (init = 0; init < LV_COUNT; init++)
            maps[init].slots = NULL;

        f = fopen(file, "rb");
        if (!f) {
            fprintf(stderr, "error: cannot read %s\n", file);
            return 1;
        }

        for (init = 0; init < LV_COUNT; init++) {
            if (map_init(&maps[init]) != 0) {
                fprintf(stderr, "error: out of memory\n");
                rc = 1;
                goto done;
            }
        }

        while ((got = getline(&line, &cap, f)) != -1) {
            size_t len = (size_t)got;
            int lv;
            const char *msg;
            size_t msglen;

            total++;
            if (len > 0 && line[len - 1] == '\n') {
                len--;
                if (len > 0 && line[len - 1] == '\r')
                    len--;
            }

            if (!parse_line(line, len, &lv, &msg, &msglen))
                continue;
            valid++;
            counts[lv]++;
            if (map_add(&maps[lv], msg, msglen) != 0) {
                fprintf(stderr, "error: out of memory\n");
                rc = 1;
                goto done;
            }
        }

        if (ferror(f)) {
            fprintf(stderr, "error: cannot read %s\n", file);
            rc = 1;
            goto done;
        }

        /* ---------------------------------------------------------- */
        /* Report                                                     */
        /* ---------------------------------------------------------- */
        printf("total=%zu\n", total);
        printf("valid=%zu\n", valid);
        printf("malformed=%zu\n", total - valid);

        for (init = 0; init < LV_COUNT; init++) {
            Map *m = &maps[init];
            Entry **arr;
            size_t k = 0, j, lim;

            if (filter >= 0 && filter != init)
                continue;
            if (filter < 0 && counts[init] == 0)
                continue;

            printf("level=%s count=%zu\n", LEVEL_NAMES[init], counts[init]);

            arr = malloc((m->used ? m->used : 1) * sizeof(*arr));
            if (!arr) {
                fprintf(stderr, "error: out of memory\n");
                rc = 1;
                goto done;
            }
            for (j = 0; j < m->cap; j++)
                if (m->slots[j].count != 0)
                    arr[k++] = &m->slots[j];

            qsort(arr, k, sizeof(*arr), cmp_entry);
            lim = top < k ? top : k;
            for (j = 0; j < lim; j++) {
                printf("%zu\t", arr[j]->count);
                if (arr[j]->len)
                    fwrite(arr[j]->msg, 1, arr[j]->len, stdout);
                putchar('\n');
            }
            free(arr);
        }

done:
        fclose(f);
        free(line);
        for (init = 0; init < LV_COUNT; init++)
            map_free(&maps[init]);
        return rc;
    }
}
