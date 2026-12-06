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
