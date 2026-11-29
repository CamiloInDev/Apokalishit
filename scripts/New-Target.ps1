# New-Target.ps1 — crea el workspace de análisis de un juego.
#
#   .\scripts\New-Target.ps1 -Name "MiJuego" -GamePath "C:\...\steamapps\common\MiJuego"
#
# No copia binarios del juego: solo registra la ruta en meta.json.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Name,
    [string]$GamePath
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$slug = ($Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
if (-not $slug) { throw "Nombre inválido: $Name" }

$target = Join-Path $Root "re\$slug"
if (Test-Path $target) { throw "Ya existe: $target" }

New-Item -ItemType Directory -Force -Path $target | Out-Null
Copy-Item -Path (Join-Path $Root 're\_template\*') -Destination $target -Recurse -Force

# carpetas de trabajo (vacías, locales)
'binarios', 'dumps', 'decomp', 'memory', 'exports', 'notes' | ForEach-Object {
    New-Item -ItemType Directory -Force -Path (Join-Path $target $_) | Out-Null
}

$meta = [ordered]@{
    name      = $Name
    slug      = $slug
    created   = (Get-Date).ToString('s')
    game_path = $GamePath
    copy_of_game = $false
}
$meta | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $target 'meta.json') -Encoding UTF8

# ficha base de mecánicas
$plantilla = Join-Path $Root 'docs\plantilla-mecanicas.md'
if (Test-Path $plantilla) {
    Copy-Item $plantilla (Join-Path $target 'MECANICAS.md')
}

Write-Host "Workspace creado: re\$slug" -ForegroundColor Green
Write-Host "  binarios/   -> apuntar aqui (o dejar la ruta del juego en meta.json)"
Write-Host "  dumps/      -> salida de Il2CppDumper / FModel / etc."
Write-Host "  decomp/     -> proyectos Ghidra y pseudocodigo"
Write-Host "  memory/     -> volcados y valores medidos en vivo"
Write-Host "  notes/      -> observaciones por sesion"
Write-Host "  MECANICAS.md-> la ficha que se lleva al final"
Write-Host "`nSiguiente: re detect `"$GamePath`""
