/* seed0 — stage-0 CLI. Usage: seed0 PROG.sd [-- program-args...] */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(_WIN32)
#include <fcntl.h>
#include <io.h>
#endif

#include "seed0.h"

int main(int argc, char **argv) {
#if defined(_WIN32)
    /* Keep diagnostics byte-identical to the Linux reference: the CRT would
     * otherwise turn "\n" into "\r\n" on a redirected stderr. */
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stderr), _O_BINARY);
#endif
    if (argc < 2) {
        fprintf(stderr, "usage: seed0 PROG.sd [-- args...]\n");
        return 2;
    }
    const char *path = argv[1];
    int nargs = 0;
    char **nargsv = NULL;
    for (int k = 2; k < argc; k++) {
        if (strcmp(argv[k], "--") == 0) {
            nargs = argc - k - 1;
            nargsv = argv + k + 1;
            break;
        }
    }

    int len = 0;
    char *src = load_file(path, &len);

    Program p;
    if (!parse_program(src, len, path, &p)) return 1;

    return seed0_run(&p, path, nargs, nargsv);
}
