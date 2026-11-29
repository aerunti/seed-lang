/* Force EINTR and a short stdout write in a child using direct syscalls. */
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <sys/ptrace.h>
#include <sys/types.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <unistd.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    pid_t child = fork();
    if (child < 0) return 2;
    if (child == 0) {
        if (ptrace(PTRACE_TRACEME, 0, 0, 0) < 0) _exit(2);
        raise(SIGSTOP);
        execl(argv[1], argv[1], (char *)0);
        _exit(2);
    }
    int status, entering = 1, inject = 0, interrupted = 0, shortened = 0;
    unsigned long long original_length = 0;
    if (waitpid(child, &status, 0) != child || !WIFSTOPPED(status)) return 2;
    if (ptrace(PTRACE_SETOPTIONS, child, 0, PTRACE_O_TRACESYSGOOD) < 0) return 2;
    for (;;) {
        if (ptrace(PTRACE_SYSCALL, child, 0, 0) < 0 || waitpid(child, &status, 0) != child) return 2;
        if (WIFEXITED(status)) return WEXITSTATUS(status) == 0 && interrupted && shortened ? 0 : 1;
        if (!WIFSTOPPED(status)) return 2;
        if (WSTOPSIG(status) == SIGTRAP) continue; /* exec trap */
        if (WSTOPSIG(status) != (SIGTRAP | 0x80)) return 2;
        struct user_regs_struct regs;
        if (ptrace(PTRACE_GETREGS, child, 0, &regs) < 0) return 2;
        if (entering && regs.orig_rax == 1 && regs.rdi == 1 && regs.rdx > 2) {
            if (!interrupted) {
                regs.orig_rax = -1;
                inject = 1;
                interrupted = 1;
            } else if (!shortened) {
                original_length = regs.rdx;
                regs.rdx = 2;
                shortened = 1;
            }
            if (ptrace(PTRACE_SETREGS, child, 0, &regs) < 0) return 2;
        } else if (!entering && inject) {
            regs.rax = -EINTR;
            inject = 0;
            if (ptrace(PTRACE_SETREGS, child, 0, &regs) < 0) return 2;
        } else if (!entering && original_length) {
            regs.rdx = original_length;
            original_length = 0;
            if (ptrace(PTRACE_SETREGS, child, 0, &regs) < 0) return 2;
        }
        entering = !entering;
    }
}
