# Concisão, expressividade e composição em Seed

**Data:** 2026-12-03. **Árvore:** `C:\dev\seed-lang` em `2e9992f` (com modificações locais) e `C:\dev\seed-libs` irmão. As referências de linha correspondem ao estado examinado hoje, incluindo alterações locais.

**Este documento é a única cópia viva** do conteúdo recuperado do export `concis-o-e-expressividade-de-seed.json` já removido (sessão de 2026-12-03, worktree `C:\dev\seed-composition\lang`), que descrevia `COMPOSITION_SPEC.md`, `COMPOSITION_ROADMAP.md`, `COMPOSITION_MIGRATION.md` e `COMPOSITION_BASELINE.md`. Esses arquivos **não existem** no checkout atual (`docs/` não os contém); a base declarada por eles era `seed-lang` `e2eaca9f` / `seed-libs` `c86933d`.

Três partes: **I — diagnóstico** (o que é verboso por biblioteca, o que é verboso por linguagem), **II — propostas** de composição C1–C11 com o estado real verificado hoje, **III — execução e medição**.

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

Seed já tem `?`, mas exige a **mesma instanciação completa** de `Result`/`Option`, não apenas um erro compatível. A verificação está em [compiler/checker.sd:1903](compiler/checker.sd#L1903) (`if g_current_ret_tag != tsidx + 1 { … "use match to convert the payloads" }`).

Passar de `Result[int, E]` para `Result[bool, E]` exige `match`:

```seed
fn positive() -> Result[bool, int] {
  match lookup() {
    Result.Ok(n) => {
      return Result.Ok(n > 0);
    }
    Result.Err(e) => {
      return Result.Err(e);
    }
  }
}
```

Em Rust, com a função auxiliar correspondente:

```rust
fn positive() -> Result<bool, i64> {
    Ok(lookup()? > 0)
}
```

Uma biblioteca pode esconder cada adaptação concreta, mas não elimina a necessidade de escrevê-las. Isso aparece de fato em `fs_try_read_lines`: ler texto e devolver uma lista exige reconstruir os braços do resultado.

**Alto impacto: melhorar a composição do `?` reduziria repetição sem introduzir nova sintaxe.** Nenhuma proposta C1–C10 cobre isto — é a principal lacuna fora do plano recuperado (C10b no §9 e decisão no §18).

### C. Recursos existentes que não se combinam uniformemente

Restrições do compilador atual, que não devem ser confundidas com a filosofia definitiva de Seed:

| Restrição atual | Onde está | Consequência para o código |
|---|---|---|
| Literal de struct não é aceito como argumento de função de usuário | [checker.sd:1816](compiler/checker.sd#L1816) | Variável intermediária obrigatória |
| `container index syntax is not supported` | [checker.sd:1092](compiler/checker.sd#L1092) | `get(ref …)` + `set(ref …)` em todo acesso |
| `for-in` sobre `List` de elementos multi-palavra recusado | [checker.sd:2978](compiler/checker.sd#L2978) | Laço por índice |
| Empréstimo de campo só vale para operações `List` | [checker.sd:1373](compiler/checker.sd#L1373) | Helpers específicos ou passagem do objeto inteiro |
| `Map` de parâmetro limitado a `Map[string,int]` | [parser.sd:1042](compiler/parser.sd#L1042) | Estruturas especializadas |
| Campo `Buf`/`Map` em struct fora do subset | [parser.sd:1108](compiler/parser.sd#L1108) | Estado separado ou representação alternativa |
| Campo `f64` em struct é fail-closed | [parser.sd:1130](compiler/parser.sd#L1130) | Float guardado como texto (motiva o `db`) |
| Payload `void` em enum fora do subset | [types.sd:45](compiler/types.sd#L45) | `Result[void, E]` indisponível |
| Atribuição de campo de tipo struct/enum recusada | [checker.sd:2547](compiler/checker.sd#L2547) | Reconstrução do agregado |

Há uma exceção documentada: operações intrínsecas de `List` aceitam empréstimo de campo, como mostra [examples/67_ref_field_borrow.sd:6](examples/67_ref_field_borrow.sd#L6). Não seria correto afirmar que "Seed não aceita empréstimo de campo".

**Completar essas combinações tende a produzir mais benefício que adicionar novas funcionalidades de domínio.** É exatamente o eixo C1–C4.

### D. Referências e composição de tarefas

O empréstimo limitado à chamada simplifica o modelo mental, mas impede representar livremente estruturas com referências emprestadas armazenadas. Bibliotecas podem substituir referências por índices, identificadores ou cópias, mas isso muda a representação e pode acrescentar código ou custo.

O handle de tarefa **não é nomeável** ([docs/LANGUAGE.md:479](docs/LANGUAGE.md#L479), [checker.sd:1116](compiler/checker.sd#L1116), [checker.sd:2417](compiler/checker.sd#L2417)): não pode ser armazenado, retornado, reatribuído nem anotado. Isso limita abstrações de concorrência escritas pelo usuário — o pool de `task` continua sendo trabalho do consumidor.

## 4. Contagens pequenas e comparáveis

Microexemplos **ilustrativos, não executados**. Contaram-se auxiliares e tipos previamente declarados, uma instrução por linha, blocos abertos e expressões curtas em uma linha.

| Operação | Seed | C | Go | Rust | Zig |
|---|---:|---:|---:|---:|---:|
| Escolher um valor entre `a` e `b` por condição | 6 | 1 | 6 | 1 | 1 |
| Passar um literal de struct a uma função | 2 | 1 | 1 | 1 | 1 |
| Propagar erro de `lookup` e transformar inteiro em booleano | 10 | 9 | 7 | 3 | 3 |

Na última linha, C usa status e parâmetro de saída; Go usa retorno múltiplo; Rust e Zig propagam o erro dentro da expressão.

Esses números **não estabelecem um ranking geral**:

- A primeira linha mede ausência de expressão condicional (Go compartilha essa característica).
- A segunda mede uma restrição do subset atual (§3.C), não uma decisão de linguagem.
- A terceira mede a diferença de composição de erros (§3.B).
- Compactar braços e comandos altera linhas físicas, mas não elimina as diferenças estruturais.

Contagem de fontes existentes:

| Teste diferencial criptográfico | Linhas não vazias e sem comentários |
|---|---:|
| [Versão Seed](../seed-libs/crypto/tests/differential.sd#L8) | 80 |
| [Versão C](../seed-libs/crypto/tests/differential.c#L4) | 165 |

A contagem preserva a formatação dos arquivos, inclui diretivas de importação/inclusão e linhas de chaves, e exclui linhas vazias e comentários integrais. **Isso não prova que Seed seja duas vezes mais expressiva**: o corpus mistura APIs diferentes, buffers, gerenciamento de recursos e formatação. São testes consumidores, não duas implementações completas dos algoritmos.

## 5. Balanço frente às quatro referências

| Referência | Onde Seed favorece código curto | Onde Seed perde capacidade de reduzir repetição |
|---|---|---|
| **C** | Strings, coleções prontas, inferência local, limpeza automática dos recursos modelados, tarefas | Callbacks, acesso uniforme a agregados, ponteiros, expressão condicional |
| **Go** | `?` nos casos compatíveis, `spawn` com resultado e espera por escopo | Generics, closures, interfaces, múltiplos retornos, composição uniforme das coleções |
| **Rust** | Menos anotações e conceitos de ownership em programas simples | Abstrações genéricas, iteradores, closures, expressões de controle, composição de `Result` |
| **Zig** | Menos código explícito de alocador e liberação nos tipos gerenciados | Parametrização em compilação, composição de tipos, propagação de erros, controle como expressão |

Seed não é sempre menor que C nem sempre maior que Rust. **O resultado depende de quanto o programa consome APIs prontas e de quanto precisa criar abstrações novas.**

## 6. Prioridades da revisão

1. Estender `?` entre resultados com o mesmo tipo de erro. O piloto é `fs_try_read_lines` (§9, C10b).
2. Permitir leitura e substituição por índice em listas de elementos copiáveis. O piloto é o acesso aos nós do parser (§12).
3. Avaliar literais de struct copiável como argumentos por valor quando um consumidor mostrar uma variável criada apenas para materializar o argumento.

A Parte II conserva o catálogo recuperado. O §12 define o escopo de execução vigente.

---

# Parte II — Propostas de composição (C1–C11)

Estas propostas eram o conteúdo de `COMPOSITION_SPEC.md`. Foram escritas como rascunho de implementação numa worktree separada e **nenhuma entrou no compilador**: a sessão do export só produziu documentação (`--check`, build e testes não foram executados nela; `outcome: succeeded` refere-se à escrita dos arquivos). Cada proposta traz abaixo o resultado da verificação feita **hoje, nesta árvore**, com `build/seedc.exe --check`.

## 7. Invariantes que toda proposta deve respeitar

- sem GC e sem `free` manual em código seguro;
- recursos movem, o escopo destrói, valores copiam;
- `ref` continua sendo empréstimo que não escapa — a única extensão é o empréstimo de elemento de contêiner durante a chamada (C3);
- sem exceções, sem unwinding, sem runtime async;
- sem closures capturantes, sem traits/interfaces, sem herança;
- sem sobrecarga de operadores;
- dentro do orçamento de conceitos de `spec/budget.json` e [docs/LANGUAGE.md §10](docs/LANGUAGE.md#L1093).

Se uma proposta não couber nessas regras, está fora de escopo mesmo que encurtaria uma biblioteca.

## 8. Tabela-resumo com estado verificado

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

Regras: `l[i]` reutiliza o sufixo de índice que já existe — nenhuma palavra nova; `List[resource]` recusa leitura e escrita por índice (usar `push`/`pop`), com mensagem "List[T] holds a resource; use pop/push"; `ref m[k]` **não** entra em v1 (o valor pode se mover no rehash e o elemento não é endereçável no layout atual); a regra "dois `ref` na mesma raiz" aplica-se conservadoramente — `f(ref l[i], ref l[j])` é recusado; o `ref` de um temporário ou de algo que não é lvalue cai no diagnóstico de `ref` já existente; fora de limites é o erro de runtime já definido; chave ausente em `Map` é o erro de `get` já definido; em `l[indice()] = valor()`, avalia-se primeiro `valor()` e depois `indice()`, uma única vez, antes da escrita. Essa ordem segue a [regra de atribuição](docs/LANGUAGE.md#L377).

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

### 12.1 Estado da implementação (2026-12-05)

**Worktree ativa:** `C:\dev\seed-composition\seed-lang`; biblioteca irmã: `C:\dev\seed-composition\seed-libs`. O checkout `C:\dev\seed-lang` contém este documento e não é a worktree de implementação. Há alterações locais extensas nas duas worktrees; não as descartar nem substituir por uma cópia limpa. E1/E2 foram concluídas no escopo desta revisão; os gates completos de Linux e macOS passaram. **Caminho crítico concluído (2026-12-05):** Fase 0, C3.1–C3.2, C2.1–C2.4, C1.1, C4.1–C4.3 e C7.1–C7.2 estão implementados, gated e commitados; os pilotos E3/E4/E5 foram medidos e os subconjuntos ficaram congelados (Fase 4 não iniciada). A Fase 5 (adoção) segue incremental: exemplos e diagnósticos vivem nos testes de interseção e nas seções de `docs/LANGUAGE.md` atualizadas em cada fatia.

O bloqueio original se manifestava como erro de compilação no próprio compilador: a chamada de `emit_list_store` em `emit_struct_store` passava `dest` e `ref next_slot` fora de ordem. A chamada foi corrigida em `compiler/cg_aggregates.sd`. A validação dos gates encontrou mais duas correções necessárias: a transferência de `List` retornada por chamada para campo de struct (em vez de cópia sem posse) e a supressão de zero-fill/hold em structs sem recursos, que preservou a paridade LIR.

| Fatia | Estado observado | Evidência |
|---|---|---|
| E1 — composição de `?` entre tipos de sucesso | **Concluída no escopo atual** | `try_composition`, `try_file_resource`, `fs_test`; gates Linux/macOS completos. |
| E2 — propriedade de `List[resource]` | **Concluída no escopo atual** | `resource_list`, `resource_list_oob`, `remove_at_move`, negativos e `make libs` nos dois alvos. |
| E2 — campos de struct inicializados com `List` e limpeza em falha | **Concluída no escopo atual** | Regressão de capacidade/`List[int](1)` e falha com `?`; gate de arena e R8. |
| Piloto `List`/índice (C3) | **Concluída no escopo atual** | `list_index` e OOB; corpus Linux/macOS. |
| C3.1 — `m[k]` e `ref l[i]` escalar | **Implementada no escopo atual** | `map_index`, `list_ref_index` e negativos; `m[k]` canonicaliza para `get`/`set`; empréstimo de elemento só na chamada. |
| C3.2 — escrita em campo de elemento de List | **Implementada no escopo atual** | `index_field` e negativos; `l[i].field = x` para `int`/`bool`, RHS antes do índice; arrays aninhados cobertos. |
| C4.1 — `for` sobre `List[struct]` não-owning | **Implementada no escopo atual** | `for_list_struct` e negativo; variável é cópia, mutação não afeta a lista; structs com drop/recurso seguem recusados. |
| C4.2 — `for k, v in Map` | **Implementada no escopo atual** | `for_map_pair` e negativo; chave/valor copiados na ordem de inserção a partir do layout de 16 bytes; valores List em Map ficam para C2.4. |
| C4.3 - mutação do contêiner durante `for` | **Implementada no escopo atual** | `for_mutate_*`; push/pop/remove_at/set, `l[i]=x`/`m[k]=v` e atribuição ao contêiner são recusados; leitura via `get`/`m[k]` continua válida. |
| C2.1 - `List[List[T]]` move-only | **Implementada no escopo atual** | `nested_list_move` e negativos; linhas movidas com `push`, drop recursivo, `mem_live` volta à base; leitura por valor e `Map[K,List[T]]` recusados. |
| C2.2 - leitura/cópia profunda e retorno de `List[List[T]]` | **Implementada no escopo atual** | `nested_list_get`/`nested_list_return`; leitura copia, retorno por valor transfere o descriptor; `mem_live` na base. |
| C2.3 — escrita aninhada em `List[List[int/bool]]` | **Implementada no escopo atual** | `nested_list_set` e negativo de tipo; valor antes dos índices, bounds uma vez, escrita direta; `Map[K,List[T]]` e escrita string/f64 recusados. |
| C2.4 - `Map[string,List[T]]` | **Implementada no escopo atual** | `map_list_value`/`map_list_value_at`; value store lateral, `set` move, `get`/`m[k]`/`value_at` copiam, drop recursivo; cópia do Map/`for k,v`/retorno por valor recusados. |
| C7.1 - imports por alvo | **Implementada no escopo atual** | `targ_import` e negativo; `<base>/<target>.sd` com fallback, diagnóstico de alvo/caminhos e ambiguidade; namespaces/`pub` aplicado ficam para C7.2. |
| C7.2 - namespaces `as` e chamada qualificada | **Implementada no escopo atual** | `ns_qualified` e negativos; `alias.fn(...)` só para `pub`, alias duplicado recusado; nomes achatados seguem como janela de compatibilidade. |
| C1.1 — `bytes` em campo de struct/resource | **Implementada no escopo atual** | `bytes_field` e negativos; 2 palavras, cópia profunda na construção/`let`, drop e `mem_live`; atribuição/cópia da struct recusadas. |
| Literal de struct por valor | **Concluída no escopo atual** | `struct_literal_arg`; corpus Linux/macOS. |
| E3.1 — funções genéricas com argumentos explícitos | **Implementada no escopo atual** | `generic_identity`, `generic_import`, negativos; monomorfização, substituição em `let`, self-host e gates Linux/macOS. |
| E3.2 — `struct`/`enum` genéricos com argumentos explícitos | **Implementada no escopo atual** | `generic_struct`, `generic_enum`, `generic_struct_list`, `generic_struct_fn`; layout/cópia/drop após substituição; gates Linux/macOS. |
| E3.3 — inferência de argumentos e recursão genérica | **Implementada no escopo atual** | `generic_infer`, `generic_rec`, negativos de inferência; recursão reusa a especialização concreta. |
| E3.4 — resources genéricos e inferência de construção | **Implementada no escopo atual** | `generic_infer_construct`, `generic_resource_file`; recursos genéricos e literais/constructors inferidos. |
| E4.1 — funções nomeadas como valores | **Implementada no escopo atual** | `function_value` e negativos `function_value_*`; tipo `fn(T)->R` escalar, dispatch por id, x86-64; `macos-arm64` recusa. |
| E5.1 — closures locais com captura | **Implementada no escopo atual** | `closure_capture` e negativos `closure_*`; captura por valor, parâmetros/retorno `int`, expansão no call site, x86-64; `macos-arm64` recusa. |
| Pilotos E3/E4/E5 (consumidores reais) | **E3.2 validado; E4/E5 congelados** | Stack[T] com int+FsOut em dois módulos: 53 → 32 linhas (−40%), `mem_live` na base; fold no flat_tree e chave do sortfield recusados por callback closure. |
| Adoção (Fase 5) | **Implementada no escopo atual** | `90_adoption`, `91_csv`, `92_json` e gate HTTP loopback (`tests/http_adoption`, registrado em gates-broad/gates.ps1); goldens de corpus, tutorial, CHANGELOG e BENCHMARKS. |
| Demais propostas | Não iniciadas | Sem próxima fatia definida nesta rodada. |

**Evidência dos gates completos (2026-12-04):**

- Linux x86-64, `make gates`: **ok**. Inclui `gates-fast` (339 testes nativos), 49 interseções, 364 mutantes, arena-reclaim, task-allocator, tasks-threads, parallel-for, surface-coverage, controle negativo, fuzz (4.000 entradas), R8, cold chain `cc → seed0 → S1 → S2 → S3` com ponto fixo byte-idêntico e `seedbuild`.
- Linux x86-64, `make libs`: **pass=68 fail=0**.
- Linux x86-64, `make docs budget surface-audit`: **ok**; `surface-audit --strict` com `0 unused, 11 test-only, 37 target names`.
- macOS arm64, `make gates-fast-macos`: **ok** (339 nativos, 72 nomes de superfície).
- macOS arm64, `make macos-arm64-gates`: **ok** (smoke, 42 exemplos, fs, net, FFI, TLS, 40 bibliotecas, shared lib).
- macOS x86-64, `make macos-x86-64-gates`: **ok** (corpus de 339, 293 casos compartilhados, self-host com ponto fixo).
- Windows, `tests/gates.ps1 -SkipCorpus -SkipInstaller`: **ok**; corpus Windows 122/129, com os 6 breaks de ambiente/linha de base já documentados (GCC/OpenSSL/diretórios).
- `bootstrap/tests/run_diff.ps1`: **fails=0**; goldens alterados por codegen foram atualizados somente após confirmar que os `.out` não mudaram.
- Self-host: ponto fixo byte-idêntico em Linux e macOS; `seedc` compila a si mesmo.

**E3.1 implementada nesta fatia:**

1. Funções genéricas com parâmetros de tipo explícitos e monomorfização por tupla concreta.
2. Substituição em tipos de parâmetro, retorno e anotações `let`; templates não são emitidos.
3. Testes `tests/intersections/generic_identity.sd`, `generic_import.sd` e `generic_two_params.sd`, mais cinco negativos de aridade, tipo desconhecido, parâmetro duplicado, `main` genérico e chamada sem argumentos.
4. O escopo ainda exclui `struct`/`enum` genéricos, inferência, recursão genérica e `List[T]()` dentro do corpo; esses casos são diagnósticos ou a próxima fatia.
5. Manter E1/E2 congeladas: qualquer alteração futura exige reexecutar `make gates`, `make libs` e os gates macOS.
6. Tratar os 6 breaks de ambiente do corpus Windows como pendência de plataforma, não como regressão de linguagem.

**E3.2 implementada nesta fatia:**

1. `struct Pair[T]` e `enum Maybe[T]` com argumentos explícitos.
2. Substituição de campos/payloads e cálculo de layout/cópia/drop após a substituição.
3. Usos em anotações, parâmetros, retornos, literais de struct, construtores de enum e padrões de `match`.
4. Testes `generic_struct`, `generic_enum`, `generic_struct_list` e `generic_struct_fn`, mais quatro negativos de aridade, tipo desconhecido, parâmetro duplicado e resource genérico.
5. Fora desta fatia: inferência, recursão genérica, resources genéricos e tipo genérico aninhado dentro de template.

**E3.3 implementada nesta fatia:**

1. Inferência de argumentos de tipo em chamadas genéricas a partir de literais escalares, struct/enum literais e `List[T]()`.
2. Recursão genérica com reutilização da especialização concreta; chamadas recursivas sem argumentos explícitos herdam a tupla da instância.
3. Limite de instanciação genérica para recursão que muda o tipo.
4. Testes `generic_infer` e `generic_rec`, mais negativos de variável não inferível, conflito de inferência e chamada sem informação.
5. Fora desta fatia: inferência na construção de `struct`/`enum` e resources genéricos.

**E3.4 implementada nesta fatia:**

1. `resource Box[T]` e instanciação por tupla concreta, com layout/drop próprios.
2. Inferência em literais `Box { value: 9 }`, `Pair { ... }` e construtores `Maybe.Some(5)`.
3. Negativos para aridade de resource genérico e para construção sem informação suficiente (`Maybe.None`).
4. Testes `generic_infer_construct` e `generic_resource_file`.
5. Fora desta fatia: E4 (funções como valores) e E5 (closures).

**E4.1 implementada nesta fatia:**

1. Tipo `fn(T,...) -> R` no parser, checker e layout, restrito a `int`, `bool`, `string` e retorno `void`/escalar.
2. Função nomeada usada como valor (`N_FNVAL`), com locais/parâmetros/padrões de `match` excluídos para não confundir nomes.
3. Chamada por valor de função via dispatch por id entre funções de mesma assinatura, sem ABI de chamada indireta.
4. `let f: fn(int) -> int = inc;`, reatribuição e passagem direta para parâmetro `fn(...)` verificadas.
5. Testes `function_value` e negativos `function_value_wrong_sig`, `function_value_no_annotation`, `function_value_as_int`; `macos-arm64` recusa com diagnóstico (fail-closed).
6. Fora desta fatia: E5 (closures), parâmetros `ref`, retorno multi-palavra e literais de função anônimos.

**E5.1 implementada nesta fatia:**

1. Literal de closure `fn(params) -> int { ... }` como inicializador de `let`.
2. Captura por valor de locais `int`: snapshot em slots privados no `let`.
3. Chamada direta `f(args)` expandida no call site com slots de captura e parâmetros, reusando o frame inline e o epílogo privado.
4. Testes `closure_capture` e negativos `closure_capture_type`, `closure_reassign`, `closure_escape`, `closure_param_type`, `closure_ret_type`, `closure_nested`.
5. Fora desta fatia: closures `string`/`bool`, passagem/retorno/armazenamento de closures, recursão e aninhamento; `macos-arm64` recusa com diagnóstico.

**C3.1 implementada nesta fatia:**

1. `m[k]` e `m[k] = v` canonicalizam para `get(ref m, k)` e `set(ref m, k, v)` no checker, depois que o tipo do contêiner é conhecido.
2. `f(ref l[i])` para elemento escalar: o endereço do elemento é calculado uma vez, com checagem de limites antes da chamada; nenhum load intermediário.
3. Qualquer outro argumento da mesma chamada que mencione a raiz da lista é recusado, mesmo em índice diferente.
4. Testes `map_index` e `list_ref_index`, mais negativos de chave de mapa, tipo do elemento e conflito de empréstimo.
5. Fora desta fatia: `l[i].field`, atribuição aninhada de índice e empréstimo de elemento de `Map`.

**C3.2 implementada nesta fatia:**

1. `l[i].field = x` para campo `int`/`bool` de struct em `List`, com o lado direito avaliado antes do índice, como em `l[i] = x`.
2. `l[i].field` de leitura já funcionava e continua coberto pelo mesmo teste.
3. O endereço do elemento é calculado uma vez, com checagem de limites antes da escrita.
4. Campos `string`, `bytes`, `List`, `Buf`, `Map`, `f64`, struct e `file` de elemento de lista são recusados; não há cópia/ownership silenciosa.
5. `index_field` cobre leitura, escrita, read-modify-write e atribuição aninhada de array fixo (`m[i][j] = x`). `List[List[T]]` aguarda C2.

**C4.1 implementada nesta fatia:**

1. `for x in List[S]` para struct `S` sem campos que exigem ownership (sem `List`, `string` ou recurso).
2. A variável de laço é uma cópia completa do elemento; mutar seus campos não muta a lista.
3. O elemento é copiado palavra a palavra do endereço calculado uma vez por iteração.
4. Structs com drop/recurso e enums continuam recusados com diagnóstico.
5. Testes `for_list_struct` e negativo `for_list_owning_struct`; o antigo `for_list_multiword` foi removido porque o caso agora é aceito.

**C4.2 implementada nesta fatia:**

1. `for k, v in m` sobre `Map[string,int]`: chave e valor são copiados para slots frescos na ordem de inserção.
2. O valor é lido do mesmo layout de entrada de 16 bytes usado por `key_at`/`value_at`; nenhuma cópia do Map é feita.
3. Um value binding sobre valor que não é Map é recusado com diagnóstico.
4. Testes `for_map_pair` e negativo `for_map_pair_list`.
5. Fora desta fatia: valores `List` em Map (C2.4), que exigem mudar a representação de valores do Map.

**C4.3 implementada nesta fatia:**

1. O corpo de `for-in` não pode mutar o contêiner que ele percorre.
2. `push`/`pop`/`remove_at`/`set` sobre ele, `l[i] = x`, `m[k] = v` e atribuição ao contêiner são recusados.
3. Leitura com `get`/`m[k]` continua válida (reduções como `for k in m { total = total + m[k]; }`).
4. Mutação via função de usuário que recebe o contêiner por `ref` não é detectada; exige sumário de efeitos e fica para depois.
5. Testes negativos `for_mutate_list`, `for_mutate_map`, `for_mutate_index`.

**C2.1 implementada nesta fatia:**

1. `List[List[T]]` para `T` escalar, `string` ou `f64`, com parsing recursivo de tipos e construtor.
2. Linhas são **movidas** para a lista externa com `push`; a origem recebe o sentinela de movida e o checker recusa uso posterior.
3. Drop recursivo pelo walker de listas (sidx interno `-2`): cada lista interna é liberada na saída de escopo da externa; `mem_live` volta à linha de base.
4. Cópia/atribuição da lista externa, elementos struct/recurso e `Map[K,List[T]]` são recusados neste slice.
5. Testes `nested_list_move` (int e string, `mem_live`); leitura de elemento ficou para C2.2.

**C2.2 implementada nesta fatia:**

1. `let r = grid[i]` materializa uma **cópia profunda** da lista interna num descriptor temporário de frame.
2. `len(grid[i])` também lê a cópia; o temporário é rastreado como `RK_LIST_FRAME` e liberado no fim do statement.
3. Mutar `r` não altera `grid`; a `mem_live` volta à base.
4. Cópia da lista externa, elementos struct/recurso e `Map[K,List[T]]` continuam recusados.
5. Testes `nested_list_get`; o antigo negativo `nested_list_read` foi removido porque a leitura agora é válida.

**C2.3 implementada nesta fatia:**

1. `grid[i][j] = x` para elementos internos `int`/`bool`, com valor avaliado antes dos índices (externo, depois interno).
2. Cada índice é checado uma vez; a escrita é direta no buffer da lista interna (sem cópia).
3. `Map[K,List[T]]`, escrita de `string`/`f64`, cópia da lista externa e elementos owning continuam recusados.
4. Teste `nested_list_set` e negativo `nested_list_set_type`; OOB é falha de runtime definida antes da escrita.

**C2.4 implementada nesta fatia:**

1. `Map[string,List[T]]` usa um value store lateral (`m$vals`: `List[List[T]]`); a entrada do Map guarda o índice.
2. `set` move a linha para o store (origem invalidada); `get`/`m[k]` materializa cópia profunda; substituir uma chave mantém a linha antiga até o fim do escopo.
3. Drop do Map libera o store com o walker recursivo de listas; `mem_live` volta à linha de base.
4. Cópia do Map, `for k, v` sobre ele e `value_at` são recusados neste slice.
5. Testes `map_list_value` e negativos `map_list_value_type`, `map_list_value_copy`, `map_list_value_pair`.

**C7.1 implementada nesta fatia:**

1. `import "a/b.sd"` tenta `a/b/<target>.sd` e cai para `a/b.sd`; o alvo é `linux`, `windows`, `macos` ou `bare`.
2. O arquivo de alvo substitui a declaração portátil sem nova palavra-chave.
3. Import não resolvido reporta o alvo e os dois caminhos tentados.
4. O mesmo módulo lógico resolvido para arquivos diferentes é recusado como ambíguo.
5. Teste `targ_import` (override + fallback portátil, saída igual em todos os alvos) e negativo `import_target_missing`.

**C7.2 implementada nesta fatia:**

1. `import "path" as alias` (contextual, sem palavra-chave nova); sem `as`, o alias é o nome do arquivo.
2. `alias.fn(args)` resolve a chamada apenas no módulo do alias; função não-`pub` e nome inexistente são recusados com o alias no diagnóstico.
3. Alias duplicado para dois arquivos é recusado.
4. Nomes não qualificados continuam na janela de compatibilidade achatada; isolamento de nomes privados entre módulos e acesso qualificado a tipos ficam fora.
5. Teste `ns_qualified` e negativos `ns_private`, `ns_unknown`, `ns_noncall`, `ns_dup_alias`.

**Pilotos E3/E4/E5 (decisão, revisada com consumidores reais):**

1. E3: no consumidor real (`int` + `FsOut`, dois módulos), `pub struct Stack[T]` mede 32 linhas contra 53 dos stacks concretos (−40%), com `mem_live` na base; E3.2 fica **validado** e `pub struct`/`enum`/`const`/`let` passam a ser aceitos como a gramática já dizia.
2. E3: a API com funções genéricas (`stack_push[T]`) continua recusada (`unknown generic type argument 'T'`); nenhum consumidor precisa dela com acesso direto ao campo.
3. E4: o fold real no `flat_tree` precisa de closure em posição de callback e é recusado; o par `preorder`+`subtree_size` (22 linhas) permanece — **congelado**.
4. E5: a chave do `sortfield` como closure é recusada (parâmetro `string` e depois passagem de valor); o `sf_sort` já calcula cada chave uma vez — **congelado**.
5. **Decisão:** manter E3.2 (validado, −40%) e congelar E4.1/E5.1; a Fase 4 (E4.2/E5.2/E3.5) não começa. Evidência: `experiments/pilots/real/README.md` e `run_real_pilots.sh`.

**Adoção (Fase 5) — exemplo `90_adoption`:**

1. Um programa executado cobre `List[List[int]]` (push move a linha, leitura copia, escrita aninhada), `Map[string,List[int]]` (set move, `m[k]` copia), campo `bytes` em struct e `import` por alvo com `as`.
2. O corpus Linux grava o sha do ELF via seed0; Windows e macOS comparam o stdout `1 5 1 9 2 8 4 seed seed true`.
3. O tutorial está em `docs/START_HERE.md` §5; a nota de release em `CHANGELOG.md` 0.1.6-alpha; a medição de fumaça em `docs/BENCHMARKS.md` (42 linhas, 3 ms de compilação, 18.456 bytes, execução <2 ms, `mem_live` na base).
4. Fixtures: `examples/lib/adoption_lib.sd` + `adoption_lib/{linux,macos,windows}.sd` e `adoption_extra.sd`.
5. A Fase 5 cobre CSV com `examples/91_csv.sd`: linhas `List[List[string]]` construídas em laço (mover + rebind), leitura por índice, `Map[string,List[string]]` e `mem_live` na base. O join de loop agora verifica movimentos ainda vivos; mover sem rebind continua erro. Corrigido também o stride/tag de `Map[string,List[string]]` na leitura e de parâmetros `ref List[List[T]]`. JSON-shaped está em `examples/92_json.sd` (matriz + objeto de arrays via `ref`, `mem_live` na base); retorno de contêiner aninhado por valor segue recusado. HTTP tem gate loopback dedicado: `tests/http_adoption/server.sd` importa `seed-libs/http` como `h`, monta o corpo com `List[List[int]]` e `Map[string,List[int]]` e serve uma requisição; `tests/http_adoption.sh` roda em gates-broad/gates-broad-macos e `tests/http_adoption.ps1` nos gates Windows (`200`, `{"sum":13}`).

**C1.1 implementada nesta fatia:**

1. Campo `bytes` em `struct` e `resource`: duas palavras, buffer no heap e liberação no escopo.
2. Construção copia os dados para o campo; `let c = s.b` faz cópia profunda.
3. `len`, `print`, `str`, `write` e `bytes()` aceitam o campo; `mem_live` volta à linha de base.
4. Atribuição ao campo (`s.b = ...`) e cópia da struct inteira ficam recusadas (reconstrua a struct) até o emitter de cópia de campo.
5. Testes `bytes_field` (struct + resource, int e string, `mem_live`) e negativos `bytes_field_copy`, `bytes_field_assign`.

| Ordem | Entrega | Evidência para aceitar |
|---|---|---|
| 1 | C10b em `fs_try_read_lines` | Mesmas linhas no sucesso e mesmo erro na falha. Cobrir tipos de sucesso com layouts distintos, rejeição de tipos de erro diferentes e liberação de recursos no retorno antecipado. Contar os braços de `match` eliminados. |
| 2 | C3 para leitura e substituição de elemento copiável de `List` | Migrar [o acesso em parse_primary](compiler/parser.sd#L105). Comparar com `get` e `set`, incluindo independência da cópia, limites, avaliação única do índice após o lado direito e rejeição de listas de recursos. Preservar a saída do parser. |
| 3, condicional | Literal de struct copiável como argumento por valor | Identificar uma variável que só materializa um argumento e comparar as duas formas, inclusive ordem de avaliação, duração do temporário e limpeza após a chamada. |

**Ajuste documental independente.** Alinhar a descrição de `main -> int` ao comportamento registrado no §8. Uma entrada `main -> Result` requer decisão própria sobre código de saída e apresentação do erro.

**Próximos candidatos.** Separar iteração por cópia sobre `List[struct]` de iteração por pares em mapas. Medir a primeira num laço real. Avaliar campos `bytes` com o blob de `db` antes de considerar contêineres aninhados. Dentro de C3, medir atualizações de um único campo antes de propor empréstimos de elementos. Manter formatação e asserções em bibliotecas. Tratar módulos como projeto próprio. Callbacks, ordenação intrínseca e operadores compostos ficam adiados.

## 13. Verificação de cada mudança implementada

Um recurso só está pronto quando tudo passa:

1. `make docs budget surface-audit` — superfície, orçamento e gramática concordando;
2. `make test-native` e `make control-native`;
3. `make fuzz-native` para mudanças de parser/checker;
4. `make r8` / self-host: `seedc` continua compilando a si mesmo e o ponto fixo é byte-idêntico onde o gate exige;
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
