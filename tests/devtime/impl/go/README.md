# logstats (Go)

Ferramenta de linha de comando que lê um arquivo de log, conta linhas válidas
e malformadas, agrega mensagens por nível e imprime um relatório determinístico.
Implementação em Go, apenas biblioteca padrão.

## Compilar

```sh
bash build.sh              # build incremental
BUILD_CLEAN=1 bash build.sh  # build do zero (apaga logstats, .gocache, go.sum)
```

O build usa cache local (`GOCACHE=$PWD/.gocache`, `GOPATH=$PWD/.gopath`),
`GO111MODULE=on` e `CGO_ENABLED=0`. O binário gerado é `./logstats`.

## Executar

```sh
./logstats --file app.log
./logstats --file app.log --level INFO --top 10
./logstats --help
```

- `--file <path>` obrigatório, exatamente uma vez.
- `--level LEVEL`: `DEBUG`, `INFO`, `WARN` ou `ERROR`; filtra apenas os blocos
  impressos (total/valid/malformed continuam refletindo o arquivo inteiro).
- `--top N`: `1..1000000`, padrão 3; máximo de mensagens por bloco.
- Códigos: 0 sucesso/ajuda, 1 erro de leitura, 2 erro de uso.

## Decisões de projeto

- Análise em uma passada sobre os bytes: linhas separadas por LF, com remoção
  de um CR imediatamente antes do LF; a última linha sem LF também conta.
- Validação do timestamp por posição (forma fixa de 19 caracteres), sem
  validação de calendário, conforme a especificação.
- Mensagens são chaves `string` e a ordenação usa a comparação nativa de Go,
  que é byte a byte (sem locale): contagem decrescente e, no empate, mensagem
  crescente.
- Saída montada com `bufio.Writer` e `strconv` para evitar formatação custosa.

## Limitações

- Sem validação de UTF-8 (bytes opacos); todos os casos de teste são UTF-8.
- Um CR no fim da última linha sem LF não é removido (a spec só define CRLF).
- Não há suporte a `--flag=valor`; valores são argumentos separados.

## Testes

```sh
GOCACHE="$PWD/.gocache" GOPATH="$PWD/.gopath" GO111MODULE=on go test ./...
```

Os testes cobrem agregação, empate de ordenação, linha malformada, arquivo
vazio, filtro por nível, `--top` maior que o número de mensagens, arquivo
inexistente, diretório como entrada, CRLF, linha final sem LF, mensagem vazia,
erros de uso e um arquivo de 100.000 linhas.
