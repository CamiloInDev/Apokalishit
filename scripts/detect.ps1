# detect.ps1 — triage rápido de un juego.
#
#   .\scripts\detect.ps1 "C:\Program Files (x86)\Steam\steamapps\common\MiJuego"
#   .\scripts\detect.ps1 .\MiJuego\juego.exe -RunDIE
#
# No modifica nada: solo lee. Devuelve motor probable + superficie de análisis.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Path,
    [switch]$RunDIE,
    [string]$OutFile
)

$ErrorActionPreference = 'Stop'

if (Test-Path -LiteralPath $Path -PathType Leaf) {
    $mainExe = Get-Item -LiteralPath $Path
    $dir     = $mainExe.DirectoryName
} else {
    $dir = (Resolve-Path -LiteralPath $Path).Path
    $mainExe = $null
}

function Section($t) { Write-Host "`n== $t" -ForegroundColor Cyan }
function Hit($t)     { Write-Host "   + $t" -ForegroundColor Green }

$lines = New-Object System.Collections.Generic.List[string]
function Emit($s) { $lines.Add($s); Write-Host $s }

Section "Directorio"
Emit "ruta: $dir"

# --------------------------------------------------------------- inventario
$files = @(Get-ChildItem -LiteralPath $dir -Recurse -Depth 4 -File -ErrorAction SilentlyContinue)
$dirs  = @(Get-ChildItem -LiteralPath $dir -Recurse -Depth 4 -Directory -ErrorAction SilentlyContinue)
$totalMB = [math]::Round((($files | Measure-Object Length -Sum).Sum / 1MB), 1)

Section "Inventario"
Emit ("archivos: {0}   carpetas: {1}   tamano: {2} MB" -f $files.Count, $dirs.Count, $totalMB)

$exes = @($files | Where-Object Extension -in '.exe', '.scr' | Sort-Object Length -Descending)
if (-not $mainExe -and $exes.Count) { $mainExe = $exes[0] }
if ($mainExe) {
    Emit ("ejecutable principal: {0}  ({1} MB)" -f $mainExe.Name, [math]::Round($mainExe.Length / 1MB, 1))
    Emit ("sha256: " + (Get-FileHash -LiteralPath $mainExe.FullName -Algorithm SHA256).Hash)
}

# --------------------------------------------------------------- firmas
$names = $files | ForEach-Object Name
$has   = { param($p) [bool]($names -like $p) }

$signals = [ordered]@{
    'Unity (IL2CPP)' = @('GameAssembly.dll', 'global-metadata.dat') |
                       Where-Object { $has.Invoke($_) }
    'Unity (Mono)'   = @('MonoBleedingEdge', 'Assembly-CSharp.dll', 'UnityPlayer.dll') |
                       Where-Object { $has.Invoke($_) }
    'Unreal Engine'  = @('*.pak', '*.utoc', '*.uproject') | Where-Object { $has.Invoke($_) }
    'GameMaker'      = @('data.win', '*.yy') | Where-Object { $has.Invoke($_) }
    'Godot'          = @('*.pck', '*.godot') | Where-Object { $has.Invoke($_) }
    'RPG Maker'      = @('Game.rgss*', 'RPG_RT.exe', '*.rvproj2') | Where-Object { $has.Invoke($_) }
    "Ren'Py"         = @('*.rpa', 'renpy') | Where-Object { $has.Invoke($_) }
    'Steamworks'     = @('steam_api64.dll', 'steam_api.dll', 'steam_appid.txt') |
                       Where-Object { $has.Invoke($_) }
}

Section "Firmas de motor"
$found = @()
foreach ($k in $signals.Keys) {
    $v = @($signals[$k])
    if ($v.Count) {
        $found += $k
        Hit ("{0,-16} {1}" -f $k, ($v -join ', '))
    }
}

$verdict = if ($found -contains 'Unity (IL2CPP)') { 'Unity / IL2CPP' }
           elseif ($found -contains 'Unity (Mono)') { 'Unity / Mono' }
           elseif ($found -contains 'Unreal Engine') { 'Unreal Engine' }
           elseif ($found -contains 'GameMaker') { 'GameMaker' }
           elseif ($found -contains 'Godot') { 'Godot' }
           elseif ($found -contains 'RPG Maker') { 'RPG Maker' }
           elseif ($found -contains "Ren'Py") { "Ren'Py" }
           else { 'Desconocido / motor propio' }

Section "Veredicto"
Emit "motor probable: $verdict"

$next = switch -Wildcard ($verdict) {
    'Unity*'       { 'Il2CppDumper (si IL2CPP) o dnSpy/dnfile sobre *_Data\Managed; AssetRipper para estructura.' }
    'Unreal*'      { 'FModel para .pak/.utoc; si hay symbols (.pdb/shipping) usar Ghidra sobre el exe Shipping.' }
    'GameMaker*'   { 'UndertaleModTool para data.win (abre codigo GML compilado y variables).' }
    'Godot*'       { 'gdsdecomp / godotpcktool para extraer .pck y leer scripts compilados.' }
    'RPG Maker*'   { 'Extraer data/*.json o .rxdata; RPG Maker guarda casi toda la logica en datos.' }
    "Ren'Py"       { 'unrpa para .rpa y rpyc decompiler para scripts.' }
    default        { 'Ghidra sobre el exe principal + x64dbg en vivo. Empezar por strings (FLOSS).' }
}
Emit "siguiente paso: $next"

# --------------------------------------------------------------- PE info
if ($mainExe) {
    Section "Cabecera PE"
    $py = Join-Path $PSScriptRoot 'peinfo.py'
    $venvPy = Join-Path (Split-Path -Parent $PSScriptRoot) '.venv\Scripts\python.exe'
    $interp = if (Test-Path $venvPy) { $venvPy } else { 'python' }
    try { (& $interp $py $mainExe.FullName 2>&1) | ForEach-Object { Emit $_ } }
    catch { Emit "  [!] peinfo fallo: $($_.Exception.Message)" }
}

# --------------------------------------------------------------- DIE
$diec = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\DetectItEasy\diec.exe'
if (($RunDIE -or $found.Count -eq 0) -and (Test-Path $diec) -and $mainExe) {
    Section "Detect It Easy"
    try {
        $out = & $diec $mainExe.FullName 2>&1 | Out-String
        ($out -split "`r?`n" | Select-Object -First 45) | ForEach-Object { Emit $_ }
    } catch { Emit "  [!] diec fallo: $($_.Exception.Message)" }
}

# --------------------------------------------------------------- salida
if ($OutFile) {
    $lines | Set-Content -LiteralPath $OutFile -Encoding UTF8
    Write-Host "`n-> guardado en $OutFile" -ForegroundColor DarkGray
}
