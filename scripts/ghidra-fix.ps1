# ghidra-fix.ps1 - (LEGADO) desbloqueo del proyecto Ghidra.
#
# Ya NO es necesario: el MCP de Ghidra es ahora UN servidor compartido por HTTP
# (http://127.0.0.1:8765/mcp) que arranca solo al iniciar sesion y no muere al
# cambiar de sesion del agente. El script se conserva como alias de
# `re ghidra-restart` porque mataba procesos: con el servidor compartido vivo,
# matar procesos es justo lo que hay que evitar.
#
#   re ghidra-fix      == re ghidra-restart

[CmdletBinding()]
param([switch]$Verify)

Write-Host "ghidra-fix es ahora un alias de 're ghidra-restart'." -ForegroundColor Yellow
Write-Host "(el servidor MCP de Ghidra es unico y compartido; ver re ghidra-status)" -ForegroundColor DarkGray

$real = "$env:USERPROFILE\rea-tools\ghidra-server.ps1"
if (-not (Test-Path $real)) {
    Write-Host "falta $real" -ForegroundColor Red
    exit 1
}

& $real -Action restart
exit $LASTEXITCODE
