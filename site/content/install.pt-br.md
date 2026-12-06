---
title: "Instalar o Seed"
description: "Baixe o release alpha atual ou construa o compilador a partir do código-fonte."
weight: 10
---

O Seed é distribuído como um arquivo portátil do toolchain para Linux x86-64 e
Windows x86-64. O arquivo contém o compilador, o wrapper `seed`, o interpretador
de estágio-0, a documentação, os exemplos e a especificação. **Não é preciso um
compilador C para usar um release.**

O release atual é **0.1.4-alpha**. Downloads e checksums estão na
[página de releases](/pt-br/releases/) e no
[GitHub](https://github.com/aerunti/seed-lang/releases).

## Linux x86-64

```sh
curl -LO https://seed-lang.com/downloads/latest/seed-0.1.4-alpha-linux-x86_64.tar.gz
curl -LO https://seed-lang.com/downloads/latest/SHA256SUMS
sha256sum -c SHA256SUMS
tar xzf seed-0.1.4-alpha-linux-x86_64.tar.gz
export PATH="$PWD/bin:$PATH"
seed --version
```

Crie `hello.sd`:

```sd
fn main() {
  print("hello, world");
}
```

```sh
seed hello.sd -o hello
./hello
```

## Windows x86-64

Use **PowerShell 7**. O release não precisa de MinGW nem Git Bash.

```powershell
$zip = "seed-0.1.4-alpha-windows-x86_64.zip"
Invoke-WebRequest "https://seed-lang.com/downloads/latest/$zip" -OutFile $zip
Expand-Archive $zip -DestinationPath "$env:LOCALAPPDATA\Programs\Seed"
$env:PATH = "$env:LOCALAPPDATA\Programs\Seed\bin;$env:PATH"
seed --version
```

```powershell
seed .\hello.sd -o .\hello.exe
.\hello.exe
```

Consulte o [início rápido no Windows](/pt-br/docs/windows/) para
solução de problemas, o caminho com MinGW, projetos e vendorização de
bibliotecas.

## Construir a partir do código-fonte

Linux e macOS:

```sh
make -C bootstrap seed0
make install PREFIX="$HOME/.local"
export PATH="$HOME/.local/bin:$PATH"
seed --version
```

Windows (PowerShell 7):

```powershell
winget install --id BrechtSanders.WinLibs.POSIX.UCRT --exact
# adicione o diretório mingw64\bin indicado pelo winget ao PATH
pwsh -NoProfile -File .\tools\seedbuild.ps1 build .\compiler\seedc.sd --out .\.build\seedc.exe
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
```

As instruções completas de Windows estão em
[`docs/WINDOWS.md`](https://github.com/aerunti/seed-lang/blob/main/docs/WINDOWS.md).

## Verificar um download

Cada release registra um SHA-256 para cada arquivo em `SHA256SUMS` e
`release.json`. Verifique antes de executar:

```sh
sha256sum -c SHA256SUMS
```

```powershell
Get-FileHash .\seed-0.1.4-alpha-windows-x86_64.zip -Algorithm SHA256
```

Os artefatos alpha são **não assinados**; o SmartScreen do Windows pode avisar e
uma instalação para toda a máquina é recusada até que um certificado confiável
seja configurado. Veja [assinatura de código](/pt-br/signing/).

## Atualizar e desinstalar

Substitua o diretório extraído pelo novo arquivo; o toolchain é autocontido e
não escreve fora do prefixo e dos diretórios do projeto. Para desinstalar,
remova o diretório extraído e sua entrada em `PATH`. Os projetos mantêm seu
próprio `seed.toml`, `seed.lock` e artefatos de build.
