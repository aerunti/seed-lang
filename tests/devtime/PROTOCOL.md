# Protocolo de medição de tempo de desenvolvimento

## O que é medido

O tempo de parede até a entrega da especificação congelada, incluindo leitura,
implementação, testes e documentação. Compilação e execução de testes entram
no ciclo, mas são medidas separadamente para explicar o resultado.

## Regras de uma execução

1. **Mesmo executor em todas as linguagens.** Registre modelo/versão (ou o
   desenvolvedor) em `RESULTS.md`.
2. **Uma sessão nova por linguagem**, contexto vazio. O executor não pode ver
   as implementações das outras linguagens nem os relatórios de sessão.
3. **Ordem aleatória**, definida antes de começar. Exemplo:
   `printf 'c\ngo\nrust\nseed\n' | shuf`.
4. **Prompt idêntico**, mudando apenas `<LANG>` e o diretório.
5. **Timebox:** 120 minutos por linguagem. Se estourar, registre `TIMEOUT` e o
   estado entregue.
6. **Sem rede.** Sem bibliotecas de terceiros. Não altere `spec/` nem o
   harness.
7. Ao final, rode `.build/seed_devtime measure <LANG>` e registre os números.
8. Preencha uma seção nova em `RESULTS.md`.

## Requisito específico do Seed

Para a linguagem Seed, `spec/ENVIRONMENT.md` exige o uso do framework
`seed-web` fornecido (`seed-apps/seed-web`, disponibilizado no toolchain da
execução): a implementação deve importar e chamar APIs do framework no fluxo
do binário, não apenas herdá-lo como dependência morta. A sessão Seed deve
ler e seguir a skill `spec/seed_web.md` (`seed-apps/seed-web/seed_web.md`),
que resume imports, APIs e armadilhas conhecidas. O prompt continua idêntico
entre linguagens; a orientação fica em `ENVIRONMENT.md`.

## Prompt

```
Você vai implementar uma especificação congelada na linguagem <LANG>.

Leia, nesta ordem:
1. tests/devtime/spec/SPEC.md
2. tests/devtime/spec/ENVIRONMENT.md
3. tests/devtime/spec/cases/ (entradas e saídas esperadas)

Trabalhe exclusivamente em tests/devtime/impl/<LANG>/.
Não leia implementações de outras linguagens. Não há rede.
Não altere spec/ nem o harness.

Entregue o que a seção 8 da SPEC.md exige: código, build.sh, testes próprios e
README.md de no máximo uma página. O binário deve se chamar logstats.

Verifique com:
  .build/seed_devtime run-all tests/devtime/impl/<LANG>/logstats
  .build/seed_devtime perf tests/devtime/impl/<LANG>/logstats

Trabalhe até os dois comandos passarem ou até 120 minutos de sessão.
Ao terminar, escreva em impl/<LANG>/SELFREPORT.md: número de tentativas de
build, erros encontrados, principais dificuldades e o que ficou de fora.
```

## Registro de tempo

O tempo é medido **externamente** à sessão:

1. Anote o início imediatamente antes de enviar o prompt.
2. Anote o fim quando o executor declarar concluído ou o timebox expirar.
3. Registre os tempos do `seed_devtime measure`: build frio, build quente, suíte e perf.
4. Registre o número de tentativas de build e de falhas de teste.

## Aceitação

Uma execução só entra na comparação de tempo se:

- `BUILD_CLEAN=1 bash build.sh` compila;
- os 22 casos passam;
- `perf.sh` passa;
- os quatro entregáveis existem (código, build.sh, testes, README).

Caso contrário, registre o estado parcial como falha de entrega.

## Ameaças à validade (declare sempre)

- n = 1 por linguagem; o resultado é indicativo.
- Tempo de LLM ≠ tempo humano.
- Familiaridade do executor e qualidade da documentação variam.
- Ordem das linguagens pode introduzir aprendizado/fadiga.
- Ruído do host e do harness de sincronização, quando houver.
