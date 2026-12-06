# Windows port — plano de backends por sistema operacional

Estado: proposta revisada após análise crítica (2026-11-25). Nenhuma mudança de
código até o M0. Inventário medido em `C:\dev\seed` (cópia de
`evolua:/opt/sandbox/seed` feita em 2026-11-25, 4395 arquivos, sha1 dos fontes
conferidos contra o host). Os números de inventário abaixo são estimativas; o M0
deve regenerá-los por script antes de medir esforço.

## 1. A decisão de desenho

Os dois eixos candidatos não custam igual:

| eixo | quantidade real de acoplamento | veredito |
|---|---|---|
| SO (formato de executável + serviços + ABI de fronteira) | ~112 emissões de `0f 05` + 2 escritores de cabeçalho (medido) | **é isto que falta** |
| ISA (uma segunda arquitetura além de x86-64) | papéis de registrador usados 675× em `cg_*.sd` + ModRM em `encode.sd` | **não fazer agora** — não há segunda CPU-alvo |

Recomendação: um **módulo irmão por SO** (exatamente o que `compiler/target.sd:11`
já prescreve — "A second target would add a sibling module, not a branch in the
walker") e **um único emissor x86-64**. A grade SO × arquitetura só se justifica
no dia em que existir um segundo ISA real para mirar; adiantá-la é pagar 675
sítios por algo que nenhum usuário pede.

Boa notícia estrutural: o stage-0 em C usa apenas `stdio/stdlib/string/errno/setjmp`
e escreve saída com `fwrite` (`bootstrap/interp.c:644`) — nenhum `fork`, `execve`,
`mmap` ou `unistd.h`. Ele compila com MinGW/MSVC sem tocar uma linha, então o port
vive inteiramente no emissor de cabeçalho e nos stubs de runtime.

## 2. Inventário do acoplamento (o que precisa mudar de dono)

**Contêiner (2 funções, 1 chamada)**
- `compiler/runtime.sd:1363` `emit_header` — ELF64 estático: 3 `PT_LOAD`/`PT_NOTE`
  e o note PVH multiboot (`NOTE_TYPE_PHYS32_ENTRY`).
- `compiler/runtime.sd:1424` `emit_dynamic_header` — ELF64 dinâmico: `PT_PHDR`,
  `PT_INTERP`, código em `DYNAMIC_CODE_OFF = 432`.
- Único chamador: `compiler/checker.sd:4199`.
- Fatos no `compiler/target.sd:14-53`: identidade, geometria de cabeçalho, flags
  W^X, `VADDR = 0x400000`, `CODE_OFF = 272`, note PVH.

**Serviços de SO — ~80 sítios em stubs de `compiler/runtime.sd` (41 funções `emit_rt_*` medidas)**

| grupo | sítios | stubs |
|---|---|---|
| morte/saída | 2 | `emit_rt_die` |
| arquivo (open/read/write/close/fstat) | 15 | `emit_rt_read_file_body`, `emit_rt_read_file_beneath`, `emit_rt_write_file` |
| `read_dir` (getdents64/fstatat) | 5 | `emit_rt_read_dir_soft` |
| heap (mmap) | 1 | `emit_rt_alloc` |
| rede IPv4/IPv6, TCP/UDP, poll, timeouts | 56 (estimativa) | 18 stubs `emit_rt_net_*` (medido) |
| aleatoriedade (getrandom) | 1 | `emit_rt_net_random_u16` |

**Serviços de SO — ~30 sítios dentro do codegen (`compiler/cg_*.sd`, `checker.sd`) (medido: 3+6+15+6)**
- stdout/`print`: `cg_io_tasks.sd:245,296,554,561,588,596`, `cg_control.sd:1432,1436,1467,1473,1485`
- arquivo: `cg_memory.sd:738,1164,1195`
- threads (`mmap`+`clone`+`arch_prctl`+`exit`): `cg_io_tasks.sd:942,1037,1114,1127,1137,1284,1296,1307`
- `exit`: `cg_expr.sd:2670`; `nanosleep`: `cg_expr.sd:2215` (literal `35`, não constante)
- stub de runtime: `checker.sd:4478,4649`

**Instrução `syscall` (`0f 05`)** — 3 pontos de emissão: `cg_expr.sd:2216,2671,3148`.

**Escapamento de linguagem que é Linux por construção** — o builtin
`syscall(num, a1..a6)` (`cg_expr.sd:3125`, arity 7) documenta números de syscall
Linux na superfície da linguagem. Decisão em §4.1.

**Chamadas de SO que não têm tradução 1:1**
- `clone(...)` sem TLS com `r15` como ponteiro de tarefa (`target.sd:100` e
  `CLONE_THREAD = 0x10f00`) → `CreateThread`; os papéis em `r12`–`r15` são
  callee-saved no Win64, então o esquema sobrevive.
- `mmap` anônimo → `VirtualAlloc`; `O_WRONLY|O_CREAT|O_TRUNC = 577` →
  `CreateFileW` com `GENERIC_WRITE`/`CREATE_ALWAYS` (e caminho ANSI → UTF-16).
- `getdents64` + `struct stat` de Linux (`STAT_BYTES = 144`, `STAT_SIZE_OFFSET = 48`,
  `target.sd:48-49`) → `FindFirstFileW`/`WIN32_FIND_DATAW`; **nada** do layout de
  `stat` é reutilizável.
- sockets: fd é `int` no Linux e `SOCKET` (`UINT_PTR`) no Windows, mais
  `WSAStartup` obrigatório; os 56 sítios de rede precisam de uma inicialização de
  processo que hoje não existe.
- note PVH multiboot (`--boot`): não tem equivalente, é alvo bare-metal.

**Fronteira de ABI (a parte barata, e é preciso dizer por quê)**
As chamadas Seed→Seed são internas e podem manter a convenção atual. Só os stubs
que chamam kernel32/WS2_32 precisam do Win64: 4 primeiros inteiros em
`rcx/rdx/r8/r9`, 32 bytes de *shadow space*, callee-saved `rbx/rbp/r12-r15`.
`rdi/rsi` (papéis `REG_ARG0/REG_ARG1`) são caller-saved no Win64 — mas já são
destruídos hoje por `syscall`, então a disciplina existente não muda. **Conclusão:
os 675 sítios de papel de registrador ficam intactos.**

**Ferramental de gate que é Linux** — 20 scripts (`Makefile`, `tests/*.sh`,
`tools/*.sh`, `tests/bootstrap/*.sh`) assumem `cc`, e há 6 usos de `readelf`
(`-l`, `-d`, `-s --wide`) e 2 de `objdump -d`, todos verificando bytes de ELF.

**Seleção de alvo hoje** — `seedc` só entende `--boot` e `--check`
(`compiler/seedc.sd:577,581`). Não existe `--target`; `target.sd` é consumido por
nome de constante, não escolhido em tempo de execução.

## 2.5 Riscos não endereçados (descobertos na análise)

Três problemas estruturais não aparecem nas listas de risco do §2 e precisam ser
fechados antes dos marcos que os tocam:

1. **Seleção de alvo em tempo de execução vs `import` estático.** `seedc.sd:543`
   faz `import "target.sd";` em tempo de compilação; a linguagem não tem
   pré-processador nem import condicional. A única chave de tempo de execução
   hoje é `g_bare` (altera comportamento, não constantes). Para ter
   `--target` de verdade num único `seedc`, é preciso importar *ambos* os
   módulos com constantes prefixadas (ex.: `WIN_VADDR`) e um seletor global —
   o padrão que §1 diz evitar ("não um ramo no walker"), mas inevitável se o
   binário for único. Alternativa: compilar `seedc` por alvo (dois binários),
   o que quebra a ideia de `--target` e duplica o gate de self-host. **Decidir
   antes do M0**, por escrito, em `DECISIONS.md`.

2. **Desk por thread via FS/GS.** Em Linux não-bare, `emit_desk_load`
   (runtime.sd:1488) lê o desk de `gs:[0]`, programado por
   `arch_prctl(ARCH_SET_GS)` em `checker.sd:4473`. Isso é o que dá a cada thread
   sua própria arena (N5.2 S3). No Windows não há `arch_prctl` e o segmento GS é
   gerenciado pelo SO (TEB em `gs:[0x30]`). Alternativas: TLS do PE
   (`IMAGE_DIRECTORY_ENTRY_TLS`) ou `TlsAlloc`/`TlsSetValue` em runtime, com
   custo de chamada de API por acesso ao desk — o caminho quente do alocador.
   **Este é o risco mais alto do port**, maior que Winsock. Exige protótipo de
   custo antes de prometer M4.

3. **Arranque de thread não herda registradores.** O esquema atual
   (`cg_io_tasks.sd`, linhas ~1125–1138) depende de `clone` retornar 0 no filho
   com os registradores do pai preservados (`r13` já aponta para o record).
   `CreateThread` não herda registradores: o procedimento de thread recebe um
   único parâmetro em `rcx` (Win64) e o restante é indefinido. É preciso passar
   o record como `lpParameter` e ter um prólogo que mova `rcx → r13` (e
   `rbx`/`r12` conforme necessário) antes de chamar o stub — o mesmo para os
   block runners do `parallel for`. Factível, mas é mais do que "r15 como hoje,
   sem TLS".

Itens menores, mas que precisam entrar nas listas de arquivos:

- **Convenção de erro de `VirtualAlloc` vs `mmap`:** o codegen checa `mmap` com
  `cmp rax, -4095` (cg_io_tasks.sd ~1116); `VirtualAlloc` retorna `NULL`. Seis
  sítios (heap, task stack, mmio) precisam de checagem reescrita.
- **`_start` Windows não está na lista de arquivos tocados** (M3/M4), mas
  precisa existir: init de Winsock antes de `main`, desk por thread, e
  `ExitProcess`/`TerminateProcess` no lugar de `exit`.
- **Self-host no Windows:** M1 roda o interpretador, mas o self-host real
  (compiler) exige `seed0.exe` (Windows) compilando `seedc.sd` para `seedc.exe`
  Windows — o que por sua vez exige o runtime portado (M2/M3) *antes*. Falta um
  marco intermediário ou dobrar esse critério no M2.

## 3. Decomposição proposta

```
compiler/target.sd              (existe)  fatos linux-x86-64
compiler/target_windows.sd      (novo)    irmão: PE/COFF, Win32, layout WIN32_FIND_DATA
compiler/os_call.sd             (novo)    uma única forma de "chamar o SO"
                                            -> syscall+registros no linux, -> chamada de API no windows
compiler/runtime.sd             (muda)    stubs param pela camada os_call; 2 escritores de cabeçalho
                                                     viram despacho de alvo
compiler/checker.sd:4199        (muda)    escolhe o escritor de cabeçalho pelo alvo
compiler/cg_io_tasks.sd         (muda)    threads: mmap/clone vs VirtualAlloc/CreateThread
tests/, tests/bootstrap/        (muda)    conjuntos de golden por alvo
```

Invariantes não negociáveis, na ordem:
1. **M0 é um refactor puro**: nenhum byte do ELF linux muda. Prova: os shas dos
   exemplos do corpus idênticos aos atuais + `differential.sh` verde + os 581
   casos OpenSSL.
2. O alvo novo nunca toca o emissor x86-64: se um sítio exigir mudar encoding, é
   sinal de que o eixo errado foi cortado — volta para discussão.
3. Cada marco termina com um programa rodando no Windows e comparando **saída de
   bytes** com a contraparte Linux, não com "compilou".

## 4. Marcos

**M0 — seletor de alvo, sem segundo alvo.** Primeiro fechar, por escrito em
`DECISIONS.md`, a decisão de compile-time vs runtime (§2.5 item 1). Com isso
definido:
- se compile-time: dois binários `seedc`, import inalterado, gate de self-host
  duplicado;
- se runtime: importar `target_windows.sd` com constantes prefixadas (ex.:
  `WIN_VADDR`) mais seletor global `g_target`, custo ~300–500 linhas (não 150).

`target_windows.sd` nasce vazio-ospoto; `--target=linux|x86-64-elf` explícito,
default atual. Decisões de projeto que precisam sair daqui:
- *4.1 política do builtin `syscall`*: **recusar por alvo** (erro de checagem
  "syscall is available on the linux target"), não reinterpretá-lo como chamada
  Win32 — reinterpretar vazaria o mecanismo de import para a linguagem. Custo: a
  superfície validada passa a ser condicional a alvo, o que é invisível para
  `concept_budget.sh` (ele conta nomes). Exige linha em `LANGUAGE.md §7.1`,
  entrada em `DECISIONS.md` (igual à mudança de contrato do GHASH) e uma métrica
  de budget *por alvo*.
- *4.2 layout de goldens*: os `tests/bootstrap/goldens/corpus/*.sha` são sha256 de
  **bytes de ELF**. Segundo alvo ⇒ diretório por alvo `corpus/<alvo>/NN.sha`
  (recomendado, mais simples de diff e de `git log`) ou sufixo `NN.<alvo>.sha`.
  Isso é decisão de gate, não de código; registrar antes do M2.
- *4.3 inventário regenerado por script* (não copiado deste doc) antes de medir
  esforço.

Gate de M0: byte-exato do ELF Linux (sha256 do corpus + `differential.sh` +
581 casos OpenSSL) **mais** `concept_budget` por alvo verde.

**M1 — stage-0 nativo.** Compilar `bootstrap/*.c` com MinGW-w64 (`cc` existe, então
`make -C bootstrap seed0` deve funcionar quase tal-qual) e rodar o *interpretador*
no Windows. Gate: os positivos de `tests/bootstrap/positive/*.sd` produzem stdout
byte-idêntico ao dos `.out` atuais (esses goldens são texto, não ELF — valem como
prova de que o interpretador é determinístico entre plataformas).

**M1.5 — self-host mínimo (critério de saída adicional).** `seed0.exe` (Windows)
compila `tests/compiler/seedc.sd` para um `seedc.exe` Windows que compila e roda
`hello world`. Isto exige o runtime portado (M2/M3), então na prática M1.5 fecha
depois de M2/M3; registrá-lo como critério de saída evita declarar M1 concluído
sem provar que o *compilador* roda no Windows.

**M2 — PE/COFF do shape estático.** `emit_header` com irmão PE: `IMAGE_DOS_HEADER`
+ `IMAGE_NT_HEADERS64` + seções `.text` (RX) / `.data` (RW), base `0x400000`
(`/FIXED`, consistente com o ELF; se o loader recusar a base baixa, abrir mão e
registrar em `DECISIONS.md`), `IMAGE_FILE_RELOCS_STRIPPED`, entry point RVA.
**Decisão de import**: (a) IAT real com `kernel32.dll` (cabeçalho maior, nada de
código de runtime, depende de o loader resolver) ou (b) walk de PEB→`Ldr`→exports
(zero imports, ~100 linhas de runtime, técnica conhecida mas arriscada). Recomendo
(a) primeiro: mantém o runtime pequeno e o `emit_header` é justamente o lugar
que já faz contabilidade de bytes.
Gate: `hello world` compilado por `seed0.exe` produz um `.exe` que roda no Windows
com a mesma saída do ELF Linux.

**M3 — três serviços, sem rede nem threads.** `WriteFile`/`ReadFile` (stdout,
`print`), `CreateFileW`+`GetFileSizeEx` (arquivos, `read_dir`), `VirtualAlloc`
(heap, com checagem `NULL` em vez de `-4095`), `ExitProcess`/`TerminateProcess`
(`die`, `exit`). Inclui a barreira UTF-16 nos caminhos e o `_start` Windows
(init antes de `main`). Inclui também o **protótipo de desk por thread via TLS**
(§2.5 item 2): medir o custo de `TlsAlloc`/TLS do PE antes de prometer M4; se o
custo for inaceitável, reabrir a decisão (TLS vs global com indireção) em
`DECISIONS.md` antes de seguir.
Gate: equivalente do `tests/run_tests_native.sh` no Windows (sem as legs de rede e
`parallel_for`) **mais** o gate autoritativo de cripto rodando no `.exe` Windows:
os 581 casos de `seed-libs/crypto/tests/differential.sh` com OpenSSL do Windows,
byte a byte contra os mesmos fixtures do Linux. Para OpenSSL, comparar primeiro
contra os **fixtures vetoriais já no repo** (zero dependência nova); vcpkg/build
próprio só se os fixtures não cobrirem o caminho (ex.: TLS). Se criptografia
bater em ambas as plataformas, o port é confiável; se não bater, nada abaixo
disso serve como evidência.

**M3.5 — protótipo de thread (gate de risco).** Antes do M4 completo, provar num
programa mínimo: um `spawn` com argumento escalar que roda no Windows, com prólogo
de registradores (record em `lpParameter` → `r13`/`rbx`) e desk via TLS medido no
M3. Gate: stdout byte-idêntico ao ELF Linux para um caso de `spawn`/`join`.
Se esse protótipo não fechar, M4 não começa.

**M4 — threads e sockets.** `CreateThread` (com prólogo de registradores, record
vindo de `lpParameter`), `SleepEx` para `nanosleep`, `RtlGenRandom`/`BCryptGenRandom`
para `getrandom`, Winsock2 com `WSAStartup` no `_start` Windows, `SOCKET` de 64
bits nos 56 sítios de rede. Gate: `tests/parallel_for.sh` e `tests/seedc_net.sh`
equivalentes, e `X25519`/`GCM` do `bench/measure.sh` rodando no Windows para que a
comparação de desempenho entre plataformas tenha número (histórico exige medição,
não projeção).

**Fora de escala.** Segundo ISA (aarch64), `--boot`/PVH no Windows, `.ko`/driver.

## 5. Esforço por marco (tamanho do trabalho, não prazo)

| marco | arquivos tocados | linhas novas ~ | risco |
|---|---|---|---|
| M0 | `target.sd`, `target_windows.sd`, `seedc.sd`, `checker.sd`, `LANGUAGE.md`, `DECISIONS.md` | 300–500 | baixo — refactor com gate de byte-exato, mas escopo depende da decisão compile-time vs runtime (§2.5 item 1) |
| M1 | `bootstrap/Makefile`, driver de teste PowerShell/sh | 60–120 | baixo — C já é portável; driver de teste para 132 scripts é o maior custo |
| M1.5 | self-host mínimo (`seed0.exe` → `seedc.exe`) | 80 | **médio** — exige runtime portado (M2/M3) |
| M2 | `runtime.sd` (2 escritores), `target_windows.sd` (PE) | 300–400 | **médio** — contabilidade de offsets de PE, base `/FIXED` |
| M3 | `os_call.sd`, stubs de `runtime.sd`, 3 de `cg_*.sd`, `_start` Windows, protótipo de desk TLS | 500–700 | **médio** — caminhos UTF-16, `stat` layout, TLS do desk |
| M3.5 | protótipo de thread (prólogo de registradores + desk TLS) | 120 | **alto** — prova o risco maior antes do M4 |
| M4 | `cg_io_tasks.sd`, 18 stubs `emit_rt_net_*`, `_start` (Winsock init) | 900–1100 | **alto** — Winsock, largura de `SOCKET`, prólogo de thread |

## 6. Perguntas em aberto antes de M2 (com resposta sugerida)

1. `syscall` por alvo: **recusar** (recomendado) — não reinterpretar como chamada
   Win32. O erro de checagem deve citar o alvo ativo.
2. Import: **IAT real** (recomendado) — manter até haver evidência de que PEB walk
   é necessário (não há).
3. ASLR: **`/FIXED` primeiro** (base `0x400000`), registrar em `DECISIONS.md`;
   abrir mão só se o loader recusar a base baixa.
4. Goldens: **diretório por alvo** (`corpus/<alvo>/NN.sha`) — mais simples de diff
   e de `git log`; sufixo polui nomes e complica o gate.
5. OpenSSL no Windows: **comparar primeiro contra os fixtures vetoriais já no repo**
   (zero dependência nova); vcpkg/build próprio só se os fixtures não cobrirem o
   caminho (ex.: TLS). Mantém o gate reproduzível em CI.

## 6.1 Decisões que precisam sair antes do M0 (novas, da análise)

6. Compile-time vs runtime para o alvo (§2.5 item 1).
7. Desk por thread no Windows: TLS do PE vs `TlsAlloc` vs global com indireção
   (§2.5 item 2) — protótipo de custo no M3.
8. Prólogo de registradores no arranque de thread (§2.5 item 3) — protótipo no
   M3.5.
