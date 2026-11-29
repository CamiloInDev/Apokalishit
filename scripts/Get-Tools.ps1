#Requires -Version 5.1
<#
    Get-Tools.ps1 — descarga e instala el toolkit de R.E.A.
    Uso:  .\scripts\Get-Tools.ps1
          .\scripts\Get-Tools.ps1 -Only ghidra,die
          .\scripts\Get-Tools.ps1 -Force          # re-descarga todo
#>
[CmdletBinding()]
param(
    [string[]]$Only,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

$Root  = Split-Path -Parent $PSScriptRoot
$Tools = Join-Path $Root 'tools'
$Dl    = Join-Path $Tools '_downloads'
$Tmp   = Join-Path $Dl '_extract'
# Ghidra/JDK no soportan rutas no-ASCII (la "ñ" del proyecto rompe classpath
# de Java y el parseo de jar:). Se instalan en una ruta ASCII y se enlazan.
$AsciiHome = Join-Path $env:USERPROFILE 'rea-tools'
New-Item -ItemType Directory -Force -Path $Tools, $Dl, $Tmp, $AsciiHome | Out-Null

# ---------------------------------------------------------------- manifiesto
$Manifest = @(
    @{
        Name = 'jdk25'
        Url  = 'https://api.adoptium.net/v3/binary/latest/25/ga/windows/x64/jdk/hotspot/normal/eclipse'
        File = 'temurin25-jdk-win-x64.zip'
        Dest = 'jdk-25'
        Ascii = $true
        Note = 'JDK 25 portable (Ghidra 12.2 exige 25+)'
    },
    @{
        Name   = 'ghidra'
        Url    = 'https://github.com/NationalSecurityAgency/ghidra/releases/download/Ghidra_12.2_build/ghidra_12.2_PUBLIC_20261016.zip'
        File   = 'ghidra_12.2_PUBLIC_20261016.zip'
        Sha256 = '2c2cd776db3c1f6a097ba418922378ac3649cadd5e844a6f5f088ae628a7be67'
        Dest   = 'ghidra_12.2_PUBLIC'
        Ascii  = $true
        Note   = 'Desensamblador/decompilador. Requiere JDK 25+'
    },
    @{
        Name = 'die'
        Url  = 'https://github.com/horsicq/DIE-engine/releases/download/4.0.0/die_win64_4.0.0.zip'
        File = 'die_win64_4.0.0.zip'
        Dest = 'DetectItEasy'
        Note = 'Detect It Easy: identifica compilador/empaquetador/protector'
    },
    @{
        Name = 'il2cppdumper'
        Url  = 'https://github.com/Perfare/Il2CppDumper/releases/download/v6.7.46/Il2CppDumper-win-v6.7.46.zip'
        File = 'Il2CppDumper-win-v6.7.46.zip'
        Dest = 'Il2CppDumper'
        Note = 'Unity IL2CPP: recupera metadata + tipos .NET'
    },
    @{
        Name = 'x64dbg'
        Url  = 'https://github.com/x64dbg/x64dbg/releases/download/2026.05.27/snapshot_2026-05-27_12-11.zip'
        File = 'x64dbg_snapshot_2026-05-27.zip'
        Dest = 'x64dbg'
        Note = 'Depurador dinámico x32/x64'
    },
    @{
        Name = 'assetripper'
        Url  = 'https://github.com/AssetRipper/AssetRipper/releases/download/2.0.0/AssetRipper_win_x64.zip'
        File = 'AssetRipper_win_x64.zip'
        Dest = 'AssetRipper'
        Note = 'Unity: exporta assets y estructura a un proyecto legible'
    },
    @{
        Name = 'fmodel'
        Url  = 'https://github.com/4sval/FModel/releases/download/nov-2026/FModel.zip'
        File = 'FModel.zip'
        Dest = 'FModel'
        Note = 'Unreal Engine: navega .pak/.utoc y exporta assets'
    },
    @{
        Name = 'cutter'
        Url  = 'https://github.com/rizinorg/cutter/releases/download/v2.5.0/Cutter-v2.5.0-Windows-x86_64.zip'
        File = 'Cutter-v2.5.0-Windows-x86_64.zip'
        Dest = 'Cutter'
        Note = 'GUI de Rizin (alternativa ligera a Ghidra)'
    },
    @{
        Name = 'floss'
        Url  = 'https://github.com/mandiant/flare-floss/releases/download/v3.2.0/floss-v3.2.0-windows.zip'
        File = 'floss-v3.2.0-windows.zip'
        Dest = 'FLOSS'
        Note = 'Extrae strings ofuscados (decodifica en emulación)'
    }
)

function Write-Step($msg) { Write-Host "`n=== $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "  [ok] $msg" -ForegroundColor Green }
function Write-Warn2($msg){ Write-Host "  [!]  $msg" -ForegroundColor Yellow }

function Expand-ArchiveLike {
    param($ZipPath, $Destination)
    $stage = Join-Path $Tmp ([IO.Path]::GetFileNameWithoutExtension($ZipPath) + '_x')
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    Expand-Archive -LiteralPath $ZipPath -DestinationPath $stage -Force

    $topDirs  = @(Get-ChildItem $stage -Directory)
    $topFiles = @(Get-ChildItem $stage -File)
    $source   = if ($topDirs.Count -eq 1 -and $topFiles.Count -eq 0) { $topDirs[0].FullName } else { $stage }

    if (Test-Path $Destination) { Remove-Item $Destination -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Split-Path $Destination) | Out-Null
    Move-Item -LiteralPath $source -Destination $Destination
    if ($source -eq $stage) { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
}

$selected = $Manifest | Where-Object { -not $Only -or $Only -contains $_.Name }
if (-not $selected) { throw "Ninguna herramienta coincide con: $($Only -join ', ')" }

$failures = @()
foreach ($t in $selected) {
    Write-Step "$($t.Name) — $($t.Note)"
    $zip = Join-Path $Dl $t.File

    if ((Test-Path $zip) -and -not $Force) {
        Write-Ok "ya descargado: $($t.File)"
    } else {
        Write-Host "  bajando $($t.File) ..."
        $sw = [Diagnostics.Stopwatch]::StartNew()
        & curl.exe -L --fail --retry 3 --retry-delay 2 --silent --show-error -o $zip $t.Url
        if ($LASTEXITCODE -ne 0) { $failures += $t.Name; Write-Warn2 "falló la descarga"; continue }
        $sw.Stop()
        Write-Ok ("{0:N1} MB en {1:N0}s" -f ((Get-Item $zip).Length / 1MB), $sw.Elapsed.TotalSeconds)
    }

    if ($t.Sha256) {
        $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
        if ($hash -ne $t.Sha256.ToLower()) {
            $failures += $t.Name
            Write-Warn2 "SHA-256 no coincide (posible descarga corrupta). HASH=$hash"
            continue
        }
        Write-Ok 'SHA-256 verificado'
    }

    $linkPath = Join-Path $Tools $t.Dest
    $dest = if ($t.Ascii) { Join-Path $AsciiHome $t.Dest } else { $linkPath }
    if ((Test-Path $linkPath) -and -not $Force) {
        Write-Ok "ya instalado: $dest"
        continue
    }

    try {
        Expand-ArchiveLike -ZipPath $zip -Destination $dest
        if ($t.Ascii) {
            # enlace dentro del proyecto -> instalacion real en ruta ASCII
            if (Test-Path $linkPath) { [IO.Directory]::Delete($linkPath) }
            New-Item -ItemType Junction -Path $linkPath -Target $dest | Out-Null
        }
        Write-Ok "instalado: $dest"
    } catch {
        $failures += $t.Name
        Write-Warn2 "error al extraer: $($_.Exception.Message)"
    }
}

# ------------------------------------------------------------------ resumen
Write-Step 'Verificación'
$checks = @{
    'JDK 25'        = 'jdk-25\bin\java.exe'
    'Ghidra'        = 'ghidra_12.2_PUBLIC\ghidraRun.bat'
    'DIE (CLI)'     = 'DetectItEasy\diec.exe'
    'Il2CppDumper'  = 'Il2CppDumper\Il2CppDumper.exe'
    'x64dbg'        = 'x64dbg\release\x64\x64dbg.exe'
    'AssetRipper'   = 'AssetRipper\AssetRipper.GUI.Free.exe'
    'FModel'        = 'FModel\FModel.exe'
    'Cutter'        = 'Cutter\cutter.exe'
    'FLOSS'         = 'FLOSS\floss.exe'
}
foreach ($k in $checks.Keys) {
    $p = Join-Path $Tools $checks[$k]
    if (Test-Path $p) { Write-Ok "$k" } else { Write-Warn2 "$k — no encontrado ($($checks[$k]))" }
}

$javaHome = $env:JAVA_HOME
if (-not $javaHome -or -not (Test-Path (Join-Path $javaHome 'bin\java.exe'))) {
    $portable = Join-Path $AsciiHome 'jdk-25'
    if (-not (Test-Path (Join-Path $portable 'bin\java.exe'))) { $portable = Join-Path $Tools 'jdk-25' }
    if (Test-Path (Join-Path $portable 'bin\java.exe')) { $javaHome = $portable }
}
if (-not $javaHome -or -not (Test-Path (Join-Path $javaHome 'bin\java.exe'))) {
    $jdk = Get-ChildItem 'C:\Program Files\Microsoft\jdk-*' -Directory -ErrorAction SilentlyContinue |
           Where-Object { $_.Name -match '^jdk-(\d+)' -and [int]$Matches[1] -ge 25 } |
           Sort-Object Name -Descending | Select-Object -First 1
    if ($jdk) { $javaHome = $jdk.FullName }
}
if ($javaHome) { Write-Ok "JDK: $javaHome" } else { Write-Warn2 'JDK no encontrado — Ghidra no arrancará (winget install Microsoft.OpenJDK.25)' }

if ($failures.Count) {
    Write-Host "`nFallaron: $($failures -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "`nToolkit listo. Siguiente: re env" -ForegroundColor Green
