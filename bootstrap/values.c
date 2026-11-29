/* seed0 values — constructors, deep copy, destruction, equality, conversions.
 * Mirrors the prototype values module's semantics pinned in the contract
 * (the Python prototype retired in N9 P7): every
 * subset type is copyable and copy() is a deep copy; bytes are accounted
 * and have a use-after-free flag; strings are unaccounted and immutable. */
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "seed0.h"

jmp_buf g_abort;
int g_abort_ready = 0;

int64_t g_live_bytes = 0, g_peak_bytes = 0;
int64_t g_max_alloc = (int64_t)1 << 31;   /* DEFAULT_MAX_ALLOC */

void acc_alloc(int64_t n) {
    g_live_bytes += n;
    if (g_live_bytes > g_peak_bytes) g_peak_bytes = g_live_bytes;
}
void acc_free(int64_t n) {
    g_live_bytes -= n;
    if (g_live_bytes < 0) g_live_bytes = 0;
}

SeedError g_err = {0};

static void set_err(int kind, const char *fmt, va_list ap) {
    if (g_err.active) return;              /* first error wins */
    char buf[1024];
    vsnprintf(buf, sizeof buf, fmt, ap);
    g_err.active = true;
    g_err.kind = kind;
    size_t l = strlen(buf);
    g_err.msg = xmalloc(l + 1);
    memcpy(g_err.msg, buf, l + 1);
}

static void abort_to_top(void) {
    if (g_abort_ready) longjmp(g_abort, 1);
    /* outside a run (e.g. during setup): behave like the top handler */
    if (g_err.kind == 1) fprintf(stderr, "seed: %s\n", g_err.msg);
    else fprintf(stderr, "runtime error: %s\n",
                 g_err.msg ? g_err.msg : "runtime error");
    exit(1);
}

void rt_error(const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); set_err(0, fmt, ap); va_end(ap);
    abort_to_top();
}
void seed_die(const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); set_err(1, fmt, ap); va_end(ap);
    abort_to_top();
}

static Value *vnew(VTag tag) {
    Value *v = xmalloc(sizeof(Value));
    memset(v, 0, sizeof(Value));
    v->tag = tag;
    return v;
}

Value *v_int(int64_t x) { Value *v = vnew(V_INT); v->i = x; return v; }
Value *v_bool(bool b) { Value *v = vnew(V_BOOL); v->i = b ? 1 : 0; return v; }
Value *v_void(void) { return vnew(V_VOID); }

static Bytes bytes_copy(const uint8_t *d, int64_t n) {
    Bytes b = {NULL, n};
    if (n > 0) {
        b.d = xmalloc((size_t)n);
        memcpy(b.d, d, (size_t)n);
    }
    return b;
}

Value *v_str_new(const uint8_t *d, int64_t n) {
    Value *v = vnew(V_BYTES);
    v->is_str = true;
    v->by = bytes_copy(d, n);      /* strings are not accounted */
    v->alive = true;
    return v;
}

Value *v_bytes_new(const uint8_t *d, int64_t n) {
    Value *v = vnew(V_BYTES);
    v->by = bytes_copy(d, n);
    acc_alloc(n);
    v->alive = true;
    return v;
}

Value *v_buf_new(void) {
    Value *v = vnew(V_BUF);
    v->buf_cap = 16;
    v->by.d = xmalloc((size_t)v->buf_cap);
    v->by.n = 0;
    acc_alloc(16 + v->by.n);
    return v;
}

ListVal *list_new(void) { return xmalloc(sizeof(ListVal)); }

Value *v_list_new(void) {
    Value *v = vnew(V_LIST);
    v->list = list_new();
    v->list->items = NULL;
    v->list->len = 0;
    v->list->cap = 0;
    acc_alloc(16);
    return v;
}

Value *v_map_new(void) {
    Value *v = vnew(V_MAP);
    v->map = xmalloc(sizeof(MapVal));
    v->map->e = NULL; v->map->n = 0; v->map->cap = 0;
    acc_alloc(16);
    return v;
}

Value *v_struct_new(int sid, int nfields) {
    Value *v = vnew(V_STRUCT);
    v->st = xmalloc(sizeof(StructVal));
    v->st->sid = sid;
    v->st->fields = nfields ? xmalloc((size_t)nfields * sizeof(Value *)) : NULL;
    for (int k = 0; k < nfields; k++) v->st->fields[k] = v_void();
    return v;
}

/* bytes payload helpers used by buf growth */
void buf_reserve(Value *buf, int64_t need) {
    int64_t have = buf->buf_cap;
    if (need <= have) return;
    int64_t nc = have ? have : 16;
    while (nc < need) nc *= 2;
    acc_free(16 + buf->by.n);
    buf->by.d = xrealloc(buf->by.d, (size_t)nc);
    buf->buf_cap = nc;
    acc_alloc(16 + buf->by.n);
}

bool is_copyable(const Value *v) {
    /* every type reachable in the frozen subset is copyable */
    if (!v) return true;
    switch (v->tag) {
    case V_LIST:
        for (int64_t k = 0; k < v->list->len; k++)
            if (!is_copyable(v->list->items[k])) return false;
        return true;
    case V_STRUCT:
        for (int k = 0; k < g_struct_nfields(v->st->sid); k++)
            if (!is_copyable(v->st->fields[k])) return false;
        return true;
    default:
        return true;
    }
}

Value *copy_value(const Value *v) {
    if (!v) return NULL;
    switch (v->tag) {
    case V_VOID: return v_void();
    case V_INT: return v_int(v->i);
    case V_BOOL: return v_bool(v->i != 0);
    case V_BYTES:
        if (v->is_str) return v_str_new(v->by.d, v->by.n);
        return v_bytes_new(v->by.d, v->by.n);
    case V_BUF: {
        Value *o = vnew(V_BUF);
        o->buf_cap = v->by.n > 0 ? v->by.n : 16;
        o->by = bytes_copy(v->by.d, v->by.n);
        acc_alloc(16 + o->by.n);
        return o;
    }
    case V_LIST: {
        Value *o = v_list_new();
        ListVal *L = o->list;
        L->len = v->list->len;
        L->cap = v->list->cap > 0 ? v->list->cap : (L->len > 0 ? L->len : 0);
        L->items = L->cap ? xmalloc((size_t)L->cap * sizeof(Value *)) : NULL;
        for (int64_t k = 0; k < L->len; k++)
            L->items[k] = copy_value(v->list->items[k]);
        acc_alloc(L->len * 8);
        return o;
    }
    case V_MAP: {
        Value *o = v_map_new();
        acc_free(16);
        MapVal *M = o->map;
        M->n = v->map->n;
        M->cap = v->map->cap > 0 ? v->map->cap : M->n;
        if (M->n > 0) {
            M->e = xmalloc((size_t)M->cap * sizeof(MapEntryKV));
            for (int64_t k = 0; k < M->n; k++) {
                M->e[k].key = bytes_copy(v->map->e[k].key.d, v->map->e[k].key.n);
                M->e[k].val = v->map->e[k].val;
            }
        }
        acc_alloc(16 + M->n * 16);
        return o;
    }
    case V_STRUCT: {
        Value *o = vnew(V_STRUCT);
        o->st = xmalloc(sizeof(StructVal));
        o->st->sid = v->st->sid;
        int nf = g_struct_nfields(v->st->sid);
        o->st->fields = nf ? xmalloc((size_t)nf * sizeof(Value *)) : NULL;
        for (int k = 0; k < nf; k++)
            o->st->fields[k] = copy_value(v->st->fields[k]);
        return o;
    }
    }
    return v_void();
}

void destroy_value(Value *v) {
    if (!v) return;
    switch (v->tag) {
    case V_BYTES:
        if (v->is_str) { free(v->by.d); }
        else {
            if (v->alive) acc_free(v->by.n);
            free(v->by.d);
            v->alive = false;
        }
        break;
    case V_BUF:
        if (v->by.d) acc_free(16 + v->by.n);
        free(v->by.d);
        break;
    case V_LIST:
        for (int64_t k = 0; k < v->list->len; k++)
            destroy_value(v->list->items[k]);
        acc_free(16 + v->list->len * 8);
        free(v->list->items);
        free(v->list);
        break;
    case V_MAP:
        for (int64_t k = 0; k < v->map->n; k++)
            free(v->map->e[k].key.d);
        acc_free(16 + v->map->n * 16);
        free(v->map->e);
        free(v->map);
        break;
    case V_STRUCT: {
        int nf = g_struct_nfields(v->st->sid);
        for (int k = 0; k < nf; k++)
            destroy_value(v->st->fields[k]);
        free(v->st->fields);
        free(v->st);
        break;
    }
    default: break;
    }
    free(v);
}

bool value_eq(const Value *a, const Value *b) {
    if (a->tag != b->tag) {
        /* IntVal vs BoolVal are distinct classes in the prototype */
        return false;
    }
    switch (a->tag) {
    case V_INT: case V_BOOL: return a->i == b->i;
    case V_VOID: return true;
    case V_BYTES:
        if (a->is_str != b->is_str) return false;
        if (a->by.n != b->by.n) return false;
        return a->by.n == 0 || memcmp(a->by.d, b->by.d, (size_t)a->by.n) == 0;
    case V_BUF:
        if (a->by.n != b->by.n) return false;
        return a->by.n == 0 || memcmp(a->by.d, b->by.d, (size_t)a->by.n) == 0;
    case V_LIST:
        /* the prototype does not define List equality in the subset;
         * identical structure, elementwise */
        if (a->list->len != b->list->len) return false;
        for (int64_t k = 0; k < a->list->len; k++)
            if (!value_eq(a->list->items[k], b->list->items[k])) return false;
        return true;
    case V_MAP:
        if (a->map->n != b->map->n) return false;
        for (int64_t k = 0; k < a->map->n; k++) {
            bool found = false;
            for (int64_t j = 0; j < b->map->n; j++) {
                if (a->map->e[k].key.n == b->map->e[j].key.n &&
                    memcmp(a->map->e[k].key.d, b->map->e[j].key.d,
                           (size_t)a->map->e[k].key.n) == 0 &&
                    a->map->e[k].val == b->map->e[j].val) { found = true; break; }
            }
            if (!found) return false;
        }
        return true;
    case V_STRUCT: {
        if (a->st->sid != b->st->sid) return false;
        int nf = g_struct_nfields(a->st->sid);
        for (int k = 0; k < nf; k++)
            if (!value_eq(a->st->fields[k], b->st->fields[k])) return false;
        return true;
    }
    }
    return false;
}

const char *type_name_of(const Value *v) {
    switch (v->tag) {
    case V_VOID: return "void";
    case V_INT: return "int";
    case V_BOOL: return "bool";
    case V_BYTES: return v->is_str ? "string" : "bytes";
    case V_BUF: return "Buf";
    case V_LIST: return "List";
    case V_MAP: return "Map";
    case V_STRUCT: return g_struct_name(v->st->sid);
    }
    return "value";
}

int64_t str_byte_len(const Value *s) { return s->by.n; }

/* ------------------------------------------------------------ conversions */

int64_t as_int_v(const Value *v) {
    switch (v->tag) {
    case V_INT: return v->i;
    case V_BOOL: return v->i;
    case V_BYTES: {
        if (v->is_str) return as_int_string(v->by.d, v->by.n);
        rt_error("cannot convert bytes to int");
        return 0;
    }
    default:
        rt_error("cannot convert %s to int", type_name_of(v));
        return 0;
    }
}

/* Python-style int(s, 10): optional sign, underscores between digits are
 * NOT stripped in Python 3 int(str) — actually they ARE allowed as of 3.6
 * for literal underscores in strings ("1_0" -> 10). Mirrors int(value,10). */
int64_t parse_int_str(const uint8_t *d, int64_t n, bool *ok) {
    *ok = true;
    int64_t i = 0;
    while (i < n && (d[i] == ' ' || d[i] == '\n' || d[i] == '\t' ||
                     d[i] == '\r' || d[i] == '\v' || d[i] == '\f')) i++;
    int sign = 1;
    if (i < n && (d[i] == '+' || d[i] == '-')) { if (d[i] == '-') sign = -1; i++; }
    uint64_t val = 0;
    bool any = false;
    while (i < n) {
        if (d[i] == '_') { i++; continue; }
        if (d[i] < '0' || d[i] > '9') break;
        val = val * 10u + (uint64_t)(d[i] - '0');
        any = true;
        i++;
    }
    while (i < n && (d[i] == ' ' || d[i] == '\n' || d[i] == '\t' ||
                     d[i] == '\r' || d[i] == '\v' || d[i] == '\f')) i++;
    if (!any || i != n) { *ok = false; return 0; }
    int64_t w = (int64_t)val;
    return sign < 0 ? (int64_t)(0u - (uint64_t)w) : w;
}

int64_t as_int_string(const uint8_t *d, int64_t n) {
    bool ok;
    int64_t v = parse_int_str(d, n, &ok);
    if (!ok) {
        char *q = xmalloc((size_t)n + 1);
        memcpy(q, d, (size_t)n); q[n] = '\0';
        rt_error("cannot convert '%s' to int", q);
        free(q);
        return 0;
    }
    return v;
}

/* as_string for V_BYTES strings, decimal repr for ints, true/false */
char *as_string_v(const Value *v, int64_t *len_out) {
    switch (v->tag) {
    case V_BYTES: {
        if (!v->is_str) {
            int64_t bad;
            const char *why;
            if (!utf8_decode_ok(v->by.d, v->by.n, &bad, &why)) {
                rt_error("invalid UTF-8 in bytes");
                *len_out = 0;
                return NULL;
            }
        }
        char *o = xmalloc((size_t)v->by.n + 1);
        memcpy(o, v->by.d, (size_t)v->by.n);
        o[v->by.n] = '\0';
        *len_out = v->by.n;
        return o;
    }
    case V_INT: {
        char buf[24];
        int k = snprintf(buf, sizeof buf, "%lld", (long long)v->i);
        char *o = xmalloc((size_t)k + 1);
        memcpy(o, buf, (size_t)k + 1);
        *len_out = k;
        return o;
    }
    case V_BOOL: {
        const char *s = v->i ? "true" : "false";
        int64_t k = (int64_t)strlen(s);
        char *o = xmalloc((size_t)k + 1);
        memcpy(o, s, (size_t)k + 1);
        *len_out = k;
        return o;
    }
    default:
        rt_error("cannot convert %s to string", type_name_of(v));
        *len_out = 0;
        return NULL;
    }
}

Bytes as_bytes_v(const Value *v) {
    switch (v->tag) {
    case V_BYTES:
        if (!v->is_str) return bytes_copy(v->by.d, v->by.n);
        return bytes_copy(v->by.d, v->by.n);   /* str -> its UTF-8 bytes */
    case V_BUF:
        return bytes_copy(v->by.d, v->by.n);
    default:
        rt_error("expected string, bytes or Buf, found %s", type_name_of(v));
        Bytes z = {NULL, 0};
        return z;
    }
}

char *py_repr(const uint8_t *d, int64_t n) {
    /* single-quoted Python repr of an ASCII string; rare chars escaped */
    char *out = xmalloc((size_t)n * 4 + 3);
    int o = 0;
    bool has_single = false;
    for (int64_t k = 0; k < n; k++) if (d[k] == '\'') has_single = true;
    char q = has_single ? '"' : '\'';
    out[o++] = q;
    for (int64_t k = 0; k < n; k++) {
        unsigned char c = d[k];
        switch (c) {
        case '\n': out[o++]='\\'; out[o++]='n'; break;
        case '\t': out[o++]='\\'; out[o++]='t'; break;
        case '\r': out[o++]='\\'; out[o++]='r'; break;
        case '\\': out[o++]='\\'; out[o++]='\\'; break;
        default:
            if (c == q) { out[o++]='\\'; out[o++]=q; }
            else if (c < 0x20 || c == 0x7f) o += sprintf(out+o, "\\x%02x", c);
            else out[o++] = (char)c;
        }
    }
    out[o++] = q;
    out[o] = '\0';
    return out;
}
