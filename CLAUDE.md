# Colombian Post-Apocalñlipse — contexto para Claude Code

> **Memoria completa y estado detallado: [`MEMORIA.md`](MEMORIA.md).**
> Leerlo antes de tocar código. Este archivo es el resumen operativo.

Proyecto de **R.E.A. (reverse engineering) para extraer mecánicas** de **Kenshi**
(Steam) y reconstruir su combate en **Godot 4**, con un mundo post-apocalíptico
colombiano. **No se reutilizan assets ni código de Kenshi**: se extraen datos,
tiempos y fórmulas, y se reimplementa.

## Estado actual (2026-11-29)

- Extracción de datos **completa**: 9.399 registros de `gamedata.base` + mods
  (`rebirth`, `Newwworld`, `Dialogue`), esquema FCS de 74 tipos / 1.876 campos.
- **564 animaciones** medidas desde `.skeleton` (OGRE) con duración real.
- **44 técnicas de combate** con tiempos absolutos (hesitate, impacto, bloqueo,
  cancelación, eventos) en `re/kenshi/dumps/combat_timings.csv`.
- **Godot 4.7 M0 funcionando**: máquina de estados + selector por pesos + arena
  con rig articulado. 4 suites headless en verde (`re game -Test`).
- **Retiming** implementado: mapa de tiempos `src_marks → dst_marks` y
  `retime_animation()` sobre cualquier `Animation` (`game/scripts/retiming.gd`).
- **Modelo low-poly propio**: maniquí de 204 tris, 20 huesos y katana en
  `BoneAttachment3D`, generado por script (`blender/make_m0_mannequin.py`).
- **Blender + MCP** instalados; se puede modelar por CLI (`blender -b -P ...`)
  sin GUI ni addon.
- **Símbolos Ghidra**: solo 771 de 7.630 son candidatos válidos (headers = build
  1.0.68). No confiar sin verificar.

## Reglas duras

1. Nunca copiar assets, modelos, animaciones ni código de Kenshi al juego.
2. No publicar dumps ni binarios: `re/*/dumps`, `tools/` están en `.gitignore`.
3. No tocar DRM/anti-cheat. Solo copia local y legal.
4. Las fichas describen comportamiento, no transcriben código.

## Dónde está todo

| Ruta | Qué |
|---|---|
| `re/kenshi/dumps/` | CSV/JSONL extraídos (combat_timings, anim_all, records, symbols) |
| `docs/02-plan.md` | plan M0–M3, stack y criterios de salida |
| `docs/kenshi-datos.md` | inventario, fórmula de tiempos, límites |
| `docs/kenshi-combate.md` | las 44 técnicas en tabla legible |
| `game/` | proyecto Godot (M0) |
| `scripts/` | tooling Python (`kenshi_extract.py`, `ogre_skeleton.py`, `kenshi_combat.py`, `export_combat_json.py`, `kenshi_symbols.py`) |

## Comandos

```bat
re env            :: PowerShell con entorno (JAVA_HOME, PATH, venv)
re game           :: editor Godot
re game -Play     :: arena de combate (rig procedural)
re game -Play -Model :: arena con el modelo .glb
re game -Test     :: tests headless (combate + retiming + modelo)
re blender        :: abre Blender (MCP incluido)
re ghidra-fix     :: repara el lock huérfano del proyecto Ghidra
re detect "RUTA"  :: triage de un binario
```

Tests de combate directos:

```powershell
& "$env:USERPROFILE\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" `
  --headless --path game -s scripts/test_combat.gd
```

## MCPs

Configurados en `.mcp.json` (este repo) y en `~/.config/opencode/opencode.json`.

| MCP | Cómo arranca | Requisito |
|---|---|---|
| `ghidra` | `pyghidra-mcp` (stdio) | ninguno; analiza `kenshi_x64.exe` (~2-5 min la 1ª vez) |
| `blender` | `uvx mcp-for-blender` (stdio) | **Blender abierto** con el addon conectado |
| `godot` | `uvx godot-editor-mcp` (stdio) | **Godot abierto** con el addon `godot_mcp` (ya habilitado) |

MCP de Godot: solo `core` e `inspection` vienen activos; antes de editar escena,
animación o scripts hay que llamar
`godot_enable_toolset("animation,scene_edit,scripts,runtime,project,scene_3d")`.
Necesita `GODOT_MCP_GODOT_BIN` (ya configurado). Puente: `ws://127.0.0.1:9080`.
Para trabajar sin ventana: `godot --headless --editor --path game`.

Blender: abrir Blender → `N` en el viewport → pestaña **MCP for Blender** →
**Connect to Claude** (o Start MCP Server). Escucha en `localhost:9876`.
El servidor del addon usa un timer de Blender: **no arranca en `--background`**,
solo con la GUI abierta. Verificado: `blender` MCP conectado con 10 herramientas.

Si `uvx` no aparece en PATH, usar la ruta absoluta
`C:\Users\Usuario\rea-tools\uv\uvx.exe`.

## Trampas del entorno (ya resueltas, no reintroducir)

1. **La `ñ` del proyecto rompe Ghidra/Java.** Ghidra, JDK y proyectos viven en
   `%USERPROFILE%\rea-tools` (ASCII). `tools/` tiene junctions.
2. **Ghidra 12.2 exige JDK 25**, no 21. Está en `rea-tools\jdk-25`.
3. **Política de ejecución bloquea `.ps1`** → usar `re.cmd` (no cambiar la
   política del sistema).
4. **Godot necesita `.godot/global_script_class_cache.cfg`** para `class_name`;
   generarlo con `--headless --editor --quit` tras clonar. En scripts headless,
   usar `preload()` y no anotar tipos con `class_name`.
5. Los `.mod` de Kenshi guardan **solo campos cambiados**: merge campo a campo
   (base + mods), nunca reemplazo por registro.
6. **`Skeleton3D.set_bone_pose_rotation()` rompe la jerarquía** en Godot 4.7.2
   si el `rest` local del hueso no es identidad (hombros, caderas…): incluso la
   pose identidad desplaza a los hijos. Usar `set_bone_pose(bone, rest * R)`,
   encapsulado en `game/scripts/bone_pose.gd`.
7. Un `.glb` regenerado **no se reimporta** en modo `-s`; hay que borrar
   `game/.godot/imported/<archivo>-*` y correr `--headless --editor --quit`.

## Siguiente paso

1. **Clip de hueso real** en Blender (`m0.blend`) y retimearlo con `Retimer`;
   sustituye el arco de nodos de `swing_clip.gd` (incluida la coreografía de la
   hoja, que hoy cuelga en el amago).
2. **Test A/B ciego** (criterio de salida de M0).

## Idiomas

Responder en **español**. Código y nombres de archivo en inglés o español
consistente con lo existente.
