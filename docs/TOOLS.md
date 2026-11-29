# Seed tools

This guide describes the installed `seed` command for creating, checking,
building, running and testing small projects. The project workflow is an alpha
and currently targets x86-64 Linux executables. Builds are static by default;
programs with `extern fn` imports use the system dynamic loader and their
declared shared libraries.

## Install

From a checkout, install into a prefix and add its `bin` directory to `PATH`:

```sh
bash tools/seed_install.sh "$HOME/.local"
export PATH="$HOME/.local/bin:$PATH"
seed --version
```

The installer builds the compiler and installs its project/dependency helpers
under `lib/seed`. Project commands require Bash, `jq`, `flock`, `timeout` and
standard Linux utilities. They do not download packages or execute dependency
scripts.

## Create and use a project

```sh
seed new hello
cd hello
seed check
seed build
seed run
seed test
```

`seed new NAME [DIR]` creates a project; `seed init [DIR]` adds the starter
files to an existing directory. Both create this layout:

```text
seed.toml       package name/version and local dependencies
seed.lock       resolved dependency snapshot
src/main.sd     program entry point
tests/*.sd      independent test programs
```

`seed check` checks `src/main.sd` without emitting a program. `seed build`
writes `build/NAME`; `seed run` builds and runs it, forwarding arguments after
`--` (for example, `seed run -- input.txt`). `seed test` compiles and runs each
`tests/*.sd` file; a nonzero exit fails the command. The build cache is stored
in `${XDG_CACHE_HOME:-$HOME/.cache}/seed/projects`.

## Local dependencies

Dependencies are local source directories. Declare them in `seed.toml` and
import their `.sd` modules by path from `src/main.sd`:

```toml
[package]
name = "hello"
version = "0.1.0"

[dependencies]
math = "src/deps/math"
```

```sd
import "deps/math/math.sd";
```

Import paths are relative to the importing file, so libraries imported from
`src/main.sd` live under `src/` (the dependency directory is
`src/deps/math`).

Then resolve and use the project as usual:

```sh
seed pkg resolve    # update seed.lock after changing the manifest or sources
seed pkg install    # copy locked sources into the local content-addressed store
seed pkg verify     # check the lock and installed store
seed build
```

Build/check/run/test require a current lock and a valid local store. If a
dependency changes, resolve it again. Import paths and dependency paths must
stay inside the project; symlinks in dependency trees are refused. The default
store is `${XDG_DATA_HOME:-$HOME/.local/share}/seed`; `SEED_STORE` can select a
different location.

## Single-file compatibility

The original compiler wrapper remains available:

```sh
seed hello.sd            # writes ./hello
seed hello.sd -o /tmp/hello
```

For compiler-only options such as `--check`, invoke the installed compiler:
`$HOME/.local/lib/seed/seedc --check hello.sd`.

## Current scope

The project tool supports one entry point (`src/main.sd`), local path
dependencies, and standalone test programs. It has no registry, version
solver, workspace, package publishing, custom build scripts or test framework.
The manifest and lock format are intentionally small; see
[`tools/seeddeps.sh`](../tools/seeddeps.sh) for the accepted dependency rules.
