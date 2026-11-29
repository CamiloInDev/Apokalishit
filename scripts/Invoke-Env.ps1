# Invoke-Env.ps1 — activa el entorno del proyecto en la sesión actual.
#
#   . .\scripts\Invoke-Env.ps1
#
# (el punto inicial es importante: hay que "dot-source", no ejecutar)

$Root  = Split-Path -Parent $PSScriptRoot
$Tools = Join-Path $Root 'tools'

# --- JDK (Ghidra 12.2 exige Java 25+) ----------------------------------------
$AsciiHome = Join-Path $env:USERPROFILE 'rea-tools'
$portableJdk = Join-Path $AsciiHome 'jdk-25'
if (-not (Test-Path (Join-Path $portableJdk 'bin\java.exe'))) { $portableJdk = Join-Path $Tools 'jdk-25' }
if (Test-Path (Join-Path $portableJdk 'bin\java.exe')) {
    $env:JAVA_HOME = $portableJdk
}
elseif (-not $env:JAVA_HOME -or -not (Test-Path (Join-Path $env:JAVA_HOME 'bin\java.exe'))) {
    $jdk = Get-ChildItem 'C:\Program Files\Microsoft\jdk-*' -Directory -ErrorAction SilentlyContinue |
           Where-Object { $_.Name -match '^jdk-(\d+)' -and [int]$Matches[1] -ge 25 } |
           Sort-Object Name -Descending | Select-Object -First 1
    if ($jdk) { $env:JAVA_HOME = $jdk.FullName }
}

# --- PATH con las herramientas ------------------------------------------------
$paths = @(
    (Join-Path $Tools 'DetectItEasy'),
    (Join-Path $Tools 'Il2CppDumper'),
    (Join-Path $Tools 'FLOSS'),
    (Join-Path $Tools 'Cutter'),
    (Join-Path $Tools 'x64dbg\release\x64'),
    (Join-Path $Tools 'x64dbg\release\x32')
) | Where-Object { Test-Path $_ }

foreach ($p in $paths) {
    if (($env:Path -split ';') -notcontains $p) { $env:Path = "$p;$env:Path" }
}

# --- venv ---------------------------------------------------------------------
$venv = Join-Path $Root '.venv\Scripts\Activate.ps1'
if (Test-Path $venv) { . $venv } else { Write-Host "  [!] Sin .venv: python -m venv .venv" -ForegroundColor Yellow }

# --- variables útiles ---------------------------------------------------------
$env:RE_ROOT  = $Root
$env:RE_TOOLS = $Tools
$env:GHIDRA_HOME = Join-Path $AsciiHome 'ghidra_12.2_PUBLIC'
if (-not (Test-Path (Join-Path $env:GHIDRA_HOME 'ghidraRun.bat'))) {
    $env:GHIDRA_HOME = Join-Path $Tools 'ghidra_12.2_PUBLIC'
}
if (Test-Path (Join-Path $env:GHIDRA_HOME 'support')) {
    $env:Path = "$env:Path;$(Join-Path $env:GHIDRA_HOME 'support')"
}

Write-Host "RE_ROOT  = $Root"
Write-Host "RE_TOOLS = $Tools"
Write-Host "JAVA_HOME= $env:JAVA_HOME"
Write-Host ("python   = " + (Get-Command python -ErrorAction SilentlyContinue).Source)
