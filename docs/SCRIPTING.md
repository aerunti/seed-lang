# Plano: Seed como linguagem de script (Linux, macOS, Windows)

Status: **Fases 0–3, `cwd`/`chdir`, `fs` mutável, `process`, timeout/kill,
sinais POSIX por grupo e o hardening do cache (symlink, LRU, métricas)
implementados** (2026-12-06). Faltam o runner em Seed e o release.
Objetivo: permitir que um arquivo `.sd` seja executado diretamente, com a
ergonomia de um `.sh`/`.py`, nos três alvos.

> **Objetivo final:** este plano é o pré-requisito para
> [SELF_HOSTED_TOOLCHAIN.md](SELF_HOSTED_TOOLCHAIN.md), onde C gera apenas o
> `seed0` e todo o toolchain (build, testes, release) passa a ser Seed, sem
> `.sh`/`.ps1`.

## 1. Escopo

Entra:

- executar um arquivo `.sd` avulso, sem `seed.toml`/projeto;
- `#!/usr/bin/env seed` em Linux/macOS;
- `sdrun`/associação de arquivo no Windows;
- argumentos, stdin/stdout/stderr, variáveis de ambiente, diretório atual e
  código de saída;
- imports relativos ao script e uso opcional de `seed-libs`;
- cache de compilação para não pagar o `seedc` a cada execução;
- testes de integração nos três sistemas.

Não entra (nesta trilha):

- interpretador/JIT ou REPL;
- sandbox de segurança ou permissões por script;
- assinatura de código de usuário (macOS/Windows) além do ad-hoc necessário;
- `eval` de string, macros ou reflexão;
- compatibilidade com a sintaxe de shell (pipes, `$VAR`, glob) dentro do fonte.
  O shell continua expandindo antes de chamar o script; pipes viram API de
  processo (Fase 3).

## 2. Estado medido

Estado original que bloqueava a trilha (2026-12-06):

| Item | Resultado |
|---|---|
| Linux `evolua` x86_64 | checkout merged em `/opt/sandbox/devtime/merged/seed-lang`, `.build/seedc`; commit `2544779` |
| macOS `macmini` arm64 | macOS 26.6.2, clang 21, `codesign`, git; **sem checkout** do repositório |
| Windows local | `.build/seedc.exe` pré-compilado; sem gcc/make/git no PATH; PowerShell |
| `seedc hello.sd` com `#!/usr/bin/env seed` | `line 1, column 1: expected 'fn'` |
| `seed run arquivo.sd` | imprime o `usage` (só aceita projeto) |
| `seed arquivo.sd` | compila (sem shebang) mas não executa |
| `args()` com 6 argumentos | retorna **4** |
| `read_line()` | documentado como ausente; `/dev/stdin` funciona só no Linux |
| `getenv`/`cwd`/`chdir` | ausentes (não estão no target ABI) |
| `mkdir`/`rm`/`rename`/`stat` | ausentes; só `read_dir`, `read_file`, `write_file` |
| processo externo (`sh`, `git`, pipes) | ausente; `spawn` é tarefa interna do Seed |

### 2.1 Entregue (2026-12-06)

| Item | Estado |
|---|---|
| shebang no lexer | `compiler/lexer.sd` pula a linha 1; diagnósticos mantêm a linha real |
| `args()` | sem cap fixo (cache dinâmico de descritores); POSIX e decodificador Windows; testado 0/6/70 e espaços |
| `seed run FILE.sd` | `tools/seed/seed_run.sd` no POSIX, também no dispatcher e no wrapper instalado |
| `seed FILE.sd` | executa pelo cache; `-o OUT` mantém a compilação |
| cache | `<cache>/seed/bin/scripts`, nome por conteúdo, índice `.meta`, hit por `stat`, `touch` sem recompilar, TTL ocioso, lock |
| `seed cache` | `stat` e `clean [--all]` |
| stdin | `read_line()` com LF/CRLF/EOF (string vazia no EOF) |
| stderr | `eprintln(string)` |
| ambiente | `env(name)` nos três alvos (envp no POSIX; `GetEnvironmentVariableW` no Windows) |
| testes | Linux 34/34 (`tests/scripting/run.sh`), Windows 26/26 (`seed_scripting_win`, binário compilado), macOS 34/34; corpus nativo 365/365 |
| caminhos | espaço, diretório Unicode (`dir ç/`), BOM+CRLF no fonte — cobertos pela suíte |
| cwd/chdir | `cwd() -> string` e `chdir(path) -> int` (0 ou negativo) nos três alvos; suíte cobre ida/volta e falha |
| fs mutável | `mkdir(path)`, `remove(path)` (arquivo ou diretório vazio), `rename(old,new)` e `stat(path)` (−1 ausente, 0 arquivo, 1 diretório, 2 outro) nos três |
| processo | `process_run(argv)`, `process_capture(argv)` e `process_status()` no Linux (fork/execve/pipe/wait4), no macOS arm64 (posix_spawn + file actions + waitpid) e no Windows (`CreateProcessA` + `CreatePipe` + `STARTUPINFOA`); o runner Windows cita só os argumentos que precisam |
| stdio de filho | `seed-libs/process`: `proc_spawn(argv, ref opts)` sobe argv em background com `cwd`, `env`, `unset` e arquivos de `stdin/stdout/stderr`; `proc_wait`/`proc_try_wait`/`proc_wait_timeout`/`proc_kill` esperam e sinalizam (Linux e macOS via FFI libc/libSystem; outros alvos retornam `Result.Err`). `proc_spawn_io(argv, ref in, ref out, ref err)` e `proc_pipeline(ref cmds)` seguem como formas Linux `/dev/fd` |
| timeout/kill | `process_run_timeout(argv, ms)` espera no máximo `ms`; no estouro mata o filho (SIGKILL/`TerminateProcess`) e retorna/registra 124 |
| sinais | POSIX: o filho herda o grupo, então Ctrl-C/SIGTERM do terminal atinge os dois; a suíte verifica SIGINT=130 e SIGTERM=143 e que o filho some. Windows: Ctrl-C do console é herdado; `TerminateProcess` é o primitivo de kill e está coberto pelo timeout |
| hardening do cache | symlink/junction recusado; teto `SEED_SCRIPT_MAX_BYTES` com LRU; `.stats` com hits/misses/compiles; `--clear-cache` |

Limitações atuais: o runner em Seed e o release dependem do restante da Fase
4/5. O modo script funciona no PowerShell 5.1; o modo projeto no Windows ainda
usa `ProcessStartInfo.ArgumentList` (pwsh 7). `process_run_timeout` usa polling
de 10 ms no POSIX e `WaitForSingleObject` no Windows. Sinais POSIX são os do
grupo/terminal; não há handler para `kill <pid-do-pai>` encaminhar ao filho.

## 3. Decisões de arquitetura

1. **Compilar e executar, não interpretar.** O `seedc` já gera um binário
   pequeno em dezenas de ms, e o binário compilado fica instalado no diretório
   de binários do Seed (§5.5): a execução seguinte é só `exec`, sem compilar.
   Não há ganho em escrever um interpretador.
2. **Shebang é resolvido no compilador.** O lexer ignora a primeira linha se
   ela começa com `#!`, preservando a numeração das linhas seguintes. Isso é
   melhor que copiar o fonte para um temporário (quebraria imports relativos e
   deslocaria diagnósticos).
3. **Um único ponto de entrada: `seed run <arquivo.sd> [args...]`.**
   - `seed run` com diretório continua sendo o comando de projeto;
   - com arquivo `.sd`, entra no modo script;
   - `seed <arquivo.sd>` (sem `-o`) e sem `seed.toml` detecta shebang e chama o
     modo script, preservando o comportamento antigo de compilação quando há
     `-o` ou quando o arquivo é um projeto.
4. **Shim separado para shebang portátil.**
   - `#!/usr/bin/env seed` funciona se `seed` implementar o modo script;
   - `#!/usr/bin/env seed-sh` com um shim `exec seed run "$@"` evita depender de
     `env -S` (não portátil entre GNU/BSD).
5. **Cache de binários no diretório `bin` do Seed.** A primeira execução compila
   e **instala** o binário em `<seed-bin>/scripts/`; as seguintes fazem `exec`
   direto nele. Só há recompilação quando o conteúdo muda — fonte, closure de
   imports, compilador, alvo ou flags — nunca a cada execução. Um TTL de
   ociosidade (24 h por padrão) coleta binários não usados. Layout, índice,
   invalidação e concorrência em §5.5.
6. **POSIX usa `exec`.** Preserva stdin/stdout/stderr, sinais e exit code sem
   processo intermediário. Windows usa `Start-Process`/`&` com forwarding
   explícito de código de saída e quoting.
7. **Std em camadas.** O mínimo de runtime (argv completo, `envp`, fd 0,
   `eprint`) fica no compilador/runtime; as APIs de processo e filesystem
   mutável viram `seed-libs/os`, `seed-libs/process`, `seed-libs/fs`.
8. **Scripts não exigem projeto.** Sem `seed.toml` e sem `seed.lock`; imports
   resolvem relativos ao arquivo. Se houver `seed.toml` ao lado, ele é usado
   para dependências; caso contrário, só imports relativos e `seed-libs` via
   caminho explícito.

## 4. Requisitos por sistema

| Requisito | Linux | macOS | Windows |
|---|---|---|---|
| `./script.sd` com shebang | `exec` | `exec` + codesign ad-hoc | não se aplica |
| Atalho sem shebang | `seed run script.sd` | idem | `sdrun script.sd` / associação |
| Alvo do compilador | `seedc` nativo | `seedc` arm64 (ou x86-64) | `seedc ... windows` |
| Binário de script | ELF | Mach-O assinado | PE `.exe` |
| Cache de binários | `<cache>/seed/bin` (XDG) | `<cache>/seed/bin` (XDG) | `%LOCALAPPDATA%\Seed\bin` |
| Stdin/stdout/stderr | fd 0/1/2 | idem | handles do console |
| Sinais | grupo/terminal (`130`/`143`) | grupo/terminal (`130`/`143`) | console events; kill via `TerminateProcess` |
| Caminhos com espaço/Unicode | testar | testar | testar + quoting |
| CRLF/BOM | aceitar | aceitar | aceitar |

## 5. Componentes e mudanças

### 5.1 Compilador

- `lexer` (self-hosted): pular a linha 1 se começar com `#!`.
  Adicionar teste positivo e um negativo de diagnóstico com linha correta.
- Runtime/argv: o layout fixo de 4 ponteiros foi substituído por um limite
  documentado de 64 ponteiros (`compiler/compile_driver.sd`, comentário
  "64 argv element pointers (512 B)") com todo o `argv` copiado. Teste com
  0, 1, 8 e 64 argumentos.
- `main -> int`: já funciona; manter como exit code do script.
- `seedc --check`/diagnósticos: linha do shebang não desloca as linhas.

### 5.2 Runtime/std mínimo

- `read_line() -> string` (fd 0, buffered; LF/CRLF; vazio no EOF) e
  `stdin_read_all()` se necessário; Linux/macOS/Windows.
- `env(name) -> string` (vazio se ausente): `envp` no POSIX e
  `GetEnvironmentVariableW` + `WideCharToMultiByte` no Windows.
- `eprintln(string)`: fd 2 direto, sem o caminho de erro do stdout.
- `cwd() -> string`/`chdir(path) -> int` (0 ou negativo): implementado nos três
  (syscall no Linux, libSystem no macOS, Win32 no Windows).
- `mkdir`/`remove`/`rename`/`stat`: implementados nos três; `remove` tenta
  arquivo e depois diretório vazio, `stat` devolve o tipo.
- Opcional: `pid`, `isatty`.

### 5.3 Bibliotecas

- `seed-libs/os`: env, cwd/chdir, pid, exit helpers.
- `seed-libs/fs`: `mkdir`/`mkdir_all`, `remove`, `rename`, `stat`/`exists`,
  `read_link`; target-specific (syscall no Linux/macOS, Win32 no Windows).
- `seed-libs/process`: `run(argv) -> int`, `capture(argv) -> {code,out,err}`,
  `spawn` de processo em background com env/cwd/stdio e wait/kill (POSIX via
  FFI libc/libSystem) e `proc_spawn_io`/`proc_pipeline`; timeout/kill.
- `seed-libs/shell`: conveniências (`which`, `quote`, `basename`, `dirname`,
  `glob`) — opcional.

### 5.4 Toolchain

- `tools/seed/seed_project.sd`: subcomando `run` aceita
  arquivo `.sd`; configura cache, compila com o alvo correto, executa.
- `tools/seed/seed_run.sd`: implementação do modo script (POSIX e
  Windows, como binário compilado), reutilizável por `seed` e `sdrun`.
- `tools/seed/seed_wrapper.sd` (Windows, binário compilado) e wrapper POSIX:\n  encaminhar `run` e o modo arquivo.
- `tools/seed_install.*`: instalar `seed-sh`/`sdrun` e o runtime de script.
- `seed new` continua criando projeto; **novo** `seed script FILE.sd` (ou
  template mínimo) é opcional.
- Windows: `sdrun.cmd`/`seed.cmd`, associação `.sd` (documentada; não forçada
  pelo instalador), quoting de args, `.exe`.

### 5.5 Cache de binários

Layout padrão (tudo sobreponível por `SEED_BIN`):

```
<seed-bin>/scripts/
  hello-9f2a1c3d8e4b[.exe]        binário instalado (endereçado por conteúdo)
  index/<sha256(realpath)>.meta   metadados da fonte (key=value)
  <pathhash>.lock                 lock transitório de compilação (mkdir atômico)
  .gc                             marcador da última coleta
```

Local (implementado; `SEED_BIN` sobrepõe):

- Linux/macOS: `${XDG_CACHE_HOME:-$HOME/.cache}/seed/bin`
- Windows: `%LOCALAPPDATA%\Seed\bin`

Regras:

- **Instalação**: compila em `scripts/.tmp-<pid>` e instala com `rename`/`mv`
  atômico no mesmo diretório; nunca executa um binário parcial.
- **Chave**: `<basename>-<hash12>` sobre o conteúdo da fonte, closure de
  imports, identidade do compilador (tamanho+mtime), alvo e flags. Conteúdo
  igual ⇒ mesma entrada (dedup); editar cria uma entrada nova e a antiga fica
  para o TTL.
- **Índice**: `source, size, mtime, hash, binary, compiler, target, flags,
  created, last_used`.
- **Decisão de recompilar**:
  1. índice ausente ou binário ausente → compila;
  2. `size` + `mtime` iguais e compilador/alvo/flags iguais → `exec`
     (caminho rápido: sem hashear);
  3. `stat` mudou → hash do conteúdo; igual → atualiza `mtime`/`last_used` e
     executa **sem recompilar**;
  4. hash diferente → compila, instala e atualiza o índice.
- **TTL**: **ociosidade** de 24 h desde `last_used`, não desde a criação — um
  script usado todo dia nunca recompila. `SEED_SCRIPT_TTL` em segundos; `0`
  desativa a expiração. A coleta TTL é oportunista (no máximo 1×/h, marcador
  `.gc`). O teto `SEED_SCRIPT_MAX_BYTES` (padrão 512 MB) roda em toda execução e
  despeja entradas por LRU, preservando o binário que está sendo executado.
- **Concorrência**: lock por fonte via `mkdir` atômico; dois `seed run`
  simultâneos compilam no máximo uma vez.
- **Invalidação**: conteúdo da fonte e imports, identidade do compilador,
  alvo e flags. `mtime` sozinho (touch, checkout, rsync) não invalida.
- **Segurança**: diretório 0700, binários 0755; o hash é a fonte de verdade.
  `SEED_BIN`, `scripts/`, `index/` e o binário de destino são recusados se forem
  symlink (ou junction no Windows), antes de qualquer leitura/execução.
- **macOS**: `codesign --force --sign -` no temporário antes do rename
  (implementado no runner, a validar no `macmini`).
- **Inspeção/limpeza**: `seed cache stat` (scripts, bytes, teto, TTL, hits,
  misses, compiles), `seed cache clean [--all]`, `seed run --clear-cache`;
  `--no-cache`/`SEED_SCRIPT_CACHE=0` para depuração.

## 6. Fases

### Fase 0 — Linux: modo script mínimo — **feito**

Entregáveis:

1. lexer aceita shebang;
2. `seed run arquivo.sd [args]` compila e executa;
3. `args()` completo (sem cap fixo);
4. `read_line()`/`env()`/`eprintln` mínimos;
5. shebang `#!/usr/bin/env seed` validado;
6. testes: `tests/scripting/` (21 checks no Linux).

Aceite: `./hello.sd`, `seed run hello.sd a b`, stdin e exit code funcionam em
`evolua`; `make test-native` continua 365/365 — **verificado**.

### Fase 1 — Linux: cache e ergonomia — **feito (exceto `seed-sh`)**

Entregáveis:

1. cache de binários em `<seed-bin>/scripts` (§5.5): índice, instalação
   atômica, TTL de ociosidade de 24 h, GC, `--no-cache`,
   `seed cache stat/clean` — **feito**;
2. detecção de shebang no dispatcher (`seed run` e `seed FILE.sd`) —
   **feito**; o shim `seed-sh` não é necessário porque `env seed` já funciona;
3. imports relativos; `seed-libs` opcional ainda não tem busca automática;
4. diagnóstico de erro com linha correta — **feito**;
5. testes de cache, concorrência e path com espaço/CRLF — **feito**.

Aceite: a 2ª execução não invoca o compilador nem hasheia; `touch`/checkout sem
mudança de conteúdo não recompila; editar recompila; o TTL coleta entradas
ociosas; duas execuções simultâneas compilam no máximo uma vez — **verificado**
(21/21).

### Fase 2 — macOS arm64 — **feito**

Entregáveis:

1. `make toolchain CC=clang` no arm64 gera `seed0` (C) e um `seedc` **Mach-O
   arm64 nativo** (backend `macos-arm64`), além de `seedc-self`;
2. modo script + cache no macOS — **feito**;
3. assinatura ad-hoc (`codesign -s -`) do `seedc` e de cada binário de script;
4. shebang/`exec`; paths com espaço; `${XDG_CACHE_HOME:-$HOME/.cache}/seed/bin`;
5. testes no `macmini`: 21/21.

Aceite: `./hello.sd`, `seed run` e o self-host (`seedc-self`) no `macmini` —
**verificado**. O `env()` do arm64 também foi corrigido: o bloco sintético de
argv passou a copiar o `envp` do registrador de entrada.

### Fase 3 — Windows — **feito (script mode)**

Entregáveis:

1. `seedc ... windows` validado (PE) — **feito**;
2. modo script em `tools/seed/seed_run.sd` (binário único POSIX/Windows), com
   `tools/seed/seed_project.sd` e `tools/seed/seed_wrapper.sd` despachando para ele —
   **feito** (PowerShell 5.1 e pwsh 7);
3. cache em `%LOCALAPPDATA%\Seed\bin`; `.exe`; quoting de args com espaços —
   **feito**;
4. stdin/out/err e exit code — **feito** (`read_line`, `eprintln`);
5. `sdrun.cmd` instalado; associação `.sd` documentada (não forçada) —
   **feito**;
6. testes no Windows local — **21/21**.

Aceite: `sdrun hello.sd`, `seed run`, args, stdin, exit code e cache; paths
com espaço e BOM/CRLF; `env` via Win32 — **verificado**.

### Fase 4 — Paridade de script (`process`, `fs`, `os`) — **parcial**

Entregáveis:

1. `process run/capture` — **feito nos três** (`process_run`/
   `process_capture`/`process_status`; macOS usa `posix_spawn`/file actions,
   Windows usa `CreateProcessA`/`CreatePipe`/`STARTUPINFOA`);
2. `fs` mutável (`mkdir`, `remove`, `rename`, `stat`) — **feito**;
3. `env`/`cwd`/`chdir`/`pid` — `env`, `cwd` e `chdir` **feitos**;
4. timeout/kill — **feito** (`process_run_timeout`); sinais POSIX por grupo —
   **feito** (SIGINT/SIGTERM, status 130/143); Windows usa console events e
   `TerminateProcess`;
5. testes de integração (um script que chama `git`, lê env, cria/remove dir).

Aceite: scripts de automação reais (ex.: processar arquivos, chamar um comando,
ler stdin em pipeline) nos três alvos.

### Fase 5 — Hardening e release

Entregáveis:

1. segurança do cache (symlink, permissões, corrida) — **feito**: recusa de
   symlink/junction, 0700/0755, lock e rename atômico;
2. docs `docs/SCRIPTING.md`, `seed run --help`, exemplos;
3. CHANGELOG e release notes;
4. `make gates`/`make libs` + matriz completa;
5. tag assinada.

Aceite: critérios da seção 9.

## 7. Matriz de testes

Casos mínimos (rodar em cada SO com adaptação):

1. `hello.sd` com shebang: `./hello.sd` (Linux/macOS), `sdrun hello.sd` (Windows).
2. `args.sd`: 0, 1, 8 argumentos; argumento com espaço/aspas/Unicode.
3. `stdin.sd`: lê linha(s) via `read_line`; EOF; stdin vazio.
4. `env.sd`: lê `HOME`/`PATH`; variável ausente.
5. `cwd.sd`: imprime cwd; `chdir` e lê arquivo relativo — **coberto** (ida,
   volta e falha).
6. `exit.sd`: retorna 0/1/7; shell vê o código.
7. `import.sd`: import relativo; import de `seed-libs`; ordem.
8. `error.sd`: erro na linha 3 continua linha 3 com shebang.
9. `cache.sd`: 1ª execução compila e instala em `<seed-bin>/scripts`; a 2ª só
   executa; `touch` sem mudança não recompila; editar recompila; TTL de 24 h
   coleta; `--no-cache`; duas execuções concorrentes compilam uma vez.
10. `space.sd`: diretório com espaço; CRLF/BOM.
11. `process.sd` (Linux/macOS): `process_capture` de `printf`, exit code de
    `sh -c exit 7`, binário inexistente (127 no Linux via exec no filho, −1 no
    macOS via `posix_spawn`); `process_status` reflete o último.
    `process_win.sd` cobre o mesmo no Windows via `cmd.exe /c`.
    `timeout.sd`/`timeout_win.sd` provam `rc=124` e retorno rápido.
12. `fs.sd`: mkdir/rename/remove/stat — **coberto** nos três (arquivo,
    diretório e ausente).
13. `signals.sd`: SIGINT/SIGTERM no grupo matam pai (130/143) e filho —
    **coberto** no Linux/macOS; Windows documentado por console/`TerminateProcess`.
14. Windows: sem shebang; `.exe`; path com `\`; console.

Comandos por alvo:

```sh
# Linux (evolua)
ssh evolua 'cd ~/seed-impl && make toolchain && make test-native'
ssh evolua 'cd ~/seed-impl && SEEDC_BIN=$PWD/.build/seedc bash tests/scripting/run.sh'

# macOS (macmini) — após preparar o checkout
ssh macmini 'cd ~/seed-lang-impl && make toolchain CC=clang'
ssh macmini 'cd ~/seed-lang-impl && SEEDC_BIN=$PWD/.build/seedc bash tests/scripting/run.sh'

# Windows (local)
$env:SEEDC_BIN = "$PWD\.build\seedc.exe"
.build\seed_scripting_win.exe
```

## 8. Preparação dos ambientes

### Linux — `evolua` (pronto)

- Checkout de implementação: `~/seed-impl` (clone do GitHub, commit da branch).
- `.build/seedc` construído por `make toolchain` (cc → seed0 → seedc).
- Instalador validado em `/tmp/p3` (`tools/seed/seed_install.sd`).
- `tests/scripting/run.sh`: 21 checks verdes; `make test-native`: 365/365.

### macOS — `macmini`

- arm64, macOS 26.6.2; clang 21; git; `codesign`; GitHub acessível.
- Preparar:
  ```sh
  ssh macmini 'git clone https://github.com/aerunti/seed-lang.git ~/seed-lang-impl'
  ssh macmini 'cd ~/seed-lang-impl && make toolchain CC=clang'
  ```
- Rodar `tests/scripting/run.sh` e, se aplicável, `make macos-arm64-gates`.
- Assinar binários temporários com `codesign --force --sign -` (o runner já faz).
- Cache: `${XDG_CACHE_HOME:-$HOME/.cache}/seed/bin`.

### Windows — local

- `.build/seedc.exe` pré-compilado **não** corresponde à `main` atual (checker
  WIP); use o `seedc.exe` cross-compilado no Linux ou reconstrua o stage0.
- Modo script validado com o binário compilado `seed_scripting_win`
  (20/20); o modo projeto ainda requer pwsh 7 (`ArgumentList`).
- Cache: `%LOCALAPPDATA%\Seed\bin`; `env` fail-closed.

## 9. Critérios de conclusão (release)

1. `./script.sd` com shebang funciona em Linux e macOS; `sdrun` funciona no
   Windows.
2. `args()` sem cap fixo (limitado pelo SO); 0/1/8/70 testados.
3. stdin, env, cwd, stdout/stderr e exit code funcionam nos três.
4. Imports relativos e `seed-libs` opcional funcionam; erros apontam a linha
   correta com shebang.
5. Cache de binários correto: 2ª execução não compila nem hasheia; mudança de
   conteúdo invalida, `touch` não; TTL de 24 h e GC; concorrência compila uma
   vez.
6. `make test-native` (365), `make libs`, `make docs` e os gates macOS
   continuam verdes; nenhum artefato de script é commitado.
7. Segurança do cache revisada (0700, symlink, atomicidade); scripts não
   elevam privilégios.
8. Documentação (`docs/SCRIPTING.md`), help e exemplos publicados; tag
   assinada com o checklist de release.

## 10. Riscos e mitigação

| Risco | Mitigação |
|---|---|
| Cache envenenado/symlink | diretório 0700, hash de conteúdo, `O_EXCL`/rename atômico, recusa de symlink |
| `exec`/args quoting no Windows | testes com espaços, aspas, Unicode; usar `ProcessStartInfo.ArgumentList` |
| Assinatura macOS | ad-hoc `codesign` no artefato do cache; testar imagem limpa |
| `#!` desloca linhas | pular no lexer sem consumir a quebra; teste de diagnóstico |
| argv limitado/regressão | teste 0/1/8/64 e corpus existente |
| processo portátil | Linux/macOS (POSIX) e Windows (`CreateProcessA` + pipe) cobertos pela suíte; quoting mínimo no Windows |
| CRLF/BOM em scripts | normalizar no runner/lexer; testes |
| compilação a cada execução | binário instalado em `<seed-bin>/scripts` com índice por conteúdo, TTL e métricas hit/miss |
| scripts inseguros | documentar que Seed não é sandbox; permissões do arquivo e do cache |
| divergência entre `seed run` de projeto e de arquivo | detecção explícita: diretório vs `.sd`; `--` para args |

## 11. Ordem de execução (atualizada)

Feito:

1. skip de shebang no lexer + teste;
2. argv de 64 elementos (POSIX e Windows) + testes de 0/6/64;
3. `read_line`/`env` (POSIX)/`eprintln` no runtime;
4. `seed run FILE.sd` com cache, `seed FILE.sd`, `seed cache`;
5. testes `tests/scripting/` no Linux (21/21) e Windows (20/20);
6. corpus nativo 365/365 no Linux.

Próximo:

7. rodar a suíte no `macmini` e validar `codesign`/cache no macOS;
8. `env` no Windows (`GetEnvironmentStringsW`);
9. processo externo e `fs` mutável (Fase 4) para portar o runner para Seed.

## 12. Não objetivos

- Substituir Bash para pipelines complexos antes da Fase 4.
- Interpretar sintaxe de shell (`$VAR`, `|`, `*`) no fonte Seed.
- Garantir sandbox/limites de recursos por script.
- Compatibilidade binária de cache entre versões do compilador.
