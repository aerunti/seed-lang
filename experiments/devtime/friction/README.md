# Friction repros

Each `.sd` file is a minimal repro for a gap found by the development-time
bench. `run.sh` compiles and runs them with the repository compiler and prints
the observed behavior; it is **diagnostic**, not a gate, because the expected
behavior is what should change when the gap is fixed.

| Probe | Observed on 2026-12-05 | Expected |
|---|---|---|
| `args_more_than_four.sd` | `len(args()) == 4` with six arguments | 6 |
| `map_many_keys.sd` | runtime error `seedc: Map overflow` at the 8193rd key (the docs say 2048) | at least the tested count, with docs matching the runtime |
| `stderr_die.sd` | stderr `friction: stderr via die`, exit 1 | — |
| `stderr_exit.sd` | exit 2 with empty stderr | a safe way to write stderr with exit 2 |
| `struct_list_set.sd` | compile error from the checker | accept a call expression as the element |
| `int_from_non_string.sd` | compile error `int() only from string` | accept `u8`/numeric conversion |

See [`../FRICTION.md`](../FRICTION.md) for impact and proposed fixes.
