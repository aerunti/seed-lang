#!/usr/bin/env pwsh
# seed_pack.ps1 -- build a Windows distribution for a Seed app.
#
#   pwsh -NoProfile -File tools/seed_pack.ps1 -Project DIR [-Out DIR]
#        [-Name NAME] [-Version VER] [-Publisher NAME]
#        [-Exe APP.exe] [-Libs a.dll,b.dll] [-Icon app.ico]
#        [-Installer] [-Iscc PATH]
#
# Output:
#   OUT/NAME-VERSION-x86_64-windows/          payload (app-local DLLs)
#   OUT/NAME-VERSION-x86_64-windows.zip       portable ZIP
#   OUT/NAME-VERSION-setup.exe                when -Installer and Inno Setup exists
#   OUT/NAME.iss                              the generated Inno Setup script
#
# The installer is a standard Windows wizard: folder page, "install for all
# users / only for me" choice, Start Menu shortcut, optional PATH entry and an
# uninstaller registered in Programs and Features.

[CmdletBinding()]
param(
    [string]$Project = '',
    [string]$Out = '',
    [string]$Name = '',
    [string]$Version = '',
    [string]$Publisher = 'Seed',
    [string]$Exe = '',
    [string[]]$Libs = @(),
    [string]$Icon = '',
    [switch]$Installer,
    [string]$Iscc = '',
    [string]$Seedc = '',
    [switch]$Sign,
    [string]$CertificateThumbprint = '',
    [string]$TimestampServer = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot

function Fail([string]$message) {
    [Console]::Error.WriteLine("seed pack: $message")
    exit 1
}

function Get-SigningCertificate([string]$Thumbprint) {
    if (-not [string]::IsNullOrWhiteSpace($Thumbprint)) {
        $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$Thumbprint" -ErrorAction SilentlyContinue
        if ($null -eq $cert) { Fail "signing certificate not found: $Thumbprint" }
        if (-not $cert.HasPrivateKey) { Fail 'the signing certificate has no private key' }
        return $cert
    }
    $cert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert -ErrorAction SilentlyContinue |
        Where-Object { $_.HasPrivateKey } | Select-Object -First 1
    if ($null -eq $cert) {
        Fail 'no code-signing certificate in Cert:\CurrentUser\My; pass -CertificateThumbprint'
    }
    return $cert
}

function Invoke-SignFile([string]$Path, $Certificate, [string]$Timestamp) {
    $parameters = @{ FilePath = $Path; Certificate = $Certificate; HashAlgorithm = 'SHA256' }
    if (-not [string]::IsNullOrWhiteSpace($Timestamp)) { $parameters.TimestampServer = $Timestamp }
    $sig = Set-AuthenticodeSignature @parameters
    if ($null -eq $sig.SignerCertificate) { Fail "signing failed: $Path" }
    if ($sig.SignerCertificate.Thumbprint -ne $Certificate.Thumbprint) {
        Fail "unexpected signer on $Path"
    }
    Write-Host "seed pack: signed $Path"
}

function Read-PackageField([string]$text, [string]$field) {
    $m = [regex]::Match($text, "(?ms)^\[package\].*?^[ \t]*$field[ \t]*=[ \t]*`"([^`"]+)`"")
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

if ([string]::IsNullOrWhiteSpace($Project) -and [string]::IsNullOrWhiteSpace($Exe)) {
    Fail 'pass -Project DIR or -Exe APP.exe'
}

$ProjectPath = $null
if (-not [string]::IsNullOrWhiteSpace($Project)) {
    $ProjectPath = (Resolve-Path -LiteralPath $Project).Path
    $tomlPath = Join-Path $ProjectPath 'seed.toml'
    if (-not (Test-Path -LiteralPath $tomlPath -PathType Leaf)) { Fail "no seed.toml in $ProjectPath" }
    $toml = Get-Content -LiteralPath $tomlPath -Raw
    if ([string]::IsNullOrWhiteSpace($Name)) { $Name = Read-PackageField $toml 'name' }
    if ([string]::IsNullOrWhiteSpace($Version)) { $Version = Read-PackageField $toml 'version' }
}
if ([string]::IsNullOrWhiteSpace($Name)) { Fail 'no package name (seed.toml or -Name)' }
if ([string]::IsNullOrWhiteSpace($Version)) { $Version = '0.0.0' }
if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { Fail "invalid package name: $Name" }

if ([string]::IsNullOrWhiteSpace($Out)) {
    $Out = if ($ProjectPath) { Join-Path $ProjectPath 'dist' } else { Join-Path (Get-Location) 'dist' }
}
$Out = [System.IO.Path]::GetFullPath($Out)
[void][System.IO.Directory]::CreateDirectory($Out)
$PayloadName = "$Name-$Version-x86_64-windows"
$Payload = Join-Path $Out $PayloadName

if (Test-Path -LiteralPath $Payload) { Remove-Item -LiteralPath $Payload -Recurse -Force }
[void][System.IO.Directory]::CreateDirectory($Payload)

# Build the app unless a prebuilt binary was supplied.
if ([string]::IsNullOrWhiteSpace($Exe)) {
    & (Join-Path $PSScriptRoot 'seed_project.ps1') build $ProjectPath
    if ($LASTEXITCODE -ne 0 -and $null -ne $LASTEXITCODE) { Fail "project build failed (exit $LASTEXITCODE)" }
    $Exe = Join-Path $ProjectPath "build/$Name.exe"
}
$Exe = (Resolve-Path -LiteralPath $Exe).Path
$AppLeaf = "$Name.exe"
Copy-Item -LiteralPath $Exe -Destination (Join-Path $Payload $AppLeaf) -Force

foreach ($lib in $Libs) {
    if ([string]::IsNullOrWhiteSpace($lib)) { continue }
    $resolved = (Resolve-Path -LiteralPath $lib).Path
    Copy-Item -LiteralPath $resolved -Destination (Join-Path $Payload (Split-Path -Leaf $resolved)) -Force
}
if ($ProjectPath) {
    foreach ($extra in @('LICENSE', 'LICENSE.txt', 'THIRD-PARTY-NOTICES', 'THIRD-PARTY-NOTICES.txt', 'README.md')) {
        $p = Join-Path $ProjectPath $extra
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Copy-Item -LiteralPath $p -Destination (Join-Path $Payload $extra) -Force
        }
    }
}

# The packaged app must need exactly the libraries that ship with it. The
# compiler reads the image's NEEDED/import names and each library's embedded
# identity (`.seed` soname, LC_ID_DYLIB or PE export name).
$shippedLibs = @(Get-ChildItem -LiteralPath $Payload -Filter '*.dll' -File -ErrorAction SilentlyContinue)
$shippedLibs += @(Get-ChildItem -LiteralPath $Payload -Filter '*.so' -File -ErrorAction SilentlyContinue)
$shippedLibs += @(Get-ChildItem -LiteralPath $Payload -Filter '*.dylib' -File -ErrorAction SilentlyContinue)
if ($shippedLibs.Count -gt 0) {
    if ([string]::IsNullOrWhiteSpace($Seedc)) {
        if ($env:SEEDC_BIN) { $Seedc = $env:SEEDC_BIN }
        else { $Seedc = Join-Path $Root '.build/seedc.exe' }
    }
    if (Test-Path -LiteralPath $Seedc -PathType Leaf) {
        $libList = Join-Path $Out '.libs.txt'
        [System.IO.File]::WriteAllText($libList,
            (($shippedLibs | ForEach-Object { $_.FullName }) -join "`n") + "`n")
        & $Seedc '--lib-check' (Join-Path $Payload $AppLeaf) "@$libList"
        Remove-Item -LiteralPath $libList -Force -ErrorAction SilentlyContinue
        if ($LASTEXITCODE -ne 0) { Fail 'the library ABI check failed' }
    }
    else {
        Write-Warning 'seed pack: seedc not found; the library ABI check was skipped'
    }
}

# A versioned DLL is a private side-by-side assembly: the application manifest
# declares a dependency on Seed.libNAME-MAJOR.dll, and this is the assembly
# manifest the loader resolves in the application directory.
foreach ($lib in $shippedLibs) {
    if ($lib.Name -match '^(.+)-(\d+)\.dll$') {
        $asm = "Seed.$($lib.Name)"
        $ver = "$($Matches[2]).0.0.0"
        $assemblyManifest = @"
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity type="win32" name="$asm" version="$ver" processorArchitecture="amd64"/>
  <file name="$($lib.Name)"/>
</assembly>
"@
        [System.IO.File]::WriteAllText((Join-Path $Payload "$asm.manifest"), $assemblyManifest)
    }
}

# Record each shipped library's embedded identity in the manifest.
$libraries = @()
if ($shippedLibs.Count -gt 0 -and (Test-Path -LiteralPath $Seedc -PathType Leaf)) {
    foreach ($lib in $shippedLibs) {
        $infoFile = Join-Path $Out ('.' + $lib.Name + '.libinfo')
        & $Seedc '--lib-info' $lib.FullName $infoFile
        if ($LASTEXITCODE -ne 0) { Fail "lib-info failed for $($lib.Name)" }
        $kv = @{}
        foreach ($line in Get-Content -LiteralPath $infoFile) {
            $eq = $line.IndexOf('=')
            if ($eq -gt 0) { $kv[$line.Substring(0, $eq)] = $line.Substring($eq + 1) }
        }
        Remove-Item -LiteralPath $infoFile -Force -ErrorAction SilentlyContinue
        $libraries += [ordered]@{
            file = $lib.Name
            name = $kv['name']
            version = $kv['version']
            abi = $kv['abi']
            target = $kv['target']
        }
    }
}

# Icon first: it is part of the payload and must be hashed and zipped.
$iconLine = ''
if (-not [string]::IsNullOrWhiteSpace($Icon)) {
    $resolvedIcon = (Resolve-Path -LiteralPath $Icon).Path
    Copy-Item -LiteralPath $resolvedIcon -Destination (Join-Path $Payload (Split-Path -Leaf $resolvedIcon)) -Force
    $iconLine = "SetupIconFile=$resolvedIcon"
}

# Sign the payload before hashing/zipping: the manifest records signed bytes.
$signCert = $null
if ($Sign) {
    $signCert = Get-SigningCertificate $CertificateThumbprint
    foreach ($file in (Get-ChildItem -LiteralPath $Payload -File |
                       Where-Object { $_.Extension -in @('.exe', '.dll') })) {
        Invoke-SignFile $file.FullName $signCert $TimestampServer
    }
}

$files = [ordered]@{}
Get-ChildItem -LiteralPath $Payload -File | Sort-Object Name | ForEach-Object {
    $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $files[$_.Name] = "sha256:$hash"
}
$manifest = [ordered]@{
    schema = 1
    name = $Name
    version = $Version
    target = 'x86_64-windows'
    abi = 'seed-abi-1'
    files = $files
    libraries = $libraries
}
$manifestPath = Join-Path $Payload 'manifest.json'
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding utf8NoBOM

$zipPath = Join-Path $Out "$PayloadName.zip"
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Compress-Archive -Path (Join-Path $Payload '*') -DestinationPath $zipPath -Force

# Stable AppId: Programs and Features shows one entry across upgrades.
$sha = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Name.ToLowerInvariant()))
$guidBytes = [byte[]]::new(16)
[Array]::Copy($sha, $guidBytes, 16)
$guidBytes[7] = ($guidBytes[7] -band 0x0f) -bor 0x50
$guidBytes[8] = ($guidBytes[8] -band 0x3f) -bor 0x80
$appId = ([guid]::new($guidBytes)).ToString()

$issPath = Join-Path $Out "$Name.iss"
$payloadEscaped = $Payload
$outEscaped = $Out
$iss = @"
; Generated by seed pack. Do not edit; regenerate instead.
[Setup]
AppId={{$appId}
AppName=$Name
AppVersion=$Version
AppVerName=$Name $Version
AppPublisher=$Publisher
DefaultDirName={autopf}\$Name
DefaultGroupName=$Name
AllowNoIcons=yes
DisableDirPage=no
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=$outEscaped
OutputBaseFilename=$Name-$Version-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
UninstallDisplayName=$Name
UninstallDisplayIcon={app}\$AppLeaf
CreateUninstallRegKey=yes
$iconLine

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"
Name: "addtopath"; Description: "Add $Name to PATH"; GroupDescription: "Other:"

[Files]
Source: "$payloadEscaped\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\$Name"; Filename: "{app}\$AppLeaf"
Name: "{group}\Uninstall $Name"; Filename: "{uninstallexe}"
Name: "{autodesktop}\$Name"; Filename: "{app}\$AppLeaf"; Tasks: desktopicon

[Registry]
Root: HKA; Subkey: "Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{olddata};{app}"; Tasks: addtopath; Check: NeedsAddPath('{app}')

[Run]
Filename: "{app}\$AppLeaf"; Description: "Launch $Name"; Flags: nowait postinstall skipifsilent

[Code]
function NeedsAddPath(Param: string): boolean;
var
  OrigPath: string;
begin
  if not RegQueryStringValue(HKA, 'Environment', 'Path', OrigPath) then
  begin
    Result := True;
    exit;
  end;
  Result := Pos(';' + Uppercase(Param) + ';', ';' + Uppercase(OrigPath) + ';') = 0;
end;

function GetSetupSignatureState(): Integer;
var
  ResultCode: Integer;
  ScriptFile: String;
  Script: String;
begin
  Script := '`$p = ' + #39 + ExpandConstant('{srcexe}') + #39 + #13#10;
  Script := Script + '`$env:PSModulePath = Join-Path `$env:SystemRoot ' + #39 + 'system32\WindowsPowerShell\v1.0\Modules' + #39 + #13#10;
  Script := Script + '`$state = 1' + #13#10;
  Script := Script + '`$i = 0' + #13#10;
  Script := Script + 'while (`$i -lt 3) {' + #13#10;
  Script := Script + '  `$s = Get-AuthenticodeSignature -LiteralPath `$p -ErrorAction SilentlyContinue' + #13#10;
  Script := Script + '  if (`$null -ne `$s) {' + #13#10;
  Script := Script + '    if (`$s.Status -eq ' + #39 + 'Valid' + #39 + ') { exit 0 }' + #13#10;
  Script := Script + '    if (`$s.Status -eq ' + #39 + 'NotSigned' + #39 + ') { exit 2 }' + #13#10;
  Script := Script + '    if (`$s.Status -eq ' + #39 + 'HashMismatch' + #39 + ') { `$state = 1 }' + #13#10;
  Script := Script + '    elseif (`$s.SignerCertificate -ne `$null) { exit 3 }' + #13#10;
  Script := Script + '    else { `$state = 1 }' + #13#10;
  Script := Script + '  }' + #13#10;
  Script := Script + '  Start-Sleep -Milliseconds 500' + #13#10;
  Script := Script + '  `$i = `$i + 1' + #13#10;
  Script := Script + '}' + #13#10;
  Script := Script + 'exit `$state' + #13#10;
  ScriptFile := ExpandConstant('{%TEMP}\seed-verify-' + ExtractFileName(ExpandConstant('{srcexe}')) + '.ps1');
  if not SaveStringToFile(ScriptFile, Script, False) then
  begin
    Result := 1;
    exit;
  end;
  if not Exec('powershell.exe',
      '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + ScriptFile + '"',
      '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
  begin
    DeleteFile(ScriptFile);
    Result := 1;
    exit;
  end;
  DeleteFile(ScriptFile);
  Result := ResultCode;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  State: Integer;
begin
  State := GetSetupSignatureState();
  if State = 1 then
  begin
    Result := 'The installer is damaged or its signature is invalid. Download it again.';
    exit;
  end;
  if IsAdminInstallMode() and (State <> 0) then
  begin
    Result := 'A machine-wide install requires a valid, trusted signature.';
    exit;
  end;
  Result := '';
end;
"@
Set-Content -LiteralPath $issPath -Value $iss -Encoding utf8NoBOM

$setupPath = $null
if ($Installer) {
    if ([string]::IsNullOrWhiteSpace($Iscc)) {
        $local = Join-Path $env:LOCALAPPDATA 'Programs/Inno Setup 6/ISCC.exe'
        if (Test-Path -LiteralPath $local) { $Iscc = $local }
        elseif (Test-Path -LiteralPath 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe') { $Iscc = 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe' }
        elseif (Test-Path -LiteralPath 'C:\Program Files\Inno Setup 6\ISCC.exe') { $Iscc = 'C:\Program Files\Inno Setup 6\ISCC.exe' }
    }
    if ([string]::IsNullOrWhiteSpace($Iscc) -or -not (Test-Path -LiteralPath $Iscc -PathType Leaf)) {
        Fail 'Inno Setup (ISCC.exe) not found; install it or pass -Iscc PATH'
    }
    & $Iscc '/Qp' $issPath
    if ($LASTEXITCODE -ne 0) { Fail "ISCC failed (exit $LASTEXITCODE)" }
    $setupPath = Join-Path $Out "$Name-$Version-setup.exe"
    if (-not (Test-Path -LiteralPath $setupPath -PathType Leaf)) { Fail "the installer was not written: $setupPath" }
    if ($Sign) { Invoke-SignFile $setupPath $signCert $TimestampServer }
}

Write-Host "seed pack: payload $Payload"
Write-Host "seed pack: zip     $zipPath"
Write-Host "seed pack: script  $issPath"
if ($setupPath) { Write-Host "seed pack: setup   $setupPath" }
exit 0
