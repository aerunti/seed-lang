# Concisão, expressividade e composição em Seed

**Entrada para implementação:** a Parte IV (§20–25) é o plano vigente desta rodada. Ela amplia o escopo mínimo anterior para genéricos e closures locais e substitui a proposta de ordenação intrínseca por uma implementação em biblioteca. As prioridades e exclusões anteriores ficam como histórico onde houver conflito.

**Atualização:** 2026-12-03. **Árvore analisada:** worktrees `C:\dev\seed-composition\seed-lang` e `C:\dev\seed-composition\seed-libs`, branch `feat/expressiveness`, com alterações locais ainda não incorporadas à base. A tabela do §8 e o catálogo recuperado preservam o diagnóstico anterior; o balanço comparativo dos §§3–5 descreve a implementação atual desta worktree.

**Este documento é a única cópia viva** do conteúdo recuperado do export `concis-o-e-expressividade-de-seed.json` já removido (sessão de 2026-12-03, worktree `C:\dev\seed-composition\lang`), que descrevia `COMPOSITION_SPEC.md`, `COMPOSITION_ROADMAP.md`, `COMPOSITION_MIGRATION.md` e `COMPOSITION_BASELINE.md`. Esses arquivos **não existem** no checkout atual (`docs/` não os contém); a base declarada por eles era `seed-lang` `e2eaca9f` / `seed-libs` `c86933d`.

Três partes: **I — diagnóstico** (o que é verboso por biblioteca, o que é verboso por linguagem), **II — propostas** de composição C1–C11 com o estado real verificado hoje, **III — execução e medição**.

**Status operacional (2026-12-05):** a fonte de status vigente é `C:\dev\seed-lang\EXPRESSIVENESS.md` §12.1. A §12 abaixo é histórica. E1/E2 e E3.1–E3.4 foram concluídas; E4.1 (funções nomeadas como valores) e E5.1 (closures locais com captura por valor) estão implementadas no subconjunto escalar em x86-64. A fase C3.1 também está concluída: `m[k]`/`m[k] = v` canonicalizam para `get`/`set` e `f(ref l[i])` empresta elemento escalar durante a chamada. C3.2 adiciona `l[i].field = x` para campos `int`/`bool`, e C4.1 aceita `for x in List[S]` para struct `S` sem ownership (cópia por elemento). C2.1 adiciona `List[List[T]]` move-only; C2.2 leitura/cópia profunda; C2.3 escrita aninhada int/bool; C2.4 adiciona `Map[string,List[T]]` via value store lateral (set move, get copia, drop recursivo). C1.1 adiciona `bytes` como campo. C4.2 adiciona `for k, v in Map`. C7.1 resolve imports por alvo (`<base>/<target>.sd` com fallback), com diagnóstico de caminhos e ambiguidade. C7.2 adiciona `import ... as alias` e chamadas `alias.fn(...)` para funções `pub`. Os gates Linux x86-64, macOS arm64/x86-64, `make libs` e `docs/budget/surface-audit` passaram. Os pilotos E3/E4/E5 foram re-medidos com os consumidores reais em `tests/pilots/real`: `pub struct Stack[T]` com int+FsOut em dois módulos mede 53 → 32 linhas (−40%) e valida E3.2; o fold no flat_tree e a chave do sortfield exigem closure em callback e ficam recusados, então E4.1/E5.1 seguem **congelados** e a Fase 4 não começa. C4.3 recusa mutação do contêiner dentro do seu próprio `for` (push/pop/remove_at/set, `l[i]=x`/`m[k]=v` e atribuição), mantendo leituras `get`/`m[k]`. Isolamento de nomes privados entre módulos e acesso qualificado a tipos ficam fora deste slice. Caminho crítico concluído; a Fase 5 segue incremental. Fase 5 iniciada: o exemplo executado 90_adoption cobre List[List[T]], Map[string,List[T]], campo bytes e import por alvo com alias; START_HERE, CHANGELOG e BENCHMARKS foram atualizados. CSV executado em `examples/91_csv.sd`: linhas List[List[string]] em laço com rebind são aceitas (o join verifica moves vivos), Map[string,List[string]] corrigido e `mem_live` na base; JSON/HTTP seguem incrementais. JSON-shaped em `examples/92_json.sd` (matriz + objeto via parâmetro ref; retorno aninhado por valor ainda recusado). HTTP tem gate loopback (`tests/http_adoption`) nos gates Linux/macOS/Windows. C2.2 agora retorna List[List[T]] por valor e C2.4 aceita value_at(ref m,i) e for k,v sobre Map com List, ambos com cópia profunda; cópia do Map e retorno do Map por valor seguem fora. Cópia do Map com List é recusada com o idioma `for k, v` + `set` como rebuild documentado (ver `tests/intersections/map_list_rebuild.sd`).

## 0. Matriz consolidada de estado (2026-12-06)

Fonte única de estado; as Partes II–III são histórico e o §11 está defasado
(orçamento vigente: 27 builtins seguros, 8 type forms — ver `spec/budget.json`).

| Trilha | Estado na `main` | Próxima decisão |
|---|---|---|
| E1/C10b (`?` troca sucesso), C3 (índices/lvalues), C1 (`bytes` campo), C2/C4 (contêineres aninhados, `for k,v`), C7 (imports por alvo + alias `pub`) | Implementado e medido nos pilotos; gates Linux/macOS/`libs` verdes | Fase 5 incremental: JSON/HTTP e retorno de `Map` por valor |
| E3 — genéricos do usuário | Monomorfizado (fn/struct/enum/resource), inferência parcial; `Stack[T]` 53→32 linhas | Manter; candidatos `List[struct]`/campos `f64` só com consumidor |
| E4.1 — fn nomeadas como valor | Subconjunto escalar x86-64; **piloto recusado** (fold precisa de acumulador `ref`) | Milestone de decisão: estender com `ref` sem escape ou congelar como non-goal |
| E5.1 — closures locais | Captura por valor, `int`, não escapam; **piloto recusado** (chave do `sortfield` precisa de callback capturante) | Idem E4: callback com captura não-escapante (§25) ou congelamento oficial |
| C5 `main -> Result`, C6 `str(f64)`/`read` | Pendente (payload `void`; orçamento no teto) | Decisão própria em `DECISIONS.md`; `read` via `std.os` ou subida de teto |
| Branch `feat/expressiveness` | Incorporada: cherry-pick `d6b657c` (rebuild de `Map`); do diff `cg_expr`, só a guarda de closures removida (evidência no `macmini`: `closure_capture` roda no arm64 com saída idêntica); a de fn-values permanece (tradutor rejeita a forma `0f 11` emitida) | Arquivar worktree; suporte a `0f 11` no tradutor destrava fn-values no arm64 |
| Toolchain sem scripts | Fases 0–2 (runners) em Seed; restam suítes `tests/*.sh`, macOS, Windows `.ps1`, `seed-libs`, 2 `.py` | Ver `docs/SELF_HOSTED_TOOLCHAIN.md` §9 item 7 (ordem conjunta) |

A regra do projeto vale em tudo: **um conceito novo tem de remover mais do que acrescenta**, com consumidor real, testes semânticos e registro em `docs/DECISIONS.md`. A análise prioriza a implementação quando a documentação diverge. As contagens são de código-fonte; não foi executado um benchmark comparativo nem compilado o conjunto de microexemplos das cinco linguagens.

**Tese:** Seed é concisa para usar operações prontas, mas perde concisão quando precisa combinar tipos e comportamentos novos. Parte disso se resolve por bibliotecas; parte exige completar o compilador; outra parte decorre de decisões deliberadas da linguagem.

---

# Parte I — Diagnóstico

## 1. Como comparar linhas de código corretamente

É preciso distinguir:

- **Código da aplicação:** o que o consumidor escreve.
- **Adaptações específicas:** wrappers, conversões e especializações necessários para aquela aplicação.
- **Biblioteca reutilizável:** implementação que não deve ser recontada em cada programa.

Daí duas contagens por programa, que **não devem ser colapsadas numa só**:

- **app-only** — linhas do programa do consumidor, com a biblioteca padrão tratada como grátis;
- **entregue** — app + as linhas de biblioteca de que ele precisa nesta árvore.

A segunda mostra o custo do ecossistema; a primeira mostra a ergonomia da linguagem.

Uma chamada `http_get(...)` pode ser igualmente curta em qualquer linguagem que tenha essa API. Isso demonstra uma boa biblioteca, não maior expressividade da linguagem. Também devem ser equivalentes o tratamento de erros, a liberação de recursos e os dados processados: comparar uma operação que encerra o programa na falha com outra que recupera o erro favorece artificialmente a primeira.

## 2. O que bibliotecas resolvem sozinhas

Seed **já dispõe** de várias operações que eliminam código repetitivo:

| Necessidade | Solução disponível | Diagnóstico |
|---|---|---|
| Dividir, juntar e limpar texto | `text_split_all`, `text_join`, `text_trim` | Biblioteca |
| Ler arquivo como linhas | `fs_try_read_lines` | Biblioteca |
| Formatar números | `format_zero_pad`, `format_f64` | Biblioteca |
| Trabalhar com JSON | `json_parse_into`, `json_serialize` | Biblioteca para representação JSON concreta |
| Fazer requisição HTTP | `http_get` | Biblioteca |
| Comunicação entre tarefas | `chan_send`, `chan_recv` | Biblioteca, com buffers e ciclo de vida explícitos |
| Ordenar linhas por campo | `sf_sort` | Biblioteca especializada |

Exemplos concretos estão em [text.sd:141](../seed-libs/text/src/text.sd#L141), [fs.sd:84](../seed-libs/fs/src/fs.sd#L84), [json.sd:523](../seed-libs/json/src/json.sd#L523) e [http.sd:2582](../seed-libs/http/src/http.sd#L2582).

**Portanto, ausência de JSON, HTTP, formatação ou canais no núcleo não justifica adicionar esses recursos à linguagem.**

Até um laço aparentemente verboso, como "somar os inteiros positivos", pode virar uma função concreta de biblioteca. O problema estrutural aparece quando se deseja fornecer **uma única função reutilizável para tipos e operações arbitrários**.

## 3. Onde bibliotecas não resolvem integralmente

### A. Abstrações sobre tipos e comportamentos

Seed não permite generics definidos pelo usuário nem funções como valores. A restrição é deliberada: [docs/DECISIONS.md:8](docs/DECISIONS.md#L8) e [docs/LANGUAGE.md:218](docs/LANGUAGE.md#L218).

Isso impede uma biblioteca comum de oferecer, de maneira aberta e tipada:

```text
sort_by(lista, comparador)
map(lista, transformação)
filter(lista, predicado)
Channel[T]
```

É possível oferecer versões concretas, parâmetros de configuração ou despacho por tags. **Não é impossível realizar a operação; falta expressar a abstração geral.**

O exemplo real é [sortfield.sd:22](../seed-libs/sortfield.sd#L22): `sf_sort` tem 38 linhas não vazias e sem comentários, mas sua chamada é curta. A limitação não são essas 38 linhas: é que o algoritmo fixa o tipo e a comparação, em vez de receber um comparador arbitrário.

Comparação importante:

- **C:** não tem generics, mas permite callbacks por ponteiros de função.
- **Go:** bibliotecas combinam generics e funções/closures.
- **Rust:** iteradores são biblioteca, apoiada em generics, traits e closures.
- **Zig:** parametrização em compilação e funções/comparadores permitem bibliotecas gerais, sem exigir closures capturantes.

**A concisão de uma biblioteca depende também dos mecanismos que a linguagem oferece para construí-la.** É essa dependência que a Parte II endereça.

### B. Propagação de erros que muda o tipo do sucesso

O `?` agora aceita `Result[A, E]` em uma função que retorna `Result[B, E]`, inclusive quando `A` e `B` têm layouts diferentes. O tipo de erro deve ser idêntico: não há conversão automática. Por exemplo:

```seed
fn positive() -> Result[bool, int] {
  return Result.Ok(lookup()? > 0);
}
```

Em Rust, com a função auxiliar correspondente:

```rust
fn positive() -> Result<bool, i64> {
    Ok(lookup()? > 0)
}
```

O ganho aparece em `fs_try_read_lines`: o corpo passou de sete para três linhas, eliminando os dois braços de `match`. Rust pode ainda converter erros via `From`; Zig propaga uniões de erro e permite coerção de subconjuntos de erros. Go geralmente retorna `error` como segundo resultado e testa-o explicitamente; em C, o protocolo depende da API. Isso aproxima Seed de Rust e Zig nesse caso específico, sem igualar seus sistemas de erro. Referências: [Rust Reference: `?`](https://doc.rust-lang.org/reference/expressions/operator-expr.html), [Zig: error unions e `try`](https://ziglang.org/documentation/0.15.2/), [Go: erros](https://go.dev/wiki/Errors).

### C. Recursos existentes que não se combinam uniformemente

Restrições do compilador atual, que não devem ser confundidas com a filosofia definitiva de Seed:

| Restrição atual | Onde está | Consequência para o código |
|---|---|---|
| Indexação de `List` não oferece `ref` de elemento, escrita direta em campo nem acesso a elementos que contêm recursos | [docs/LANGUAGE.md](docs/LANGUAGE.md) | Para alterar um campo copiável, ler a cópia, alterá-la e repô-la; recursos exigem outra representação |
| Literais de struct como argumentos estão limitados a valores copiáveis e passagem por valor | [docs/LANGUAGE.md](docs/LANGUAGE.md) | Recursos e empréstimos continuam sujeitos às regras de ownership e `ref` |
| `for-in` sobre `List` de elementos multi-palavra recusado | [checker.sd:2978](compiler/checker.sd#L2978) | Laço por índice |
| Empréstimo de campo só vale para operações `List` | [checker.sd:1373](compiler/checker.sd#L1373) | Helpers específicos ou passagem do objeto inteiro |
| `Map` de parâmetro limitado a `Map[string,int]` | [parser.sd:1042](compiler/parser.sd#L1042) | Estruturas especializadas |
| Campo `Buf`/`Map` em struct fora do subset | [parser.sd:1108](compiler/parser.sd#L1108) | Estado separado ou representação alternativa |
| Campo `f64` em struct é fail-closed | [parser.sd:1130](compiler/parser.sd#L1130) | Float guardado como texto (motiva o `db`) |
| Payload `void` em enum fora do subset | [types.sd:45](compiler/types.sd#L45) | `Result[void, E]` indisponível |
| Atribuição de campo de tipo struct/enum recusada | [checker.sd:2547](compiler/checker.sd#L2547) | Reconstrução do agregado |

Há uma exceção documentada: operações intrínsecas de `List` aceitam empréstimo de campo, como mostra [examples/67_ref_field_borrow.sd:6](examples/67_ref_field_borrow.sd#L6). Não seria correto afirmar que "Seed não aceita empréstimo de campo".

Leitura e substituição de elementos copiáveis de `List` e literais de struct copiável por valor foram implementados. Indexação de `Map`, empréstimo de elemento e atribuição direta a campo continuam fora desse incremento.

### D. Referências e composição de tarefas

O empréstimo limitado à chamada simplifica o modelo mental, mas impede representar livremente estruturas com referências emprestadas armazenadas. Bibliotecas podem substituir referências por índices, identificadores ou cópias, mas isso muda a representação e pode acrescentar código ou custo.

O handle de tarefa **não é nomeável** ([docs/LANGUAGE.md:479](docs/LANGUAGE.md#L479), [checker.sd:1116](compiler/checker.sd#L1116), [checker.sd:2417](compiler/checker.sd#L2417)): não pode ser armazenado, retornado, reatribuído nem anotado. Isso limita abstrações de concorrência escritas pelo usuário — o pool de `task` continua sendo trabalho do consumidor.

## 4. Comparação por tarefa

As formas abaixo são comparações qualitativas, não uma medição de LOC entre compiladores. Pressupõem tipos, funções auxiliares e políticas de erro equivalentes. A expressão Seed do §3.B foi verificada com `seedc --check`; não se compilou uma suíte equivalente completa nas cinco linguagens.

| Tarefa | Seed atual | Comparação |
|---|---|---|
| Propagar erro e transformar sucesso | `return Result.Ok(lookup()? > 0);` | Próxima de Rust com `Ok(lookup()? > 0)` e Zig com `return (try lookup()) > 0;`; Go exige teste explícito de `err`, e C depende do protocolo da API. Seed exige erro idêntico; Rust e Zig têm regras adicionais de conversão ou coerção. |
| Ler ou substituir elemento copiável | `let x = xs[i];` e `xs[i] = x;` | A forma se aproxima da indexação comum nas quatro linguagens. Em Seed, a leitura é cópia, a atribuição avalia primeiro o valor e depois o índice, e `ref xs[i]` continua recusado. |
| Passar struct copiável | `consume(Point { x: 1, y: 2 });` | As cinco permitem uma forma direta, mas a semântica de cópia e de recursos difere. Seed mantém restrições para recursos e empréstimos. |
| Escolher um valor por condição | `if` com atribuição ou retornos em braços | Rust e Zig também têm `if` como expressão; C tem `?:`. Go, como Seed, usa `if` como comando. |
| Criar `filter` ou `sort_by` reutilizável | Especializar a função para tipos e comportamento concretos | C oferece ponteiros de função; Go, funções, closures e generics; Rust, traits/generics/closures; Zig, funções e parametrização em tempo de compilação. |

As três primeiras linhas mostram ganho de concisão concreto; não implicam equivalência de segurança, desempenho ou capacidade de abstração.

Contagem de fontes existentes:

| Teste diferencial criptográfico | Linhas não vazias e sem comentários |
|---|---:|
| [Versão Seed](../seed-libs/crypto/tests/differential.sd#L8) | 80 |
| [Versão C](../seed-libs/crypto/tests/differential.c#L4) | 165 |

A contagem preserva a formatação dos arquivos, inclui diretivas de importação/inclusão e linhas de chaves, e exclui linhas vazias e comentários integrais. **Isso não prova que Seed seja duas vezes mais expressiva**: o corpus mistura APIs diferentes, buffers, gerenciamento de recursos e formatação. São testes consumidores, não duas implementações completas dos algoritmos.

## 5. Balanço frente às quatro referências

| Referência | Onde Seed favorece código curto | Onde Seed perde capacidade de reduzir repetição |
|---|---|---|
| **C** | Strings e listas prontas, inferência local, recursos modelados com cleanup, `?` e tarefas podem reduzir código de aplicação. | C permite callbacks e ponteiros com muito mais liberdade, além de `?:`; essa liberdade também transfere responsabilidades ao programador. |
| **Go** | `?` para `Result` com erro idêntico e o modelo de recursos/tarefas podem encurtar fluxos específicos. | Go oferece generics, closures, interfaces, múltiplos retornos e ecossistema muito mais amplo; usa GC e exige verificações explícitas de erro. |
| **Rust** | Em casos pequenos, a disciplina de `ref` restrita à chamada e tipos gerenciados podem exigir menos explicação e anotações. | Rust oferece generics, traits, iteradores, closures, controle como expressão e conversões de erros; seu modelo de ownership e borrowing é mais geral e também mais exigente. |
| **Zig** | Tipos gerenciados e cleanup de recursos modelados podem reduzir código explícito de alocação e liberação. | Zig oferece `comptime`, composição de tipos, `try`, coerções de conjuntos de erro e controle como expressão; normalmente exige estratégia explícita de alocação. |

Seed não é sempre menor que C nem sempre maior que Rust. **O resultado depende de quanto o programa consome APIs prontas e de quanto precisa criar abstrações novas.**

Fontes de referência para as capacidades de comparação: [especificação de Go](https://go.dev/ref/spec), [Rust: iteradores](https://doc.rust-lang.org/stable/core/iter/traits/iterator/trait.Iterator.html) e [closures](https://doc.rust-lang.org/book/ch13-01-closures.html), [referência de Zig](https://ziglang.org/documentation/0.15.2/) e [rascunho do comitê C sobre ponteiros de função e literais compostos](https://open-std.org/jtc1/sc22/wg14/www/docs/n822.htm). O resultado para Seed é uma leitura da worktree local e de seus testes, não uma comparação quantitativa entre ecossistemas.

## 6. Prioridades da revisão

1. **Implementado:** `?` entre resultados com o mesmo erro; piloto `fs_try_read_lines`.
2. **Implementado:** leitura e substituição por índice em listas de elementos copiáveis; piloto no parser.
3. **Implementado:** literal de struct copiável como argumento por valor; piloto no parser.
4. **Próximos estudos, não compromissos:** iteração por cópia em `List[struct]`, campos `bytes` e atualização de um campo de elemento, cada um condicionado a um consumidor e medição.

A Parte II conserva o catálogo recuperado. O §12 define o escopo de execução vigente.

---

# Parte II — Propostas de composição (C1–C11)

Estas propostas eram o conteúdo de `COMPOSITION_SPEC.md`. A sessão recuperada produziu apenas documentação; sua conclusão não comprovava implementação nem testes. A tabela do §8 registra a sondagem anterior à implementação e permanece histórica: em particular, partes de C3 e a composição de `?` foram implementadas depois, como descrito nos §§3–6 e 12. Os trechos exemplificativos das propostas incluem capacidades ainda não implementadas.

## 7. Invariantes que toda proposta deve respeitar

- sem GC e sem `free` manual em código seguro;
- recursos movem, o escopo destrói, valores copiam;
- `ref` continua sendo empréstimo que não escapa — a única extensão é o empréstimo de elemento de contêiner durante a chamada (C3);
- sem exceções, sem unwinding, sem runtime async;
- sem closures capturantes, sem traits/interfaces, sem herança;
- sem sobrecarga de operadores;
- dentro do orçamento de conceitos de `spec/budget.json` e [docs/LANGUAGE.md §10](docs/LANGUAGE.md#L1093).

Se uma proposta não couber nessas regras, está fora de escopo mesmo que encurtaria uma biblioteca.

## 8. Tabela-resumo histórica: antes da implementação

| ID | Proposta | Superfície prometida | Estado verificado em 2026-12-03 |
|---|---|---|---|
| C1 | `bytes` em campos de struct/resource | 0 nomes | **Recusado**: `seedc: unknown struct 'bytes'` |
| C2 | Contêineres aninhados `List[List[T]]`, `Map[K,List[T]]` | 0 nomes | **Recusado**: parser `expected ']'` |
| C3 | Indexação e lvalues `l[i]`, `l[i]=x`, `f(ref l[i])`, `m[k]` | 0 nomes | **Recusado**: [checker.sd:1092](compiler/checker.sd#L1092) |
| C4 | `for x in List[struct]` e `for k, v in map` | 0 nomes | **Recusado**: [checker.sd:2978](compiler/checker.sd#L2978) |
| C5 | `main` com `int`/`Result` | 0 nomes | **Parcialmente implementado**: `fn main() -> int` é aceito e o valor devolvido chega ao processo (`return 7` → saída 7); `Result[void, string]` recusado por [types.sd:45](compiler/types.sd#L45). [docs/LANGUAGE.md:196](docs/LANGUAGE.md#L196) ainda documenta `main` como `void` — **doc desatualizada** |
| C6 | `str(f64)`, `read`/`try_read`, `assert`, `const` strings/tamanhos | 0 ou +1 builtin | **Recusado**: `str(f64)` em [checker.sd:1611](compiler/checker.sd#L1611); `read` inexistente; `assert` só via lib |
| C7 | Imports por alvo + namespaces qualificados + `pub` aplicado | `as` contextual | **Recusado**: parser `expected ';'` em `import "…" as x;` |
| C8 | Referências de função sem captura `fn(T)->R` | +1 type form | **Recusado**: nome de função como valor não resolve (`undefined variable 'less' in 'main'`) |
| C9 | `sort_by` como intrinsic de std | 0 nomes | **Bloqueado** por C8 + C3 |
| C10 | `+= -= *= /= %=` (e `++/--`) | 0 nomes | **Recusado**: parser `expected expression` |
| C11 | Adiado / rejeitado | — | — |

Custo total declarado por C1–C10: **+0 palavras-chave reservadas, +1 type form, +0 ou +1 builtin**. O §11 mostra que essa conta **não bate** com o orçamento atual da árvore.

## 9. Detalhe por proposta

### C1 — `bytes` em campos de struct

Sem sintaxe nova: um campo `data: bytes;` passa a ser aceito em `struct` e `resource`.

Semântica: `bytes` é copiável (como já é no topo); um struct é copiável se todos os campos forem; a cópia segue a regra atual de `bytes` (cópia profunda; COW é decisão separada, e a implementação **não** pode mudá-la aqui); o payload de bytes é destruído na saída de escopo, no retorno, no `break` e na saída de braço de `match`, como um `bytes` local; `bytes` dentro de `List`, `Map`, arrays e structs aninhados é aceito se o tipo contenedor for copiável; um `resource` pode conter `bytes` e continua destruindo seus campos na ordem de declaração.

Consumidor: `db` (blob deixa de ser string hex), `json`, qualquer parser com token binário.

Testes: construção, cópia, mutação de uma cópia, drop em escopo, retorno, armazenamento em `List` e como valor de `Map`; negativo: uso após movimenta de campo `resource` (erro de movimenta já existente); memória: `mem_live` volta à linha de base após um escopo com campos de bytes.

### C2 — Contêineres aninhados

`List[T]` e `Map[K,V]` continuam intrínsecos e monomorfizados; a sintaxe de tipo estende-se recursivamente (`List[List[int]]()`, `Map[string, List[string]]()`). Cópia e drop tornam-se recursivos: uma cópia de `List[List[int]]` não aliasa a lista interna; soltar a externa solta todas as internas. Chaves de `Map` continuam escalares/`string`; `bytes` não é chave. Valores de `Map` podem ser `bytes`, `List[T]` ou struct copiável.

`matrix[i][j]` é aceito como **leitura** em v1 (devolve cópia do elemento interno); `matrix[i][j] = x` é recusado com mensagem explícita ("nested container write-back is not supported; bind the row first"). Para atualizar a matriz, a proposta exige três passos: `let row = matrix[i];`, `row[j] = x;` e `matrix[i] = row;`. Como a leitura devolve uma cópia independente, o piloto deve medir o custo de copiar e repor a linha.

Consumidor: `db` (`List[List[DbValue]]` no lugar de linhas planas com aritmética de índice), `json` (arrays de arrays), código de grafo/AST que precisa de lista de listas de filhos.

### C3 — Indexação e lvalues

O primeiro incremento cobre apenas leitura e substituição em `List[T]` copiável. Empréstimos de elementos, escrita de campos e indexação de mapas são extensões posteriores do catálogo.

```sd
let x = l[i];        // leitura, cópia   == get(ref l, i)
l[i] = x;            // escrita          == set(ref l, i, x)
f(ref l[i]);         // empréstimo de um elemento durante a chamada
l[i].field = x;      // read-modify-write do elemento (mesmo multi-palavra)
let y = l[i].field;
let v = m[k];  m[k] = v;
```

Regras: `l[i]` reutiliza o sufixo de índice que já existe — nenhuma palavra nova; `List[resource]` recusa leitura e escrita por índice; o backend nativo também recusa `push` e `set` de elementos que possuem recursos; `ref m[k]` **não** entra em v1 (o valor pode se mover no rehash e o elemento não é endereçável no layout atual); a regra "dois `ref` na mesma raiz" aplica-se conservadoramente — `f(ref l[i], ref l[j])` é recusado; o `ref` de um temporário ou de algo que não é lvalue cai no diagnóstico de `ref` já existente; fora de limites é o erro de runtime já definido; chave ausente em `Map` é o erro de `get` já definido; em `l[indice()] = valor()`, avalia-se primeiro `valor()` e depois `indice()`, uma única vez, antes da escrita. Essa ordem segue a [regra de atribuição](docs/LANGUAGE.md#L377).

Por que tem a melhor relação benefício/custo: elimina o triplo `let n = get(…); n.field = …; set(…)` — hoje são **1.799** ocorrências de `get(ref` só em `compiler/*.sd` — torna `List[Node]` e os contêineres aninhados utilizáveis e dá às bibliotecas uma escrita natural `l[i]` sem adicionar métodos. É açúcar sobre intrínsecos existentes, não um novo modelo de ownership.

### C4 — Iteração multi-palavra e pares de `Map`

```sd
for node in nodes { … }        // qualquer T copiável; a vinculação é cópia
for key, value in map { … }    // ordem de inserção; cópia da chave e do valor
```

`for x in list` passa a ser aceito para qualquer elemento copiável, incluindo struct multi-palavra — a recusa atual de `List[struct]` desaparece. A vinculação é cópia: mutar `x` não muta a lista; o iterável é avaliado uma vez, como hoje; a variável de laço é somente leitura; mutar o contêiner durante o laço é recusado; lista de resource continua recusada. `for ref x in list` **não** entra em v1 (estenderia `ref` além da chamada — decisão separada). Para traversal sem cópia, usar índice + `ref l[i]` de C3. A iteração sobre `List[List[T]]` copia cada lista interna: correto, mas o custo deve estar documentado e a forma por índice recomendada para matrizes grandes.

### C5 — Formas de saída de `main`

`fn main()` continua `void` com saída 0. `fn main() -> int` usa o inteiro como código de saída do processo — **isto já funciona hoje, verificado nesta árvore** (`check` ok, emissão em modo `windows`, binário terminando com 7). Faltam as formas `Result`: `main -> Result[void, string]` (`Ok` → 0; `Err(e)` → imprime pela via fatal existente e sai 1) e `main -> Result[int, string]` (`Ok(n)` → `n`, `Err(e)` como acima). O bloqueio concreto é o payload `void` em enum ([types.sd:45](compiler/types.sd#L45)), não a validação de `main`.

Motivo: `sortfield` e outros CLIs mantêm um wrapper `run() -> int` apenas para poder usar `?` e devolver código de saída; isto remove o wrapper sem acrescentar conceito. `return;` continua permitido só na forma `void`. `?` obedece à regra de mesmo enum (§3.B) — sem conversão automática entre instanciações diferentes. Casos negativos a fixar: `main` com parâmetros, `main` duplicado, aridade errada de `Ok`/`Err`, limpeza de escopo antes da saída.

### C6 — Lacunas de runtime e de constantes

- **C6.1 `str(f64) -> string`** com decimal de ida e volta mais curto, não o formato de exibição de `print` (que mantém três casas — [LANGUAGE.md:896](docs/LANGUAGE.md#L896)); os dois têm contratos diferentes e ambos documentados. Deve tratar `nan`, `inf`, `-inf`, `-0.0` e expoentes muito grandes/pequenos; sem locale: o separador é sempre `.`. Mudança de runtime/compilador, sem nome novo.
- **C6.2 `read(f, n) -> string` / `try_read(f, n) -> Result[string,string]`**: leitura incremental limitada (`n` de 0 a 1 MiB), `""` no EOF, fatal no erro de I/O na forma simples, recuperável na forma `try_`. Bloqueia como `read_file`. Sockets ficam com `net_try_read`; isto é só para arquivo. **Decisão pendente:** se o alvo já tem equivalente, expor por `std.os` em vez de crescer o orçamento da linguagem — a escolha tem de entrar em `DECISIONS.md`.
- **C6.3 `assert(cond, msg)`**: **sem builtin** — `std/assert.sd` com `if !cond { die(msg); }`. Basta para testes e scripts e não acrescenta nome à linguagem.
- **C6.4 `const` de string e tamanho de array constante**: `const NAME = "text";` utilizável onde se espera constante (não como valor com ownership); `const N = 8; let a: [N]int;` aceito — hoje o tamanho literal-only é restrição de implementação, não decisão. Dobras de inteiros constantes continuam como estão; concatenação de strings constantes fica fora.

### C7 — Imports por alvo, namespaces qualificados e `pub` aplicado

**Resolução por alvo**, sem palavra-chave nova:

```text
import "io/src/io.sd"  →  io/src/io/<target>.sd   (linux, macos, windows, bare)
                          senão io/src/io.sd
```

O alvo vem do descritor de alvo que o compilador já tem; a biblioteca mantém uma API pública e o arquivo de alvo a implementa. O resolvedor deve recusar casamento ambíguo e reportar o alvo e os caminhos tentados. Alternativa por manifest (`[target.macos] modules = { io = "io/src/io_macos.sd" }` em `seed.toml`) existe, mas a convenção é preferível por não exigir mudança no parser de manifest. Isso elimina a cópia de `io_macos.sd` sobre `io.sd` no gate do macOS.

**Namespaces:**

```sd
import "text/src/text.sd" as text;
text.split_all(s, ",");
```

`as` é contextual a `import` e **não** entra na contagem de palavras reservadas. Sem `as`, o alias é o nome do arquivo. O acesso qualificado é `alias.nome`, resolvido pelo checker apenas no módulo importado. `pub` passa a ser aplicado: declaração não-`pub` não é visível pelo alias (sai do LANGUAGE.md o texto "aceito mas não aplicado"). Nomes achatados não qualificados continuam valendo por uma janela de compatibilidade controlada por um gate estrito, que só vira depois que as bibliotecas migrarem; com o gate ligado, nomes duplicados não qualificados são erro. Re-export (`pub import`) fora de v1.

Motivo: as libs prefixam tudo (`text_`, `json_`, `db_`) e duplicam helpers para evitar colisão. Nomes qualificados permitem expor `split_all` sem prefixo e importar dois módulos que têm um helper privado com o mesmo nome.

### C8 — Referências de função sem captura

```sd
let cmp: fn(int, int) -> bool = less_int;
sort_by(ref values, cmp);
sort_by(ref values, less_int);   // nome direto; o contexto infere o tipo
```

`fn(T1,T2) -> R` é **type form**; `fn()` não tem parâmetros; sem `->` o retorno é `void`. O valor é uma palavra (endereço de código) e copiável; pode ficar em `let`, campo de struct e contêiner de elemento copiável; não pode ser comparado, impresso nem usado como chave de `Map`. Só funções nomeadas de topo (incluindo `pub`) viram valores — não existe literal de função nem captura. Em v1, parâmetros e retornos do tipo de função restringem-se a tipos de valor copiáveis: `ref`, `file`, `resource` e `task` são recusados dentro do tipo, e `unsafe fn` não vira valor — isso mantém a ABI uma chamada simples, sem tempo de vida. A chamada pelo valor usa a mesma ABI de argumentos/retorno da chamada direta, e o checker reporta erros de aridade/tipo no local da chamada. `spawn` continua exigindo função nomeada.

**Por que não closures:** captura exige ABI de ambiente, análise de captura, ownership do capturado, interação com `ref`/tarefas e uma história de tempo de vida. Isso é outro projeto. Referências sem captura cobrem comparador, predicado e handler — os casos reais das libs.

### C9 — `sort_by` como intrinsic conhecido do compilador

`sort_by(ref l: List[T], cmp: fn(T, T) -> bool)`: `T` copiável com layout conhecido (listas de resource recusadas), comparador com ordenação fraca estrita (`true` quando o primeiro vem antes, como `std::sort`), **estável** em v1 (`sortfield` depende da estabilidade para chaves iguais), **in place**, com alocação temporária proporcional ao tamanho (visível em `mem_live` até o retorno) e **O(n log n)** para `n` grande, com insertion sort permitido como corte para `n` pequeno.

Por que intrinsic: o usuário não declara generics, mas o compilador já monomorfiza `List[T]` — ele conhece o tamanho do elemento, e instanciar o sort custa uma fração do custo de um sistema de generics. Isso dá o benefício de biblioteca (um sort) sem superfície de linguagem nova: é intrinsic conhecido, não builtin nem palavra reservada; `std/sort.sd` documenta e o compilador rebaixa ou emite chamada a um auxiliar de runtime especializado por tamanho de elemento. **Depende de C8 e C3.**

Testes: arrays aleatórios contra um sort de referência (int/string/struct), estabilidade com chaves duplicadas, vazio/um elemento/já ordenado/invertido, comparador que sempre devolve `false` (sem laço infinito), `mem_live` de volta à linha de base, gate de desempenho em 10k/100k.

### C10 — Operadores de atribuição

`+=` aritmético em `int`, concatenação em `string`, recusado em `bytes` (concatenação de bytes já é recusada); `-=`, `*=`, `/=`, `%=` somente inteiros; o lado esquerdo precisa ser atribuível (variável, campo, elemento de `List`, valor de `Map`); o lado direito é avaliado antes do alvo, igual à ordem de atribuição atual ([LANGUAGE.md:629](docs/LANGUAGE.md#L629)). `++`/`--` são opcionais e, se existirem, são comandos, não expressões.

**Prioridade baixa**: remove ruído de tokens e alinha com as referências, mas não reduz linhas. Só faz sentido depois de C1–C9.

### C10b — Propagação de erro com mudança do tipo de sucesso

Em uma função que retorna `Result[B, E]`, o operando `Result[A, E]` de `?` produz um valor de tipo `A` em caso de sucesso. Na falha, a função devolve `Err(e)` no layout de `Result[B, E]`. O tipo de erro deve coincidir exatamente. A transformação de `A` em `B` continua explícita e pode ocorrer nas instruções seguintes. A extensão a `Option` fica para decisão separada.

Forma proposta para o [piloto de leitura de linhas](../seed-libs/fs/src/fs.sd#L84):

```seed
pub fn fs_try_read_lines(path: string) -> Result[List[string], string] {
  let text = try_read_file(path)?;
  let lines = fs_split_lines(text);
  return Result.Ok(lines);
}
```

O [checker](compiler/checker.sd#L1903) e o [emissor](compiler/cg_expr.sd#L517) hoje exigem a mesma instanciação. No retorno antecipado, o emissor precisa materializar o resultado de destino, preservar o payload do erro e executar a limpeza dos escopos uma única vez.

## 10. Adiado e rejeitado (C11)

**Adiado até um consumidor provar a necessidade:**

- **generics do usuário** (`fn f[T]`, `struct S[T]`, `enum E[T]`): só depois de C1–C9 e da migração mostrarem que `sort_by` + contêineres aninhados + lvalues são insuficientes. Monomorfização apenas; sem bounds nem traits.
- **métodos** (`l.push(x)`): açúcar puro, sem redução de linhas; reabrir só se uma medição de corpus atingir o limiar de 30 % de `docs/ERGONOMICS.md`.
- **`if`/`match` como expressão, tuplas, múltiplos retornos**: úteis, mas ampliam superfície de expressão e de sistema de tipos e não são necessários para as lacunas de composição acima.
- **closures com captura**: só com ABI de ambiente e design de ownership.
- **`for ref`**: estende `ref` além da chamada; decisão separada.
- **`when target(…)` no fonte**: os imports por alvo de C7 bastam para as libs atuais.

**Rejeitados nesta trilha:** traits/interfaces, herança, despacho dinâmico; borrow checker, lifetimes, views/slices armazenáveis como valores; sobrecarga de operadores; exceções/unwinding, async/await, GC; macros/comptime; funções com captura. Justificativa: cada um contradiz o modelo de memória ou custa mais conceitos do que as linhas que removeria no corpus atual. Os workarounds de biblioteca (sorts concretos, decodificadores por tipo, scanners por cópia) continuam sendo o custo aceito.

## 11. Conflito com o orçamento de conceitos — verificado hoje

O orçamento está **exatamente no teto em todas as dimensões** ([docs/LANGUAGE.md:1093](docs/LANGUAGE.md#L1093), `spec/budget.json`; conferido por `spec/surface.txt` = 69 nomes e `spec/target-abi.txt` = 37 nomes):

| Dimensão | Teto | Atual | Proposta que estoura |
|---|---:|---:|---|
| Palavras-chave | 23 | 23 | C7 (`as`) — só passa se `as` for mesmo contextual e o gate aceitar |
| Nomes de tipos de dados | 12 | 12 | nenhuma (`bytes` já existe) |
| Builtins seguros | 25 | 25 | C6.2 (`read`, `try_read` = +2) |
| Builtins inseguros | 7 | 7 | nenhuma |
| Builtins diagnósticos | 2 | 2 | nenhuma |
| Nomes de ABI de alvo | 37 | 37 | alternativa de C6.2 via `std.os` (+1) |
| **Type forms** | **7** | **7** | **C8 (`fn(T)->R`) = 8** |

Consequência prática: a conta "+0 keywords, +1 type form, +0 ou +1 builtin" do rascunho **não é gratuita** — ela estoura dois tetos documentados e exige subida explícita de `Type forms 7 → 8` em LANGUAGE.md §10, com decisão em `DECISIONS.md` e atualização de `spec/surface.txt`, `grammar.ebnf`, `LANGUAGE.md` e `budget.json` na mesma fatia. As duas mudanças priorizadas no §6 reutilizam nomes e formas de tipo existentes. Qualquer novo builtin de C6 exige avaliação própria.

---

# Parte III — Execução e medição

## 12. Plano de execução vigente

Cada etapa começa com a versão atual do piloto e termina com uma comparação sob as mesmas entradas. Registrar código removido, comportamento observável e custos de compilação e execução. Os marcos M0–M7 pertencem ao planejamento recuperado.

**Estado da worktree `feat/expressiveness`.** As três etapas abaixo estão implementadas para revisão. A tabela do §8 conserva a verificação anterior à implementação. Os testes específicos cobrem os pilotos; a repetição final de `make gates` e `make libs` no Linux e os gates macOS passaram. As falhas Windows reproduzidas na base estão registradas abaixo. A documentação de `main -> int` foi alinhada.

| Ordem | Entrega | Evidência para aceitar |
|---|---|---|
| 1 | C10b em `fs_try_read_lines` | Mesmas linhas no sucesso e mesmo erro na falha. Cobrir tipos de sucesso com layouts distintos, rejeição de tipos de erro diferentes e liberação de recursos no retorno antecipado. Contar os braços de `match` eliminados. |
| 2 | C3 para leitura e substituição de elemento copiável de `List` | Migrar [o acesso em parse_primary](compiler/parser.sd#L105). Comparar com `get` e `set`, incluindo independência da cópia, limites, avaliação única do índice após o lado direito e rejeição de listas de recursos. Preservar a saída do parser. |
| 3, condicional | Literal de struct copiável como argumento por valor | Identificar uma variável que só materializa um argumento e comparar as duas formas, inclusive ordem de avaliação, duração do temporário e limpeza após a chamada. |

**Ajuste documental independente.** Alinhar a descrição de `main -> int` ao comportamento registrado no §8. Uma entrada `main -> Result` requer decisão própria sobre código de saída e apresentação do erro.

**Medição inicial no Windows.** Em `fs_try_read_lines`, o corpo passou de sete para três linhas e eliminou os dois braços do `match`. O teste existente de `fs` passou nos caminhos de sucesso e erro. Em três execuções locais, a compilação do teste levou 48/31/30 ms antes e 34/31/31 ms depois; sua execução levou 81/20/21 ms antes e 70/23/23 ms depois. Essas amostras curtas incluem inicialização e I/O e não estabelecem uma conclusão de desempenho. Em `parse_primary`, uma leitura `get` e uma escrita `set` foram substituídas por índices. Os resultados posteriores dos gates estão registrados abaixo.

Uma repetição com nove execuções do teste de `fs`, em diretórios separados, mediu 44/19/16/19/19/19/18/19/44 ms na base e 58/18/19/19/18/20/19/20/18 ms na versão final. A mediana foi 19 ms em ambas. A medição inclui inicialização do processo e operações de arquivo.

Os executáveis Windows do teste de `fs` mediram 232.448 bytes na base e 231.936 bytes com a alteração. Os compiladores produzidos na comparação de fontes mediram 10.282.496 e 10.340.352 bytes, respectivamente. Esses tamanhos incluem o empacotamento PE e seus alinhamentos.

**Verificação da cópia por índice.** A leitura de um elemento struct precisa produzir uma cópia antes da avaliação do argumento seguinte, pois esse argumento pode alterar a lista. O teste de regressão confirma que a chamada recebe o valor anterior à alteração. A compilação self-host de `seedc` levou 4.450/4.440/4.395 ms antes da cópia temporária e 4.348/4.433/4.413 ms depois, em três execuções locais. O teste de retorno antecipado no índice também verifica o descarte da cópia temporária com `mem_live`.

Ao comparar indexação com as operações existentes, foram corrigidas a normalização de valores de largura fixa em `set` e a passagem de `f64` entre registradores nas operações de lista. O exemplo `76_f64_abi` agora registra `4` para `1.5 + 2.5`; o resultado anterior `5` refletia valores incorretos no registrador de ponto flutuante.

Uma segunda comparação alternou compilador e fonte originais com compilador e fonte modificados, em três execuções de cada. Os tempos foram 4.244/4.225/4.312 ms para a base e 4.288/4.357/4.324 ms para a versão modificada, com medianas de 4.244 e 4.324 ms. O aumento observado foi de aproximadamente 1,9%, sujeito à carga da máquina durante o fuzz.

Após os ajustes de tipos e de temporários, outra comparação alternada registrou 4.916/4.700/4.555 ms para a base e 4.778/4.627/4.776 ms para a versão modificada. As medianas de 4.700 e 4.776 ms diferem em aproximadamente 1,6%, com as suítes de teste em execução na mesma máquina.

**Piloto de literal como argumento.** Na construção de `N_INDEXSET` no parser, o literal de `Node` passou diretamente a `add_node`, eliminando a variável intermediária. O teste de chamada cobre argumentos avaliados em ordem, uma struct com lista e limpeza em retorno antecipado durante o argumento seguinte. A validação completa nas plataformas permanece pendente.

Nos dois trechos do parser, a quantidade de linhas físicas permaneceu igual. Sem contar indentação ou quebras de linha, as duas operações de acesso passaram de 49 para 32 caracteres, e a construção do argumento passou de 154 para 143 caracteres, além de eliminar a variável intermediária. Essas medidas são locais e não representam uma redução de LOC do compilador.

**Resultados de verificação no Windows.** O diferencial do `seed0`, os controles negativos, o orçamento e a auditoria de superfície passaram. O ponto fixo self-host Windows produziu binários idênticos com o mesmo nome. A matriz portátil de `seed-libs` passou em 33 casos e registrou 21 integrações exclusivas de Linux como ignoradas. O corpus Windows passou em 122 casos, recusou um exemplo previsto e falhou nos dois casos `beneath` e `task_directory_services`; ambos reproduzem a falha com o compilador da base. O runner nativo adaptado para emitir PE passou em 309 casos e falhou em `stack_overflow`, que também apresenta a mesma falha com o compilador da base. Os três pilotos foram emitidos para os dois alvos macOS; a execução em arm64 está registrada abaixo.

Uma construção fria pelo `seed0` produziu o compilador Windows a partir da fonte atual. Esse compilador gerou os três pilotos com saídas iguais às esperadas e compilou duas gerações de `seedc` byte a byte idênticas, usando o mesmo nome para ambos os executáveis.

O `fuzz-native` passou com o compilador Windows pré-compilado e o `seed0`: cada um recusou sem travar as 4.000 entradas aleatórias do corpus. Uma comparação adicional executou 60 listas de inteiros e verificou que a leitura e a escrita por índice concordavam com `get` e `set`.

**Verificação em Linux x86-64.** Em uma cópia isolada das duas worktrees, `docs`, `budget`, `surface-audit`, `test-native` (310 casos, nenhuma falha ou exclusão), `control-native`, `fuzz-native` (4.000 entradas para cada compilador, sem travamentos), `compiler`, `gates-fast` e `libs` (68 casos) passaram. O caso `map_over` do `compiler` foi atualizado: a base já definia capacidade de 8.192 entradas, mas o teste ainda esperava falha após 2.048. A primeira execução de `make gates` parou em `limits`: o caso de 1.000 parênteses aninhados falhou também com o compilador da base no mesmo host, com `seedc: stack overflow`. Na comparação de profundidades de 800 a 1.000 em passos de 20, ambos aceitaram até 860 e recusaram a partir de 880; essa amostra não determina o limite exato. Uma tentativa isolada de reduzir os frames das funções que registram localização não foi suficiente. A alteração de frames descrita a seguir foi incorporada; `limits`, a repetição de `make gates` e `make libs` passaram.

O compilador experimental com essa margem menor também passou os 310 testes nativos, `runtime-limits`, 35 casos de `intersections`, `task-allocator`, `tasks-threads` e `parallel-for`. Uma variante que mantém exatamente o valor anterior da verificação de estouro, reservando fisicamente 128 bytes a menos por frame, passou os mesmos testes, `limits`, controles negativos, fuzzing e testes de geração de código no Linux; ela também passou `macos-x86-64-gates` sob Rosetta, com self-host em ponto fixo. No corpus adaptado para Windows, ela passou 309 casos e falhou no mesmo `stack_overflow` que falha com a base. A inspeção das instruções de 951 funções do próprio compilador encontrou pelo menos 368 bytes entre o limite físico do frame e o acesso direto mais profundo relativo a `rbp`; ela não verifica endereços calculados dinamicamente. A variante foi incorporada. Na comparação dos 91 executáveis do corpus com o emissor anterior, todas as diferenças de bytes estavam nos imediatos de alocação de frame de 203 prólogos; os hashes foram atualizados e o diferencial do bootstrap passou.

Uma comparação alternada no Windows mediu a compilação de `seedc` em 4.391/4.272/4.302 ms na base e 4.800/4.659/5.012 ms no compilador experimental, medianas de 4.302 e 4.800 ms (+11,6%). Para isolar a alteração de frame, duas gerações foram compiladas da mesma fonte atual com os emissores anterior e novo: os tempos foram 4.827/4.536/4.459 ms e 4.710/4.540/4.524 ms, medianas de 4.536 e 4.540 ms (+0,1%). Em outra amostra, os binários usados como emissores dessas gerações mediram medianas de 4.139 e 4.542 ms (+9,7%). São amostras curtas de binários e etapas de bootstrap diferentes; não demonstram que a diferença em relação à base tenha sido resolvida nem identificam sua causa.

Outra comparação, em ordem invertida, mediu a base em 4.131/4.094/4.011/4.099/4.008 ms e a versão atual em 4.649/4.449/4.516/4.454/4.454 ms: medianas de 4.094 e 4.454 ms (+8,8%). Para testar especificamente o piloto de indexação do parser, dois compiladores gerados da mesma árvore diferiram apenas pelo uso de `get`/`set` ou índices em `parse_primary`: 4.907/4.465/4.517/4.498/4.478 ms versus 4.519/4.487/4.419/4.491/4.436 ms, com medianas de 4.498 e 4.487 ms. Essa amostra não atribui a diferença de desempenho em relação à base ao piloto de indexação; sua causa permanece em investigação.

No Linux x86-64, sete compilações alternadas do mesmo caso registraram 3.820/3.820/3.854/3.858/3.813/3.838/3.826 ms na base e 3.915/3.901/3.905/3.884/3.909/3.911/3.917 ms na versão atual, medianas de 3.826 e 3.909 ms (+2,2%). A comparação Linux usa as fontes correspondentes a cada versão e inclui a emissão do executável.

No Windows, cinco execuções alternadas de `--check` sobre as fontes correspondentes levaram 2.421/2.349/2.337/2.328/2.347 ms na base e 2.562/2.564/2.591/2.596/2.554 ms na versão atual, medianas de 2.347 e 2.564 ms (+9,2%); a diferença também aparece sem gravar um executável. Uma tentativa exploratória de instrumentar as fases alterou o comportamento medido: nela, as medianas da etapa `check_all` foram 2.016 ms na base e 1.844 ms na versão atual. Como a instrumentação altera os binários e inverte a comparação, não serve para localizar a causa da diferença dos binários originais.

Na mesma entrada, seis verificações alternadas tiveram medianas de 2.343 ms na base e 2.516 ms na versão atual (+7,4%). Inserir quatro funções não chamadas em uma cópia experimental alterou a mediana da versão atual de 2.531 para 2.316 ms, indicando sensibilidade ao layout da imagem. Na compilação completa, as medianas foram 3.915 ms na base, 4.356 ms na versão atual e 4.031 ms com essas funções experimentais. Sem inserir funções artificiais, uma variante que alinha as entradas de funções PE em 16 bytes mediu 4.024 ms contra 3.936 ms da base (+2,2%), em quatro execuções alternadas; o alinhamento de 32 bytes piorou a medição de `--check`. O alinhamento de 16 bytes foi incorporado ao emissor Windows. As funções usadas para alterar o layout não fazem parte da implementação.

Uma nova cadeia fria Windows gerou duas gerações de self-host byte a byte idênticas com o alinhamento aplicado. Na comparação alternada dessa geração final, a base levou 3.938/3.941/3.923/3.889/3.939 ms e a versão atual 3.971/3.983/3.959/3.971/4.099 ms: medianas de 3.938 e 3.971 ms (+0,8%).

No `--check` da mesma fonte da base, cinco execuções alternadas da geração final mediram 2.479/2.369/2.414/2.413/2.395 ms na base e 2.404/2.386/2.401/2.402/2.398 ms na versão alinhada: medianas de 2.413 e 2.401 ms (-0,5%).

Após o alinhamento, o corpus Windows manteve 122 casos aprovados, uma recusa esperada e as duas falhas de diretório reproduzidas na base; o runner nativo adaptado manteve 309 aprovações e a falha de `stack_overflow` também reproduzida na base. Os gates macOS arm64 e x86-64 passaram novamente; no Linux, `make gates` e `make libs` passaram na repetição final.

O teste de biblioteca compartilhada Windows passou com a geração final; a inspeção da tabela de exportações confirmou `seed_add` e `seed_mul` em RVAs alinhados a 16 bytes.

O teste de `fs` foi compilado com e sem alinhamento PE a partir da mesma fonte e executado em diretórios separados. Em nove execuções alternadas, os tempos foram 121/25/26/27/26/25/26/24/25 ms sem alinhamento e 100/25/24/25/24/25/26/26/27 ms com alinhamento, medianas de 26 e 25 ms. As medições incluem criação do processo e I/O.

Na comparação alternada do executável de `fs` da base com o executável alinhado do piloto, em diretórios separados, os tempos foram 64/54/21/21/22/23/22/22/29 ms e 29/22/23/23/23/22/23/22/23 ms, medianas de 22 e 23 ms (+4,5%). A duração curta e a resolução de milissegundos limitam a precisão dessa estimativa.

Os testes restantes foram iniciados separadamente: passaram, entre outros, recuperação de memória, concorrência, cobertura da superfície, diagnósticos, geração de código, I/O, rede, FFI e `seed-deps`. A cadeia fria `cc → seed0 → S1 → S2 → S3` produziu três executáveis com SHA-256 idêntico e verificou 75 programas positivos e 95 negativos. Os controles de mutação de `task-arena` foram atualizados para o helper de emissão presente na base; ambos passaram na repetição.

**Verificação em macOS.** Os testes específicos dos três recursos produziram as saídas esperadas em arm64 e em x86-64 sob Rosetta. Em arm64, o runner nativo passou com 310 casos. A primeira execução de `macos-arm64-gates` encontrou um desalinhamento do bloco de exportações em bibliotecas compartilhadas, reproduzido com as fontes da base. O emissor foi corrigido para alinhar esse bloco; a repetição de `macos-arm64-gates` passou, incluindo 40 bibliotecas e o teste de biblioteca compartilhada, assim como o self-host arm64 com ponto fixo. As primeiras execuções de `gates-fast-macos` reportaram sucesso indevidamente: o verificador de documentação interrompeu no Bash 3 do sistema sem sinalizar falha ao `make`. O script foi adaptado para Bash 3 e para a saída de `wc` no macOS; seus controles e a repetição de `gates-fast-macos` passaram. No x86-64, `macos-x86-64-gates` passou, incluindo 310 casos, rede e self-host com ponto fixo. Duas execuções anteriores falharam intermitentemente no cliente `accept_wait`.

**Próximos candidatos.** Separar iteração por cópia sobre `List[struct]` de iteração por pares em mapas. Medir a primeira num laço real. Avaliar campos `bytes` com o blob de `db` antes de considerar contêineres aninhados. Dentro de C3, medir atualizações de um único campo antes de propor empréstimos de elementos. Manter formatação e asserções em bibliotecas. Tratar módulos como projeto próprio. Callbacks, ordenação intrínseca e operadores compostos ficam adiados.

## 13. Verificação de cada mudança implementada

Um recurso só está pronto quando tudo passa:

1. `make docs budget surface-audit` — superfície, orçamento e gramática concordando;
2. `make test-native` e `make control-native`;
3. `make fuzz-native` para mudanças de parser/checker;
4. `make compiler` / self-host: `seedc` continua compilando a si mesmo e o ponto fixo é byte-idêntico onde o gate exige;
5. `make gates-fast` durante o desenvolvimento, `make gates` antes do merge;
6. `make libs` com a worktree irmã de `seed-libs`;
7. goldens positivos **e negativos** para cada recurso;
8. nota de métrica: LOC antes/depois no piloto e deltas de compilação/runtime. **Recurso que adiciona superfície de compilador sem ganho medido em consumidor real é revertido.**

Compatibilidade: C1–C6 são aditivos (a recusa de `for List[struct]` vira aceitação — mudança de recusa, não de significado); C3 não altera nenhuma expressão existente (`l[i]` não era válido); C5 acrescenta formas, `fn main()` continua válido; **C7 é a única ruptura de superfície** e corre atrás da janela de compatibilidade do §9; C8 acrescenta um type form; C9 um intrinsic; C10 operadores. Toda mudança semântica pede registro em `docs/DECISIONS.md` com consumidor e gate; toda mudança de sintaxe pede `grammar.ebnf`, `LANGUAGE.md`, `surface.txt` e `budget.json` atualizados na mesma fatia.

## 14. Linha de base da árvore

Medido hoje nesta árvore (`compiler/*.sd`; código = linhas não vazias e não integralmente comentadas):

| Área | Arquivos | Linhas | Código |
|---|---:|---:|---:|
| `compiler` | 24 | 39.277 | 35.226 |
| `seed-libs` (todos os `.sd`) | 144 | — | 30.454 |
| `seed-libs` (só `tests/`) | 97 | — | 9.758 |
| `.sd` dos dois repositórios | 844 | — | — |

Forma do compilador: **650** laços `while`, **10** laços `for … in`, **1.799** ocorrências de `get(ref`. O rascunho recuperado media 39.102 / 35.105 linhas, 593 `while`, 0 `for … in` e 1.603 `get(ref` — a árvore avançou; a coluna "depois" de cada fatia deve ser recontada aqui, não lá.

### 14.1 Corpus de referência (15 programas)

Mesma entrada/saída em Seed e nas referências C, Go, Rust, Zig, contadas como linhas não vazias/sem comentário, com tratamento de erros e liberação de recursos equivalentes. Duas contagens por linha: **app-only** e **entregue**.

| # | Tarefa | Semente de medição nesta árvore |
|---:|---|---|
| 1 | hello | `examples/01_hello.sd` (3 linhas) |
| 2 | fizzbuzz | exemplo fizzbuzz (13) |
| 3 | média de um array fixo | exemplo (9) |
| 4 | contagem de vogais UTF-8 | exemplo (14) |
| 5 | contagem de palavras de um arquivo | a definir |
| 6 | ordenar linhas por campo | `libs/sortfield.sd` (114, CLI completo) |
| 7 | extração de campo JSON | `libs/json` (a definir) |
| 8 | rota HTTP estática | `libs/http` (a definir) |
| 9 | ler/contar/escrever com erros recuperáveis | `examples/53_count_lines.sd` (41) |
| 10 | construir/imprimir `List[Struct]` | a definir |
| 11 | uso de pilha/mapa genéricos | a definir |
| 12 | módulo específico de alvo | `libs/io` (a definir) |
| 13 | CLI com 5 comandos | `libs/cli` (a definir) |
| 14 | parser/varredura sobre bytes | `libs/scan` (a definir) |
| 15 | wrapper de recurso com limpeza | a definir |

As linhas "a definir" eram justamente o trabalho de M0 que nunca foi concluído: no baseline recuperado, todas as colunas de C/Go/Rust/Zig estavam vazias. O plano recuperado usava o corpus completo para todos os marcos. Na revisão, cada etapa começa pelo seu piloto (§12). Para ampliar o plano, vale o critério — **recurso que não mover ao menos um programa nem remover um workaround listado não entra**.

### 14.2 Inventário de workarounds

Cada entrada nomeia arquivo/linha, o workaround atual e a proposta que o removeria.

| Arquivo | Workaround | Proposta |
|---|---|---|
| `libs/db/src/db.sd:10` | blob guardado como string hex | C1 |
| `libs/db/src/db.sd:20` | linhas planas em vez de `List[List[DbValue]]` | C2 |
| `libs/db` (float) | float convertido em texto porque campo `f64` é fail-closed | C6 + [parser.sd:1130](compiler/parser.sd#L1130) |
| `libs/template/src/template.sd:5` | sem laços/parciais; comportamento preso ao app | C8 |
| `libs/task/src/task.sd:8` | chamador é dono do laço de `spawn` | C8 |
| `libs/http/src/framework.sd:9` | app é dono do roteamento | C8 |
| `libs/i18n/src/i18n.sd:3` | sem gancho de middleware | C8 |
| `libs/io/src/io_macos.sd:21` | cópia de `io_macos.sd` sobre `io.sd` | C7 |
| `libs/scan/src/scan.sd:1` | scanner manual porque view não é armazenável | C3/C4 (parcial) |
| `libs/sortfield.sd:22` | insertion sort de 40 linhas | C9 |
| `libs/sortfield.sd:70` | contador com `has` + `get` + `set` | C3/C10 |
| `compiler/*.sd` (1.799 `get(ref`) | laços por índice com `get(ref nodes, i)` | C3/C4 |
| `compiler/cg_aggregates.sd` | out-params repetidos (`em`, `nodes`, `slots`, …) | refatoração, **não** é feature de linguagem |
| qualquer lib que muda o tipo de sucesso | braços de `match` para converter payload | §3.B / C10b — **nenhuma proposta cobre** |

Tamanho por pacote, do baseline recuperado (confirmar contra a árvore antes de usar como número "antes"): `text` 352, `json` 710, `template` 60, `scan` 77, `db` 148, `sortfield` 114, `http` 4.810, `task` 152, `io` 1.303.

Regra de manutenção: acrescentar cada workaround novo encontrado; apagar uma entrada **somente** quando o consumidor deixar de contê-lo.

### 14.3 Medidas de desempenho a não regredir

Registradas na mesma máquina, mediana de ≥3 execuções: `hello`, `fizzbuzz`, `sortfield` 1k linhas, `count_lines` 1 MiB, `json` 1 MiB — colunas: ms de compilação, ms de execução, pico de `mem_live`, bytes do binário. **Regressão >5 % exige justificativa registrada.**

## 15. Migração de `seed-libs` no plano recuperado

As classificações, metas e sequências abaixo preservam o estudo original para consulta futura. Os pilotos da revisão são os do §12.

### 15.1 Classificação

**Migrar (sensível a composição):** `db` (C1,C2,C3,C6), `json` (C1,C2,C3), `template` (C8), `http` (C8,C3), `i18n` (C8), `task` (C8), `scan` (C3,C4 parcial), `text` (C7,C10), `cli` (C7,C10), `fs` (C7), `log` (C6/std fmt), `sortfield` (C9,C10), `dbmesh` (C8,C2,C3).

**Congelar em M1–M3** (no máximo importar por alvo ou renomear mecanicamente): `net`, `io`, `web`, `channel`, `sync`, `mem`, `time`, `jwt`, `guard`. Motivo: código de fio/protocolo com API estável, dependência das APIs alheias, primitivas de concorrência/arena, wrappers finos de alvo, adaptador de FFI.

**Não reescrever nesta trilha:** `crypto`, `asn1`, `bignum`, `rsa`, `ecdsa`, `ed25519`, `x509`, `tls`, `sqlite`, `postgres`, `postgres_ffi`, `mysql`. Motivos: o LOC é dominado por algoritmos, máquinas de estado de protocolo e FFI, não por composição ausente; reescrever arrisca correção e segurança por <5 % de LOC; valores de função não encurtam AES, X25519, DER nem registros TLS.

### 15.2 Contratos de API alvo

- **`text`** — um módulo canônico qualificado: `contains`, `starts_with`, `ends_with`, `find`, `trim`, `lines`, `join`, `split_once`, `split_all`, `cmp`, `to_int -> Option[int]`, `b64_encode/decode`, `hex_encode/decode`. Os nomes `text_*` viram wrappers por uma janela de compatibilidade. `cli` e `fs` **devem** importar este módulo em vez de carregar cópias privadas (`cli_to_int`, `cli_find_byte`, `cli_match_at`, `fs_split_lines`, `fs_join_lines`). `template`/`framework` só mantêm scanner privado se importar `text` criar ciclo.
- **`fmt`** — sem printf e sem varargs: um construtor `Buf` (`append_str`, `append_int`, `append_float`, `append_bool`) mais `format2`/`format3`/`format4` com marcadores preenchidos por argumentos tipados, e `str(f64)` no núcleo para a conversão de valor. Uma linguagem de formato completa está fora de escopo; o objetivo é remover as cadeias repetidas `"label: " + str(x)`.
- **`bytes`** — codec para protocolos binários: `read_u16be/le`, `read_u32be/le`, `read_u64be/le`, `write_u16be/le`, `write_u32be/le`, `write_u64be/le`, `varint_*`. Tudo com verificação de limites; fora do intervalo é o erro de índice usual ou `false` na forma `try_`; stores não mutam quando os oito bytes não cabem. `io`, `http`, `db`, `net` passam a usar isto em vez de `put_u32`/`u64_at` locais.
- **`sort`** — `sort_by(ref l, cmp)` (intrinsic de C9, estável) mais `sort_ints(ref l)` e `sort_strings(ref l)`. Quem precisa de outra ordem escreve uma função comparadora; sem closures.
- **`collections`** — **não** adicionar `Set`/`Deque`/`PriorityQueue` especulativos; só o que um piloto pedir. Indexação de `List` (C3) e pares de `Map` (C4) removem a maior parte do boilerplate atual; contêiner novo exige consumidor real.
- **`assert`** — `std/assert.sd` com `assert(cond, msg)`. Nenhum builtin.

### 15.3 Ordem dos pilotos, métricas e regras

Pilotos, um por branch/commit: **A** `sortfield` (C9+C10) → **B** `db` (C1+C2+C3+C6) → **C** `template`/`http/framework` (C8) → **D** `text`/`cli`/`fs` (C7+C10) → **E** `json` (C2+C3) → restantes (`log`, `i18n`, `scan`, `task`, `dbmesh`).

Por pacote, registrar: LOC de código antes/depois, LOC de testes, workarounds removidos (contagem e arquivo/linha), tempo de compilação, tempo de execução (benchmark do pacote ou o timing do teste existente), ruptura de API (nenhuma / wrapper / ruptura com nota).

Um pacote só é migrado se **remover ao menos um workaround documentado, não regredir correção, não regredir runtime >5 % e continuar explicável na documentação existente**. Se falhar, mantém-se o código antigo e registra-se o porquê. **"Migrado" não é objetivo.**

Regras: um pacote por commit, sem refactor cruzado no mesmo commit; nomes públicos antigos como wrappers por uma janela, removidos em fatia posterior com entrada de changelog; nenhum rename de pacote ou função sem nota de migração; sem `unsafe` onde o código antigo não tinha; **nunca** mudar formato de linha, parâmetro criptográfico ou semântica de erro como parte de migração de composição; cada helper novo ganha teste e entrada no catálogo/README; `seed.toml` e `tests/units.txt` atualizados na mesma fatia.

Matriz de testes: Linux x86-64 (`./run-tests.sh`); macOS arm64 (o `io` seleciona o módulo de alvo sem a etapa de cópia); Windows (a matriz PowerShell registrada; `sortfield` e os pacotes portáveis); concordância entre `catalog.json`, `README.md` e `tests/units.txt` sobre o conjunto de pacotes; `make libs` deve usar a worktree irmã, não o checkout original.

## 16. Riscos

| Risco | Mitigação |
|---|---|
| Cópias de `bytes` com alias de dados mutáveis | manter a semântica de cópia atual; testes de independência; COW em decisão separada |
| Drop recursivo de contêineres aninhados vazar ou liberar duas vezes | drop recursivo com linha de base de `mem_live`; casos negativos |
| Lvalues e empréstimos de elemento quebrarem as regras de alias | recusa conservadora de mesma raiz; `ref` sem escape; testes diferenciais |
| Cópia multi-palavra em `for` ser cara | documentar custo; manter caminho índice + `ref`; nenhuma cópia oculta |
| Namespaces quebrarem consumidores | janela de compatibilidade; gate estrito só depois da migração |
| Valores de função quebrarem ABI/checker | só sem captura; sem `ref`/resource/task no tipo; gate de ABI |
| `sort_by` instável ou lento | algoritmo estável, diferencial aleatório, gate de benchmark 10k/100k |
| **Crescimento do compilador sem ganho de consumidor** | corpus de M0 + gate de pilotos de M4; reverter se <20 % |
| Orçamento estourado silenciosamente | `Type forms 7→8` e `read`/`try_read` exigem subida explícita de teto em `budget.json` + `DECISIONS.md` antes do código (§11) |
| Testes gerados por ferramenta passarem por acaso | controles negativos, testes de mutação, diferencial `seed0`/`seedc` |

## 17. Critério de conclusão da revisão mínima

As etapas 1 e 2 estão concluídas quando seus pilotos atendem aos critérios do §12, os testes positivos e negativos e as verificações do §13 passam, e o contrato e as medições estão registrados. A etapa 3 depende de um consumidor identificado. O corpus de 15 programas e a migração ampla de bibliotecas permanecem como material para avaliações futuras.

## 18. Decisões a registrar

Antes da implementação, registrar em `docs/DECISIONS.md` o contrato de erro de C10b e, separadamente, os tipos elegíveis, a ordem de avaliação e a semântica de cópia da indexação de listas. Ao encerrar cada piloto, registrar o resultado medido e a decisão de manter ou retirar a mudança. Para literais de struct, registrar primeiro o consumidor e o contrato de passagem por valor.

## 19. Não objetivos

Esta trilha não tenta: transformar Seed em linguagem de aplicação de propósito geral; igualar a superfície de abstração de Rust; adicionar um registro de pacotes; reescrever código de crypto/TLS/protocolos; reduzir o número de linhas do compilador às custas da clareza; prometer compatibilidade binária ou de fonte além da janela documentada.

---

## Anexo — proveniência e verificação

- **Fonte recuperada:** `concis-o-e-expressividade-de-seed.json` (1.353.329 B), export da sessão de 2026-12-03 (`02:44Z → 12:58Z`), `outcome: succeeded`, 603.514 tokens de entrada / 53.659 de saída / 81.673 de raciocínio. **O export foi removido da raiz do projeto em 2026-12-03**, depois de os quatro documentos serem verificados byte a byte (SHA-256) contra as strings embutidas nele; restam apenas as dimensões e os ids de mensagem citados aqui.
- **O que aquela sessão entregou:** apenas arquivos de documentação. Não há no export execução de `make`, build, `--check` ou testes — logo `outcome: succeeded` **não** significa que qualquer recurso foi implementado.
- **Verificação feita agora:** cada proposta foi sondada com `build/seedc.exe --check` contra um programa mínimo nesta árvore (resultados no §8); C5 foi além e foi executado — `fn main() -> int { return 7; }`, emitido em modo `windows`, terminou com código 7. As linhas citadas de `checker.sd`, `parser.sd`, `types.sd` e `LANGUAGE.md` foram relidas hoje. Os contadores de §14 foram refeitos com `grep`/`wc` na árvore atual.
- **Política de branch do rascunho:** `feat/composition-foundations` em `seed-lang` e `seed-libs`, baseada em `github/main`, com worktrees `C:\dev\seed-composition\lang` e `C:\dev\seed-composition\libs`, e os checkouts de `C:\dev\seed\lang` / `C:\dev\seed\libs` intocados. Um recurso por commit, sem "refactor + feature" juntos, sem artefatos de build no índice, merge só após o gate do marco, tag opcional por milestone (`composition-m1`, `composition-m2`, …). Esta trilha **não** faz parte do contrato de release até cada gate passar; o checkout atual é a referência enquanto isso.

# Parte IV — Contrato de implementação na worktree de composição

## 20. Ordem e linha de base

Entregar E1 → E2 → E3 → E4 → E5, em fatias compiláveis. Trabalhar em seed-lang e na irmã ../seed-libs. Antes de cada fatia, registrar os dois HEADs e as diferenças locais relevantes; preservar o trabalho em andamento. Compilar e executar o menor piloto na árvore atual. Se ele já funcionar, fixar o teste e medir a migração, sem reimplementar a feature. Exemplos desta parte são especificações de fonte alvo. O §13 rege a validação, documentação e orçamento. Registrar as novas decisões de superfície explicitamente antes de alterar os limites históricos.

## 21. E1 — Composição com saída antecipada

**Progresso parcial:** o piloto `fs_try_out_open` foi migrado. Recursos com
múltiplos campos `file` aceitam `?` durante construção, inclusive como payload
de enum ou local, e literais de recurso podem ser passados por valor. O teste
`tests/windows/try_file_resource.sd` verifica sucesso, falhas em campos e em
argumento posterior e contagem de recursos, inclusive em struct comum que
contenha recursos, em parâmetros de registrador e pilha. Locais e retornos
dessas structs usam movimento. Os literais em locais, retornos e `push` avaliam
campos na ordem escrita; `struct_field_order.sd` cobre essas três posições.
Locais e elementos preparados para `push` mantêm os campos já construídos sob
limpeza até a transferência; o corpus cobre erros antes e depois de um campo
`List`. Os campos ainda não inicializados usam um estado interno distinto de
uma lista vazia, para que a limpeza preserve `mem_live`.
O compilador Windows reproduziu o mesmo binário
em duas gerações com o mesmo nome de saída. O corpus Windows apontou falhas
nos testes de diretório; o caso `beneath` também falha com o compilador anterior
na mesma máquina. Ainda falta completar a verificação nos demais alvos e
examinar as demais formas de movimento e composição.

Aceitar como corpo de fs_try_out_open, mantendo assinatura e comportamento:

~~~seed
return Result.Ok(FsOut { f: try_open(path, "w")? });
~~~

Avaliar argumentos e inicializadores uma vez, na ordem escrita, inclusive campos fora da ordem de declaração. Até a transferência ao agregado ou callee, cada temporário inicializado tem um dono identificável. Ao sair por ?, interromper a avaliação, propagar o erro com o tipo exigido pela função e executar a limpeza normal dos valores vivos; campos ainda não inicializados nunca recebem drop. Aplicar a mesma regra a argumentos literais de recurso hoje recusados somente por exigirem um local. Continuar rejeitando uso após movimento, erro incompatível e empréstimo que escape.

Exercitar tests/windows/{try_composition,struct_literal_arg}.sd, criar equivalentes no corpus nativo compartilhado e revisar individualmente os negativos afetados. Injetar falha antes e depois de construir um recurso, verificar ordem com efeitos observáveis, erro original, fechamento único e mem_live na linha de base. Migrar fs/src/fs.sd e rodar fs/tests/fs_test.sd. Em escrita e append, preservar try_close e seu erro explícito. Medir separadamente a extração de helper.

## 22. E2 — Elemento de lista por empréstimo ou movimento

Para List[R] com elemento recurso, aceitar usar(ref xs[i]) quando o parâmetro é ref R. O empréstimo vale até o retorno da chamada. Avaliar raiz e índice uma vez e checar limites antes do acesso. Bloquear movimento do elemento via parâmetro ref e acesso conflitante à mesma raiz durante o empréstimo, inclusive em outro argumento. Rejeitar guardar ou retornar a referência. Preservar leitura por valor de elementos copiáveis e rejeitar leitura por valor de recurso por xs[i].

Para transferência, definir remove_at(ref xs, i) -> R para List[R]: retirar o elemento, compactar preservando a ordem, reduzir o comprimento e entregar a posse ao chamador. Índice inválido segue a falha de limites de indexação antes de qualquer mutação. A compactação transfere os sobreviventes sem drop nem cópia profunda; o slot fora do novo comprimento perde a posse. Verificar remoção no início, meio e fim e lista vazia. Reutilizar pop para remoção do último onde suficiente.

Piloto de integração novo em fs/tests: abrir dois FsOut, escrever em um por empréstimo, retirar outro e verificar conteúdos e fechamento único. Repetir com falha na segunda abertura. Cobrir índice com efeito colateral, conflito de empréstimos e uso após movimento. Esse piloto mede capacidade nova e não entra como linhas eliminadas de uma biblioteca existente.

## 23. E3 — Genéricos definidos pelo usuário

Aceitar parâmetros nominais de tipo em fn, struct e enum com a grafia já familiar de List[T]. Exemplos de declarações: struct Pair[T] { first: T; second: T; } e fn identity[T](x: T) -> T { return x; }. Aceitar tipos concretos aninhados e chamadas identity[int](7). Em chamadas sem argumentos de tipo explícitos, inferir por unificação estrutural dos parâmetros formais com os argumentos; exigir argumentos explícitos se faltar informação. Resolver nome de função genérica e aridade antes de interpretar os colchetes como especialização; preservar indexação de valores. Validar nomes, aridade, tipos incompatíveis e parâmetros duplicados com diagnósticos no fonte.

Especializar por declaração de origem e tupla ordenada de tipos concretos, inclusive através de imports. Registrar a instância antes de baixar seu corpo para suportar recursão na mesma instância; diagnosticar expansão recursiva ilimitada. Verificar operações do corpo para cada instância usada e mostrar função e tipos no diagnóstico. Calcular layout, passagem, cópia/movimento e drop após substituição usando as regras do tipo concreto. Agregados contendo recursos seguem as obrigações de posse de agregados equivalentes escritos à mão. Sem traits, despacho dinâmico ou mudança de ABI externa nesta etapa.

Aceite: um módulo exporta Stack[T] baseada em List[T] com push/pop; outro instancia int e FsOut. Cobrir destruição da pilha parcialmente drenada, enum genérico com payload recurso, composição aninhada, especialização reutilizada por dois módulos e recusa de dupla movimentação. Comparar resultados e drops às versões concretas. A pilha é fixture de linguagem; medir economia real no fold e na ordenação das etapas seguintes.

## 24. E4 — Funções nomeadas como valores

Tipo de callback: fn(int, int) -> int. Aceitar função nomeada como argumento com assinatura concreta idêntica, inclusive modos ref; especializar função genérica antes de obter seu valor. Invocar parâmetro pelo nome como uma chamada normal. Conferir aridade, modos, tipos e retorno antes de emitir chamada indireta. Usar a convenção interna do alvo para parâmetros e resultados multi-palavra e movimentos. Testar funções com mesmo nome em módulos diferentes, duas implementações com a mesma assinatura, parâmetro ref e resultado agregado. Rejeitar assinatura divergente. Excluir conversão para ponteiro C.

Piloto em flat_tree/src/flat_tree.sd: compartilhar o percurso de flat_tree_preorder e flat_tree_subtree_size por um fold genérico com acumulador por referência e passo nomeado. A coleta acrescenta IDs a List[int]; a contagem incrementa int. Manter APIs públicas, ordem dos irmãos e resultado vazio/zero para raiz inválida. A contagem deve deixar de criar a lista de saída; contabilizar à parte a pilha e listas de filhos. Verificar árvores vazias, ramificadas e profundas com flat_tree/tests/flat_tree_test.sd.

## 25. E5 — Closures locais e prova de reutilização

Forma proposta em posição de callback: fn(n: int) -> bool { return n == alvo; }. O tipo esperado fixa a assinatura. Permitir captura lexical de locais por empréstimo até o fim da chamada síncrona; atribuição no corpo requer empréstimo exclusivo. Aplicar as regras de alias também a outras capturas e argumentos. Proibir mover para fora da captura um recurso emprestado. No primeiro incremento, valores com captura só podem ser passados diretamente a parâmetros de callback comprovadamente sem escape. Verificar essa propriedade transitivamente no corpo do receptor: pode invocar ou encaminhar a outro receptor verificado; rejeitar retorno, armazenamento persistente, spawn e encaminhamento externo. O contexto deve continuar vivo durante todas as invocações, sem alocação obrigatória no heap. Uma representação interna possível é código + ambiente, com adaptador para função nomeada; manter essa escolha privada do backend.

Testes: captura de field por leitura, contador por escrita, chamadas repetidas, zero invocações, chamadas aninhadas com ambientes distintos; negativos para retorno, armazenamento, spawn e conflito de alias. Em flat_tree, testar contagem seletiva usando critério capturado e comparar com o filtro sobre o percurso original.

Em ../seed-libs/sortfield.sd manter sf_sort e implementar a ordenação reutilizável em Seed. A extração de chave captura field; calcular sf_key exatamente uma vez por linha, inclusive quando há empate. Preservar ordem por chave e desempate pela linha completa, fallback para campo ausente, duplicatas e entrada vazia. Testar uso do mesmo algoritmo com strings e registros, resultados diferenciais contra a versão anterior e contador de extrações. Preservar o comportamento de sf_run. Ordenação e cache são código de biblioteca; não adicionar intrinsic sort_by.

Para fechar cada piloto, registrar original / melhor fonte que já funciona / fonte com a feature. Contar linhas não vazias de produção sem comentários, incluindo helpers e chamadores, com a mesma formatação; registrar testes à parte. Informar corpos duplicados removidos, temporários obrigatórios, alocações ou cópias relevantes, comando, alvo e resultado. Comparar sortfield com os mesmos dados e medir contagem em flat_tree sem misturar outras otimizações. Conservar db e json como controles de representação; qualquer futura troca das tabelas planas exige medições próprias. Reportar gates indisponíveis por plataforma como pendentes. Uma redução aparente no chamador não encerra o piloto sem contabilizar a biblioteca e preservar o comportamento.
