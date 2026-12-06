/*
 * macho_arm64_probe.c - M1 probe for the macOS arm64 port.
 *
 * Writes a minimal *static* Mach-O arm64 executable that prints
 * "hello, world" with the XNU arm64 syscall ABI (x16 = syscall, svc #0x80).
 *
 * Result on macOS 26.6 arm64 (2026-11-29): the file is recognized as
 * Mach-O 64-bit arm64 and `codesign --force --sign -` verifies it, but the
 * kernel kills it with SIGKILL (exit 137). `clang -nostdlib` independently
 * reports: "dynamic executables or dylibs must link with libSystem.dylib".
 * macOS therefore requires a dynamic Mach-O with dyld/libSystem, or a
 * clang-based assembly/link path. This file is a header/ABI probe, not a
 * working language target.
 *
 * Build: cc -O2 -o macho_arm64_hello tools/macho_arm64_hello.c
 * Use:   ./macho_arm64_hello hello-arm64
 *        codesign --force --sign - hello-arm64
 *        ./hello-arm64
 */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#define MH_MAGIC_64 0xfeedfacfU
#define CPU_TYPE_ARM64 0x0100000cU
#define MH_EXECUTE 2U
#define LC_SEGMENT_64 0x19U
#define LC_MAIN 0x80000028U
#define LC_BUILD_VERSION 0x32U
#define PLATFORM_MACOS 1U
#define PAGEZERO_SIZE 0x100000000ULL
#define TEXT_BASE 0x100000000ULL
#define TEXT_VMALIGN 0x4000ULL

static void put32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); p[2] = (uint8_t)(v >> 16); p[3] = (uint8_t)(v >> 24);
}
static void put64(uint8_t *p, uint64_t v) {
    put32(p, (uint32_t)v); put32(p + 4, (uint32_t)(v >> 32));
}
static void put_name(uint8_t *p, const char *name) {
    memset(p, 0, 16);
    strncpy((char *)p, name, 16);
}

static uint64_t align_up(uint64_t value, uint64_t align) {
    return (value + align - 1) & ~(align - 1);
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s OUTPUT\n", argv[0]);
        return 2;
    }

    /* code layout: movz x0,#1; adr x1,msg; movz x2,#len; movz x16,#4;
       svc; movz x0,#0; movz x16,#1; svc; msg */
    const char *msg = "hello, world\n";
    uint32_t msg_len = (uint32_t)strlen(msg);
    uint32_t code_size = 32 + msg_len;
    /* __PAGEZERO, __TEXT + __text, __LINKEDIT, LC_MAIN, LC_BUILD_VERSION */
    uint32_t code_off = 376; /* 32 header + 344 cmds; 4-byte aligned */
    uint64_t file_size = code_off + code_size;
    uint64_t text_vmsize = align_up(file_size, TEXT_VMALIGN);

    uint8_t file[4096];
    memset(file, 0, sizeof(file));
    uint8_t *p = file;

    /* mach_header_64 */
    put32(p, MH_MAGIC_64); p += 4;
    put32(p, CPU_TYPE_ARM64); p += 4;
    put32(p, 0); p += 4;              /* cpusubtype */
    put32(p, MH_EXECUTE); p += 4;
    put32(p, 5); p += 4;              /* ncmds */
    put32(p, 72 + 152 + 72 + 24 + 24); p += 4;
    put32(p, 0); p += 4;              /* flags */
    put32(p, 0); p += 4;              /* reserved */

    /* __PAGEZERO */
    put32(p, LC_SEGMENT_64); p += 4;
    put32(p, 72); p += 4;
    put_name(p, "__PAGEZERO"); p += 16;
    put64(p, 0); p += 8;              /* vmaddr */
    put64(p, PAGEZERO_SIZE); p += 8;
    put64(p, 0); p += 8;              /* fileoff */
    put64(p, 0); p += 8;              /* filesize */
    put32(p, 0); p += 4;              /* maxprot */
    put32(p, 0); p += 4;              /* initprot */
    put32(p, 0); p += 4;              /* nsects */
    put32(p, 0); p += 4;              /* flags */

    /* __TEXT + __text section */
    put32(p, LC_SEGMENT_64); p += 4;
    put32(p, 152); p += 4;
    put_name(p, "__TEXT"); p += 16;
    put64(p, TEXT_BASE); p += 8;
    put64(p, text_vmsize); p += 8;
    put64(p, 0); p += 8;              /* fileoff: the header is part of __TEXT */
    put64(p, file_size); p += 8;
    put32(p, 5); p += 4;              /* VM_PROT_READ|EXECUTE */
    put32(p, 5); p += 4;
    put32(p, 1); p += 4;              /* one section */
    put32(p, 0); p += 4;              /* flags */

    put_name(p, "__text"); p += 16;
    put_name(p, "__TEXT"); p += 16;
    put64(p, TEXT_BASE + code_off); p += 8;
    put64(p, code_size); p += 8;
    put32(p, code_off); p += 4;
    put32(p, 2); p += 4;              /* 4-byte instruction alignment */
    put32(p, 0); p += 4;              /* reloff */
    put32(p, 0); p += 4;              /* nreloc */
    put32(p, 0x80000400U); p += 4;    /* pure instructions | some instructions */
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;

    /* __LINKEDIT: codesign grows this segment with the signature */
    put32(p, LC_SEGMENT_64); p += 4;
    put32(p, 72); p += 4;
    put_name(p, "__LINKEDIT"); p += 16;
    put64(p, TEXT_BASE + text_vmsize); p += 8;
    put64(p, 0); p += 8;
    put64(p, file_size); p += 8;
    put64(p, 0); p += 8;
    put32(p, 1); p += 4;              /* VM_PROT_READ */
    put32(p, 1); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;

    /* LC_MAIN */
    put32(p, LC_MAIN); p += 4;
    put32(p, 24); p += 4;
    put64(p, code_off); p += 8;
    put64(p, 0); p += 8;              /* stack size: default */

    /* LC_BUILD_VERSION: macOS 11.0 */
    put32(p, LC_BUILD_VERSION); p += 4;
    put32(p, 24); p += 4;
    put32(p, PLATFORM_MACOS); p += 4;
    put32(p, 0x000b0000U); p += 4;
    put32(p, 0); p += 4;              /* sdk */
    put32(p, 0); p += 4;              /* ntools */

    if ((uint32_t)(p - file) != code_off) {
        fprintf(stderr, "header size mismatch: %ld, want %u\n", (long)(p - file), code_off);
        return 3;
    }

    /* arm64 code */
    put32(p, 0xd2800020U); p += 4;    /* movz x0, #1 (stdout) */
    /* adr x1, msg: target = code_off+32, pc = code_off+4, imm = 28 */
    put32(p, 0x10000000U | (((28U >> 2) & 0x7ffffU) << 5) | 1U); p += 4;
    put32(p, 0xd2800002U | (msg_len << 5)); p += 4; /* movz x2, #len */
    put32(p, 0xd2800090U); p += 4;    /* movz x16, #4 (write) */
    put32(p, 0xd4001001U); p += 4;    /* svc #0x80 */
    put32(p, 0xd2800000U); p += 4;    /* movz x0, #0 */
    put32(p, 0xd2800030U); p += 4;    /* movz x16, #1 (exit) */
    put32(p, 0xd4001001U); p += 4;    /* svc #0x80 */
    memcpy(p, msg, msg_len); p += msg_len;

    FILE *out = fopen(argv[1], "wb");
    if (!out) {
        perror(argv[1]);
        return 4;
    }
    if (fwrite(file, 1, file_size, out) != file_size) {
        perror("write");
        fclose(out);
        return 5;
    }
    fclose(out);
    if (chmod(argv[1], 0755) != 0) {
        perror("chmod");
        return 6;
    }
    printf("wrote %s (%llu bytes, code_off=%u, vmsize=%llu)\n",
           argv[1], (unsigned long long)file_size, code_off, (unsigned long long)text_vmsize);
    return 0;
}
