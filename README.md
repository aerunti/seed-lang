# seed-lang

`seed-lang` is the repository of the **Seed** language: compiler, bootstrap,
runtime, specification and the target `std` modules. The project prioritizes a
small language surface, predictable costs, and automatic cleanup of resources.
It is an alpha; the implementation and its tested subset are still evolving.

Website: <https://seed-lang.com> · Releases:
<https://github.com/aerunti/seed-lang/releases> · Libraries:
<https://github.com/aerunti/seed-libs>

The language and the target ABI are counted separately. The language surface is
[`spec/surface.txt`](spec/surface.txt) (23 keywords, 12 type names, 27 safe
builtins); the names the compiler implements for one target or instruction set
are [`spec/target-abi.txt`](spec/target-abi.txt) and do not enter the concept
budget. See [`std/README.md`](std/README.md) for the boundary.

## Build and run

The compiler is written in Seed and emits static x86-64 Linux ELF programs by
default; the `windows` mode emits PE/COFF and the `macos-arm64`/`macos-x86-64`
targets emit dynamic Mach-O programs backed by libSystem. Programs that declare
`extern fn` imports use the system loader and the named shared libraries.
Linux x86-64 is the reference target; Windows x86-64 and macOS arm64/x86-64 are
supported subsets with the gaps documented in
[docs/PLATFORMS.md](docs/PLATFORMS.md) (Windows lacks full `seed-libs` parity,
macOS arm64 tasks are cooperative, and ELF-only gates have no Mach-O
equivalent yet).
The bootstrap compiler is C11. Linux and macOS use C, Bash, awk and jq; Windows
uses PowerShell 7 and native tools only (no Git Bash). Platform requirements
and commands are in [REQUIREMENTS.md](REQUIREMENTS.md) and
[BUILDING.md](BUILDING.md).

```sh
bootstrap/seed0 tools/seed/seedbuild.sd -- build compiler/seedc.sd --out /tmp/seedc
chmod +x /tmp/seedc
/tmp/seedc hello.sd /tmp/hello
chmod +x /tmp/hello
/tmp/hello
```

```sd
fn main() {
  print("hello, world");
}
```

On Windows, the same path is PowerShell 7, not Bash:

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd `
  --out .\.build\seedc.exe
.\.build\seedc.exe .\examples\01_hello.sd .\hello.exe windows
.\hello.exe
```

See [docs/WINDOWS.md](docs/WINDOWS.md) for the release install (no C compiler
needed), the from-source build, projects, libraries and troubleshooting.

A source with no `main` and at least one `pub fn` builds a shared library by
default: an ELF `.so` on Linux x86-64, an `MH_DYLIB` on macOS arm64 and a PE
DLL on Windows x86-64 (`shared`, `shared-macos-arm64` and `shared-windows`
force each shape). `[package] kind = "lib"` projects publish
`build/lib<name>.so.<version>` with major/unversioned symlinks. This is the
first shared-library slice; see the
[shared-library plan](docs/SHARED_LIBS_PLAN.md). Windows project/store
packaging and a wider exported ABI are still ahead.

For Windows end users, `.build\seed_pack.exe --project DIR --installer`
produces a portable ZIP and a standard installer with a directory page, an
all-users/current-user choice and an uninstall entry in Programs and Features;
see [docs/TOOLS.md](docs/TOOLS.md).

For installation, use `make install PREFIX=PREFIX` on Linux/macOS. On Windows,
run `.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd --out .\.build\seedc.exe`
and then `.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- PREFIX`. For a guided
introduction, see [docs/START_HERE.md](docs/START_HERE.md). The installed
project commands (`seed new`, `check`, `build`, `run`, `test`, `pkg`) are
documented in [docs/TOOLS.md](docs/TOOLS.md).

## Project references

- [Language reference](docs/LANGUAGE.md): syntax, types, ownership and builtins.
- [Development guide](docs/DEVELOPMENT.md): compiler layout, builds and gates.
- [Roadmap](ROADMAP.md): current priorities and open work.
- [Decisions](docs/DECISIONS.md): current design constraints and rationale.
- [Platform and release strategy](docs/PLATFORMS.md): target matrix, CI roles,
  signing, games/apps stack and the `seed-libs` boundary.
- [macOS arm64 port](PORT_MACOS_ARM64.md): historical port log and
  milestones (current matrix in [PLATFORMS.md](docs/PLATFORMS.md)).
- [Benchmarks](docs/BENCHMARKS.md): methods and latest accepted records.
- [Contributing](CONTRIBUTING.md): scope, design rules, gates and pull requests.
- [Code of conduct](CODE_OF_CONDUCT.md) and [security policy](SECURITY.md).
- [Shared libraries plan](docs/SHARED_LIBS_PLAN.md): proposal for shared Seed
  libraries, versioned stores and the static exception.

The formal grammar and counted surface are in `spec/grammar.ebnf`,
`spec/budget.json` and `spec/surface.txt`. `make docs` checks their agreement
with the language reference.

## Design constraints

- Safe code has automatic scope cleanup; it has no manual `free` or garbage
  collector.
- `ref` borrows only for a call. Raw memory, MMIO and FFI require `unsafe`.
- The core has no traits or inheritance. Generics are monomorphized and
  closures capture by value without escaping (`docs/LANGUAGE.md` §4.1).
- New language features need a real consumer, a small concept cost and
  evidence that the implementation can support them.

The compiler's current support is narrower than the language contract in some
areas. The tests and gates in the development guide describe what is verified
today; alpha does not imply production readiness or portability beyond the
documented target.
