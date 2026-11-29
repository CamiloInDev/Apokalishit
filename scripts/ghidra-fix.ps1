# ghidra-fix.ps1 - desbloquea el proyecto de Ghidra del MCP.
#
# Sintoma que repara:
#   el MCP `ghidra` no aparece / muere al arrancar con
#   LockException: Unable to lock project! ...\ghidra-projects\kenshi
#
# Causa: cada sesion del agente deja procesos pyghidra-mcp vivos que
# mantienen kenshi.lock. Al abrir OpenCode o Claude Code otra vez, el
# servidor nuevo no puede tomar el lock y se cae.
#
# Uso:  re ghidra-fix            (mata huerfanos + borra locks)
#       re ghidra-fix -Verify    (ademas prueba que arranca y lo cierra)

[CmdletBinding()]
param(
    [switch]$Verify,
    [string]$ProjectPath = "$env:USERPROFILE\rea-tools\ghidra-projects",
    [string]$ProjectName = "kenshi"
)

$ErrorActionPreference = "Stop"
$lock = Join-Path $ProjectPath "$ProjectName.lock"
$lockBak = "$lock~"

Write-Host "== ghidra-fix ==" -ForegroundColor Cyan
Write-Host "proyecto: $ProjectPath\$ProjectName"

# 1. procesos pyghidra-mcp vivos (incluye los huerfanos de sesiones viejas)
$procs = @(Get-CimInstance Win32_Process |
    Where-Object { $_.CommandLine -and $_.CommandLine -like "*pyghidra-mcp*" })
if ($procs.Count -eq 0) {
    Write-Host "  sin procesos pyghidra-mcp" -ForegroundColor DarkGray
} else {
    foreach ($p in $procs) {
        Write-Host ("  matando pid {0} ({1})" -f $p.ProcessId, $p.Name) -ForegroundColor Yellow
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 2
}

# 2. locks huerfanos
foreach ($f in @($lock, $lockBak)) {
    if (Test-Path $f) {
        try {
            Remove-Item $f -Force -ErrorAction Stop
            Write-Host "  borrado $(Split-Path -Leaf $f)" -ForegroundColor Yellow
        } catch {
            Write-Host "  NO pude borrar $(Split-Path -Leaf $f): $_" -ForegroundColor Red
            Write-Host "  -> algun proceso sigue vivo; cierra OpenCode/Claude Code y reintenta" -ForegroundColor Red
            exit 1
        }
    }
}
Write-Host "  locks limpios" -ForegroundColor Green

if (-not $Verify) {
    Write-Host "Listo. Reinicia el cliente para que arranque el MCP de Ghidra." -ForegroundColor Green
    exit 0
}

# 3. prueba de arranque (100 s: Ghidra tarda en montar el proyecto)
$exe = "$env:USERPROFILE\rea-tools\mcp-venv\Scripts\pyghidra-mcp.exe"
$bin = "C:\Program Files (x86)\Steam\steamapps\common\Kenshi\kenshi_x64.exe"
$env:GHIDRA_INSTALL_DIR = "$env:USERPROFILE\rea-tools\ghidra_12.2_PUBLIC"
$env:JAVA_HOME = "$env:USERPROFILE\rea-tools\jdk-25"
$tmp = Join-Path $env:TEMP "ghidra-fix-verify"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

$argLine = '-t stdio --project-path "{0}" --project-name {1} "{2}"' -f $ProjectPath, $ProjectName, $bin
Write-Host "probando arranque (hasta 100 s)..."
$p = Start-Process -FilePath $exe -ArgumentList $argLine `
    -RedirectStandardError "$tmp\err.txt" -RedirectStandardOutput "$tmp\out.txt" `
    -PassThru -NoNewWindow
Start-Sleep -Seconds 100

$ok = $false
if (-not $p.HasExited) {
    $ok = $true
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
}
# el hijo de python puede sobrevivir al padre
Get-CimInstance Win32_Process |
    Where-Object { $_.CommandLine -and $_.CommandLine -like "*pyghidra-mcp*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2
foreach ($f in @($lock, $lockBak)) { Remove-Item $f -Force -ErrorAction SilentlyContinue }

if ($ok) {
    Write-Host "ARRANQUE OK (servidor vivo a los 100 s)" -ForegroundColor Green
    exit 0
}
Write-Host "FALLO: el servidor salio. Log:" -ForegroundColor Red
Get-Content "$tmp\err.txt" -Tail 25
exit 1
