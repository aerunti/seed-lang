# SELFREPORT — logstats em Go

## Status

A implementação compila com `BUILD_CLEAN=1 bash build.sh`, passa os 22 casos
de aceitação (`spec/run_all.sh`) e o teste de desempenho (`spec/perf.sh`,
melhor tempo observado: 14 ms para 100.000 linhas, limite de 5 s).

## Tentativas de build

- 2 execuções de `build.sh` com `BUILD_CLEAN=1`: ambas com sucesso.
- 1 execução de `go test` no servidor (fora do `build.sh`): todos os testes
  próprios passaram.
- Nenhuma falha de compilação foi observada. Entre a primeira e a segunda
  execução de build houve apenas um ajuste de `gofmt` (alinhamento de campos
  de struct), sem mudança de comportamento.

## Erros encontrados

- `gofmt -l` apontou `main.go` fora de formato (alinhamento da struct
  `options`); corrigido manualmente antes do build final.
- Nenhuma falha de caso de aceitação ou de teste próprio.

## Principais dificuldades

- Interpretar com precisão a regra de mensagem vazia: `INFO` (fim de linha) e
  `INFO ` (um espaço após o nível) produzem a mesma mensagem vazia e devem
  agregar juntas, enquanto `INFO  texto` tem mensagem `" texto"` com um espaço
  inicial.
- Garantir que um TAB após o nível é malformado, mas um TAB depois do espaço
  separador faz parte da mensagem.
- Contagem de linhas: arquivo vazio = 0 linhas, arquivo terminado em LF não
  cria linha vazia extra, e a última linha sem LF conta normalmente.
- Ordenação de empate por bytes: usar a comparação nativa de `string` em Go
  resolve sem locale; mensagens vazias ordenam antes das demais.
- Caminho relativo em `--file`: o binário apenas repassa o caminho para
  `os.ReadFile`, então o diretório de trabalho do avaliador é respeitado.
- Nenhum uso de `os/exec`, rede ou módulos externos.

## O que ficou de fora

- Validação de calendário dos timestamps (não exigida; a spec aceita
  `2019-13-99 99:99:99`).
- Suporte a `--flag=valor` (não previsto na interface congelada; é tratado
  como argumento desconhecido).
- Leitura de stdin (não prevista).
