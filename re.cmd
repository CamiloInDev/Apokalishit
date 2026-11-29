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
echo   re game -Play                juega la arena de combate
echo   re game -Test                test headless de combate (exit code)
echo   re blender                   abre Blender (addon MCP incluido)
echo   re ghidra-fix [-Verify]      desbloquea el proyecto Ghidra del MCP
echo.
