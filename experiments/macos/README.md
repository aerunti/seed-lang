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
application on this system. M1 needs either:

1. a dynamic Mach-O writer with `LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB`
   (`libSystem`), `LC_SYMTAB`/`LC_DYSYMTAB` and dyld bind/lazy-bind metadata; or
2. an arm64 assembly/C emitter that invokes the platform clang to assemble and
   link against libSystem.

The probe remains as a reference for the header/entry/layout and for the
negative result; it is not used by the compiler.
