# Plano: Seed como linguagem de script (Linux, macOS, Windows)

Status: plano de engenharia (2026-12-06). Não implementado ainda.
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

## 2. Estado atual medido (2026-12-06)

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
| Windows `seedc hello.sd out.exe windows` | PE válido (196 KB), executa |
| macOS arm64 | backend `compiler/macos_arm64.sd`; binários precisam de assinatura ad-hoc (`codesign -s -`) |

## 3. Decisões de arquitetura

1. **Compilar e executar, não interpretar.** O `seedc` já gera um binário
   pequeno em dezenas de ms; um cache resolve o custo de inicialização. Não há
   ganho em escrever um interpretador.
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
5. **Cache por conteúdo.** Chave = hash do compilador + hash do fonte + closure
   de imports + alvo + flags. Diretório por usuário, permissões 0700, escrita
   atômica e lock. `--no-cache`/`SEED_SCRIPT_CACHE=0` para depuração.
   - Linux/macOS: `${XDG_CACHE_HOME:-$HOME/.cache}/seed/scripts/<key>/`
   - Windows: `%LOCALAPPDATA%\seed\scripts\<key>\`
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
| Cache | XDG | XDG/`~/Library/Caches` | `LOCALAPPDATA` |
| Stdin/stdout/stderr | fd 0/1/2 | idem | handles do console |
| Sinais | `exec` propaga | `exec` propaga | console control events (fase 3) |
| Caminhos com espaço/Unicode | testar | testar | testar + quoting |
| CRLF/BOM | aceitar | aceitar | aceitar |

## 5. Componentes e mudanças

### 5.1 Compilador

- `lexer` (self-hosted): pular a linha 1 se começar com `#!`.
  Adicionar teste positivo e um negativo de diagnóstico com linha correta.
- Runtime/argv: substituir o layout fixo de 4 ponteiros
  (`compiler/checker.sd`, comentário “4 argv element pointers”) por um limite
  documentado (proposta: 64) e copiar todo o `argv`. Teste com 0, 1, 8 e 64
  argumentos.
- `main -> int`: já funciona; manter como exit code do script.
- `seedc --check`/diagnósticos: linha do shebang não desloca as linhas.

### 5.2 Runtime/std mínimo

- `read_line() -> Option[string]` e/ou `stdin_read_all() -> string` (fd 0),
  buffered; Linux/macOS/Windows.
- `env(name) -> Option[string]` e `env_all() -> List[string]`; capturar `envp`
  no startup (Linux/macOS) e `GetEnvironmentVariable` no Windows.
- `eprint`/`eprintln` seguros (reaproveitar `io_eprint`).
- `cwd() -> string`/`chdir(path) -> Result[...]` (lib `os`).
- Opcional: `pid`, `isatty`.

### 5.3 Bibliotecas

- `seed-libs/os`: env, cwd/chdir, pid, exit helpers.
- `seed-libs/fs`: `mkdir`/`mkdir_all`, `remove`, `rename`, `stat`/`exists`,
  `read_link`; target-specific (syscall no Linux/macOS, Win32 no Windows).
- `seed-libs/process`: `run(argv) -> int`, `capture(argv) -> {code,out,err}`,
  `spawn` de processo, pipes; POSIX `fork+exec`/`posix_spawn`, Windows
  `CreateProcess`; timeout/kill.
- `seed-libs/shell`: conveniências (`which`, `quote`, `basename`, `dirname`,
  `glob`) — opcional.

### 5.4 Toolchain

- `tools/seed_project.sh`/`.ps1`: subcomando `run` aceita arquivo `.sd`;
  configura cache, compila com o alvo correto, executa.
- `tools/seed_run.sh`/`.ps1` (ou funções no dispatcher): implementação do modo
  script, reutilizável por `seed` e `sdrun`.
- `tools/seed_wrapper.ps1`/wrapper POSIX: encaminhar `run` e o modo arquivo.
- `tools/seed_install.*`: instalar `seed-sh`/`sdrun` e o runtime de script.
- `seed new` continua criando projeto; **novo** `seed script FILE.sd` (ou
  template mínimo) é opcional.
- Windows: `sdrun.cmd`/`seed.cmd`, associação `.sd` (documentada; não forçada
  pelo instalador), quoting de args, `.exe`.

### 5.5 Cache

- Chave e layout acima; lock (`flock`/`LockFileEx`), escrita atômica, 0700.
- Invalidação: mudança de fonte/import/compilador/alvo/flags.
- Limpeza: `seed run --clear-cache` ou `seed cache clean`.
- Métricas: hit/miss, tempo de compilação vs execução.

## 6. Fases

### Fase 0 — Linux: modo script mínimo

Entregáveis:

1. lexer aceita shebang;
2. `seed run arquivo.sd [args]` compila e executa (sem cache ainda);
3. `args()` completo;
4. `read_line()`/`env()`/`eprint` mínimos;
5. shebang `#!/usr/bin/env seed` validado;
6. testes: `tests/scripting/` com 10 scripts.

Aceite: `./hello.sd`, `seed run hello.sd a b`, stdin e exit code funcionam em
`evolua`; `make test-native` continua 365/365.

### Fase 1 — Linux: cache e ergonomia

Entregáveis:

1. cache por hash, hit/miss, `--no-cache`;
2. `seed-sh` e detecção de shebang no dispatcher;
3. imports relativos e `seed-libs` opcional;
4. diagnóstico de erro com linha correta;
5. testes de cache, concorrência e path com espaço/Unicode/CRLF.

Aceite: segunda execução não compila; cache invalida ao editar; testes de
corrida passam.

### Fase 2 — macOS arm64

Entregáveis:

1. checkout/build no `macmini` (`make toolchain`, `make macos-arm64-gates`);
2. modo script + cache no macOS;
3. assinatura ad-hoc do binário em cache (`codesign -s -`), ou usar o emissor
   assinado do backend;
4. shebang/`exec`; paths com espaço; XDG/`~/Library/Caches`;
5. testes no `macmini` (scripts, cache, exit, stdin).

Aceite: `./hello.sd` e `seed run` no `macmini`; `macos-arm64-gates` verde.

### Fase 3 — Windows

Entregáveis:

1. `seedc ... windows` validado (PE);
2. `sdrun.cmd`/`seed.cmd` e modo script no `seed_wrapper.ps1`;
3. cache em `%LOCALAPPDATA%`; `.exe`; quoting de args com espaços/aspas;
4. stdin/out/err e exit code;
5. associação `.sd` documentada (opcional no instalador);
6. testes no Windows local.

Aceite: `sdrun hello.sd`, args, stdin, exit code e cache; paths com espaço;
sem shebang.

### Fase 4 — Paridade de script (`process`, `fs`, `os`)

Entregáveis:

1. `process run/capture/spawn` nos três SOs (ou fail-closed documentado);
2. `fs` mutável (`mkdir`, `remove`, `rename`, `stat`);
3. `env`/`cwd`/`chdir`/`pid`;
4. timeout/kill, sinais básicos;
5. testes de integração (um script que chama `git`, lê env, cria/remove dir).

Aceite: scripts de automação reais (ex.: processar arquivos, chamar um comando,
ler stdin em pipeline) nos três alvos.

### Fase 5 — Hardening e release

Entregáveis:

1. segurança do cache (symlink, permissões, corrida);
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
5. `cwd.sd`: imprime cwd; `chdir` e lê arquivo relativo.
6. `exit.sd`: retorna 0/1/7; shell vê o código.
7. `import.sd`: import relativo; import de `seed-libs`; ordem.
8. `error.sd`: erro na linha 3 continua linha 3 com shebang.
9. `cache.sd`: 1ª execução compila, 2ª hit, editar invalida.
10. `space.sd`: diretório com espaço/Unicode; CRLF/BOM.
11. `process.sd`: `process capture("printf", ...)`; exit code; stderr.
12. `fs.sd`: mkdir/rename/remove/stat.
13. `signal.sd` (fase 3+): Ctrl-C/SIGTERM propaga.
14. Windows: sem shebang; `.exe`; path com `\`; console.

Comandos por alvo:

```sh
# Linux (evolua)
ssh evolua 'cd /opt/sandbox/devtime/merged/seed-lang && make toolchain && make test-native'
ssh evolua 'cd /opt/sandbox/devtime/merged/seed-lang && bash tests/scripting/run.sh'

# macOS (macmini) — após preparar o checkout
ssh macmini 'cd ~/seed-lang && make toolchain CC=clang && make macos-arm64-gates'
ssh macmini 'cd ~/seed-lang && bash tests/scripting/run.sh'

# Windows (local)
& .build\seedc.exe tests\scripting\hello.sd out.exe windows
& .\tools\sdrun.cmd tests\scripting\hello.sd
```

## 8. Preparação dos ambientes

### Linux — `evolua` (pronto)

- Checkout merged: `/opt/sandbox/devtime/merged/seed-lang` (commit `2544779`).
- `.build/seedc` existe; `make toolchain` reproduz.
- Instalador testado em `/tmp/seedprefix2`.
- Ação: criar `tests/scripting/`, rodar a matriz, manter os gates.

### macOS — `macmini` (preparar)

- arm64, macOS 26.6.2; clang 21; git; `codesign`; GitHub acessível.
- Não há checkout. Preparar:
  ```sh
  ssh macmini 'git clone https://github.com/aerunti/seed-lang.git ~/seed-lang'
  ssh macmini 'git clone https://github.com/aerunti/seed-libs.git ~/seed-libs'
  ssh macmini 'cd ~/seed-lang && make toolchain CC=clang'
  ```
  (Alternativa offline: `git archive` + `scp`.)
- Validar `make macos-arm64-gates` e `make macos-arm64-libs` antes do modo
  script.
- Assinar binários temporários com `codesign --force --sign -`.
- Paths: `~/Library/Caches/seed/scripts` ou `$XDG_CACHE_HOME`.

### Windows — local (parcial)

- `.build/seedc.exe` pré-compilado; **não** há gcc/make no PATH.
- Compilar com `seedc ... windows` (validado: PE 196 KB executável).
- Usar `seed_project.ps1`/`seed_wrapper.ps1` (PowerShell 7); o `seedc.exe`
  atual parece um build recente; registrar hash/commit no relatório.
- Se for necessário reconstruir: instalar MSVC Build Tools ou MinGW (fora do
  escopo imediato).
- Cache: `%LOCALAPPDATA%\seed\scripts`; quoting/console; sem `exec`.

## 9. Critérios de conclusão (release)

1. `./script.sd` com shebang funciona em Linux e macOS; `sdrun` funciona no
   Windows.
2. `args()` aceita pelo menos 64 argumentos; 0/1/8/64 testados.
3. stdin, env, cwd, stdout/stderr e exit code funcionam nos três.
4. Imports relativos e `seed-libs` opcional funcionam; erros apontam a linha
   correta com shebang.
5. Cache hit/invalidação/concorrência corretos; sem recompilação na 2ª
   execução.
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
| processo portátil | começar Linux/macOS (POSIX), Windows fail-closed até `CreateProcess` |
| CRLF/BOM em scripts | normalizar no runner/lexer; testes |
| compilação a cada execução | cache por hash; métricas hit/miss |
| scripts inseguros | documentar que Seed não é sandbox; permissões do arquivo e do cache |
| divergência entre `seed run` de projeto e de arquivo | detecção explícita: diretório vs `.sd`; `--` para args |

## 11. Ordem de execução imediata (Fase 0)

1. Adicionar skip de shebang no lexer + teste.
2. Aumentar o layout de argv + teste de 8 args.
3. `read_line`/`env` mínimos no runtime.
4. Implementar `seed run FILE.sd` sem cache (compila em temp, executa).
5. `seed-sh` e detecção de shebang no dispatcher.
6. `tests/scripting/` com hello/args/stdin/env/exit/import/error.
7. Rodar em `evolua` e corrigir; depois preparar `macmini`.

## 12. Não objetivos

- Substituir Bash para pipelines complexos antes da Fase 4.
- Interpretar sintaxe de shell (`$VAR`, `|`, `*`) no fonte Seed.
- Garantir sandbox/limites de recursos por script.
- Compatibilidade binária de cache entre versões do compilador.
