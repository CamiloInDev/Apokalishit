# MEMORIA — Colombian Post-Apocalñlipse

> Última actualización: **2026-11-29**. Este archivo es la memoria compartida del
> proyecto: lo leen el agente de OpenCode y Claude Code. Si hay conflicto entre
> este archivo y el código, **manda el código**; si hay conflicto con `CLAUDE.md`,
> mandan los dos (se actualizan juntos).

## 1. Qué es este proyecto

Juego **post-apocalíptico colombiano** en **Godot 4.7** cuyo combate se reconstruye
a partir de las **mecánicas medidas de Kenshi** (Steam), sin usar assets ni código
del original. El trabajo previo fue de *reverse engineering*: extraer datos,
tiempos de animación y fórmulas; ahora se reimplementan.

Regla de oro: **se copia el diseño medido, no el contenido**. Nada de mallas,
texturas, sonidos ni código de Kenshi en el juego.

## 2. Estado en una tabla

| Área | Estado | Dónde |
|---|---|---|
| Extracción de datos de Kenshi | ✅ 9.399 registros + 3 mods, 74 tipos, 1.876 campos | `re/kenshi/dumps/` |
| Animaciones medidas | ✅ 564 animaciones, duración real en segundos | `re/kenshi/dumps/anim_all.csv` |
| Técnicas de combate | ✅ 44 únicas con tiempos absolutos y eventos | `re/kenshi/dumps/combat_timings.csv` |
| Símbolos de funciones | ⚠️ 771 candidatos de 7.630 (headers = build 1.0.68) | `re/kenshi/dumps/symbols.csv` |
| Godot M0 (feel) | ✅ máquina de estados + selector + arena + tests | `game/` |
| Rig del personaje | ⚠️ articulado procedural (hombro-codo-mano), sin mallas | `game/scripts/arena.gd` |
| Modelo low-poly propio | ❌ falta | `blender/` |
| Retiming de animaciones a los tiempos medidos | ❌ falta (es EL paso clave) | — |
| Test A/B ciego | ❌ falta (criterio de salida de M0) | — |

## 3. Decisiones cerradas

| Decisión | Elección | Motivo |
|---|---|---|
| Motor | **Godot 4.7.2** | iteración rápida, `AnimationTree`, MIT |
| Gameplay | **GDScript**; C# solo para simulación pesada (M2) | velocidad de prototipado |
| Arte | **3D low-poly**, rigs propios | el feel lo dan los tiempos, no los triángulos |
| Arquitectura | **data-driven** (JSON de técnicas, slots de equipo) | igual que Kenshi: contenido = tablas |
| Tooling | **Python** en `scripts/` | extracción y generación de datos |

## 4. Kenshi: qué se extrajo y cómo se usa

- **Datos**: `gamedata.base` (9.399), `rebirth.mod` (8.571), `Newwworld.mod` (2.511),
  `Dialogue.mod` (39.077). Volcado completo en `records.jsonl` + CSV por tipo.
- **Esquema**: `fcs.def` → 74 tipos / 1.876 campos con descripción oficial.
- **Animaciones**: 365 `.skeleton` de OGRE → 564 animaciones con duración.
- **Combate**: 44 técnicas. Fórmula de tiempos:

```
fraccion   = valor                    si num_frames == 1
           = valor / num_frames       si num_frames  > 1
playback_s = duracion_animacion / anim_speed_mult
tiempo_s   = fraccion * playback_s
```

Campos clave: `anim hesitate point` (amago), `anim stop frame` (impacto),
`anim blocked frame` (choque contra bloqueo), `acceptable end time` (cancelación),
`events` (% de avance), `num techniques` (combo), `power`, `chance`, `attack direction`.

- **Uso en el juego**: `scripts/export_combat_json.py` → `game/data/combat.json`,
  que es lo único que consume Godot. El CSV no se lee en runtime.

## 5. Mapa del repo

```
├── CLAUDE.md            contexto corto para Claude Code (apunta aquí)
├── MEMORIA.md           este archivo
├── .mcp.json            MCPs para Claude Code (blender + ghidra)
├── re.cmd               lanzador (re env / detect / game / blender / get-tools)
├── docs/
│   ├── 00-metodologia.md, 01-marco-legal.md
│   ├── 02-plan.md       plan M0–M3 y criterios de salida
│   ├── 03-retomar.md    checklist para volver en cualquier cliente
│   ├── kenshi-datos.md, kenshi-combate.md
├── re/kenshi/           workspace de Kenshi (dumps ignorados por git)
├── game/                proyecto Godot (project.godot, data, scenes, scripts)
├── blender/             .blend propios (m0.blend cuando exista)
├── scripts/             tooling Python + .ps1 + ghidra/
└── notes/BITACORA.md    sesiones
```

## 6. Entorno verificado (2026-11-29)

| Componente | Versión | Ruta |
|---|---|---|
| Godot | 4.7.2 stable | `%USERPROFILE%\rea-tools\godot` |
| Blender | 5.2.5 LTS | `%USERPROFILE%\rea-tools\blender` |
| uv / uvx | 0.13.10 | `%USERPROFILE%\rea-tools\uv` |
| JDK | 25 (Temurin) | `%USERPROFILE%\rea-tools\jdk-25` |
| Ghidra | 12.2 | `%USERPROFILE%\rea-tools\ghidra_12.2_PUBLIC` |
| pyghidra-mcp | 0.3.0 | `%USERPROFILE%\rea-tools\mcp-venv` |
| Python | 3.12.10 | sistema |
| Node | 24.22.1 | `C:\Program Files\nodejs` |

**Trampas ya resueltas, no reintroducir:**
1. La **`ñ`** del proyecto rompe Java/Ghidra → todo lo Java vive en `rea-tools`
   (ASCII); `tools/` tiene junctions.
2. Ghidra 12.2 exige **JDK 25**, no 21.
3. La política de ejecución bloquea `.ps1` y `npm.ps1`/`npx.ps1` → usar `re.cmd`
   y `npx.cmd` (o `cmd /c npx`). No cambiar la política del sistema.
4. Godot necesita `.godot/global_script_class_cache.cfg` para `class_name`;
   regenerar con `--headless --editor --quit`. En scripts headless usar `preload()`
   y evitar anotar tipos con `class_name`.
5. Los `.mod` de Kenshi guardan **solo campos cambiados** → merge campo a campo.

## 7. MCPs activos (verificados)

| MCP | Arranque | Requisito | Estado |
|---|---|---|---|
| `ghidra` | `pyghidra-mcp -t stdio` | ninguno | ✅ conectado, 20 tools |
| `blender` | `uvx mcp-for-blender` | **Blender abierto** + addon `Connect` | ✅ conectado, 10 tools |
| `godot` | `uvx godot-editor-mcp` | **Godot abierto** + addon `godot_mcp` | ✅ conectado, 208 tools; puente verificado |
| `cloudflare` | remoto | — | ✅ (no usado en este proyecto) |

**MCP de Godot (Godot Editor MCP, `hybridindie/godot-mcp`):**
- Addon en `game/addons/godot_mcp`, habilitado en `project.godot`
  (`[editor_plugins] enabled=...`).
- El server necesita `GODOT_MCP_GODOT_BIN` con el binario **console** de Godot
  (para parseo y runtime headless); ya está en `.mcp.json` y en la config global.
- **Los toolsets se reinician con el server**: solo `core` e `inspection` vienen
  activos. Antes de usar escena/animación/hooks hay que llamar
  `godot_enable_toolset("animation,scene_edit,scripts,runtime,project,scene_3d")`.
- El puente escucha en `ws://127.0.0.1:9080`; el addon reconecta solo.
- Verificado: `godot_inspection_get_scene_tree` devolvió la escena `Arena` y
  `godot_scripts_get_parse_errors` respondió `ok: true` sobre `attack_timeline.gd`.
- Para trabajar sin ventana: `godot --headless --editor --path game` (los
  plugins cargan y el puente conecta).

**Skills instaladas (20):** `godot-router`, los 16 del pack Godot 4.7 de
`awesome-gamedev-agent-skills` y las 3 del MCP (`godot-getting-started`,
`godot-playtest-and-debug`, `godot-expert`). Viven en `.opencode/skills`,
`.claude/skills` (Claude Code) y en `~/.config/opencode/skills` (global).

- Config OpenCode: `~/.config/opencode/opencode.json` (`mcp.servers`).
- Config Claude Code: `.mcp.json` en la raíz (misma definición).
- Blender: viewport → `N` → **MCP for Blender** → **Connect to Claude**
  (`localhost:9876`). El addon usa un timer de Blender: **no arranca en
  `--background`**, solo con la GUI.
- Ghidra: direcciones = `0x140000000 + RVA`; el proyecto ya está analizado.

## 8. Ecosistema agéntico recomendado para este stack

Verificado en GitHub el 2026-11-29 (★ = estrellas aproximadas ese día).

### MCP de Godot (elegir uno)

| Herramienta | Licencia | Estado | Encaje |
|---|---|---|---|
| [hybridindie/godot-mcp](https://github.com/hybridindie/godot-mcp) (“Godot Editor MCP”) | MIT | ★76, push 2026-11-28, 4.4–4.7 validado | **INSTALADO y verificado**: 208 tools, `AnimationTree`, input simulado, screenshots, undo. Addon en `game/addons/godot_mcp` |
| [Coding-Solo/godot-mcp](https://github.com/Coding-Solo/godot-mcp) | MIT | ★6.8k, último push 2026-04-16 | Headless sin plugin, `npx @coding-solo/godot-mcp`. Bueno para CI; sin screenshots y algo estancado |
| [NPGameDev/godot-mcp-toolkit](https://github.com/NPGameDev/godot-mcp-toolkit) | sin SPDX claro | ★157, activo 2026-11 | 113 tools, Node 22+, plugin de editor. Revisar licencia antes de uso comercial |
| Godlink / Godot MCP Pro | MIT + server propietario | activos | Pagos; solo si se necesita screenshot/input y los gratis fallan |

Nota: ninguno se ha instalado aún. `hybridindie` es el candidato #1 por Python
(encaja con nuestro venv) y por cubrir **AnimationTree**, que es justo el cuello
de botella de M0.

### Skills (instalar el router + pack de Godot, no todo)

| Pack | Licencia | Estado | Uso |
|---|---|---|---|
| [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) | Apache-2.0 | ★12k, fijado a **Godot 4.7.2**, 79 skills con router | **Recomendado**: `npx skills add gamedev-skills/awesome-gamedev-agent-skills` (Node 22+ ✅). Instalar solo `router` + `godot` para no inflar el contexto |
| [GodotPrompter](https://github.com/jame581/GodotPrompter) | MIT | ★1k, activo | 59 skills + 9 agentes; alternativa si el anterior no basta |
| [godot-superpowers](https://github.com/Simone-Tarantino/godot-superpowers) | — | activo | Flujo con gates de diseño y subagentes; más pesado |
| [godogen](https://github.com/htdt/godogen) | MIT | ★7.4k, activo | Bootstrap de proyecto + `asset-gen` (imágenes, 3D, audio). Útil para assets, no para nuestro combate |

Claude Code puede instalarlos como plugin
(`claude plugin marketplace add gamedev-skills/awesome-gamedev-agent-skills`).

### Testing y calidad

| Herramienta | Licencia | Uso |
|---|---|---|
| [GdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) | MIT, activo, 4.5–4.7.1 | tests GDScript/C# con exit code → ideal para el agente |
| GUT 9.7.x (rama `godot_4_7`) | MIT | alternativa clásica |
| [gdtoolkit](https://github.com/Scony/godot-gdscript-toolkit) | MIT | `gdlint` + `gdformat` en CI |
| `godot --headless --check-only --script X.gd` | nativa | parseo rápido por archivo |
| `godot --path game --quit-after N` | nativa | smoke test de escena sin GUI |

### Assets (sin tocar Kenshi)

| Fuente | Licencia | Uso |
|---|---|---|
| **Quaternius** (Universal Base Characters + Universal Animation Library) | CC0 | maniquí M0 ya riggeado y animado |
| Poly Haven / Poly Pizza (vía Blender MCP) | CC0 / CC-BY | props y entorno |
| Tripo / Meshy / Hyper3D (vía Blender MCP `generate_3d`) | según plan de pago | solo cuando el feel ya esté validado |
| Mixamo / AccuRIG | gratis | rig automático; **retimear** sí o sí |

## 9. Cómo se trabaja aquí

```bat
re env              :: entorno (JAVA_HOME, PATH, venv)
re game             :: editor Godot
re game -Play       :: arena
re game -Test       :: tests de combate (exit 0 = OK)
re blender          :: Blender (addon MCP)
re detect "RUTA"    :: triage de binarios
```

Reglas para agentes:
1. Un cambio = un test. Nada de “ya funciona” sin `re game -Test` o smoke test.
2. Commit antes de sesiones con MCP de editor (el undo nativo no cubre al agente).
3. No meter assets de Kenshi ni dumps en git (`.gitignore` ya lo cubre).
4. Responder en español; código consistente con lo existente.
5. Si se toca el binario de Kenshi: Ghidra en `rea-tools`, y recordar que los
   símbolos son candidatos sin verificar.

## 10. Dónde vamos

**M0 — feel del combate (en curso).** Ya están: máquina de estados con tiempos
reales, selector por pesos, bloqueo con clash, combo, hit-stop, tests.
Falta, en orden:
1. **Retiming**: animación de golpe (pack CC0) deformada en el tiempo para que
   impacto/hesitate/cancelación caigan en los valores medidos.
2. **Modelo low-poly** en Blender (base CC0 + piezas propias) exportado a `.glb`,
   con `Skeleton3D` + `BoneAttachment3D` para armas/props y capas superior/inferior.
3. **Test A/B ciego**. Si no se siente Kenshi, se ajusta con datos, no a ojo.

**M1 — fórmulas**: daño/armadura/bloqueo/escalado vía Ghidra o caja negra.
**M2 — sandbox**: facciones, IA de escuadras, economía (datos ya extraídos).
**M3 — mundo propio** colombiano. Sin assets de Kenshi.

## 11. Retomar en OpenCode o Claude Code

1. Leer `CLAUDE.md` → este archivo → `docs/02-plan.md`.
2. `opencode mcp list` (o `/mcp` en Claude Code): `ghidra` y `blender` conectados.
3. Abrir Blender y conectar el addon si se va a modelar.
4. `re game -Test` para confirmar que la base sigue verde.
5. Checklist completo y solución de problemas: `docs/03-retomar.md`.

## 12. Bitácora de decisiones

| Fecha | Decisión |
|---|---|
| 2026-11-28 | Proyecto creado; toolkit R.E.A. en `rea-tools` por la `ñ`; JDK 25 |
| 2026-11-28 | Ghidra vía `pyghidra-mcp` (headless) conectado a `kenshi_x64.exe` |
| 2026-11-29 | Datos + animaciones + tiempos de combate extraídos |
| 2026-11-29 | Motor **Godot 4.7**, GDScript, low-poly, data-driven |
| 2026-11-29 | M0 con máquina de estados, selector y arena; tests en verde |
| 2026-11-29 | Blender 5.2.5 + `mcp-for-blender` instalados y verificados |
| 2026-11-29 | Ecosistema agéntico evaluado; `hybridindie/godot-mcp` y `awesome-gamedev-agent-skills` como candidatos |
| 2026-11-29 | **Godot Editor MCP instalado** (addon + server), puente verificado; 20 skills instaladas |

## 13. Handoff — cerrar y retomar

**Estado al cerrar:** 2026-11-29. Base verde: `re game -Test` → `== TODO OK ==`
(exit 0). Todo está persistido en archivos; no hay estado solo en la sesión.

### Qué pegarle a la sesión nueva

> Proyecto: `C:\Users\Usuario\Desktop\colombian postaapocalñlipse`.
> Lee `MEMORIA.md` y `CLAUDE.md` antes de tocar nada.
> Verifica con `re game -Test` (debe decir `== TODO OK ==`).
> Siguiente tarea: **retiming de animaciones** (MEMORIA §10).
> MCPs: `ghidra`, `blender`, `godot`; el de Godot necesita el editor abierto
> y `godot_enable_toolset("animation,scene_edit,scripts,runtime,project,scene_3d")`.

### Checklist de arranque (2 minutos)

1. `re game -Test` → TODO OK.
2. `opencode mcp list` (o `/mcp` en Claude Code) → los tres `connected`.
3. Solo si se usa el MCP de Godot: `re game` (editor abierto) y habilitar toolsets.
4. Solo si se modela: Blender → `N` → **MCP for Blender** → Connect.

### Pendiente exacto (en orden)

1. **Retiming**: tomar una animación de golpe y deformarla en el tiempo para que
   `hesitate` / `impact` / `cancel_after` caigan en `combat_timings.csv`.
2. **Modelo low-poly** propio en Blender → `.glb` con `Skeleton3D` +
   `BoneAttachment3D`, sustituyendo el rig procedural de `arena.gd`.
3. **Test A/B ciego** (criterio de salida de M0).

### Qué sobrevive al cerrar

- `rea-tools` (Godot, Blender, uv, JDK, Ghidra, MCPs) queda instalado.
- MCPs y skills están en archivos de configuración, no en la conversación.
- `.mcp.json` y `CLAUDE.md` están en la raíz del repo; `MEMORIA.md` es la fuente
  de verdad.
- Lo único no versionado son binarios y dumps (`re/*/dumps`, `tools/`), que se
  pueden regenerar con los scripts.
