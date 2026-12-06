# SELFREPORT — logstats (C)

## Status

- **Passou.** 22/22 casos de aceitação (`spec/run_all.sh`): `22 passed, 0 failed`.
- **Perf:** `PASS perf`, melhor tempo **9 ms** (limite 5000 ms) com 100k linhas.
- **Testes próprios:** `24 passed, 0 failed` (`bash selftest`).
- **Memória:** `valgrind --leak-check=full --errors-for-leak-kinds=all`
  executado em caso de sucesso e em caso de arquivo inexistente; sem erros e
  sem vazamentos (o caso de I/O apenas retorna o código 1 esperado).
- **Compilação:** sem erros nem warnings com `-O2 -std=c11 -Wall -Wextra`.

## Tentativas de build

- **2 builds frios** via `check.cmd` (`BUILD_CLEAN=1 bash build.sh`), ambos com
  sucesso já na primeira compilação do código final.
- 1 build incremental adicional via `bash selftest`.
- Total de erros de compilação: **0**.

## Erros encontrados

Nenhum erro de compilação ou de teste na implementação. Houve apenas um
contratempo operacional no `sync.cmd`: o comando remoto
`find . -type f -name "*.sh" -exec sed ...` recebe o glob expandido pelo shell
quando existem **dois ou mais** arquivos `*.sh` no diretório, falhando com
`find: paths must precede expression`. Como `build.sh` é obrigatório, o
runner de testes foi renomeado para `selftest` (sem extensão `.sh`), deixando
apenas um `*.sh`. Nenhum ajuste em `spec/` ou no harness.

## Principais dificuldades

- Garantir a semântica exata de CRLF: o `\r` só é removido quando está
  imediatamente antes de `\n`; a última linha sem `\n` é contada normalmente.
- Comparação/ordenação de mensagens como bytes opacos (sem locale), usando
  comprimento + `memcmp`, e impressão com `fwrite` para preservar bytes.
- Distinguir "sem mensagem" de "mensagem vazia": ambas produzem mensagem de
  comprimento zero, e a linha de saída termina logo após o TAB.
- Detectar erro de leitura de diretório (não só arquivo inexistente) via
  `ferror` após o laço de `getline`.
- Gestão de memória: cópia de cada mensagem distinta na tabela hash, com
  `free` completo em todos os caminhos de saída.

## O que ficou de fora

- Nada da especificação obrigatória ficou de fora.
- Não há suporte a byte NUL dentro de mensagens (a especificação garante que os
  dados de teste não contêm NUL), nem validação de calendário (proposital).
