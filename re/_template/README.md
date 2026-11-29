# <Nombre del juego> — workspace de análisis

Creado con `scripts\New-Target.ps1`. Ruta del juego registrada en `meta.json`
(los binarios **no** se copian aquí).

## Carpetas

| Carpeta | Contenido |
|---|---|
| `binaries/` | enlaces o copias de trabajo de exe/dll (ignorado por git) |
| `dumps/` | salida de Il2CppDumper, FModel, UndertaleModTool... |
| `decomp/` | proyectos Ghidra, pseudocódigo exportado |
| `memory/` | volcados, tablas de valores medidos, saves |
| `exports/` | assets exportados para *leer*, no para publicar |
| `notes/` | notas por sesión |

## Checklist

- [ ] Triage con `scripts\detect.ps1`
- [ ] Pregunta de la sesión escrita en `notes/`
- [ ] Superficie de símbolos obtenida (dump.cs / reflection / strings)
- [ ] Mecánica localizada
- [ ] Valores medidos y fórmula propuesta
- [ ] Ficha en `MECANICAS.md`
- [ ] Prototipo que valida la ficha

## Build

| Campo | Valor |
|---|---|
| App ID | |
| Fecha de compra/instalación | |
| sha256 del ejecutable | |
| Motor / versión | |
