---
title: "Benchmarks"
description: "Medições do Seed contra C, Rust, Go e Zig no host de referência, com medianas, razões, RSS e tamanho do binário."
weight: 90
---

A página canônica em inglês é [Benchmarks](/docs/benchmarks/), gerada de
`docs/BENCHMARKS.md`. Este resumo registra a execução de 2026-12-01; edite a
fonte canônica, não esta tradução.

## Execução atual (2026-12-01)

Host `evolua`: Debian 13, Intel Core i7-6700 (4 núcleos / 8 threads), 62 GiB de
RAM, ocioso. Compilador 0.1.3-alpha no commit `b41e8c7`, construído a partir de
`compiler/seedc.sd` (engine `b10e147ec8c56ca2`). Nove amostras por linha, 72/72
linhas `ok`, gate estrito verde e todos os controles negativos verdes.

Os milissegundos absolutos valem para este host e **não** são comparáveis com o
registro de 2026-11-21 em um Ryzen 9. Compare as razões.

### Tarefas de texto (core)

| workload | n | C -O2 | Rust | Go | Zig | Seed | Seed/C |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| wordcount | 10.000.000 | 30,92 ms | 27,82 ms | 37,61 ms | 21,06 ms | 62,23 ms | 2,01× |
| sortfield | 10.000.000 | 103,59 ms | 31,60 ms | 125,68 ms | 101,05 ms | 409,40 ms | 3,95× |
| logscan | 10.000.000 | 18,69 ms | 19,67 ms | 13,78 ms | 30,87 ms | 41,80 ms | 2,24× |

Média geométrica do Seed contra C nesta camada: **2,61×**. Rust 0,66×, Go
1,03×, Zig 1,03×.

### Mecanismos numéricos (micro)

| workload | n | C -O2 | Rust | Go | Zig | Seed | Seed/C |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| sum | 50.000.000 | 19,91 ms | 0,69 ms | 27,77 ms | 0,24 ms | 69,86 ms | 3,51× |
| prime | 5.000.000 | 1.482,87 ms | 525,28 ms | 1.601,07 ms | 551,20 ms | 1.751,96 ms | 1,18× |
| sieve | 5.000.000 | 12,80 ms | 12,47 ms | 16,50 ms | 10,32 ms | 19,09 ms | 1,49× |
| collatz | 1.000.000 | 183,78 ms | 111,51 ms | 212,66 ms | 122,55 ms | 286,24 ms | 1,56× |
| fib | 34 | 12,15 ms | 15,98 ms | 28,32 ms | 13,97 ms | 39,42 ms | 3,25× |
| sort | 3.000.000 | 218,50 ms | 271,94 ms | 247,85 ms | 254,77 ms | 736,56 ms | 3,37× |
| chunk | 524.288 | 3,46 ms | 3,61 ms | 4,79 ms | 2,95 ms | 11,94 ms | 3,45× |
| sweep | 50.000 | 2,37 ms | 2,21 ms | 3,45 ms | 1,72 ms | 10,36 ms | 4,37× |
| resscope | 8.000 | 46,90 ms | 31,57 ms | 71,99 ms | 30,54 ms | 32,52 ms | 0,69× |

Média geométrica do Seed contra C nesta camada: **2,18×** (de 0,69× em
`resscope` a 4,37× em `sweep`). Não misture as médias das duas camadas.

## O que isso diz

- O Seed ainda não cumpre a meta de ≤ 2× o C nas tarefas de texto: a média
  core é 2,61×, puxada por `sortfield` (3,95×).
- Na camada micro, `resscope` é mais rápido que C e `prime`, `sieve` e
  `collatz` ficam entre 1,18× e 1,56×; os maiores vãos são `sweep`, `sum`,
  `chunk` e `fib`.
- O artefato continua minúsculo: binários de 14,3–18,4 KB, compilação em
  4–7 ms, sem runtime nem GC. Rust fica em ~10 MB, Go em ~2,35 MB e Zig em
  ~1,7 MB.
- `sum` mede o reconhecimento de laços do otimizador: LLVM fecha a soma em
  Rust e Zig; GCC e Seed executam as adições. Leia a razão de 3,51× como
  padrão de compilador, não como custo da linguagem.
- O registro de 2026-11-21 (1,21× no core, 1,56× no micro) foi medido por outro
  compilador (`feda3447`, engine `32dbfd631bc0b98c`) em um Ryzen de 24 threads.
  A execução atual é uma base nova, não uma regressão comparável linha a linha.

## Protocolo e proveniência

Cada binário é comparado com um oráculo independente antes de ser cronometrado;
essa execução é o warm-up. São nove amostras em ordem alternada, e o gate
estrito recusa `SKIP`, falha de build, falha de execução e saída errada. O RSS
vem do `wait4` do próprio filho, lido por `runner.c`.

- commit: `b41e8c77353a61f9fd7e77025c983edcfb580d1b` (árvore limpa)
- engine: `b10e147ec8c56ca2`
- host: Linux 6.12.117+deb13-amd64 x86_64, i7-6700
- C: GCC 14.2.0; Rust: 1.96.1; Go: 1.27.4; Zig: 0.13.0
- Seed: `seedc native b8e7885f4541`, construído de `compiler/seedc.sd`

O harness comparativo foi recuperado do histórico do workspace e executado
fora da árvore; o repositório atual não traz o runner. A página canônica em
inglês tem as tabelas completas de RSS, tempo de compilação, tamanho de binário,
os controles negativos e o passo a passo de reprodução.
