# Plano: toolchain auto-hospedado (C só para o `seed0`, depois Seed)

Status: **pré-requisito entregue** (2026-12-06). `seed run FILE.sd`,
`seed FILE.sd` e o cache de binários funcionam em Linux, macOS arm64 e Windows;
`tests/scripting` está verde nos três. A migração dos scripts começa na Fase 1
abaixo — `seed_project` já é Seed no POSIX; o `.ps1` é o próximo alvo Windows.
Depende de [SCRIPTING.md](SCRIPTING.md): executar Seed como script era o
pré-requisito.
Objetivo final: **nenhum `.sh`, `.ps1` ou `.py` no toolchain**. C apenas para
gerar o `seed0`; a partir dele, compilador, ferramentas, build, testes e release
são Seed.

## 1. Contrato de bootstrap

```
cc + bootstrap/*.c  ->  seed0            (C, única etapa não-Seed)
seed0 compiler/seedc.sd  ->  seedc       (Seed)
seedc tools/seed/*.sd  ->  seed, seed-build, seed-test, seed-release  (Seed)
seedc script.sd  ->  binário do usuário  (runtime de script)
```

Regras:

- `bootstrap/` e o compilador C (`cc`/`clang`/MSVC) são a **única** dependência
  de linguagem para o cold start.
- O cold path não depende de `.sh`: `seed0` interpreta
  `tools/seed/seedbuild.sd`, que orquestra `cc -> seed0 -> seedc` e o cache; o
  Makefile usa essa invocação direta.
- Depois de `seedc`, todo o tooling do repositório é Seed.
- Ferramentas **externas** continuam permitidas como subprocessos (cc, git,
  openssl, codesign, tar, gh, objdump, ...). O que desaparece é a **orquestração
  em shell/PowerShell**, não o compilador C nem utilitários do sistema.
- O `Makefile` pode permanecer como dispatcher fino ou ser substituído por
  `seed build`; isso é uma fase separada (Fase 7), não um requisito para
  remover `.sh`/`.ps1`.

> Se “Seed apenas” significar também zero ferramentas externas, isso exigiria
> reimplementar git, tar/zip, TLS, assinatura e leitura de ELF/Mach-O/PE. Está
> fora do escopo; o contrato acima é o que torna o objetivo viável.

## 2. Inventário atual (2026-12-06)

| Repositório | Arquivos `.sh`/`.ps1` | Linhas |
|---|---:|---:|
| `seed-lang` | 94 | 18.719 |
| `seed-libs` | 25 | 2.800 |
| **Total** | **119** | **21.519** |

Arquivos `.py` versionados: **2** (285 linhas), ambos auxiliares opcionais:

- `seed-lang/tools/win64_dis.py` (204 linhas): decodificador x86-64 mínimo para
  auditar as codificações Windows geradas pelo Seed; só `sys`/`struct`.
  Referenciado apenas em `REBUILD_ROADMAP.md`/`REQUIREMENTS.md` como helper
  opcional, não como gate.
- `seed-libs/crypto/tests/ghash_clmul_model.py` (81 linhas): modelo de
  referência do GHASH/CLMUL (aritmética de 128 bits) para validar a
  representação antes do lowering x86; só `random`. Não é chamado por nenhum
  script do repositório.

Além disso, **Python inline** aparece em **23 scripts**: 6 no `seed-lang`
(15 linhas de comando; `tests/seedc_net.sh` sozinho tem 7, e
`tests/compiler/nodeps.sh` só *verifica* que Python não está no PATH) e 17 no
`seed-libs` (38 linhas), concentrado em:

- peers/servidores de teste HTTP/TLS/UDP/DNS (`tests/seedc_net.sh`,
  `tests/macos_arm64_tls.sh`, `tests/macos_x86_64_corpus.sh`,
  `seed-libs/http/tests/*`, `net/tests/net_dns_wire.sh`,
  `tls/tests/tls_interop.sh`);
- alocação de portas e geração de certificados;
- geração de input do harness (`tests/devtime/harness/perf.sh`).

Política: o Python **inline** sai junto com os `.sh`/`.ps1` que o contêm. Os
dois `.py` versionados são portados para Seed. Peers de interop podem usar
`openssl s_server`/`s_client` e servidores Seed; se algum peer Python continuar
necessário como oráculo independente, ele vira dependência **externa opcional**
documentada, não script versionado.

Distribuição atual no `seed-lang` (`.sh`/`.ps1`): 79 em `tests/` (inclui
`tests/compiler/`, `tests/bootstrap/`, `tests/devtime/` e `tests/pilots/`), 11 em
`tools/`, 4 em `site/`. Os maiores: `windows_corpus.ps1` (94 KB),
`seed_project.ps1` (46 KB), `seedc_net.sh` (30 KB),
`tests/compiler/run.sh` (27 KB), `tests/seeddeps.sh` (26 KB).

### 2.1 Migrados (diferencial)

| Antes | Agora | Evidência |
|---|---|---|
| `tools/concept_budget.sh` | `tests/gates/concept_budget.sd` | stdout/stderr/exit idênticos ao shell no Linux (sucesso e over-budget); mesmo stdout no macOS arm64 e Windows; `make budget` chama o Seed |
| `tools/surface_audit.sh` | `tests/gates/surface_audit.sd` | stdout/stderr/exit idênticos no Linux (com/sem `SEED_LIBS`, `--strict`); Windows idêntico; macOS igual exceto o padding do `wc -l` do shell; `make surface-audit` chama o Seed |
| `tools/surface_coverage.sh` | `tests/gates/surface_coverage.sd` | stdout/stderr/exit idênticos no Linux (sucesso e nome faltante), macOS e Windows; `make surface-coverage` chama o Seed |
| `tools/doc_consistency.sh` | `tests/gates/doc_consistency.sd` | saída idêntica no sucesso e numa falha de superfície; os sete controles de mutação continuam load-bearing; `make docs` chama o Seed |
| controle shell do corpus (removido) | `tests/test_compiler_gate.sd` | `make compiler-control` verde; o Seed roda o corpus que falha, captura stdout/exit e verifica o diagnóstico exato |
| `tools/seedbuild.sh` | `tools/seed/seedbuild.sd` | frio (`seed0`) e quente (`seedc`) produzem bytes idênticos; `make toolchain`, `make seedbuild` (hit, corrupção, toolchain, source, import, symlink, concorrência), `install` e `test-native` verdes |
| `tools/seed_compile.sh`, `tools/seed_stage1.sh` | `tools/seed/seed_compile.sd` | mesma CLI e artefatos; `ffi` usa o caminho Seed; `--self` fecha o ponto fixo; erros de uso saem 2 e timeout sai 124 |
| `tools/seed_units.sh`, `tools/seed_units.ps1` | `tools/seed/seed_units.sd` | fecho de imports idêntico ao shell (ok, escape, absoluto, vazio, ausente); `seedbuild.sd` importa a mesma implementação; `seed_project`, installers e gates usam o `seed0` |
| `tools/seed_install.sh`, `tools/seed_install.ps1` | `tools/seed/seed_install.sd` | `make install` e `install-check` verdes; o instalador POSIX gera o wrapper e o Windows instala `seed0.exe`, `seed_units.sd` e o wrapper PowerShell; release Linux refeito pelo caminho Seed |
| `tools/native_compiler.sh` | `tests/gates/native_compiler.sd` | os gates `codegen-*`, `arena-reclaim` e `task-allocator` usam o helper Seed; cache em `.build/seedc-native` e `SEEDC_NATIVE`/`SEED_NATIVE_*` preservados |
| `tools/seeddeps.sh` | `tools/seed/seeddeps.sd` | `tests/seeddeps.sh` verde (9/9): resolve, install/verify, symlink/ancestral, lock divergente, store adulterado, limite de 64 arquivos e install-bin; a orquestração vive em `seed-libs/store` e o app só chama `store_main()`; `seed_project`, installer e shared-lib usam o binário compilado |
| `tools/seed_project.sh` | `tools/seed/seed_project.sd` | app fino sobre `seed-libs/project`, `seed-libs/build` e `seed-libs/store`; `make install-check`, `seed_new_project`, `shared_lib`, `docs`, `budget` e `compiler-control` verdes pelo binário Seed; `new/init` copiam templates versionados, `build` tem cache por conteúdo e `run FILE.sd` cai no runner de scripts. No macOS passa `macos-arm64` e assina os artefatos; `test`/`doc` usam os runners Seed instalados. O `.ps1` continua até a fase Windows |
| `tools/seed_run.sh` | `tools/seed/seed_run.sd` | script mode content-addressed: cache `<name>-<hash12>`, fast path por size/mtime, lock atômico, TTL de 24 h e teto LRU; `tests/scripting` 39/39 no Linux/macOS arm64; `seed FILE.sd` e `seed run FILE.sd` executam o binário compilado |
| `tools/seed_test.sh` | `tools/seed/seed_test.sd` | descoberta `tests/*.sd` e `tests/*/test.sd`, filtro, TAP/plain, `--timeout`, recusa de symlink e comparação de stdout/stderr/exit; `seed_test_runner` e `seed_new_project` verdes |
| `tests/negative_control_native.sh` | `tests/gates/seed_control.sd` + `tests/negative_control_native.cases` | 42 controles (mutante + checker original) verdes rodando `seed0` sobre a closure mutada; casos em TSV versionado, sem heredoc no code |
| `tests/run_tests_native.sh` | `tests/gates/seed_native.sd` + `tests/native_*.txt` | 366/366 casos (87 positivos, 235 recusas, 20 falhas de runtime, 6 specs Windows, byte64, 16 UTF-8, exit 7) com `make test-native`; listas em dados versionados; alvo macOS e subset por env |
| `tests/mutation.sh` | `tests/gates/seed_mutation.sd` | 376 mutantes determinísticos em `examples/`; os dois compiladores concordam (ELF byte-idêntico ou mesma recusa com diagnóstico `seedc:`); `MUTATION_B` preservado |
| `tests/fuzz_native.sh` | `tests/gates/seed_fuzz.sd` + `tests/fuzz_*.awk` | 4000 entradas determinísticas contra `seedc` e `seed0`: só recusa limpa ou aceitação, sem crash/timeout; gerador awk versionado |
| `tests/limits.sh` | `tests/gates/seed_limits.sd` | gera os mesmos casos (1000 parênteses, 4000 termos, 800 índices; 1200/5000 recusados com `seedc: stack overflow`); controle de saída errada incluído |
| `tests/intersections.sh` | `tests/gates/seed_intersections.sd` | 67 casos pairwise com goldens, incluindo function values e closures no macOS arm64 |
| `tests/truncation.sh` | `tests/gates/seed_truncation.sd` | 752 fontes truncadas em offsets determinísticos: só recusa (rc 1) ou aceitação; controle com SIGSEGV |
| `tests/parked.sh` | `tests/gates/seed_parked.sd` | bytes+bytes, `str(f64)` e file builtin em bare continuam recusados com as mensagens gravadas |
| `tests/codegen_branch.sh` | `tests/gates/seed_codegen_branch.sd` | ~30 asserções de bytes (cmp vs setcc, arithi, rotação, máscara, promoção e suas recusas, bounds fact, OR compartilhado, range unsigned) + saída |
| `tests/frameless.sh` | `tests/gates/seed_frameless.sd` | frameless golden e a falha de recursão com `seedc: stack overflow` |
| `tests/codegen_bce.sh` | `tests/gates/seed_codegen_bce.sd` | 14 pares provável/recusado (mesma saída e status, contagem de bounds tests, sign tests no fato fraco) e 4 escapes por `ref` |
| `tests/codegen_division.sh` | `tests/gates/seed_codegen_division.sd` | tabela §6.1 (26 pares, inclui INT_MIN/-1), pins nomeados e bytes (sem idiv em potência de 2, controle %251) |
| `tests/codegen_stori.sh` | `tests/gates/seed_codegen_stori.sd` | 9 formas de byte store: fold literal vs round-trip, incluindo controles (var/call/0-1), edge 255/0/128, param, loop/loopv e arr |
| `tests/codegen_sse2.sh` | `tests/gates/seed_codegen_sse2.sd` + `tests/callgrind_cost.awk` | 24 formas: fills vetorizados (entry/back edge/tail), recusas com byte loop, ranges vazios e 2 DIES; reachability do `fill` via callgrind/objdump (62 vs 8) |
| `tests/boot.sh` | `tests/gates/seed_boot.sd` | diferencial no `evolua`: shell e Seed saem 0 com as mesmas fatias bare/qemu (MBR+stage2, blobs == `boot.S`/`boot2.S`, print/int/f64, disco, panics, exit, driver); o port restaura o `timeout 5` por invocação qemu que o original aplicava |
| `tests/symbols.sh` | `tests/gates/seed_symbols.sd` | diferencial no `evolua`: saída idêntica, exit 0; o mutante sem `.symtab` continua construindo e rodando (`42`) e o `gdb` quebra por nome só no compilador real |
| `tests/surface_exists.sh` | `tests/gates/seed_surface_exists.sd` | diferencial no `evolua`: `pass=73 fail=0` e controle recusando nome inventado nos dois; o reverso (tabela do §7) extrai só `[a-z_0-9]+` como o `grep` original |
| `tests/diagnostics.sh` | `tests/gates/seed_diagnostics.sd` | diferencial no `evolua`: as 11 linhas de caso, BOM e controle idênticos (só muda a linha `using prebuilt compiler` quando `SEEDC` está no ambiente) |
| `tests/install.sh` | `tests/gates/seed_install_test.sd` | diferencial no `evolua`: exit 0 e mesma linha final; projeto demo completo (resolve/install/check/build/run/test/verify), drift e manifesto inválido |
| `tests/seedc_io.sh` | `tests/gates/seed_seedc_io.sd` | diferencial no `evolua`: exit 0 e mesma linha final; FIFO com writer em background, `RLIMIT_FSIZE=1` capturado por pipe, seccomp `fstat`/`read`, `try_read_file_beneath` |
| `tests/seedc_alloc.sh` | `tests/gates/seed_seedc_alloc.sd` | diferencial no `evolua`: exit 0 e mesma linha final (limite 64 MiB, crescimento, `-1`/`INT64_MAX` fechados, 34×2 MiB) |
| `tests/tasks_threads.sh` | `tests/gates/seed_tasks_threads.sd` | diferencial no `evolua`: exit 0 e mesmas linhas (timings variam por execução); speedup 2 tarefas, 4 arenas, reuse 2000, escapes, panic, pool limitado, `task_join_any`/`task_any_ready` |
| `tests/arena_reclaim.sh` | `tests/gates/seed_arena_reclaim.sd` | diferencial no `evolua`: saída idêntica (`diff` vazio) sobre os 12 casos, 15 mutantes, release-first envenenado e probes de scan; `instrument.awk` fica como gerador externo, como os `.awk` do fuzz |
| `tests/runtime_limits.sh` | `tests/gates/seed_runtime_limits.sd` | diferencial no `evolua`: exit 0 e mesmas linhas (growth 288 MiB, exhaustion sob `ulimit -v`, `/dev/full`/fd fechado, slices aninhados, write-trace) |
| `tests/parallel_for.sh` | `tests/gates/seed_parallel_for.sd` | diferencial no `evolua`: exit 0 e mesmas linhas (timings variam); exatamente-uma-vez, overlap, `lock xadd`, ranges pequenos, `r13`, recusa aninhada, reduce exato |
| `tests/task_arena.sh` | `tests/gates/seed_task_arena.sd` | diferencial no `evolua`: saída idêntica; mutantes do teto (offset 16) e do contador (offset 24) por transformação direta em `cg_io_tasks.sd` |
| `tests/task_allocator.sh` | `tests/gates/seed_task_allocator.sd` | diferencial no `evolua`: exit 0 e mesmas linhas; hook de injeção como fixture `tests/task_allocator/hook.txt`, mutantes `first`/`r9` por transforms em Seed |
| `tests/llm_refs.sh` | `tests/gates/seed_llm_refs.sd` | diferencial no `evolua`: `llm-refs: ok (16 reference programs compile and run)` nos dois |
| `tests/ffi.sh` | `tests/gates/seed_ffi.sd` | diferencial no `evolua`: `ffi: ok` nos dois |
| `tests/http_adoption.sh` | `tests/gates/seed_http_adoption.sd` | diferencial no `evolua`: `ok (200, {"sum":13})` nos dois; retry de conexão num cliente-fixture Seed (o servidor aceita uma única conexão) |
| `tests/net_wait_readable.sh` | `tests/gates/seed_net_wait_readable.sd` | diferencial no `evolua`: mesma linha final; o driver Python vira orquestração em Seed com cliente-fixture de conexão |
| `tools/beginner_session.sh` + `tests/beginner_kit.sh` | `tools/seed/seed_beginner_session.sd` + `seed_beginner_kit.sd` | diferencial no `evolua`: exit 0 e mesmas linhas (setup, dez prompts, hello, sem overwrite, medianas, folha vazia recusada); o report reimplementa o awk de medianas em Seed |
| `tests/seed_test_runner.sh` | `tests/gates/seed_test_runner.sd` | diferencial no `evolua`: `seed test runner: ok` nos dois |
| `tests/seed_new_project.sh` | `tests/gates/seed_new_project.sd` | diferencial no `evolua`: `seed new project: ok` nos dois |
| `tests/seed_doc_tool.sh` | `tests/gates/seed_doc_tool.sd` | diferencial no `evolua`: `seed doc tool: ok` nos dois |
| `tests/shared_lib.sh` | `tests/gates/seed_shared_lib.sd` | diferencial no `evolua`: `shared-lib: ok` nos dois (versões/SONAME/`--lib-check`/ABI/projeto `kind="lib"`) |
| `tests/seedbuild.sh` | `tests/gates/seed_seedbuild_test.sd` | diferencial no `evolua`: linha final idêntica (hit, corrupção, toolchain, source, import, nested, symlink, concorrência) |
| `tests/seedc_net.sh` | `tests/gates/seed_seedc_net.sd` | diferencial no `evolua`: exit 0 e mesmas linhas finais; cliente em `tests/seedc_net/client.sd` (placeholders substituídos pelo tool) e servers-fixture como oráculo independente em `tests/seedc_net_fixtures/*.py` (o runtime não tem primitiva de servidor UDP - exceção documentada até a Fase 5; desde as fatias UDP, os seis peers são C e estão ligados ao gate via `spawn_c_fixture`, com saída idêntica, e o gate não exige mais `python3`, só `cc`) |
| `tests/macos_arm64_smoke.sh` | `tests/gates/seed_macos_arm64_smoke.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois |
| `tests/macos_x86_64_smoke.sh` | `tests/gates/seed_macos_x86_64_smoke.sd` | diferencial no `macmini` (Rosetta + universal): exit 0 e mesma linha final nos dois. No Intel nativo o gate está vermelho nos dois lados (`stack overflow` em `24_parallel_for`/`25_spawn`, pré-existente) — o port roda via `seed0` interpretado porque `process_run` não existe no alvo `macos-x86-64` |
| `tests/macos_arm64_corpus.sh` | `tests/gates/seed_macos_arm64_corpus.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois (42 exemplos via runner compartilhado) |
| `tests/macos_x86_64_corpus.sh` | `tests/gates/seed_macos_x86_64_corpus.sd` | diferencial no `macmini` (Rosetta): exit 0 e mesma linha final nos dois. No Intel o corpus está bloqueado pela mesma causa-raiz: `seed_native` usa `process_run`, indisponível no alvo `macos-x86-64` (o port constrói o `seedc` gen1 e o APP da arquitetura do host, mas a recusa do checker é pré-existente) |
| `tests/macos_arm64_selfhost.sh` | `tests/gates/seed_macos_arm64_selfhost.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois (ponto fixo gen2→gen3→gen4) |
| `tests/macos_x86_64_selfhost.sh` | `tests/gates/seed_macos_x86_64_selfhost.sd` | diferencial no `macmini` e no `macbook-intel`: exit 0 e mesma linha final nos dois hosts e nas duas implementações (no Intel o port roda interpretado pelo `seed0`, como o smoke) |
| `tests/macos_arm64_fs.sh` | `tests/gates/seed_macos_arm64_fs.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois |
| `tests/macos_arm64_net.sh` | `tests/gates/seed_macos_arm64_net.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois |
| `tests/macos_arm64_ffi.sh` | `tests/gates/seed_macos_arm64_ffi.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois (bind table, dylib de usuário via clang, OpenSSL opcional) |
| `tests/shared_lib_macos.sh` | `tests/gates/seed_shared_lib_macos.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois (MH_DYLIB, versão/SONAME, `--lib-check`) |
| `tests/macos_arm64_tls.sh` | `tests/gates/seed_macos_arm64_tls.sd` | diferencial no `macmini`: exit 0 e mesma linha final nos dois. O probe é construído/executado sob `env -i` com PATH fixo: binários traduzidos arm64 podem segfaultar na primeira chamada OpenSSL dependendo do bloco de ambiente herdado — o script original quebra igual sob o mesmo ambiente, logo é bug pré-existente do tradutor, contornado e documentado no tool |
| `tests/macos_arm64_libs.sh` | `tools/seed/seed_macos_arm64_libs.sd` | diferencial no `macmini`: paridade exata — 28 ok e a mesma falha pré-existente `sqlite (run rc=139)` nos dois lados (`run_units` reimplementado em Seed; overlay `io_macos` mantido) |
| `tests/run_broad_macos.sh` | `tests/gates/seed_run_broad_macos.sd` | o driver original estava quebrado (referenciava `.sh` já removidos: pass=0 fail=6); o port roda os seis behavior gates via tools Seed: pass=6 fail=0 no `macmini` |
| `tests/macos_x86_64_intel_evidence.sh` | `tests/gates/seed_macos_x86_64_intel_evidence.sd` | diferencial no `macbook-intel`: cabeçalho idêntico (`diff` vazio) e mesma falha pré-existente do smoke (`stack overflow`) nos dois lados |
| `tests/seeddeps.sh` | `tests/gates/seed_seeddeps_test.sd` | diferencial no `evolua`: `pass=9 fail=0` e linha final idênticos nos dois |
| `tools/llm_baseline.sh` | `../seed-bench/llm/seed_llm_baseline.sd` | diferencial no `evolua`: sem chave falha igual; com endpoint mock local, a linha do `results.json` é idêntica à do original (`ok`, 1 attempt, 3 LOC); `REPORT_ONLY=1` regenera os registros |
| `tools/release_toolchain.sh` | `scripts/release/seed_release_toolchain.sd` | diferencial no `evolua`: JSON do release idêntico sem os campos voláteis (sha256/bytes/built_at) e listagem do stage idêntica; smoke `hello, world` executado nos dois |
| `tools/win64_dis.py` | `tests/gates/win64_dis.sd` | diferencial no `evolua`: saída byte-idêntica à do Python sobre o PE do corpus e sobre o `seedc.exe` gerado (969.899 linhas), incluindo modo com faixa start/end |
| `tests/lib/macos_seedc.sh` + `tests/lib/prebuilt.sh` | `tests/gates/macos_seedc.sd` | shim compilado com a mesma CLI/recusas; saída cross `macos-arm64` byte-idêntica à do `.sh`; o `prebuilt.sh` não tinha mais consumidores (semântica nos `setup_compiler` dos tools) |
| `tests/bootstrap/run_diff.sh` | `tests/gates/seed_bootstrap_diff.sd` | diferencial no `evolua`: saída idêntica à do original, inclusive os 94 shas do corpus já defasados (pré-existente) |
| `tests/bootstrap/record_goldens.sh` | `tests/gates/seed_bootstrap_record.sd` | regrava só os `.sha` do corpus (94 arquivos); nenhum golden de comportamento muda |
| `tests/bootstrap/run_mem.sh` | `tests/gates/seed_bootstrap_mem.sd` | diferencial no `evolua`: `seed0 mem probe: OK` nos dois (peak amostrado via `/proc` por watcher perl) |
| `tests/scripting/run.sh` | `tests/gates/seed_scripting_test.sd` | diferencial no `evolua`: 39 checks, 0 failures nos dois (shebang/argv/stdin/env/cache/TTL/sinais/seed_compile CLI) |
| `tests/pilots/run_pilots.sh` | `tests/gates/seed_pilots_test.sd` | diferencial no `evolua`: saída idêntica (6 casos, contagens de produção iguais) |
| `tests/pilots/real/run_real_pilots.sh` | `tests/gates/seed_real_pilots_test.sd` | diferencial no `evolua`: saída idêntica (8 casos; E3 53→32 linhas, redução 40%) |
| `tests/compiler/repro.sh` | `tests/gates/seed_compiler_repro.sd` | diferencial no `evolua`: saída idêntica (AST do parse-only vs golden) |
| `tests/compiler/nodeps.sh` | `tests/gates/seed_compiler_nodeps.sd` | diferencial no `evolua`: paths exigidos completam em sandbox sem Python, exit 0 nos dois |
| `tests/compiler/checkgate.sh` | `tests/gates/seed_compiler_checkgate.sd` | diferencial no `evolua`: saída byte-idêntica (75 positivos, 133 negativos, controle negativo) |
| `tests/compiler/coldchain.sh` | `tests/gates/seed_compiler_coldchain.sd` | diferencial no `evolua`: ponto fixo S2==S3, 75+95 casos, provenance idêntica exceto timestamp/timings |
| `tests/compiler/selfhost.sh` | `tests/gates/seed_compiler_selfhost.sd` | diferencial no `evolua`: linhas de etapa idênticas (passos 6/7 via tools Seed compilados) |
| `tests/compiler/run.sh` (+`timeout.sh`) | `tests/gates/seed_compiler_run.sd` | diferencial no `evolua`: linhas `compiler:` idênticas (75 targets, 95 negativos, LIR parity 166 linhas, contrato opt) |
| `tests/devtime/harness/*` + `impl/*/build.sh` + self-tests + `friction/run.sh` (13 `.sh`) | `../seed-bench/devtime/seed_devtime.sd` | diferencial no `evolua`: `run` (seed/c/go/rust, 22 casos + perf), `friction`, `test-seed` (19), `test-rust` (21), `status` e `measure` idênticos ao original (medidas normalizadas). Os inputs `*.log` dos casos estavam fora do git (`.gitignore: *.log`); foram versionados com exceção no `.gitignore` — sem eles o bench já falhava 13 casos num clone fresco |
| `tools/seed_run.ps1` | `tools/seed/seed_run.sd` (ramo Windows nativo) | diferencial no Windows local: bateria de 19 casos idêntica ao `.ps1` (cache hit/touch/edit, TTL, `--no-cache`, args com espaço, exit code, usos/erros) e `tests/scripting/run.ps1` 26/26 com o runner compilado; regressão POSIX no `evolua` (`gates-fast`, scripting 39/39, `seed0-diff`). Extras do port: SHA-256 puro em Seed (`vendor/sha256.sd`), identidade do compilador por conteúdo no Windows (sem serviço de mtime na linguagem; o `--` após o fonte segue consumido pelo `.sd`, como no POSIX) e correção do quoting de args com espaços do runtime Windows (`emit_win_cmdline_ptr` não resetava o índice do scan entre argumentos) |
| `tools/seedbuild.ps1` | `tools/seed/seedbuild.sd` (ramo Windows nativo) | diferencial no Windows local (pwsh 7.7 instalado para a bateria): linhas finais `hit/miss` idênticas, artefactos `seedc.exe`/`hello.exe` de mesmo tamanho e funcionais (divergência de poucos bytes no fim do PE, por caminhos de snapshot). O caminho interpretado por `seed0.exe` também verificado de ponta a ponta (miss + hello). Helpers do antigo `seed_units.sd` extraídos para `vendor/units.sd` (o `main` duplicava na compilação); ramos Windows escritos só com os 26 builtins do subset do `seed0` (`cmd` para mkdir/move/dir, captura via arquivo). Divergências documentadas: exit 1 vs 2 nos usos (comportamento pré-existente do `.sd`) e erro de `Resolve-Path` do `.ps1` para fonte inexistente. Regressão POSIX no `evolua`: `make toolchain` (cold via `seed0`), `gates-fast` e `seed0-diff` verdes |
| `tests/windows_corpus.ps1` | `tests/gates/seed_windows_corpus.sd` | diferencial no Windows local: log final **byte-idêntico** ao do `.ps1` (`cases=132 ok=129 refused=1 gaps=0 breaks=2 skipped=0`, mesmas listas e mesmos breaks pré-existentes `beneath`/`task_directory_services`). Validação de header PE portada para Seed; fixtures de lock via helper C compilado em runtime; servidores via `cmd start`/`taskkill` (exit code de servidor não verificado onde o `.ps1` checava — só afeta o caminho de falha); o bloco TLS segue a mesma guarda `breaks==0` do original |
| `tests/scripting/run.ps1` | `tests/gates/seed_scripting_win.sd` | diferencial no Windows local: **26 checks, 0 failures** idêntico à base do `.ps1` (duas execuções limpas); ambiente dos filhos via prefixo `set ...&` por invocação (a linguagem não tem `setenv`), wrapper de seedc que loga compilações gerado em runtime |
| `tools/release_manifest.ps1` | `scripts/release/seed_release_manifest.sd` | diferencial no Windows local: `release.json` e `SHA256SUMS` **byte-idênticos** à base; casos de falha com a mesma mensagem e exit 1 nos dois lados (dist ausente, sem registros, arquivo ausente, hash divergente, versões mistas) |
| `tools/release_toolchain.ps1` | `scripts/release/seed_release_toolchain_win.sd` (arquivo Windows dedicado; o POSIX segue interpretado pelo `seed0` no arquivo gêmeo) | diferencial no Windows local: artefacto completo idêntico em estrutura (install via `seed0`+`seed_install.sd`, share/, smoke `hello, world`, ZIP de mesmo tamanho, `release-windows-x86_64.json` com todos os campos iguais exceto `sha256` — timestamps das entradas do ZIP — e `built_at`); recusa do alvo Linux com a mesma mensagem nos dois lados. O build de stage-0 ausente usa gcc sobre os fontes C (o `.ps1` chamava o já removido `seedbuild.ps1` e depois falhava em `seed0.exe is missing`) |
| `seed-libs/run-tests.ps1` | `seed-libs/run-tests-windows.sd` | port verificado no Windows local, com o runner compilado para PE pelo seedc nativo: lê `tests/units.txt`, filtra os pacotes Linux-only (`io`, `sync`, `channel`, `task`, `mem`) e os opt-in (`tls`, `rsa`, `ecdsa`, `log`), compila e roda cada teste com `process_run`/`process_capture`/`process_status`, confere o `ok`, e ainda compila/roda `sortfield` e o tool `net-hostname`; suítes `.sh` são contadas como skip. Sem Python, PowerShell ou shell: `chdir`/`cwd`/`mkdir`/`read_dir`/`remove` nativos do alvo Windows. Run portatil: pass=40 fail=0; process e build sao opt-in por embrulhar comandos em /bin/sh (POSIX), e file_exists agora enxerga diretorios via stat |
| `seed-libs/tls/tests/tls_interop.sh` | `seed-libs/tls/tests/run_tls_interop.sd` + `tls_interop_server.c` | diferencial no `evolua`: mesma linha (`tls-interop: ok`) e exit 0. O runner Seed gera os mesmos certificados (CA RSA/outra CA, folha RSA, folha ECDSA P-384 e cadeia de três níveis), compila o servidor C com `cc -lssl -lcrypto`, escolhe quatro portas do relógio e roda `tls_interop.sd` com os anchors em hex DER. O servidor C usa um `SSL_CTX` por peer (TLS≥1.2, TLS1.2 congelado, ECDSA P-384 1.3, cadeia profunda 1.3) e **uma thread por conexão** (o cliente abre duas sessões simultâneas). Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_tls.sh` | `seed-libs/http/tests/run_http_tls.sd` + `http_tls_server.c` + `http_tls_client.c` | diferencial no `evolua`: mesma linha (`http-tls: ok`) e exit 0. Duas metades, ambas contra OpenSSL: (1) o fixture C serve IPv4, IPv6 com checagem de `Host` e a folha expirada para os clientes Seed `http_tls_test.sd`/`https_generic_test.sd`; (2) o cliente C+OpenSSL percorre a sequência exata do servidor Seed (`http_tls_server_test.sd`) — TLS inválido/RST, plaintext, chave trocada, três requests 1.0/1.1/1.0, chunk inválido, header/corpo lentos (408), limite de corpo, 1 MiB fragmentado (405), keep-alive ocioso (200→408), pool 6/2/2 com terceira conexão enfileirada, retomada, limite de requests e deadline — e o POST autenticado do `https_generic_server_test.sd`. O runner gera os certs (inclusive a expirada via `openssl ca`), compila os dois C e os quatro programas Seed e roda as duas metades |
| `seed-libs/http/tests/http_ipv6_only_consumer.sh` | `seed-libs/http/tests/run_http_ipv6_only_consumer.sd` + `ipv6_only_fixture.sd` | diferencial no `evolua`: mesma linha (`http-ipv6-only: installed system resolver falls back from A to AAAA`) e exit 0. O harness monta o namespace (`unshare --user --map-root-user --net --mount`) com `resolv.conf`/`nsswitch.conf`/`hosts` bind-montados e `lo` up; o fixture Seed atende DNS em `127.0.0.1:53` (A → NXDOMAIN, AAAA → `::1`), escuta `::1` para o HTTP e roda o cliente compilado como filho, verificando o `ok` e a ordem A→AAAA. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/net/tests/net_dns_wire.sh` | `seed-libs/net/tests/run_net_dns_wire.sd` + `dns_wire_fixture.sd` | diferencial no `evolua`: mesma linha (`net-dns-wire: A/AAAA, CNAME bounds, malformed packets and IPv6 HTTP ok`) e exit 0. O fixture Python virou Seed: DNS forjado (A/AAAA/CNAME/loop/mismatch/ptr/label/QR) montado byte a byte em `Buf` e par HTTP em `::1` com `net_listen6`/`net_accept`/`net_try_write`; UDP com timeout de 50 ms e poll do listener após cada datagrama, então a resolução final de `web.example` é servida antes do connect. Dois achados: o id DNS é aleatório, então a query cruza como `bytes` (motivou `e29719e`) e um segundo `net_try_read` agora retorna EAGAIN sem bloquear (o runtime faz poll(0) antes da leitura) e nao fecha o handle; os consumidores esperam com `net_wait_readable`. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_route_server.sh` | `seed-libs/http/tests/run_http_route_server.sd` | diferencial no `evolua`: ambos imprimem a mesma linha (`http-route-server: bounded workers, fragmented bodies, deadlines and idle keep-alive ok`) e saem 0. O `.sh` tinha 200 linhas de cliente TCP em Python; o port reproduz a sequência (dois workers concorrentes, keep-alive 1.0/1.1, deadlines de header/corpo → 408, limite de corpo → 400, keep-alive ocioso → 408 + EOF, requisição fragmentada de 1 MiB → 405, reset com `SO_LINGER` via setsockopt e limite de dois workers com a terceira conexão enfileirada), com o parse de headers/`Content-Length` no próprio tool. Dois bugs achados: `net_connect(loopback(), port)` com temporário segfaultava (endereço materializado antes) e o bloco do pool precisa completar o `first_pool` antes de dirigir o `third_pool`, senão o deadline do servidor vence (408 em vez de 400). Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/https_installed_consumer.sh` | `seed-libs/http/tests/run_https_installed_consumer.sd` | diferencial no `evolua` reproduz **exatamente** a falha pré-existente: o `seed run -- get` do cliente recompila e tenta copiar por cima do binário que o servidor executa, então os dois lados falham com `Text file busy` e imprimem o mesmo log; o runner mantém a mesma linha de base (`pass=76 fail=1`, `installed HTTPS consumer`). Uma cadeia manual mostra que o build do projeto em si passa (`cache miss`, `built`), confirmando que a falha é a sobreposição do rebuild do cliente, não o port. Python era só o seletor de portas; o port monta o projeto de `http`+`net`, instala com o `seed` dado, gera CA/certificado, roda serve/get v4 e v6 (pulando ::1 quando indisponível) e confere as linhas finais |
| `seed-libs/http/tests/https_supervisor_failure.sh` | `seed-libs/http/tests/run_https_supervisor_failure.sd` | diferencial no `evolua`: as três linhas são idênticas (`invalid listener accept error is isolated`, `EMFILE during listener duplication is cleaned up`, `mismatched credentials fail before accept`) e exit 0. O `.sh` usava Python como peer que acorda o socket conectado, como `preexec_fn` de `RLIMIT_NOFILE` e como executor; o port escuta numa porta do relógio e acorda com `net_wait_readable` + accept, baixa o limite com `ulimit -n 6` + `exec` (captura por pipe, já que redirecionar no shell limitado falta descritores) e roda o probe de credenciais direto. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/crypto/tests/gcm_bench.sh` | `seed-libs/crypto/tests/run_gcm_bench.sd` | diferencial no `evolua` com números normalizados (ns variam por execução): mesma estrutura das duas tabelas, mesmas 3 linhas `GAP`, mesmos códigos de saída e mesmas linhas finais — default `gcm bench: ok (3 gap(s) reported)` (exit 0) e `STRICT=1` → `gcm bench: 3 failure(s), 3 gap(s)` (exit 1). O `.sh` chamava o `seedbuild.sh` removido; o port resolve `SEEDC`/`.build/seedc` ou monta via `seed0` + `seedbuild.sd`, mantendo `MAX_RATIO`/`STRICT` |
| `seed-libs/http/tests/https_shutdown.sh` | `seed-libs/http/tests/run_https_shutdown.sd` | diferencial no `evolua`: ambos imprimem `ok controlled HTTPS shutdown drains in-flight workers` e saem 0. O `.sh` usava Python como cliente TLS; o port gera certificado com `openssl`, usa duas portas do relógio, deixa um GET parcial em voo via TLS, valida worker reutilizável (200 + `ready`) e POST acima do limite (400 + `HTTP body exceeds limit`), conecta na porta de shutdown para drenar, completa o pedido e exige log `ok`. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_shutdown.sh` | `seed-libs/http/tests/run_http_shutdown.sd` | diferencial no `evolua`: ambos imprimem `ok controlled HTTP shutdown drains in-flight workers` e saem 0. Python era o seletor de duas portas e o cliente; o port usa duas portas do relógio (serviço + shutdown), deixa um GET parcial em voo, valida o worker reutilizável (200 + `ready`) e o POST acima do limite (400 + `HTTP body exceeds limit`), conecta na porta de shutdown para drenar, completa o pedido em voo e exige log `ok`. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_static_security.sh` | `seed-libs/http/tests/run_http_static_security.sd` | diferencial no `evolua`: ambos imprimem `http-static: root confinement and 1 MiB limit ok` e saem 0. Mantém as fixtures (arquivo seguro, nome com `..` no meio, symlink escapando da raiz, FIFO e arquivo >1 MiB) e troca Python só pelo seletor de porta e cliente: symlink e FIFO → 404, seguros → 200 com corpo exato, grande → 413 Payload Too Large; log do servidor `ok`. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_stream.sh` | `seed-libs/http/tests/run_http_stream.sd` | diferencial no `evolua`: ambos imprimem `http-stream: ok` e saem 0. O `.sh` já era só shell; o port mantém os três cenários (resposta de 10 MiB lida com cap de 32 MiB; limite de rota de 1 MiB abortando a escrita com `HTTP stream body exceeds route limit`; mesmo stream com cap de cliente de 1 MiB) nas mesmas portas fixas, com o status do servidor destacado gravado em arquivo no lugar do `wait` e `timeout 5` no caso recusado. `HTTP_STREAM_PORT_BASE` permite rerun isolado (as portas fixas falham num segundo run imediato por TIME_WAIT, no `.sh` também). Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/https_signal_shutdown.sh` | `seed-libs/http/tests/run_https_signal_shutdown.sd` | diferencial no `evolua`: mesma linha (`ok HTTPS SIGTERM shutdown drains in-flight workers`) e exit 0. O `.sh` usava Python como cliente que divide a requisição em volta do sinal; o port gera o certificado com `openssl`, conecta, faz o handshake TLS (anchor vazio), envia metade do GET, manda `SIGTERM`, envia o resto, lê até EOF e exige 200 com corpo terminando em `ready` e log `ready\nok`. `tls_read` devolve `bytes`, convertidos com `str()` antes de concatenar. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_signal_shutdown.sh` | `seed-libs/http/tests/run_http_signal_shutdown.sd` | diferencial no `evolua`: `SIGTERM`, `SIGINT` e sinal não suportado imprimem as mesmas linhas e saem com os mesmos códigos do `.sh`. O `.sh` usava Python como cliente que divide a requisição em volta do sinal; o port conecta, envia metade do GET, dorme 100 ms, manda `kill -TERM|INT`, dorme 100 ms, envia o resto, lê até EOF e exige 200 com corpo terminando em `ready` e log do servidor `ready\nok`. O runner compila uma vez e roda as duas suítes. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/https_write_deadline.sh` | `seed-libs/http/tests/run_https_write_deadline.sd` | diferencial no `evolua`: mesma linha (`https-write-deadline: slow TLS peer is bounded by one total write deadline`) e exit 0. O `.sh` usava Python como cliente TLS lento; o port gera o certificado com `openssl`, compila o servidor, escolhe porta alta pelo relógio e faz o handshake com o cliente TLS Seed (anchor vazio ⇒ o autofirmado é a própria raiz), escreve o GET e não lê antes de fechar. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/tls/probe/gateway.sh` | `seed-libs/tls/probe/run_gateway.sd` | diferencial no `evolua` contra um `openssl s_server` local: com anchor de PEM que não assina o servidor, com o anchor descoberto em `/etc/ssl/certs` (sujeito "Root X2") e sem host, as mensagens e os códigos de saída são iguais (tempos de handshake normalizados). `openssl` e `od` seguem utilitários do próprio probe; o tool pega o root de `SEED_ROOT` (default `.`) em vez de derivá-lo do caminho do script |
| `seed-libs/http/tests/http_write_deadline.sh` | `seed-libs/http/tests/run_http_write_deadline.sd` | diferencial no `evolua`: mesma linha (`http-write-deadline: slow peer is bounded by one total write deadline`) e exit 0. O `.sh` usava Python só como cliente lento e para porta efêmera; o port usa porta derivada do relógio, conecta com `net_connect`, envia o GET, dorme 800 ms sem ler e fecha (o servidor já encolhe o próprio `SO_SNDBUF` e exige o deadline de 150 ms, então o ajuste de `SO_RCVBUF` do cliente não era necessário). Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_accept_failure.sh` | `seed-libs/http/tests/run_http_accept_failure.sd` | diferencial no `evolua`: `.sh` e tool compilado imprimem a mesma linha (`http-accept-failure: invalid listener is reported without hanging`) e saem 0. O `.sh` usava Python para portas efêmeras e para aceitar/acordar o socket conectado; o port escuta ele mesmo (porta alta derivada do relógio, `SO_REUSEADDR`), espera legibilidade com `net_wait_readable` (limite de 5 s), aceita, envia um byte e fecha; o programa roda em background com o grupo destacado do pipe de captura. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/http/tests/http_dup_failure.sh` | `seed-libs/http/tests/run_http_dup_failure.sd` | diferencial no `evolua`: `.sh` e tool compilado imprimem a mesma linha (`http-dup-failure: EMFILE on either duplicate is cleaned up without hanging`) e saem 0. O `.sh` usava Python só para `resource.setrlimit`; o port usa `ulimit -n` + `exec` no shell, sem redirecionar dentro do shell limitado (dash não abre os logs com 5 descritores) e capturando por pipe. Suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) |
| `seed-libs/net/tests/net_hostname.sh` + `net_hostname.ps1` | `seed-libs/net/tests/run_net_hostname.sd` | diferencial no `evolua`: `.sh` original e tool compilado imprimem `net-hostname: ok` e saem 0, com stdout **idêntico** (e o mesmo comportamento numa re-execução imediata sobre TIME_WAIT). No Windows local, `.ps1` original e tool compilado também imprimem a mesma linha e saem 0. O consumidor `run-tests.sd`/`run-tests.ps1` passou a compilar e rodar o tool; suíte completa no `evolua` com `pass=76 fail=1` (falha pré-existente do consumer HTTPS) e `net-hostname: ok` |
| `seed-libs/crypto/tests/differential.sh` | `seed-libs/crypto/tests/run_differential.sd` | diferencial no `evolua` contra o script original (só o passo de build, que chamava o `seedbuild.sh` removido, apontado ao compilador da fazenda): saída **idêntica** (`GHASH carryless ok` ×2 + `differential: ok (581 cases match OpenSSL in default and opt modes)`, exit 0) |
| `seed-libs/crypto/tests/ghash_clmul_model.py` | `seed-libs/crypto/tests/ghash_clmul_model.sd` | diferencial no `evolua`: mesma linha (`20483 cases match the bit-serial reference`) e exit 0; os 4.096 pares pseudoaleatórios usam splitmix64 fixo em vez de MT19937 (o invariante é independente dos valores) |
| `site/scripts/sync_docs.ps1` | `tools/seed/seed_sync_docs.sd` | diferencial no Windows local: as 17 páginas geradas a partir dos docs reais ficaram **byte-idênticas** (SHA-256 por arquivo), e uma segunda rodada com front matter removido, H1 ausente, doc faltante (`skipped missing`) e 16 formas de link (doc, `./`, `../seed-libs`, `../libs`, `../seed-lang`, âncora, externo, `mailto`, absoluto, imagem) também fechou 16/16 idênticas. Workflow do site constrói e roda o tool compilado |
| `site/scripts/generate_libs.ps1` | `tools/seed/seed_generate_libs.sd` | diferencial no Windows local: catálogo real do `seed-libs` (41 pacotes) com `libs.json` **byte-idêntico** (25.537 bytes, mesmo SHA-256) e linhas de resumo iguais; fixture com front matter/`notes: null`/deps/`tests` e o caso de escapes (`<>&'`, aspas, barra invertida, não-ASCII) também byte-idênticos; erros (catálogo ausente, pacote fora do catálogo, entrada sem pacote, pacote sem plataformas) com a mesma mensagem e exit 1. Workflow do site constrói e roda o tool compilado |
| `site/scripts/generate_llms.ps1` | `tools/seed/seed_generate_llms.sd` | diferencial no Windows local: `llms.txt` e `llms-full.txt` **byte-idênticos** à base em duas rodadas de fixture (front matter com título/descrição/peso, filtros `_index*`/`*.pt-br.md`, linha `> Canonical source:` removida, CRLF, espaços à direita, front matter sem fechamento, ordenação por peso+slug) e mesma linha de resumo; diretório de docs ausente com a mesma mensagem. Workflow do site passou a construir e rodar o tool compilado |
| `site/scripts/check_links.ps1` | `tests/gates/seed_check_links.sd` | diferencial no Windows local: fixture com links quebrados/válidos (raiz, diretório, fragmento, query, `/downloads/` ignorado, `src`) com o mesmo núcleo de saída e exit 1; caso ok idêntico nos dois (`check-links: ok (3 pages, ...)`); diretório ausente com a mesma mensagem |
| `tests/release.ps1` | `tests/gates/seed_release_test_win.sd` | diferencial no Windows local: harness completo verde contra o job compilado com log **idêntico** à base do `.ps1` (normalizados caminhos temporários); `seed_gates` constrói e roda o tool compilado no gate de release |
| `tools/release_windows.ps1` | `scripts/release/seed_release_windows.sd` | diferencial no Windows local: cenário completo (pack assinado → verifica → install → run → uninstall → `release.json`) com log idêntico à base e `release.json` estruturalmente igual (sha256/assinante variam por certificado descartável e hora da assinatura); `tests/release.ps1` religado ao exe compilado passa inteiro |
| `tests/pack.ps1` | `tests/gates/seed_pack_test_win.sd` | diferencial no Windows local: harness completo verde contra o pack compilado (assinatura conferida via `pwsh`, manifesto/JSON parseado com `vendor/json`, install/uninstall + registro, recusa de lib errada, projeto `kind=lib`) com o mesmo desfecho `pack: ok` da base; `release_windows.ps1` (ainda `.ps1`) religado ao pack compilado na mesma fatia; `seed_gates` constrói e roda o tool. O poll pós-uninstall espera o auto-delete assíncrono do Inno (mais robusto que os 300 ms fixos do original) |
| `tools/seed_pack.ps1` | `tools/seed/seed_pack.sd` | diferencial no Windows local: cenário completo (exe+dll, installer) com log e `.iss` idênticos à base (AppId GUID, manifesto e payload byte-idênticos); `tests/pack.ps1` religado ao exe compilado passa inteiro (assinatura, install/uninstall, lib errada recusada, projeto kind=lib) e `seed_machine` idem; assinatura via `pwsh` (Set-AuthenticodeSignature) e ZIP via `Compress-Archive` |
| `tests/machine.ps1` | `tests/gates/seed_machine.sd` | diferencial no Windows local: caminho não-elevado idêntico à base (pack assinado via `seed_pack.ps1` ainda não portado, install per-user, recusa do setup adulterado, contrato per-machine); certificados via `pwsh` (New-SelfSignedCertificate/Export/Import) e elevação via relançamento UAC do próprio exe; `seed_gates` constrói e roda o tool compilado. O ramo elevado real não é exercitável neste runner sem interação |
| `tests/http_adoption.ps1` | `tests/gates/seed_http_adoption.sd` (ramo Windows `win_main`) | diferencial no Windows local: log **byte-idêntico** (`http-adoption: ok (200, {"sum":13})`); cliente TCP cru no processo (como o `.ps1`, ≠ do cliente compilado do POSIX), porta pseudoaleatória na mesma faixa, servidor desanexado com limpeza por imagem; `seed_gates` constrói e roda o tool compilado |
| `tests/windows_http_signal_integration.ps1` | `tests/gates/seed_windows_http_signal.sd` | diferencial no Windows local: log **byte-idêntico** (`42` + linha de sucesso do Ctrl+Break). Spawn em novo grupo de processo, readiness do listener e espera do término via helper C compilado em runtime com gcc (externs de Seed limitam a 6 args; `CreateProcess` tem 10) — mesma técnica dos locks do corpus; stdio herdado preserva o `42` do fixture |
| `tests/sxs_majors.ps1` | `tests/gates/seed_sxs_majors.sd` | diferencial no Windows local: caminho feliz idêntico (`sxs-majors: ok`); artefactos lado a lado **byte-idênticos** (fontes com o CRLF final do `Set-Content`, manifestos sem newline final, DLLs e apps); seedc ausente com a mesma mensagem; `seed_gates` constrói e roda o tool compilado (log idêntico à base) |
| `tests/shared_lib.ps1` | `tests/gates/seed_shared_lib.sd` (ramo Windows `win_main`) | diferencial no Windows local: caminho feliz idêntico (`shared-lib: ok`) com artefactos **byte-idênticos** ao `.ps1` (`app.ico` decodificado do base64, `libmath.dll`, `libmath-1.dll`, `app.exe`, `libinfo.txt`); VERSIONINFO lido por varredura UTF-16LE do recurso (o `.ps1` usava `(Get-Item).VersionInfo`) e ícone conferido pela presença do payload PNG do `.ico` nos recursos; `seed_gates` constrói e roda o tool compilado (log idêntico à base) |
| `tests/windows_import_path.ps1` | `tests/gates/seed_windows_import_path.sd` | diferencial no Windows local: caminho feliz byte-idêntico (`windows-import-path: ok ...`); falha com seedc que não produz saída reproduz a mensagem central `backslash source path: compile failed (exit 1)`; `seed_gates` constrói e roda o tool compilado (log dos gates idêntico à base) |
| `tests/bootstrap/run_diff.ps1` | `tests/gates/seed_bootstrap_diff.sd` (ramo Windows `win_main`) | diferencial no Windows local: caminho feliz byte-idêntico (`seed0 differential: fails=0`, exit 0, corpus incluso) e formato de falhas byte-idêntico com goldens adulterados (`direct positive/p_arith: stdout differs`, `negative x_enum: diagnostic differs; got [FILE:...]...`); `seed_gates` constrói e roda o tool compilado. SHA do corpus via `certutil -hashfile` (fallback SHA-256 puro); divergência documentada: `seed0` ausente vira erro limpo (o `.ps1` quebrava no `Resolve-Path` — e o default dele, `tests/seed0.exe`, já apontava para caminho inexistente) |
| `seed-libs/run-tests.sh` + `tests/lib/units.sh` | `seed-libs/run-tests.sd` | diferencial no `evolua` contra o runner shell (mesmo compilador e entradas): resumo e gates vermelhos idênticos na primeira passada (`pass=75 fail=2`, `cache (compile)` e consumer HTTPS); depois da correção do diretório dos binários de unidade (`TMP/units`, antes `TMP/<pkg>` colidia com o cache do seedc), `pass=76 fail=1`, restando só o flake pré-existente "Text file busy" do consumer HTTPS. O loop de unidades obedece `tests/units.txt`, `SEED_UNITS_DISCOVER`, `RUN_UNITS_EXTRA/OVERLAY/SIGN` e `KEEP_SEEDLIB_TMP` |
| `tests/gates.ps1` | `tests/gates/seed_gates.sd` | diferencial no Windows local: caminho com skips idêntico ao `.ps1` (import paths + shared lib + sxs majors, `gates: ok`); caminho do corpus com build-if-missing do tool reproduz o resumo da base (`cases=132 ok=129 breaks=2`) e registra `Windows PE corpus (exit 1)`; ramo `seed0` ausente (build via gcc) idêntico nos dois. Os sub-gates ainda em `.ps1` são invocados via `pwsh` localizado (PATH ou alias do WindowsApps, que `file_exists` não enxerga) até as fatias próprias |
| `tools/seed_project.ps1` + `tools/seed_wrapper.ps1` | `tools/seed/seed_project.sd` (ramo `win_main`, POSIX intacto) + `tools/seed/seed_wrapper.sd` | diferencial no Windows local: bateria do projeto idêntica ao `.ps1` (new/init com árvore e `seed.lock` byte-idênticos incl. CRLF, pkg resolve/verify/install, check/build miss+hit, run, test, doc/doc-check, tamper de dependência, usos/erros) com artefactos `myproj.exe` e `build/doc` byte-idênticos; bateria do wrapper em layout instalado simulado idêntica (`--version`, usos, arquivo direto, `-o`, `cache stat`); `tests/scripting/run.ps1` 26/26 com `seed_project.exe`. Extras: TOML/lock/snapshot-cache portados (o `.sd` POSIX era subconjunto), `seed_install` constrói `seed_project.exe` e `bin/seed.exe`, launchers `.cmd` sem PowerShell, template `DOCS.md` alinhado. O wrapper `.ps1` injetava `SEEDC_BIN` nos filhos; sem `setenv` na linguagem, o `seed_run` deriva o compilador de `SEED_ROOT` no layout instalado |

O gate final hoje lista **0** scripts `.sh`/`.ps1` no `seed-lang` (0 com
`seed-libs`) e **0** `.py` no `seed-lang` e no `seed-libs`.

`seed-libs/net/tests/net_dns_wire.sh` e
`seed-libs/http/tests/http_ipv6_only_consumer.sh` já foram portados: a
decisão de adicionar primitivas de servidor UDP ao runtime
(`net_udp_bind`/`recv_from`/`send_to`, IPv4 e IPv6) permitiu que os
fixtures fossem Seed, com os clientes reais exercitando a pilha. Do
mesmo modo, os testes de interop (`tls_interop.sh`, `http_tls.sh`) agora
usam **peers C+OpenSSL** em vez de Python, mantendo o oráculo TLS
independente da pilha Seed sob teste. O runner Windows também virou Seed
(`run-tests-windows.sd`), então não resta nenhum `.sh`, `.ps1` ou `.py`
nos dois repositórios.

Fase 7 entregue: `make script-gate` (também dentro de `gates-fast`)
conta `.sh`/`.ps1`/`.py` no `seed-lang` e no irmão `seed-libs` e falha
para arquivo fora da lista de exceções. A lista é exata nos dois
sentidos: arquivo não listado falha o gate, e exceção cujo arquivo sumiu
falha como obsoleta (para a lista não apodrecer). Hoje: seed-lang
0/0/0 e seed-libs 0/0/0. Irmão ausente é skip, não falha.

Os seis fixtures do seedc-net são C (`tests/seedc_net_fixtures/*.c`)
ligados ao gate via `spawn_c_fixture`, com diferencial byte a byte
contra os antigos `.py` (que foram removidos): eco IPv4/IPv6,
silencioso, os dois HTTP e o DNS com spoof. O gate não exige mais
`python3`, só `cc`, e o `seed-lang` ficou sem nenhum `.py`.

Dependências externas mais frequentes: `timeout` (375), `chmod` (234),
`sed` (225), `grep` (210), `rm` (186), `cmp` (142), `head` (120), `mktemp`
(109), `cc` (105), `openssl` (89), `cp` (82), `codesign` (60), `awk` (57),
`python3` (55), `sha256sum` (32), `readelf` (21), `otool` (20), `git` (14),
`objdump` (10), `zip` (8), `lipo` (7), `tar` (6), `gh` (via release).

## 3. Classificação e ordem de migração

| Classe | Exemplos | Dificuldade | Fase |
|---|---|---|---|
| Ferramentas estáticas | `concept_budget`, `surface_audit`, `doc_consistency`, `surface_coverage` | baixa | 1 |
| Projeto/instalação | `seed_project.ps1`, `seeddeps.sd`, `seed_install.sd`, `seed_units.sd`, `seed_project.sd` | média | 1 |
| Build/cache | `seedbuild.ps1`, `seed_compile.sd`, `native_compiler.sd` | média | 1-2 |
| Test runners nativos | `run_tests_native`, `negative_control`, `mutation`, `fuzz`, `limits`, `intersections`, `codegen_*` | alta (processos, diff, timeouts) | 2 |
| Testes de rede/TLS/HTTP | `seedc_net`, `http_*`, `tls_*`, `net_*` | alta (servidores, sockets, OpenSSL) | 2/5 |
| macOS | `macos_*`, `shared_lib_macos`, `release_toolchain` | alta (codesign/otool/lipo) | 3 |
| Windows | `windows_corpus.ps1`, `gates.ps1`, `machine.ps1`, `release_windows.ps1`, twins `.ps1` | muito alta (Win32, PE, assinatura) | 4 |
| seed-libs | `run-tests.ps1`, `net/http/tls` tests, `gcm_bench.sh` | média/alta | 5 |
| Python versionado | `tools/win64_dis.py` (portado), peers dos testes net/http/tls | média | 1/5 |
| Python inline | peers HTTP/TLS/UDP/DNS, portas, certificados | alta | 5 |
| Experimentos/site | `tests/compiler`, `devtime/harness`, `site/scripts` | baixa/média | 6 |

## 4. Capacidades que precisam existir em Seed

Pré-requisitos da trilha de scripting (Fase 0 de `SCRIPTING.md`), mais o que o
toolchain exige:

1. **Processos**: `run`, `capture`, `spawn`, pipes, timeout/kill, exit code,
   stdout/stderr separados, ambiente e cwd por processo.
2. **Filesystem**: mkdir/rm/rename/copy/symlink/stat/chmod/temp, path e glob.
3. **Texto/bytes**: split, trim, starts/ends, regex? (substituir `grep/sed/awk`
   nos casos simples), comparação binária (`cmp`), diff de texto.
4. **Hash**: SHA-256 (já em `seed-libs/crypto`) para cache/goldens; evitar
   `sha256sum`/`shasum` externos.
5. **JSON/TOML**: `seed-libs/json`; parser TOML de `seeddeps` (já em Seed).
6. **Rede**: `seed-libs/net/http/tls` para substituir servidores/clientes
   Python/OpenSSL onde possível; OpenSSL continua como interop externo.
7. **Concorrência**: tasks do Seed ou pool de processos para `-j`/paralelo.
8. **Assinatura/empacotamento**: invocar `codesign`, `signtool`, `tar`, `zip`,
   `lipo`, `objdump`/`readelf`/`otool` como processos.
9. **Windows**: FFI/Win32 para registro, recursos PE, version info, ícones,
   Authenticode (`release_windows.ps1`); ou delegar a `signtool`/`rc`.
10. **Sinais/traps**: para matar processos e limpar temporários.
11. **Cache de binários**: cada script/ferramenta compilada é instalada em
    `<cache>/seed/bin/scripts` com índice por conteúdo e TTL de ociosidade
    (24 h); só recompila quando fonte, imports, compilador, alvo ou flags
    mudam. O toolchain herda o cache de `SCRIPTING.md` §5.5, evitando
    recompilar centenas de ferramentas a cada execução.

## 5. Estratégia de migração (strangler)

Para cada script:

1. criar `tools/seed/<nome>.sd` com a mesma interface e saída;
2. rodar **diferencial**: script antigo × script Seed com os mesmos inputs,
   comparando stdout, stderr, exit code, efeitos no filesystem e performance;
3. trocar o Makefile/CI para chamar `seed <nome>` (ou `seed run tools/seed/...`);
4. manter o `.sh`/`.ps1` até a matriz dos três SOs ficar verde;
5. apagar o script antigo e o gêmeo `.ps1`;
6. adicionar um caso em `tests/scripting/` e atualizar docs.

Portão mecânico no final:

```sh
# deve falhar se existir qualquer .sh/.ps1/.py no toolchain
find tools tests bootstrap site -name '*.sh' -o -name '*.ps1' -o -name '*.py'
```

(`bootstrap/` só pode conter C/Makefile; nenhum `.sh`.)

## 6. Fases

### Fase 0 — Scripting (pré-requisito)

Entregar de `SCRIPTING.md`: shebang, `seed run FILE.sd`, cache, `args()`
completo, stdin/env/cwd/stderr, processo e fs mínimos. Sem isso, nenhum script
pode ser portado.

Aceite: `./script.sd` e `seed run script.sd` em Linux, macOS e Windows (via
`sdrun`), com args/stdin/env/exit/imports.

### Fase 1 — Núcleo do toolchain em Seed (Linux)

- CLI `seed` compilada de Seed (não shell) com `new/init/check/build/run/test/
  doc/pkg/script`.
- `seed_project` em Seed; `seeddeps`, `seed_units` e `seed_install` — **feitos**
  (`tools/seed/seeddeps.sd`, `tools/seed/seed_units.sd`,
  `tools/seed/seed_install.sd`).
- `seedbuild` frio direto por `seed0`; cache quente em Seed — **feito**
  (`tools/seed/seedbuild.sd`; `tools/seedbuild.sh` removido).
- Ferramentas estáticas: `concept_budget`, `surface_audit`,
  `surface_coverage` e `doc_consistency` (feitos).
- `seed` e as ferramentas rodam do cache de binários
  (`<cache>/seed/bin/scripts`, TTL 24 h); recompilam só quando o conteúdo
  muda, nunca a cada execução.
- Remover os `.sh` correspondentes e os `.ps1` gêmeos.

Aceite: `seed new/check/build/run/test/doc` no Linux sem shell; `make toolchain`
usa `seed0` direto; `make docs`/`surface` verdes.

### Fase 2 — Test runners Linux

- `seed_run` e `seed_test` — **feitos** (`tools/seed/seed_run.sd`,
  `tools/seed/seed_test.sd`; `tests/scripting` 39/39 e `seed_test_runner` verdes).
- `negative_control` — **feito** (`tests/gates/seed_control.sd`, 42 casos).
- `run_tests_native` — **feito** (`tests/gates/seed_native.sd`, corpus completo).
- `mutation` e `fuzz` — **feitos** (`tests/gates/seed_mutation.sd`,
  `tests/gates/seed_fuzz.sd`).
- `limits` e `intersections` — **feitos** (`tests/gates/seed_limits.sd`,
  `tests/gates/seed_intersections.sd`).
- `truncation` e `parked` — **feitos** (`tests/gates/seed_truncation.sd`,
  `tests/gates/seed_parked.sd`).
- `codegen-branch` e `frameless` — **feitos** (`tests/gates/seed_codegen_branch.sd`,
  `tests/gates/seed_frameless.sd`).
- `codegen-bce` — **feito** (`tests/gates/seed_codegen_bce.sd`).
- `codegen-division` — **feito** (`tests/gates/seed_codegen_division.sd`).
- `codegen-stori` — **feito** (`tests/gates/seed_codegen_stori.sd`).
- `codegen-sse2` — **feito** (`tests/gates/seed_codegen_sse2.sd`).
- `run_tests_native`, `negative_control`, `mutation`, `fuzz`, `limits`,
  `intersections`, `codegen_*`, `boot`, `strict`, `compiler`.
- Comparação binária/goldens, timeouts, paralelismo.
- Testes de rede/TLS nativos.

Aceite: `make gates` e `make libs` sem `.sh` no caminho; 365 casos + fuzz +
mutação verdes; self-host em ponto fixo.

### Fase 3 — macOS arm64

- Preparar `macmini`, `make toolchain CC=clang`, gates arm64.
- `macos_*`, `shared_lib_macos`, `release_toolchain` em Seed; `codesign`,
  `otool`, `lipo` via processo.
- Cache/signing de binários de script.

Aceite: matriz macOS sem `.sh`/`.ps1`; `macos-arm64-gates` e `libs` verdes.

### Fase 4 — Windows

- `seed.exe` compilado de Seed; `sdrun`/associação; sem `.ps1`.
- `windows_corpus.ps1` (94 KB), `gates.ps1`, `machine.ps1`,
  `release_windows.ps1`, `windows_corpus`, `shared_lib.ps1`, `sxs_majors.ps1`.
- Win32 FFI para registro/recursos/assinatura; ou `signtool`/`rc` externos.
- Paths/quoting/CRLF/console.

Aceite: corpus Windows completo sem `.ps1`; instalador/release funcionam.

### Fase 5 — seed-libs

- `run-tests.ps1`, testes HTTP/TLS e net/crypto restantes (o runner POSIX, o
  loop de unidades e o teste de hostname já são `seed-libs/run-tests.sd` e
  `seed-libs/net/tests/run_net_hostname.sd`).
- Servidores Python de teste substituídos por `seed-libs/http` onde possível;
  OpenSSL apenas para interop.
- Remover o Python inline: alocação de portas, certificados, UDP/DNS peers e
  servidores HTTP/TLS passam a helpers Seed ou `openssl s_server`.
- Portar `crypto/tests/ghash_clmul_model.py` para um modelo Seed (par de u64)
  ou substituí-lo por vetores determinísticos da própria lib de crypto.
- `make libs` sem shell.

Aceite: 42/44 pacotes nos três SOs; interop TLS; zero Python inline nos
runners.

### Fase 5.1 — Python versionado

- `tools/win64_dis.py` → `tests/gates/win64_dis.sd` (decodificador x86-64,
  `sys`/`struct` viram args/bytes/bit ops).
- `crypto/tests/ghash_clmul_model.py` → modelo Seed com `u64`/par de lanes.
- `REQUIREMENTS.md`: remover a linha “Python 3 opcional” depois dos ports.
- Diferencial: mesmos bytes de entrada → mesma saída textual; falhas iguais.

### Fase 6 — Experimentos, site e restos

- `site/scripts/*`.
- Substituir Makefile por `seed build` (opcional, Fase 7).

### Fase 7 — Makefile e CI (opcional, mas coerente)

- `seed build`, `seed test`, `seed gate` substituem alvos Make.
- CI YAML (não é `.sh`/`.ps1`) chama o binário `seed`.
- Gate de repositório: zero `.sh`/`.ps1`/`.py`.

## 7. Teste e aceitação

Matriz por script migrado:

- mesmo input, mesmo output/exit/arquivos;
- Linux `evolua` (x86_64), macOS `macmini` (arm64), Windows local;
- caminhos com espaço/Unicode, CRLF/BOM, env, cwd, stdin;
- timeout/sinal/interrupção;
- performance: startup do script e tempo total do gate sem regressão >10%;
- cache de compilação de scripts com hit/miss.

Aceitação global:

1. zero `.sh`/`.ps1`/`.py` em `tools/`, `tests/`, `bootstrap/`,
   `site/` e `seed-libs/`;
2. cold bootstrap: `cc` + `bootstrap/` → `seed0` → `seedc` → `seed`, sem shell;
3. `make gates`, `make libs`, `make docs`, gates macOS e corpus Windows verdes;
4. self-host em ponto fixo; versões/tag assinadas;
5. docs atualizados e `CHANGELOG` com a migração.

## 8. Riscos

| Risco | Mitigação |
|---|---|
| Windows: Win32/PE/assinatura no PowerShell | FFI Win32 ou `signtool`/`rc` externos; fase isolada |
| Diferenças de shell (globs, pipes, quoting) | biblioteca de processo/glob; testes com espaços/aspas |
| Python embutido nos testes | substituir por Seed HTTP/TLS; manter Python só como interop opcional |
| Performance de centenas de scripts | cache de compilação + binário `seed` persistente |
| Cold bootstrap circular | fronteira C/seed0 explícita; sem cache no cold path |
| Regressão silenciosa nos gates | diferencial obrigatório antes de apagar o script |
| macOS assinatura/Gatekeeper | codesign ad-hoc, teste em imagem limpa |
| Makefile ainda chama shell | portão `grep` nos alvos + fase 7 |
| Scripts inseguros/quoting | `ArgumentList`, validação, cache 0700 |

## 9. Ordem imediata

1. ~~Executar a Fase 0 de `SCRIPTING.md` (script mode Linux).~~ Feito; script
   mode validado nos três alvos.
2. ~~Portar `tools/concept_budget.sh` como primeiro diferencial.~~ Feito:
   `tests/gates/concept_budget.sd` substitui o shell com saída idêntica.
3. ~~Portar `surface_audit`/`surface_coverage`/`doc_consistency`~~ Feito.
4. Portar `seed_project.sh` → `seed_project.sd` e o CLI `seed`.
5. ~~Portar `seedbuild` e remover `seedbuild.sh`.~~ Feito: `seed0` interpreta
   `tools/seed/seedbuild.sd` no frio e `seedc` no quente, com o mesmo cache.
6. Seguir a tabela da seção 3.
7. **Consolidação com `EXPRESSIVENESS.md` (2026-12-06):** a branch
   `feat/expressiveness` foi incorporada à `main` (cherry-pick `d6b657c` do
   commit único restante, idiom de rebuild de `Map`); a worktree de composição
   está arquivada como fonte e o diff não-commitado em `cg_expr.sd` foi
   avaliado no `macmini`: a guarda de closures saiu (gate arm64 verde); a de
   fn-values permanece até o tradutor aceitar a forma `0f 11`.
   Ordem conjunta: fechar a Fase 2 (suítes restantes de `tests/*.sh`) →
   Fase 3 macOS nos dois hosts Apple → ports Python da Fase 5.1 → milestone de
   decisão E4/E5 (fold do `flat_tree` / chave do `sortfield`) → Fase 4 Windows
   (gêmeos `seed_run`/`seedbuild`, depois `windows_corpus`, por último
   `seed_project`/`seed_pack`) → Fase 5 `seed-libs` → Fase 6/7. Uma fatia de
   linguagem OU uma migração de suite por vez no mesmo subsistema, com o
   diferencial desta seção e a checklist do `EXPRESSIVENESS.md` §13.

## 10. Não objetivos

- Eliminar o compilador C (`seed0`) ou o `cc` do bootstrap.
- Eliminar ferramentas externas de sistema (git, openssl, codesign, tar).
- Reimplementar Bash/pipelines dentro da linguagem.
- Garantir compatibilidade binária de cache entre versões.
