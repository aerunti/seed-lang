---
title: "Windows x86-64"
description: "Instale o release do Seed ou construa a partir do código-fonte no Windows com PowerShell 7."
weight: 10
---

Windows x86-64 é um **subconjunto suportado (beta)**. Use PowerShell 7; o
release não precisa de MinGW, Git Bash ou MSYS2. A página canônica completa é
[`docs/WINDOWS.md`](https://github.com/aerunti/seed-lang/blob/main/docs/WINDOWS.md).

## Instalar pelo release

```powershell
$zip = "seed-0.1.3-alpha-windows-x86_64.zip"
Invoke-WebRequest "https://seed-lang.com/downloads/latest/$zip" -OutFile $zip
Expand-Archive $zip -DestinationPath "$env:LOCALAPPDATA\Programs\Seed"
$env:PATH = "$env:LOCALAPPDATA\Programs\Seed\bin;$env:PATH"
seed --version
```

O arquivo contém o compilador; **não é preciso um compilador C**.

## Olá, mundo

```sd
fn main() {
  print("hello, world");
}
```

```powershell
seed .\hello.sd -o .\hello.exe
.\hello.exe
```

Sem `-o`, o wrapper grava o binário ao lado do fonte; `seed
.\examples\01_hello.sd` escreve `examples\01_hello.exe`.

## Construir a partir do código-fonte

```powershell
winget install --id BrechtSanders.WinLibs.POSIX.UCRT --exact
# coloque o diretório mingw64\bin indicado pelo winget no PATH
gcc --version
pwsh -NoProfile -File .\tools\seedbuild.ps1 build .\compiler\seedc.sd --out .\.build\seedc.exe
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
```

## Projetos

```powershell
seed new hello-project
cd hello-project
seed check
seed build
seed run
seed test
```

`seed build` grava `build\<name>.exe`. O projeto tem `seed.toml`, `seed.lock`,
`src/main.sd` e `tests/smoke.sd`.

## Bibliotecas

Um arquivo único pode importar um checkout irmão:

```sd
import "../seed-libs/text/src/text.sd";
```

Um projeto mantém imports dentro do projeto. Vendorize o pacote em `src/deps`:

```powershell
mkdir src\deps -Force
Copy-Item -Recurse ..\seed-libs\text src\deps\text
```

```toml
[dependencies]
text = "src/deps/text"
```

```sd
import "deps/text/src/text.sd";
```

Depois `seed pkg resolve`, `seed pkg install` e `seed build`.

## Problemas comuns

- **Erro de execution policy no PowerShell 5.1**: use `seed.cmd`, não `seed`
  puro. O shell suportado é o PowerShell 7.
- **`gcc` não encontrado ao construir do fonte**: rode `where.exe gcc` e
  adicione `mingw64\bin` do pacote do winget ao `PATH`.
- **Instalação para toda a máquina recusada**: o setup precisa de assinatura
  Authenticode confiável; veja [assinatura](/pt-br/signing/). A instalação por
  usuário é permitida.
- **BOM UTF-8**: os builds atuais ignoram um BOM no início do arquivo; versões
  antigas do compilador podem responder `line 1: expected 'fn'`.
