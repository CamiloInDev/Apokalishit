# blender.ps1 — abre Blender para el M0 (personaje low-poly).
#
#   re blender            -> abre Blender (proyecto m0.blend si existe)
#   re blender -File X    -> abre un .blend concreto
#
# Al abrir: viewport -> N -> pestaña "MCP for Blender" -> Connect to Claude.
# El servidor escucha en localhost:9876 y es lo que usa el MCP `blender`.

[CmdletBinding()]
param([string]$File)

$ErrorActionPreference = 'Stop'
$Root   = Split-Path -Parent $PSScriptRoot
$Blender = Join-Path $env:USERPROFILE 'rea-tools\blender\blender.exe'

if (-not (Test-Path $Blender)) {
    throw "Falta Blender en $Blender. Instalar en rea-tools (ver docs/03-retomar.md)."
}

$project = Join-Path $Root 'blender\m0.blend'
$target = if ($File) { $File } elseif (Test-Path $project) { $project } else { $null }

if ($target) {
    Start-Process -FilePath $Blender -ArgumentList "`"$target`""
    Write-Host "Blender abierto con: $target"
} else {
    Start-Process -FilePath $Blender
    Write-Host "Blender abierto (sin proyecto). Guarda como blender\m0.blend."
}

Write-Host "MCP: viewport -> N -> 'MCP for Blender' -> Connect to Claude (localhost:9876)."
