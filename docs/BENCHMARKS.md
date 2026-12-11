# Benchmarks

Seed is measured by running the same program in several languages, checking
every binary against an independent oracle before timing it, and recording the
toolchain and host that produced the numbers. This page has the current record
(2026-12-01) and the historical records it supersedes. Read the protocol and
the caveats before quoting a ratio.

> **Harness status.** The comparative harness lives in the sibling
> `../seed-bench/comparative/` tree (moved there 2026-12-11; restored in-tree
> 2026-12-09 after being removed 2026-11-25), adapted to the current
> `seedbuild.sd` toolchain; `make bench-compare` delegates to it.
> A full in-tree verification run the same day (12 workloads × 6 targets ×
> 9 samples, this host, dirty worktree) passed 72/72 rows with every
> negative control green; Seed/C `-O2` geometric means measured there:
> core 1.24×, micro 1.56×. The 2026-12-01 record below was produced out of
> tree with the recovered harness on host `evolua` and stands as the current
> record until a clean-worktree full run (`run.sh --write-doc`) replaces it.
>
> A separate **development-time** bench was added in tree on 2026-12-05:
> `tests/devtime/` with `make bench-devtime` and `make bench-devtime-all`
> (the harness moved to `../seed-bench/devtime/` on 2026-12-11).
> It measures time to deliver a specification, not runtime; see the record
> below.

## Current record: 2026-12-01

Host: `evolua`, Debian 13, Intel Core i7-6700 (4 cores / 8 threads, 3.40 GHz),
62 GiB RAM, idle (load average 0.48). Compiler: 0.1.3-alpha at commit
`b41e8c7`, built from `compiler/seedc.sd` via the seedbuild driver (engine
`b10e147ec8c56ca2`). Nine samples per row, 72/72 rows `ok`, strict gate green
and every negative control green.

Absolute milliseconds are specific to this host and are **not** comparable with
the 2026-11-21 Ryzen record. Compare the ratios, not the milliseconds.

<!-- comparative:begin -->
### Median wall time and the C `-O2` control

`c-O0` is a diagnostic, not a competitor. The `tier` column separates the three
consumer text tasks from the nine mechanism fixtures; do not average across the
two tiers.

| tier | workload | n | c-O2 | rust-O | go-O | zig-O | seed-native | c-O0 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| core | wordcount | 10,000,000 | 30.92 | 27.82 | 37.61 | 21.06 | 62.23 | 48.67 |
| core | sortfield | 10,000,000 | 103.59 | 31.60 | 125.68 | 101.05 | 409.40 | 178.30 |
| core | logscan | 10,000,000 | 18.69 | 19.67 | 13.78 | 30.87 | 41.80 | 32.34 |
| micro | sum | 50,000,000 | 19.91 | 0.69 | 27.77 | 0.24 | 69.86 | 115.80 |
| micro | prime | 5,000,000 | 1,482.87 | 525.28 | 1,601.07 | 551.20 | 1,751.96 | 1,565.43 |
| micro | sieve | 5,000,000 | 12.80 | 12.47 | 16.50 | 10.32 | 19.09 | 60.13 |
| micro | collatz | 1,000,000 | 183.78 | 111.51 | 212.66 | 122.55 | 286.24 | 439.87 |
| micro | fib | 34 | 12.15 | 15.98 | 28.32 | 13.97 | 39.42 | 40.43 |
| micro | sort | 3,000,000 | 218.50 | 271.94 | 247.85 | 254.77 | 736.56 | 526.89 |
| micro | chunk | 524,288 | 3.46 | 3.61 | 4.79 | 2.95 | 11.94 | 5.12 |
| micro | sweep | 50,000 | 2.37 | 2.21 | 3.45 | 1.72 | 10.36 | 3.76 |
| micro | resscope | 8,000 | 46.90 | 31.57 | 71.99 | 30.54 | 32.52 | 47.46 |

One verified warm-up run, then the samples in alternating order so no target
always runs second. Ratios against C `-O2`:

| tier | workload | rust-O | go-O | zig-O | seed-native | c-O0 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| core | wordcount | 0.90× | 1.22× | 0.68× | 2.01× | 1.57× |
| core | sortfield | 0.31× | 1.21× | 0.98× | 3.95× | 1.72× |
| core | logscan | 1.05× | 0.74× | 1.65× | 2.24× | 1.73× |
| micro | sum | 0.03× | 1.40× | 0.01× | 3.51× | 5.82× |
| micro | prime | 0.35× | 1.08× | 0.37× | 1.18× | 1.06× |
| micro | sieve | 0.97× | 1.29× | 0.81× | 1.49× | 4.70× |
| micro | collatz | 0.61× | 1.16× | 0.67× | 1.56× | 2.39× |
| micro | fib | 1.32× | 2.33× | 1.15× | 3.25× | 3.33× |
| micro | sort | 1.24× | 1.13× | 1.17× | 3.37× | 2.41× |
| micro | chunk | 1.04× | 1.38× | 0.85× | 3.45× | 1.48× |
| micro | sweep | 0.93× | 1.46× | 0.73× | 4.37× | 1.59× |
| micro | resscope | 0.67× | 1.54× | 0.65× | 0.69× | 1.01× |

Geometric mean of the per-workload ratios, kept separate by tier:

| tier | rust-O | go-O | zig-O | seed-native | c-O0 |
| --- | ---: | ---: | ---: | ---: | ---: |
| core (3 workloads) | 0.66× | 1.03× | 1.03× | **2.61×** | 1.67× |
| micro (9 workloads) | 0.58× | 1.38× | 0.48× | **2.18×** | 2.22× |

### Peak resident set, KiB

| tier | workload | c-O2 | rust-O | go-O | zig-O | seed-native | c-O0 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| core | wordcount | 13,296 | 13,668 | 28,660 | 844 | 10,244 | 13,032 |
| core | sortfield | 24,624 | 21,296 | 47,000 | 21,172 | 26,620 | 24,820 |
| core | logscan | 13,352 | 13,336 | 28,556 | 17,272 | 10,244 | 13,292 |
| micro | sum | 1,572 | 2,016 | 5,576 | 860 | 860 | 1,572 |
| micro | prime | 1,572 | 2,004 | 5,584 | 844 | 844 | 1,572 |
| micro | sieve | 6,432 | 6,820 | 11,880 | 5,064 | 6,148 | 6,456 |
| micro | collatz | 1,572 | 2,004 | 5,584 | 844 | 804 | 1,504 |
| micro | fib | 1,572 | 2,016 | 5,572 | 844 | 860 | 1,572 |
| micro | sort | 4,496 | 4,832 | 9,708 | 3,096 | 4,096 | 4,344 |
| micro | chunk | 2,016 | 2,504 | 5,584 | 844 | 860 | 2,012 |
| micro | sweep | 1,572 | 1,984 | 5,588 | 844 | 860 | 1,492 |
| micro | resscope | 1,500 | 2,008 | 5,696 | 860 | 844 | 1,504 |

Read from the child's own `wait4` by `runner.c`: a fork made from the harness
would report the harness's resident set instead. The floor is the process image
plus start-up, so read differences, not absolutes.

### Build time and binary size

| tier | workload | c-O2 | rust-O | go-O | zig-O | seed-native |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| core | wordcount | 0.045 s / 16,152 B | 0.204 s / 10,049,952 B | 0.136 s / 2,368,477 B | 5.418 s / 1,695,168 B | 0.004 s / 14,304 B |
| core | sortfield | 0.060 s / 16,280 B | 0.299 s / 10,055,048 B | 0.304 s / 2,395,009 B | 6.859 s / 1,869,256 B | 0.007 s / 18,408 B |
| core | logscan | 0.053 s / 16,152 B | 0.241 s / 10,049,944 B | 0.194 s / 2,375,748 B | 5.585 s / 1,724,168 B | 0.004 s / 14,304 B |
| micro | sum | 0.041 s / 16,040 B | 0.210 s / 10,050,096 B | 0.125 s / 2,349,647 B | 5.321 s / 1,680,632 B | 0.004 s / 14,336 B |
| micro | prime | 0.049 s / 16,048 B | 0.220 s / 10,050,120 B | 0.142 s / 2,349,879 B | 5.333 s / 1,680,304 B | 0.005 s / 14,368 B |
| micro | sieve | 0.048 s / 16,288 B | 0.227 s / 10,050,120 B | 0.137 s / 2,349,399 B | 5.497 s / 1,693,288 B | 0.005 s / 14,336 B |
| micro | collatz | 0.041 s / 16,048 B | 0.213 s / 10,050,120 B | 0.138 s / 2,349,535 B | 5.355 s / 1,680,472 B | 0.005 s / 14,360 B |
| micro | fib | 0.062 s / 16,072 B | 0.212 s / 10,050,152 B | 0.136 s / 2,349,640 B | 5.365 s / 1,679,496 B | 0.004 s / 14,360 B |
| micro | sort | 0.061 s / 16,240 B | 0.246 s / 10,050,120 B | 0.141 s / 2,362,572 B | 5.553 s / 1,700,936 B | 0.006 s / 18,432 B |
| micro | chunk | 0.052 s / 16,240 B | 0.234 s / 10,050,120 B | 0.138 s / 2,349,967 B | 5.411 s / 1,696,040 B | 0.005 s / 14,368 B |
| micro | sweep | 0.047 s / 16,240 B | 0.236 s / 10,050,120 B | 0.145 s / 2,349,991 B | 5.331 s / 1,680,184 B | 0.005 s / 14,360 B |
| micro | resscope | 0.050 s / 16,344 B | 0.252 s / 10,054,392 B | 0.137 s / 2,357,805 B | 5.454 s / 1,694,360 B | 0.005 s / 14,344 B |

The artifact, not a score: a Seed binary links nothing, Rust's few megabytes
are mostly its prelude, and Go carries its runtime. Seed also compiles in
single-digit milliseconds, which is why the native binary is the only row whose
build cost disappears beside the measurement.

### What the numbers say

- **Core tier: Seed is 2.61× C `-O2`** (wordcount 2.01×, sortfield 3.95×,
  logscan 2.24×). The declared ≤ 2× consumer-runtime goal is not met;
  `sortfield` accounts for most of the gap. Rust is faster than C on this tier
  (0.66×), while Go and Zig are at parity (1.03×).
- **Micro tier: Seed is 2.18× C `-O2`**, from 0.69× on `resscope` (faster than
  C) through 1.18–1.56× on `prime`, `sieve` and `collatz` to 3.25–4.37× on
  `fib`, `sort`, `chunk`, `sweep` and `sum`. The spread is the useful finding:
  this is not one uniform slowdown.
- **The artifact is small and cheap to build.** Seed binaries are 14.3–18.4 KB
  against Rust's ~10 MB, Go's ~2.35 MB and Zig's ~1.7 MB, and compile in 4–7 ms.
  On the text tasks Seed's peak RSS is at or below C's (`wordcount` 10.2 MB vs
  13.3 MB; `logscan` 10.2 MB vs 13.4 MB).
- **`sum` is a compiler-pattern result, not a language result.** LLVM collapses
  the accumulation loop to a closed form in Rust (0.69 ms) and Zig (0.24 ms);
  GCC and Seed execute the additions (19.91 ms and 69.86 ms). Read the 3.51×
  as what each optimiser recognises, exactly as the harness's own notes say.
- **This is a new engine, not a like-for-like regression.** The previous core
  record (1.21×, 2026-11-21) was measured by commit `feda3447` / engine
  `32dbfd631bc0b98c` on a 24-thread Ryzen host. The 0.1.3 compiler is a
  self-hosted rewrite at `b41e8c7` / engine `b10e147ec8c56ca2`, and the host is
  an older 4-core i7. The 2.61× core and 2.18× micro means are the new baseline;
  the difference between the records is a question to profile, not a number to
  subtract. The host scale alone is visible in the C control (`prime`: 1.48 s
  here vs 0.32 s in the 2026-11-21 record).
- **Default invocation.** The rows use the shipped default (`seedc in.sd out`),
  not the opt-in `opt` word. A five-sample spot check on `sum` with `opt` was
  indistinguishable from the default (69.4 ms vs 69.3 ms median), so this record
  is not hiding a faster mode behind a flag.

## Adoption example: `90_adoption` (2026-12-05)

A small end-to-end check for the Phase 5 surface (nested `List`, `Map` of
`List`, `bytes` field, target override, alias import). Measured on the Linux
x86-64 gate host with the native compiler in this tree, three runs each:

| Metric | Value |
|---|---:|
| Source lines (`examples/90_adoption.sd`) | 42 |
| Compile time (`seedc examples/90_adoption.sd out`) | 3 ms, 3 ms, 3 ms |
| ELF size | 18,456 bytes |
| Run time (whole program) | < 2 ms |
| `mem_live()` after the block | baseline (`true`) |

The example prints `1 5 1 9 2 8 4 seed seed true` on Linux, Windows and
macOS; the corpus compares the ELF sha on Linux and stdout on the other
targets. This is a smoke measurement of the new surface, not a benchmark of
container throughput; the existing records above remain the performance
baseline.

## Protocol

- The answer is computed independently before anything runs: `reference.sh`
  uses `awk`/`sort`/`wc` shapes for the text tasks and closed forms for the
  numeric fixtures, and self-tests published values first.
- Text inputs are generated deterministically by `input.sh` from `n`; the same
  file is fed to every target and to the oracle. Numeric targets read `n` from
  stdin, so no compiler can close the form.
- Every binary is run and its output compared with the oracle **before** it is
  timed. That run is the warm-up.
- Nine samples (the minimum is five) are taken in alternating target order, so
  no implementation always runs second. Median, minimum, maximum, spread and
  median absolute deviation are recorded; the strict gate bounds dispersion and
  refuses any `SKIP`, `BUILD-FAIL`, `RUN-FAIL` or `WRONG-OUTPUT`.
- Peak RSS and CPU time come from the child's own `wait4`, read by a small
  launcher compiled at run time, not from the harness process.
- Toolchain identity is recorded as path, version string and SHA-256 of the
  resolved binary. The engine stamp hashes `bootstrap/*.c`, `bootstrap/*.h`,
  `bootstrap/Makefile`, `compiler/seedc.sd` plus its transitive import closure,
  and `tools/seedbuild.sh`, names included, so a rename moves it.
- The native compiler is built, not found: `seed-native` asks
  `tools/seedbuild.sh` for the artifact whose cache key derives from
  `compiler/seedc.sd`, the stage-0 sources and the C toolchain.
- The negative controls mutate a C source and a Seed source, corrupt the
  evidence in the ways that would make it meaningless, and require the strict
  gate to reject each corruption and accept the untouched file. All controls
  were green for this record.

## Provenance

- commit: `b41e8c77353a61f9fd7e77025c983edcfb580d1b` (clean worktree)
- engine bytes: `b10e147ec8c56ca2`
- host: Linux 6.12.117+deb13-amd64 x86_64, Intel Core i7-6700 (8 threads)
- samples: 9; protocol: stdin n; verified before timing; warm-up + median of samples
- runner: `../seed-bench/comparative/runner.c` sha256 `8e4c3fb5a0c3`
- c-O2: `/usr/bin/cc` `-O2` — cc (Debian 14.2.0-19) 14.2.0; sha256 `a23ecab8ff08`
- rust-O: `/usr/bin/rustc` `-O` — rustc 1.96.1 (31fca3adb 2026-06-26); sha256 `813d248ab087`
- go-O: `/usr/bin/go` `build` — go1.27.4 linux/amd64; sha256 `84ac818f2ef1`
- zig-O: `/usr/local/bin/zig` `build-exe -O ReleaseFast` — 0.13.0; sha256 `7f9e3a661e90`
- seed-native: `/tmp/seedbench/experiments/comparative/scratch/seedc-native` `seedc` — seedc native `b8e7885f4541`; built from `compiler/seedc.sd` (cache hit in 1s, source sha256 `6549183b4a5c`)
- c-O0: `/usr/bin/cc` `-O0` — cc (Debian 14.2.0-19) 14.2.0; sha256 `a23ecab8ff08`

The harness's `--version` probe prints no version for Go and Zig, whose
toolchains use `go version` and `zig version`; those strings were read directly
on the same host. The SHA-256 identifies the binaries regardless.


<!-- comparative:end -->
## Reproducing this record

The harness was extracted out of tree from the workspace repository (commit
`b95862d^`, the parent of its retirement) with `git archive`, not restored to
the current tree. Three paths in the recovered `measure.sh` were adapted for
the repository split: `MROOT` points at the `seed-lang` checkout,
`MSEEDC_SOURCE` is `compiler/seedc.sd`, and `engine_digest` hashes
`compiler/seedc.sd` plus the import closure found by `tools/seed/seed_units.sd`.
The fixture roots in `controls.sh` use the same `compiler/` layout.

```sh
cc=${CC:-cc}
# build the compiler the rows are measured with
(cd /opt/sandbox/seed/seed-lang && bash tools/seedbuild.sh build \
  compiler/seedc.sd --out /tmp/seedbench/experiments/comparative/scratch/seedc-native \
  --cache /tmp/seedbench/experiments/comparative/scratch/seedc-cache)

# measure, gate, and render the tables
cd /tmp/seedbench
bash ../seed-bench/comparative/measure.sh --tier all --samples 9 \
  --out ../seed-bench/comparative/scratch/results.json
bash ../seed-bench/comparative/report.sh --results ../seed-bench/comparative/scratch/results.json --strict
bash ../seed-bench/comparative/report.sh --results ../seed-bench/comparative/scratch/results.json --tables
bash ../seed-bench/comparative/controls.sh --results ../seed-bench/comparative/scratch/results.json
```

The document-splice control rewrites a copy of this file through
`report.sh --write` and checks that the prose outside the
`comparative` markers survives; the other controls run.

## Previous record: 2026-11-21

Core tier, 2026-11-21, local Ryzen 9 5900X (24 logical CPUs), nine samples,
strict gate green: 18/18 rows, all outputs matched, and Seed/C geometric mean
**1.21×**. The table below has the three CLI/text workloads in that record.


_Generated by `bash ../seed-bench/comparative/run.sh` from commit `feda3447246e`, 9 samples, quick=False._

### Median wall time, milliseconds, 2026-11-21

| workload | n | c-O2 | rust-O | go-O | zig-O | seed-native | c-O0 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| wordcount | 10,000,000 | 25.30 | 28.11 | 32.11 | 16.97 | 34.61 | 39.17 |
| sortfield | 10,000,000 | 93.81 | 28.77 | 110.22 | 80.32 | 79.50 | 142.54 |
| logscan | 10,000,000 | 19.51 | 20.52 | 19.83 | 30.44 | 29.50 | 26.22 |

One verified warm-up run, then the samples in alternating order so no target
always runs second. `c-O0` is printed as a diagnostic, not as a competitor.

### Against the C `-O2` control, 2026-11-21

| workload | rust-O | go-O | zig-O | seed-native | c-O0 |
| --- | ---: | ---: | ---: | ---: | ---: |
| wordcount | 1.11× | 1.27× | 0.67× | 1.37× | 1.55× |
| sortfield | 0.31× | 1.17× | 0.86× | 0.85× | 1.52× |
| logscan | 1.05× | 1.02× | 1.56× | 1.51× | 1.34× |

Geometric mean of the per-workload ratios: rust-O 0.71×, go-O 1.15×, zig-O
0.96×, seed-native 1.21×, c-O0 1.47×.

### Historical microbench tier, 2026-11-21

Same host and toolchains, nine samples, strict gate green: 54/54 rows across
nine workloads. All output oracles matched. Seed/C geometric mean for this tier
is **1.56×**; keep it separate from the core CLI/text mean.

| Workload (n) | C -O2 | Rust | Go | Zig | Seed | Seed/C |
|---|---:|---:|---:|---:|---:|---:|
| `sum` (50,000,000) | 12.20 ms | 0.70 ms | 12.64 ms | 0.25 ms | 14.44 ms | 1.18× |
| `prime` (5,000,000) | 321.31 ms | 275.39 ms | 320.22 ms | 320.30 ms | 334.06 ms | 1.04× |
| `sieve` (5,000,000) | 9.81 ms | 10.07 ms | 13.61 ms | 7.58 ms | 13.99 ms | 1.43× |
| `collatz` (1,000,000) | 102.39 ms | 86.17 ms | 158.19 ms | 86.64 ms | 169.88 ms | 1.66× |
| `fib` (34) | 8.00 ms | 12.78 ms | 23.34 ms | 13.13 ms | 29.18 ms | 3.65× |
| `sort` (3,000,000) | 162.79 ms | 172.31 ms | 185.70 ms | 183.14 ms | 439.64 ms | 2.70× |
| `chunk` (524,288) | 3.28 ms | 3.47 ms | 4.45 ms | 2.77 ms | 4.05 ms | 1.23× |
| `sweep` (50,000) | 2.07 ms | 2.19 ms | 3.19 ms | 1.59 ms | 4.60 ms | 2.23× |
| `resscope` (8,000) | 32.33 ms | 23.05 ms | 44.75 ms | 22.11 ms | 22.61 ms | 0.70× |

The largest remaining gaps against C in this tier were `fib` and `sort`. The
`resscope` Seed result was faster than C in that run.

### Previous broad record, 2026-11-21

Local 24-core host, five samples; all data outputs matched and all network
requests succeeded. JSON and directory timings are medians; network figures
summarize the five client samples. Broad workloads do not use the comparative
suite's strict dispersion and per-sample drift gate, so treat them as measured
local results rather than strict acceptance evidence.

| Workload | C | Rust | Go | Zig | Seed | Peak RSS C / Rust / Go / Zig / Seed (KiB) |
|---|---:|---:|---:|---:|---:|---:|
| JSON DOM, 6.53 MB | 94.0 ms | 109.5 ms | 218.7 ms | 121.7 ms | 128.0 ms | 97,760 / 106,564 / 70,464 / 121,628 / 121,920 |
| Directory scan, 10,000 files | 19.0 ms | 15.7 ms | 27.7 ms | 14.6 ms | 18.5 ms | 1,272 / 1,748 / 6,212 / 672 / 2,880 |

| Mode | Stack | Requests/s | p50 | p99 | RSS | Errors |
|---|---|---:|---:|---:|---:|---:|
| Echo | C | 81,469 | 11.7 | 17.3 | 1,324 | 0 |
| Echo | Rust | 81,324 | 11.8 | 17.7 | 1,952 | 0 |
| Echo | Go | 70,688 | 13.0 | 24.6 | 7,352 | 0 |
| Echo | Zig | 84,843 | 11.6 | 17.5 | 164 | 0 |
| Echo | Seed | 84,995 | 11.6 | 16.7 | 36 | 0 |
| HTTP | C | 21,846 | 17.7 | 29.2 | 1,348 | 0 |
| HTTP | Rust | 21,435 | 17.7 | 36.4 | 1,956 | 0 |
| HTTP | Go (`net/http`) | 10,764 | 59.2 | 149.6 | 12,336 | 0 |
| HTTP | Zig | 21,575 | 18.1 | 30.9 | 164 | 0 |
| HTTP | Seed | 21,767 | 18.0 | 28.1 | 60 | 0 |

The JSON implementation used source spans for unescaped strings and a
pre-sized string table. Directory time was near parity with C. The broad JSON
stacks used each language's parser/library, and the network rows compare named
server stacks rather than language runtimes in isolation.

## Development-time record: 2026-12-05

This record measures a different quantity from the runtime tables above: the
wall-clock time for the same executor to deliver the same frozen specification
in C, Go, Rust and Seed, including build, tests and documentation. The bench is
in tree at `tests/devtime/` (`make bench-devtime` and
`make bench-devtime-all`); the protocol is
[`tests/devtime/PROTOCOL.md`](../tests/devtime/PROTOCOL.md) and the
full record with per-session notes is
[`tests/devtime/RESULTS.md`](../tests/devtime/RESULTS.md). Do not
compare these numbers with runtime milliseconds.

Host: `evolua`, Debian 13, 8 vCPU, 62 GiB RAM. Executor: DeepSeek V4.1 Flash
1017, one fresh session per language, no network. Specification: the `logstats`
CLI with 22 acceptance cases and a 100k-line check. Seed was measured at
`cf38a5f` (`feat/expressiveness`); the same artifact compiled and passed all 22
cases on the canonical `4c16f1e`.

### Time to delivery

| metric | Rust | C | Go | Seed |
| --- | ---: | ---: | ---: | ---: |
| **wall time to delivery** | **5m17s** | 5m54s | 5m43s | **10m05s** |
| build attempts | 4 | 2 | 2 | 4 |
| compile errors | 0 | 0 | 0 | 2 |
| cold build | 662 ms | 143 ms | 3.73 s | 17 ms |
| warm build | 638 ms | 143 ms | 54 ms | 3 ms |
| acceptance suite (22) | 221 ms | 237 ms | 243 ms | 214 ms |
| 100k-line run | 12 ms | 9 ms | 14 ms | 282 ms |
| implementation LOC | 290 | 447 | 313 | 481 |
| own test LOC | 150 | 219 | 332 | 116 |
| README lines | 54 | 58 | 57 | 65 |

### What the numbers say

- **Rust, C and Go were within 6% of each other.** For this size of task the
  executor had no compile friction in any of them; the time went to reading the
  spec, implementing and verifying.
- **Seed took ~72% longer.** The cause was not compilation — Seed has the
  fastest build (17 ms cold, 3 ms warm) — but library and tooling gaps:
  `args()` truncates at four entries, the `Map` is documented at 2048 keys
  (the build accepts 8192), there is no safe stderr, and two subset rules
  refused the first attempt. The details and repros are in
  [`tests/devtime/FRICTION.md`](../tests/devtime/FRICTION.md).
- **The Seed binary was 20–30× slower on 100k lines** (282 ms vs 9–14 ms)
  because the implementation avoided `Map` after reading the documented
  2048-key cap, and aggregated by sorting instead. The 500 distinct messages
  in the case fit the real cap (8192), so this is a documentation-driven
  design cost, not a runtime failure at this volume.
- **C paid for manual memory and a hand-written hash map** (447 LOC); Go and
  Rust were the most concise. Test volume varied from 116 lines (Seed) to 332
  (Go, table-driven).

### Development-time protocol

A new record requires a fresh session per language, the same prompt and
timebox, and an external wall clock; a session only counts after the 22 cases
and the 100k-line check pass. `seed_devtime measure <lang>` records cold/warm
build, suite time, runtime and LOC. The seed entry is built from the repository
compiler and the sibling `../seed-libs`; see
[`tests/devtime/README.md`](../tests/devtime/README.md).

### Caveats

- **n = 1 per language.** The numbers are indicative, not statistically robust.
- **LLM time is not human time.** It measures implementation and tooling
  difficulty under one executor, not developer productivity.
- The C session was slightly penalised by a bug in the original synchronization
  harness (fixed afterwards); the Seed entry is an alpha-branch snapshot.
- There was no network access; the executor's prior familiarity with each
  language is an uncontrolled variable.

## Reading a result

- Compare absolute times and RSS as well as ratios. A ratio can move because
  the control changed.
- Check that inputs, outputs, compiler hashes, flags and host load are recorded.
- Treat A/B instruction counts as explanatory evidence; they do not establish a
  wall-time gain.
- Attribute each bottleneck explicitly: language design, compiler analysis,
  backend/runtime or workload implementation.
- Do not average across the core and micro tiers, and do not compare absolute
  milliseconds across hosts.
