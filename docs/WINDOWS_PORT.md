# Windows port — operating system backend plan

**Support level:** supported subset (beta), not full parity. See
[WINDOWS_SUPPORT.md](WINDOWS_SUPPORT.md) for the API matrix and
[PLATFORMS.md](PLATFORMS.md#support-levels) for the definitions.

> File/line references to `checker.sd` and `runtime.sd` below predate the
> 2026-12-09 split: those files are now `ck_*.sd` / `compile_driver.sd`
> and `rt_*.sd`. The audits remain valid as history of the state they
> measured.

> **Windows path (2026-12-07).** The Windows tooling is Seed:
> `tools/seed/seedbuild.sd`, `tests/gates/seed_windows_corpus.sd` and
> `seed-libs/run-tests-windows.sd`; the installer is `tools/seed/seed_install.sd`
> run by `bootstrap\seed0.exe`, and the installed `seed` launcher is the
> generated `seed.ps1` (so PowerShell 7 is required to run it). Git Bash, MSYS2,
> GNU make and the POSIX shell tools are **not** part of the Windows contract;
> they remain the Linux/macOS path.
> Historical sections below may mention `windows_corpus.sh` and Git Bash
> measurements; that runner is retired and those numbers are historical, not
> the current support contract. Use [`WINDOWS_POWERSHELL.md`](WINDOWS_POWERSHELL.md)
> for the current commands.

## Import paths with Windows separators (fixed 2026-12-03)

`seedc compiler\seedc.sd ...` used to fail with
`seedc: I/O error or file too large`: `dir_of`/`path_norm` only split on `/`,
so the import directory prefix was lost and every `import` was looked up in the
current directory. `bootstrap/parser.c` had the same `strrchr('/')` assumption,
so the C stage-0 interpreter failed the same way.

Both layers now accept `/` and `\`; `path_norm` canonicalizes to `/` (which
Windows file APIs accept) and protects `C:`/UNC roots from `..`. Validated on
Windows x86-64:

```text
seedc --check compiler\seedc.sd        ok
seed0.exe compiler\seedc.sd -- ... windows   builds the compiler (C bootstrap)
gen3(seedc.sd) twice                   byte-identical
gen3(seedc.sd) == gen4                 fixed point
varint checksum random format hash pool flat_tree datetime   8/8
```

The PE VERSIONINFO resource embeds the output file's basename, so a
byte-identical Windows fixed point uses a stable output name (the build cache
does the same with `compiler.bin`); unlike the raw ELF/Mach-O images, two
different `-o` names are not byte-identical. Linux/macOS imports and the
macOS arm64 self-host gate remain green with the shared `parser.sd` change.
The regression is `tests/windows_import_path.ps1` (run by `tests/gates.ps1` as
"Windows import paths (backslash)").

## Current status and next steps (2026-11-26)

M3.5 is complete and committed as `e5ecb51` (`feat(windows): add Seed task
threads`). Windows supports Seed-only `spawn`, `join`, implicit task-scope
waits, and `parallel_for`. Windows supports regular-file and directory
services inside tasks. Concurrent handle allocation and retirement are
synchronized, and directory enumeration state is stored per descriptor.

M4 FFI/TLS is complete and committed as `4bf7aea` (`feat(windows): add native
FFI and CRT task TLS`). The PE import table supports multiple DLLs, extern calls
use the Win64 register and stack argument ABI, and Windows tasks that call
native code use `_beginthreadex` to initialize CRT thread-local state. A
permanent native DLL fixture covers two- and six-argument calls, pointer
arguments, and TLS isolation across concurrent tasks.

M5 now includes tested IPv4 and IPv6 loopback TCP slices: `net_listen`,
`net_connect`, `net_listen6`, `net_connect6`, `net_accept`, `net_read`,
`net_try_read`, `net_try_write`, `net_set_timeout`, and `close` use Winsock
through a bounded table of synthetic Seed descriptors.
`WSAStartup` runs before `main`, and Linux socket levels/options are translated
where their Winsock values differ. `net_wait_readable` maps the two-entry Linux
poll shape to native `WSAPOLLFD` records and `WSAPoll`. `net_random_u16` uses
`BCryptGenRandom`. Windows `net_connect` and `net_connect6` use nonblocking
connect plus `WSAPoll` and `SO_ERROR`, with a ten-second upper bound. Advanced
socket operations remain unavailable on Windows. The four UDP
exchange builtins support IPv4 and IPv6, both with the default two-second
timeout and the explicit 1–600000 ms timeout. They use connected Winsock
datagram sockets, translate IPv6 address families, apply receive timeouts, and
close their synthetic descriptors on success and failure.

The address-based IPv4 overloads `net_listen(address, port)` and
`net_connect(address, port)` are also supported. The generic `write` builtin
dispatches synthetic socket descriptors to Winsock `send`. Generic Linux
`syscall(...)` requests return `-ENOSYS` on Windows and emit no Linux syscall
instruction. The narrowly adapted signal-control calls used by the HTTP
supervisor are the exception.

The Windows backend implements `net_dup` and the `net_accept_wait` and
`net_accept_wait_signal` paths with `WSAPoll` and nonblocking `accept`. Socket
table allocation, duplication, and close use an atomic lock; duplicated
descriptors share a native `SOCKET`, and closing one descriptor preserves the
socket while another duplicate remains live. The corpus covers that ownership
behavior and two concurrent accept workers, including blocking reads and
writes on accepted client sockets. Native `SetConsoleCtrlHandler` captures
`Ctrl+C` and `Ctrl+Break`; signal-aware poll waits are bounded to 100 ms so
they can observe the handler flag. The companion HTTP module served two routes
through its reusable worker supervisor and shut down cleanly after a native
`Ctrl+Break` event. The signal read adapter returns the Linux
`signalfd_siginfo` byte count expected by the HTTP library; it does not fill in
Linux-specific signal metadata.

The companion `net` library's explicit-resolver DNS functions compile against
these UDP builtins; A and AAAA queries passed a local mock-resolver check.
Windows system DNS maps `/etc/hosts` to the native hosts file and synthesizes
`/etc/resolv.conf` from active adapters' DNS servers. The corpus verifies
localhost lookup and a hostname-based `web_crawl` over loopback. The companion
HTTP and web modules compile for Windows.
Local loopback checks passed for the HTTP client, one-shot route server, and
IPv4 same-host crawler. Reusable multi-worker HTTP serving passed local
loopback integrations through both the shutdown-listener API and native
`Ctrl+Break` handling. Generic Linux `syscall(...)` requests still return
`-ENOSYS` on Windows; only the signal-control calls used by the HTTP supervisor
are adapted.

Windows HTTPS uses the supported Win64 FFI with OpenSSL 3 DLL imports. Linux
library names `libssl.so.3` and `libcrypto.so.3` resolve to
`libssl-3-x64.dll` and `libcrypto-3-x64.dll`; the Windows backend also adapts
the socket descriptor and the TLS module's `fcntl`/`poll` calls. The corpus
checks a trusted HTTPS exchange between Seed's TLS client and server, rejects
an untrusted CA and a hostname mismatch, and serves two concurrent Seed clients
through the HTTPS worker pool. It also verifies a relative same-origin redirect,
redirect-limit enforcement, and a bounded HTTPS request timeout that returns
HTTP 408. The OpenSSL runtime DLLs must be available beside the executable or
on the Windows DLL search path.

The `79_parallel_reduce` stage-0 compiler failure was caused by passing AST
`kids` fields directly to `get(ref ...)`, which requires a local list variable.
The checker and emitter now bind those lists locally; the example compiles for
both Linux ELF and Windows PE and produces the expected reduction result.

The Win32 stream error mapping audit found and fixed an inverted `cmov` operand
encoding that made recognized errors fall through to `EIO`. The
`invalid_handle_read` regression now verifies `ERROR_INVALID_HANDLE` maps to
`EBADF`; the locked-file regression verifies `ERROR_LOCK_VIOLATION` maps to
`EACCES`. Commit `3441d03` contains the fix, fixtures, corpus updates, and
support-matrix changes.

Next steps, in order:

1. Continue adding deterministic error fixtures when Windows can produce them
   without machine-state side effects. `open_directory_failure` and
   `open_sharing_failure` cover two open-time `EACCES` causes;
   `read_dir_file_failure` verifies `ERROR_DIRECTORY` maps to `ENOTDIR` when
   `O_DIRECTORY` targets a regular file;
   `ERROR_HANDLE_DISK_FULL` cannot be safely forced by filling a volume, and
   open-path `ERROR_INVALID_HANDLE` has no reproducible trigger yet.
2. Keep stress coverage for concurrent task file and directory operations as
   the supported surface grows. The general `seed-libs/io` epoll event loop
   remains Linux-only, with its Windows signal adapter limited to HTTP
   shutdown.

The API-by-API Windows boundary and current runtime coverage are listed in
[`WINDOWS_SUPPORT.md`](WINDOWS_SUPPORT.md).

Current validation: the Windows corpus with instruction decoding reports
**124 successful cases, 1 expected refusal, 0 gaps, 0 breaks, and
0 skips**. The `net_tcp` case verifies IPv4 listen/connect/accept, readiness
polling, a 250 ms receive timeout, payload send/receive, and descriptor close.
The new `net_ipv6` case verifies `::1` listen/connect/accept, readiness
polling, payload exchange, and descriptor close. The `net_udp` and `net_udp6`
fixtures each exchange a datagram with a native
Winsock loopback peer and verify the reply bytes. The former corpus gap was
`79_parallel_reduce`; its stage-0 list-borrow issue is fixed below.
`net_tcp_addr` covers the address overloads and
socket `write`; `task_close` covers closing an owned descriptor in a child;
`open_directory_failure` verifies `ERROR_ACCESS_DENIED` to `EACCES`, and
`open_sharing_failure` verifies `ERROR_SHARING_VIOLATION` to `EACCES`;
`read_dir_file_failure` verifies `ENOTDIR` for a regular file;
`task_directory_services` repeats eight concurrent directory enumerations and
beneath reads across distinct roots;
`system_dns` and `web_crawl_system_dns` verify Windows hosts/resolver mapping;
`http_windows` verifies a plain HTTP client and route server over loopback;
`openssl_tls` verifies OpenSSL FFI; `http_tls_windows` checks trusted HTTPS,
untrusted-CA rejection, and hostname validation; `http_tls_concurrent` checks
two concurrent clients through the HTTPS worker pool. `79_parallel_reduce` now
passes the stage-0 compiler and Windows corpus. `http_tls_redirect` covers
relative same-origin redirects and zero-redirect limits; `http_tls_timeout`
checks the 300 ms request deadline and HTTP 408 response. `syscall_unsupported`
checks the Windows `-ENOSYS` result. The stage-0
differential gate reported **`fails=0`** when these slices were written; on
this tree as of 2026-11-28 it measures **`fails=90` of 90**, because the goldens
were never re-recorded after the codegen fixes that followed — see §0.8. The
Windows fixture gate (`pwsh -File tests/windows_corpus.ps1`) is green:
**cases=125, ok=124, refused=1, gaps=0, breaks=0**.
The Linux `tests/ffi.sh` harness could not start because
Git Bash could not create its cache directory under `/tmp` in this Windows
environment; the Windows DLL fixture validates the corresponding Win64 ABI
and CRT TLS path directly.

Estado: **revisão 3** (2026-11-25), após medir as duas árvores (Windows × `evolua`)
e recontar as emissões de `syscall`, os stubs `emit_rt_*` e os sítios `gs` com
padrão exato e por função. §2.7 é novo (equivalências de plataforma: `syscall`
→ API/IAT, `.so` → DLL, ELF64 → PE/COFF); §1, §2, §2.5-2, §3, §5, §6 e §8
foram corrigidos onde a medição divergiu do texto. Revisão 1 arquivada em
`WINDOWS_PORT.rev1.md`; a revisão 2 está no histórico (`c1448fb`). Nenhuma
mudança no emissor x86-64/ELF até o M0. Os números desta revisão são medidos (não
estimados), por script, e o padrão de contagem está registrado em cada tabela.

**§0.3 fecha as perguntas P0 do spike por medição** (MinGW, sem Seed no meio): o
`gs:[0x28]` é escrevível, zero na entrada e por-thread; `gs:[0x10]` **não** é o
piso quando o commit é menor que a reserva; o `sub rsp, 32768` sem sonda morre
já no primeiro frame com commit de 4 KiB, e passa com `commit = reserve`; e a
tabela de headers de referência do PE está anotada. Duas passagens do plano
mudaram de consequência disso (§2.5-2, §2.5-3) e três gates ganharam condição
nova (M2.0, M2.5, §8-5/§8-16).

**§0.4 registra o M0 executado**: 0 pares inline (eram 112), `os_call.sd` com
funil + tabela de capacidades, gate `fails=0` com os 88 shas de ELF idênticos.

Progresso medido: **M1.0 e M1 fechados**. Toolchain MinGW/WinLibs + Git Bash;
paridade de host 88/88 (mesmo `rc` e mesmo sha256 de ELF entre Windows e
Linux); `run_diff.sh` completo com `fails=0` nos dois sistemas; goldens do
corpus re-gravados a partir das fontes atuais. Detalhes em §0.1 — com a
ressalva de §0.2: essa paridade foi medida numa época em que as duas árvores
tinham o mesmo conteúdo, e **hoje não é reproduzível** como está.

**M0.0 também está fechado no Windows** — `seed-lang` em `b5fa9f2`, `git status`
com **0 arquivos modificados**. Isso abriu uma condição nova e prioritária sobre
o plano: as duas árvores **divergiram sem histórico comum** (§0.2). A etapa 0 do
plano passou a ser reconciliar, não codar.

## 0. Ambiente medido neste host

| item | estado |
|---|---|
| Git Bash | **presente** em `C:\Users\wymor\AppData\Local\Programs\Git\bin\bash.exe` (bash 5.3.15, runtime MSYS2, `MSYSTEM=MINGW64`) |
| coreutils no Git Bash | `timeout` GNU 8.32, `sha256sum`, `mktemp`, `sed`, `awk`, `cmp`, `cygpath`, `tar`, `curl`, `unzip`, `perl` — presentes |
| `make` | **instalado**: GNU Make 4.4.1 (WinLibs) |
| `cc` / `gcc` | **instalados**: MinGW-w64 GCC 16.2.0 (UCRT, POSIX); `clang` ausente |
| `readelf` / `objdump` / `gdb` | **instalados**: binutils 2.47 e GDB 18.1 (WinLibs) |
| WinLibs | instalado via `winget` em `...\WinGet\Packages\BrechtSanders.WinLibs.POSIX.UCRT_...\mingw64\bin`; ativado por `C:\dev\toolchains\activate.sh` |
| MSYS2 (`C:\msys64`) | ausente (opção A não usada; foi usada a opção B) |
| Visual Studio / LLVM | ausentes |
| WSL | componente instalado, **nenhuma distro** |
| `python3` | apenas o shim do WindowsApps; não é dependência |

Consequências diretas:

- O contrato Windows é **PowerShell 7**, não Git Bash. O build, a instalação,
  os gates e os testes das bibliotecas têm runners `.ps1`
  (`tools/seed/seedbuild.sd`, `tests/gates/seed_windows_corpus.sd`,
  `seed-libs/run-tests-windows.sd`). Os scripts POSIX continuam existindo para
  Linux/macOS, mas não são o caminho Windows.
- Armadilha de PATH: no `cmd`/PowerShell, `timeout` é
  `C:\Windows\System32\timeout.exe` (sintaxe `timeout /t`), não o GNU. Por isso
  os runners PowerShell usam `System.Diagnostics.Process` com timeout próprio,
  em vez de depender de `timeout`, `sha256sum`, `sed`, `awk` ou `cmp`.
- **Toolchain C instalado (opção B) em 2026-11-25.** WinLibs GCC 16.2.0
  (UCRT, POSIX) via `winget`, com GNU Make 4.4.1, binutils 2.47 e GDB 18.1.
  `cc.exe` e `make.exe` foram criados como hardlinks no `bin` do pacote;
  `C:\dev\toolchains\activate.sh` põe o bin no PATH e exporta `CC=gcc`.
  O M1.0 está fechado. A opção A (MSYS2) continua válida para o gate, mas não
  foi necessária.
- WSL não resolve o M1: não há distro instalada, e o alvo é nativo. Serve para
  o gate Linux e para rodar o `.exe` sob Wine durante o desenvolvimento do
  escritor PE.
- `python3` do WindowsApps é um stub que abre a Store; não contar com ele.
- GDB 18.1 avisa `Could not find platform independent libraries <prefix>` no
  start (build com Python sem `PYTHONHOME`). O básico funciona, mas valide
  antes de usar `tests/symbols.sh`.

### 0.1 Resultado medido do M1.0/M1 (2026-11-25)

- `make -C bootstrap seed0 CC=gcc` no Git Bash: **build ok** com
  `-std=c11 -O2 -Wall -Wextra -I. -D__USE_MINGW_ANSI_STDIO=1`.
- **Paridade de host:** para os 88 `examples/*.sd`, o `seed0.exe` (Windows) e um
  `seed0` Linux (Debian 13, gcc 14.2, **as mesmas fontes e o mesmo
  `bootstrap/*.c`**) produzem **mesmo `rc` e mesmo `sha256` de ELF em 88/88
  casos**. O compilador é determinístico dentro de cada host e idêntico entre
  os dois.
- Os `tests/bootstrap/goldens/corpus/*.sha` do worktree estavam **defasados em
  relação às fontes atuais** (Windows e Linux concordavam entre si e divergiam
  do golden). Foram re-gravados a partir das fontes atuais (87 shas; backup em
  `%TEMP%\opencode\goldens-corpus-backup-*`). Não era defeito do port.
- `tests/bootstrap/run_diff.sh` **completo** (positivos + runtime + negativos +
  corpus): **`fails=0` no Windows e `fails=0` no Linux**, com os mesmos goldens.
- `_setmode(_fileno(stdout/stderr), _O_BINARY)` implementado em
  `bootstrap/main.c` (guarda `_WIN32`); o build continua com
  `-D__USE_MINGW_ANSI_STDIO=1`.
- `.gitattributes` adicionado para impedir que `core.autocrlf` reescreva
  goldens (`tests/bootstrap/goldens/** -text`, `*.sha/*.rc/*.err -text`,
  `*.elf/*.file binary`, `*.out eol=lf`).
- `07_import` exige `examples/lib/` presente. A primeira cópia via pipe do
  PowerShell truncou o `math.sd` (artefato de harness, não do compilador);
  refeita com `scp`, o caso também fecha (88/88).
- Conclusão: **o stage-0 é portátil, determinístico e com gate verde nos dois
  sistemas**. O M1 está fechado; o que resta do M0.0 é revisar e commitar o
  baseline (goldens, `_setmode`, `.gitattributes`, inventário), não o port.

Reprodução no Windows (Git Bash):

```sh
source /c/dev/toolchains/activate.sh
make -C bootstrap seed0 CC=gcc CFLAGS='-std=c11 -O2 -Wall -Wextra -I. -D__USE_MINGW_ANSI_STDIO=1'
SEED0_BIN="$PWD/bootstrap/seed0.exe" bash tests/bootstrap/run_diff.sh
```

No Linux, com as mesmas fontes e o mesmo `bootstrap/*.c`, o mesmo
`run_diff.sh` com `seed0` nativo também termina em `fails=0`.

### 0.2 Divergência medida entre as duas árvores (2026-11-25)

| | `C:\dev\seed` (Windows) | `evolua:/opt/sandbox/seed` (Linux) |
|---|---|---|
| `seed-lang` HEAD | `b5fa9f2` (limpo, 0 modificados) | `100d2ac` + **131 arquivos sujos** |
| commits só no Windows | `c1448fb` plano+baseline, `6f7d8bb` **extern FFI + dynamic ELF + builtin `syscall` + superfície `net_*`/`clock_monotonic_ms`**, `c59ac8b` docs, `b5fa9f2` aposenta comparative/broad | — |
| `seed-libs` HEAD | `13b34ec` | `13b34ec` (idem) |
| objetos | — | `git cat-file -t b5fa9f2` → **não existe no host** |

Fatos que decidem a etapa 0:

- Os 131 sujos do host são **subconjunto exato** dos 249 arquivos que os commits
  do Windows tocaram (interseção 131/131; nenhum sujo do host está fora dos
  commits do Windows).
- Mas o **conteúdo difere**: 92 dos 131 têm blob sha diferente entre o working
  tree do host e o HEAD do Windows. Não é "o mesmo trabalho commitado"; é uma
  segunda versão do mesmo trabalho.
- Dois arquivos que o Windows **aposentou de propósito** continuam sujos no host:
  `../seed-bench/comparative/twins.sh` e `tests/ab.sh`.
- O remote do Windows é o bare do host (`evolua ssh://evolua/opt/sandbox/seed.git`),
  e o alias `evolua` **existe** no `~/.ssh/config` do Windows — ou seja, o push é
  tecnicamente possível a partir daqui, e é por branch que se reconcilia sem
  tocar o checkout de produção do host.
- Consequência para os gates do plano: a afirmação "`run_diff.sh` verde nos dois
  sistemas com os mesmos goldens" **não é reproduzível hoje**, porque o host não
  tem o commit que o Windows verifica. Qualquer número de gate anterior à
  reconciliação é sobre duas linguagens diferentes.

### 0.3 Spike de premissas (medido em 2026-11-25)

Duas binários MinGW, sem Seed no meio, responderam as quatro perguntas P0 do §6
com o formato de always-on. Fontes em `C:\dev\spike-pe\spike.c` e
`C:\dev\spike-pe\probe.c`; variantes `spike_default`/`spike_8m` e
`p_def`/`p_8m`/`p_8mc` (esta última com `--stack 8388608,8388608`).

**1. O `gs` do Win64 faz o trabalho do desk — e nada mais.**

| medição | valor |
|---|---|
| `gs:[0x28]` (`ArbitraryUserPointer`) na entrada do thread principal | `0x0` — zero-initialized, livre |
| escrever `0xdeadbeefcafe` e reler | relido idêntico → **escrevível a partir de código de usuário, sem API** |
| `CreateThread`: valor herdado pelo filho | `0x0` — **não herda** |
| filho escreve `0x55667788`; pai relê o seu | `0xdeadbeefcafe` — **não é visível entre threads** |

Veredito: o slot por-thread via `gs:[0x28]` funciona como §2.5-2 supunha, sem
`TlsAlloc` e sem chamada no caminho quente. O custo real é **um setter por
thread**: cada thread nova chega em `0x0`, então o prólogo da task tem de gravar
o par `{desk, floor}` antes do primeiro acesso — exatamente o papel que o
`arch_prctl(ARCH_SET_GS)` do stub hoje cumpre.

**2. `gs:[0x10]` não é o piso.** Na entrada do thread principal,
`StackBase − StackLimit = 12 288 B` (ou 16 384 B em outra run) — é a janela *já
comitada*, que sobe conforme a pilha é tocada: no fundo da recursão de 199
frames o `StackLimit` tinha descido `6 529 024 B` e ficou a ~16 KiB do `rsp`. E
`gs:[0x18]` (`DeallocationStack`) é **`0x0` no thread principal**, então não
serve de piso nenhum. O único número estável é `StackBase − SizeOfStackReserve`
(`0x9105200000 − 8 MiB = 0x9104a00000`), que a medição confirma como fundo real.
No `CreateThread` com `STACK_SIZE_PARAM_IS_A_RESERVATION` a janela já nasce
grande: `span = 8 454 144 B` (= reserva + 64 KiB de *guard*).

**3. A decisão da pilha é forçada, não preferencial.** `probe.c` reproduz o
formato que o Seed emite — `sub rsp, 32768` seguido de escrita, **sem sonda**:

| `SizeOfStackReserve` | `SizeOfStackCommit` | depth 1 (32 KiB) | depth 199 (6,5 MiB) |
|---|---|---|---|
| 2 MiB (default MinGW) | 4 KiB | `rc=139` | `rc=139` |
| 8 MiB | 4 KiB | **`rc=139`** | `rc=139` |
| 8 MiB | **8 MiB** | `rc=0` | `rc=0`, `span_usado=6 523 328`, `StackLimit = StackBase − reserva` |

Ou seja: aumentar só a reserva **não** basta — com commit de 4 KiB o primeiro
frame de 32 KiB já mata (`STATUS_ACCESS_VIOLATION`, 0xC0000005). Com
`commit = reserve` o `sub rsp` sem sonda passa e, de bônus, `gs:[0x10]` passa a
ser *constante* e igual ao piso. Consequência de desenho (§2.5-3, §8-16): o
writer PE grava `SizeOfStackCommit = SizeOfStackReserve = 8 MiB`; a alternativa
— reserva 8 MiB / commit 4 KiB — **exigiria emitir sonda de pilha no prólogo**
(loop `sub`/`touch` ou `__chkstk`), que é trabalho novo e não aparece no plano.

**4. Valores de referência do PE para o escritor (MinGW/ld 2.47, x86-64).**

| campo | valor medido |
|---|---|
| `Magic` / `Machine` | `0x20b` (PE32+) / `0x8664` |
| `ImageBase` | `0x140000000` (nada a ver com `0x400000` do Seed — é escolha de alvo) |
| `AddressOfEntryPoint` | `0x105f` — **RVA**, confirma §2.7 tabela 3 |
| `SectionAlignment` / `FileAlignment` | `0x1000` / `0x200` |
| `Characteristics` | `0x26` = `EXECUTABLE_IMAGE \| LINE_NUMS_STRIPPED \| LARGE_ADDRESS_AWARE` |
| `DllCharacteristics` | `0x160` = `DYNAMIC_BASE \| NX_COMPAT \| TERMINAL_SERVER_AWARE` |
| layout | `.text`@0x1000, `.data`@0x4000, `.rdata`@0x5000, `.eh_frame`, `.pdata`, `.xdata`, `.bss`@0x9000 (`PointerToRawData=0`), `.idata`@0xa000, `.tls`, `.rsrc`, `.reloc` |
| `Time/Date` | não-zerado no ld do MinGW → o writer do Seed precisa `0` (§2.7 tabela 3) |

As duas linhas que mudam o plano: `DYNAMIC_BASE` está **ligado** no default do
MinGW (por isso `RELOCS_STRIPPED` sem `.reloc` é a única forma de manter o
`/FIXED` que §2.5-13 exige), e a `.reloc`/`.pdata`/`.xdata`/`.tls` existem em
todo `.exe` gerado por toolchain — o Seed não vai gerar nenhuma delas, então o
gate de header do M2 tem de comparar com a *sua* tabela de seções, não com a
saída do ld.

**5. ABI Win64 e IAT verificados na prática.** Chamada de 6 argumentos pelo
formato da ABI (`arg5`/`arg6` em `[rsp+32]/[rsp+40]`, 32 B de shadow space)
retornou o valor esperado (`six_args=91`), e `WriteFile` através de um slot de
import (`GetStdHandle`+`WriteFile` de `kernel32`, `call *[rip+IAT]`) escreveu
`IAT-WRITE-OK` (`writefile_iat=1`). É o precedente mínimo de que o funil
`os_call` do M0 tem formato certo de emissão.

**6. Bloqueio medido no gate autoritativo de cripto (M3).** O
`seed-libs/crypto/tests/differential.sh:18` chama
`cc -O2 … -lcrypto`. No WinLibs instalado há apenas
`mingw64/bin/libcrypto-3-x64.dll` — **sem `libcrypto.a`/`.dll.a` e sem
`include/openssl`**; o link falha: `ld.exe: cannot find -lcrypto`. Ou seja, o
gate que decide cripto no host **não roda hoje no Windows**, e a frase do §5
“OpenSSL do Windows só se os fixtures não cobrirem” precisava de um fato: a
alternativa fixtures-only deixa de ser plano B e passa a ser o caminho. Ou se
instala um OpenSSL de desenvolvimento (vcpkg/MSYS2 `mingw-w64-ucrt-x86_64-openssl`,
que traz `.a` + headers), ou o M3 define o gate de cripto do Windows como
fixtures do repo + oráculo Seed puro, e `-lcrypto` fica marcado como gate
exclusivo de Linux. Decisão registrada em §8-5.

### 0.4 M0 executado no Windows (2026-11-25)

O funil está no código e o gate de byte-exatidão passou. Medido nesta árvore
(`b5fa9f2` + os arquivos abaixo, sem commit):

| o que mudou | número medido |
|---|---|
| pares inline `eb 0x0f; eb 0x05` **restantes** | **0** (eram 112) |
| sítios chamando `os_enter(ref em)` | **112** em 7 módulos (`runtime 82`, `cg_io_tasks 14`, `cg_control 5`, `cg_expr 3`, `cg_memory 3`, `checker 3`, `types 2`) |
| sítios de número pelo funil (`os_num`) | **20** — 18 na forma `b8+imm32`, 2 na forma `xor eax,eax` (`SYS_READ`) |
| sítios que registram o serviço sem mudar bytes (`os_service`) | **26** — os cargas por `lower_movi`/`mov rax,imm32`, que o funil não pode reescrever sem tocar em bytes |
| sítio fora do funil | **1**: o blob `push(ref r, 0x0f); push(ref r, 0x05)` (`runtime.sd:1297`) — bytes dentro de uma tabela, não uma emissão |
| gate | `run_diff.sh` completo: **`fails=0`**, 88/88 shas de ELF idênticos ao baseline (`gate-baseline.log` × `gate-m0d.log`) |

Mecânica: `compiler/os_call.sd` (novo, importado entre `encode.sd` e
`types.sd`), palavra de modo `windows` em `seedc.sd` com o global `g_windows`,
e o refusal por capacidade em `checker.sd` (`syscall` cita o alvo agora; a
mensagem do bare está **byte-idêntica**, senão o golden de negativos quebra).

Desvios do que o §5 pedia, registrados em vez de escondidos:

- **Acessores não foram criados.** `target_code_off()`/`target_stack_reserve()`
  não têm consumidor ainda — o writer PE chega no M2. O que tinha consumidor foi
  nomeado: `STACK_FLOOR` (`target.sd:44`) no lugar do literal `7340032`, e
  `SYS_NANOSLEEP` (`target.sd:80`) no lugar do `35` cru em `cg_expr.sd`.
- **`target_windows.sd` não existe.** As capacidades vivem em `os_call.sd`
  porque é o módulo do contrato de chamada; separar antes de haver header PE
  seria um módulo com duas funções.
- **Refusal só para `syscall` e `net_*`** (`cap_syscall()`, `cap_net()`), cada
  um com consumidor real. `extern ... from` e `outb`/`peek`/`poke` ficaram para
  M4/M0.5: recusar `outb` **mudaria o comportamento Linux** (hoje ele emite
  `out dx,al` em qualquer alvo não-bare), e isso não é refactor.
- Uma capacidade sem consumidor não entrou na tabela: `files` e `threads` valem
  1 em todos os alvos hoje, então ramificar sobre elas seria decoração.

Consequência para o M2: `os_enter` já recusa no Windows **antes** de existir
emissor PE, então o primeiro `.exe` gerado por `seedc --windows` só aparece
quando o writer + o ramo Windows de `os_enter` existirem juntos. O gate
natural do M2 é "recusa com mensagem" → "escreve PE mínimo" → "roda hello".

### 0.5 M2 executado no Windows (2026-11-25)

Medido nesta árvore com `tests/windows_corpus.sh` (o driver criado nesta
etapa; `bootstrap/seed0.exe` interpretando `compiler/seedc.sd`, modo
`windows`) e `tests/bootstrap/run_diff.sh` para o alvo Linux:

| o que | número medido |
|---|---|
| corpus Windows | **ok=53, refused=34, gaps=1, breaks=0** (88 exemplos com golden) |
| classe que abriu o M2 | exemplos que compilavam e morriam em runtime: **28 → 0** (o número de antes é a medição do M2.0′, §0.4/§7) |
| sítios de "salta o bloco de panic" | **15** convertidos para `panic_over`; resta **1** `eb 36`, dentro do ramo Linux de `panic_over` |
| capacidades na tabela de `os_call.sd` | **4** — `syscall`, `net`, `files` e a quarta (`mmio`) nascida aqui |
| gate Linux | `run_diff.sh` completo **`fails=0`**, com os mesmos goldens e os mesmos shas de ELF do baseline |
| gate de instrução (`INSN=1`) | `0f 05` presente em **0** das 53 imagens; o mesmo scan o encontra no ELF Linux de `01_hello` → perna não vacuosa |
| gate de header | **~24 asserts por imagem**, 53 imagens, todos verdes; corromper `DllCharacteristics` (offset de arquivo 158) faz a perna rejeitar → não vacuosa |

Os asserts lidos da imagem são os do §7: `e_lfanew`, machine `0x8664`,
três seções, `SizeOfOptionalHeader = 240`, magic `0x20b`, entry ≠ 0,
`ImageBase = 0x140000000`, `4096/512` de alinhamento, subsystem CUI,
`DllCharacteristics = NX` **sozinho**, `SizeOfStackReserve ==`
`SizeOfStackCommit == 8 MiB`, 16 diretórios, diretório de imports não-zero e
**dentro de `.data`**, `SizeOfUninitializedData = 64 MiB`, `.bss` com
`VirtualSize = 64 MiB`, `SizeOfRawData = 0` e `PointerToRawData = 0`, e
`SizeOfImage` cobrindo o fim virtual de `.bss`.

As três causas medidas, cada uma com o port e o Linux separados:

1. **O salto sobre o bloco de panic era uma constante.** 15 guards escreviam
   `j<cc> 36`, e 36 é o tamanho do panic de Linux (`write` + `exit_group`).
   O panic do Windows é `WriteFile` + `ExitProcess` e mede mais, então o salto
   caía no meio de uma instrução — foi o que o gdb mostrou em `08_arrays`
   (`mov (%rax,%rdi,8),%rcx` com `rax` cheirando a endereço de dados).
   `panic_over` (`types.sd:982`) mantém o `eb 36` byte-idêntico no ramo que o
   corpus hash-a e, no Windows, reserva label e emite `jcc rel32`.
2. **`xmm0` não sobrevive a uma chamada de API, e sobrevive a um `syscall`.**
   `emit_print_f64` imprimia o sinal antes de derramar o valor na pilha, e a
   escrita do `'-'` levava uma chamada ao SO no meio. `77_f64_format` imprimia
   `-0` em vez de `-0.5`. A correção é um `movsd` de spill/reload em torno da
   escrita, só no ramo Windows; os bytes de Linux não mudam.
3. **Recusa que não falava a língua do gate.** `peek/poke` morria dentro do
   funil ("OS call without os_num") e os serviços de thread morriam em "is not
   emitted yet (M3)". Ambos são recusas honestas, não quebras: `cap_mmio()`
   recusa a superfície no checker, e o `die` de serviço sem emissor passou a
   usar a frase canônica `is not available on the Windows target`.

Classe nova do driver, e por que ela não é uma desculpa: `gap` é um exemplo cujo
erro de compilação no modo Windows é **byte-idêntico** ao do modo Linux sob o
mesmo seed0 **e** já está registrado em `tests/bootstrap/goldens/corpus/*.err`.
Hoje é um só (`79_parallel_reduce`: o próprio seed0 cai em `get expects a
variable to borrow` nos dois alvos). É limitação de stage-0, contada à parte —
nunca somada a `ok`.

Dívidas que esta etapa registra em vez de esconder:

- A arena ocupa uma seção `.bss` PE separada, zerada pelo loader, com
  `PointerToRawData = 0`; `.data` contém somente bytes inicializados e os dados
  de import/reloc. O gate verifica os campos da seção e `SizeOfImage`.

- A perna `gs:` do gate de instrução **não é um gate de bytes**: as strings do
  IAT carregam os mesmos bytes de um `mov` com prefixo de segmento
  (`GetStdHandle` contém `64 48`). O que mantém gs fora de um PE é o código —
  `emit_desk_load` e `emit_floor_guard` ramificam em `g_windows`, e a escrita
  de `gs:[8]` está no `else` de `win_start`. Um gate de bytes honesto precisaria
  de um `objdump` no host Windows.
- Threads (`clone`, serviço 56) e relógio monotônico continuam recusados: são
  M3.5 e M3. Dos 34 recusados, **27** pedem arquivos, **6** morrem no serviço 56
  e **1** pede a janela de mmio — contado a uma linha por exemplo, não por
  suposição. Entre os seis está `82_clock_monotonic`: o relógio puxa o stub de
  thread junto, então M3 não consegue entregar `QueryPerformanceCounter` sem
  descolar esse acoplamento primeiro.
- Float além do segundo argumento ainda viaja em `xmm` no chamador. SysV e
  Win64 concordam até `xmm1` e divergem a partir daí; nada no corpus atual
  passa mais de dois floats por chamada, então isso não está medido aqui —
  é trabalho de M3, aberto de propósito.


### 0.6 Colateral: o mesmo salto no bare metal (medido 2026-11-25)

Ao converter os 15 sítios para `panic_over`, o bare metal ficou no ramo de 36
bytes porque ele compartilha o caminho não-Windows. Não compartilha o tamanho do
bloco: o panic do bare sai pela porta serial, e o bloco mede **66 bytes**.

Medido na imagem (`08_arrays`, modo `bare`, `seed0.exe`):

| o que | antes | depois |
|---|---|---|
| encoding do salto nos 2 sítios de índice dinâmico | `72 24` (`jb +36`) | `0f 82 rel32 = 66` |
| para onde o salto cai | `início+36`, dentro do `0f 84` do laço de espera | `início+66` = a primeira instrução depois do bloco (as 2 ocorrências conferidas byte a byte) |
| `08_arrays` em qemu (`-serial stdio`) | `LONG\|` — o banner e nada mais | `LONG\|15\|20\|3\|` |
| o mesmo ELF, na mesma árvore | `15\|20\|3\|` | `15\|20\|3\|` |

A polaridade é o que torna o defeito grave: `jb` é tomado quando o índice está
**dentro** dos limites, então o caminho errado é o caminho normal. Um programa
bare com índice dinâmico nunca chega à iteração. Os 9 programas de
`tests/bare/*.sd` que existem hoje não usam índice dinâmico — os panics deles
são `emit_panic` direto, sem salto — e por isso o defeito sobreviveu: **as 9
saídas são byte-idênticas antes e depois** (`LONG|BARE|`, `LONG|85|170|`,
`LONG|85|170|66|`, `LONG|298|85|170|disabled|0|`, as três de `print*`), medido
em qemu nas duas árvores.

O que **não** foi feito, registrado como limite desta verificação: `make boot`
não roda em árvore híbrida. Sobrepor o `compiler/` desta árvore ao host dá
`seedc: line 15: expected ';'` na perna de cadeia fria, e a árvore nativa do
host morre antes por causa do `tests/compiler` excluído da cópia — os dois são
a divergência da Etapa 0 (§0.2), não o salto. A prova do bare aqui é (a) o
alvo medido na imagem e (b) o A/B em qemu de programa a programa.

Linux continua com `eb 36` no ramo dele — o corpus hash-a esse byte — e o
`run_diff.sh` depois desta mudança segue em `fails=0`. Bare não tem golden de
bytes, só de comportamento, então mudar seus bytes não quebra contrato.


### 0.7 M3 fatia 1 — serviços de arquivo (executado, medido 2026-11-25)

Fatia 1 do contrato `open`/`read`/`write`/`fstat`/`close` fechada, com os dois
gates oficiais rodados **neste host e nesta árvore** (Git Bash funciona aqui; a
afirmação anterior de `NtCreateDirectoryObject 0xC0000022` não se reproduz):

| gate | resultado medido |
|---|---|
| `bash tests/windows_corpus.sh` | **ok=79, refused=9, gaps=0, breaks=0**, exit 0 |
| `SEED0_BIN=bootstrap/seed0.exe bash tests/bootstrap/run_diff.sh` | **fails=0** medido neste host em 2026-11-25 (contrato de bytes Linux intacto, mesmo golden de `01_hello`). **Não reproduzível na árvore de 2026-11-28: fails=90 — §0.8** |

Os 9 recusados são todos de superfície que ainda não existe no alvo, e agora
saem como recusa explícita, não como erro interno: `06_unsafe_mmio`,
`24_parallel_for`, `25_spawn`, `26_spawn_buffer`, `27_join_implicit`,
`28_par_matrix`, `35_task_lexical_scope`, `79_parallel_reduce`,
`82_clock_monotonic`. A recusa de `parallel for` veio de `checker.sd:2782` e a
capacidade de `os_call.sd:130` (`cap_threads()`); `28_par_matrix` e
`79_parallel_reduce` compilam no Linux e são recusados no Windows, verificado
compilando os dois para os dois alvos.
**(Corrigido em 2026-11-28, §0.8: esta lista e esta atribuição são o retrato do
dia, não o da árvore viva. Hoje só `06_unsafe_mmio` é recusado, e a causa é
`cap_mmio()`; não há guard de `parallel for` nem de thread no checker.)**
Isso é o que move `28/79/35` de `ok` para `refused` entre a medição anterior
(`ok=80, refused=7, gaps=1`) e esta — a contagem mudou por causa de uma
mudança de política no checker, não de regressão: **breaks=0 nos dois runs.**

Classes de arquivo que passaram a rodar no Windows: `05_file_io`,
`11_file_move`, `42_result_file`, `43_try_open`, `45_try_close`, `46_io_pair`,
`49_try_read_file`, `51_resource_file`, `53_count_lines`, `80_stored_result`,
`result_file_bind`, `try_open_bind` — i.e. modos `r`, `w`, `a`, append,
caminho UTF-8, arquivo vazio, `try_open` com sucesso e com ENOENT, e o
`/dev/null` de `40_loop_break_resource`.

**As quatro causas reais**, todas medidas antes/depois com probe próprio
(`%LOCALAPPDATA%\Temp\probe\`):

1. **`rcx` pisado antes da chamada.** Em `w_open` o argumento do caminho
   precisa ser o último registrador carregado antes do `call`; qualquer
   operação que usasse `rcx` no meio do funil corrompia a chamada.
2. **`ret` inline dentro do stub.** `win_call`/`os_enter` emitem o stub
   **dentro** do corpo do helper runtime (patch kind 5 + `w_labels`/`w_bind`,
   porque `os_enter` não recebe `labels`). Um `ret` no fim do stub encerrava o
   helper inteiro — `write_file` criava arquivo de 0 bytes e retornava `rc=0`.
   Correção: `w_bind(out)` reposicionado **depois** dos braços de erro e
   nenhum `0xc3` restante em `target_windows.sd`.
3. **Salto de append invertido.** `je` no lugar de `jnc`/`jne` na decisão de
   `O_APPEND`, que mandava `"a"` pelo ramo de truncate.
4. **`O_APPEND_FLAG` errado.** Era `2048` (`0x800`); a palavra de flags Linux
   que chega em `SYS_OPEN` para `"a"` é `1089 = 1|64|1024`, então o bit é
   `0x400` — hoje `O_APPEND_FLAG = 1024` em `target_windows.sd:86`.

**O que NÃO era o problema** (hipóteses falsificadas, registradas para ninguém
re-testá-las): (a) VA-vs-RVA no `call [rip+IAT]` / patch kind 2 — está correto;
(b) o frame `48 → 56` — a discrepância vinha de **imagem `.exe` velha**: editar
`.sd` não reconstitui um binário já emitido, e as duas primeiras conclusões
erradas desta etapa vieram de desassemblar/medir sem rebuild.

Regra de codificação que custou caro: `xor reg,reg` destrói `ZF`, e o idiom de
BOOL→errno depende dela. A forma certa é
`test eax,eax; mov rdx,-EBADF; mov ecx,0; cmovz rax,rdx; cmovnz rax,rcx`
(`mov` preserva as flags).

Cabeçalho: `w_make_relocs` monta blocos DIR64 para os sítios kind-3 e para os
qwords absolutos do segmento de dados (`cursor`, `heap_end`, `desk_ptr` e os
pares descritor/slot de gstring); `emit_pe_header` só liga `DYNAMIC_BASE`
(`0x40`) quando `reloc_len > 0` e preenche o diretório 5. O gate cobra
`DllCharacteristics == 320` (`windows_corpus.sh:97`) e diretório `.reloc` não
vazio (`windows_corpus.sh:106`). Mantivemos as seis correções de codificação
anteriores como pré-condição.

Efeito colateral no host: um image nativo resolve `/tmp/x` contra a **raiz do
drive do cwd** (`C:\tmp\x`), então o gate provisiona esse diretório em
`windows_corpus.sh:38`. **`C:\tmp` foi criado neste host** por isso.

**M3 status:** the directed `ReadFile` failure and arena-growth cases are
covered. A stale `fd` cannot be constructed through the safe file API after its
owner is consumed by `close`; no user-level fixture is planned for that state.
The next milestone is M3.5 threads. `.bss`, `read_dir`, and
`try_read_file_beneath` are complete in slices 14, 12, and 13. The register
audit and rebased-loader validation closed in slices 11 and 10.

**M3 fatia 2 — erros de `ReadFile`/`WriteFile` (2026-11-25).** A falha captura
`GetLastError` imediatamente e traduz os códigos conhecidos para `-errno`
(`ENOENT`, `EACCES`, `EBADF`, `ENOSPC`; demais erros viram `EIO`). O retorno
continua negativo para os chamadores que detectam falha pelo sinal, e os
registradores usados na tradução são preservados pelo contrato do stub. Os
gates `run_diff.ps1` e `windows_corpus.ps1 -CheckInstructions` passaram depois
da alteração: `fails=0`; o corpus cobre a falha de `WriteFile` (`ERROR_ACCESS_DENIED`)
e confirma que o arquivo original permanece intacto. A falha de `ReadFile` e
outros códigos menos comuns de `GetLastError` ainda precisam de casos dirigidos.

**M3 fatia 3 — relógio monotônico (2026-11-25).** `clock_monotonic_ms()` usa
`GetTickCount64` no Windows, mantendo o contrato em milissegundos monotônicos.
`examples/84_clock_monotonic.sd` cobre ordem não decrescente sem depender de
threads; `82_clock_monotonic` continua recusado porque também usa `spawn` (M3.5).
Validação: stage-0 differential `fails=0`; corpus Windows 80 ok, 9 recusas
esperadas, 0 gaps/breaks/skips e scan de instrução ativo.

**M3 fatia 4 — espera Win32 (2026-11-25).** `SYS_NANOSLEEP`, usado pelo
backoff de `join`, chama `Sleep` com o `timespec` convertido para milissegundos
e arredondado para cima. Stage-0 differential passou (`fails=0`) e o corpus
Windows passou com 80 ok, 9 recusas esperadas e 0 gaps/breaks/skips. O caminho
será exercitado quando M3.5 liberar `spawn`/`join` no alvo Windows.

**M3 fatia 5 — limite da tabela de handles (2026-11-25).** O teste dedicado
`tests/windows/fd_limit.sd` mantém 61 arquivos abertos junto aos três handles
padrão e confirma que o 62º `try_open` devolve `EMFILE` como `Err`, fechando
o `HANDLE` que não coube na tabela. O runner Windows agora inclui esse caso; o
resultado foi 81 ok, 9 recusas esperadas e 0 gaps/breaks/skips. A abertura de
arquivo inexistente já está coberta por `43_try_open`/`49_try_read_file`; um
descritor stale não pode ser formado por código seguro após o move/close.

**Estado posterior:** as fatias M3 6–8 foram concluídas e commitadas: sharing
entre handles, caminho longo e erro de `WriteFile` (detalhes no §0.7 abaixo).
O branch Windows contém esses commits; a divergência entre esta árvore e
`evolua:/opt/sandbox/seed-lang` registrada em §0.2 ainda precisa ser
reconciliada antes de alegar paridade entre hosts.

**M3 fatias 6–8 (2026-11-25).** `examples/85_shared_file_handles.sd` comprova
dois handles de escrita simultâneos no mesmo arquivo;
`tests/windows/long_path.sd` verifica a recusa recuperável de um caminho de
2048 bytes; `tests/windows/write_failure.sd` provoca
`ERROR_ACCESS_DENIED` em `WriteFile` e confirma que o conteúdo original não
muda. A validação mais recente do runner Windows terminou com **84 ok, 9
recusas esperadas, 0 gaps, 0 quebras e 0 skips**. Ainda falta um caso dirigido
para a falha de `ReadFile`.

**M3 fatia 9 (2026-11-25): argumentos Windows.** `_start` agora usa
`GetCommandLineW` + `CommandLineToArgvW` e `WideCharToMultiByte(CP_UTF8)` para
popular os quatro descritores estáticos de `args()`, excluindo `argv[0]` como
no Linux. O import PE agora carrega `kernel32.dll` e `shell32.dll`; as strings
convertidas ficam em um buffer de 128 KiB com vida útil do processo. Verificação
manual cobriu lista vazia, argumento vazio, espaços, aspas, Unicode e o limite
de quatro argumentos. `ReadFile` com erro continua sem caso dirigido.

**M3 fatia 10 (2026-11-25): relocação executada pelo loader.** O novo
`tests/windows/rebase_loader.c` inicia `rebase_hold.sd`, inspeciona a base real
do módulo e o RIP da thread. A imagem foi carregada em `0x7ff60c0a0000`, fora
da base preferida `0x140000000`, e o RIP estava dentro do image range. O corpus
Windows passou com **85 ok, 9 recusas esperadas, 0 gaps/quebras/skips**; o
differential stage-0 terminou com `fails=0`.

**M3 fatia 11 (2026-11-25): auditoria do contrato de registradores.** Todos
os serviços emitidos por `win_call` passam por `w_pro`/`w_epi`: `rdx`, `r8`,
`r9` e `r10` são salvos antes da chamada Win64 e restaurados depois. `rdi` e
`rsi` são não voláteis na ABI Win64; `rcx` e `r11` já são destruídos pelo
contrato Linux de `syscall`. As chamadas diretas do startup ocorrem antes de
`main`, sem valores Seed vivos para preservar.

**M3 fatia 12 (2026-11-25): `read_dir`.** `FindFirstFileW`/`FindNextFileW`
alimentam registros compatíveis com `getdents64`; `WideCharToMultiByte` produz
nomes UTF-8 e o `WIN32_FIND_DATAW` fornece tamanho e tipo para `newfstatat`.
O handle de busca é fechado junto do handle do diretório. O wrapper ordena as
linhas pelo nome, sem depender da ordem do filesystem. `tests/windows/read_dir.sd`
e o fixture do runner verificam diretório solicitado, nomes Unicode, tamanhos,
tipos e ordenação. Validação: corpus Windows **86 ok, 9 recusas esperadas,
0 gaps/quebras/skips**; differential stage-0 `fails=0`.

**M3 fatia 13 (2026-11-26): `try_read_file_beneath`.** O Windows abre a raiz
como diretório e mantém abertos os handles da raiz e do arquivo candidato.
`GetFinalPathNameByHandleW` resolve os caminhos finais; `CompareStringOrdinal`
faz uma comparação ordinal sensível a caixa, com validação do limite do diretório.
Assim, `..` e junctions/reparse points que escapam da raiz são recusados antes
de ler o conteúdo. Mantivemos o limite de 1 MiB e a leitura exata do tamanho
obtido pelo handle. O fixture `tests/windows/beneath.sd` cobre leitura interna,
travessia de pai e junction de escape. Validação: corpus Windows **87 ok, 9
recusas esperadas, 0 gaps/quebras/skips**; differential stage-0 `fails=0`.

**M3 fatia 14 (2026-11-26): `.bss` PE real.** O cabeçalho agora declara três
seções: `.text`, `.data` e `.bss`. A arena de 64 MiB ocupa a `.bss` zerada pelo
loader (`VirtualSize=64 MiB`, raw size e raw pointer zero); `.data` mantém os
dados inicializados, imports e relocations. `SizeOfUninitializedData`,
`SizeOfImage` e o cursor inicial do alocador apontam para a nova seção. O corpus
valida os campos de header e executa os exemplos contra a imagem carregada.
Validação: corpus Windows **87 ok, 9 recusas esperadas, 0 gaps/quebras/skips**;
differential stage-0 `fails=0`.

**M3 slice 15 (2026-11-26): reserve and commit on demand.** `VirtualAlloc` now
reserves the region with `MEM_RESERVE` and `PAGE_NOACCESS`, commits an initial
chunk, and advances the writable frontier in 64 KiB multiples as the allocator
needs space. If the first commit fails, the reservation is released; a later
commit failure follows the out-of-memory path. The
`tests/windows/arena_growth.sd` fixture allocates a 70 MB buffer and touches
both ends, forcing growth beyond the 64 MiB PE arena. The Windows corpus passes
with instruction decoding: **88 successful cases, 9 expected refusals, 0 gaps,
breaks, or skips**. The stage-0 differential gate passes with `fails=0`.

**M3 slice 16 (2026-11-26): directed `ReadFile` failure.** The fixture
`tests/windows/read_failure.sd` reads a path through `try_read_file`. The corpus
holds an exclusive byte-range lock through a second handle while the Seed PE
opens the file with permissive sharing. `ReadFile` returns
`ERROR_LOCK_VIOLATION`, which the adapter maps to the recoverable permission
error (`EACCES`).
The Windows corpus passes with instruction decoding: **89 successful cases,
9 expected refusals, 0 gaps, breaks, or skips**; the stage-0 differential gate
passes with `fails=0`.


### 0.8 Estado medido da árvore viva (2026-11-28, após o code review)

Medido neste host com `bootstrap/seed0.exe` interpretando `compiler/seedc.sd`.
Os números abaixo substituem as contagens de §0.7 (instantâneo de 2026-11-25)
onde eles divergem; nada nesta seção é estimado.

| gate | resultado medido 2026-11-28 |
|---|---|
| `bash tests/windows_corpus.sh` | **ok=89, refused=1, gaps=0, breaks=0**, exit 0 |
| recusa restante | **`06_unsafe_mmio`** apenas, por `cap_mmio()` |
| `pwsh -File tests/windows_corpus.ps1` | **cases=125, ok=124, refused=1, gaps=0, breaks=0, skipped=0**, exit 0 |
| `SEED0_BIN=bootstrap/seed0.exe bash tests/bootstrap/run_diff.sh` | **`fails=90` (90 de 90)**, exit 1 |

A perna PowerShell é a que cobre os stubs que o corpus `.sh` não alcança —
`read_dir`, `beneath`, `fd_limit`, `read_dir_file_failure`, `long_path`,
`system_dns`, `rebase_loader`, FFI e TLS — e ela **não roda em
`powershell.exe`**: em Windows PowerShell 5.1 `ProcessStartInfo.ArgumentList` é
`$null`, e o driver morre em "cannot call a method on a null-valued expression"
antes do primeiro caso. Precisa de `pwsh` (7.7 medido). Não há asserção de
versão no script para dizer isso.

Duas afirmações deste documento estavam falsas e estão corrigidas aqui:

1. **A lista de 9 recusados de §0.7 não é a da árvore viva.** `24_parallel_for`,
   `25_spawn`, `26_spawn_buffer`, `27_join_implicit`, `28_par_matrix`,
   `35_task_lexical_scope`, `79_parallel_reduce` e `82_clock_monotonic` hoje
   compilam **e rodam** no Windows. A atribuição a um guard de `parallel for`
   em `checker.sd:2782` e a `cap_threads()` não se reproduz: não há guard de
   `parallel for` nem de thread no checker desta árvore, e `cap_threads()` é
   `return 1`.
2. **O gate Linux não está verde nesta árvore.** As 90 imagens do corpus têm
   sha256 diferente do gravado em `tests/bootstrap/goldens/corpus/`, os 90
   arquivos `.err` de golden estão vazios (o que torna a perna de comparação de
   stderr vacuosa), e o resultado é determinístico entre execuções. Isso é
   deriva de goldens não re-gravados depois de 26/11, não uma regressão
   introduzida pelas correções abaixo: os 90 shas produzidos **antes** e
   **depois** das correções são byte-idênticos entre si.

Correções do code review aplicadas nesta data, cada uma medida com as duas
pernas depois:

| # | correção | efeito nos bytes |
|---|---|---|
| A | `push rbx`/`pop rbx` em `emit_rt_read_file_beneath_windows` (`runtime.sd:412`, seis retornos em 527/531/538/548/575/579) | só Windows (stub emitido quando `g_windows == 1`) |
| B | `w_open` passa a varrer a tabela de handles a partir do slot 3, não do 0 (`target_windows.sd`) | só Windows |
| C | `fd < HANDLE_SLOTS` em `w_read`, `w_write`, `w_fstat` e no ramo de arquivo de `SYS_CLOSE`, com `-EBADF` fora do intervalo | só Windows |
| D | o mesmo teto em `w_getdents`, onde `state[fd]` e `finddata[fd]` são **escritos** | só Windows |
| E | teto dos laços `cpdir`/`cpname` de `emit_rt_read_dir_soft` contra `RD_STAT`: entrada que não cabe no region de caminho é pulada, não escrita sobre o registro de stat | **compartilhado**, mas invisível ao corpus: nenhum exemplo chama `read_dir` |
| F | limites de caminho no funil DNS do Windows: `GetSystemWindowsDirectoryW` não pode passar de `W_PATH_CHARS - 19` e `GetTempPathW` não pode passar de 506 caracteres antes de `GetTempFileNameW` escrever em `w_dns_temp_path` (1040 B) | só Windows |
| G | comentários obsoletos: `os_call.sd:16` (o builtin `syscall` **não** é recusado no Windows — `checker.sd:1137` o isenta e `cg_expr.sd:3115` o resolve), `target_windows.sd` "16 qwords" → `HANDLE_SLOTS` | nenhum |

Cobertura das correções: os tetos de `cpdir`/`cpname`, de `w_getdents` e do
caminho DNS passam pelas pernas `read_dir`, `read_dir_file_failure`,
`task_directory_services`, `beneath`, `fd_limit` e `system_dns` do gate PowerShell,
e o `push`/`pop rbx` pelas duas pernas que chamam `try_read_file_beneath` —
`beneath` e `task_directory_services`. A execução à mão de
`tests/windows/read_dir.sd` neste
host confirma `one.txt\t2\tf` / `sub\t0\td` com exit 0.

Dívida que esta data registra em vez de esconder: os goldens do gate Linux
precisam ser re-gravados, e isso é uma decisão separada — envolve admitir que
nenhum commit do port desde 26/11 tem contrato de bytes Linux verificado.

## 1. A decisão de desenho

Os dois eixos candidatos não custam igual:

| eixo | quantidade real de acoplamento | veredito |
|---|---|---|
| SO (formato de executável + serviços + ABI de fronteira) | **112 emissões inline de `0f 05`** (82 em `runtime.sd`, 30 no codegen) sem helper único + 2 escritores de cabeçalho + 41 stubs `emit_rt_*` públicos — **contagem do estado antes do M0; hoje são 0 inline (funil em §0.4)** | **é isto que falta** |
| ISA (uma segunda arquitetura além de x86-64) | **1077 linhas** usam `REG_*` em `cg_*.sd` (1659 ocorrências, contadas em 2026-11-25) + ModRM em `encode.sd` | **não fazer agora** — não há segunda CPU-alvo |

Recomendação: um **módulo irmão por SO** (o que `compiler/target.sd:10` já
prescreve — “A second target would add a sibling module, not a branch in the
walker”) e **um único emissor x86-64**. A grade SO × arquitetura só se justifica
no dia em que existir um segundo ISA real para mirar.

**Fato novo da auditoria:** já existem **dois alvos no mesmo `seedc`**: Linux/ELF
e bare-metal. `compiler/seedc.sd:594-604` aceita a palavra de modo `bare`, muda
`g_vaddr` e `g_bare`; `compiler/checker.sd:3864,4216,4279,4412,4472` já ramifica
layout, entry, boot e símbolos. Portanto:

- Windows é o **terceiro irmão**, não um segundo binário `seedc`.
- A pergunta “compile-time vs runtime” da revisão 1 já foi respondida pela
  prática: modo/alvo global em um binário. Duplicar o binário agora seria uma
  regressão em relação ao bare e dobraria o gate de self-host.
- O risco passou a ser a **forma**. Constantes prefixadas em dois módulos
  convidam a um `if` em cada sítio. Prefira **funções acessoras**
  (`target_code_off()`, `target_vaddr()`, `target_stack_reserve()`) e uma
  **tabela de capacidades** (`files`, `threads`, `net`, `ffi`, `syscall`,
  `outb`) consultada pelo checker, pelo emissor e pelo orçamento de superfície.

Boa notícia estrutural: o stage-0 em C usa apenas `stdio/stdlib/string/errno/
setjmp`, lê com `"rb"` e escreve com `"wb"` (`bootstrap/common.c:122`,
`bootstrap/interp.c:647`) — nenhum `fork`, `execve`, `mmap` ou `unistd.h`. Ele
compila no MinGW com dois cuidados (§2.6). O port vive no emissor de cabeçalho,
nos stubs e na camada de OS.

## 2. Inventário do acoplamento

**Contêiner (2 funções, 1 chamada)**
- `compiler/runtime.sd:1363` `emit_header` — ELF64 estático: 3 `PT_LOAD`/`PT_NOTE`
  e o note PVH multiboot (`NOTE_TYPE_PHYS32_ENTRY`).
- `compiler/runtime.sd:1424` `emit_dynamic_header` — ELF64 dinâmico: `PT_PHDR`,
  `PT_INTERP`, código em `DYNAMIC_CODE_OFF = 432`.
- Único chamador: `compiler/checker.sd:4199`.
- Fatos no `compiler/target.sd:14-53`: identidade, geometria, flags W^X,
  `VADDR = 0x400000`, `CODE_OFF = 272`, note PVH.

**Serviços de SO — 82 emissões de `syscall` nos stubs de `compiler/runtime.sd`
(41 funções `emit_rt_*` públicas + 1 privada = 42; contadas por função com
script em 2026-11-25, não estimadas)**

| grupo | `syscall` | stubs (contagem por função) |
|---|---|---|
| morte/saída | 2 | `emit_rt_die` 2 |
| arquivo (open/read/write/close/fstat) | 15 | `emit_rt_read_file_beneath` 7, `emit_rt_read_file_body` 5, `emit_rt_write_file` 3 |
| `read_dir` (getdents64/fstatat) | 5 | `emit_rt_read_dir_soft` 5 |
| heap (mmap) | 1 | `emit_rt_alloc` 1 |
| **tempo** (`CLOCK_MONOTONIC`) | 1 | `emit_rt_clock_monotonic_ms` 1 — **faltava na revisão 1**; está na superfície (`spec/surface.txt`) e é usado por bench/testes |
| rede IPv4/IPv6, TCP/UDP, poll, timeouts, **e aleatoriedade** | 58 | 19 stubs `emit_rt_net_*`: `udp_exchange_impl` 8, `udp_exchange6_impl` 8, `accept_wait_impl` 5, `listen`/`listen6`/`listen_addr` 5+5+5, `connect`/`connect6`/`connect_addr` 4+4+4, `accept` 2, `set_timeout` 2, `dup`/`read`/`try_read`/`try_write`/`wait_readable`/`random_u16` 1 cada |
| **subtotal `runtime.sd`** | **82** | |
| **entrada/args/console** | novo | `_start`, `args()`, stdout/stderr do stage-0 |
| **FFI/DLL** | novo | `extern`, GOT, IAT, tasks FFI |
| **paths virtuais** | novo | `/dev/stdout`, `/dev/null`, `/tmp`, `/etc/*` |

A rede são **19 stubs, não 18**, e **58 sítios, não 56**: a revisão 2 somava
`getrandom` como grupo separado e ficava atrás da contagem por função.

**Serviços de SO dentro do codegen (`cg_*.sd`, `checker.sd`, `types.sd`) — 30
emissões, linhas conferidas em 2026-11-25**
- stdout/`print`: `cg_io_tasks.sd:247,298,557,565,592,600`
  (`emit_write_stdout`, `emit_print_rune`, `emit_print_bool`),
  `cg_control.sd:1434,1440,1471,1477,1488` (`emit_stmt_value`, println).
- arquivo: `cg_memory.sd:739,1165,1196` (`emit_rt_file_open_raw`,
  `emit_rt_file_write`, `emit_rt_file_release_raw`).
- threads (`mmap`+`clone`+`exit thread`): `cg_io_tasks.sd:943,1038`
  (`emit_task_stub`), `1115,1128,1138` (`emit_thread_start`), `1285,1297,1308`
  (`emit_task_new`).
- `exit`: `cg_expr.sd:2671`; o `nanosleep` da espera de join (literal `35`):
  `cg_expr.sd:2216`; **builtin `syscall(...)` da linguagem**: `cg_expr.sd:3148`
  (shuffle de 7 valores por push/pop, e o comentário registra que o kernel
  preserva tudo menos `rcx`/`r11` — é exatamente a cláusula que o alvo Windows
  tem de recusar). As três estão dentro de `emit_call`.
- panic: `types.sd:965,970` (`write` em stderr + `exit_group`, não `exit`).
- `_start`: `checker.sd:4462` (`emit_runtime_stub`) — 3 emissões dentro dele:
  `arch_prctl` em `:4479`, o `mmap` da janela MMIO em `:4640` (`g_needs_mmio`)
  e o `exit` pós-`main` em `:4650`. Não está em `runtime.sd`, como a revisão 1
  sugeria.
- despacho do cabeçalho: `checker.sd:4199`.
- **piso de pilha `gs:[8]`**: 4 guards `cmp …,gs:[8]` (`cg_function.sd:171` no
  caminho *frameless*, `cg_function.sd:197` no prólogo, `cg_aggregates.sd:914`,
  `cg_memory.sd:137`) + 1 escritor do piso (`checker.sd:4483`,
  `mov gs:[8],rax`) + o literal `7340032` (`checker.sd:4482`).
- **desk `gs:[0]` já está funilado**: uma função, `emit_desk_load`
  (`runtime.sd:1481`, emissão em `:1488`) com **13 chamadas**: `runtime.sd` 6
  (`:983,1019,1099,1176,1214,1269`), `cg_memory.sd` 2 (`:579,1345`),
  `cg_expr.sd` 2 (`:2287,2293`), `cg_control.sd` 1 (`:2375`),
  `cg_function.sd` 1 (`:400`), `cg_io_tasks.sd` 1 (`:901`). Ela já
  conhece o bare (`g_bare == 1` → `[rip+slot]` em vez de `gs:[0]`), então o
  Windows é **um ramo a mais nessa função**, não 5 sítios espalhados. A revisão
  2 contava “5 sítios de piso” misturando guard, escritor e desk.

**Instrução `syscall` (`0f 05`)** — **112 pares inline** no padrão exato
`eb(ref em, 0x0f); eb(ref em, 0x05)`, contados por script em 2026-11-25 e
repartidos assim: `runtime.sd` 82, `cg_io_tasks.sd` 14, `cg_control.sd` 5,
`cg_expr.sd` 3 (`:2216,2671,3148`), `cg_memory.sd` 3, `checker.sd` 3
(`:4479,4640,4650`), `types.sd` 2 (`:965,970`). **Não existe helper único**:
`grep 'fn .*syscall'` em `compiler/*.sd` não devolve nada, e é por isso que este
é o funil do M0. Há ainda **1 emissão dos mesmos bytes por outro caminho** —
`runtime.sd:1297`, dentro de `emit_runtime` (`:1278`), que empurra um blob
instrução-a-instrução com `push(ref r, 0x0f); push(ref r, 0x05)` e o copia com
`append_u8`: 113 sítios de byte no total. A revisão 2 dizia “112 pares + 3
pontos de emissão”, o que misturava as duas coisas.

**FFI / `extern` — superfície inteira ausente da revisão 1**
- `extern fn native_add(...) from "libsample.so.1"` é linguagem documentada
  (`docs/LANGUAGE.md §5.5.1`), com `tests/ffi.sh` e restrições de `unsafe`.
- O backend dinâmico monta `.dynstr/.dynsym/.hash/.rela/.dynamic` e `DT_NEEDED`
  (`checker.sd:3503-3660`); o call site carrega o slot GOT (`g_ext_got`).
- Tasks FFI usam `pthread_create`/`pthread_detach` só para a glibc inicializar
  TLS por thread (`cg_io_tasks.sd:1020-1030,1215-1230`).
- No Windows isso vira **IAT + thunk Win64 + DLL**: nada disso estava na
  revisão 1; o mapeamento campo a campo está em §2.7 (tabela 2).

**Fronteira de ABI (corrigida)**
- Win64: 4 primeiros inteiros em `rcx/rdx/r8/r9`; 5º/6º em `[rsp+32]/[rsp+40]`;
  32 bytes de shadow space; alinhamento 16 antes do `call`. Voláteis:
  `rax/rcx/rdx/r8-r11` e `xmm0-xmm5`.
- **`rdi/rsi` são callee-saved no Win64** (junto com `rbx/rbp/r12-r15`), não
  caller-saved. O `syscall` Linux **preserva** `rdi/rsi/rdx/r8/r9/r10` e clobra
  `rcx/r11/rax`. A revisão 1 afirmava o contrário; a conclusão (as 1077 linhas
  de papel de registrador em `cg_*.sd` ficam intactas — o alvo novo é o mesmo
  x86-64) continua válida, mas o thunk precisa de
  shadow space e do shuffle de argumentos, e o contrato de clobbers precisa ser
  reescrito.
- O prólogo atual já entrega alinhamento 16 (push `rbp` + `sub FRAME`); o que
  falta é o thunk de API, não o alinhamento.

**Ferramental de gate que é Linux**
- 57 scripts `.sh` em `seed-lang` (132 no checkout completo, incluindo
  `seed-libs`); ~25 legs em `gates-fast`; os gates autoritativos são
  `make gates-fast` e `seed-libs/run-tests.sh`, não os scripts individualmente.
- 7 usos de `readelf` (`-l`, `-d`, `-s --wide`), 2 de `objdump -d` e `gdb` em
  `tests/symbols.sh`. Todos verificam bytes de ELF.
- `cc`/`make`/`readelf`/`objdump`/`gdb` não existem neste host; o Git Bash
  cobre o shell e os coreutils, mas não o toolchain.

**Seleção de alvo hoje** — `seedc` entende `--boot`, `--check` e as palavras de
modo `lir`, `no-idioms`, `opt`, `bare` (`compiler/seedc.sd:576-612`).
`target.sd` é consumido por nome de constante, não escolhido em tempo de
execução; o bare contorna isso com `g_bare` + `g_vaddr` e ramos localizados.

## 2.5 Riscos estruturais (P0)

1. **Forma da seleção de alvo.** Já decidido: terceiro irmão do bare, um
   binário. O risco restante é espalhar `if g_win` por 100 sítios. Feche com
   acessores + tabela de capacidades em `target_windows.sd`; o checker consulta
   a capacidade, não o SO.

2. **`gs:[0]` e `gs:[8]`: desk e piso de pilha.** Medido: são **6 emissões com
   prefixo `gs`** no total — 4 guards `cmp …,gs:[8]` (`cg_function.sd:171`
   frameless, `cg_function.sd:197` prólogo, `cg_aggregates.sd:914`,
   `cg_memory.sd:137`), 1 escritor `mov gs:[8],rax` (`checker.sd:4483`) e 1
   leitor de desk **já centralizado** em `emit_desk_load` (`runtime.sd:1488`,
   13 chamadas). Em Linux `gs:[0]` é o desk e `gs:[8]` o piso; no Win64
   `gs:[0]` é `ExceptionList` e `gs:[8]` é `StackBase`, então o guard
   `cmp r15, gs:[8]; jae ok` falha em **todo** prólogo. A revisão 1 tratava só
   do desk e chamava isso de “maior risco”; a revisão 2 contava “5 sítios”
   misturando guard/escritor/desk. O conserto é barato exatamente porque o
   desk já tem funil:
   - `gs:[0x28]` (`NT_TIB.ArbitraryUserPointer`, por thread, livre) aponta para
     um slot de 16 bytes `{desk, floor}` — **medido** (zero na entrada,
     escrevível, não herdado, não visível entre threads: §0.3-1);
   - `gs:[0x10]` (`StackLimit`) **não é o piso** (medição em §0.3-2): na entrada
     é a janela comitada (`StackBase − StackLimit = 12 288 B`) e sobe conforme a
     pilha é tocada; `gs:[0x18]` é `0x0` no thread principal. O piso é
     `StackBase − SizeOfStackReserve`, salvo quando `commit = reserve`, caso em
     que `StackLimit` coincide com ele e pode ser lido direto do TEB;
   - `emit_desk_load` ganha o ramo Windows (como já ganha o bare) e os 4 guards
     passam a ler o piso pelo mesmo slot; o task stub já constrói esse par em
     `[rsp+104]`/`[rsp+112]` (`cg_io_tasks.sd:928-942`), então é trocar o setter
     e o accessor. **O setter passa a ser obrigatório por thread**: como o filho
     chega em `gs:[0x28] = 0` (§0.3-1), o prólogo da task grava o par antes do
     primeiro acesso — é o lugar exato onde hoje vai o `arch_prctl`.
   - Sem `TlsAlloc`, sem chamada de API no caminho quente. Custo: 1 load extra
     no acesso ao desk e 1 registrador scratch no guard (`r11` está livre no
     entry). Se preferir não usar scratch, o guard pode comparar contra o slot
     `[rip+desk]` que o próprio stub preenche — o custo vida é o mesmo do bare.

3. **Pilha.** `FRAME = 32768` (`target.sd:43`) e o piso de 7 MiB
   (`checker.sd:4464-4482`: “manyfn, ~199 calls, ~6.4 MiB”). O default do
   Windows é 1 MiB (MSVC) ou ~2 MiB (MinGW): `seedc.exe` morre no corpus.
   A medição de §0.3-3 fechou a decisão, que antes era escolha:
   - PE com `SizeOfStackReserve = SizeOfStackCommit = 8 MiB` desde o M2.0.
     **Reserva sozinha não resolve**: com commit de 4 KiB o *primeiro* frame de
     32 KiB já mata (`rc=139`, sem sonda), tanto no default de 2 MiB quanto com
     reserva de 8 MiB.
   - Piso: com `commit = reserve`, `gs:[0x10]` é constante e igual a
     `StackBase − reserva`, então o guard pode ler `StackLimit`. Sem essa
     igualdade o `StackLimit` é a janela comitada (12–16 KiB na entrada) e
     **não** o piso — e aí a alternativa obrigatória é emitir sonda de pilha no
     prólogo, trabalho que ainda não existe no emissor. Manter o literal
     `7340032` só no ramo Linux.
   - Gate obrigatório: `examples/74_long_chain.sd`/manyfn rodando no `.exe`.
   - Em `CreateThread`, `dwStackSize` com
     `STACK_SIZE_PARAM_IS_A_RESERVATION` deu `StackBase − StackLimit =`
     `8 454 144 B` (reserva + 64 KiB de *guard*): a janela do filho já nasce
     grande, e isso não é o piso manual do runtime — não confundir.

4. **Arranque de thread.** `CreateThread` não herda registradores: o record vai
   em `lpParameter` (`rcx`) e o prólogo faz `mov r13, rcx` (e `rbx` se o stub
   usar). O filho do `clone` hoje retorna pelo `syscall exit`; no Windows o
   start routine deve **retornar 0** (ou `ExitThread`), e o handle deve ser
   fechado (join é no record, não no handle). Não usar `mmap` para a pilha da
   task: o Windows é dono dela. Para tasks FFI, usar `_beginthreadex` (ou
   garantir inicialização de TLS da CRT), não `CreateThread` puro.

5. **FFI/DLL.** IAT + thunk de argumentos + nomes lógicos de biblioteca +
   `_beginthreadex` + DLLs do OpenSSL. Reutilizar os slots `g_ext_got` como IAT
   mantém o call site; o custo novo é o thunk e o manifesto de nomes. O mesmo
   fonte não pode nomear `libssl.so.3` e `libssl-3-x64.dll` sem import
   condicional: adote nomes lógicos (`"ssl"`) resolvidos por alvo.
   Gate: equivalente de `tests/ffi.sh` com uma DLL mínima, incluindo o teste de
   TLS por task.

6. **Tipo `file` unificado.** `close`/`is_open`/`read`/`write` valem para
   arquivos e sockets (`http_tls.sd` faz `close(socket)`), e `file_fd` expõe o
   handle para FFI. No Windows, `HANDLE` e `SOCKET` são domínios diferentes:
   `close` em socket precisa de `closesocket`, não `CloseHandle`. Precisa de um
   discriminador (tag no valor ou tabela lateral). `net_dup` usa
   `fcntl(F_DUPFD_CLOEXEC)`; não há dup barato de socket — planeje refcount no
   wrapper ou um protótipo com `WSADuplicateSocket`/`DuplicateHandle`.

7. **Modelo de erro.** Os stubs devolvem `-errno` e o código compara `-4`
   (EINTR), `-11` (EAGAIN), `-115` (EINPROGRESS) etc.
   (`cg_io_tasks.sd:280-286`, `runtime.sd:1169-1171`). Win32 devolve
   `BOOL/NULL/INVALID_HANDLE_VALUE` + `GetLastError`, e Winsock devolve
   `10035/10036`. Se `os_call` não normalizar para `-errno`, dezenas de
   comparações quebram. Normalize na camada de OS e mantenha os stubs.

8. **Rede além da largura de `SOCKET`.** `WSAPOLLFD` tem 16 bytes (SOCKET 8 +
   short + short + padding); os bits `POLL*` do Windows não são 1/4/8/16 do
   Linux; `SO_RCVTIMEO`/`SO_SNDTIMEO` pedem `DWORD` em ms, não `timeval`;
   `WSAEWOULDBLOCK`/`EINPROGRESS` diferem; `WSAPoll` não reporta falha de
   `connect` (use `select`/`WSAEventSelect`); `IPV6_V6ONLY` é 1 por default no
   Windows (0 no Linux); `WSAStartup` antes de qualquer socket. Os 56 sítios
   não são uma troca de largura.

9. **Memória.** `ARENA_FLOOR = 256 MiB` (`runtime.sd:1152`) com `mmap` é lazy;
   `VirtualAlloc(MEM_COMMIT)` de 256 MiB por crescimento cobra commit charge e
   pode falhar. Use `MEM_RESERVE` + commit em chunks de 64 KiB, mantendo o
   `-errno` normalizado. A granularidade de `VirtualAlloc` é 64 KiB, não 4 KiB.

10. **Entrada, console e exit.** A entrada Windows não tem `argc/argv` na
    pilha: `GetCommandLineW` + `CommandLineToArgvW` (ou PEB→ProcessParameters)
    + UTF-16→UTF-8, com a semântica exata de `args()` (argv[0] fora) e o
    descriptor de path usado nos erros. Console: `SetConsoleOutputCP(CP_UTF8)`
    (e `SetConsoleMode`) para `WriteFile` de UTF-8 no terminal; redirecionado
    já é byte-exato. Exit code é 32-bit; exceção não tratada vira
    `0xC0000005`, não 139. Testes negativos precisam de normalização.

11. **Paths e semântica POSIX.** O compilador escreve LIR em `/dev/stdout`
    (`checker.sd:4458`); exemplos usam `/dev/null` e `/tmp`; `net.sd:1115-1124`
    lê `/etc/nsswitch.conf`, `/etc/hosts` e `/etc/resolv.conf`;
    `read_file_beneath` usa `openat2(RESOLVE_BENEATH|RESOLVE_NO_MAGICLINKS)`,
    sem equivalente direto (precisa `GetFinalPathNameByHandleW` + checagem de
    prefixo). `read_dir` difere em ordem, `size` e `kind`. E `dir_of` só dividia
    em `/` (`parser.sd`), então `seedc C:\...` resolvia imports no CWD errado.
    **Corrigido em 2026-12-03:** `dir_of`/`path_norm` e
    `bootstrap/parser.c:import_full_path` aceitam `/` e `\`; `path_norm`
    canonicaliza para `/` e preserva roots `C:`/UNC. Ainda falta a camada para
    `/dev/*`, `%TEMP%` e caminhos `\\?\` acima de 260 caracteres.

12. **Escopo das bibliotecas.** Recusar `syscall` por alvo (decisão correta)
    implica que `seed-libs/io` (epoll/signalfd/eventfd/clock), `http.sd`
    (`SIGNALFD4`, pollfd de 4 bytes) e web/DNS **não compilam no Windows**.
    Decida explicitamente: (a) Windows = núcleo + crypto + builtins de rede, e
    io/http/web/DNS ficam Linux-only; ou (b) camada de eventos
    (`WSAPoll`/`WaitForMultipleObjects`/IOCP) e DNS via `GetAddrInfoW`. Além
    disso, `outb` é instrução privilegiada: recusar no check para Windows,
    como já se faz com `disk_byte` no não-bare — o gancho existe e é um só:
    `checker.sd:1574-1580` (mensagem em `:1574`, ramo em `:1580`). O mesmo
    vale para `syscall(...)` e para `peek`/`poke`+MMIO (`checker.sd:4640`).

13. **PE: reprodutibilidade, base e símbolos.** `TimeDateStamp` deve ser 0;
    checksum, padding e ausência de Rich header precisam ser estáveis para os
    goldens. `/FIXED` não é só preferência: o compilador grava vaddrs absolutos
    (`g_vaddr + …` em `checker.sd`); se um dia quiser ASLR, não basta o `.reloc`
    do loader — todos os slots absolutos precisam de relocação. Os `patches` já
    os conhecem; mantenha a tabela. Símbolos: `tests/symbols.sh` exige
    `readelf -s` + `gdb`; no PE a escolha é COFF symtab, PDB ou “fora de
    escopo”. Decida antes do M2, senão o gate de símbolos fica sem equivalente.

## 2.6 Portabilidade do stage-0 (medida)

- Includes: `stdio`, `stdlib`, `string`, `errno`, `setjmp`; sem `unistd`,
  `dirent`, `pthread` ou `getopt`.
- `read_file`/`write_file` usam `"rb"`/`"wb"` (`common.c:122`, `interp.c:647`),
  então não há tradução CRLF nos bytes de programa.
- **stderr é CRT text mode**: `fprintf(stderr, "...\n")` (`interp.c:1066`) vira
  CRLF no Windows e quebra a comparação byte a byte dos goldens `.err`.
  Implementado em `bootstrap/main.c` sob `_WIN32`:
  `_setmode(_fileno(stdout), _O_BINARY)` e
  `_setmode(_fileno(stderr), _O_BINARY)`.
- MinGW: `%lld` e `vsnprintf(NULL, 0, ...)` (`values.c:400`, `parser.c:70`,
  `common.c:31`) exigem `-D__USE_MINGW_ANSI_STDIO=1` (ou shims se MSVC). O
  `long sz = ftell(f)` (`common.c:125`) é 32-bit no Windows; fontes < 2 GiB
  estão OK, mas não serve para arquivos maiores.
- Não há VLA nem extensão GNU no estágio 0; o resto do C é C11 portável.
- O `Makefile` do bootstrap usa `cc`, padrão `%.o` e `rm`; no Windows ele
  depende de um ambiente POSIX (Git Bash/MSYS2) e de `make` instalado.

## 2.7 Equivalências de plataforma

A pergunta que abriu esta revisão: *se o Windows não tem `syscall`, nem `.so`,
nem ELF, o que é o equivalente?* As três tabelas abaixo são a resposta, e cada
linha está ancorada no sítio que emite o hoje.

**1. `syscall` → chamada de API via IAT.** O `syscall` não “vira” uma API: ele
vira **uma forma diferente de transferir controle**. Hoje são 2 bytes e um
número em `rax` (`0f 05`, 112 sítios + `runtime.sd:1297`); no Windows é `call
*[rip+slot]` com os argumentos já no lugar da ABI Win64, 32 bytes de shadow
space e retorno em `rax` **com semântica de `BOOL`/`HANDLE`**, que a camada OS
precisa normalizar para `-errno` (§2.5-7).

| o que o Seed emite hoje (sítio) | equivalente Windows | o que muda além do nome |
|---|---|---|
| instrução `syscall` (`runtime.sd` 82 + codegen 30) | `call *[rip+IAT]` em `kernel32`/`ws2_32`/`bcrypt` | shuffle `rdi→rcx`, `rsi→rdx`, `rdx→r8`, `rcx→r9`; 5º/6º em `[rsp+32]/[rsp+40]`; shadow space 32 B |
| `write(1/2, buf, len)` (`cg_io_tasks.sd:247,557,592`; `types.sd:965`) | `GetStdHandle` + `WriteFile` | `BOOL`+`GetLastError` em vez de `-errno`; console precisa `SetConsoleOutputCP(CP_UTF8)`; redirecionado já é byte-exato |
| `open`/`read`/`write`/`close`/`fstat` (`emit_rt_read_file_body` 5, `emit_rt_write_file` 3) | `CreateFileW`/`ReadFile`/`WriteFile`/`GetFileSizeEx`/`CloseHandle` | `fd` int → `HANDLE`; UTF-8 → UTF-16 na fronteira; *share modes* explícitos |
| `openat2(RESOLVE_BENEATH\|NO_MAGICLINKS)` (`emit_rt_read_file_beneath` 7) | **sem equivalente** | `CreateFileW` + `GetFinalPathNameByHandleW` + checagem de prefixo no wrapper |
| `getdents64` + `newfstatat` (`emit_rt_read_dir_soft` 5) | `FindFirstFileW`/`FindNextFileW` | ordem muda (é hash do NTFS), `size`/`kind` mudam → ordenar no wrapper |
| `mmap` do heap (`emit_rt_alloc` 1) | `VirtualAlloc` | `MEM_RESERVE` + commit em blocos de 64 KiB; granularidade 64 KiB, não 4 KiB (§2.5-9) |
| `exit` / `exit_group` (`cg_expr.sd:2671`, `checker.sd:4650`, `types.sd:970`) | `ExitProcess` (thread: `ExitThread`) | não há grupo de threads; `ExitProcess` já mata o processo inteiro, que é o que `exit_group` quer dizer |
| `arch_prctl(ARCH_SET_GS)` (`checker.sd:4479`) | **desnecessário** | o `gs` do Win64 já é o TEB; escreve-se `gs:[0x28]` (`ArbitraryUserPointer`) (§2.5-2) |
| `clone` + `mmap` de pilha (`cg_io_tasks.sd:1128,1297` e `:1115,1285`) | `CreateThread` / `_beginthreadex` | sem herança de registradores: record em `lpParameter` → `r13`; a pilha é do SO; `ExitThread` com retorno 0 |
| `clock_gettime(CLOCK_MONOTONIC)` (`emit_rt_clock_monotonic_ms` 1) | `GetTickCount64` / `QueryPerformanceCounter` | resolução e origem diferentes — o golden de tempo precisa de margem |
| `nanosleep` (`cg_expr.sd:2216`) | `Sleep` / `CreateWaitableTimerEx` | `Sleep` é ms e arredonda para cima; ns exige timer |
| `getrandom` (`emit_rt_net_random_u16` 1) | `ProcessPrng` / `BCryptGenRandom` | `BCryptGenRandom` precisa `bcrypt.lib` no IAT |
| sockets: `socket`/`bind`/`listen`/`accept`/`connect`/`send`/`recv`/`poll`/`setsockopt` (57 dos 58 sítios net; o 58º é o `getrandom` da linha seguinte) nos 19 stubs | Winsock 2: `WSAStartup` + as mesmas funções | `SOCKET` é ponteiro de 64 b (inválido = `INVALID_SOCKET`); `WSAPOLLFD` 16 B; `WSAEWOULDBLOCK`; `IPV6_V6ONLY` default 1; `WSAPoll` não reporta falha de `connect` |
| builtin `syscall(...)` (`cg_expr.sd:3148`; `spec/surface.txt:106`) | **sem equivalente — recusar por alvo** | é 1 dos 7 `unsafe_builtins` da superfície (`:100-106`); decisão §8-1 e o erro de checagem cita o alvo |
| `peek64/8`/`poke64/8`/`outb` e a janela MMIO (`surface.txt:102-105`, `cg_expr.sd:3279`, `checker.sd:4640`) | **recusar** (instrução privilegiada / mapeamento físico) | o precedente de mecanismo já existe: `disk_byte` é recusado fora do bare em `checker.sd:1574-1580` — a capacidade por alvo é o mesmo gancho |

**2. `.so` → DLL.** A superfície já existe na linguagem — `extern fn
native_add(...) from "libsample.so.1"` (`docs/LANGUAGE.md §5.5.1`,
`tests/ffi.sh`). A boa notícia: o Seed **não implementa `dlopen`**; ele monta as
tabelas de link dinâmico e deixa o loader resolver. Isso é exatamente o modelo
do PE, então o trabalho é trocar a *tabela*, não o *mecanismo*.

| Linux hoje (sítio) | Windows | nota |
|---|---|---|
| `.dynstr`/`.dynsym`/`.hash`/`.rela`/`.dynamic` e `DT_NEEDED` (`checker.sd:3503-3660`) | `.idata`: `IMAGE_IMPORT_DESCRIPTOR` + `INT` + `IAT` + hint/name | um descritor por DLL; `DLL Name` = o que `DT_NEEDED` diz |
| slot GOT carregado no *call site* (`g_ext_got`) | slot IAT na mesma posição | o *call site* não muda: `call *[rip+slot]`; **reusar `g_ext_got` como IAT** é o caminho mais curto |
| nome físico `"libsample.so.1"` no fonte | **nome lógico** `"sample"` resolvido por alvo (`sample.dll`, `libssl-3-x64.dll`) | o mesmo fonte não pode nomear as duas formas (§2.5-5) |
| `pthread_create`/`pthread_detach` só para a glibc inicializar TLS por thread (`cg_io_tasks.sd:1020-1030,1215-1230`) | `_beginthreadex` | `CreateThread` puro pula os inicializadores da CRT → heap por thread quebra |
| `PT_INTERP` + loader explícito (`emit_dynamic_header`, `runtime.sd:1424`) | nada: o loader do Windows não lê interp | o subsistema `CUI` do §7 substitui essa decisão |
| `dlopen`/`dlsym` (ou PEB walk + `GetProcAddress`) | **não fazer agora** | já se delega ao loader; link dinâmico em runtime é um escopo novo, não um port |

**3. ELF64 → PE/COFF.** É o mesmo contrato (“bytes que o loader executa”), com
unidades diferentes: ELF grava **endereços virtuais absolutos**, PE grava
**RVA** (deslocamento a partir de `ImageBase`). Como `VADDR` já é `0x400000`
(`target.sd:38`, §2.5-13), o número sobrevive — mas cada campo precisa da troca
de unidade.

| ELF64 (sítio) | PE/COFF | cuidado |
|---|---|---|
| `e_ident` mágica + versão (`runtime.sd:1363`) | `MZ` + `e_lfanew` + `Signature "PE\0\0"` | stub DOS mínimo |
| `e_type = ET_EXEC` | `Characteristics: EXECUTABLE_IMAGE` (+ `RELOCS_STRIPPED`) | sem `RELOCS_STRIPPED` **e** sem `.reloc`, o loader pode recusar com ASLR obrigatório |
| `e_machine = EM_X86_64` (62) | `Machine = 0x8664` | arm64 Windows usa o **mesmo contêiner** com `0xAA64` — é eixo ISA, não SO (§9) |
| `e_entry` (VA absoluto de `g_vaddr`) | `AddressOfEntryPoint` (**RVA**) | é o campo mais fácil de errar por unidade |
| `PT_LOAD` ×3, `p_vaddr`/`p_offset`/`p_flags` | `SectionHeader` de `.text`/`.data` + `Characteristics` | `SectionAlignment 0x1000`, `FileAlignment 0x200`; W^X vira flag por seção |
| `p_memsz > p_filesz` (bss zerada) | `.bss`: `VirtualSize > 0`, `SizeOfRawData = 0`, `PointerToRawData = 0` | os 64 MiB de heap (`HEAP`, `target.sd`) não ocupam bytes no arquivo |
| `e_phoff`/`e_shoff`, `.symtab`/`.strtab` | tabela de seções + COFF symtab opcional | `tests/symbols.sh` é `readelf -s` + `gdb`: decisão §8-12 antes do M2 |
| pilha via `RLIMIT` do kernel | `SizeOfStackReserve` **=** `SizeOfStackCommit` = 8 MiB (§2.5-3, medido em §0.3-3) | commit pequeno não serve: o 1º `sub rsp, 32768` sem sonda mata; default do MinGW (2 MiB / 4 KiB) mata o corpus |
| `PT_NOTE` PVH multiboot (`NOTE_TYPE_PHYS32_ENTRY`) | **sem equivalente** | `--boot` continua Linux/bare (§9) |
| build-id/strings do toolchain | `TimeDateStamp = 0`, `CheckSum = 0`, **sem Rich header**, padding estável | sem isso os goldens por alvo não são reproduzíveis |

**Sem equivalente direto** (o plano não deve fingir que há): PVH/multiboot;
`openat2 RESOLVE_BENEATH`; *dup* barato de socket (`fcntl F_DUPFD_CLOEXEC` do
`net_dup`); sinal `SIGPIPE`/`EPIPE` (Winsock devolve `WSAECONNRESET`, e a
ausência de sinal muda o `emit_stdout_check`); `epoll`/`signalfd`/`eventfd` (as
libs `io`/`http`/`web`); `syscall(...)` e MMIO como builtins.

**Custo da equivalência.** Dois escritores de cabeçalho viram um despacho +
`runtime_pe.sd`; 112 sítios de `syscall` viram um funil (`os_call`) mais o
thunk de shuffle de registradores; 42 stubs `emit_rt_*` ganham, para os grupos
de `stat`, `pollfd`, `dirent` e `timeval`, **dois corpos** em vez de um shim
fino — é onde a estimativa de M3/M4 do §6 vem, não da contagem de sítios.

## 3. Decomposição proposta

```
compiler/target.sd              (existe)  fatos linux-x86-64
compiler/target_windows.sd      (novo)    irmão: PE/COFF, Win32, WIN32_FIND_DATA,
                                          acessores + tabela de capacidades
compiler/os_call.sd             (**existe desde o M0, §0.4**) contrato de
                                  chamada ao SO:
                                          -> syscall no linux, -> API no windows;
                                          retorno normalizado em -errno, clobbers,
                                          shadow space, alinhamento
compiler/os_file.sd             (novo)    paths UTF-16, share modes, /dev/*,
                                          read_dir, openat2-equivalente
compiler/os_net.sd              (novo)    pollfd/SOCKET/erros/sockopt/WSAStartup
compiler/os_time.sd             (novo)    clock, sleep, random
compiler/runtime_pe.sd          (novo)    DOS/NT headers, seções, .bss, .idata
                                          (IAT + import descriptors), reloc
compiler/runtime.sd             (muda)    stubs passam pela camada os_*; 2
                                          escritores de cabeçalho viram despacho
compiler/checker.sd             (muda)    escolhe escritor, _start/args, layout,
                                          símbolos e capacidades
compiler/cg_io_tasks.sd         (muda)    CreateThread + prólogo + desk; sem
                                          mmap de pilha no Windows
compiler/cg_function.sd         (muda)    guard lê o piso via TEB no Windows
compiler/cg_aggregates.sd       (muda)    idem (guard de cópia)
compiler/cg_memory.sd           (muda)    idem (guard de cópia)
tests/, tests/bootstrap/        (muda)    goldens por alvo + harness
docs/                           (muda)    SUPPORT/DEVELOPMENT/DECISIONS
```

**O funil em números** (a medição está em §2 e §2.7): as **112** emissões inline
de `0f 05` — mais o par emitido por outro caminho em `runtime.sd:1297` (113º
sítio de byte) — viram **uma** forma de emitir chamada de SO. 82 delas estão
dentro de 24 funções `emit_rt_*` que já têm a mesma sintaxe; os outros **30**
estão em 14 funções do codegen: `cg_io_tasks.sd` 14 (`emit_write_stdout` 1,
`emit_stdout_check` 1, `emit_print_rune` 2, `emit_print_bool` 2,
`emit_task_stub` 2, `emit_thread_start` 3, `emit_task_new` 3),
`cg_control.sd` 5 (`emit_stmt_value`), `cg_expr.sd` 3 (`emit_call`),
`cg_memory.sd` 3 (`emit_rt_file_open_raw`/`_write`/`_release_raw`),
`checker.sd` 3 (`emit_runtime_stub`) e `types.sd` 2 (`emit_panic`). O desk **já
tem funil** (`emit_desk_load`, 13 chamadas, com ramo bare) e o piso são 4
guards + 1 escritor. Portanto o M0 é “trocar o ponto de emissão”, não “adicionar
112 ramos”.

Cuidado com a abstração: `os_call` deve ser um **emissor de chamada +
normalização**, não “um corpo para os dois SOs”. `pollfd`, `stat`, `sockaddr`,
`timeval` e `WIN32_FIND_DATA` diferem tanto que vários stubs terão **dois
corpos** (ou um `if` local). Orçar como shim fino subestima o M3/M4.

## 4. Invariantes não negociáveis

1. **M0 é refactor puro**: nenhum byte do ELF Linux muda. Prova: shas do corpus
   + `run_diff.sh` + `differential.sh` + os 581 casos OpenSSL.
2. O alvo novo não toca o emissor x86-64: se um sítio exigir mudar encoding,
   o eixo errado foi cortado.
3. Cada marco termina com um programa rodando no Windows e comparando **bytes**
   com a contraparte Linux, não “compilou”.
4. No código emitido para Windows não pode sobrar instrução `syscall` nem
   leitura literal de `gs:[0]`/`gs:[8]`; o primeiro é verificado por
   desassemblagem do `.text`, os segundos por gate de fonte no M2.5/M3.
5. Nenhum endereço absoluto novo sem registrar o slot na tabela de relocação.
6. Superfície e budget passam a ser **por alvo**: `syscall`, `outb`,
   `disk_byte` e as libs de evento não existem no Windows.

## 5. Marcos

**M0.0 — linha de base limpa. [FECHADO no Windows em 2026-11-25; a etapa 0 agora é reconciliar — ver §0.2]**
- `seed-lang` do Windows está em `b5fa9f2` com `git status` limpo (0 arquivos
  modificados): os 87 shas do corpus, o `.gitattributes` e o `_setmode` entraram
  no histórico, e o typo `fs:` → `gs:` não existe mais em `compiler/*.sd` nem
  em `docs/SUPPORT.md` (verificado por `grep`);
- o que a revisão 2 descrevia (“234 arquivos modificados, goldens divergindo do
  HEAD”) é o estado **do host**, não daqui: `evolua` está em `100d2ac` com 131
  arquivos sujos (§0.2). A divergência é a nova etapa 0;
- inventário regenerado e **recontado com padrão exato** nesta revisão:
  **112 pares** `0f 05` (+ 1 par por `push`), **41** `emit_rt_*` públicos
  (+ 1 privado = 42), **19** stubs `emit_rt_net_*`, 7 `readelf`, 2 `objdump`,
  88 exemplos, 57 scripts `.sh` em `seed-lang`, 1077 linhas com `REG_*` em
  `cg_*.sd`.

Gate: árvore limpa, `run_diff.sh` verde onde ele é reproduzível, goldens
estáveis e baseline commitado — **no Windows está**; a afirmação “verde nos dois
sistemas com os mesmos goldens” só volta a valer depois da reconciliação.

**Etapa 0 (nova, antes de qualquer M0)** — reconciliar as duas árvores: backup
dos 131 arquivos sujos do host, publicar o `b5fa9f2` do Windows como branch do
bare `/opt/sandbox/seed.git`, revisão arquivo a arquivo dos 92 conteúdos
divergentes e declarar qual máquina roda qual gate (§0.2).

**M0 — seletor de alvo como terceiro irmão do bare. [FECHADO em 2026-11-25 no
Windows — execução e desvios em §0.4]** Um binário, `--target=
windows` (ou palavra de modo, coexistindo com `bare`/`lir`/`opt`),
`target_windows.sd` com acessores + capacidades, `os_call` esqueleto, `seedc`
sem segundo binário. Inclui o **refusal por capacidade** de `syscall(...)`,
`extern ... from` e `outb`/`peek`/`poke`, usando o precedente que já existe
para `disk_byte` fora do bare (`checker.sd:1574-1580`). O refusal só pega no
alvo novo — o Linux continua aceitando, então o gate de byte-exatidão do §4-1
continua valendo: o resto do M0 é refactor puro.
Custo menor que a revisão 1 estimava; o risco é a forma (acessores, não `if`).

Gate: byte-exato do ELF Linux (shas + `differential.sh` + 581 OpenSSL) e
`concept_budget` por alvo verde.

**M1.0 — toolchain. [FECHADO em 2026-11-25]** Foi usada a opção B: WinLibs
GCC 16.2.0 (UCRT/POSIX) via `winget`, com GNU Make 4.4.1, binutils 2.47 e GDB
18.1; `C:\dev\toolchains\activate.sh` ativa o PATH e `CC=gcc`.
Gate: `make -C bootstrap seed0` executou.

**M1 — stage-0 nativo. [FECHADO em 2026-11-25]** `seed0.exe` compila e roda;
`-D__USE_MINGW_ANSI_STDIO=1` no MinGW; `_setmode` binário de stdout/stderr;
driver de teste no Git Bash/`cygpath`.
Gate: `run_diff.sh` **completo** (positivos + runtime + negativos + corpus) com
`fails=0` no Windows **e** no Linux; paridade Windows×Linux 88/88 (rc + sha de
ELF). Isso prova o port do C antes de qualquer PE.

**Correção de sequência lida no código (2026-11-25, ao preparar o M2.0).** O
gate escrito do M2.0 — "`hello world` no `.exe` com saída byte-idêntica" — **não
é alcançável com o M2.0 sozinho**, e o motivo é estrutural, não de esforço:

- O caminho que produz `total`/`img` em `checker.sd:4189-4226` usa `code_off`
  com **dois papéis simultâneos**: deslocamento no arquivo *e* RVA (o ELF
  mantém `p_offset == p_vaddr - base` por construção — o comentário em
  `checker.sd:4207-4209` diz exatamente isso). No PE os dois se separam
  (`SectionAlignment 0x1000` vs `FileAlignment 0x200`), então o writer precisa
  de um par `(rva, file_off)` por seção — trabalho de uma etapa, não de um campo.
- `emit_header` recebe `entry = g_vaddr + code_off` (**VA absoluto**); o PE quer
  `AddressOfEntryPoint` em **RVA** (§2.7 tabela 3). É a mesma variável com
  unidade diferente, portanto o despacho do cabeçalho e a montagem da imagem
  mudam juntos.
- Mesmo com um PE correto, o `.exe` **não roda**: o código emitido ainda cai em
  `0f 05` (recusado pelo funil desde o M0) e os guards ainda leem `gs:[8]`,
  que no Win64 é `StackBase`, não o piso — ou seja, o primeiro `hello` exige
  também o **M2.5 (TEB/piso)** e o **primeiro slice do M3** (`GetStdHandle` +
  `WriteFile` + `ExitProcess`).

Consequência: o M2 passa a ter um **esqueleto que anda** como primeiro marco
intermediário — M2.0′ = PE com `(rva, file_off)` + import real de `kernel32` +
`_start` no TEB + escrita no stdout pela API, com gate "roda e é byte-idêntico
no stdout". M2 (corpus sem rede/threads) vem depois, porque cada grupo de
stub do M3 depende do esqueleto existir. O §6 orça o M2 como está; o esforço
real do primeiro `.exe` que anda é M2.0 + M2.5 + um slice de M3 somados.

**M2.0 - PE mínimo + pilha.** *(executado; a imagem atual usa relocations e ASLR.)*
`IMAGE_DOS_HEADER` + `IMAGE_NT_HEADERS64` + `.text`/`.data`, base
`0x140000000`, `SizeOfStackReserve = SizeOfStackCommit = 8 MiB`, entry RVA,
`DYNAMIC_BASE`, `.reloc` DIR64, `NX_COMPAT`, `LARGE_ADDRESS_AWARE`,
subsistema CUI. O que o M2 escreve é a **sua** tabela de seções: o ld do MinGW
gera `.pdata`/`.xdata`/`.tls`/`.reloc` e `DllCharacteristics = 0x160` com
`DYNAMIC_BASE` ligado (§0.3-4) — não usar a saída do ld como oráculo de header.
Gate: `hello world` no `.exe` com saída byte-idêntica; `74_long_chain`/manyfn
sem stack overflow — e `74_long_chain` é justamente o caso que a tabela de
§0.3-3 prevê: com commit 4 KiB ele morre no primeiro frame.

**M2 — PE completo.** *(executado em 2026-11-25; medida e desvios em §0.5.)*
Seções alinhadas, `.bss` com `VirtualSize` e
`SizeOfRawData=0` para os 64 MiB do heap, IAT real com `kernel32`/`shell32`,
tabela de imports, `SizeOfImage`/headers, timestamp 0, padding estável.
Gate: corpus sem rede/threads + asserts de header (seções, RVA, stack reserve,
NX, imports), não só “rodou”.

**M2.5 — TEB e piso.** *(o piso sem `gs` está no código desde o M2.0′; a perna
de grep do gate é agora um gate de fonte, com o motivo medido em §0.5.)*
`_start` grava `gs:[0x28]` → `{desk, floor}`; piso lido
de `gs:[0x10]` **só vale porque o M2.0 escreveu `commit = reserve`** (§0.3-3) —
a asserção do gate é essa igualdade, não a leitura em si; single-thread. Gate:
grep “não sobrou `gs:[0]`/`gs:[8]`” + programa com alocações e recursão.

**M3 - serviços de SO.** *(fatia 1 de `open`/`read`/`write`/`fstat`/`close`
verde nos dois gates oficiais — números, causas corrigidas e lista do que falta
em §0.7.)* `CreateFileW`, `GetFileSizeEx`, `WriteFile`, `ReadFile`,
`CloseHandle`, conversão UTF-8/UTF-16, `/dev/null` e o `/tmp` provisionado pelo
gate estão em uso. `args()` agora decodifica a linha de comando UTF‑16 e expõe
os quatro primeiros argumentos em UTF‑8. `SYS_NANOSLEEP` já roteia para `Sleep`, mas seu chamador
atual é o caminho de espera de `join`, ainda bloqueado pela ausência de threads.
`read_dir`/`FindFirstFileW` e a contenção de `try_read_file_beneath` foram
implementados nas fatias 12 e 13; falta normalização completa de `GetLastError`.
O compartilhamento de arquivos fica em `FILE_SHARE_ALL` para todos os modos,
preservando a abertura concorrente permissiva do modelo POSIX; o exemplo
`85_shared_file_handles` confirma dois handles de escrita vivos no mesmo path.
**M3 slice 6 (2026-11-25):** the case passes in the Windows corpus with the
instruction scan enabled; `run_diff.ps1` also passes (`fails=0`). Result:
82 ok, 9 expected refusals, 0 gaps, breaks or skips.

**M3 slice 7 (2026-11-25):** `tests/windows/long_path.sd` constructs a 2048-byte
path and confirms `try_open` returns `Err` before `CreateFileW`, with no arena
leak. The Windows corpus passes with the instruction decoder enabled: 83 ok,
9 expected refusals, 0 gaps, breaks or skips. `fd` stale remains unreachable in
safe Seed after the owner is consumed by `close`.

**M3 slice 8 (2026-11-25):** `tests/windows/write_failure.sd` opens a file as
read-only, attempts `WriteFile`, and checks that the process reports the
expected fatal I/O diagnostic while the original file remains unchanged. The
Windows corpus passes with instruction decoding: 84 ok, 9 expected refusals,
0 gaps, breaks or skips. ReadFile failure coverage remains open.

**M3.5 — threads.** `CreateThread` com record em `lpParameter` → `r13`,
prólogo que preserva o que o stub usa, retorno 0/`ExitThread`, handle fechado,
pilha do SO (sem `mmap`), desk por thread via TEB, `_beginthreadex` para tasks
FFI. O serviço de espera de `join` já converte `timespec` para `Sleep`,
arredondando para cima em milissegundos; falta alcançar esse caminho com o
backend de thread. Gate: `spawn`/`join` e `parallel_for` byte-idênticos ao Linux.

**M4 — FFI e rede.** **Re-sequenciado nesta revisão**: a superfície já existe
no histórico do Windows (`6f7d8bb` landed `extern`/`syscall`/IPv6/net/clock),
então o M4 **não inventa nomes** — ele decide, por alvo, o que deles é recusado
e o que é emitido de outro jeito. Isso move parte do trabalho para o M0, porque
a tabela de capacidades é o que impede `syscall(...)` (`cg_expr.sd:3148`,
`surface.txt:106`) de ser aceito produzindo `0f 05` num `.exe`.
Primeiro FFI: IAT reusando `g_ext_got`, thunk Win64 (rdi→rcx, rsi→rdx, rdx→r8,
rcx→r9, 5º/6º na pilha, 32 B shadow), nomes lógicos de DLL, OpenSSL DLL,
`_beginthreadex` para tasks FFI. Depois rede: `WSAPoll` (ou `select` para
connect), `WSAPOLLFD` de 16 B, bits de evento, timeouts em ms, `WSAStartup` no
`_start`, `SOCKET` 64-bit e `-errno` mapeado — nos **19** stubs `emit_rt_net_*`
que a medição de §2 contou (58 emissões, não 56).
Gate: `tests/ffi.sh` equivalente + `tests/seedc_net.sh` + `X25519`/`GCM` do
`bench/measure.sh` no Windows.

**M4.5 — library scope decision.** Windows supports the core, crypto, and the
network, DNS, HTTP, and web paths covered by the Windows corpus. The general
`seed-libs/io` epoll event loop remains Linux-only. Its `signalfd`-shaped Windows
adapter is a narrow compatibility path for the HTTP supervisor and does not
provide a general event loop. Expand the Windows support matrix and smoke tests
before claiming support for additional library APIs.

**Fora de escala.** Segundo ISA (aarch64), `--boot`/PVH no Windows, `.ko`/driver,
PDB/ASLR completo, símbolos PE se a decisão for “fora”.

## 6. Esforço por marco (tamanho do trabalho, não prazo)

| marco | arquivos tocados | linhas novas ~ | risco |
|---|---|---|---|
| M0.0 | `.gitattributes`, `bootstrap/main.c`, docs, script de inventário | 50–100 | baixo |
| M0 | `target.sd`, `target_windows.sd`, `seedc.sd`, `checker.sd`, `LANGUAGE.md`, `DECISIONS.md` | 250–400 | baixo — refactor com gate de byte-exato |
| M1.0 | instalação, PATH, driver | 20–50 | baixo — depende de download; Git Bash já cobre o shell |
| M1 | `bootstrap/Makefile`, driver de teste | 60–120 | baixo — C portátil; stderr binário é o detalhe |
| M2.0 | `runtime_pe.sd`, `checker.sd`, `target_windows.sd` | 200–300 | médio — offsets de PE, stack reserve |
| M2 | `runtime_pe.sd`, `target_windows.sd` (IAT, .bss, reloc) | 300–450 | médio — contabilidade de PE |
| M2.5 | `checker.sd`, `cg_function.sd`, `cg_aggregates.sd`, `cg_memory.sd` | 100–160 | médio-baixo — TEB, 6 sítios |
| M3 | `os_*.sd`, stubs, `checker.sd`, `_start`, paths, args | 600–800 | médio — UTF-16, stat, share modes, erro |
| M3.5 | `cg_io_tasks.sd`, prólogo, TEB por thread | 150–250 | **alto** — prova o risco de thread + FFI TLS |
| M4 FFI | IAT/thunk, `checker.sd`, `cg_*.sd`, DLL de teste | 250–400 | **alto** — ABI Win64, DLLs, TLS |
| M4 rede | 18 stubs `emit_rt_net_*`, `os_net.sd`, `_start` | 700–1000 | **alto** — WSAPoll, erros, largura |
| M4.5 | `seed-libs/io`, `http`, `web`, DNS | 300+ | **alto/escopo** — decisão antes de codar |

As linhas do M3/M4 incluem os buracos que a revisão 1 não tinha (FFI, args,
paths, erros, pollfd, commit de memória); os números antigos estavam
subestimados para “port completo”.

## 7. Checklist mínimo do header PE

| campo | valor/decisão |
|---|---|
| DOS | `MZ` + `e_lfanew` válido; stub mínimo |
| `Machine` | `0x8664` |
| `Characteristics` | `EXECUTABLE_IMAGE \| LARGE_ADDRESS_AWARE` (`0x22`) - **sem** `RELOCS_STRIPPED`: a imagem carrega tabela `.reloc` |
| `Magic` | `0x20B` (PE32+) |
| `ImageBase` | `0x140000000` preferida, **não** `/FIXED`: com `DYNAMIC_BASE` + `.reloc` o loader pode mover a imagem (item em §0.7) |
| `SectionAlignment` / `FileAlignment` | `0x1000` / `0x200` |
| `SizeOfImage` | múltiplo de `SectionAlignment`, incluindo `.bss` de 64 MiB |
| `SizeOfHeaders` | headers + tabela de seções, alinhado a `FileAlignment` |
| `Subsystem` | `WINDOWS_CUI` (3) |
| `DllCharacteristics` | `NX_COMPAT \| DYNAMIC_BASE` (`0x140`); o bit `0x40` só entra quando `w_make_relocs` produziu tabela, e o gate confere os dois juntos |
| `SizeOfStackReserve` / `Commit` | 8 MiB / **8 MiB** — iguais, senão o primeiro frame de 32 KiB sem sonda mata (§0.3-3) |
| `EntryPoint` | RVA do `_start` Windows |
| Imports | `kernel32` (+ `ws2_32`, `bcrypt`/`advapi32`, `shell32` se usar `CommandLineToArgvW`) |
| IAT | slots preenchidos pelo loader; reusar o padrão GOT do FFI |
| `.bss` | seção real de 64 MiB; `VirtualSize=64 MiB`, `SizeOfRawData=0`, `PointerToRawData=0`; `SizeOfImage` inclui seu fim virtual |
| `IMAGE_DIRECTORY_ENTRY_BASERELOC` | RVA + tamanho da tabela DIR64 emitida por `w_make_relocs`, no fim dos dados crus de `.data`; validação de load rebasado ainda em aberto (§0.7) |
| `TimeDateStamp` | 0 (reprodutibilidade) |
| Checksum | 0 (EXE; não driver) |

## 8. Decisões que precisam sair antes do M0/M2

1. `syscall` por alvo: **recusar** (recomendado); erro de checagem cita o alvo.
2. Import: **IAT real** — **já decidido por construção** (§2.7 tabela 2: o Seed
   não faz `dlopen`, ele monta tabelas e delega ao loader, que é o modelo do
   PE). PEB walk/`GetProcAddress` só com evidência de que é necessário.
3. ASLR: **decidido pela emissão, não pelo texto antigo** — o que sai hoje é
   `DYNAMIC_BASE` + tabela `.reloc` DIR64 (`w_make_relocs`), sem `/FIXED`. O
   `/FIXED` primeiro nunca foi necessário e a validação de load rebasado ainda
   está aberta (§0.7): a tabela foi conferida estruturalmente, não por um
   loader com base deslocada.
4. Goldens: **diretório por alvo** (`corpus/<alvo>/NN.sha`); manifesto com
   target, toolchain e sha do repo.
5. OpenSSL: **fixtures do repo primeiro**. Medido (§0.3-6): o WinLibs instalado
   não tem `libcrypto.a` nem headers, então `-lcrypto` não linka no Windows e o
   `differential.sh` autoritativo é gate **exclusivo de Linux**. Para tê-lo no
   Windows é preciso instalar um OpenSSL de desenvolvimento — decisão a tomar
   antes do M3, não durante.
6. Alvo: **terceiro irmão do bare**, um binário (decidido na revisão 2).
7. TEB: **`gs:[0x28]` + `gs:[0x10]`** (decidido); protótipo no M2.5.
8. Prólogo de thread: `lpParameter` → `r13`, retorno 0/`ExitThread`, handle
   fechado, sem `mmap` de pilha.
9. FFI: nomes lógicos de biblioteca, thunk Win64, shadow space,
   `_beginthreadex` para tasks FFI; `file_fd`/`int` vs `HANDLE`/`SOCKET`.
10. Escopo das libs: io/http/web/DNS dentro ou fora? (recomendo fora até haver
    camada de eventos/DNS).
11. Harness: A (MSYS2 no gate) ou B (MinGW + Git Bash); **Git Bash já existe**
    neste host e cobre o shell/coreutils.
12. Símbolos: COFF symtab, PDB ou fora de escopo? (recomendo COFF simples ou
    fora, e marcar `symbols.sh` como Linux-only no primeiro caso).
13. Modelo de handle: tag/tabela para `file`; `net_dup` por refcount ou
    `WSADuplicateSocket`.
14. Normalização de erro: `os_call` devolve `-errno`; `VirtualAlloc` NULL e
    `GetLastError`/WSA mapeados.
15. Paths: camada que aceita `/` e `\`, mapeia `/dev/*`, `%TEMP%`, `\\?\`,
    e `dir_of` agnóstico de separador.
16. Pilha: `SizeOfStackReserve = SizeOfStackCommit = 8 MiB` (decidido por
    medição, §0.3-3). Com essa igualdade o piso é `gs:[0x10]`; sem ela o
    `StackLimit` é a janela comitada e o prólogo precisaria de sonda de pilha —
    abrir essa opção custa um M2 extra, e o plano não a assume.

## 9. O que não fazer agora

- Segundo ISA (aarch64/RISC-V) e a grade SO × ISA.
- `--boot`/PVH no Windows, driver `.ko`.
- PDB/ASLR completo antes de o PE básico estar byte-estável.
- Portar `seed-libs/io`, `http`, `web` e DNS por `/etc/*` sem antes decidir a
  camada de eventos/DNS.
- Reinterpretar `syscall` como chamada Win32: isso vazaria o mecanismo de
  import para a linguagem.
- `dlopen`/`dlsym`/`GetProcAddress`/PEB walk em runtime (§2.7 tabela 2): o
  modelo atual já delega resolução ao loader do SO, e um link dinâmico em
  runtime é escopo novo, não port.
