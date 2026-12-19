# Resultado — tempo de desenvolvimento (2026-12-05)

Registro da execução de referência do bench. Não é comparação de runtime; os
números de runtime estão em `docs/BENCHMARKS.md`.

## Proveniência

- Executor: **DeepSeek V4.1 Flash 1017** (uma sessão nova por linguagem)
- Host: Linux x86-64 (Debian 13), 8 vCPU, 62 GB RAM (servidor `evolua`)
- Data: 2026-12-05
- Especificação: `spec/SPEC.md` (logstats), 22 casos de aceitação
- Seed: medido no commit `cf38a5f` (`feat/expressiveness`); o mesmo artefato
  foi compilado e aprovado na `main` canônica `4c16f1e` (22/22 e perf 282 ms)
- Ordem executada: rust, c, go, seed (o sorteio original era rust, seed, c, go;
  Seed foi movido para o fim a pedido)

## Tabela

| Métrica | Rust | C | Go | Seed |
|---|---:|---:|---:|---:|
| **Tempo de parede até a entrega** | **5 min 17 s** | 5 min 54 s | 5 min 43 s | **10 min 05 s** |
| Tentativas de build | 4 | 2 | 2 | 4 |
| Erros de compilação | 0 | 0 | 0 | 2 |
| Build frio | 662 ms | 143 ms | 3.730 ms | **17 ms** |
| Build quente | 638 ms | 143 ms | **54 ms** | **3 ms** |
| Suíte de aceitação (22 casos) | 221 ms | 237 ms | 243 ms | 214 ms |
| Perf 100k linhas | 12 ms | **9 ms** | 14 ms | 282 ms |
| LOC de implementação | 290 | 447 | 313 | 481 |
| LOC de testes próprios | 150 | 219 | 332 | 116 |
| Nº de testes próprios | 21 | 24 | 19 | 19 |
| Linhas de README | 54 | 58 | 57 | 65 |

Detalhes por sessão: `impl/<lang>/SELFREPORT.md`. Medições reproduzíveis de
build/teste/perf: `bash harness/measure.sh <lang>`.

## Leitura

- Rust, C e Go empataram em tempo de parede (5–6 min; diferença < 6%).
- Seed levou ~72% mais tempo. A causa não foi compilação (é o build mais
  rápido), mas lacunas de biblioteca/ferramenta: `args()` truncado em quatro
  argumentos, teto do `Map` documentado como 2048 (o runtime aceita 8192),
  ausência de builtin de stderr e duas recusas do subconjunto na compilação.
  Ver `FRICTION.md`.
- O desempenho do binário Seed no caso de 100k linhas ficou 20–30× atrás. A
  implementação evitou `Map` por causa do teto documentado (2048) e agregou
  por ordenação; as 500 mensagens distintas do caso caberiam no teto real
  (8192), então o custo é uma decisão induzida pela documentação, não uma
  falha do runtime neste volume.
- C pagou memória/estrutura manual; Go teve o melhor ciclo incremental; Rust
  compilou sem erros e sem cargo.

## Ameaças à validade

- n = 1 por linguagem; indicativo, não estatisticamente robusto.
- Tempo de LLM ≠ tempo humano.
- A sessão C foi levemente penalizada por um defeito do harness de
  sincronização da execução original (corrigido depois).
- O Seed é um snapshot de branch, não uma release; os atritos podem variar.
- Sem acesso à rede; o conhecimento prévio do modelo sobre cada linguagem é
  uma variável não controlada.

## Como repetir

1. Siga `PROTOCOL.md` (sessão nova por linguagem, mesmo prompt, timebox).
2. Rode `bash harness/measure.sh <lang>` para build/teste/perf/LOC.
3. Adicione uma seção nova neste arquivo e atualize a tabela de
   `docs/BENCHMARKS.md`.


---

# Nova execução — tempo de desenvolvimento (2026-12-16)

Registro de uma nova rodada do protocolo, com quatro sessões novas e isoladas
(subagentes com contexto vazio), mesmo prompt, ordem sorteada antes do início
(`printf 'c\ngo\nrust\nseed\n' | shuf` → **rust, seed, c, go**), relógio
externo, timebox 120 min, spec congelada copiada e verificada idêntica por
`diff -r`. Todas as sessões atingiram 22/22 casos e `PASS perf`.

> Nota de histórico: esta rodada foi executada antes da revisão das
> orientações que tornaram o uso do framework `seed-web` obrigatório na
> implementação Seed; pelos critérios atuais a entrega Seed desta rodada não
> seria aceita.

## Proveniência

- Executor: **DeepSeek V4.1 Flash 1214** (uma sessão nova por linguagem,
  subagentes em workspaces isolados)
- Host: Void Linux, 24 vCPU, 31 GiB RAM
- Data: 2026-12-16
- Ferramentas: gcc 14.2.1, go 1.27.4, rustc 1.100.1, seedc de `seed-lang`
  `019b1757`, `seed-libs` `e9403482`
- Especificação: `spec/SPEC.md` (logstats), 22 casos e perf 100k linhas
- Sessões/artefatos: `seed-bench/devtime/results/2026-12-16/<LANG>.md` e
  `seed-bench/devtime/runs/2026-12-16/`
- IDs: Rust `ses_d7f150296ffeQr1Nxgnz9wf3E5`, Seed
  `ses_d7f137402ffevMi1U2ZsDpfnCo`, C `ses_d7f1135c2ffeGmfiPlUeBIHtpA`,
  Go `ses_d7f0fd70fffeZY5DdVpdP9mgSH`

## Tabela

| Métrica | Rust | C | Go | Seed |
|---|---:|---:|---:|---:|
| **Tempo de parede até a entrega** | 1 min 33 s (92,6 s) | **1 min 27 s** (86,8 s) | 1 min 36 s (95,9 s) | **2 min 24 s** (144,3 s) |
| Ordem na execução | 1 | 3 | 4 | 2 |
| Tentativas de build | 1 | 1 | 1 | 1 |
| Erros de compilação | 0 | 0 | 0 | 0 |
| Build frio | 226 ms | 128 ms | 3.730 ms | **34 ms** |
| Build quente | 205 ms | 123 ms | **43 ms** | **32 ms** |
| Suíte de aceitação (22 casos) | 264 ms | 273 ms | 302 ms | 258 ms |
| Perf 100k linhas | 9 ms | **7 ms** | 14 ms | 142 ms |
| LOC de implementação | **161** | 263 | 252 | 336 |
| LOC de testes próprios | 36 | 56 | 167 | 63 |
| Nº de testes próprios | 12 | 9 | 7 | 7 |
| Linhas de README | 44 | 47 | 60 | 50 |

## Leitura

- Rust, C e Go entregaram em ~1,5 min, com diferença de ~10% sobre o mais
  rápido; nenhum teve atrito de compilação.
- Seed entregou em ~2,4 min (~57% acima da média dos outros três), apesar de
  ter o build mais rápido (34 ms frio, 32 ms quente). O SELFREPORT aponta
  atrito de API biblioteca: `text_lines`, `Map` sem `for (k,v)`, ausência de
  sort nativo e stderr via `unsafe`/`syscall`; não houve erro de compilação.
- No binário 100k, C 7 ms, Rust 9 ms, Go 14 ms e Seed 142 ms (~10× o Go),
  ainda dentro do orçamento de 5 s.
- Em relação ao registro de 2026-12-05, os tempos absolutos são menores, mas
  host (24 vCPU Void Linux vs 8 vCPU Debian 13), versão do modelo (1214 vs
  1017) e harness diferem: não misturar as duas datas em tempos absolutos.
  O agrupamento Rust/C/Go próximo e Seed mais lento se mantém, com o gap
  reduzido (~57% vs ~72%) e a implementação Seed menor (336 vs 481 LOC).

## Ameaças à validade

- n = 1 por linguagem; indicativo.
- Tempo de LLM ≠ tempo humano.
- Isolamento: cada sessão foi um subagente novo com contexto vazio e workspace
  só com spec/toolchain/`impl/<lang>` vazio; instruído a não ler fora dele.
  "Sem rede" foi instrução, não bloqueio no SO.
- Rust teve atrito de preparação: `spec/cases` ficou 555 na primeira sessão e
  o harness falhou ao copiar; o agente usou cópia gravável antes da verificação
  oficial (corrigido antes das demais sessões). O tempo Rust inclui o contorno.
- Fim de cada sessão anotado ao receber a notificação de conclusão no
  orquestrador (inclui ~1 s de mensageria).

---

# Reexecução apenas do Seed — SeedWeb obrigatório (2026-12-16)

Após a revisão das orientações que tornaram o uso do framework `seed-web`
obrigatório na implementação Seed, apenas o Seed foi reexecutado, em sessão
nova e isolada, nesta mesma máquina; Rust, C e Go são os resultados de
`2026-12-16` (mesma máquina/modelo/data). A entrega usa SeedWeb efetivamente
(`seed_web/web_framework/src/web_framework.sd`,
`web_framework_parse_positive_integer` para validar `--top`).

## Proveniência

- Executor: **DeepSeek V4.1 Flash 1214** (sessão nova, ID
  `ses_d7eae01c6ffeACUmnS0vx25TUT`)
- Host: Void Linux, 24 vCPU, 31 GiB RAM
- Início/fim: `2026-12-16T21:05:55-03:00` → `2026-12-16T21:10:11-03:00`
- Tempo de parede: **4 min 15 s** (255,5 s)
- Ferramentas: seedc de `seed-lang` `019b1757`, `seed-libs` `e9403482`,
  `seed-web` src do commit `927e26e` fornecido em `toolchain/seed-web`
- Spec: `514933a7f12c53c44770fc00e6c64c64c54cdc77ea6271b6128e42f0d6799e5f`
  (idêntica à cópia congelada)
- Artefatos: `seed-bench/devtime/runs/2026-12-16-seedweb/`; ficha:
  `seed-bench/devtime/results/2026-12-16/SEED-SEEDWEB.md`

## Tabela (Seed novo comparado com Rust/C/Go da mesma máquina)

| Métrica | Rust (reuso) | C (reuso) | Go (reuso) | Seed + SeedWeb |
|---|---:|---:|---:|---:|
| **Tempo de parede até a entrega** | 1 min 33 s (92,6 s) | **1 min 27 s** (86,8 s) | 1 min 36 s (95,9 s) | **4 min 15 s** (255,5 s) |
| Tentativas de build | 1 | 1 | 1 | 1 |
| Erros de compilação | 0 | 0 | 0 | 0 |
| Build frio / quente | 226 / 205 ms | 128 / 123 ms | 3.730 / 43 ms | 244 / 240 ms |
| Suíte de aceitação (22 casos) | 264 ms | 273 ms | 302 ms | 261 ms |
| Perf 100k linhas | 9 ms | **7 ms** | 14 ms | 88 ms |
| LOC de implementação | **161** | 263 | 252 | 315 |
| LOC de testes próprios | 36 | 56 | 167 | 158 |
| Nº de testes próprios | 12 | 9 | 7 | 19 |
| Linhas de README | 44 | 47 | 60 | 54 |

## Leitura

- Sob a regra SeedWeb, o Seed entregou 22/22 e `PASS perf` em 4 min 15 s, ~2,8×
  a média de Rust/C/Go (~178% mais tempo), contra 2 min 24 s na rodada
  pré-orientação.
- O SELFREPORT aponta stderr via `unsafe`/`syscall` e o teto de 8192 do `Map`
  (contornado com tabela hash própria) como principais dificuldades; a única
  API do SeedWeb genuinamente aplicável ao CLI foi
  `web_framework_parse_positive_integer` (`--top`), e `sort_keys_by_count` veio
  de `seed-libs/sort`.
- Build frio/quente 244/240 ms (mais lento que o Seed sem SeedWeb, 34/32 ms) e
  binário 88 ms no perf 100k (mais rápido que 142 ms da rodada anterior).
- Com n=1 e mudança de orientação, a diferença de tempo não pode ser atribuída
  só ao SeedWeb; Rust/C/Go foram reaproveitados da mesma máquina e data.

---

# Reexecução apenas do Seed — SeedWeb + skill `seed_web.md` (2026-12-16)

Terceira rodada do Seed no mesmo dia/máquina: além do `seed-web` obrigatório,
a sessão recebeu e seguiu a skill `spec/seed_web.md` (cópia de
`seed-apps/seed-web/seed_web.md`), exigida em `ENVIRONMENT.md`. Rust/C/Go
continuam os resultados de `2026-12-16` na mesma máquina.

## Proveniência

- Executor: **DeepSeek V4.1 Flash 1214** (sessão nova, ID
  `ses_d7e966b7fffe5GyrRRNe4i5Ftl`)
- Host: Void Linux, 24 vCPU, 31 GiB RAM
- Início/fim: `2026-12-16T21:31:43-03:00` → `2026-12-16T21:33:18-03:00`
- Tempo de parede: **1 min 35 s** (94,9 s)
- Ferramentas: seedc `019b1757` (`seed-lang`), `seed-libs` `e9403482`,
  `seed-web` src do commit `927e26e`; skill hash
  `5a71261e4a3fead56f3c5e76419821e3189ba36f37bbb16a394b08b1e09c63f7`
- Spec hash: `1d5553180fa097a799d727fcfde24e9beffdc587ea6589486c70f4b5393bfb8f`
- Artefatos: `seed-bench/devtime/runs/2026-12-16-seedweb-skill/`; ficha:
  `seed-bench/devtime/results/2026-12-16/SEED-SEEDWEB-SKILL.md`

## Tabela (comparação com a mesma máquina)

| Métrica | Rust (reuso) | C (reuso) | Go (reuso) | Seed+SeedWeb (sem skill) | Seed+SeedWeb+skill |
|---|---:|---:|---:|---:|---:|
| **Tempo de parede até a entrega** | 1 min 33 s (92,6 s) | **1 min 27 s** (86,8 s) | 1 min 36 s (95,9 s) | 4 min 15 s (255,5 s) | **1 min 35 s** (94,9 s) |
| Tentativas de build | 1 | 1 | 1 | 1 | 1 |
| Erros de compilação | 0 | 0 | 0 | 0 | 0 |
| Build frio / quente | 226 / 205 ms | 128 / 123 ms | 3.730 / 43 ms | 244 / 240 ms | 241 / 236 ms |
| Suíte de aceitação (22 casos) | 264 ms | 273 ms | 302 ms | 261 ms | 267 ms |
| Perf 100k linhas | 9 ms | **7 ms** | 14 ms | 88 ms | 144 ms |
| LOC de implementação | **161** | 263 | 252 | 315 | 217 |
| LOC de testes próprios | 36 | 56 | 167 | 158 | 78 |
| Nº de testes próprios | 12 | 9 | 7 | 19 | 12 |
| Linhas de README | 44 | 47 | 60 | 54 | 59 |

## Leitura

- Com a skill, o Seed entregou 22/22 e `PASS perf` em 1 min 35 s, 62,8% mais
  rápido que a rodada Seed+SeedWeb sem skill (4 min 15 s) e dentro do cluster
  de Rust/C/Go na mesma máquina (86,8–95,9 s; ~3,4% acima da média dos três).
- A sessão usou `web_framework_parse_positive_integer` (`--top`), seguiu as
  orientações da skill (`Map`/`sort`, `text_lines`, `stderr`) e escolheu
  agregação por ordenação (`sort_strings` + `sort_keys_by_count`) em vez de
  tabela hash própria; LOC caiu de 315 para 217 e testes de 158 para 78 linhas.
- n=1 e mudança simultânea de estratégia de implementação: o ganho observado
  não pode ser atribuído só à skill.
