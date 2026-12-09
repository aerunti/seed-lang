/* seed0 parser — recursive descent mirroring the prototype's parser module
 * (the Python prototype retired in N9 P7; the contract and corpus pin it).
 * Two phases: a token prescan collects struct/global/const names (mirrors
 * _prescan_structs and makes forward references resolvable), then the main
 * pass builds the AST with slot resolution per function.
 * Constructs outside the frozen subset are rejected with a located
 * "syntax error" naming the construct — never parsed and mis-executed. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "seed0.h"

const char *const BUILTIN_NAMES[B_COUNT] = {
    "args", "read_file", "write_file", "die", "len", "byte_at", "int",
    "str", "u8", "buffer", "bytes", "append_u8", "append_bytes",
    "push", "pop", "get", "set", "has", "Buf", "print",
    "file_exists", "process_run", "process_capture", "env",
    "process_status", "exit",
};

typedef struct {
    Token *tok;
    int n, i;
    const char *path;
    Program *P;
    NameMap locals;     /* current function */
    int cur_fn;
} Pre;

static Node *node(Pre *R, NodeKind k) {
    (void)R;
    Node *n = xmalloc(sizeof(Node));
    memset(n, 0, sizeof(Node));
    n->kind = k;
    return n;
}

/* ------------------------------------------------------------------ helpers */

static Token *peek_tok(Pre *R, int off) {
    int j = R->i + off;
    return j < R->n ? &R->tok[j] : &R->tok[R->n - 1];
}

static _Noreturn void perr_tok(Pre *R, Token *t, const char *fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    die_syntax(R->path, t->line, t->col, buf);
}

static _Noreturn void perr(Pre *R, const char *fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    Token *t = peek_tok(R, 0);
    die_syntax(R->path, t->line, t->col, buf);
}

/* Python repr of a token value, for "expected X, found Y" messages */
static const char *tok_repr(Pre *R, Token *t) {
    (void)R;
    static char bufs[8][64];
    static int rot;
    char *b = bufs[(rot++) & 7];
    switch (t->kind) {
    case T_INT: snprintf(b, 64, "%lld", (long long)t->ival); break;
    case T_STR: snprintf(b, 64, "'%.56s'", t->sdata ? (char *)t->sdata : ""); break;
    case T_EOF: snprintf(b, 64, "''"); break;
    default: {
        const char *s = t->kind == T_PUNCT ? t->punct
                      : t->kind == T_KW ? KW_NAMES[t->kwid]
                      : t->text ? t->text->text : "";
        snprintf(b, 64, "'%.56s'", s);
    } break;
    }
    return b;
}

static bool at_tok(Pre *R, TokKind kind, const char *val) {
    Token *t = peek_tok(R, 0);
    if (t->kind != kind) return false;
    if (!val) return true;
    if (kind == T_PUNCT) return strcmp(t->punct, val) == 0;
    if (kind == T_KW) return strcmp(KW_NAMES[t->kwid], val) == 0;
    if (kind == T_IDENT) return strcmp(t->text->text, val) == 0;
    return false;
}

static bool at_kw(Pre *R, KwId k) { return peek_tok(R, 0)->kind == T_KW && peek_tok(R, 0)->kwid == (int)k; }

static Token *match_tok(Pre *R, TokKind kind, const char *val) {
    if (at_tok(R, kind, val)) return &R->tok[R->i++];
    return NULL;
}

static Token *expect_tok(Pre *R, TokKind kind, const char *val) {
    Token *t = peek_tok(R, 0);
    if (t->kind == kind && (!val || (kind == T_PUNCT ? strcmp(t->punct, val) == 0
                                : kind == T_IDENT ? strcmp(t->text->text, val) == 0
                                : true))) {
        R->i++;
        return t;
    }
    char expected[64];
    snprintf(expected, sizeof expected, "'%s'", val ? val
             : (kind == T_IDENT ? "IDENT" : kind == T_PUNCT ? "OP" : "token"));
    perr(R, "expected %s, found %s", expected, tok_repr(R, t));
    return NULL;
}

static void skip_semis(Pre *R) { while (match_tok(R, T_PUNCT, ";")); }

/* ------------------------------------------------------------------- types */

static Type *type_new(TypeTag tag, Interned *name) {
    Type *t = xmalloc(sizeof(Type));
    memset(t, 0, sizeof(Type));
    t->tag = tag; t->name = name; t->sid = -1;
    return t;
}

static Type *parse_type(Pre *R) {
    if (match_tok(R, T_PUNCT, "[")) {
        Token *sz = peek_tok(R, 0);
        if (sz->kind != T_INT) perr_tok(R, sz, "array size must be an integer");
        R->i++;
        expect_tok(R, T_PUNCT, "]");
        parse_type(R);
        perr(R, "array types outside bootstrap subset");
    }
    Token *nt = expect_tok(R, T_IDENT, NULL);
    Interned *name = nt->text;
    if (strcmp(name->text, "ptr") == 0) {
        parse_type(R);
        perr(R, "explicit pointers outside bootstrap subset");
    }
    if (strcmp(name->text, "Option") == 0 || strcmp(name->text, "Result") == 0) {
        perr(R, "Option/Result outside bootstrap subset");
    }
    if (strcmp(name->text, "List") == 0 || strcmp(name->text, "Map") == 0) {
        bool is_map = name->text[0] == 'M';
        if (!match_tok(R, T_PUNCT, "["))
            perr(R, "type '%s' requires arguments, e.g.: %s[T]", name->text, name->text);
        Type *a1 = parse_type(R);
        Type *a2 = NULL;
        while (match_tok(R, T_PUNCT, ",")) a2 = parse_type(R);
        expect_tok(R, T_PUNCT, "]");
        if (is_map && !a2) perr(R, "type 'Map' expects 2 argument(s), got 1");
        if (!is_map && a2) perr(R, "type 'List' expects 1 argument(s), got 2");
        Type *t = type_new(is_map ? TY_MAP : TY_LIST, name);
        t->args[0] = a1; t->args[1] = a2;
        t->nargs = a2 ? 2 : 1;
        return t;
    }
    /* primitive names are identifiers in the token stream */
    const char *s = name->text;
    if (!strcmp(s, "int")) return type_new(TY_INT, name);
    if (!strcmp(s, "i32")) return type_new(TY_I32, name);
    if (!strcmp(s, "u32")) return type_new(TY_U32, name);
    if (!strcmp(s, "u64")) return type_new(TY_U64, name);
    if (!strcmp(s, "u8")) return type_new(TY_U8, name);
    if (!strcmp(s, "bool")) return type_new(TY_BOOL, name);
    if (!strcmp(s, "string")) return type_new(TY_STRING, name);
    if (!strcmp(s, "bytes")) return type_new(TY_BYTES, name);
    if (!strcmp(s, "void")) return type_new(TY_VOID_TYPE, name);
    if (!strcmp(s, "Buf")) return type_new(TY_BUF_T, name);
    if (!strcmp(s, "f32") || !strcmp(s, "f64") || !strcmp(s, "rune")
        || !strcmp(s, "file"))
        perr(R, "type '%s' outside bootstrap subset", s);
    int sid = namemap_get(&R->P->structnames, name);
    if (sid >= 0) {
        Type *t = type_new(TY_STRUCT, name);
        t->sid = sid;
        return t;
    }
    perr(R, "unknown type name '%s'", s);
    return NULL;
}

/* --------------------------------------------------------------- operators */

typedef struct { const char *op; int prec; OpId id; } PrecEnt;
static const PrecEnt PREC[] = {
    {"||", 1, OP_OR}, {"&&", 2, OP_AND},
    {"|", 3, OP_BOR}, {"^", 4, OP_BXOR}, {"&", 5, OP_BAND},
    {"==", 6, OP_EQ}, {"!=", 6, OP_NE},
    {"<", 7, OP_LT}, {"<=", 7, OP_LE}, {">", 7, OP_GT}, {">=", 7, OP_GE},
    {"<<", 8, OP_SHL}, {">>", 8, OP_SHR},
    {"+", 9, OP_ADD}, {"-", 9, OP_SUB},
    {"*", 10, OP_MUL}, {"/", 10, OP_DIV}, {"%", 10, OP_MOD},
};

static int prec_of(Token *t, OpId *out) {
    if (t->kind != T_PUNCT) return -1;
    for (unsigned k = 0; k < sizeof PREC / sizeof PREC[0]; k++)
        if (strcmp(PREC[k].op, t->punct) == 0) { *out = PREC[k].id; return PREC[k].prec; }
    return -1;
}

/* -------------------------------------------------------------------- expr */

static Node *parse_expr(Pre *R);
static Node *parse_block_node(Pre *R);

static int builtin_id(Interned *name) {
    for (int k = 0; k < B_COUNT; k++)
        if (strcmp(BUILTIN_NAMES[k], name->text) == 0) return k;
    return -1;
}

static Node *parse_primary(Pre *R) {
    Token *t = peek_tok(R, 0);
    if (t->kind == T_INT) {
        R->i++;
        Node *n = node(R, E_INT); n->ival = t->ival; n->line = t->line; n->col = t->col;
        return n;
    }
    if (t->kind == T_STR) {
        R->i++;
        Node *n = node(R, E_STR); n->sdata = t->sdata; n->slen = t->slen;
        n->line = t->line; n->col = t->col;
        return n;
    }
    if (t->kind == T_KW && (t->kwid == KW_TRUE || t->kwid == KW_FALSE)) {
        R->i++;
        Node *n = node(R, E_BOOL); n->bval = t->kwid == KW_TRUE;
        n->line = t->line; n->col = t->col;
        return n;
    }
    if (t->kind == T_IDENT) {
        const char *s = t->text->text;
        if (!strcmp(s, "Buf")) {
            R->i++;
            expect_tok(R, T_PUNCT, "(");
            expect_tok(R, T_PUNCT, ")");
            Node *n = node(R, E_BUF);
            n->line = t->line; n->col = t->col;
            return n;
        }
        if (!strcmp(s, "List") || !strcmp(s, "Map")) {
            bool is_map = s[0] == 'M';
            R->i++;
            expect_tok(R, T_PUNCT, "[");
            Type *a1 = parse_type(R);
            Type *a2 = NULL;
            while (match_tok(R, T_PUNCT, ",")) a2 = parse_type(R);
            expect_tok(R, T_PUNCT, "]");
            expect_tok(R, T_PUNCT, "(");
            expect_tok(R, T_PUNCT, ")");
            Node *n = node(R, is_map ? E_NEWMAP : E_NEWLIST);
            n->line = t->line; n->col = t->col;
            n->t1 = a1; n->t2 = a2;
            return n;
        }
        /* struct literal lookahead (mirrors _looks_like_struct_lit) */
        Token *p1 = peek_tok(R, 1), *p2 = peek_tok(R, 2);
        if (p1->kind == T_PUNCT && !strcmp(p1->punct, "{")) {
            bool lit = false;
            if (p2->kind == T_PUNCT && !strcmp(p2->punct, "}"))
                lit = namemap_get(&R->P->structnames, t->text) >= 0;
            else if (p2->kind == T_IDENT) {
                Token *p3 = peek_tok(R, 3);
                if (p3->kind == T_PUNCT && !strcmp(p3->punct, ":")) lit = true;
            }
            if (lit) {
                int sid = namemap_get(&R->P->structnames, t->text);
                if (sid < 0)
                    perr(R, "unknown struct '%s' in literal", s);
                R->i++;
                expect_tok(R, T_PUNCT, "{");
                Node *n = node(R, E_STRUCTLIT);
                n->line = t->line; n->col = t->col;
                n->ival = sid;
                StructDecl *sd = &R->P->structs[sid];
                int cap = 8;
                n->fnames = xmalloc((size_t)cap * sizeof(Interned *));
                n->kids = xmalloc((size_t)cap * sizeof(Node *));
                if (!at_tok(R, T_PUNCT, "}")) {
                    for (;;) {
                        Token *ft = expect_tok(R, T_IDENT, NULL);
                        expect_tok(R, T_PUNCT, ":");
                        Node *fv = parse_expr(R);
                        int fi = -1;
                        for (int k = 0; k < sd->nfields; k++)
                            if (sd->fields[k] == ft->text) { fi = k; break; }
                        if (fi < 0)
                            perr_tok(R, ft, "unknown field '%s' in struct '%s'",
                                     ft->text->text, sd->name->text);
                        if (n->nkids == cap) {
                            cap *= 2;
                            n->fnames = xrealloc(n->fnames, (size_t)cap * sizeof(Interned *));
                            n->kids = xrealloc(n->kids, (size_t)cap * sizeof(Node *));
                        }
                        n->fnames[n->nkids] = ft->text;
                        n->kids[n->nkids] = fv;
                        n->nkids++;
                        /* duplicate field: checker behavior, accept last */
                        if (!match_tok(R, T_PUNCT, ",")) break;
                        if (at_tok(R, T_PUNCT, "}")) break;
                    }
                }
                expect_tok(R, T_PUNCT, "}");
                return n;
            }
        }
        R->i++;
        Node *n = node(R, E_IDENT);
        n->line = t->line; n->col = t->col;
        n->name = t->text;
        int ls = namemap_get(&R->locals, t->text);
        if (ls >= 0) { n->slot = ls; n->is_global = 0; }
        else {
            int gs = namemap_get(&R->P->globals, t->text);
            if (gs >= 0) { n->slot = gs; n->is_global = 1; }
            else { n->slot = -1; n->is_global = -1; }
        }
        return n;
    }
    if (t->kind == T_PUNCT && !strcmp(t->punct, "(")) {
        R->i++;
        Node *e = parse_expr(R);
        expect_tok(R, T_PUNCT, ")");
        return e;
    }
    if (t->kind == T_PUNCT && !strcmp(t->punct, "[")) {
        perr(R, "array literals outside bootstrap subset");
    }
    perr(R, "unexpected expression %s", tok_repr(R, t));
    return NULL;
}

static Node *parse_postfix(Pre *R) {
    Node *e = parse_primary(R);
    for (;;) {
        Token *t = peek_tok(R, 0);
        if (t->kind != T_PUNCT) break;
        if (!strcmp(t->punct, "(")) {
            if (e->kind != E_IDENT)
                perr(R, "only named functions can be called");
            Interned *fname = e->name;
            R->i++;
            Node *call = node(R, E_CALL);
            call->line = t->line; call->col = t->col;
            call->name = fname;
            int cap = 4;
            call->kids = xmalloc((size_t)cap * sizeof(Node *));
            call->argrefs = xmalloc((size_t)cap);
            if (!at_tok(R, T_PUNCT, ")")) {
                for (;;) {
                    bool is_ref = at_kw(R, KW_REF);
                    if (is_ref) R->i++;
                    Node *a = parse_expr(R);
                    if (call->nkids == cap) {
                        cap *= 2;
                        call->kids = xrealloc(call->kids, (size_t)cap * sizeof(Node *));
                        call->argrefs = xrealloc(call->argrefs, (size_t)cap);
                    }
                    call->kids[call->nkids] = a;
                    call->argrefs[call->nkids] = is_ref;
                    call->nkids++;
                    if (!match_tok(R, T_PUNCT, ",")) break;
                    if (at_tok(R, T_PUNCT, ")")) break;
                }
            }
            expect_tok(R, T_PUNCT, ")");
            /* resolution: user function wins over builtin name, matching
             * the interpreter's callee lookup */
            int fi = namemap_get(&R->P->fnnames, fname);
            int bi = builtin_id(fname);
            if (fi >= 0) { call->is_global = 3; call->fncount = fi; }
            else if (bi >= 0) { call->is_global = 2; call->fncount = bi; }
            else perr(R, "undefined function '%s'", fname->text);
            e = call;
            continue;
        }
        if (!strcmp(t->punct, "[")) {
            R->i++;
            Node *n = node(R, E_INDEX);
            n->line = t->line; n->col = t->col;
            n->kids = xmalloc(3 * sizeof(Node *));
            n->kids[0] = e;
            n->nkids = 1;                  /* index appended below */
            Node *ix = parse_expr(R);
            if (match_tok(R, T_PUNCT, "..")) {
                Node *end = parse_expr(R);
                expect_tok(R, T_PUNCT, "]");
                n->kind = E_SLICE;
                n->kids[1] = ix; n->kids[2] = end;
                n->nkids = 3;
                e = n;
            } else {
                expect_tok(R, T_PUNCT, "]");
                n->kids[1] = ix;
                n->nkids = 2;
                e = n;
            }
            continue;
        }
        if (!strcmp(t->punct, ".")) {
            R->i++;
            Token *ft = peek_tok(R, 0);
            if (ft->kind != T_IDENT)
                perr(R, "expected field after '.'");
            R->i++;
            Node *n = node(R, E_FIELD);
            n->line = t->line; n->col = t->col;
            n->kids = xmalloc(sizeof(Node *));
            n->kids[0] = e; n->nkids = 1;
            n->name = ft->text;
            e = n;
            continue;
        }
        if (!strcmp(t->punct, "?")) {
            perr(R, "'?' (try) outside bootstrap subset");
        }
        break;
    }
    return e;
}

static Node *parse_unary(Pre *R) {
    Token *t = peek_tok(R, 0);
    if (t->kind == T_PUNCT) {
        OpId op = OP_COUNT;
        if (!strcmp(t->punct, "-")) op = OP_NEG;
        else if (!strcmp(t->punct, "!")) op = OP_NOT;
        else if (!strcmp(t->punct, "~")) op = OP_BNOT;
        else if (!strcmp(t->punct, "&") || !strcmp(t->punct, "*"))
            perr(R, "'%s' (address/deref) outside bootstrap subset", t->punct);
        else op = OP_COUNT;
        if (op != OP_COUNT) {
            R->i++;
            Node *n = node(R, E_UN);
            n->line = t->line; n->col = t->col;
            n->op = op;
            n->kids = xmalloc(sizeof(Node *));
            n->kids[0] = parse_unary(R);
            n->nkids = 1;
            return n;
        }
    }
    return parse_postfix(R);
}

static Node *parse_binary(Pre *R, int min_prec) {
    Node *left = parse_unary(R);
    for (;;) {
        Token *t = peek_tok(R, 0);
        OpId op = OP_COUNT;
        int prec = prec_of(t, &op);
        if (prec < 0 || prec < min_prec) break;
        R->i++;
        Node *right = parse_binary(R, prec + 1);
        Node *n = node(R, E_BIN);
        n->line = t->line; n->col = t->col;
        n->op = op;
        n->kids = xmalloc(2 * sizeof(Node *));
        n->kids[0] = left; n->kids[1] = right; n->nkids = 2;
        left = n;
    }
    return left;
}

static Node *parse_expr(Pre *R) { return parse_binary(R, 0); }

/* --------------------------------------------------------------- statements */

static Node *parse_statement(Pre *R);

static Node *parse_block_node(Pre *R) {
    Token *start = expect_tok(R, T_PUNCT, "{");
    Node *b = node(R, S_BLOCK);
    b->line = start->line; b->col = start->col;
    int cap = 8;
    b->kids = xmalloc((size_t)cap * sizeof(Node *));
    while (!at_tok(R, T_PUNCT, "}")) {
        if (peek_tok(R, 0)->kind == T_EOF)
            perr_tok(R, start, "unterminated block; expected '}'");
        skip_semis(R);
        if (at_tok(R, T_PUNCT, "}")) break;
        Node *s = parse_statement(R);
        if (b->nkids == cap) {
            cap *= 2;
            b->kids = xrealloc(b->kids, (size_t)cap * sizeof(Node *));
        }
        b->kids[b->nkids++] = s;
    }
    expect_tok(R, T_PUNCT, "}");
    return b;
}

static Node *parse_let(Pre *R) {
    Token *kw = expect_tok(R, T_KW, "let");   /* consumes */
    (void)kw;
    Token *nt = peek_tok(R, 0);
    if (nt->kind != T_IDENT) perr(R, "expected variable name");
    R->i++;
    Node *n = node(R, S_LET);
    n->line = nt->line; n->col = nt->col;
    n->name = nt->text;
    if (match_tok(R, T_PUNCT, ":")) n->decl_type = parse_type(R);
    expect_tok(R, T_PUNCT, "=");
    n->kids = xmalloc(sizeof(Node *));
    n->kids[0] = parse_expr(R);
    n->nkids = 1;
    n->slot = namemap_put(&R->locals, nt->text);
    n->is_global = 0;
    skip_semis(R);
    return n;
}

static Node *parse_if(Pre *R) {
    Token *t = peek_tok(R, 0);
    R->i++;                          /* 'if' */
    Node *n = node(R, S_IF);
    n->line = t->line; n->col = t->col;
    n->kids = xmalloc(2 * sizeof(Node *));
    n->kids[0] = parse_expr(R);      /* cond */
    int cap = 2;
    Node *then = parse_block_node(R);
    /* kids[1] = then block; else chain stored as further kids */
    n->kids[1] = then; n->nkids = 2;
    while (at_kw(R, KW_ELSE)) {
        Token *et = peek_tok(R, 0);
        R->i++;
        Node *eb;
        if (at_kw(R, KW_IF)) {
            eb = parse_if(R);
            /* wrap in a one-statement block to mirror else_block */
            Node *w = node(R, S_BLOCK);
            w->line = et->line; w->col = et->col;
            w->kids = xmalloc(sizeof(Node *));
            w->kids[0] = eb; w->nkids = 1;
            eb = w;
        } else {
            eb = parse_block_node(R);
        }
        if (n->nkids == cap) {
            cap *= 2;
            n->kids = xrealloc(n->kids, (size_t)cap * sizeof(Node *));
        }
        n->kids[n->nkids++] = eb;
    }
    return n;
}

static Node *parse_while(Pre *R) {
    Token *t = peek_tok(R, 0);
    R->i++;
    Node *n = node(R, S_WHILE);
    n->line = t->line; n->col = t->col;
    n->kids = xmalloc(2 * sizeof(Node *));
    n->kids[0] = parse_expr(R);
    n->kids[1] = parse_block_node(R);
    n->nkids = 2;
    return n;
}

static void resolve_target(Pre *R, Node *e) {
    if (e->kind == E_IDENT && e->is_global == -1) {
        /* assignment to an undeclared name: prototype raises at runtime
         * only for reads; writes go to a fresh global slot, matching
         * dict assignment semantics inside functions that declare globals
         * — but Seed has no implicit globals, so reject. */
        perr(R, "undefined name '%s'", e->name->text);
    }
}

static Node *parse_statement(Pre *R) {
    Token *t = peek_tok(R, 0);
    if (at_tok(R, T_PUNCT, "{"))
        return parse_block_node(R);
    if (t->kind == T_KW) switch (t->kwid) {
    case KW_LET: return parse_let(R);
    case KW_IF: return parse_if(R);
    case KW_WHILE: return parse_while(R);
    case KW_RETURN: {
        R->i++;
        Node *n = node(R, S_RETURN);
        n->line = t->line; n->col = t->col;
        if (!at_tok(R, T_PUNCT, ";") && !at_tok(R, T_PUNCT, "}")
            && peek_tok(R, 0)->kind != T_EOF) {
            n->kids = xmalloc(sizeof(Node *));
            n->kids[0] = parse_expr(R);
            n->nkids = 1;
        }
        skip_semis(R);
        return n;
    }
    case KW_BREAK:
        R->i++; skip_semis(R);
        { Node *n = node(R, S_BREAK); n->line = t->line; n->col = t->col; return n; }
    case KW_CONTINUE:
        R->i++; skip_semis(R);
        { Node *n = node(R, S_CONTINUE); n->line = t->line; n->col = t->col; return n; }
    case KW_CONST:
        perr(R, "'const' is only allowed at top level");
    case KW_STRUCT: case KW_ENUM: case KW_FN: case KW_IMPORT:
        perr(R, "declaration is only allowed at top level");
    case KW_FOR: case KW_MATCH: case KW_SPAWN: case KW_PARALLEL:
    case KW_UNSAFE: case KW_PUB: case KW_IN: case KW_ELSE:
        perr(R, "'%s' outside bootstrap subset", KW_NAMES[t->kwid]);
    default: break;
    }
    /* expression or assignment statement */
    Node *e = parse_expr(R);
    if (match_tok(R, T_PUNCT, "=")) {
        resolve_target(R, e);
        Node *n = node(R, S_ASSIGN);
        n->line = e->line; n->col = e->col;
        n->kids = xmalloc(2 * sizeof(Node *));
        n->kids[0] = e;
        n->nkids = 1;                 /* value in kids[1] after parse */
        Node *v = parse_expr(R);
        n->kids[1] = v; n->nkids = 2;
        skip_semis(R);
        return n;
    }
    skip_semis(R);
    Node *n = node(R, S_EXPR);
    n->line = e->line; n->col = e->col;
    n->kids = xmalloc(sizeof(Node *));
    n->kids[0] = e; n->nkids = 1;
    return n;
}

/* ------------------------------------------------------------ declarations */

static void parse_fn_body(Pre *R, int fi) {
    FnDecl *f = &R->P->fns[fi];
    R->locals = (NameMap){0};
    R->cur_fn = fi;
    f->pslots = xmalloc((size_t)(f->nparams > 0 ? f->nparams : 1) * sizeof(int));
    for (int k = 0; k < f->nparams; k++)
        f->pslots[k] = namemap_put(&R->locals, f->params[k]);
    f->body = parse_block_node(R);
    f->nlocals = R->locals.n;
}

static void parse_params(Pre *R, FnDecl *f) {
    expect_tok(R, T_PUNCT, "(");
    int cap = 4;
    f->params = xmalloc((size_t)cap * sizeof(Interned *));
    f->ptypes = xmalloc((size_t)cap * sizeof(Type *));
    f->is_ref = xmalloc((size_t)cap);
    if (!at_tok(R, T_PUNCT, ")")) {
        for (;;) {
            bool is_ref = at_kw(R, KW_REF);
            if (is_ref) R->i++;
            Token *nt = peek_tok(R, 0);
            if (nt->kind != T_IDENT) perr(R, "expected parameter name");
            R->i++;
            expect_tok(R, T_PUNCT, ":");
            Type *ty = parse_type(R);
            if (f->nparams == cap) {
                cap *= 2;
                f->params = xrealloc(f->params, (size_t)cap * sizeof(Interned *));
                f->ptypes = xrealloc(f->ptypes, (size_t)cap * sizeof(Type *));
                f->is_ref = xrealloc(f->is_ref, (size_t)cap);
            }
            f->params[f->nparams] = nt->text;
            f->ptypes[f->nparams] = ty;
            f->is_ref[f->nparams] = is_ref;
            f->nparams++;
            if (!match_tok(R, T_PUNCT, ",")) break;
            if (at_tok(R, T_PUNCT, ")")) break;
        }
    }
    expect_tok(R, T_PUNCT, ")");
    if (match_tok(R, T_PUNCT, "->")) f->ret = parse_type(R);
}

/* ---------------------------------------------------------------- prescan */

static void prescan(Pre *R) {
    /* Collect struct names, global let/const names and function names from
     * the token stream, mirroring _prescan_structs and giving pass 2 the
     * tables it needs for resolution (including mutual recursion and
     * forward global references). */
    for (int k = 0; k < R->n; k++) {
        Token *t = &R->tok[k];
        if (t->kind != T_KW) continue;
        Token *nx = k + 1 < R->n ? &R->tok[k + 1] : NULL;
        if (!nx || nx->kind != T_IDENT) continue;
        switch (t->kwid) {
        case KW_STRUCT:
            namemap_put(&R->P->structnames, nx->text);
            break;
        case KW_LET: case KW_CONST:
            namemap_put(&R->P->globals, nx->text);
            break;
        case KW_FN:
            namemap_put(&R->P->fnnames, nx->text);
            break;
        default: break;
        }
    }
}

/* ------------------------------------------------------------------ program */

static void parse_source(Program *P, const char *src, int len, const char *path);

/* import "path"; — module flattening. The imported source is parsed into
 * the same Program with its declarations inline at the import position,
 * paths resolve against the importing file's directory, and a repeated
 * resolved path is skipped (which also cuts an import cycle). pub is
 * accepted as a marker; visibility enforcement is not the bootstrap's
 * job (docs/LANGUAGE.md §4.4). */
static char **g_modseen;
static int g_nmodseen;
static char **g_prescan_seen;
static int g_nprescan_seen;

static bool mod_seen_add(const char *full) {
    for (int k = 0; k < g_nmodseen; k++)
        if (strcmp(g_modseen[k], full) == 0) return true;
    g_modseen = xrealloc(g_modseen, (size_t)(g_nmodseen + 1) * sizeof(char *));
    char *dup = xmalloc(strlen(full) + 1);
    strcpy(dup, full);
    g_modseen[g_nmodseen++] = dup;
    return false;
}

/* Virtual target-ABI modules (std.os/std.isa/std.bare): the compiler
 * resolves them by name, there is no file. The bootstrap subset accepts
 * the import as a no-op in prescan and parse alike. */
static bool is_std_module(const char *s, int len) {
    return (len == 6 && memcmp(s, "std.os", 6) == 0) ||
           (len == 7 && memcmp(s, "std.isa", 7) == 0) ||
           (len == 8 && memcmp(s, "std.bare", 8) == 0);
}

static char *import_full_path(const char *cur_path, const char *rel, int rel_len) {
    /* Windows callers pass `dir\file.sd`; POSIX callers pass `dir/file.sd`.
     * Resolve against the last separator of either kind, otherwise a Windows
     * path loses its directory and every import is looked up in the cwd. */
    const char *slash = NULL;
    for (const char *p = cur_path; *p; p++)
        if (*p == '/' || *p == '\\') slash = p;
    int dirlen = slash ? (int)(slash - cur_path + 1) : 0;
    char *full = xmalloc((size_t)dirlen + (size_t)rel_len + 1);
    memcpy(full, cur_path, (size_t)dirlen);
    memcpy(full + dirlen, rel, (size_t)rel_len);
    full[dirlen + rel_len] = '\0';
    return full;
}

/* Imports flatten into one compilation unit. Predeclare names throughout the
 * import tree before parsing any bodies, so a function in an earlier module
 * can call a function defined by a later import just as it could in one file.
 * Keep each file's prescan ahead of its imports to preserve declaration IDs. */
static void prescan_tree(Program *P, const char *src, int len, const char *path) {
    for (int k = 0; k < g_nprescan_seen; k++)
        if (strcmp(g_prescan_seen[k], path) == 0) return;
    g_prescan_seen = xrealloc(g_prescan_seen,
        (size_t)(g_nprescan_seen + 1) * sizeof(char *));
    char *seen_path = xmalloc(strlen(path) + 1);
    strcpy(seen_path, path);
    g_prescan_seen[g_nprescan_seen++] = seen_path;

    Pre R = { .path = path, .P = P };
    lex_source(src, len, path, &R.tok, &R.n);
    prescan(&R);
    int depth = 0;
    for (int k = 0; k + 2 < R.n; k++) {
        Token *t = &R.tok[k];
        Token *st = &R.tok[k + 1];
        if (t->kind == T_PUNCT && strcmp(t->punct, "{") == 0) depth++;
        if (t->kind == T_PUNCT && strcmp(t->punct, "}") == 0) depth--;
        Token *end = &R.tok[k + 2];
        if (depth != 0 || t->kind != T_KW || t->kwid != KW_IMPORT ||
            st->kind != T_STR || end->kind != T_PUNCT ||
            strcmp(end->punct, ";") != 0)
            continue;
        if (is_std_module((const char *)st->sdata, st->slen)) continue;
        char *full = import_full_path(path, (const char *)st->sdata, st->slen);
        int mlen = 0;
        char *msrc = load_file(full, &mlen);
        prescan_tree(P, msrc, mlen, full);
        free(full);
    }
}

static void parse_fn_decl(Pre *R) {
    Program *P = R->P;
    R->i++;
    Token *nt = peek_tok(R, 0);
    if (nt->kind != T_IDENT) perr(R, "expected function name");
    R->i++;
    int fi = namemap_get(&P->fnnames, nt->text);
    if (fi < 0) fi = namemap_put(&P->fnnames, nt->text);
    while (P->nfns <= fi) {
        P->fns = xrealloc(P->fns, (size_t)(P->nfns + 1) * sizeof(FnDecl));
        memset(&P->fns[P->nfns], 0, sizeof(FnDecl));
        P->nfns++;
    }
    FnDecl *f = &P->fns[fi];
    f->name = nt->text;
    f->line = nt->line;
    parse_params(R, f);
    parse_fn_body(R, fi);
}

static void parse_source(Program *P, const char *src, int len, const char *path) {
    Pre R = { .path = path, .P = P, .locals = {0} };
    lex_source(src, len, path, &R.tok, &R.n);
    R.i = 0;
    /* structnames slots from prescan are placeholders; real StructDecl
     * array is filled in pass 2 in the same order, so ids match. */
    while (peek_tok(&R, 0)->kind != T_EOF) {
        skip_semis(&R);
        if (peek_tok(&R, 0)->kind == T_EOF) break;
        Token *t = peek_tok(&R, 0);
        if (t->kind == T_KW) switch (t->kwid) {
        case KW_PUB:
            R.i++;
            if (!at_kw(&R, KW_FN))
                perr(&R, "only 'pub fn' is exported");
            parse_fn_decl(&R);
            break;
        case KW_IMPORT: {
            R.i++;
            Token *st = peek_tok(&R, 0);
            if (st->kind != T_STR) perr(&R, "import expects a string path");
            R.i++;
            expect_tok(&R, T_PUNCT, ";");
            if (is_std_module((const char *)st->sdata, st->slen)) break;
            char *full = import_full_path(R.path, (const char *)st->sdata, st->slen);
            if (!mod_seen_add(full)) {
                int mlen = 0;
                char *msrc = load_file(full, &mlen);
                parse_source(P, msrc, mlen, full);
            }
            free(full);
            break;
        }
        case KW_ENUM:
            perr(&R, "'enum' outside bootstrap subset");
        case KW_UNSAFE:
            perr(&R, "'unsafe' outside bootstrap subset");
        case KW_STRUCT: {
            R.i++;
            Token *nt = peek_tok(&R, 0);
            if (nt->kind != T_IDENT) perr(&R, "expected struct name");
            R.i++;
            int sid = namemap_get(&P->structnames, nt->text);
            if (sid < 0) sid = namemap_put(&P->structnames, nt->text);
            /* grow structs array to sid */
            while (P->nstructs <= sid) {
                P->structs = xrealloc(P->structs,
                    (size_t)(P->nstructs + 1) * sizeof(StructDecl));
                memset(&P->structs[P->nstructs], 0, sizeof(StructDecl));
                P->nstructs++;
            }
            StructDecl *sd = &P->structs[sid];
            sd->name = nt->text;
            expect_tok(&R, T_PUNCT, "{");
            int cap = 4;
            sd->fields = xmalloc((size_t)cap * sizeof(Interned *));
            sd->ftypes = xmalloc((size_t)cap * sizeof(Type *));
            while (!at_tok(&R, T_PUNCT, "}")) {
                skip_semis(&R);
                if (at_tok(&R, T_PUNCT, "}")) break;
                Token *ft = peek_tok(&R, 0);
                if (ft->kind != T_IDENT) perr(&R, "expected field name");
                R.i++;
                expect_tok(&R, T_PUNCT, ":");
                Type *ty = parse_type(&R);
                if (sd->nfields == cap) {
                    cap *= 2;
                    sd->fields = xrealloc(sd->fields, (size_t)cap * sizeof(Interned *));
                    sd->ftypes = xrealloc(sd->ftypes, (size_t)cap * sizeof(Type *));
                }
                sd->fields[sd->nfields] = ft->text;
                sd->ftypes[sd->nfields] = ty;
                sd->nfields++;
                match_tok(&R, T_PUNCT, ";");
                match_tok(&R, T_PUNCT, ",");
            }
            expect_tok(&R, T_PUNCT, "}");
            skip_semis(&R);
            break;
        }
        case KW_CONST: {
            R.i++;
            Token *nt = peek_tok(&R, 0);
            if (nt->kind != T_IDENT) perr(&R, "expected const name");
            R.i++;
            expect_tok(&R, T_PUNCT, "=");
            Node *n = node(&R, S_LET);
            n->line = nt->line; n->col = nt->col;
            n->name = nt->text;
            n->kids = xmalloc(sizeof(Node *));
            n->kids[0] = parse_expr(&R);
            n->nkids = 1;
            n->slot = namemap_get(&P->globals, nt->text);
            skip_semis(&R);
            P->cdecls = xrealloc(P->cdecls, (size_t)(P->ncdecls + 1) * sizeof(Node *));
            P->cdecls[P->ncdecls++] = n;
            break;
        }
        case KW_LET: {
            Token *lt = peek_tok(&R, 0);
            R.i++;
            Token *nt = peek_tok(&R, 0);
            if (nt->kind != T_IDENT) perr(&R, "expected global name");
            R.i++;
            Node *n = node(&R, S_LET);
            n->line = lt->line; n->col = lt->col;
            n->name = nt->text;
            if (match_tok(&R, T_PUNCT, ":")) n->decl_type = parse_type(&R);
            expect_tok(&R, T_PUNCT, "=");
            n->kids = xmalloc(sizeof(Node *));
            n->kids[0] = parse_expr(&R);
            n->nkids = 1;
            n->slot = namemap_get(&P->globals, nt->text);
            n->is_global = 1;
            skip_semis(&R);
            P->gdecls = xrealloc(P->gdecls, (size_t)(P->ngdecls + 1) * sizeof(Node *));
            P->gdecls[P->ngdecls++] = n;
            break;
        }
        case KW_FN:
            parse_fn_decl(&R);
            break;
        default:
            perr(&R, "unexpected declaration %s at top level", tok_repr(&R, t));
        } else {
            perr(&R, "unexpected declaration %s at top level", tok_repr(&R, t));
        }
    }
}

bool parse_program(const char *src, int len, const char *path, Program *P) {
    memset(P, 0, sizeof(*P));
    P->consts = (NameMap){0};
    for (int i = 0; i < g_nmodseen; i++) free(g_modseen[i]);
    free(g_modseen);
    g_modseen = NULL;
    g_nmodseen = 0;
    for (int i = 0; i < g_nprescan_seen; i++) free(g_prescan_seen[i]);
    free(g_prescan_seen);
    g_prescan_seen = NULL;
    g_nprescan_seen = 0;
    prescan_tree(P, src, len, path);
    parse_source(P, src, len, path);
    return true;
}

/* ---------------------------------------------------------------- namemap */

int namemap_get(NameMap *m, Interned *key) {
    for (int k = 0; k < m->n; k++)
        if (m->e[k].key == key) return m->e[k].slot;
    return -1;
}

int namemap_put(NameMap *m, Interned *key) {
    int s = namemap_get(m, key);
    if (s >= 0) return s;
    if (m->n == m->cap) {
        m->cap = m->cap ? m->cap * 2 : 32;
        m->e = xrealloc(m->e, (size_t)m->cap * sizeof(MapEntry));
    }
    m->e[m->n].key = key;
    m->e[m->n].slot = m->n;
    return m->e[m->n++].slot;
}
