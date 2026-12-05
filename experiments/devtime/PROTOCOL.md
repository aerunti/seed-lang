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
7. Ao final, rode `bash harness/measure.sh <LANG>` e registre os números.
8. Preencha uma seção nova em `RESULTS.md`.

## Prompt

```
Você vai implementar uma especificação congelada na linguagem <LANG>.

Leia, nesta ordem:
1. experiments/devtime/spec/SPEC.md
2. experiments/devtime/spec/ENVIRONMENT.md
3. experiments/devtime/spec/cases/ (entradas e saídas esperadas)

Trabalhe exclusivamente em experiments/devtime/impl/<LANG>/.
Não leia implementações de outras linguagens. Não há rede.
Não altere spec/ nem o harness.

Entregue o que a seção 8 da SPEC.md exige: código, build.sh, testes próprios e
README.md de no máximo uma página. O binário deve se chamar logstats.

Verifique com:
  bash experiments/devtime/harness/run_all.sh experiments/devtime/impl/<LANG>/logstats
  bash experiments/devtime/harness/perf.sh experiments/devtime/impl/<LANG>/logstats

Trabalhe até os dois comandos passarem ou até 120 minutos de sessão.
Ao terminar, escreva em impl/<LANG>/SELFREPORT.md: número de tentativas de
build, erros encontrados, principais dificuldades e o que ficou de fora.
```

## Registro de tempo

O tempo é medido **externamente** à sessão:

1. Anote o início imediatamente antes de enviar o prompt.
2. Anote o fim quando o executor declarar concluído ou o timebox expirar.
3. Registre os tempos de `measure.sh`: build frio, build quente, suíte e perf.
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
