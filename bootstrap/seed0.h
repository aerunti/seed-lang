/* seed0 — stage-0 interpreter for the frozen bootstrap subset.
 * Contract: the supported bootstrap subset of docs/LANGUAGE.md. C11, no third-party deps.
 * Semantics were pinned line by line to the Python prototype's parser,
 * interpreter and values modules; the prototype retired in N9 P7 and the
 * contract plus the goldens are the record now. Anything outside the subset
 * is rejected with a located diagnostic, never silently accepted.
 */
#ifndef SEED0_H
#define SEED0_H

#include <setjmp.h>
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdarg.h>

/* ------------------------------------------------------------------- utils */

void *xmalloc(size_t n);
void *xrealloc(void *p, size_t n);
char *xfmt(const char *fmt, ...);
_Noreturn void die_syntax(const char *path, int line, int col, const char *msg);
_Noreturn void die_type(const char *path, int line, int col, const char *msg);
char *load_file(const char *path, int *out_len);

/* ------------------------------------------------------------------ intern */

typedef struct Interned {
    const char *text;   /* NUL-terminated copy */
    int len;
    int id;             /* stable index */
    struct Interned *next;
} Interned;

Interned *intern_text(const char *data, int len);
Interned *intern_cstr(const char *s);
extern int intern_count;

/* ------------------------------------------------------------------ lexer */

typedef enum {
    T_EOF, T_IDENT, T_INT, T_STR, T_KW, T_PUNCT,
} TokKind;

/* The lexer mirrors surface.KEYWORDS exactly (22 items). The parser accepts
 * only the subset keywords and rejects the rest with a located diagnostic. */
typedef enum {
    KW_FN, KW_LET, KW_CONST, KW_IF, KW_ELSE, KW_WHILE, KW_FOR, KW_IN,
    KW_RETURN, KW_BREAK, KW_CONTINUE, KW_STRUCT, KW_ENUM, KW_IMPORT,
    KW_PUB, KW_UNSAFE, KW_REF, KW_TRUE, KW_FALSE, KW_SPAWN, KW_PARALLEL,
    KW_MATCH,
    KW_KW_COUNT
} KwId;

extern const char *const KW_NAMES[KW_KW_COUNT];

/* builtins of the frozen subset, in id order;
 * B_BUF is the Buf() constructor (19th row of the table). */
typedef enum {
    B_ARGS, B_READ_FILE, B_WRITE_FILE, B_DIE, B_LEN, B_BYTE_AT, B_INT,
    B_STR, B_U8, B_BUFFER, B_BYTES, B_APPEND_U8, B_APPEND_BYTES,
    B_PUSH, B_POP, B_GET, B_SET, B_HAS, B_BUF, B_PRINT,
    B_FILE_EXISTS, B_PROCESS_RUN, B_PROCESS_CAPTURE, B_ENV,
    B_PROCESS_STATUS, B_EXIT, B_COUNT
} BuiltinId;

extern const char *const BUILTIN_NAMES[B_COUNT];

typedef struct {
    TokKind kind;
    int kwid;             /* T_KW */
    Interned *text;       /* T_IDENT/T_KW */
    int64_t ival;         /* T_INT (raw bit pattern, wrapping) */
    uint8_t *sdata; int slen; /* T_STR raw bytes */
    int line, col;
    const char *punct;    /* T_PUNCT text */
} Token;

/* Lex the whole source; returns tokens with *count. On failure, reports and
 * returns false. */
bool lex_source(const char *src, int len, const char *path,
                Token **out_tokens, int *out_count);

/* ------------------------------------------------------------------- AST */

typedef enum {
    /* expression nodes */
    E_INT, E_STR, E_BOOL, E_IDENT, E_CALL, E_FIELD, E_INDEX, E_SLICE,
    E_BIN, E_UN, E_STRUCTLIT, E_NEWLIST, E_NEWMAP, E_BUF,
    /* statement nodes */
    S_LET, S_ASSIGN, S_EXPR, S_IF, S_WHILE, S_BLOCK, S_RETURN,
    S_BREAK, S_CONTINUE,
} NodeKind;

/* binary/unary operators (evaluation-level ids) */
typedef enum {
    OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_MOD,
    OP_LT, OP_LE, OP_GT, OP_GE, OP_EQ, OP_NE,
    OP_AND, OP_OR, OP_NOT, OP_NEG, OP_BNOT,
    OP_BAND, OP_BOR, OP_BXOR, OP_SHL, OP_SHR,
    OP_COUNT
} OpId;

typedef enum {
    TY_INT, TY_I32, TY_U32, TY_U64, TY_U8, TY_BOOL,
    TY_STRING, TY_BYTES, TY_VOID_TYPE, TY_BUF_T,
    TY_LIST, TY_MAP, TY_STRUCT, TY_NAME_OTHER,
} TypeTag;

typedef struct Type Type;
struct Type {
    TypeTag tag;
    Interned *name;     /* primitive name or struct name */
    Type *args[2];      /* List[T] / Map[K,V] */
    int nargs;
    int sid;            /* TY_STRUCT: struct decl index, -1 until resolved */
};

typedef struct Node Node;
struct Node {
    NodeKind kind;
    int line, col;
    OpId op;              /* E_BIN/E_UN */
    Interned *name;       /* E_IDENT/E_FIELD/S_LET/struct member */
    int64_t ival;         /* E_INT; struct id for E_STRUCTLIT */
    uint8_t *sdata; int slen; /* E_STR bytes */
    bool bval;            /* E_BOOL */
    Node **kids; int nkids;
    /* resolution (parse-time): */
    int slot;             /* E_IDENT/S_LET/S_ASSIGN: global or local slot */
    int is_global;        /* 0 local slot, 1 global slot, 3 user fn */
    int fncount;          /* E_CALL: builtin id or FnDecl index */
    bool *argrefs;        /* E_CALL: per-argument ref flag */
    /* struct literal: field names parallel to kids, struct id in ival */
    Interned **fnames;
    /* assignment target pieces (S_ASSIGN) */
    Node *fobj;           /* E_FIELD base for assign target */
    /* container element types (E_NEWLIST/E_NEWMAP) and annotations (S_LET) */
    Type *t1, *t2, *decl_type;
};

typedef struct {
    Interned *name;
    int nparams;
    Interned **params;
    Type **ptypes;
    bool *is_ref;
    Type *ret;            /* NULL when none */
    Node *body;
    int line;
    int *pslots;          /* frame slot per parameter */
    int nlocals;          /* total frame slots */
} FnDecl;

typedef struct {
    Interned *name;
    int nfields;
    Interned **fields;
    Type **ftypes;
} StructDecl;

/* one name->slot map for globals, one per function for locals */
typedef struct {
    Interned *key;
    int slot;
} MapEntry;

typedef struct {
    MapEntry *e; int n, cap;
} NameMap;

int namemap_get(NameMap *m, Interned *key);
int namemap_put(NameMap *m, Interned *key); /* returns slot (creates) */

/* ---------------------------------------------------------------- program */

typedef struct {
    char *text; int len; const char *path;
    Token *tokens; int ntok;
    /* decls */
    NameMap globals;
    NameMap consts;          /* const name -> value slot in g_const */
    Node **gdecls; int ngdecls;   /* S_LET statements for globals */
    Node **cdecls; int ncdecls;
    FnDecl *fns; int nfns;
    StructDecl *structs; int nstructs;
    NameMap fnnames;         /* name -> index into fns */
    NameMap structnames;     /* name -> index into structs */
} Program;

bool parse_program(const char *src, int len, const char *path, Program *p);

/* ------------------------------------------------------------------ values */

typedef enum {
    V_VOID, V_INT, V_BOOL, V_BYTES, V_BUF, V_LIST, V_MAP, V_STRUCT,
} VTag;

typedef struct Value Value;
typedef struct ListVal ListVal;
typedef struct MapVal MapVal;
typedef struct StructVal StructVal;

typedef struct { uint8_t *d; int64_t n; } Bytes;

/* Value ownership model (P2c): every copy is deep, so each Value is solely
 * owned by exactly one cell/temporary. Reads in "borrow" mode return the
 * live pointer without a copy and must not be destroyed. */
struct Value {
    VTag tag;
    int64_t i;               /* V_INT; V_BOOL 0/1 */
    Bytes by;                /* V_BYTES (str: by.d UTF-8) / V_BUF payload */
    bool is_str;             /* V_BYTES subtype: string vs bytes */
    bool alive;              /* V_BYTES use-after-free check */
    int64_t buf_cap;         /* V_BUF capacity (growth) */
    ListVal *list;           /* V_LIST: items */
    MapVal *map;             /* V_MAP: string keys, int values */
    StructVal *st;           /* V_STRUCT */
};

struct ListVal { Value **items; int64_t len, cap; };
typedef struct { Bytes key; int64_t val; } MapEntryKV;
struct MapVal { MapEntryKV *e; int64_t n, cap; };
struct StructVal { int sid; Value **fields; };

Value *v_int(int64_t x);
Value *v_bool(bool b);
Value *v_void(void);
Value *v_str_new(const uint8_t *d, int64_t n);
Value *v_bytes_new(const uint8_t *d, int64_t n);
Value *v_buf_new(void);
Value *v_list_new(void);
Value *v_map_new(void);
Value *v_struct_new(int sid, int nfields);
Value *copy_value(const Value *v);   /* deep; every subset type is copyable */
void destroy_value(Value *v);        /* frees payload + the Value */
bool value_eq(const Value *a, const Value *b);
bool is_copyable(const Value *v);
const char *type_name_of(const Value *v);

/* conversions mirroring the prototype values module: as_int/as_string/as_bytes */
int64_t as_int_v(const Value *v);          /* raises on failure */
char *as_string_v(const Value *v, int64_t *len_out); /* owned bytes */
bool utf8_decode_ok(const uint8_t *d, int64_t n, int64_t *badpos, const char **why);
Bytes as_bytes_v(const Value *v);          /* copies payload into fresh buf */

/* --------------------------------------------------------------- runtime */

typedef struct {
    bool active;
    int kind;            /* 0 runtime error, 1 die */
    char *msg;           /* owned */
} SeedError;

extern SeedError g_err;
/* All failures abort evaluation via longjmp into seed0_run; the process
 * exits right after the diagnostic, so leaked temporaries are harmless. */
extern jmp_buf g_abort;
extern int g_abort_ready;
void rt_error(const char *fmt, ...);       /* runtime error + longjmp */
void seed_die(const char *fmt, ...);       /* die-class + longjmp */

/* live/peak byte accounting (diagnostics only, like RuntimeStats) */
extern int64_t g_live_bytes, g_peak_bytes;
void acc_alloc(int64_t n);
void acc_free(int64_t n);
extern int64_t g_max_alloc;   /* SEED_ALLOC; buffer/read_file limits */

int64_t str_byte_len(const Value *s);
void buf_reserve(Value *buf, int64_t need);

/* struct metadata, provided by the interpreter from the Program */
int g_struct_nfields(int sid);
const char *g_struct_name(int sid);

/* Python-style int(s,10) parse; error text via g_err */
int64_t as_int_string(const uint8_t *d, int64_t n);
int64_t parse_int_str(const uint8_t *d, int64_t n, bool *ok);

/* repr of bytes as a Python string repr (single quotes, escaped) */
char *py_repr(const uint8_t *d, int64_t n);

/* run the loaded program; returns process exit code. argv strings are the
 * user program's args(). */
int seed0_run(Program *p, const char *path, int nargs, char **args);

#endif /* SEED0_H */
