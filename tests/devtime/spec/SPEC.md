# Especificação congelada — `logstats` (experimento de tempo de desenvolvimento)

Versão: 1.0 (congelada em 2026-12-05)
Este documento é o **único** contrato de comportamento. Não altere nada em `spec/`.

## 1. Objetivo

Implementar uma ferramenta de linha de comando chamada `logstats` que lê um
arquivo de log, conta linhas válidas e malformadas, agrega mensagens por nível e
imprime um relatório determinístico.

A mesma especificação é implementada em C, Go, Rust e Seed. O tempo de
desenvolvimento é medido por sessão (ver `RUNBOOK.md`).

## 2. Interface de linha de comando

```
logstats --file <path> [--level <LEVEL>] [--top N]
logstats -h
logstats --help
```

- `--file <path>`: **obrigatório**, exatamente uma vez. Caminho relativo ao
  diretório de trabalho atual.
- `--level <LEVEL>`: opcional, no máximo uma vez. Valor deve ser exatamente
  `DEBUG`, `INFO`, `WARN` ou `ERROR` (maiúsculas).
- `--top N`: opcional, no máximo uma vez. Inteiro decimal `1 <= N <= 1000000`.
  Padrão: `3`.
- `-h` / `--help`: impresso **somente** quando for o único argumento.
- Qualquer outra combinação é erro de uso.

### Códigos de saída

| Situação | Código | stdout | stderr |
|---|---:|---|---|
| Sucesso | 0 | relatório completo | vazio |
| Erro de uso (flag ausente/desconhecida, valor inválido, repetição) | 2 | vazio | mensagem iniciando com `error:` |
| Erro de leitura do arquivo (não existe, permissão, diretório) | 1 | vazio | mensagem iniciando com `error:` |
| `-h` / `--help` | 0 | texto de uso | vazio |

O texto exato das mensagens de erro **não** é comparado, mas deve ser legível.

## 3. Formato de entrada

Arquivo de texto dividido em linhas por `\n` (LF).

- Um `\r` imediatamente antes do `\n` (CRLF) é removido antes da análise.
- O arquivo pode ou não terminar com `\n`; não existe linha vazia extra no fim.
- Arquivo vazio tem **0 linhas**.
- Bytes são tratados como opacos (não há validação de UTF-8).
  **Todos os arquivos de teste são UTF-8 válido**; nenhum caso exige tratar
  bytes inválidos.

### Linha válida

Forma: `AAAA-MM-DD HH:MM:SS NÍVEL[ mensagem]`

- Timestamp: exatamente 19 caracteres, apenas dígitos nos campos e os
  separadores `-`, `-`, espaço, `:`, `:` (regex de forma:
  `^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$`).
  **Não** há validação de calendário: `2019-13-99 99:99:99` é aceito.
- Um único espaço separa o timestamp do nível.
- Nível: exatamente `DEBUG`, `INFO`, `WARN` ou `ERROR`.
- Se houver um espaço após o nível, o restante da linha é a mensagem. A
  mensagem pode ser vazia (`... INFO` e `... INFO ` produzem a mensagem vazia).
- Espaços à esquerda do timestamp, dois espaços antes do nível ou nível em
  minúsculas tornam a linha **malformada**.

Toda linha que não casa com a forma acima é **malformada** (inclusive linha em
branco).

## 4. Agregação

- `total` = número de linhas do arquivo.
- `valid` = linhas válidas.
- `malformed` = `total - valid`.
- Para cada nível, `count` = número de linhas válidas daquele nível.
- Para cada nível, agrupar mensagens **iguais byte a byte** e contar.

`--level` filtra **apenas os blocos impressos**. `total`, `valid` e
`malformed` sempre refletem o arquivo inteiro.

## 5. Saída padrão (bytes exatos)

```
total=<total>
valid=<valid>
malformed=<malformed>
level=<NÍVEL> count=<count>
<contagem>\t<mensagem>
<contagem>\t<mensagem>
```

Regras:

1. As três primeiras linhas sempre aparecem, nesta ordem, em decimal sem
   zeros à esquerda.
2. Blocos de nível vêm em ordem fixa: `DEBUG`, `INFO`, `WARN`, `ERROR`.
3. Sem `--level`: imprimir apenas blocos com `count > 0`.
4. Com `--level`: imprimir **apenas** aquele bloco, mesmo com `count = 0`.
5. Dentro de um bloco: no máximo `N` mensagens, ordenadas por contagem
   **decrescente**; empate resolvido por mensagem em ordem **crescente de
   bytes** (comparação sem sinal, sem locale).
6. Separador entre contagem e mensagem: um **TAB** (`\t`). Mensagem vazia
   produz uma linha terminada logo após o TAB.
7. Fim de cada linha: LF (`\n`). O relatório termina com LF.
8. Nenhum espaço em branco extra no fim das linhas.

### Exemplo

Entrada:

```
2026-01-01 10:00:00 INFO starting
2026-01-01 10:00:01 INFO starting
2026-01-01 10:00:02 WARN slow
2026-01-01 10:00:03 BAD nope
```

Saída (`--top` padrão 3):

```
total=4
valid=3
malformed=1
level=INFO count=2
2	starting
level=WARN count=1
1	slow
```

## 6. Ajuda

`-h` ou `--help`, sozinho, imprime em stdout uma primeira linha que começa com
`usage:` e sai com código 0. O restante do texto é livre.

## 7. Desempenho

Com um arquivo de 100.000 linhas válidas e `--top 3`, o programa deve terminar
em menos de **5 segundos** neste servidor e produzir a saída correta.

## 8. Entregáveis (obrigatórios)

Dentro de `impl/<linguagem>/`:

1. Código-fonte completo.
2. `build.sh` executável que compila a partir do zero quando a variável de
   ambiente `BUILD_CLEAN=1` está definida e produz `./logstats` no diretório.
   Sem `BUILD_CLEAN`, pode reaproveitar artefatos (build incremental).
3. Testes automatizados próprios (qualquer formato) cobrindo, no mínimo:
   agregação, empate de ordenação, linha malformada, arquivo vazio, filtro por
   nível, `--top` maior que o número de mensagens, arquivo inexistente e erro
   de uso.
4. `README.md` de no máximo uma página: como compilar, como executar, decisões
   de projeto, limitações conhecidas e como rodar os testes.

O binário final **deve** se chamar `logstats` e ser executável.

## 9. Restrições

- Sem acesso à rede.
- C: apenas a biblioteca padrão (libc) e `gcc`.
- Go: apenas a biblioteca padrão; sem módulos de terceiros.
- Rust: apenas a biblioteca padrão; sem crates externos.
- Seed: apenas o compilador fornecido, `seed-libs` e o framework `seed-web`
  fornecidos (ver `ENVIRONMENT.md`). A implementação **deve usar o framework
  `seed-web`** em código efetivamente executado pelo binário (importar e
  chamar seus pacotes; um import não utilizado não conta).
- Não alterar `spec/` nem qualquer arquivo fora de `impl/<linguagem>/`.
- Não ler implementações de outras linguagens nem o diretório `judge/`.

## 10. Aceitação

A entrega é aceita se:

- compila sem erros com `BUILD_CLEAN=1 bash build.sh`;
- passa **todos** os casos de `spec/cases/` via `spec/run_all.sh`;
- passa `spec/perf.sh`;
- contém os quatro entregáveis da seção 8;
- `README.md` tem no máximo uma página (aprox. 60 linhas);
- na implementação Seed, o framework `seed-web` fornecido é efetivamente
  importado e usado no fluxo do binário.

Correção é julgada apenas pelo comportamento observável (stdout, stderr,
código de saída), não pela estrutura interna do código.
