@echo off
rem re.cmd - lanzador del toolkit (evita la politica de ejecucion de PowerShell)
rem
rem   re detect "C:\...\Juego"
rem   re new-target -Name "MiJuego" -GamePath "C:\...\MiJuego"
rem   re get-tools
rem   re env        (abre una PowerShell con el entorno ya activado)

setlocal EnableDelayedExpansion
set "HERE=%~dp0"
if "%~1"=="" goto help

set "SCRIPT=%~1"
shift
set "ARGS="
:collect
if "%~1"=="" goto run
set "ARGS=!ARGS! "%~1""
shift
goto collect

:run
if /i "%SCRIPT%"=="env" (
    powershell -NoProfile -ExecutionPolicy Bypass -NoExit -Command ". '%HERE%scripts\Invoke-Env.ps1'"
    goto :eof
)
if /i "%SCRIPT%"=="ghidra-up" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%scripts\ghidra-server.ps1" -Action up
    goto :eof
)
if /i "%SCRIPT%"=="ghidra-down" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%scripts\ghidra-server.ps1" -Action down
    goto :eof
)
if /i "%SCRIPT%"=="ghidra-status" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%scripts\ghidra-server.ps1" -Action status
    goto :eof
)
if /i "%SCRIPT%"=="ghidra-restart" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%scripts\ghidra-server.ps1" -Action restart
    goto :eof
)
set "FILE=%HERE%scripts\%SCRIPT%.ps1"
if not exist "%FILE%" (
    echo   No existe: %FILE%
    echo   Prueba: re detect ^| re new-target ^| re get-tools ^| re env
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%FILE%" !ARGS!
goto :eof

:help
echo.
echo   Colombian Post-Apocaln~lipse - launcher R.E.A.
echo.
echo   re detect "RUTA_DEL_JUEGO"   triage de motor + PE
echo   re new-target -Name NOMBRE [-GamePath RUTA]
echo   re get-tools                 descarga/verifica el toolkit
echo   re env                       PowerShell con entorno activado
echo   re game                      abre el editor de Godot (M0)
echo   re game -Play -Model         arena con el modelo .glb
echo   re game -Play -AB            test A/B ciego (measured vs uniform)
echo   re game -Test                test headless de combate (exit code)
echo   re blender                   abre Blender (addon MCP incluido)
echo   re ghidra-up                 arranca el MCP de Ghidra (servidor compartido)
echo   re ghidra-down               lo para
echo   re ghidra-status             estado + log del MCP de Ghidra
echo   re ghidra-fix [-Verify]      desbloquea el proyecto Ghidra (lanzador stdio legado)
echo.
