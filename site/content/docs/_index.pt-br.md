---
title: "Documentação"
description: "O guia da linguagem Seed, ferramentas, plataformas e especificação."
weight: 20
---

A documentação canônica é mantida em inglês no
[repositório `seed-lang`](https://github.com/aerunti/seed-lang/tree/main/docs).
As páginas geradas em `/docs/` são a fonte única; esta página em português
aponta para elas e para os guias traduzidos.

## Comece aqui

- [Comece aqui](/docs/start/): as seis formas de programa, a regra de memória,
  containers, `Result`/`Option` e as recusas do compilador.
- [Início rápido no Windows](/pt-br/docs/windows/): instalação pelo release sem
  compilador C, build com MinGW, projetos, bibliotecas e troubleshooting.
- [Instalar](/pt-br/install/): downloads Linux e Windows e checksums.

## Referência

- [Guia da linguagem](/docs/language/): sintaxe, tipos, posse e builtins.
- [Ferramentas](/docs/tools/): `seed new`, `check`, `build`, `run`, `test`,
  `pkg` e `seed.toml`.
- [Plataformas](/docs/platforms/): matriz de alvos, níveis de suporte e CI.
- [Bibliotecas compartilhadas](/docs/shared-libs/): `.so`/dylib/DLL
  versionados, o store e a exceção estática.
- [Construção](/docs/building/): bootstrap, gates e medições de referência.
- [Benchmarks](/pt-br/docs/benchmarks/): a execução atual contra C, Rust, Go e
  Zig, com medianas, razões, tamanho do binário e tempo de compilação.
- [Especificação](https://github.com/aerunti/seed-lang/tree/main/spec):
  gramática, superfície e orçamento.

## Status

O Seed é alpha. Linux x86-64 é o alvo de referência; Windows x86-64 é um
subconjunto suportado (beta); macOS arm64 é uma fatia testada. O
[roadmap](/docs/roadmap/) lista o que é operacional, o que é uma base testada e
o que vem a seguir.
