# game.ps1 — abre Godot, corre la arena o los tests headless.
#
#   re game            -> editor de Godot
#   re game -Play      -> jugar la arena (ESC para salir)
#   re game -Test      -> test headless de la maquina de combate (exit code)
#
# No toca nada del proyecto: solo lanza el ejecutable de %USERPROFILE%\rea-tools.

[CmdletBinding()]
param(
    [switch]$Play,
    [switch]$Test
)

$ErrorActionPreference = 'Stop'
$Root   = Split-Path -Parent $PSScriptRoot
$Game   = Join-Path $Root 'game'
$Godot  = Join-Path $env:USERPROFILE 'rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe'
$Editor = Join-Path $env:USERPROFILE 'rea-tools\godot\Godot_v4.7.2-stable_win64.exe'

if (-not (Test-Path $Godot)) {
    throw "Falta Godot. Ejecuta: .\re.cmd get-tools"
}

if ($Test) {
    & $Godot --headless --path $Game -s scripts/test_combat.gd
    exit $LASTEXITCODE
}

if ($Play) {
    if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
    Start-Process -FilePath $Editor -ArgumentList "--path", "`"$Game`""
    return
}

if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
Start-Process -FilePath $Editor -ArgumentList "--editor", "--path", "`"$Game`""
Write-Host "Godot editor abierto en: $Game"
