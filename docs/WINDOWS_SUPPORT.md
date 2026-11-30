# Windows support matrix

This matrix describes the Windows x86-64 target in `seed-lang`. A capability is
listed as supported only when the Windows corpus has a corresponding runtime
check. It does not claim that every API in the companion `seed-libs` is portable.

## Support level

**Windows x86-64: supported subset (beta).** It is not a complete platform
parity claim. The compiler, PE runtime and the areas in the matrix below pass
the Windows corpus (124 successful cases, 1 expected refusal, 0 gaps, 0 breaks,
0 skips). The documented gaps are:

- the general `seed-libs/io` event loop is Linux-only; the Windows adapter is
  narrow and exists for the HTTP shutdown path;
- `seed-libs/sync`, `channel` and `task` have no Windows backend;
- generic Linux `syscall(...)` returns `-ENOSYS` and privileged MMIO is refused;
- `seed-libs/tls` is still client-only, and TLS 1.2, the TLS server and Windows
  remain open; HTTPS through OpenSSL is covered separately;
- HTTP static-file root enforcement uses Linux `openat2`;
- Windows ARM64 is planned, not implemented;
- Windows validation is the corpus, not the full Linux `gates-fast` /
  `gates-broad` / `gates-full` chain.

The support-level definitions are in
[`PLATFORMS.md`](PLATFORMS.md#support-levels).

| Area | Windows status | Regression coverage and limits |
|---|---|---|
| Compiler and PE runtime | Supported | `tests/windows_corpus.ps1 -CheckInstructions`; stage-0 differential gate. |
| Files and paths | Supported subset | Open, read, write, close, directory listing, bounded reads, and UTF-8 paths. `43_try_open` and `49_try_read_file` cover missing paths; `open_directory_failure` covers `ERROR_ACCESS_DENIED`/`EACCES` when opening a directory as a regular file; `open_sharing_failure` covers `ERROR_SHARING_VIOLATION`/`EACCES`; `read_dir_file_failure` covers `ENOTDIR` for a regular file passed to `read_dir`; `write_failure` covers access denied; `read_failure` covers a locked file; `invalid_handle_read` covers stale-handle `EBADF` mapping. `task_file_io` repeats concurrent `write_file`/`read_file` cycles and checks transferred-handle ownership; `task_directory_services` repeats eight concurrent `read_dir` and `try_read_file_beneath` cycles on distinct roots. Handle-table allocation and retirement use an atomic lock, and directory enumeration keeps per-descriptor search data. |
| Seed tasks | Supported | `spawn`, `join`, implicit task-scope waits, and `parallel_for`; see the task cases in the Windows corpus. |
| Native FFI | Supported | Win64 ABI, multiple imported DLLs, and CRT thread-local state have native fixture coverage. |
| TCP and UDP | Supported subset | IPv4/IPv6 loopback, timeouts, descriptor duplication, accepted-client workers, and descriptor ownership are covered. Other socket operations are not part of the Windows contract. |
| DNS | Supported subset | System hosts/resolver mapping, explicit-resolver A/AAAA requests, and hostname-based loopback crawling are covered. |
| HTTP | Supported subset | Client requests, route serving, reusable workers, shutdown supervision, and loopback crawling are covered. |
| HTTPS | Supported subset | OpenSSL 3 client/server, certificate and hostname validation, redirects, request timeout, and concurrent clients are covered. OpenSSL runtime DLLs must be available beside the executable or on the DLL search path. |
| General `seed-libs/io` event loop | Linux-only | The epoll-based event loop is not available on Windows. A narrow `signalfd`-shaped adapter exists only for the HTTP shutdown supervisor. |
| Raw Linux syscalls and MMIO | Unsupported | Generic `syscall(...)` returns `-ENOSYS`; privileged MMIO operations are refused by the checker. The signal-control adapter is a platform-specific exception. |

Run the Windows regression matrix with:

```powershell
pwsh -NoProfile -File tests/gates.ps1 -CheckInstructions
```

The Windows path is PowerShell 7 only. It does not require Git Bash, MSYS2,
GNU make or the POSIX shell tools. The commands are in
[`WINDOWS_POWERSHELL.md`](WINDOWS_POWERSHELL.md). `tests/gates.ps1` runs the stage-0
differential, the PE corpus and the HTTP signal integration; the individual
runners remain available for diagnosis.

The current corpus totals and its per-case coverage are recorded at the top of
[`WINDOWS_PORT.md`](WINDOWS_PORT.md).

The corpus cannot reliably produce `ERROR_HANDLE_DISK_FULL` without filling a
volume. Both the open and stream error paths map that code (39) to `ENOSPC`.
The `invalid_handle_read` case exercises `ERROR_INVALID_HANDLE` (6) through the
stream error path; the corresponding open-path branch has no deterministic
runtime fixture.
