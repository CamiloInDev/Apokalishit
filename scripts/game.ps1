# game.ps1 — abre Godot, corre la arena o los tests headless.
#
#   re game            -> editor de Godot
#   re game -Play      -> jugar la arena (ESC para salir)
#   re game -Play -Model -> arena con el modelo low-poly propio (.glb)
#   re game -Test      -> tests headless (maquina de combate + retiming + modelo)
#
# No toca nada del proyecto: solo lanza el ejecutable de %USERPROFILE%\rea-tools.

[CmdletBinding()]
param(
    [switch]$Play,
    [switch]$Test,
    [switch]$Model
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
    $failed = 0
    foreach ($suite in @('test_combat.gd', 'test_retiming.gd', 'test_model.gd', 'test_arm.gd')) {
        Write-Host "`n=== $suite ==="
        & $Godot --headless --path $Game -s "scripts/$suite"
        if ($LASTEXITCODE -ne 0) { $failed++ }
    }
    if ($failed -gt 0) { Write-Host "`n$failed suite(s) con fallos" -ForegroundColor Red }
    exit $failed
}

if ($Play) {
    if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
    if ($Model) {
        Start-Process -FilePath $Editor -ArgumentList "--path", "`"$Game`"", "scenes/arena_model.tscn"
    } else {
        Start-Process -FilePath $Editor -ArgumentList "--path", "`"$Game`""
    }
    return
}

if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
Start-Process -FilePath $Editor -ArgumentList "--editor", "--path", "`"$Game`""
Write-Host "Godot editor abierto en: $Game"
