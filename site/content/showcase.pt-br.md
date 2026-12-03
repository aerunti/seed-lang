---
title: "Projetos em Seed"
description: "Projetos escritos em Seed: o compilador auto-hospedado, as bibliotecas, um data mesh federado e este site."
weight: 25
---

Seed é uma linguagem com uma superfície pequena, mas não é um brinquedo. Tudo
nesta página é construído com o toolchain atual e com os pacotes do
[`seed-libs`](https://github.com/aerunti/seed-libs). Cada projeto também é um
consumidor: usa o compilador para trabalho real e expõe as lacunas que importam.

## Projetos em resumo

| Projeto | Repositório | O que demonstra |
|---|---|---|
| **DBMesh** | [`aerunti/dbmesh`](https://github.com/aerunti/dbmesh) | Um data mesh federado sobre SQLite, PostgreSQL, MySQL e MariaDB, com escritas offline, grants e uma superfície de SQL CRUD no estilo pg-api. |
| **seed-libs** | [`aerunti/seed-libs`](https://github.com/aerunti/seed-libs) | O conjunto de bibliotecas compartilhadas: HTTP/TLS, JSON, drivers SQL, crypto, JWT, X.509, texto, filesystem, CLI e mais. |
| **Toolchain Seed** | [`aerunti/seed-lang`](https://github.com/aerunti/seed-lang) | Um compilador auto-hospedado escrito em Seed, um bootstrap em C11, o runtime, a especificação e os módulos `std` de cada alvo. |
| **seed-lang.com** | [`site/`](https://github.com/aerunti/seed-lang/tree/main/site) | Este site: conteúdo Hugo gerado a partir da documentação canônica do repositório, com catálogo de bibliotecas e `llms.txt`. |
| **sortfield** | [`seed-libs/sortfield.sd`](https://github.com/aerunti/seed-libs/blob/main/sortfield.sd) | Uma CLI pequena que ordena as linhas de um arquivo por campo, com erros recuperáveis e um pacote que fica dentro da árvore. |
| **Exemplos e testes** | [`examples/`](https://github.com/aerunti/seed-lang/tree/main/examples), [`tests/`](https://github.com/aerunti/seed-lang/tree/main/tests) | Os programas de aprendizado e o corpus executável usado pelos gates. |

## DBMesh

O [DBMesh](https://github.com/aerunti/dbmesh) é a maior aplicação construída
sobre Seed. É um data mesh federado de datasets SQL: um provider publica uma
tabela ou view por HTTP, os consumers sincronizam para um banco local e um
registry descobre e consulta os providers. Não é um banco, um ORM nem um proxy
SQL genérico; ele publica datasets e operações declarados.

Roda em **SQLite, PostgreSQL, MySQL e MariaDB** e cobre:

- manifestos assinados, descoberta de schema e snapshot paginado transmitido
  linha a linha com checksum SHA-256 incremental;
- feed de mudanças CDC, consultas estruturadas e um endpoint SQL somente leitura
  e restrito sobre a view publicada;
- escritas central-first com idempotência e `expected_version`, além de
  `local-write` atômico (registro e outbox na mesma transação);
- grants offline (HMAC-SHA256 ou Ed25519) com allowlists, validade, limites de
  eventos e de valor, outbox com lease/retry/dead-letter, `needs_review` e
  auditoria de contingência;
- registry de metadados, edge somente leitura e federação entre dois ou mais
  datasets com pushdown, equi-joins, `count`/`sum` e `group_by`;
- acesso por API key ou OIDC JWT (HS256/RS256, PEM, arquivo JWKS ou URL JWKS
  remota), políticas de linha/coluna, rate limit, CORS, logs JSON estruturados,
  métricas e alertas configuráveis;
- superfície SQL CRUD no estilo pg-api: `POST /v1/exec` com parâmetros `?`/`$n`,
  `/v1/batch`, `/v1/transaction`, sessões interativas com conexão mantida,
  `/openapi.json`, `/docs`, `/pg/v1/query` e mounts de dataset.

```sh
git clone https://github.com/aerunti/seed-libs.git libs
git clone https://github.com/aerunti/dbmesh.git dbmesh
cd dbmesh
seedc src/main.sd out/dbmesh
```

O repositório documenta a matriz completa em `USAGE.md`, e cada funcionalidade
tem uma suíte end-to-end em `tests/` que roda em Linux, Windows e macOS arm64.

## seed-libs

As bibliotecas são deliberadamente um consumidor da linguagem: se um pacote não
pode ser escrito sem uma feature, essa feature vira a próxima fatia do
compilador. Os pacotes atuais incluem:

- **Texto e dados:** `text`, `json`, `buf`, `markdown`, `template`, `i18n`.
- **Rede:** `net`, `http`, `http_tls`, `web`, `channel`.
- **Bancos:** `db`, `sqlite`, `postgres`, `mysql`.
- **Crypto e identidade:** `crypto`, `ed25519`, `ecdsa`, `rsa`, `asn1`,
  `bignum`, `x509`, `jwt`.
- **CLI e runtime:** `cli`, `fs`, `io`, `log`, `guard`.

O catálogo de pacotes na página de [Bibliotecas](/pt-br/libs/) é gerado a partir
de `catalog.json` e do `seed.toml` de cada pacote, então a matriz de
compatibilidade faz parte do build em vez de ser uma promessa em prosa.

## O toolchain e este site

O compilador é escrito em Seed e se auto-hospeda a partir de um pequeno
estágio-0 em C. Os alvos são ELF estático x86-64 Linux, macOS arm64 e Windows
x86-64. A superfície é medida: 23 palavras-chave, 12 nomes de tipo e 25 builtins
seguros, acompanhados em `spec/` no repositório.

Este site também faz parte do showcase. As páginas em [Documentação](/pt-br/docs/)
são geradas a partir do Markdown canônico do repositório, o catálogo de
bibliotecas é gerado a partir do `seed-libs`, e o build roda um gate de links
internos antes de publicar um release.

## Adicione seu projeto

Um projeto entra aqui quando:

1. é escrito em Seed e compila com um toolchain publicado;
2. usa o `seed-libs` em vez de vendorizar uma cópia privada;
3. não adiciona um nome a `spec/surface.txt` ou `spec/target-abi.txt`;
4. traz um comando de build reproduzível e pelo menos um smoke test.

O repositório mantém a mesma lista em
[`SHOWCASE.md`](https://github.com/aerunti/seed-lang/blob/main/SHOWCASE.md).
Abra um pull request que adicione uma linha à tabela e uma seção curta.
