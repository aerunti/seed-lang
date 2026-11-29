/* boot.S — N6 step 3, the source of truth for the long-mode boot image.
 *
 * Real mode -> protected mode -> long mode, with page tables built at runtime
 * (they do not fit in a 512-byte sector), then "LONG\n" on the serial port
 * (0x3f8). The compiler emits these exact bytes as a blob; `make boot` re-assembles
 * this file and fails if the blob and the assembler disagree, so the blob cannot
 * drift away from its source.
 *
 * Assemble:  cc -c -o boot.o boot.S && objcopy -O binary boot.o boot.bin
 */
        .code16
        .global _start
_start:
        cli
        xorw    %ax, %ax
        movw    %ax, %ds
        movw    %ax, %es
        movw    %ax, %ss
        movw    $0x7c00, %sp

/* Zero the three page-table pages at 0x1000..0x3fff (12 KiB). */
        movw    $0x1000, %di
        movw    $0x1800, %cx           /* 6144 words = 12 KiB */
        xorw    %ax, %ax
        rep stosw

/* PML4[0] -> PDPT at 0x2000 */
        movl    $0x2003, 0x1000        /* present | writable */
/* PDPT[0] -> PD at 0x3000 */
        movl    $0x3003, 0x2000
/* PD[0..7] -> eight 2 MiB identity pages, 0..16 MiB: the image loads at 0x8000
   and generated code takes its stack at 15 MiB, so both must be mapped. */
        movl    $0x00000083, 0x3000
        movl    $0x00200083, 0x3008
        movl    $0x00400083, 0x3010
        movl    $0x00600083, 0x3018
        movl    $0x00800083, 0x3020
        movl    $0x00a00083, 0x3028
        movl    $0x00c00083, 0x3030
        movl    $0x00e00083, 0x3038

/* Load the stage-2 sectors to 0x8000 with int 13h AH=02 (CHS): cylinder 0,
   head 0, starting at sector 2 (sector 1 is this MBR). */
        movw    $0x8000, %bx           /* es:bx = destination (es = 0) */
        movb    patch_table, %al       /* count (patched for generated images) */
        movb    $0x02, %ah             /* read sectors */
        movb    $0x00, %ch             /* cylinder 0 */
        movb    $0x02, %cl             /* first sector (1-based) */
        movb    $0x00, %dh             /* head 0 */
        int     $0x13
        jc      disk_error

/* GDT: null, 64-bit code */
        lgdt    gdt_desc
        movl    %cr0, %eax
        orl     $0x1, %eax             /* PE */
        movl    %eax, %cr0
        ljmp    $0x08, $pm32

        .code32
pm32:
        movw    $0x10, %ax
        movw    %ax, %ds
        movw    %ax, %es
        movw    %ax, %ss

/* CR3 = PML4, CR4.PAE, EFER.LME, CR0.PG */
        movl    $0x1000, %eax
        movl    %eax, %cr3
        movl    %cr4, %eax
        orl     $0x20, %eax            /* PAE */
        movl    %eax, %cr4
        movl    $0xc0000080, %ecx      /* EFER */
        rdmsr
        orl     $0x100, %eax           /* LME */
        wrmsr
/* SSE: OSFXSR + OSXMMEXCPT, CR0.MP set and EM clear. Without this every SSE
   instruction in generated f64 code raises #UD. */
        movl    %cr0, %eax
        andl    $0xfffffffb, %eax      /* clear EM */
        orl     $0x2, %eax             /* set MP */
        movl    %eax, %cr0
        movl    %cr4, %eax
        orl     $0x600, %eax           /* OSFXSR | OSXMMEXCPT */
        movl    %eax, %cr4
        movl    %cr0, %eax
        orl     $0x80000001, %eax      /* PG | PE */
        movl    %eax, %cr0
        ljmp    $0x18, $lm64

        .code64
lm64:
        movq    $0x00f00000, %rsp      /* stack at 15 MiB, inside the mapping */
        movw    $0x10, %ax
        movw    %ax, %ds
        movw    %ax, %es
        movw    %ax, %ss

/* COM1 at 0x3f8: 8N1, FIFO on, no interrupts */
        movl    $0x3fb, %edx           /* line control */
        movb    $0x03, %al
        outb    %al, %dx
        movl    $0x3fa, %edx           /* FIFO control */
        movb    $0xc7, %al
        outb    %al, %dx
        movl    $0x3f9, %edx           /* interrupt enable off */
        movb    $0x00, %al
        outb    %al, %dx

        leaq    marker(%rip), %rsi
1:      movb    (%rsi), %al
        testb   %al, %al
        jz      2f
        movl    $0x3fd, %edx           /* line status: wait for THR empty */
3:      inb     %dx, %al
        testb   $0x20, %al
        jz      3b
        movl    $0x3f8, %edx
        movb    (%rsi), %al
        outb    %al, %dx
        incq    %rsi
        jmp     1b
2:      movl    patch_table+4, %eax    /* entry (patched for generated images) */
        jmp     *%rax

        jmp     2b

disk_error:
        movb    $0x45, %al             /* 'E': the stage-2 load failed */
        outb    %al, $0xe9
3:      hlt
        jmp     3b

        .set    STAGE2_SECTORS, 4
        .align  8
patch_magic:
        .quad   0x5345454442415242     /* "BRABDEES": the compiler rewrites what follows */
patch_table:
        .byte   4                      /* +8: sectors to load from the disk */
        .byte   0, 0, 0                /* pad, so the entry sits at +12 */
        .long   0x8000                 /* +12: entry point */

        .set    stage2, 0x8000

        .align 8
gdt:
        .quad   0
        .quad   0x00cf9a000000ffff     /* 0x08: code, 32-bit flat */
        .quad   0x00cf92000000ffff     /* 0x10: data, flat */
        .quad   0x00af9a000000ffff     /* 0x18: code, long mode */
gdt_desc:
        .word   gdt_desc - gdt - 1
        .long   gdt

        .code16
        .align 8
marker:
        .asciz  "LONG\n"

        .org    510
        .word   0xaa55
