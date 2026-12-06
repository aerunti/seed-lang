# Compiler corpus and gates

This directory is the conformance corpus for the self-hosted compiler
(`compiler/seedc.sd`). It holds the positive programs, the negative programs
that must fail with an exact `seedc:` diagnostic, the reviewed stdout goldens,
and the gates that prove the cold bootstrap chain and the self-host fixed point.

| Path | What it proves |
|---|---|
| `run.sh` | Every positive compiles and matches `goldens/<name>.out`; every case in `negative_cases.txt` is refused; stage-0 and native emits stay in parity; the optimizer and LIR contracts hold. |
| `checkgate.sh` | The Seed checker accepts the corpus, refuses the negative corpus, checks `seedc.sd` itself, and notices a disabled checker in a mutation control. |
| `coldchain.sh` | `cc -> seed0 -> S1 -> S2 -> S3` with no Python; S2 and S3 are byte-identical and the corpus runs through S3. |
| `selfhost.sh` | The native compiler compiles `seedc.sd` to a byte-identical fixed point, then runs the cold chain and the checker gate. |
| `nodeps.sh` | The required gates still work in a PATH sandbox with no Python. |
| `repro.sh` | Rebuilds one corpus ELF and compares it with the recorded oracle. |
| `goldens/` | Reviewed stdout and LIR dumps; `negative_cases.txt` lists the refusal corpus. |

The `tests/test_compiler_gate.sd` control runs `run.sh` against a deliberately
failing case and requires the gate to reject it.

`run.sh` is host-aware: Linux emits ELF, while macOS passes the Mach-O mode word,
signs each corpus image ad hoc, and skips the LIR/opt contracts that belong to
the x86-64 walker. `timeout.sh` finds `gtimeout` on macOS and falls back to an
unbounded run.

Make targets: `compiler`, `compiler-control`, `compiler-cold`,
`compiler-selfhost`, `compiler-nodeps`.

Environment: `COMPILER_CORPUS` restricts the corpus (the gate control),
`COMPILER_FORCE_STAGE0=1` runs the whole corpus through seed0, and
`COMPILER_STAGE0_SAMPLE` selects the byte-identical stage-0 anchor sample.
