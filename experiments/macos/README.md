# macOS arm64 experiments

## `macho_arm64_probe.c`

Standalone probe for the M1 Mach-O path. It writes a 421-byte static Mach-O
arm64 image with `__PAGEZERO`, `__TEXT`/`__text`, `__LINKEDIT`, `LC_MAIN` and
`LC_BUILD_VERSION`, using the XNU arm64 syscall ABI (`x16 = 4` write,
`svc #0x80`).

Build and try it on the Mac mini:

```sh
cc -O2 -o /tmp/macho-probe experiments/macos/macho_arm64_probe.c
/tmp/macho-probe /tmp/hello-arm64
file /tmp/hello-arm64
codesign --force --sign - /tmp/hello-arm64
codesign --verify --verbose=4 /tmp/hello-arm64
/tmp/hello-arm64
```

Observed on macOS 26.6.2 arm64:

- `file`: `Mach-O 64-bit executable arm64`
- `codesign --verify`: valid
- execution: `Killed: 9` (exit 137)
- `clang -nostdlib -Wl,-e,_start` on the equivalent assembly:
  `ld: dynamic executables or dylibs must link with libSystem.dylib`

Conclusion: a static, no-libSystem Mach-O is not a valid macOS arm64
application on this system.

## `macho_arm64_dynamic_probe.c`

The follow-up writes a dynamic Mach-O with `__PAGEZERO`, `__TEXT`/`__text`,
`__LINKEDIT`, `LC_LOAD_DYLINKER` (`/usr/lib/dyld`), `LC_UUID`,
`LC_LOAD_DYLIB` (`/usr/lib/libSystem.B.dylib`), `LC_MAIN` and
`LC_BUILD_VERSION`. It still uses the XNU `write`/`exit` syscalls, but the
dynamic load commands and `MH_PIE` make it a valid macOS executable.

The important layout detail: `codesign` appends `LC_CODE_SIGNATURE` after the
existing load commands, so the writer must reserve 16 bytes before the first
instruction. Without that slot, the signature command overwrites the first
four arm64 instructions.

Observed on macOS 26.6.2 arm64:

```text
file: Mach-O 64-bit executable arm64
codesign: valid on disk
run: hello, world
exit: 0
```

The compiler port uses this layout in `compiler/target_macos_arm64.sd`; the
probe is the standalone reference. The same writer now covers the M2
integer/control/calls/struct/array slice: `02_fib`, `03_structs` and
`08_arrays` run natively; string locals support `print`/`len`/`byte_at`, and
`09_strings` covers runtime concat, `bytes` and UTF-8-validating `str` with an
array bounds panic. M3 adds a writable `__DATA` arena, `write_file`/`read_file`,
`buffer`/`mem_live` with block cleanup, generic enum `match`,
`try_open`/`write`/`try_close`, `List[int]`, `Buf`, `Map[string,int]`,
automatic container/string/`file` payload drop and the `seed-libs/fs` read,
write, ownership, enum-drop, list-drop, bufmap-drop, string, growth and task
consumers. The heap grows with XNU `mmap` and tracks `mem_peak`. Tasks use
libSystem `pthread_create`/`pthread_join` with `int` or `bytes` results, a
shared process address space and explicit or implicit join. int/string/List/Buf/Map globals and
`atomic_load`/`atomic_store`/`atomic_add` let tasks share a counter safely. The
writer emits its own ad-hoc `LC_CODE_SIGNATURE` SuperBlob, so binaries run
without external `codesign`. The next slices add mmap-region reuse, string
reclamation, a language-level channel, `List` beyond `int`, container/API
parity, TLS/UDP/IPv6-DNS/non-loopback networking, and replace direct syscalls with
libSystem bindings.
