# logstats (Rust)

Ferramenta de linha de comando que lê um log, conta linhas válidas e
malformadas, agrega mensagens por nível e imprime um relatório determinístico.

## Compilar

```sh
bash build.sh              # build normal
BUILD_CLEAN=1 bash build.sh  # build limpo (remove target/ e logstats)
```

Requer `rustc` 1.96.1 (usado diretamente, sem cargo e sem crates externos).
Produz `./logstats` no diretório.

## Executar

```sh
./logstats --file <caminho> [--level DEBUG|INFO|WARN|ERROR] [--top N]
./logstats -h        # ou --help (somente como argumento único)
```

- `--top N`: 1..1000000, padrão 3.
- Sucesso: código 0. Erro de uso: 2. Erro de leitura: 1.
- `--level` filtra apenas os blocos impressos; `total`/`valid`/`malformed`
  sempre refletem o arquivo inteiro.

## Decisões de projeto

- `rustc` direto, sem cargo: build simples e reprodutível, zero dependências.
- Leitura do arquivo inteiro em memória; parsing em uma passada com
  `HashMap<Vec<u8>, u64>` por nível. Bytes opacos, sem validação de UTF-8.
- Linhas separadas por LF; um `\r` só é removido quando precede um LF (CRLF).
  Um `\r` no fim do arquivo (sem LF) faz parte dos dados.
- Ordenação: contagem decrescente e, no empate, mensagem em ordem crescente
  de bytes (comparação sem sinal).
- Validação estrita do timestamp (forma de 19 caracteres), sem validação de
  calendário; nível exatamente em maiúsculas; espaço único antes do nível.

## Limitações

- Arquivos grandes são carregados inteiros na memória.
- Sem suporte a `--flag=valor`; flags e valores são argumentos separados.
- Não há validação de UTF-8 nem interpretação de locale (por especificação).

## Testes

```sh
bash tests/run_tests.sh
```

Cobrem agregação, empate de ordenação, linhas malformadas, arquivo vazio,
filtro por nível, `--top` maior que o número de mensagens, arquivo
inexistente, erros de uso, ajuda, CRLF e ausência de newline final.
