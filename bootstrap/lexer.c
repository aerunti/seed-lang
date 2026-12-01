/* seed0 lexer — mirrored byte for byte from the prototype's lexer module
 * (the Python prototype retired in N9 P7; the contract and the corpus
 * pin the behavior now).
 * Two-character operators are tried before one-character ones, in the same
 * table order; identifiers/keywords, decimal/hex ints, escaped strings,
 * "//" comments; line/col are 1-based, col counts bytes (the corpus is
 * ASCII outside comments). Runes and floats are outside the frozen subset
 * and rejected where they appear. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "seed0.h"

static const char *OP2[] = {
    "=>", "->", "..", "==", "!=", "<=", ">=", "&&", "||", "<<", ">>",
};
static const char *OP1[] = {
    "+", "-", "*", "/", "%", "=", "<", ">", "!", "~", "&", "|", "^", "?",
    "(", ")", "{", "}", "[", "]", ",", ":", ";", ".",
};

static const char *KW_LIST[KW_KW_COUNT] = {
    "fn", "let", "const", "if", "else", "while", "for", "in",
    "return", "break", "continue", "struct", "enum", "import", "pub",
    "unsafe", "ref", "true", "false", "spawn", "parallel", "match",
};
const char *const KW_NAMES[KW_KW_COUNT] = {
    "fn", "let", "const", "if", "else", "while", "for", "in",
    "return", "break", "continue", "struct", "enum", "import", "pub",
    "unsafe", "ref", "true", "false", "spawn", "parallel", "match",
};

static const char *punct_intern(const char *op) {
    /* operators are a closed set: static strings are fine */
    return op;
}

static inline bool is_ident_start(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
}
static inline bool is_ident_char(unsigned char c) {
    return is_ident_start(c) || (c >= '0' && c <= '9');
}
static inline bool is_digit(unsigned char c) { return c >= '0' && c <= '9'; }
static inline bool is_hexval(unsigned char c, int *out) {
    if (is_digit(c)) { *out = c - '0'; return true; }
    if (c >= 'a' && c <= 'f') { *out = c - 'a' + 10; return true; }
    if (c >= 'A' && c <= 'F') { *out = c - 'A' + 10; return true; }
    return false;
}

typedef struct {
    const unsigned char *s;
    int n, i;
    int line, col;
    const char *path;
    Token *tok;
    int ntok, captok;
} Lex;

static void tok_push(Lex *L, Token t) {
    if (L->ntok == L->captok) {
        L->captok = L->captok ? L->captok * 2 : 256;
        L->tok = xrealloc(L->tok, (size_t)L->captok * sizeof(Token));
    }
    L->tok[L->ntok++] = t;
}

static unsigned char peek(Lex *L, int off) {
    int j = L->i + off;
    return j < L->n ? L->s[j] : 0;
}

static unsigned char advance(Lex *L) {
    unsigned char c = L->s[L->i++];
    if (c == '\n') { L->line++; L->col = 1; } else { L->col++; }
    return c;
}

static void lerr(Lex *L, const char *fmt, ...) {
    char buf[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    die_syntax(L->path, L->line, L->col, buf);
}

/* small char-buffer used for string contents */
typedef struct { unsigned char *d; int n, cap; } StrBuf;
static void sb_push(StrBuf *b, unsigned char c) {
    if (b->n == b->cap) {
        b->cap = b->cap ? b->cap * 2 : 32;
        b->d = xrealloc(b->d, (size_t)b->cap);
    }
    b->d[b->n++] = c;
}

static int esc_value(unsigned char e, unsigned char *out) {
    switch (e) {
    case 'n': *out = '\n'; return 1;
    case 't': *out = '\t'; return 1;
    case 'r': *out = '\r'; return 1;
    case '0': *out = '\0'; return 1;
    case '\\': *out = '\\'; return 1;
    case '"': *out = '"'; return 1;
    case '\'': *out = '\''; return 1;
    default: return 0;
    }
}

static void lex_string(Lex *L) {
    int line = L->line, col = L->col;
    advance(L); /* opening quote */
    StrBuf b = {0};
    for (;;) {
        if (L->i >= L->n) {
            free(b.d);
            L->line = line; L->col = col;
            lerr(L, "unterminated string");
        }
        unsigned char c = peek(L, 0);
        if (c == '"') { advance(L); break; }
        if (c == '\\') {
            advance(L);
            unsigned char e = peek(L, 0);
            unsigned char v = 0;
            if (!esc_value(e, &v)) {
                int el = L->line, ec = L->col;
                free(b.d);
                L->line = el; L->col = ec;
                lerr(L, "invalid escape \\%c", e ? e : '?');
            }
            advance(L);
            sb_push(&b, v);
            continue;
        }
        if (c == '\n') {
            advance(L);
            free(b.d);
            lerr(L, "newline inside string; use \\n");
        }
        sb_push(&b, advance(L));
    }
    Token t = {0};
    t.kind = T_STR;
    t.sdata = b.d; t.slen = b.n;
    t.line = line; t.col = col;
    tok_push(L, t);
}

static void lex_number(Lex *L) {
    int line = L->line, col = L->col;
    uint64_t val = 0;
    if (peek(L, 0) == '0' && (peek(L, 1) == 'x' || peek(L, 1) == 'X')) {
        advance(L); advance(L);
        int digits_start = L->i;
        while (is_ident_char(peek(L, 0)) || peek(L, 0) == '_') advance(L);
        if (L->i == digits_start) {
            L->line = line; L->col = col;
            lerr(L, "empty hexadecimal literal");
        }
        for (int k = digits_start; k < L->i; k++) {
            int d = 0;
            if (L->s[k] == '_') continue;
            if (!is_hexval(L->s[k], &d)) {
                L->line = line; L->col = col;
                lerr(L, "invalid hexadecimal literal");
            }
            val = (val << 4) | (uint64_t)d;
        }
        Token t = {0};
        t.kind = T_INT; t.ival = (int64_t)val; t.line = line; t.col = col;
        tok_push(L, t);
        return;
    }
    /* decimal run */
    while (is_digit(peek(L, 0)) || peek(L, 0) == '_') {
        if (peek(L, 0) != '_') val = val * 10u + (uint64_t)(peek(L, 0) - '0');
        advance(L);
    }
    if (peek(L, 0) == '.' && peek(L, 1) != '.' && is_digit(peek(L, 1)))
        { L->line = line; L->col = col; lerr(L, "float literals outside bootstrap subset"); }
    if ((peek(L, 0) == 'e' || peek(L, 0) == 'E')) {
        unsigned char nx = peek(L, 1);
        if (is_digit(nx) || ((nx == '+' || nx == '-') && is_digit(peek(L, 2))))
            { L->line = line; L->col = col; lerr(L, "float literals outside bootstrap subset"); }
    }
    unsigned char after = peek(L, 0);
    if (after == '"' || after == '\'') {
        L->line = line; L->col = col;
        lerr(L, "number followed by quote");
    }
    Token t = {0};
    t.kind = T_INT; t.ival = (int64_t)val; t.line = line; t.col = col;
    tok_push(L, t);
}

static void lex_identifier(Lex *L) {
    int line = L->line, col = L->col;
    int start = L->i;
    while (is_ident_char(peek(L, 0))) advance(L);
    int len = L->i - start;
    Token t = {0};
    t.line = line; t.col = col;
    for (int k = 0; k < KW_KW_COUNT; k++) {
        if ((int)strlen(KW_LIST[k]) == len &&
            memcmp(L->s + start, KW_LIST[k], (size_t)len) == 0) {
            t.kind = T_KW; t.kwid = k;
            t.text = intern_text((const char *)L->s + start, len);
            tok_push(L, t);
            return;
        }
    }
    t.kind = T_IDENT;
    t.text = intern_text((const char *)L->s + start, len);
    tok_push(L, t);
}

bool lex_source(const char *src, int len, const char *path,
                Token **out_tokens, int *out_count) {
    Lex L = { .s = (const unsigned char *)src, .n = len, .path = path,
              .line = 1, .col = 1 };
    /* A UTF-8 BOM at the start of the file is not source text. */
    if (L.n >= 3 && L.s[0] == 0xEF && L.s[1] == 0xBB && L.s[2] == 0xBF)
        L.i = 3;
    while (L.i < L.n) {
        unsigned char c = peek(&L, 0);
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') { advance(&L); continue; }
        if (c == '/' && peek(&L, 1) == '/') {
            while (L.i < L.n && peek(&L, 0) != '\n') advance(&L);
            continue;
        }
        if (is_ident_start(c)) { lex_identifier(&L); continue; }
        if (is_digit(c)) { lex_number(&L); continue; }
        if (c == '"') { lex_string(&L); continue; }
        if (c == '\'')
            die_syntax(path, L.line, L.col,
                       "rune literals outside bootstrap subset");
        bool matched = false;
        int line = L.line, col = L.col;
        for (int k = 0; k < (int)(sizeof OP2 / sizeof OP2[0]); k++) {
            if (L.i + 2 <= L.n &&
                L.s[L.i] == (unsigned char)OP2[k][0] &&
                L.s[L.i + 1] == (unsigned char)OP2[k][1]) {
                advance(&L); advance(&L);
                Token t = {0};
                t.kind = T_PUNCT; t.punct = punct_intern(OP2[k]);
                t.line = line; t.col = col;
                tok_push(&L, t);
                matched = true;
                break;
            }
        }
        if (matched) continue;
        for (int k = 0; k < (int)(sizeof OP1 / sizeof OP1[0]); k++) {
            if (L.s[L.i] == (unsigned char)OP1[k][0]) {
                advance(&L);
                Token t = {0};
                t.kind = T_PUNCT; t.punct = punct_intern(OP1[k]);
                t.line = line; t.col = col;
                tok_push(&L, t);
                matched = true;
                break;
            }
        }
        if (matched) continue;
        {
            char msg[48];
            snprintf(msg, sizeof msg, "unexpected character '%c'",
                     c >= 0x20 && c < 0x7F ? c : '?');
            die_syntax(path, line, col, msg);
        }
    }
    Token t = {0};
    t.kind = T_EOF; t.line = L.line; t.col = L.col;
    tok_push(&L, t);
    *out_tokens = L.tok;
    *out_count = L.ntok;
    return true;
}
