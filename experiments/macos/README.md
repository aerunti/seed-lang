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
`08_arrays` run natively, and string locals support `print`/`len`/`byte_at`
with an array bounds panic. The next slices add string concat/`bytes`/`str`,
ownership/runtime, replace direct syscalls with libSystem bindings, and emit
the ad-hoc signature in the writer itself.

The x86-64 sibling (`compiler/target_macos_x86_64.sd`) keeps the existing
x86-64 walker and adds a BSD syscall trampoline, a static desk and a non-PIE
low image; `make macos-x86-64-smoke` runs the same core examples on an Intel
Mac or through Rosetta 2 on Apple Silicon.
