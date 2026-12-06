#!/usr/bin/env python3
"""Minimal x86-64 decoder: audits Seed's hand-written Windows encodings.

Usage: python sd64b.py img.exe [start_hex [end_hex]]   (offsets inside .text)
Only the instruction forms Seed emits are handled; anything else prints db.
"""
import sys, struct

R64 = ["rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi",
       "r8","r9","r10","r11","r12","r13","r14","r15"]
R32 = ["eax","ecx","edx","ebx","esp","ebp","esi","edi",
       "r8d","r9d","r10d","r11d","r12d","r13d","r14d","r15d"]
R8  = ["al","cl","dl","bl","spl","bpl","sil","dil",
       "compiler_b","r9b","r10b","r11b","r12b","r13b","r14b","r15b"]
GRP = ["add","or","adc","sbb","and","sub","xor","cmp"]
CC  = ["o","no","b","ae","e","ne","be","a","s","ns","p","np","l","ge","le","g"]


def s32(v):
    return v - (1 << 32) if v & 0x80000000 else v


class Rd:
    def __init__(self, buf, at):
        self.b, self.at, self.start = buf, at, at

    def u8(self):
        v = self.b[self.at]
        self.at += 1
        return v

    def i32(self):
        v = struct.unpack_from("<I", self.b, self.at)[0]
        self.at += 4
        return s32(v)

    def ib(self):
        v = self.u8()
        return v - 256 if v & 0x80 else v

    def hex(self):
        return " ".join("%02x" % x for x in self.b[self.start:self.at])


def modrm(r, rex):
    """Decode one ModRM byte -> (operand_text, reg_field, rm_is_register)."""
    m = r.u8()
    mod, reg, rm = (m >> 6) & 3, (m >> 3) & 7, m & 7
    rex_r, rex_x, rex_b = (rex >> 2) & 1, (rex >> 1) & 1, rex & 1
    reg |= rex_r << 3
    if mod == 3:
        return R64[rm | (rex_b << 3)], reg, True
    if rm == 4:
        sib = r.u8()
        scale, index, base = 1 << (sib >> 6), (sib >> 3) & 7, sib & 7
        parts = []
        if base == 5 and mod == 0:
            parts.append(str(r.i32()))
        else:
            parts.append(R64[base | (rex_b << 3)])
        if index != 4:
            parts.append("%s*%d" % (R64[index | (rex_x << 3)], scale))
        if mod == 1:
            parts.append(str(r.ib()))
        elif mod == 2:
            parts.append(str(r.i32()))
        return "[" + "+".join(p if p[0] in "0123456789-" else p for p in parts) + "]", reg, False
    if rm == 5 and mod == 0:
        return "rip%+d" % r.i32(), reg, False
    base = R64[rm | (rex_b << 3)]
    if mod == 0:
        return "[%s]" % base, reg, False
    if mod == 1:
        return "[%s%+d]" % (base, r.ib()), reg, False
    return "[%s%+d]" % (base, r.i32()), reg, False


def decode(buf, at, end):
    out = []
    r = Rd(buf, at)

    def emit(txt):
        out.append((r.start, r.hex(), txt))

    while r.at < end:
        r.start = r.at
        rex = 0
        c = r.u8()
        if 0x40 <= c <= 0x4f:
            rex = c & 0xf
            c = r.u8()
        w = bool(rex & 8)
        if c == 0x0f:
            c2 = r.u8()
            if c2 == 0x05:
                emit("syscall")
            elif 0x80 <= c2 <= 0x8f:
                emit("j%s rel32=%d" % (CC[c2 & 0xf], r.i32()))
            elif 0x90 <= c2 <= 0x9f:
                m, _, _ = modrm(r, rex)
                emit("set%s %s" % (CC[c2 & 0xf], m))
            elif 0x40 <= c2 <= 0x4f:
                m, reg, isreg = modrm(r, rex)
                emit("cmov%s %s, %s" % (CC[c2 & 0xf], R64[reg] if w else R32[reg],
                                         m if not isreg else R64[reg]))
            elif c2 in (0xb6, 0xb7):
                m, reg, isreg = modrm(r, rex)
                emit("movzx %s, %s%s" % (R64[reg] if w else R32[reg],
                                         "" if isreg else ("byte " if c2 == 0xb6 else "word "), m))
            elif c2 == 0x1f:
                m, _, _ = modrm(r, rex)
                emit("nop (%s)" % m)
            else:
                emit("?? 0f %02x" % c2)
            continue
        if c == 0xff:
            m, reg, _ = modrm(r, rex)
            emit("%s %s" % ({0: "inc", 1: "dec", 2: "call", 4: "jmp", 6: "push"}.get(reg, "?%d" % reg), m))
            continue
        if 0x50 <= c <= 0x57:
            emit("push %s" % R64[(c & 7) | ((rex & 1) << 3)])
            continue
        if 0x58 <= c <= 0x5f:
            emit("pop %s" % R64[(c & 7) | ((rex & 1) << 3)])
            continue
        if 0x70 <= c <= 0x7f:
            emit("j%s rel8=%d" % (CC[c & 0xf], r.ib()))
            continue
        if c in (0xe8, 0xe9):
            emit("%s rel32=%d" % ("call" if c == 0xe8 else "jmp", r.i32()))
            continue
        if c == 0xeb:
            emit("jmp rel8=%d" % r.ib())
            continue
        if c == 0xc3:
            emit("ret")
            continue
        if c == 0x90:
            emit("nop")
            continue
        if c == 0xfc:
            emit("cld")
            continue
        if c == 0xf3:
            emit("rep %02x" % r.u8())
            continue
        if 0xb8 <= c <= 0xbf:
            emit("mov %s, %d" % ((R64 if w else R32)[(c & 7) | ((rex & 1) << 3)], r.i32()))
            continue
        if c in (0x89, 0x8b, 0x8d, 0x88, 0x8a):
            m, reg, isreg = modrm(r, rex)
            rv = (R64 if w else R32)[reg]
            if c == 0x89:
                emit("mov %s, %s" % (m, rv))
            elif c == 0x8b:
                emit("mov %s, %s" % (rv, m))
            elif c == 0x8d:
                emit("lea %s, %s" % (rv, m))
            elif c == 0x88:
                emit("mov %s, %s" % (m, R8[reg]))
            else:
                emit("mov %s, %s" % (R8[reg], m))
            continue
        if c in (0x85, 0x84):
            m, reg, _ = modrm(r, rex)
            emit("test %s, %s" % (m, (R8 if c == 0x84 else R64 if w else R32)[reg]))
            continue
        if c == 0xc7:
            m, reg, _ = modrm(r, rex)
            emit("mov %s%s, %d" % ("qword " if w else "dword ", m, r.i32()))
            continue
        if c in (0x81, 0x83):
            m, reg, _ = modrm(r, rex)
            emit("%s %s, %d" % (GRP[reg], m, r.i32() if c == 0x81 else r.ib()))
            continue
        if c in (0xc1, 0xd1):
            m, reg, _ = modrm(r, rex)
            sh = {0: "shl", 1: "shr", 2: "sar", 4: "shl", 5: "shr", 7: "sar"}[reg]
            emit("%s %s, %d" % (sh, m, 1 if c == 0xd1 else r.u8()))
            continue
        if c <= 0x3f and (c & 7) in (0, 1, 2, 3):
            op, digit = c >> 3, c & 7
            m, reg, _ = modrm(r, rex)
            sv = (R8 if c < 0x10 else R64 if w else R32)[reg]
            emit("%s %s, %s" % (GRP[op], m if digit in (0, 2) else sv,
                                sv if digit in (0, 2) else m))
            continue
        if c <= 0x3f and (c & 7) in (4, 5):
            op = c >> 3
            emit("%s %s, %d" % (GRP[op], "al" if (c & 7) == 4 else (R64 if w else R32)[0],
                                r.ib() if (c & 7) == 4 else r.i32()))
            continue
        if c == 0x63:
            m, reg, _ = modrm(r, rex)
            emit("movsxd %s, %s" % ((R64 if w else R32)[reg], m))
            continue
        emit("db %02x (rex %02x)" % (c, rex))
    return out


def main():
    path = sys.argv[1]
    lo = int(sys.argv[2], 16) if len(sys.argv) > 2 else 0
    hi = int(sys.argv[3], 16) if len(sys.argv) > 3 else None
    b = open(path, "rb").read()
    e = struct.unpack_from("<I", b, 60)[0]
    nsect = struct.unpack_from("<H", b, e + 6)[0]
    nopt = struct.unpack_from("<H", b, e + 20)[0]
    sect = e + 24 + nopt
    for i in range(nsect):
        h = sect + i * 40
        if b[h:h + 6].rstrip(b"\0").decode() != ".text":
            continue
        vsize = struct.unpack_from("<I", b, h + 8)[0]
        va = struct.unpack_from("<I", b, h + 12)[0]
        raw = struct.unpack_from("<I", b, h + 16)[0]
        foff = struct.unpack_from("<I", b, h + 20)[0]
        base = 0x140000000 + va
        end = foff + (hi if hi else min(vsize, raw))
        for st, hx, txt in decode(b, foff + lo, end):
            print("%x: %-26s %s" % (base + (st - foff), hx, txt))


main()
