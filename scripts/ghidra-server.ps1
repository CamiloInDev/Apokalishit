# ghidra-server.ps1 - wrapper del servidor MCP de Ghidra.
#
# La implementacion real vive en C:\Users\Usuario\rea-tools\ghidra-server.ps1
# (ruta ASCII). Motivo: la "n" con virgulilla del repo rompe schtasks y otras
# herramientas de Windows, y esta es la ruta que usa la tarea de autoarranque.
#
#   re ghidra-up | re ghidra-down | re ghidra-status | re ghidra-restart

[CmdletBinding()]
param(
    [ValidateSet("up", "down", "status", "restart")]
    [string]$Action = "status",
    [int]$Port = 8765,
    [switch]$Quiet
)

$real = "$env:USERPROFILE\rea-tools\ghidra-server.ps1"
if (-not (Test-Path $real)) {
    Write-Host "falta $real (la implementacion del servidor MCP)" -ForegroundColor Red
    exit 1
}

& $real -Action $Action -Port $Port -Quiet:$Quiet
exit $LASTEXITCODE
