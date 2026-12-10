# Pontos de atrito encontrados pelo bench

> **Status das correções (2026-12-05).** As lacunas de biblioteca foram
> corrigidas em `seed-libs`: novos pacotes `sort`, `group` e `test`,
> `io.io_eprint`/`io_eprintln`, `text_lines` com CRLF, validação de duplicata e
> faixa em `cli`, e `fs_exists`. Continuam em aberto: `args()` completo
> (runtime), a documentação do teto do `Map` (2048 vs 8192), `set` de struct com
> expressão e `int()` de `u8`.

Os itens abaixo foram encontrados ao implementar `spec/SPEC.md` em Seed
(2026-12-05). Eles são reproduzíveis com `friction/run.sh`; esse script é
**diagnóstico**, não um gate: o comportamento observado é o que deve mudar
quando cada lacuna for corrigida.

| # | Atrito | Observado | Impacto no bench | Proposta |
|---|---|---|---|---|
| 1 | `args()` trunca em 4 argumentos | `len(args()) == 4` ao passar 6 | CLI com 5+ argumentos exigiu ler `/proc/self/cmdline` (só Linux) | copiar o vetor completo de `argv` no runtime |
| 2 | `Map` tem teto e a documentação diverge | aceita 8192 chaves; a 8193ª falha com `seedc: Map overflow`; `LANGUAGE.md` diz 2048 | o modelo, lendo a doc, evitou `Map` e agregou por ordenação: +código e 20–30× mais lento no caso de 100k linhas | corrigir a doc para 8192 e decidir se o teto sobe ou vira estratégia de derramamento |
| 3 | Sem escrita segura em stderr | `die` escreve em stderr e sai com 1; `exit(2)` não escreve nada | erro de uso com código 2 exigiu `unsafe { syscall(1, 2, ...) }` | builtin `eprint`/`eprintln` (ou wrapper de std) com contrato de código de saída |
| 4 | `set` de struct em `List` recusa expressão de chamada | erro do checker: exige variável ou literal | binding extra a cada transferência | aceitar qualquer rvalue do tipo do elemento, avaliado uma vez |
| 5 | `int()` aceita apenas `string` | erro `int() only from string` para `u8` | conversão manual de bytes | aceitar numéricos ou oferecer helper documentado |
| 6 | Documentação diverge do compilador | `main -> int` funciona, mas a doc diz `void`; `Map` real é 8192, a doc diz 2048 | o modelo usou `main -> int`; no `Map`, seguiu a doc e pagou em desempenho | atualizar `LANGUAGE.md` (o branch `feat/expressiveness` já corrige `main`) |
| 7 | Sem runner de testes padrão | cada pacote escreve seu próprio script de shell | tempo de teste inclui escrever o harness | `seed test` ou harness documentado no nível do projeto |

## Detalhe e evidências

### 1. `args()` truncado

Repro: `friction/args_more_than_four.sd`, executado com seis argumentos.
Observado: imprime `4` (e apenas `a b c d`). A limitação está registrada em um
teste de `seed-libs` (`mem/tests/segment_probe.sd`: “`args()` reaches four
arguments”), mas não em `docs/LANGUAGE.md`.

O workaround usado na implementação lê `/proc/self/cmdline` (vetor separado por
NUL) e usa `args()` como fallback. Isso resolve no Linux e não resolve em
alvos sem `/proc`.

### 2. Teto do `Map` e divergência da documentação

Repro: `friction/map_many_keys.sd`, que insere 8193 chaves.
Observado: 8192 chaves funcionam; a 8193ª falha com `seedc: Map overflow`
(comportamento já coberto por `tests/negative/map_overflow.sd`).

`docs/LANGUAGE.md` §7 ainda afirma “at most 2048 entries”. O runtime e o teste
negativo usam **8192**. A implementação do bench leu a documentação e decidiu
não usar `Map`, agregando por ordenação (O(n log n)). Para o caso de 100k
linhas com 500 mensagens distintas, o `Map` teria cabido — então o custo de
desempenho (282 ms contra 9–14 ms) é consequência de uma **decisão induzida por
documentação incorreta**, não de uma falha do runtime neste volume.

### 3. stderr

Repros: `friction/stderr_die.sd` e `friction/stderr_exit.sd`.
Observado: `die` produz stderr e código 1; `exit(2)` produz código 2 e stderr
vazio. A especificação exige stderr não vazio nos erros de uso, então o
implementador usou `unsafe { syscall(1, 2, bytes_ptr(b), len(b), 0, 0, 0) }`.

Esse é o atrito com maior chance de gerar código inseguro em programas comuns.

### 4. `set` de struct com expressão

Repro: `friction/struct_list_set.sd`.
Observado: o checker recusa `set(ref a, 0, get(ref b, 0))` e exige uma variável
ou um literal. O custo é pequeno (um `let`), mas aparece em qualquer
transferência entre listas de structs.

### 5. `int()` só de string

Repro: `friction/int_from_non_string.sd`.
Observado: recusa `int(byte_at(s, 0))` com `seedc: int() only from string in
this subset`. A implementação fez a conversão aritmética manualmente.

### 6. Divergência de documentação

- `fn main() -> int { return 3; }` compila na `main` `4c16f1e` e o processo sai
  com 3, mas `docs/LANGUAGE.md` afirma que `main` é `void`. O branch
  `feat/expressiveness` já corrigiu o texto.
- O teto do `Map` é 8192 no código e 2048 na doc (item 2).

Essas divergências não quebram a compilação, mas induzem decisões erradas de
projeto — foi o que aconteceu com o `Map`.

### 7. Runner de testes

Não há um comando de teste de projeto; as sessões escreveram scripts de shell
(150–332 linhas) e os executaram. Isso é contabilizado no tempo de teste de
cada linguagem, mas não é um defeito de linguagem — é uma lacuna de ferramenta.

## O que não é atrito

- CRLF: `text_lines` não remove `\r`, mas a spec exige a remoção; todas as
  linguagens tiveram de tratar isso. É uma decisão de biblioteca, não um bug.

## Piloto do release 0.1.7 (2026-12-10)

Walkthrough de máquina limpa: instalado via `make install` num prefixo
temporário (1m07s), `seed new`, `seed check/build/run`, `password` + `http`
vendorizados, hint de `system_requires` forçado de propósito, `seed test`.

O que funcionou sem atrito: o toolchain instalado corre `new`, `check`,
`build`, `run` e `test`; o hint do `system_requires` nomeia a dependência e
o SONAME em falta e `SEED_SYSREQ=warn` continua; o remap do libsodium deixa
o `password` correr neste host (`.26`).

| # | Atrito | Observado | Proposta |
|---|---|---|---|
| P1 | `seed init .` não deriva o nome do pacote | `project directory must yield a package name [a-z][a-z0-9_]*` com o directório actual válido; `seed init initcheck` funciona | resolver `.` para o directório real antes de derivar o nome |
| P2 | `seed new NAME .` recusa destino existente sem sugerir alternativa | `destination already exists: .` | sugerir `seed init` na mensagem |
| P3 | `pkg resolve`/`install` recusam o vendor completo | `dependency with more than 262144 bytes` ao copiar `password`+`http` inteiros (com tests/docs); `check`/`build`/`run` continuam a funcionar | ou o cap conta só os ficheiros importados, ou os três comandos aplicam a mesma regra |
