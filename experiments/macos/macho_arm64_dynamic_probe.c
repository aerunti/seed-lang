/*
 * macho_arm64_dynamic_probe.c - M1 dynamic Mach-O layout probe.
 *
 * Writes a dynamic arm64 Mach-O with:
 *   __PAGEZERO, __TEXT/__text, __LINKEDIT,
 *   LC_LOAD_DYLINKER /usr/lib/dyld,
 *   LC_LOAD_DYLIB /usr/lib/libSystem.B.dylib,
 *   LC_MAIN and LC_BUILD_VERSION.
 *
 * The code uses XNU arm64 syscalls (write=4, exit=1; x16=number, svc #0x80)
 * and does not bind any libSystem symbol yet. The load commands are what make
 * the file a valid dynamic executable; libSystem is present for the next
 * milestone, where runtime calls replace the raw syscalls.
 *
 * Build: cc -O2 -o /tmp/macho-dynamic experiments/macos/macho_arm64_dynamic_probe.c
 * Use:   /tmp/macho-dynamic /tmp/hello-arm64
 *        codesign --force --sign - /tmp/hello-arm64
 *        /tmp/hello-arm64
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
#define LC_LOAD_DYLINKER 0xeU
#define LC_LOAD_DYLIB 0xcU
#define LC_UUID 0x1bU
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
static uint32_t align8(uint32_t value) {
    return (value + 7U) & ~7U;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s OUTPUT\n", argv[0]);
        return 2;
    }

    const char *msg = "hello, world\n";
    uint32_t msg_len = (uint32_t)strlen(msg);
    const char *dylinker = "/usr/lib/dyld";
    const char *dylib = "/usr/lib/libSystem.B.dylib";

    uint32_t dylinker_cmd = align8(12U + (uint32_t)strlen(dylinker) + 1U);
    uint32_t dylib_cmd = align8(24U + (uint32_t)strlen(dylib) + 1U);
    uint32_t cmds = 72U + 152U + 72U + dylinker_cmd + 24U + dylib_cmd + 24U + 24U;
    /* codesign inserts LC_CODE_SIGNATURE (16 bytes) after the existing load
       commands. Reserve that slot before the first instruction, or the new
       command overwrites the first four instructions. */
    uint32_t code_off = align8(32U + cmds + 16U);
    uint32_t code_size = 8U * 4U + msg_len;
    uint64_t file_size = code_off + code_size;
    uint64_t text_file_size = align_up(file_size, TEXT_VMALIGN);
    uint64_t text_vmsize = text_file_size;

    uint8_t *file = (uint8_t *)calloc(1, (size_t)text_file_size);
    if (!file) return 3;
    uint8_t *p = file;

    /* mach_header_64 */
    put32(p, MH_MAGIC_64); p += 4;
    put32(p, CPU_TYPE_ARM64); p += 4;
    put32(p, 0); p += 4;
    put32(p, MH_EXECUTE); p += 4;
    put32(p, 8); p += 4;
    put32(p, cmds); p += 4;
    put32(p, 0x200015U); p += 4;  /* NOUNDEFS | DYLDLINK | TWOLEVEL | PIE */
    put32(p, 0); p += 4;

    /* __PAGEZERO */
    put32(p, LC_SEGMENT_64); p += 4;
    put32(p, 72); p += 4;
    put_name(p, "__PAGEZERO"); p += 16;
    put64(p, 0); p += 8;
    put64(p, PAGEZERO_SIZE); p += 8;
    put64(p, 0); p += 8;
    put64(p, 0); p += 8;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;

    /* __TEXT + __text */
    put32(p, LC_SEGMENT_64); p += 4;
    put32(p, 152); p += 4;
    put_name(p, "__TEXT"); p += 16;
    put64(p, TEXT_BASE); p += 8;
    put64(p, text_vmsize); p += 8;
    put64(p, 0); p += 8;
    put64(p, text_file_size); p += 8;
    put32(p, 5); p += 4;
    put32(p, 5); p += 4;
    put32(p, 1); p += 4;
    put32(p, 0); p += 4;

    put_name(p, "__text"); p += 16;
    put_name(p, "__TEXT"); p += 16;
    put64(p, TEXT_BASE + code_off); p += 8;
    put64(p, 8U * 4U); p += 8;
    put32(p, code_off); p += 4;
    put32(p, 2); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0x80000400U); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;

    /* __LINKEDIT: codesign grows this segment with the signature */
    put32(p, LC_SEGMENT_64); p += 4;
    put32(p, 72); p += 4;
    put_name(p, "__LINKEDIT"); p += 16;
    put64(p, TEXT_BASE + text_vmsize); p += 8;
    put64(p, 0); p += 8;
    put64(p, text_file_size); p += 8;
    put64(p, 0); p += 8;
    put32(p, 1); p += 4;
    put32(p, 1); p += 4;
    put32(p, 0); p += 4;
    put32(p, 0); p += 4;

    /* LC_LOAD_DYLINKER */
    put32(p, LC_LOAD_DYLINKER); p += 4;
    put32(p, dylinker_cmd); p += 4;
    put32(p, 12); p += 4;
    memcpy(p, dylinker, strlen(dylinker) + 1);
    p += dylinker_cmd - 12;

    /* LC_UUID */
    put32(p, LC_UUID); p += 4;
    put32(p, 24); p += 4;
    put32(p, 0x12345678U); p += 4;
    put32(p, 0x9abcdef0U); p += 4;
    put32(p, 0x13579bdfU); p += 4;
    put32(p, 0x2468ace0U); p += 4;

    /* LC_LOAD_DYLIB */
    put32(p, LC_LOAD_DYLIB); p += 4;
    put32(p, dylib_cmd); p += 4;
    put32(p, 24); p += 4;
    put32(p, 0); p += 4;  /* timestamp */
    put32(p, 0x00010000U); p += 4;
    put32(p, 0x00010000U); p += 4;
    memcpy(p, dylib, strlen(dylib) + 1);
    p += dylib_cmd - 24;

    /* LC_MAIN */
    put32(p, LC_MAIN); p += 4;
    put32(p, 24); p += 4;
    put64(p, code_off); p += 8;
    put64(p, 0); p += 8;

    /* LC_BUILD_VERSION: macOS 13.0, SDK 26.0 */
    put32(p, LC_BUILD_VERSION); p += 4;
    put32(p, 24); p += 4;
    put32(p, PLATFORM_MACOS); p += 4;
    put32(p, 0x000d0000U); p += 4;
    put32(p, 0x001a0000U); p += 4;
    put32(p, 0); p += 4;

    if ((uint32_t)(p - file) != 32U + cmds) {
        fprintf(stderr, "header size mismatch: %ld, want %u\n",
                (long)(p - file), 32U + cmds);
        return 4;
    }
    if ((uint32_t)(p - file) > code_off) {
        fprintf(stderr, "load commands overlap code\n");
        return 5;
    }
    p = file + code_off;

    /* arm64 code */
    put32(p, 0xd2800020U); p += 4;             /* movz x0, #1 (stdout) */
    /* adr x1, msg: target = code_off + 32, pc = code_off + 4, imm = 28 */
    put32(p, 0x10000000U | (((28U >> 2) & 0x7ffffU) << 5) | 1U); p += 4;
    put32(p, 0xd2800002U | (msg_len << 5)); p += 4; /* movz x2, #len */
    put32(p, 0xd2800090U); p += 4;             /* movz x16, #4 (write) */
    put32(p, 0xd4001001U); p += 4;             /* svc #0x80 */
    put32(p, 0xd2800000U); p += 4;             /* movz x0, #0 */
    put32(p, 0xd2800030U); p += 4;             /* movz x16, #1 (exit) */
    put32(p, 0xd4001001U); p += 4;             /* svc #0x80 */
    memcpy(p, msg, msg_len); p += msg_len;

    FILE *out = fopen(argv[1], "wb");
    if (!out) {
        perror(argv[1]);
        return 6;
    }
    if (fwrite(file, 1, text_file_size, out) != text_file_size) {
        perror("write");
        fclose(out);
        return 7;
    }
    fclose(out);
    if (chmod(argv[1], 0755) != 0) {
        perror("chmod");
        return 8;
    }
    printf("wrote %s (%llu bytes, code_off=%u, text_vmsize=%llu)\n",
           argv[1], (unsigned long long)text_file_size, code_off,
           (unsigned long long)text_vmsize);
    return 0;
}

