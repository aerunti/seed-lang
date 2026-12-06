/* seed0 interpreter — tree-walking evaluator mirroring the prototype's
 * interpreter for the frozen subset (the Python prototype retired in N9 P7).
 * Errors abort with longjmp into seed0_run; the
 * process exits immediately after the diagnostic, matching the prototype,
 * so temporaries on error paths are simply reclaimed by the OS.
 *
 * Ownership protocol:
 *   eval(n, fr, copy, &fresh) returns either an OWNED value (fresh=true,
 *   caller must destroy or adopt) or a BORROWED live pointer into a cell
 *   (fresh=false, never destroyed). Containers are deep-copied on every
 *   copy, so each Value has exactly one owner. */
#if !defined(_WIN32)
#define _POSIX_C_SOURCE 200809L
#else
#define popen _popen
#define pclose _pclose
#include <process.h>
#endif
#include <errno.h>
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#if !defined(_WIN32)
#include <sys/wait.h>
#endif

#include "seed0.h"

static Program *PRG;
static const char *G_PATH = "<input>";
static Value **GV;            /* global cells */
static Type **GV_TY;
static bool *GV_CONST;
static int GV_N;
static int64_t g_depth;
static int64_t g_max_depth = 256;   /* SEED_STACK */
static int g_nargs;
static char **g_args;
static int64_t g_last_process_status;

/* pclose/system return a wait status on POSIX and an exit code on Windows. */
static int64_t fold_wait_status(int rc) {
#if defined(_WIN32)
    return (int64_t)rc;
#else
    if (rc == -1) return 127;
    if (WIFEXITED(rc)) return (int64_t)WEXITSTATUS(rc);
    if (WIFSIGNALED(rc)) return (int64_t)(128 + WTERMSIG(rc));
    return (int64_t)rc;
#endif
}

/* ------------------------------------------------------------ struct meta */

int g_struct_nfields(int sid) { return PRG->structs[sid].nfields; }
const char *g_struct_name(int sid) { return PRG->structs[sid].name->text; }

/* located runtime error (prototype SeedRuntimeError with node position) */
static void rterr(Node *n, const char *fmt, ...) {
    char body[900];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(body, sizeof body, fmt, ap);
    va_end(ap);
    /* prototype raises SeedRuntimeError without a position; match it */
    char *msg = xfmt("%s", body);
    (void)n;
    g_err.active = true;
    g_err.kind = 0;
    g_err.msg = msg;
    if (g_abort_ready) longjmp(g_abort, 1);
    fprintf(stderr, "runtime error: %s\n", msg);
    exit(1);
}

/* ------------------------------------------------------------------ frames */

typedef struct {
    Value **f;        /* owned slot values (NULL when empty or aliased) */
    Value ***al;      /* for ref params: the caller's storage location */
    Type **ty;        /* declared type per slot (coercion at assignment) */
    int n;
} Frame;

typedef struct {
    Frame *fr;
    int slot;
    Value *old;
    Type *oldt;
} ShadowSave;
static ShadowSave *sh_stack;
static int sh_n, sh_cap;

typedef struct { Value **v; Type **ty; bool isconst; } CellRef;

static CellRef cell_of(Node *ident, Frame *fr, Node *at) {
    CellRef c;
    c.v = NULL; c.ty = NULL; c.isconst = false;
    if (ident->kind != E_IDENT || ident->slot < 0 ||
        (ident->is_global != 0 && ident->is_global != 1))
        rterr(at, "undefined variable %s", ident->name->text);
    if (ident->is_global == 1) {
        c.v = &GV[ident->slot];
        c.ty = &GV_TY[ident->slot];
        c.isconst = GV_CONST[ident->slot];
        return c;
    }
    int s = ident->slot;
    if (fr->al[s]) { c.v = fr->al[s]; c.ty = &fr->ty[s]; return c; }
    c.v = &fr->f[s];
    c.ty = &fr->ty[s];
    return c;
}

/* ------------------------------------------------------------------ coerce */

static Value *coerce(Value *v, Type *t) {
    if (!t || !v) return v;
    switch (t->tag) {
    case TY_U8:
        if (v->tag == V_INT) { v->i &= 0xFF; return v; }
        if (v->tag == V_BOOL) { Value *r = v_int(v->i & 0xFF);
                                destroy_value(v); return r; }
        return v;
    case TY_INT:
        if (v->tag == V_BOOL) { Value *r = v_int(v->i);
                                destroy_value(v); return r; }
        return v;
    default:
        return v;
    }
}

/* -------------------------------------------------------------- expressions */

static Value *eval_node(Node *n, Frame *fr, bool copy, bool *fresh);
static int exec_block(Node *blk, Frame *fr, Value **retd);
static int64_t iarg_b(Node *n, Frame *fr, Node *arg);
static Bytes barg_b(Node *n, Frame *fr, Node *arg);
static int64_t iv_arg(Node *n, Frame *fr, Node *arg);

/* one dispatcher for everything, including calls */
static Value *EVal(Node *n, Frame *fr, bool copy, bool *fresh) {
    return eval_node(n, fr, copy, fresh);
}
static Value *Eb(Node *n, Frame *fr) {      /* borrowed operand */
    bool f;
    return eval_node(n, fr, false, &f);
}
static Value *Ec(Node *n, Frame *fr) {      /* owned copy */
    bool f;
    return eval_node(n, fr, true, &f);
}

static bool truthy_b(Node *n, Value *v, const char *what) {
    if (!v || v->tag != V_BOOL) rterr(n, "%s", what);
    return v->i != 0;
}

static int64_t asint_x(Node *n, Value *v) {
    if (!v) rterr(n, "operator on void");
    switch (v->tag) {
    case V_INT: case V_BOOL: return v->i;
    case V_BYTES:
        if (v->is_str) return as_int_string(v->by.d, v->by.n);
        rterr(n, "cannot convert bytes to int");
        return 0;
    default:
        rterr(n, "cannot convert %s to int", type_name_of(v));
        return 0;
    }
}

static Value *wrap64(int64_t x) { return v_int(x); }

/* truncating division and remainder, sign of % follows the dividend */
static void divmod(int64_t a, int64_t b, int64_t *q, int64_t *r, Node *n) {
    if (b == 0) rterr(n, "division by zero");
    uint64_t ua = (uint64_t)(a < 0 ? 0u - (uint64_t)a : (uint64_t)a);
    uint64_t ub = (uint64_t)(b < 0 ? 0u - (uint64_t)b : (uint64_t)b);
    uint64_t qq = ua / ub, rr = ua % ub;
    int64_t qi = ((a < 0) != (b < 0)) ? (int64_t)(0u - qq) : (int64_t)qq;
    int64_t ri = (a < 0) ? (int64_t)(0u - rr) : (int64_t)rr;
    *q = qi;
    *r = ri;
}

static Value *eval_bin(Node *n, Frame *fr) {
    if (n->op == OP_AND || n->op == OP_OR) {
        bool f1, f2;
        Value *l = eval_node(n->kids[0], fr, false, &f1);
        if (!l || l->tag != V_BOOL)
            rterr(n, "expected bool, found %s",
                  l ? type_name_of(l) : "void");
        bool lb = l->i != 0;
        if (f1) destroy_value(l);
        if (n->op == OP_AND && !lb) return v_bool(false);
        if (n->op == OP_OR && lb) return v_bool(true);
        Value *r = eval_node(n->kids[1], fr, false, &f2);
        if (!r || r->tag != V_BOOL)
            rterr(n, "expected bool, found %s",
                  r ? type_name_of(r) : "void");
        bool rb = r->i != 0;
        if (f2) destroy_value(r);
        return v_bool(n->op == OP_AND ? rb : rb);
    }
    bool f1, f2;
    Value *l = eval_node(n->kids[0], fr, false, &f1);
    Value *r = eval_node(n->kids[1], fr, false, &f2);
    if (!l || l->tag == V_VOID || !r || r->tag == V_VOID)
        rterr(n, "operator on void");
    Value *out = NULL;
    switch (n->op) {
    case OP_EQ: out = v_bool(value_eq(l, r)); break;
    case OP_NE: out = v_bool(!value_eq(l, r)); break;
    case OP_ADD:
        if (l->tag == V_BYTES && l->is_str && r->tag == V_BYTES && r->is_str) {
            int64_t an = l->by.n, bn = r->by.n;
            uint8_t *d = xmalloc((size_t)(an + bn) + 1);
            if (an) memcpy(d, l->by.d, (size_t)an);
            if (bn) memcpy(d + an, r->by.d, (size_t)bn);
            out = v_str_new(d, an + bn);
            free(d);
        } else if (l->tag == V_INT && r->tag == V_INT) {
            out = wrap64((int64_t)((uint64_t)l->i + (uint64_t)r->i));
        } else {
            rterr(n, "unsupported operand types for +");
        }
        break;
    case OP_SUB: {
        int64_t a = asint_x(n, l), b = asint_x(n, r);
        out = wrap64((int64_t)((uint64_t)a - (uint64_t)b));
        break;
    }
    case OP_MUL: {
        int64_t a = asint_x(n, l), b = asint_x(n, r);
        out = wrap64((int64_t)((uint64_t)a * (uint64_t)b));
        break;
    }
    case OP_DIV: case OP_MOD: {
        int64_t a = asint_x(n, l), b = asint_x(n, r), q, m;
        divmod(a, b, &q, &m, n);
        out = wrap64(n->op == OP_DIV ? q : m);
        break;
    }
    case OP_LT: case OP_LE: case OP_GT: case OP_GE: {
        int64_t a = asint_x(n, l), b = asint_x(n, r);
        bool res = n->op == OP_LT ? a < b : n->op == OP_LE ? a <= b
                 : n->op == OP_GT ? a > b : a >= b;
        out = v_bool(res);
        break;
    }
    case OP_BAND: case OP_BOR: case OP_BXOR: {
        int64_t a = asint_x(n, l), b = asint_x(n, r);
        out = wrap64(n->op == OP_BAND ? a & b :
                     n->op == OP_BOR ? a | b : a ^ b);
        break;
    }
    case OP_SHL: case OP_SHR: {
        int64_t a = asint_x(n, l), c = asint_x(n, r);
        if (c < 0 || c > 63) rterr(n, "shift count out of range");
        out = n->op == OP_SHL
            ? wrap64((int64_t)((uint64_t)a << c))
            : wrap64(a >> c);   /* arithmetic shift (gcc/clang two's compl.) */
        break;
    }
    default:
        rterr(n, "invalid binary operator");
    }
    if (f1) destroy_value(l);
    if (f2) destroy_value(r);
    return out;
}

static int field_slot(int sid, Interned *name, Node *at) {
    StructDecl *sd = &PRG->structs[sid];
    for (int k = 0; k < sd->nfields; k++)
        if (sd->fields[k] == name) return k;
    rterr(at, "struct has no field %s", name->text);
    return -1;
}

/* string UTF-8 slice boundary rules, pinned from the retired prototype
 * interpreter (git history interp module, lines 807-818) */
static void check_slice(Node *n, const uint8_t *d, int64_t len,
                        int64_t a, int64_t b) {
    if (a < 0 || b > len || a > b) rterr(n, "slice out of bounds");
    if (a < len && (d[a] & 0xC0) == 0x80)
        rterr(n, "slice is not on a rune boundary");
    if (b < len && (d[b] & 0xC0) == 0x80)
        rterr(n, "slice is not on a rune boundary");
}

static Value *call_builtin(Node *n, Frame *fr);
static Value *call_fn(Node *call, int fi, Frame *caller, Node *at);

static Value *eval_node(Node *n, Frame *fr, bool copy, bool *fresh) {
    *fresh = true;
    switch (n->kind) {
    case E_INT: return v_int(n->ival);
    case E_STR: return v_str_new(n->sdata, n->slen);
    case E_BOOL: return v_bool(n->bval);
    case E_NEWLIST: return v_list_new();
    case E_NEWMAP: return v_map_new();
    case E_BUF: return v_buf_new();
    case E_BIN: return eval_bin(n, fr);
    case E_UN: {
        bool f;
        Value *v = eval_node(n->kids[0], fr, false, &f);
        if (!v || v->tag == V_VOID) {
            if (f && v) destroy_value(v);
            rterr(n, "unary operator on void");
        }
        Value *out;
        if (n->op == OP_NEG) {
            int64_t a = asint_x(n, v);
            out = wrap64((int64_t)(0u - (uint64_t)a));
        } else if (n->op == OP_BNOT) {
            out = wrap64(~asint_x(n, v));
        } else {
            if (v->tag != V_BOOL)
                rterr(n, "expected bool, found %s", type_name_of(v));
            out = v_bool(!v->i);
        }
        if (f) destroy_value(v);
        return out;
    }
    case E_IDENT: {
        CellRef c = cell_of(n, fr, n);
        Value *v = *c.v;
        if (!v) rterr(n, "use of uninitialized value %s", n->name->text);
        if (copy) { *fresh = true; return copy_value(v); }
        *fresh = false;
        return v;
    }
    case E_FIELD: {
        bool fb;
        Value *base = eval_node(n->kids[0], fr, false, &fb);
        if (!base || base->tag == V_VOID) {
            if (fb && base) destroy_value(base);
            rterr(n, "field access on non-struct");
        }
        if (base->tag != V_STRUCT) {
            if (fb) destroy_value(base);
            rterr(n, "field access on non-struct");
        }
        int k = field_slot(base->st->sid, n->name, n);
        Value *fld = base->st->fields[k];
        if (copy || fb) {
            Value *out = copy_value(fld);
            if (fb) destroy_value(base);
            *fresh = true;
            return out;
        }
        *fresh = false;
        return fld;
    }
    case E_INDEX: {
        bool fb;
        Value *base = eval_node(n->kids[0], fr, false, &fb);
        bool fi;
        Value *iv = eval_node(n->kids[1], fr, false, &fi);
        int64_t idx = asint_x(n, iv);
        if (fi) destroy_value(iv);
        Value *out = NULL;
        if (!base || base->tag == V_VOID) rterr(n, "index of void");
        switch (base->tag) {
        case V_LIST: {
            if (idx < 0 || idx >= base->list->len)
                rterr(n, "List index out of bounds");
            Value *el = base->list->items[idx];
            if (copy || fb) { out = copy_value(el); }
            else { *fresh = false; out = el; }
            break;
        }
        case V_BYTES: {
            if (!base->alive) rterr(n, "use of freed buffer");
            if (idx < 0 || idx >= base->by.n) rterr(n, "index out of bounds");
            out = v_int(base->by.d[idx]);
            break;
        }
        case V_BUF: {
            if (idx < 0 || idx >= base->by.n) rterr(n, "index out of bounds");
            out = v_int(base->by.d[idx]);
            break;
        }
        default:
            rterr(n, "cannot index %s", type_name_of(base));
        }
        if (fb) destroy_value(base);
        return out;
    }
    case E_SLICE: {
        bool fb;
        Value *base = eval_node(n->kids[0], fr, false, &fb);
        int64_t a = iarg_b(n, fr, n->kids[1]);
        int64_t b = iarg_b(n, fr, n->kids[2]);
        if (!base || base->tag == V_VOID) rterr(n, "slice of void");
        Value *out;
        if (base->tag == V_BYTES && base->is_str) {
            check_slice(n, base->by.d, base->by.n, a, b);
            out = v_str_new(base->by.d + a, b - a);
        } else if (base->tag == V_BYTES) {
            if (!base->alive) rterr(n, "use of freed buffer");
            if (a < 0 || b > base->by.n || a > b)
                rterr(n, "slice out of bounds");
            out = v_bytes_new(base->by.d + a, b - a);
        } else {
            rterr(n, "cannot slice this value");
        }
        if (fb) destroy_value(base);
        return out;
    }
    case E_STRUCTLIT: {
        int sid = (int)n->ival;
        Value *s = v_struct_new(sid, PRG->structs[sid].nfields);
        for (int k = 0; k < n->nkids; k++) {
            int f = field_slot(sid, n->fnames[k], n);
            if (s->st->fields[f]->tag != V_VOID)
                destroy_value(s->st->fields[f]);
            Value *val = Ec(n->kids[k], fr);
            s->st->fields[f] = coerce(val, PRG->structs[sid].ftypes[f]);
        }
        return s;
    }
    case E_CALL: {
        if (n->is_global == 3) return call_fn(n, n->fncount, fr, n);
        return call_builtin(n, fr);
    }
    default:
        rterr(n, "cannot evaluate node kind %d", (int)n->kind);
    }
    return NULL;
}

/* --------------------------------------------------------------- builtins */

static Value *Ev_arg(Node *arg, Frame *fr) {   /* std value arg: owned */
    Value *v = Ec(arg, fr);
    if (v->tag == V_VOID) { destroy_value(v); rterr(arg, "void argument to std function"); }
    return v;
}

/* owned int-valued std argument (destroys the temporary) */
static int64_t iv_arg(Node *n, Frame *fr, Node *arg) {
    Value *v = Ev_arg(arg, fr);
    int64_t x = asint_x(n, v);
    destroy_value(v);
    return x;
}

/* int argument evaluated in borrow mode; frees only owned temporaries */
static int64_t iarg_b(Node *n, Frame *fr, Node *arg) {
    bool fresh;
    Value *v = eval_node(arg, fr, false, &fresh);
    int64_t x = asint_x(n, v);
    if (fresh) destroy_value(v);
    return x;
}

/* bytes payload argument; copy returned, temporaries freed */
static Bytes barg_b(Node *n, Frame *fr, Node *arg) {
    bool fresh;
    Value *v = eval_node(arg, fr, false, &fresh);
    (void)n;
    Bytes b = as_bytes_v(v);
    if (fresh) destroy_value(v);
    return b;
}

static Value *std_target(Node *arg, Frame *fr, const char *name,
                         VTag want, Node *at) {
    if (arg->kind != E_IDENT || arg->slot < 0)
        rterr(at, "%s expects a variable to borrow", name);
    CellRef c = cell_of(arg, fr, at);
    Value *v = *c.v;
    if (!v) rterr(at, "use of uninitialized value %s", arg->name->text);
    if (want != V_VOID && v->tag != want)
        rterr(at, "%s expects a %s", name, want == V_LIST ? "List" :
              want == V_BUF ? "Buf" : "Map");
    return v;
}

static void lv_push(Value *listv, Value *item) {
    ListVal *L = listv->list;
    if (L->len == L->cap) {
        uint64_t nc = L->cap ? (uint64_t)L->cap * 2ull : 4ull;
        L->items = xrealloc(L->items, (size_t)nc * sizeof(Value *));
        L->cap = (int64_t)nc;
    }
    L->items[L->len++] = item;
    acc_alloc(8);
}

static Value *bi_len(Node *n, Frame *fr) {
    bool fresh;
    Value *v = eval_node(n->kids[0], fr, false, &fresh);
    if (!v || v->tag == V_VOID) rterr(n, "len does not accept void");
    int64_t r;
    switch (v->tag) {
    case V_BYTES: r = v->by.n; break;
    case V_BUF:   r = v->by.n; break;
    case V_LIST:  r = v->list->len; break;
    case V_MAP:   r = v->map->n; break;
    default: rterr(n, "len does not accept %s", type_name_of(v)); return NULL;
    }
    if (fresh) destroy_value(v);
    return v_int(r);
}

static Value *bi_byte_at(Node *n, Frame *fr) {
    bool fresh;
    Value *s = eval_node(n->kids[0], fr, false, &fresh);
    if (!s || s->tag != V_BYTES || !s->is_str)
        rterr(n, "byte_at expects a string");
    int64_t i = iarg_b(n, fr, n->kids[1]);
    if (i < 0 || i >= s->by.n) rterr(n, "byte_at out of bounds");
    uint8_t byte = s->by.d[i];
    if (fresh) destroy_value(s);
    return v_int(byte);
}

bool utf8_decode_ok(const uint8_t *d, int64_t n, int64_t *badpos,
                    const char **why) {
    int64_t i = 0;
    while (i < n) {
        uint8_t c = d[i];
        if (c < 0x80) { i++; continue; }
        int need;
        if ((c & 0xE0) == 0xC0) need = 1;
        else if ((c & 0xF0) == 0xE0) need = 2;
        else if ((c & 0xF8) == 0xF0) need = 3;
        else { *badpos = i; *why = "invalid start byte"; return false; }
        for (int k = 1; k <= need; k++) {
            if (i + k >= n) { *badpos = i; *why = "unexpected end of data"; return false; }
            if ((d[i + k] & 0xC0) != 0x80) {
                *badpos = i; *why = "invalid continuation byte"; return false;
            }
        }
        /* reject surrogates and overlongs like CPython */
        if (need == 2 && d[i] == 0xED && (d[i + 1] & 0xE0) == 0xA0) {
            *badpos = i; *why = "invalid continuation byte"; return false;
        }
        if ((need == 1 && c < 0xC2) ||
            (need == 2 && c == 0xE0 && d[i + 1] < 0xA0) ||
            (need == 3 && (c > 0xF4 || (c == 0xF0 && d[i + 1] < 0x90) ||
                           (c == 0xF4 && d[i + 1] > 0x8F)))) {
            *badpos = i; *why = "invalid start byte"; return false;
        }
        i += need + 1;
    }
    return true;
}

static void sh_append(char **buf, int64_t *len, int64_t *cap,
                      const char *s, int64_t n) {
    int64_t need = *len + n + 1;
    if (need > *cap) {
        while (*cap < need) *cap *= 2;
        *buf = xrealloc(*buf, (size_t)*cap);
    }
    memcpy(*buf + *len, s, (size_t)n);
    *len += n;
    (*buf)[*len] = 0;
}

/* POSIX shell command line from a List[string]. Every argument is single
 * quoted; an embedded quote is closed, escaped and reopened. */
static char *cmd_from_list(Value *lv) {
    int64_t cap = 256, len = 0;
    char *buf = xmalloc((size_t)cap);
    buf[0] = 0;
    for (int64_t k = 0; k < lv->list->len; k++) {
        Value *item = lv->list->items[k];
        int64_t n = item->tag == V_BYTES ? item->by.n : 0;
        const uint8_t *s = item->tag == V_BYTES ? item->by.d : (const uint8_t *)"";
        sh_append(&buf, &len, &cap, "'", 1);
        int64_t start = 0;
        for (int64_t i = 0; i < n; i++) {
            if (s[i] == '\'') {
                if (i > start) sh_append(&buf, &len, &cap, (const char *)s + start, i - start);
                sh_append(&buf, &len, &cap, "'\\''", 4);
                start = i + 1;
            }
        }
        if (n > start) sh_append(&buf, &len, &cap, (const char *)s + start, n - start);
        sh_append(&buf, &len, &cap, "' ", 2);
    }
    return buf;
}

/* NUL-terminated argv for the argv-based runner. */
static char **argv_from_list(Value *lv) {
    char **argv = xmalloc(sizeof(char *) * (size_t)(lv->list->len + 1));
    for (int64_t k = 0; k < lv->list->len; k++) {
        Value *item = lv->list->items[k];
        const uint8_t *s = item->tag == V_BYTES ? item->by.d : (const uint8_t *)"";
        int64_t n = item->tag == V_BYTES ? item->by.n : 0;
        char *a = xmalloc((size_t)n + 1);
        if (n) memcpy(a, s, (size_t)n);
        a[n] = 0;
        argv[k] = a;
    }
    argv[lv->list->len] = NULL;
    return argv;
}

static void free_argv(char **argv) {
    if (!argv) return;
    for (int64_t k = 0; argv[k]; k++) free(argv[k]);
    free(argv);
}

static Value *process_capture_value(Node *n, Frame *fr) {
    bool pfr;
    Value *lv = eval_node(n->kids[0], fr, false, &pfr);
    if (lv->tag != V_LIST) rterr(n, "process_capture expects List[string]");
    char *cmd = cmd_from_list(lv);
    if (pfr) destroy_value(lv);
    FILE *pp = popen(cmd, "r");
    if (!pp) {
        free(cmd);
        seed_die("process_capture: cannot run command");
        return NULL;
    }
    int64_t cap = 1 << 16, len = 0;
    uint8_t *buf = xmalloc((size_t)cap);
    for (;;) {
        if (len == cap) {
            cap *= 2;
            if (cap > g_max_alloc + 1) cap = g_max_alloc + 2;
            buf = xrealloc(buf, (size_t)cap + 1);
        }
        size_t got = fread(buf + len, 1, (size_t)(cap - len), pp);
        len += (int64_t)got;
        if (got == 0) break;
    }
    g_last_process_status = fold_wait_status(pclose(pp));
    free(cmd);
    if (len > g_max_alloc) {
        free(buf);
        seed_die("process_capture: output exceeds allocation limit %lld",
                 (long long)g_max_alloc);
        return NULL;
    }
    Value *out = v_str_new(buf, len);
    free(buf);
    return out;
}

static Value *call_builtin(Node *n, Frame *fr) {
    switch (n->fncount) {
    case B_ARGS: {
        Value *L = v_list_new();
        for (int k = 0; k < g_nargs; k++)
            lv_push(L, v_str_new((const uint8_t *)g_args[k],
                                 (int64_t)strlen(g_args[k])));
        return L;
    }
    case B_LEN: return bi_len(n, fr);
    case B_BYTE_AT: return bi_byte_at(n, fr);
    case B_INT: {
        int64_t x = iarg_b(n, fr, n->kids[0]);
        return v_int(x);
    }
    case B_U8: {
        int64_t x = iarg_b(n, fr, n->kids[0]);
        return v_int(x & 0xFF);
    }
    case B_STR: {
        bool fresh;
        Value *v = eval_node(n->kids[0], fr, false, &fresh);
        int64_t len;
        char *s = as_string_v(v, &len);
        Value *out = v_str_new((const uint8_t *)s, len);
        free(s);
        if (fresh) destroy_value(v);
        return out;
    }
    case B_BYTES: {
        Bytes b = barg_b(n, fr, n->kids[0]);
        Value *out = v_bytes_new(b.d, b.n);
        free(b.d);
        return out;
    }
    case B_BUFFER: {
        int64_t x = iarg_b(n, fr, n->kids[0]);
        if (x < 0) rterr(n, "buffer size must be non-negative");
        if (x > g_max_alloc)
            rterr(n, "buffer(%lld) exceeds allocation limit %lld",
                  (long long)x, (long long)g_max_alloc);
        uint8_t *d = xmalloc((size_t)(x > 0 ? x : 1));
        memset(d, 0, (size_t)x);
        Value *out = v_bytes_new(d, x);
        free(d);
        return out;
    }
    case B_BUF: return v_buf_new();
    case B_PRINT: {
        bool fresh;
        Value *v = eval_node(n->kids[0], fr, false, &fresh);
        if (v->tag == V_INT) {
            printf("%lld", (long long)v->i);
        } else if (v->tag == V_BOOL) {
            printf("%s", v->i ? "true" : "false");
        } else if (v->tag == V_BYTES) {
            if (v->by.n) fwrite(v->by.d, 1, (size_t)v->by.n, stdout);
        }
        /* The compiled runtime terminates every print with a newline. */
        fputc('\n', stdout);
        fflush(stdout);
        if (fresh) destroy_value(v);
        return v_void();
    }
    case B_DIE: {
        int64_t len;
        Value *v = Eb(n->kids[0], fr);
        char *s = as_string_v(v, &len);
        char *msg = xmalloc((size_t)len + 1);
        memcpy(msg, s, (size_t)len);
        msg[len] = 0;
        free(s);
        seed_die("%s", msg);
        free(msg);
        return NULL;
    }
    case B_READ_FILE: {
        bool pfr;
        Value *pv = eval_node(n->kids[0], fr, false, &pfr);
        int64_t plen;
        char *path = as_string_v(pv, &plen);
        char *ps = xmalloc((size_t)plen + 1);
        memcpy(ps, path, (size_t)plen); ps[plen] = 0;
        if (pfr) destroy_value(pv);
        FILE *fp = fopen(ps, "rb");
        if (!fp) {
            char *rep = py_repr((const uint8_t *)ps, plen);
            seed_die("read_file(%s): [Errno %d] %s: %s",
                     rep, errno, strerror(errno), rep);
            return NULL;
        }
        int64_t cap = 1 << 16, len = 0;
        uint8_t *buf = xmalloc((size_t)cap);
        for (;;) {
            if (len == cap) {
                cap *= 2;
                if (cap > g_max_alloc + 1) cap = g_max_alloc + 2; /* stop */
                buf = xrealloc(buf, (size_t)cap + 1);
            }
            size_t got = fread(buf + len, 1, (size_t)(cap - len), fp);
            len += (int64_t)got;
            if (got == 0) break;
        }
        fclose(fp);
        if (len > g_max_alloc) {
            char *rep = py_repr((const uint8_t *)ps, plen);
            seed_die("read_file(%s): exceeds allocation limit %lld",
                     rep, (long long)g_max_alloc);
            return NULL;
        }
        int64_t bad; const char *why;
        /* read_file returns the bytes; UTF-8 is validated by str(bytes), the
         * same as the self-hosted runtime. Validating here would make seed0
         * unable to read ELF/Mach-O/PE images (e.g. seedc --lib-info). */
        (void)bad; (void)why;
        Value *out = v_str_new(buf, len);
        free(buf); free(ps);
        return out;
    }
    case B_WRITE_FILE: {
        bool pfr;
        Value *pv = eval_node(n->kids[0], fr, false, &pfr);
        int64_t plen;
        char *path = as_string_v(pv, &plen);
        char *ps = xmalloc((size_t)plen + 1);
        memcpy(ps, path, (size_t)plen); ps[plen] = 0;
        Bytes data = barg_b(n, fr, n->kids[1]);
        FILE *fp = fopen(ps, "wb");
        if (!fp) {
            char *rep = py_repr((const uint8_t *)ps, plen);
            seed_die("write_file(%s): [Errno %d] %s: %s",
                     rep, errno, strerror(errno), rep);
            return NULL;
        }
        size_t w = data.n ? fwrite(data.d, 1, (size_t)data.n, fp) : 0;
        fclose(fp);
        if ((int64_t)w != data.n) {
            char *rep = py_repr((const uint8_t *)ps, plen);
            seed_die("write_file(%s): [Errno %d] %s: %s",
                     rep, errno, strerror(errno), rep);
            return NULL;
        }
        free(data.d); free(ps);
        return v_void();
    }
    case B_PUSH: {
        Node *t = n->kids[0];
        Value *list = std_target(t, fr, "push", V_LIST, n);
        Value *item = Ev_arg(n->kids[1], fr);
        lv_push(list, item);          /* adopts item */
        return v_void();
    }
    case B_POP: {
        Value *list = std_target(n->kids[0], fr, "pop", V_LIST, n);
        if (list->list->len == 0) rterr(n, "pop from empty List");
        Value *v = list->list->items[--list->list->len];
        acc_free(8);
        return v;                    /* ownership moves to caller */
    }
    case B_GET: {
        Node *t = n->kids[0];
        if (t->kind != E_IDENT || t->slot < 0)
            rterr(n, "get expects a variable to borrow");
        CellRef c = cell_of(t, fr, n);
        Value *tv = *c.v;
        if (!tv) rterr(n, "use of uninitialized value %s", t->name->text);
        if (tv->tag == V_LIST) {
            int64_t i = iv_arg(n, fr, n->kids[1]);
            if (i < 0 || i >= tv->list->len)
                rterr(n, "List index out of bounds");
            return copy_value(tv->list->items[i]);
        }
        if (tv->tag == V_MAP) {
            Value *kv = Ev_arg(n->kids[1], fr);
            int64_t found = -1;
            for (int64_t k = 0; k < tv->map->n; k++) {
                Bytes e = tv->map->e[k].key;
                if (e.n == kv->by.n &&
                    (e.n == 0 || memcmp(e.d, kv->by.d, (size_t)e.n) == 0)) {
                    found = k; break;
                }
            }
            if (found < 0) rterr(n, "Map key not found");
            Value *out = v_int(tv->map->e[found].val);
            destroy_value(kv);
            return out;
        }
        rterr(n, "get expects List or Map");
        return NULL;
    }
    case B_SET: {
        Node *t = n->kids[0];
        if (t->kind != E_IDENT || t->slot < 0)
            rterr(n, "set expects a variable to borrow");
        CellRef c = cell_of(t, fr, n);
        Value *tv = *c.v;
        if (!tv) rterr(n, "use of uninitialized value %s", t->name->text);
        if (tv->tag == V_LIST) {
            int64_t i = iv_arg(n, fr, n->kids[1]);
            if (i < 0 || i >= tv->list->len)
                rterr(n, "List index out of bounds");
            Value *v = Ev_arg(n->kids[2], fr);
            destroy_value(tv->list->items[i]);
            tv->list->items[i] = v;   /* adopts */
            return v_void();
        }
        if (tv->tag == V_MAP) {
            Value *kv = Ev_arg(n->kids[1], fr);
            Value *vv = Ev_arg(n->kids[2], fr);
            if (kv->tag != V_BYTES || !kv->is_str)
                rterr(n, "Map key must be string");
            int64_t found = -1;
            for (int64_t k = 0; k < tv->map->n; k++) {
                Bytes e = tv->map->e[k].key;
                if (e.n == kv->by.n &&
                    (e.n == 0 || memcmp(e.d, kv->by.d, (size_t)e.n) == 0)) {
                    found = k; break;
                }
            }
            int64_t ival = asint_x(n, vv);
            if (found >= 0) {
                tv->map->e[found].val = ival;
            } else {
                if (tv->map->n == tv->map->cap) {
                    int64_t nc = tv->map->cap ? tv->map->cap * 2 : 4;
                    tv->map->e = xrealloc(tv->map->e,
                                          (size_t)nc * sizeof(MapEntryKV));
                    tv->map->cap = nc;
                }
                Bytes key;
                key.n = kv->by.n;
                key.d = kv->by.n ? xmalloc((size_t)kv->by.n) : NULL;
                if (key.d) memcpy(key.d, kv->by.d, (size_t)kv->by.n);
                tv->map->e[tv->map->n].key = key;
                tv->map->e[tv->map->n].val = ival;
                tv->map->n++;
                acc_alloc(16);
            }
            destroy_value(kv); destroy_value(vv);
            return v_void();
        }
        rterr(n, "set expects List or Map");
        return NULL;
    }
    case B_HAS: {
        Value *tv = std_target(n->kids[0], fr, "has", V_MAP, n);
        Value *kv = Ev_arg(n->kids[1], fr);
        bool found = false;
        for (int64_t k = 0; k < tv->map->n; k++) {
            Bytes e = tv->map->e[k].key;
            if (e.n == kv->by.n &&
                (e.n == 0 || memcmp(e.d, kv->by.d, (size_t)e.n) == 0)) {
                found = true; break;
            }
        }
        destroy_value(kv);
        return v_bool(found);
    }
    case B_APPEND_U8: {
        Value *buf = std_target(n->kids[0], fr, "append_u8", V_BUF, n);
        int64_t x = iv_arg(n, fr, n->kids[1]);
        buf_reserve(buf, buf->by.n + 1);
        buf->by.d[buf->by.n++] = (uint8_t)(x & 0xFF);
        acc_alloc(1);
        return v_void();
    }
    case B_APPEND_BYTES: {
        Value *buf = std_target(n->kids[0], fr, "append_bytes", V_BUF, n);
        Bytes b = barg_b(n, fr, n->kids[1]);
        buf_reserve(buf, buf->by.n + b.n);
        if (b.n) memcpy(buf->by.d + buf->by.n, b.d, (size_t)b.n);
        buf->by.n += b.n;
        acc_alloc(b.n);
        free(b.d);
        return v_void();
    }
    case B_FILE_EXISTS: {
        bool pfr;
        Value *pv = eval_node(n->kids[0], fr, false, &pfr);
        int64_t plen;
        char *path = as_string_v(pv, &plen);
        char *ps = xmalloc((size_t)plen + 1);
        memcpy(ps, path, (size_t)plen); ps[plen] = 0;
        if (pfr) destroy_value(pv);
        /* Existence, not readability: directories are paths too. */
        struct stat st;
        bool ok = stat(ps, &st) == 0;
        free(ps);
        return v_bool(ok);
    }
    case B_PROCESS_RUN: {
        bool pfr;
        Value *lv = eval_node(n->kids[0], fr, false, &pfr);
        if (lv->tag != V_LIST) rterr(n, "process_run expects List[string]");
#ifdef _WIN32
        /* system() hands the line to cmd.exe, which mangles single quotes and
         * paths with spaces. _spawnvp quotes an argv directly, the same shape
         * the compiled Windows runtime uses. */
        char **argv = argv_from_list(lv);
        if (pfr) destroy_value(lv);
        intptr_t rc = _spawnvp(_P_WAIT, argv[0], (const char *const *)argv);
        free_argv(argv);
        g_last_process_status = rc < 0 ? 127 : (int64_t)rc;
        return v_int(g_last_process_status);
#else
        char *cmd = cmd_from_list(lv);
        if (pfr) destroy_value(lv);
        int rc = system(cmd);
        free(cmd);
        g_last_process_status = fold_wait_status(rc);
        return v_int(g_last_process_status);
#endif
    }
    case B_PROCESS_CAPTURE:
        return process_capture_value(n, fr);
    case B_PROCESS_STATUS:
        return v_int(g_last_process_status);
    case B_EXIT: {
        int64_t code = iarg_b(n, fr, n->kids[0]);
        exit((int)code);
    }
    case B_ENV: {
        bool pfr;
        Value *pv = eval_node(n->kids[0], fr, false, &pfr);
        int64_t plen;
        char *path = as_string_v(pv, &plen);
        char *ps = xmalloc((size_t)plen + 1);
        memcpy(ps, path, (size_t)plen); ps[plen] = 0;
        if (pfr) destroy_value(pv);
        const char *v = getenv(ps);
        free(ps);
        if (!v) return v_str_new((const uint8_t *)"", 0);
        return v_str_new((const uint8_t *)v, (int64_t)strlen(v));
    }
    default:
        rterr(n, "unknown builtin %d", n->fncount);
    }
    return NULL;
}

/* ------------------------------------------------------------- lvalues */

/* -------------------------------------------------------------- calls */

/* --------------------------------------------------------------- blocks */

static void shadow_push(Frame *fr, int slot) {
    if (sh_n == sh_cap) {
        sh_cap = sh_cap ? sh_cap * 2 : 64;
        sh_stack = xrealloc(sh_stack, (size_t)sh_cap * sizeof(ShadowSave));
    }
    sh_stack[sh_n].fr = fr;
    sh_stack[sh_n].slot = slot;
    sh_stack[sh_n].old = fr->f[slot];
    sh_stack[sh_n].oldt = fr->ty[slot];
    sh_n++;
}

static int exec_stmt(Node *s, Frame *fr, Value **retd);

static int exec_block(Node *blk, Frame *fr, Value **retd) {
    int height = sh_n;
    int ctl = 0;
    for (int k = 0; k < blk->nkids; k++) {
        ctl = exec_stmt(blk->kids[k], fr, retd);
        if (ctl) break;
    }
    while (sh_n > height) {
        sh_n--;
        ShadowSave *sv = &sh_stack[sh_n];
        Frame *f2 = sv->fr;
        if (f2->f[sv->slot] && f2->f[sv->slot] != sv->old)
            destroy_value(f2->f[sv->slot]);
        f2->f[sv->slot] = sv->old;
        f2->ty[sv->slot] = sv->oldt;
    }
    return ctl;
}

static int exec_stmt(Node *s, Frame *fr, Value **retd) {
    switch (s->kind) {
    case S_LET: {
        bool f0;
        Value *v = EVal(s->kids[0], fr, true, &f0);
        if (v->tag == V_VOID)
            rterr(s, "cannot bind void to variable %s",
                  s->name ? s->name->text : "?");
        if (s->is_global == 1) {   /* top-level global let */
            GV_TY[s->slot] = s->decl_type;
            GV[s->slot] = coerce(v, s->decl_type);
            return 0;
        }
        shadow_push(fr, s->slot);
        fr->ty[s->slot] = s->decl_type;
        fr->f[s->slot] = coerce(v, s->decl_type);
        return 0;
    }
    case S_ASSIGN: {
        bool fv;
        Value *v = EVal(s->kids[1], fr, true, &fv);
        if (v->tag == V_VOID) rterr(s, "cannot assign void");
        Node *t = s->kids[0];
        if (t->kind == E_IDENT) {
            CellRef c = cell_of(t, fr, t);
            if (c.isconst)
                rterr(t, "cannot assign to const %s", t->name->text);
            if (*c.v == v) v = copy_value(v);
            Value *cv = coerce(v, c.ty ? *c.ty : NULL);
            if (*c.v) destroy_value(*c.v);
            *c.v = cv;
            return 0;
        }
        if (t->kind == E_FIELD) {
            bool fb;
            Value *base = EVal(t->kids[0], fr, false, &fb);
            if (!base || base->tag != V_STRUCT)
                rterr(t, "field access on non-struct");
            int k = field_slot(base->st->sid, t->name, t);
            Type *fty = PRG->structs[base->st->sid].ftypes[k];
            Value *cv = coerce(v, fty);
            destroy_value(base->st->fields[k]);
            base->st->fields[k] = cv;
            if (fb) {
                /* owning a temporary container after installing a value in
                 * it would cascade; leak the temporary like Python GC sees
                 * fit (this path does not occur in the seedc corpus). */
            }
            return 0;
        }
        if (t->kind == E_INDEX) {
            bool fb;
            Value *base = EVal(t->kids[0], fr, false, &fb);
            int64_t idx = iarg_b(s, fr, t->kids[1]);
            if (!base || base->tag == V_VOID) rterr(t, "index of void");
            if (base->tag == V_LIST) {
                if (idx < 0 || idx >= base->list->len)
                    rterr(t, "List index out of bounds");
                destroy_value(base->list->items[idx]);
                base->list->items[idx] = v;    /* adopts */
                return 0;
            }
            if (base->tag == V_BYTES) {
                if (base->is_str) rterr(t, "string is immutable");
                if (!base->alive) rterr(t, "use of freed buffer");
                if (idx < 0 || idx >= base->by.n)
                    rterr(t, "index out of bounds");
                base->by.d[idx] = (uint8_t)(asint_x(s, v) & 0xFF);
                destroy_value(v);
                return 0;
            }
            if (base->tag == V_BUF) {
                if (idx < 0 || idx >= base->by.n)
                    rterr(t, "index out of bounds");
                base->by.d[idx] = (uint8_t)(asint_x(s, v) & 0xFF);
                destroy_value(v);
                return 0;
            }
            rterr(t, "indexing non-container");
        }
        rterr(s, "left side is not assignable");
        return 0;
    }
    case S_EXPR: {
        bool f;
        Value *v = EVal(s->kids[0], fr, true, &f);
        if (f && v) destroy_value(v);
        return 0;
    }
    case S_BLOCK:
        return exec_block(s, fr, retd);
    case S_IF: {
        bool f;
        Value *c = EVal(s->kids[0], fr, false, &f);
        bool t = truthy_b(s, c, "if condition is not bool");
        if (f && c) destroy_value(c);
        if (t) return exec_block(s->kids[1], fr, retd);
        if (s->nkids >= 3) return exec_block(s->kids[2], fr, retd);
        return 0;
    }
    case S_WHILE: {
        for (;;) {
            bool f;
            Value *c = EVal(s->kids[0], fr, false, &f);
            bool t = truthy_b(s, c, "while condition is not bool");
            if (f && c) destroy_value(c);
            if (!t) return 0;
            int ctl = exec_block(s->kids[1], fr, retd);
            if (ctl == 1) return 0;         /* break */
            if (ctl == 3) return ctl;       /* return */
            if (ctl == 2) continue;         /* continue */
            if (ctl) return ctl;
        }
    }
    case S_RETURN: {
        if (s->nkids == 0) { *retd = NULL; return 3; }
        bool f;
        *retd = EVal(s->kids[0], fr, true, &f);
        return 3;
    }
    case S_BREAK: return 1;
    case S_CONTINUE: return 2;
    default:
        rterr(s, "cannot execute statement kind %d", (int)s->kind);
    }
    return 0;
}

/* ------------------------------------------------------------------ calls */

static Value *call_fn(Node *call, int fi, Frame *caller, Node *at) {
    if (g_depth >= g_max_depth) seed_die("stack overflow");
    g_depth++;
    FnDecl *f = &PRG->fns[fi];
    int nl = f->nlocals;
    if (nl < f->nparams) nl = f->nparams;
    if (nl < 1) nl = 1;
    Frame fr;
    fr.f = xmalloc((size_t)nl * sizeof(Value *));
    fr.al = xmalloc((size_t)nl * sizeof(Value **));
    fr.ty = xmalloc((size_t)nl * sizeof(Type *));
    for (int k = 0; k < nl; k++) { fr.f[k] = NULL; fr.al[k] = NULL; fr.ty[k] = NULL; }
    fr.n = nl;

    int sh0 = sh_n;
    for (int k = 0; k < f->nparams; k++) {
        int slot = f->pslots[k];
        if (f->is_ref[k]) {
            Node *a = call->kids[k];
            if (a->kind != E_IDENT || a->slot < 0 ||
                (a->is_global != 0 && a->is_global != 1))
                rterr(at, "ref argument must be a variable");
            CellRef c = cell_of(a, caller, at);
            if (!*c.v) rterr(at, "use of uninitialized value %s",
                              a->name->text);
            fr.al[slot] = c.v;
            fr.ty[slot] = c.ty ? *c.ty : NULL;
        } else {
            bool fr2;
            Value *v = EVal(call->kids[k], caller, true, &fr2);
            if (v->tag == V_VOID) { destroy_value(v); rterr(at, "void argument"); }
            fr.f[slot] = coerce(v, f->ptypes[k]);
            fr.ty[slot] = f->ptypes[k];
        }
    }

    Value *retd = NULL;
    int ctl = exec_block(f->body, &fr, &retd);

    /* destroy live slot values */
    for (int k = 0; k < nl; k++) {
        if (!fr.al[k] && fr.f[k] && fr.f[k] != retd) destroy_value(fr.f[k]);
    }
    /* restore any shadow stack entries the block loop already unwound;
     * blocks pop their own marks, so anything above sh0 is from the body's
     * top level (which the prototype's scope pop also destroys). */
    while (sh_n > sh0) {
        sh_n--;
        ShadowSave *sv = &sh_stack[sh_n];
        Frame *f2 = sv->fr;
        if (f2->f[sv->slot] && f2->f[sv->slot] != sv->old &&
            f2->f[sv->slot] != retd)
            destroy_value(f2->f[sv->slot]);
        f2->f[sv->slot] = sv->old;
        f2->ty[sv->slot] = sv->oldt;
    }

    free(fr.f); free(fr.al); free(fr.ty);
    g_depth--;
    if (ctl == 1 || ctl == 2) rterr(at, "break/continue outside loop");
    if (retd && f->ret) retd = coerce(retd, f->ret);
    if (!retd) retd = v_void();
    return retd;
}

/* ---------------------------------------------------------------- runner */

int seed0_run(Program *p, const char *path, int nargs, char **args) {
    PRG = p;
    G_PATH = path;
    g_nargs = nargs;
    g_args = args;

    const char *st = getenv("SEED_STACK");
    if (st && *st) {
        errno = 0;
        long long v = strtoll(st, NULL, 10);
        if (errno == 0 && v >= 1) g_max_depth = v;
    }
    const char *al = getenv("SEED_ALLOC");
    if (al && *al) {
        errno = 0;
        long long v = strtoll(al, NULL, 10);
        if (errno == 0 && v >= 0) g_max_alloc = v;
    }

    GV_N = p->globals.n;
    GV = xmalloc((size_t)(GV_N > 0 ? GV_N : 1) * sizeof(Value *));
    GV_TY = xmalloc((size_t)(GV_N > 0 ? GV_N : 1) * sizeof(Type *));
    GV_CONST = xmalloc((size_t)(GV_N > 0 ? GV_N : 1) * sizeof(bool));
    for (int k = 0; k < GV_N; k++) { GV[k] = NULL; GV_TY[k] = NULL; GV_CONST[k] = false; }

    g_abort_ready = 1;
    if (setjmp(g_abort)) {
        fflush(stdout);
        if (g_err.kind == 1) fprintf(stderr, "seed: %s\n", g_err.msg);
        else fprintf(stderr, "runtime error: %s\n", g_err.msg);
        fflush(stderr);
        g_abort_ready = 0;
        return 1;
    }

    /* consts first, then global lets, each evaluated once (prototype order) */
    for (int k = 0; k < p->ncdecls; k++) {
        Node *d = p->cdecls[k];
        bool f;
        Value *v = EVal(d->kids[0], NULL, true, &f);
        if (v->tag == V_VOID)
            rterr(d, "const %s is void", d->name->text);
        GV[d->slot] = v;
        GV_CONST[d->slot] = true;
    }
    for (int k = 0; k < p->ngdecls; k++) {
        Node *d = p->gdecls[k];
        bool f;
        Value *v = EVal(d->kids[0], NULL, true, &f);
        if (v->tag == V_VOID)
            rterr(d, "global %s is void", d->name->text);
        GV_TY[d->slot] = d->decl_type;
        GV[d->slot] = coerce(v, d->decl_type);
    }

    int mi = -1;
    for (int k = 0; k < p->nfns; k++)
        if (strcmp(p->fns[k].name->text, "main") == 0) { mi = k; break; }
    if (mi < 0) rterr(NULL, "missing 'fn main()'");

    /* synthesize a zero-arg call node */
    static Node maincall;
    memset(&maincall, 0, sizeof maincall);
    maincall.kind = E_CALL;
    maincall.is_global = 3;
    maincall.fncount = mi;
    maincall.line = p->fns[mi].line;
    Value *rv = call_fn(&maincall, mi, NULL, &maincall);
    destroy_value(rv);

    for (int k = 0; k < GV_N; k++)
        if (GV[k]) { destroy_value(GV[k]); GV[k] = NULL; }

    g_abort_ready = 0;
    return 0;
}

