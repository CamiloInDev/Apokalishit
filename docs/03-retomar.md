# 03 — Retomar el proyecto (OpenCode o Claude Code)

Todo el estado vive en el repo. Este documento es el checklist para volver
después de días (o para abrir el proyecto en otro cliente).

## 0. Qué necesita estar instalado

| Componente | Ruta | Notas |
|---|---|---|
| Python 3.12 | sistema | tooling de extracción |
| Godot 4.7.2 | `%USERPROFILE%\rea-tools\godot` | `_console.exe` para headless |
| Blender 5.2 | `%USERPROFILE%\rea-tools\blender` | addon MCP instalado |
| uv / uvx | `%USERPROFILE%\rea-tools\uv` | lanza el MCP de Blender |
| JDK 25 | `%USERPROFILE%\rea-tools\jdk-25` | Ghidra 12.2 |
| Ghidra 12.2 | `%USERPROFILE%\rea-tools\ghidra_12.2_PUBLIC` | MCP headless |
| pyghidra-mcp | `%USERPROFILE%\rea-tools\mcp-venv` | venv dedicado |
| godot-editor-mcp | `uvx` (cache de uv) | MCP del editor; addon en `game/addons/godot_mcp` |

> Nada de esto está dentro del repo: son binarios de terceros.

## 1. Abrir el proyecto

El repo es `Desktop\colombian postaapocalñlipse`. La **`ñ`** del nombre rompe
Java/Ghidra si se instala allí; por eso las herramientas viven en `rea-tools`
(ruta ASCII) y `tools/` tiene junctions.

## 2. OpenCode

```bat
re env
opencode mcp list        :: debe mostrar ghidra y blender "connected"
re game -Test            :: tests de combate
```

Si `blender` falla al arrancar: comprobar `C:\Users\Usuario\rea-tools\uv\uvx.exe`
y que el paquete sea `mcp-for-blender`.

## 3. Claude Code

1. Abrir Claude Code **en la carpeta del proyecto** (importante: `.mcp.json` y
   `CLAUDE.md` se leen desde el directorio actual).
2. Al arrancar pedirá aprobar los servidores de `.mcp.json` → aceptar
   `ghidra` y `blender`.
3. Verificar con `/mcp`.
4. Leer `CLAUDE.md` (se carga solo) y `docs/02-plan.md`.

Equivalente por CLI, si se prefiere registrar los MCP a mano:

```bash
claude mcp add blender -- "C:\Users\Usuario\rea-tools\uv\uvx.exe" mcp-for-blender
claude mcp add --transport http ghidra http://127.0.0.1:8765/mcp
```

El MCP de Ghidra es un **servidor único** (HTTP, puerto 8765), no uno por
sesión: al abrirlo en stdio cada cliente peleaba por el lock exclusivo del
proyecto. Se arranca con `re ghidra-up` (y solo al iniciar sesión vía Startup).

## 4. Blender + MCP

1. Abrir Blender (`rea-tools\blender\blender.exe`).
2. El addon **MCP for Blender** ya está instalado y habilitado.
3. Viewport → `N` → pestaña **MCP for Blender** → **Connect to Claude**.
4. Verificar el puerto: `Test-NetConnection 127.0.0.1 -Port 9876`.
5. Reinstalar el addon si hace falta:

```powershell
& "$env:USERPROFILE\rea-tools\uv\uvx.exe" mcp-for-blender install-addon
```

## 5. Ghidra (solo si se toca el binario)

- El MCP lo arranca solo. Proyecto: `rea-tools\ghidra-projects\kenshi`.
- Análisis completo ya hecho (`analysis_complete: true`).
- Herramientas útiles: `decompile_function`, `search_strings`, `list_imports`,
  `gen_callgraph`, `disassemble`. Direcciones = `0x140000000 + RVA`.
- Símbolos candidatos: `re/kenshi/dumps/symbols.csv` (771, sin verificar).

## 6. Verificación rápida (2 minutos)

```bat
re game -Test
```
Debe terminar con `== TODO OK ==` (combate), `== RETIMING OK ==`,
`== MODELO OK ==`, `== BRAZO OK ==`, `== CLIP HUESO OK ==`, `== DANO OK ==`,
`== LUCHADOR OK ==`, `== AMAGO OK ==`, `== INSTANCIAS OK ==`, `== MODS OK ==`,
`== ZONAS OK ==`, `== FACCIONES OK ==`, `== ARMADURA OK ==`,
`== IA ESCUADRA OK ==`, `== CLIP SELECTOR OK ==`, `== ECONOMIA OK ==`,
`== ESCUADRA OK ==`, `== MUNDO OK ==`, `== CLIP DESCENDENTE OK ==` y
`== BOTIN OK ==`, `== CALIDAD ARMADURA OK ==`, `== DIALOGO OK ==` y
`== TRATAMIENTO OK ==`, `== EQUIPO LUCHADOR OK ==`, `== INVENTARIO OK ==` y
`== GUARDADO OK ==`, `== IA ENEMIGA OK ==`, `== SALUDO OK ==`,
`== EFECTOS OK ==`, `== MAPA POSICIONES OK ==`, `== PERFIL FACCIONES OK ==`,
`== CLIP PESADO OK ==`, `== CLIP BIGCHOP OK ==`, `== CLIP COMBO OK ==`,
`== TEXTO OK ==`, `== CLIP FIT OK ==` (clips densos) y las tres de aceptación
(`== ACEPTACION CLIPS OK ==`, `== SOAK ARENA OK ==`, `== PRESUPUESTO PERF OK ==`),
y exit 0.
Cubre: hesitate, impacto, bloqueo, cancelación,
combo, eventos, selector por pesos, remapeo temporal, recorte a `playback_s`,
las 44 técnicas, el `.glb` (huesos, skin, katana en `hand.R`), el clip de hueso
retimeado, la coreografía de la hoja, el esqueleto de daño (fórmula de Ghidra),
el luchador (vida, bloqueo, KO), el amago, las instancias arma×grada, las 38
técnicas de mods, la vida por zona con stun, las facciones/escuadras, la
armadura por piezas, el árbitro de IA, el selector de clip, la economía, la
arena 1 vs N, los pueblos, el clip descendente, el botín, la calidad de armadura,
el diálogo, los tratamientos, el equipo instanciado, el inventario, el guardado,
la IA enemiga, el saludo, los efectos de diálogo y las posiciones del mapa.

Para el arnés A/B sin abrir ventana (solo verifica que corre y escribe CSV):

```bat
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game scenes/ab_test.tscn -- --auto --trials=3
```

Teclas del A/B: **1** gana A, **2** gana B, **3** empate, **4** eran iguales,
**R** repite el par, **ESC** termina. `--rounds=N` repite la lista N veces.
La etiqueta A/B y el orden de presentación son independientes: "B" no es
siempre el segundo. Protocolo y tamaño de muestra: `docs/m0-ab-protocolo.md`.

Para leer los votos (excluye pares idénticos y percibidos iguales, y detecta
sesgo de posición):

```bat
python scripts\ab_summary.py            :: resumen y p-valor
python scripts\ab_summary.py --strict   :: exit 1 si measured no gana (CI)
```

Para el equipo y el daño M1 (no necesita Godot):

```bat
python scripts\validate_equipment.py    :: exit 0 y "== EQUIPO OK =="
python scripts\export_constants_json.py :: type_27 -> game/data/constants.json
```

## 7. Si algo se rompe

| Síntoma | Causa probable | Arreglo |
|---|---|---|
| `class_name` no encontrado | falta caché de Godot | `godot --headless --path game --editor --quit` |
| Ghidra no arranca | `JAVA_HOME` apunta a 21 | usar `rea-tools\jdk-25` |
| Java `Opaque part contains invalid character` | ruta con `ñ` | ejecutar desde `rea-tools`, no desde el repo |
| `uvx` no encontrado | PATH no heredado | ruta absoluta en `.mcp.json` |
| Blender MCP "connection refused" | addon sin conectar | abrir Blender → N → Connect |
| MCP `ghidra` no aparece | servidor parado o lock de un stdio viejo | `re ghidra-status`; si está parado, `re ghidra-up` |
| Scripts `.ps1` bloqueados | política de ejecución | usar `re.cmd` |

## 8. Contexto mínimo para el siguiente agente

Leer, en orden: `CLAUDE.md` → `docs/02-plan.md` → `docs/kenshi-datos.md`.
El estado de M0 y lo que falta está en `docs/02-plan.md` (checklist).
