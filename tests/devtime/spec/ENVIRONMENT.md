# Ambiente e ferramentas do bench

Este arquivo descreve o ambiente usado na execução de referência de
2026-12-05 (modelo DeepSeek V4.1 Flash 1017). Para uma nova execução,
registre as versões efetivamente usadas em `RESULTS.md`.

## Host e versões da execução de referência

Servidor Linux x86-64 (Debian 13), 8 vCPU, 62 GB RAM, sem rede.

| Ferramenta | Versão | Observação |
|---|---|---|
| gcc | 14.2.0 | C11, apenas libc |
| go | 1.27.4 | biblioteca padrão apenas |
| rustc | 1.96.1 | sem crates |
| seedc | commit `cf38a5f` | `feat/expressiveness`; o artefato também foi validado na `main` `4c16f1e` |
| seed-libs | commit `9ec26a1` | checkout irmão `../seed-libs` |
| seed-web | checkout `seed-apps/seed-web` | framework obrigatório para a implementação Seed (copiado para o toolchain da execução ou via `SEED_WEB`) |

O `seedc` foi construído com `make toolchain` (gcc → seed0 → seedc →
self-host). No repositório, o binário fica em `.build/seedc`.

## Contrato de build

Cada implementação em `impl/<linguagem>/` expõe:

- `build.sh` — compila e produz `./logstats` no diretório.
  - `BUILD_CLEAN=1 bash build.sh`: remove artefatos e caches locais e
    recompila do zero.
  - `bash build.sh`: build normal, pode reaproveitar cache.
- Testes próprios (qualquer formato) e `README.md`.

O avaliador executa o binário com o diretório de trabalho apontando para uma
cópia temporária de cada caso; use os caminhos relativos recebidos em
`--file`.

## Observações por linguagem

### C
- `cc`/`gcc` 14.2, C11. Sem bibliotecas externas.
- `BUILD_CLEAN=1`: remove `logstats` e `*.o`.

### Go
- `go` 1.27.4. `go.mod` local sem dependências; `GOCACHE`/`GOPATH` locais.
- `BUILD_CLEAN=1`: remove `logstats`, `.gocache/`, `.gopath/` e `go.sum`.

### Rust
- `rustc` 1.96.1. Sem crates; `BUILD_CLEAN=1` remove `logstats` e `target/`.

### Seed
- **Skill obrigatória:** antes de implementar, leia `spec/seed_web.md` (ao lado
  deste arquivo). Ele resume imports, APIs, padrões de uso e armadilhas
  conhecidas do SeedWeb/runtime e deve orientar a implementação.
- Compilador: `<repo>/.build/seedc` (construa com `make toolchain` ou defina
  `SEEDC`).
- Bibliotecas: `<repo>/../seed-libs` (checkout irmão, ou defina `SEED_LIBS`).
- **SeedWeb obrigatório:** a implementação deve usar o framework `seed-web`
  fornecido, disponível no checkout irmão
  `<repo>/../seed-apps/seed-web` (ou em `SEED_WEB`). Em `impl/seed/` há o link
  simbólico `seed_web -> .../seed-web/src`, então
  `import "seed_web/web_framework/src/web_framework.sd";` (ou o agregador
  `import "seed_web/seed_web.sd";`) resolve sem alterar o toolchain.
  Importe e chame APIs do framework no caminho executado pelo binário — não
  basta um import não usado. Documente no `README.md` quais APIs do SeedWeb
  foram usadas. Referências: `../seed-apps/seed-web/README.md` e
  `../seed-apps/seed-web/src/web_framework/README.md`.
- `build.sh` resolve `import "fs/src/fs.sd"`, `text`, `cli` e `seed_web` por
  links simbólicos disponíveis em `impl/seed/` ou em cópia temporária própria;
  o checkout não é modificado.
- `args()` retorna `List[string]` sem o nome do programa; `str(int)` formata
  inteiro; `+` concatena strings; `print` escreve em stdout com `\n`.
- **stderr:** não há builtin. `die(msg)` escreve em stderr e encerra com
  código 1. Para erros de uso (código 2), use
  `unsafe { syscall(1, 2, bytes_ptr(b), len(b), 0, 0, 0) }` (SYS_write = 1,
  fd = 2) com `let b = bytes(msg);` e depois `exit(2)`, ou outra forma
  documentada em `docs/LANGUAGE.md` §7.2.
- `text_lines(s)` divide por LF e não remove `\r`; a remoção de CRLF é
  responsabilidade da implementação, como diz a spec.
- Limitações observadas e repros: `FRICTION.md` e `friction/`.

## Layout

```
tests/devtime/
  spec/          SPEC.md, ENVIRONMENT.md, cases/, perf.expected
  harness/       run_all.sh, run_case.sh, perf.sh, measure.sh, status.sh, run.sh
  impl/          c/, go/, rust/, seed/
  friction/      repros dos pontos de atrito
  RESULTS.md     medições de tempo de desenvolvimento
  FRICTION.md    atritos e propostas
  PROTOCOL.md    como repetir a medição
```

## Isolamento (para sessões de medição)

- Trabalhe somente em `impl/<linguagem>/`.
- Não leia `impl/` de outras linguagens.
- Não altere `spec/` nem o harness durante a implementação.
- Sem rede e sem bibliotecas de terceiros.
