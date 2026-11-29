/* boot2.S — N6 stage 2: the sector(s) the MBR loads to 0x8000 and jumps to.
 *
 * Already in long mode with COM1 configured by the MBR, so this just proves the
 * handoff: it writes "STAGE2" to the serial port and halts. The gate truncates the
 * image to the first sector to prove that this code really came from the disk.
 *
 * Assemble:  cc -c -o boot2.o boot2.S && ld -Ttext=0x8000 -e _start2 -o boot2.elf boot2.o
 *            objcopy -O binary -j .text boot2.elf boot2.bin
 */
        .code64
        .global _start2
_start2:
        leaq    msg(%rip), %rsi
1:      movb    (%rsi), %al
        testb   %al, %al
        jz      2f
        movl    $0x3fd, %edx
3:      inb     %dx, %al
        testb   $0x20, %al
        jz      3b
        movl    $0x3f8, %edx
        movb    (%rsi), %al
        outb    %al, %dx
        incq    %rsi
        jmp     1b
2:      hlt
        jmp     2b
        .align 8
msg:    .asciz  "STAGE2\n"
