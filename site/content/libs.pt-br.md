---
title: "Bibliotecas"
description: "Os pacotes do seed-libs e como usar um deles em um projeto."
weight: 30
---

As bibliotecas ficam em um repositório MIT separado,
[`seed-libs`](https://github.com/aerunti/seed-libs). São código Seed comum: um
arquivo autocontido por pacote, cada função prefixada, com testes e um contrato
de plataforma.

{{< libs-catalog >}}

## Usar um pacote em um arquivo único

Um build de arquivo único resolve imports relativos ao arquivo, então um
checkout irmão funciona:

```sd
import "../seed-libs/text/src/text.sd";

fn main() {
  let lines = text_lines("a\nb\n");
  print(len(lines));
}
```

## Usar um pacote em um projeto

Um projeto `seed build` mantém imports dentro do projeto. Vendorize o pacote em
`src/deps` e declare no `seed.toml`:

```sh
mkdir -p src/deps
cp -R ../seed-libs/text src/deps/text
```

```toml
[dependencies]
text = "src/deps/text"
```

```sd
import "deps/text/src/text.sd";

fn main() {
  print(text_trim("  hello  "));
}
```

Depois:

```sh
seed pkg resolve
seed pkg install
seed build
seed run
```

Ainda não há registro, `seed pkg add` nem resolvedor de versões; o lockfile
registra o caminho local e os hashes. Veja
[TOOLS.md](https://github.com/aerunti/seed-lang/blob/main/docs/TOOLS.md#dependencies).

## Plataformas

A matriz acima vem de `seed-libs/catalog.json` e dos `seed.toml` de cada pacote.
Um pacote só aparece em uma plataforma quando faz parte da suíte testada nela;
as notas de opt-in no Windows e de Linux-only estão na tabela.
