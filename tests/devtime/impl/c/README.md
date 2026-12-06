# logstats (C11)

Ferramenta de linha de comando que lê um log, valida linhas, agrega mensagens
por nível e imprime um relatório determinístico. Implementa a especificação
congelada em `spec/SPEC.md`.

## Compilar

```sh
BUILD_CLEAN=1 bash build.sh   # build frio: apaga logstats/*.o e recompila
bash build.sh                 # build normal
```

Requer apenas `gcc` (C11, libc). Gera `./logstats` no diretório.

## Executar

```sh
./logstats --file <path> [--level <DEBUG|INFO|WARN|ERROR>] [--top N]
./logstats -h | --help
```

- `--file` é obrigatório (uma vez).
- `--top` padrão `3`, faixa `1..1000000`.
- Códigos: `0` sucesso/help, `2` erro de uso, `1` erro de leitura.
- Caminhos são relativos ao diretório de trabalho.

## Decisões de projeto

- Leitura com `getline` (POSIX) linha a linha; `\n` removido e `\r` removido
  apenas quando imediatamente antes do `\n` (CRLF). A última linha sem `\n`
  também é contada.
- Validação do timestamp é puramente de forma (19 caracteres), sem calendário.
- Mensagens são bytes opacos: comparadas por comprimento + `memcmp` (ordem
  sem sinal, sem locale), nunca por `strcmp`.
- Agregação com uma tabela hash (open addressing, FNV-1a) por nível; cópias das
  mensagens são `malloc`adas e liberadas no fim.
- Ordenação: contagem decrescente, empate por bytes crescentes; `qsort`.
- Saída com `fwrite` para preservar bytes arbitrários (TABs, UTF-8).

## Limitações

- Sem suporte a NUL dentro de mensagens (os dados de teste não contêm NUL).
- Arquivo inteiro é lido em streaming, mas todas as mensagens distintas ficam
  em memória (adequado a 100k linhas; ~9 ms no caso de performance).
- Não há validação de calendário, conforme a especificação.

## Testes

```sh
bash selftest
```

Cobre agregação, empate de ordenação, linha malformada, arquivo vazio, filtro
por nível (inclusive nível ausente), `--top` maior que o número de mensagens,
arquivo inexistente, erros de uso, CRLF, ausência de `\n` final e mensagem
vazia. No servidor, `valgrind --leak-check=full ./logstats ...` não reporta
erros nem vazamentos.
