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
| Equipo M1 | ✅ 48 armas (36 jugables) + 144 armaduras con mods, JSON + exportador + validador | `game/data/weapons.json`, `armors.json`, `docs/m1-equipo.md` |
| Daño M1 | ✅ modelo v3 con la tabla de armadura y `reach`, 255 checks | `game/scripts/damage.gd`, `docs/m1-dano.md` |
| Fórmula de daño (Ghidra) | ✅ estructura confirmada: 0.75 al cargar (topes 15/75), corte por skill, contundente por fuerza, armadura 0..0.9/0..0.8; tabla clase×material pendiente | `docs/m1-formula-ghidra.md`, `scripts/ghidra/` |
| Skills/atributos M1 | ✅ 33 skills, 51 plantillas, 54 razas y 647 personajes (con mods) | `game/data/skills.json`, `stat_presets.json`, `race_stats.json`, `docs/m1-skills.md` |
| Catálogo de mecánicas | ✅ 62 mecánicas en 7 familias, índice máquina-legible + validador | `docs/mecanicas-catalogo.md`, `game/data/mechanics_index.json` |
| Combate jugable M2 | ✅ HP, bloqueo, daño, KO, amago y vida por zona con stun/KO (112 checks) | `game/scripts/fighter.gd`, `arena_model.gd`, `attack_timeline.gd`, `docs/m2-combate.md` |
| Armadura y reach (Ghidra) | ✅ integrados: katana 15 → 14.4 (cloth) / 3.5 (plate medium); `reach = 0.05 × length` (katana 1.05 m) | `game/scripts/damage.gd`, `docs/m1-dano.md` |
| Retarget de referencia | ✅ clip de MCA a nuestro rig: 19/20 huesos, arcos y tiempos exactos (37 checks) | `scripts/retarget_mca.py`, `docs/anim-retarget.md` |
| Facciones/IA M2 | ✅ 103 facciones, 967 escuadras y 220 paquetes de IA; 87 checks | `game/data/factions.json`, `squads.json`, `ai_packages.json`, `docs/m2-facciones.md` |
| Armadura por piezas | ✅ 5 slots reales, selección por cobertura, stun por pieza; 94 checks | `game/scripts/fighter.gd`, `docs/m2-combate.md` |
| MedicalSystem (Ghidra) | ✅ sin tirada de parte: la técnica trae `limb` (4 = sin parte); KO a −25 y 75 s; piernas por bitmask | `docs/m1-formula-ghidra-3.md` |
| IA de escuadra M2 | ✅ composición, líder, slots medidos (1 + racial) y topes 10/30; 133 checks | `game/scripts/ai_director.gd`, `docs/m2-ia.md` |
| Economía M2 | ✅ 541 items, 159 listas de vendedor, 327 tiendas, 21 grupos de loot; 113 checks | `game/data/economy.json`, `game/scripts/economy.gd`, `docs/m2-economia.md` |
| Limb/KO medidos | ✅ `limb` 0..4 por técnica (11 de 44) y KO de 75 s; 144 checks | `game/scripts/fighter.gd`, `game/data/combat.json`, `docs/m2-combate.md` |
| Arena 1 vs N | ✅ escuadra del árbitro, slots y rotación al KO; 51 checks | `game/scripts/arena_model.gd`, `docs/m2-combate.md` |
| Simulador de combate | ✅ TTK 17 golpes / 45 s; KO 56 % sangre / 40 % órgano / 4 % vida / 0 % stun | `game/scripts/sim_combat.gd`, `docs/m2-balance.md` |
| KO por sangre | ✅ 150 humano, umbral −25, 75 s + heridas, `bleed_mult` (katana 1.2 vs maza 0.3) | `game/scripts/fighter.gd`, `docs/m2-combate.md` |
| Mallas de referencia | ✅ 554 mallas OGRE parseadas, 75 checks; katana 1.18–1.27 m, guarda 10–11 cm | `scripts/ogre_mesh.py`, `docs/anim-mesh.md` |
| Pueblos M3 | ✅ 348 pueblos, 151 con guarnición, 293 con población; 139 checks | `game/data/towns.json`, `game/scripts/world_map.gd`, `docs/m3-mundo.md` |
| Botín en arena | ✅ tier por rol, tirada única al caer, HUD y reset; 68 checks | `game/scripts/arena_model.gd`, `docs/m2-economia.md` |
| Calidad de armadura | ✅ 151 specs, 4 materiales y 144 armaduras; instancia 0–100; 133 checks | `game/data/armor_grades.json`, `game/scripts/equipment.gd`, `docs/m1-armor-grades.md` |
| Diálogo M3 | ✅ 1.904 diálogos, 22.828 líneas y 293 paquetes; 135 checks; sin texto de Kenshi | `game/data/dialogue.json`, `game/scripts/dialogue.gd`, `docs/m3-dialogo.md` |
| Mapa M3 | ✅ 403 colocaciones, 172 pueblos medidos, 624 zonas y 15.580 edificios | `game/data/world_positions.json`, `docs/m3-mapa.md` |
| Guardado | ✅ v2 con equipo, inventario, mundo y estado de combate (vida por parte, sangre, stun, KO); 351 checks | `game/scripts/game_state.gd`, `docs/m2-guardado.md` |
| IA enemiga | ✅ approach/attack/block/retreat con alcance medido y slots; 94 checks | `game/scripts/enemy_ai.gd`, `docs/m2-ia.md` |
| Saludo NPC | ✅ línea del grafo por facción/relación, tecla `T`, sin texto de Kenshi; 130 checks | `game/scripts/npc_talk.gd`, `docs/m3-dialogo.md` |
| Enums de diálogo | ✅ 81 condiciones, 60 acciones y 8 hablantes; 49/81 condiciones evaluadas con nombre | `game/data/dialogue_enums.json`, `docs/m3-dialogo-ghidra.md` |
| Efectos de diálogo | ✅ relación, dinero, items, lock y fin; 131 checks | `game/scripts/dialogue_effects.gd`, `docs/m3-dialogo.md` |
| Mundo colombiano | ✅ 6 regiones, 12 facciones y 8 asentamientos; tema validado | `docs/m3-colombia.md`, `game/data/world_theme.json` |
| Facciones mecánica | ✅ doctrina + ±10 %; Velados no retroceden, Tóxicos huyen; 186 checks | `game/scripts/faction_profile.gd`, `docs/m3-colombia.md` |
| Posiciones en world_map | ✅ distancia, más cercano, radio y zona; 177 checks | `game/scripts/world_map.gd`, `docs/m3-mapa.md` |
| Regiones | ✅ 6 regiones, 275 pueblos (172 medidos + 103 derivados) y 624 zonas | `game/data/world_regions.json`, `town_regions.json`, `docs/m3-regiones.md` |
| Texto colombiano | ✅ 504 líneas (12 facciones × 6 contextos × 7), originales; 19 negativos | `game/data/world_text.json`, `docs/m3-texto.md` |
| Topónimos | ✅ 348/348 pueblos + 34 en reserva; 15 negativos | `game/data/world_names.json`, `docs/m3-nombres.md` |
| Texto en el HUD | ✅ `TextPack` (hash propio, placeholders) y saludo `T` con la línea real; 144 checks | `game/scripts/text_pack.gd`, `docs/m3-texto.md` |
| Tratamientos | ✅ venda/botiquín (sangre y partes), tecla `H`; 121 checks | `game/scripts/fighter.gd`, `docs/m2-combate.md` |
| Comparación de clips | ✅ 78 checks; sagital 1.39 marcas / 4.53 curva; 6 deltas duros | `scripts/compare_clips.py`, `docs/m0-comparacion.md` |
| Equipo instanciado | ✅ arma `katana@ancient/refitted_blade` y armadura a calidad 70; 124 checks | `game/scripts/fighter.gd`, `docs/m2-combate.md` |
| Inventario | ✅ recogida del botín, equipar desde inventario, serializar; 155 checks | `game/scripts/fighter.gd`, `docs/m2-economia.md` |
| Mods del workshop (FCS) | ✅ 74 `.mod` extraídos: 288 técnicas, 287 animaciones, 42 armas, 6.309 armaduras | `docs/mods-fcs.md`, `game/data/mods_index.json` |
| Animaciones de mods | ✅ 42 esqueletos, 2.579 filas, 997 nombres (821 nuevos); top 3 MCA/Nitoryu | `docs/anim-mods.md`, `scripts/workshop_anim.py` |
| Gradas de arma | ✅ 10 fabricantes y 29 modelos/materiales con mods de precio/peso/daño | `game/data/weapon_grades.json`, `docs/m1-grades.md` |
| Instancias de arma | ✅ tipo × fabricante × modelo, 99 checks; `Damage` las consume | `game/scripts/equipment.gd`, `docs/m1-instancias.md` |
| Símbolos de funciones | ⚠️ 771 candidatos de 7.630 (headers = build 1.0.68) | `re/kenshi/dumps/symbols.csv` |
| Godot M0 (feel) | ✅ máquina de estados + selector + arena + 56 suites de test (8.140 checks) | `game/` |
| Rig procedural | ✅ articulado por cajas (hombro-codo-mano) | `game/scripts/arena.gd` |
| Modelo low-poly propio | ✅ maniquí v2: 1.848 tris, 20 huesos, ropa y katana real de 1.246 m (152 tris) | `blender/make_m0_mannequin.py` → `game/assets/models/m0_mannequin.glb` |
| Retiming a los tiempos medidos | ✅ `Retimer` + clip retimeado + 40 tests | `game/scripts/retiming.gd`, `swing_clip.gd` |
| Poses del brazo en el `.glb` | ✅ flexión sagital medida y testeada (amago atrás / impacto adelante) | `game/scripts/bone_pose.gd`, `test_arm.gd` |
| Katana | ✅ empuñada (mango dentro de la mano) y hoja alineada al golpe | `blender/make_m0_mannequin.py` |
| Clip de hueso real | ✅ 12 tracks (5 poses, pico al 55 % del hesitate, yaw y cadera), 78 checks | `game/scripts/bone_clip.gd`, `test_bone_clip.gd` |
| Coreografía de la hoja | ✅ amago con la punta a y=1.55 y golpe a y=1.19, z=-1.47; barrido lateral 0.75 m | `bone_clip.gd` (`WRIST`, yaw) |
| Clip lateral propio | ✅ `kiriharai` medido: 75 checks, arco lateral 0.75 m, 13 tracks | `game/scripts/clip_lateral.gd`, `docs/m0-clip-lateral.md` |
| Selector de clip | ✅ **6 clips** cableados: 42 sagital / 17 descendente / 14 lateral / 2 pesado / 4 bigchop / 3 combo; **modo denso** (clips de 12-20 claves, ≤4.5°) | `game/scripts/clip_selector.gd`, `docs/m0-clips.md` |
| Clip descendente propio | ✅ 90 checks; el descendente queda en 17 de 82 al entrar los clips nuevos | `game/scripts/clip_downward.gd`, `docs/m0-clip-downward.md` |
| Clip de golpe pesado | ✅ `bigchopv2`: 6 poses, 13 tracks, punta a 2.62 m; 122 checks | `game/scripts/clip_bigchop.gd`, `docs/m0-clip-bigchop.md` |
| Clip `heavy downcut` | ✅ pico al 53 %, 6 poses, 13 tracks; 123 checks | `game/scripts/clip_heavy.gd`, `docs/m0-clip-heavy.md` |
| Clip combo | ✅ 7 poses, 13 tracks, **2 picos** en los dos impactos; 130 checks | `game/scripts/clip_combo.gd`, `docs/m0-clip-combo.md` |
| Clip denso | ✅ **14 bases** reconstruidas con 12-26 claves (≤4.5° en las marcas, 60-81 % menos claves que el volcado); 529 checks | `game/scripts/clip_fit.gd`, `docs/m0-clip-fit.md` |
| Pruebas de aceptación | ✅ presupuestos que fallan: fidelidad ≤5°, soak de 90 s sin NaN y 82 builds en 224/21,6 ms (tope 315/40) | `game/scripts/test_acceptance_clips.gd`, `test_soak_arena.gd`, `test_budget_perf.gd`, `docs/testing-aceptacion.md` |
| Pies plantados (IK) | ✅ apoyo 0→100 %, deriva 69→1,7 cm, pops de arranque corregidos; 154 checks | `game/scripts/clip_fit.gd`, `docs/m0-calidad-visual.md`, `docs/hojas/` |
| Cuerpo en el golpe | ✅ torso se inclina y la pierna derecha avanza; pies a <2 cm del suelo | `bone_clip.gd` (`SPINE`, `CHEST`, `THIGH_*`, `SHIN_*`) |
| Arena con el modelo | ✅ sin constantes de signo: la anima el `AnimationPlayer` | `game/scripts/arena_model.gd` |
| Arnés del test A/B ciego | ✅ etiqueta y orden desacoplados, tecla 4 "eran iguales", sin pares idénticos, `--rounds`; **instrucciones, progreso y resumen con p-valor en pantalla** | `game/scenes/ab_test.tscn`, `ab_test.gd`, `scripts/ab_summary.py`, `docs/m0-ab-como-votar.md` |
| Test A/B ciego | ⚠️ **primera ronda: 18 pares, measured 9 / uniform 9, p=1.0** (clip genérico). Ahora: 6 clips + 14 bases densas y 38 pares con `--mods`; falta el voto | `game/data/ab_results.csv`, `docs/m0-ab-como-votar.md` |
| Referencia de animación | ✅ 564 animaciones y 997k keyframes medidos; 14 clips de katana volcados; 3 desvíos grandes vs nuestro clip | `scripts/ogre_keyframes.py`, `docs/referencia-kenshi.md` |

## 3. Decisiones cerradas

| Decisión | Elección | Motivo |
|---|---|---|
| Motor | **Godot 4.7.2** | iteración rápida, `AnimationTree`, MIT |
| Gameplay | **GDScript**; C# solo para simulación pesada (M2) | velocidad de prototipado |
| Arte | **3D low-poly**, rigs propios | el feel lo dan los tiempos, no los triángulos |
| Arquitectura | **data-driven** (JSON de técnicas, slots de equipo) | igual que Kenshi: contenido = tablas |
| Referencia visual | extraer mallas/esqueletos **en local** (`re/kenshi/reference/`, ignorado) solo para medir | observar proporciones y poses sin reutilizar contenido |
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
│   ├── scripts/retiming.gd       mapa src_marks -> dst_marks + retime_animation
│   ├── scripts/swing_clip.gd     clip de golpe propio + muestreo
│   ├── scripts/bone_pose.gd      posar huesos del .glb (usa set_bone_pose, NO el setter de rotacion)
│   ├── scripts/arena_model.gd    arena con el .glb (Skeleton3D + BoneAttachment3D)
│   ├── scripts/shot_poses.gd     captura las 3 poses a PNG sin abrir el editor
│   └── assets/models/m0_mannequin.glb
├── blender/
│   ├── make_m0_mannequin.py      genera rig + malla + katana y exporta .glb
│   └── m0.blend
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
   regenerar con `--headless --editor --quit` **tras clonar y tras integrar
   scripts nuevos con `class_name`** (si no, las suites dan verde falso con
   "Identifier not found" y los checks no se ejecutan). En scripts headless
   usar `preload()` y evitar anotar tipos con `class_name`.
5. Los `.mod` de Kenshi guardan **solo campos cambiados** → merge campo a campo.
6. **El MCP de Ghidra ya no se lanza por sesión.** Antes cada cliente abría su
   propio `pyghidra-mcp` con lock exclusivo del proyecto: al abrir una segunda
   sesión, el lanzador mataba el servidor de la primera
   (`Connection closed: MCP server process exited with code 255`) y el lock
   quedaba huérfano. Ahora es **un único servidor persistente** por HTTP
   (`http://127.0.0.1:8765/mcp`) que arranca solo al iniciar sesión
   (`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\ghidra-mcp.vbs`).
   El lanzador stdio `ghidra-mcp.cmd` queda como plan B y **no mata procesos**.
   `re ghidra-fix` es alias de `re ghidra-restart`.
7. **`Skeleton3D.set_bone_pose_rotation()` rompe la jerarquía** en Godot 4.7.2
   con huesos cuyo `rest` local no es identidad (todos los que cambian de
   dirección respecto a su padre en un glTF: hombros, caderas…). Medido: pasar
   la rotación **identidad** desplazaba la mano 0.85 m. Usar siempre
   `set_bone_pose(bone, rest * R)` — está encapsulado en
   `game/scripts/bone_pose.gd` y lo vigila `test_arm.gd`.
8. Un `.glb` regenerado **no se reimporta** con `godot --headless -s script.gd`
   (el modo script no escanea imports). Hay que borrar
   `game/.godot/imported/<archivo>-*` y correr
   `godot --headless --editor --path game --quit`.
9. **`Animation.track_set_key_time()` reordena el track**, y `track_clear_keys()`
   no existe en 4.7. Retimear en el sitio corrompía el clip cuando el impacto
   medido pasaba de 1 s (`ma badpunch`: quedaba `0 / 0.013 / 1.0 / 1.5` en vez
   de `0 / 0.013 / 1.133 / 1.5`). `Retimer.retime_animation()` construye ahora
   un `Animation` **nuevo** y reinserta las claves ya ordenadas. Regresión en
   `test_retiming.gd` (`test_retime_keeps_order_when_dst_exceeds_src`).

## 7. MCPs activos (verificados)

| MCP | Arranque | Requisito | Estado |
|---|---|---|---|
| `ghidra` | **servidor único compartido**, `-t streamable-http` en `127.0.0.1:8765` | ninguno | ✅ conectado, 20 tools; `re ghidra-up` / `re ghidra-status` |
| `blender` | `uvx mcp-for-blender` | **Blender abierto** + addon `Connect` | ✅ conectado, 10 tools |
| `godot` | `uvx godot-editor-mcp` | **Godot abierto** + addon `godot_mcp` | ✅ conectado, 208 tools; puente verificado |
| `cloudflare` | remoto | — | ✅ (no usado en este proyecto) |

**MCP de Ghidra (servidor compartido, `pyghidra-mcp` 0.3.0):**
- Un solo proceso persistente: `pyghidra-mcp -t streamable-http -p 8765`
  sobre el proyecto `ghidra-projects\kenshi`; endpoint `http://127.0.0.1:8765/mcp`.
- Clientes: OpenCode (`"type": "remote"`) y Claude Code (`.mcp.json`,
  `"type": "http"`). Ninguno lanza el server, así que **ninguno mata al otro**.
- Arranque al iniciar sesión: `ghidra-mcp.vbs` en la carpeta Startup del usuario
  → `rea-tools\ghidra-server.ps1 -Action up`. Log: `rea-tools\ghidra-mcp.log`.
- Implementación: `rea-tools\ghidra-server.ps1` (ruta ASCII; `schtasks` no traga
  la `ñ`). El `scripts\ghidra-server.ps1` del repo es un delegador.
- Binario dentro del proyecto: `/kenshi_x64.exe-009699`.
- Al arrancar construye en segundo plano el índice Chroma del código
  (decompila todo el binario una vez); `code_indexed` pasa a `true` cuando
  termina. No bloquea la conexión ni las tools.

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
re game -Play       :: arena (rig procedural)
re game -Play -Model :: arena con el .glb del maniquí
re game -Play -AB   :: test A/B ciego (measured vs uniform), escribe CSV
re game -Test       :: 48 suites headless (combate + retiming + modelo + brazo + clip + dano + luchador + amago + instancias + mods + zonas + facciones + armadura + ia + selector + economia + escuadra + mundo + descendente + botin + calidad + dialogo + tratamiento + equipo + inventario + guardado + ia_enemiga + saludo + efectos + posiciones + perfil_facciones + clips nuevos + texto + clip denso + aceptacion + A/B + galeria + desmembramiento + protesis + combate auto + partida + pies + progresion + viaje)
re blender          :: Blender (addon MCP)
re ghidra-up        :: arranca el servidor MCP de Ghidra (HTTP 8765)
re ghidra-down      :: lo para
re ghidra-status    :: estado + log del MCP de Ghidra
re ghidra-restart   :: reinicia el servidor MCP de Ghidra
re ghidra-fix       :: alias de ghidra-restart (legado)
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
reales, selector por pesos, bloqueo con clash, combo, hit-stop, tests; retiming
funcional (mapa de tiempos + clip recortado a `playback_s`); modelo low-poly
propio con 20 huesos, katana empuñada; poses de brazo en plano sagital medidas y
testeadas (`bone_pose.gd` + `test_arm.gd`); **clip de hueso real** con 9 tracks
`ROTATION_3D` (brazo, torso y piernas), retimeado a los tiempos medidos, con la
hoja subiendo en el amago y el cuerpo acompañando el golpe (`bone_clip.gd` +
`test_bone_clip.gd`); y la arena con modelo ya animada por `AnimationPlayer`
(sin `ARM_SIGN`/`ELBOW_SIGN`).
Falta, en orden:
1. **A/B ciego ejecutado**: 18 pares, **measured 9 / uniform 9, p=1.0** (sagital
   2/6, descendente 7/12). No hay evidencia de que el reparto temporal se
   perciba con **un solo clip genérico**. La conclusión no es “el feel no es
   Kenshi”: es que hay que cambiar las **poses**, no solo los tiempos.
2. **Biblioteca de clips distintos**: ✅ **cableada** (6 clips; 42/17/14/2/4/3)
   y ✅ **clips densos** para las 5 bases (12-20 claves, ≤4.5°). La arena y el
   A/B ya eligen por técnica, no por un clip único. Falta repetir la votación
   con `--mods --rounds=3`.
3. **Segunda pasada del clip**: la hoja aún apunta abajo-adelante (el puño no
   permite más) y el paso no tiene IK; se ataca primero con datos.
3. **Autoría en Blender** (opcional): `m0.blend` puede generar el clip de origen
   y alimentar `BoneClip.source_animation()`; el retiming y los tests valen igual.

**M1 — fórmulas**: daño/armadura/bloqueo/escalado vía Ghidra o caja negra.
El **equipo ya está volcado**: 48 armas (36 jugables) y 144 armaduras con mods,
con exportador reproducible y validador (`docs/m1-equipo.md`). Falta la tabla
clase × material → resistencia (no está en ningún CSV), la escala de `reach` y
el nivel de calidad aplicado: eso vive en el binario.
El **esqueleto de daño** ya existe (`damage.gd` + `test_damage.gd`): constantes
medidas (20→100 por skill, ×0.75, resistencia ±0.5) y fórmula marcada como
hipótesis hasta que el carril F la confirme en Ghidra (`docs/m1-dano.md`).
Los **skills y atributos** también están extraídos (33 skills, 51 plantillas
`STATS`, 54 razas, 647 personajes; `docs/m1-skills.md`), pero aún no los consume
el juego.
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
| 2026-11-29 | **repo git inicializado** (primer commit) + `re ghidra-fix` para el lock huérfano |
| 2026-11-29 | **Retiming** implementado y testeado (40 checks, las 44 técnicas) |
| 2026-11-29 | **Maniquí low-poly propio** generado por script (204 tris, 20 huesos, katana en `hand.R`) |
| 2026-11-28 | **MCP de Ghidra pasa a servidor único por HTTP** (8765): fin del lock por sesión y del `code 255` al abrir otra sesión; venv de `pyghidra-mcp` reinstalado limpio |
| 2026-11-29 | **Rig del brazo corregido**: la katana va empuñada (antes flotaba a 1.5 m) y las poses giran en el plano sagital; `set_bone_pose_rotation` se descarta por romper la jerarquía (ver trampa 7) |
| 2026-11-29 | **Clip de hueso real** (`bone_clip.gd`): 3 tracks `ROTATION_3D` (hombro/codo/muñeca) retimeados; la hoja sube +0.44 m en el amago; 5ª suite `test_bone_clip.gd` |
| 2026-11-29 | **Bug del retimer corregido**: `track_set_key_time` reordena y corrompía impactos > 1 s; ahora se reconstruye el `Animation` (regresión en `test_retiming.gd`) |
| 2026-11-29 | **Arnés del test A/B ciego** (`scenes/ab_test.tscn`): measured vs uniform, orden al azar, CSV; verificado en modo `--auto` |
| 2026-11-29 | **A/B afinado**: solo katanas por defecto (`--all` para las 44), control con el mismo número de poses (no compara contenido), `R` repite el mismo orden, CSV con `hesitate_frac`/`impact_frac`/`same_timing` |
| 2026-11-29 | **Clip de cuerpo**: 9 tracks (brazo + torso + piernas); el torso se inclina y la pierna derecha avanza en el impacto, pies a <2 cm del suelo; 47 checks |
| 2026-11-29 | **Equipo M1** (carril B): 19 armas + 94 armaduras a JSON; `armour.csv` era producción y la ropa está en `type_3.csv`; exportador + validador; sin descripciones de Kenshi |
| 2026-11-29 | **Daño M1 (esqueleto)**: constantes medidas de `type_27` + fórmula hipótesis marcada; 46 checks de invariantes; la tabla clase×material queda para Ghidra (carril F) |
| 2026-11-29 | **Catálogo de mecánicas** (carril C): 62 mecánicas en 7 familias, estados y top-10; cuatro nombres de archivo del volcado mienten (`characters.csv`=BUILDING, etc.) |
| 2026-11-29 | **Maniquí v2** (carril D): 1.848 tris, manos/pies/cara, ropa por placas y katana de 96 tris; rig y agarre intactos; `test_model` ahora propaga el exit code |
| 2026-11-29 | **Equipo con mods** (carril B): 68 filas → 48 armas y 257 → 144 armaduras; categorías corregidas (polearm=8, unarmed=5); bonus negativos admitidos |
| 2026-11-29 | **Referencia medida** (carril E): parser de keyframes OGRE verificado (564 animaciones, 997k keyframes); nuestro clip desvía 69° en el amago, 34° en el torso y 50° en la rodilla |
| 2026-11-29 | **A/B v2**: etiqueta A/B y orden de presentación independientes; tecla 4 "eran iguales"; pares idénticos excluidos; `--rounds=N`; el analizador detecta sesgo de posición |
| 2026-11-29 | **A/B ciego (18 pares)**: measured 9 / uniform 9, p=1.0 (sagital 2/6, descendente 7/12). El tiempo solo no se percibe con un clip genérico: se pivota a una biblioteca de clips distintos |
| 2026-11-29 | **Combate con consecuencias** (carril J): `fighter.gd` con HP/skills/bloqueo, daño y KO en la arena, HUD; 7 suites (48 checks de luchador); HP y absorción de bloqueo provisionales |
| 2026-11-29 | **Amago medido** (carril J): ventana `[0, hesitate_s)` con estados `FEINT`/`CANCELLED`; 51 checks; 8 suites. `cancel_after_s` es la salida de la cola, no la renuncia |
| 2026-11-29 | **Mods del workshop** (carril K): 74 `.mod` extraídos; 288 técnicas nuevas (Nitoryu 38 usables ya), 42 armas, 6.309 armaduras; artefacto `Human→Greenlander` en 17 mods |
| 2026-11-29 | **Clip v2** (carril I): 5 poses con pico al 55 % del hesitate, yaw de pecho, cadera −0.145 m y pies plantados; desvíos 69→2.4° (amago), 34.5→5.3° (torso), 50→9.5° (rodilla); 78 checks |
| 2026-11-29 | **Daño v2** (carril L): fórmula de Ghidra aplicada (topes 15/75, corte por skill, contundente por fuerza, perforante con suelo +10, armadura 0..0.9/0..0.8, stun); 107 checks |
| 2026-11-29 | **Gradas de arma** (carril M): 10 fabricantes y 29 modelos, merge base+mods; `level`, `price/weight/cut/blunt` mods; validador con 13 negativos |
| 2026-11-29 | **Animaciones de mods** (carril H): 42 esqueletos, 2.579 filas, 821 nombres nuevos; cero solape con las espadas vanilla; el impacto real cae al 47–63 %, no al 77 % del FCS |
| 2026-11-29 | **Instancias de arma** (carril Q): tipo × fabricante × modelo con `cut/blunt/weight/price_mod`, `strength_required` recalculado y 99 checks; `Damage` las consume |
| 2026-11-29 | **Tabla de armadura y reach** (carril N): clase × material (0.4–1.0 / 0.00–0.85), perforante en % y `reach = 0.05 × length`; la armadura pasará de 0 a proteger |
| 2026-11-29 | **Vida por zona** (carril J+): 7 partes con fracciones, `affects skills/move`, `death`/`severance`, stun/KO; 112 checks |
| 2026-11-29 | **Retarget** (carril U): clip de MCA a los 20 huesos, 19 mapeados; arcos y tiempos exactos (37 checks); sirve de referencia, no se hornea |
| 2026-11-29 | **Facciones/IA** (carril T): 103 facciones, 967 escuadras, 220 paquetes de IA y 202 relaciones; 87 checks. `type_63` no son escuadras únicas; 3 parejas de relación se contradicen |
| 2026-11-29 | **Armadura y reach** (carril V): tabla clase×material en `damage.gd` (katana 15 → 14.4 cloth / 3.5 plate), slot 8, calidad y `reach` en metros; 255 checks |
| 2026-11-29 | **Clip lateral** (carril W): `katana_kiriharai` medido (1.667 s, pico 59.4 %, arco 0.89 m); clip propio de 13 tracks, arco 0.75 m, 75 checks. Se elige por técnica en AA |
| 2026-11-29 | **Armadura por piezas** (carril J++): 5 slots reales, una pieza por parte por cobertura, stun por pieza; HP 150 a escala del daño nuevo; 94 checks |
| 2026-11-29 | **MedicalSystem** (carril X): no hay tirada de parte; la técnica trae `limb` (4 = sin parte); KO por sangre a −25 con 75 s; piernas/brazos por bitmask; `knockout time base` no se usa |
| 2026-11-29 | **Árbitro de IA** (carril Z): composición por facción/rol, líder, `attack_slots` (3 provisional + raciales) y goals; 109 checks |
| 2026-11-29 | **Selector de clip** (carril AA): 14 técnicas laterales (2 base + 12 Nitoryu) usan `ClipLateral`; arena y A/B anotan `clip`; 89 checks |
| 2026-11-29 | **Slots y topes medidos** (carril Z+): `max num attack slots` = 1 (humano; beak 3, leviathan 4), tope de escuadra 10, facción 30; 133 checks |
| 2026-11-29 | **Economía** (carril AB): 541 items, 159 listas, 327 tiendas y 21 grupos de loot; precio con margen medido y supuestos marcados; 113 checks |
| 2026-11-29 | **Limb y KO** (carril J+++): `limb` 0..4 por técnica manda en la parte golpeada (11 de 44), KO por sangre 75 s, piernas/brazos deshabilitados; 144 checks |
| 2026-11-29 | **Arena 1 vs N** (carril AD): escuadra del árbitro, máximo de atacantes por `attack_slots`, rotación al KO y HUD de escuadra; 51 checks |
| 2026-11-29 | **Balance medido** (carril AE): simulador de 1000 duelos; TTK 10 golpes / 24 s, pero 91.5 % de KO por stun; bloqueo 59 % y dos defectos en `fighter.gd` (stun de bloqueo y brazo destruido) |
| 2026-11-29 | **Mallas OGRE** (carril AC): parser propio, 554/554 mallas; katana real 1.18–1.27 m, hoja 4.3–4.7 cm, guarda 10–11 cm; confirma 0.1 m/unidad |
| 2026-11-29 | **Arreglos de balance** (carril J++++): stun de bloqueo al 25 %, brazo destruido no ataca, KO por stun apagado; TTK 22 golpes / 55 s y KO 42 % vida / 58 % parte / 0 % stun |
| 2026-11-29 | **Katana real** (carril AH): 1.246 m total, hoja 0.968 m, guarda 0.110 m, 152 tris; `.glb` 181 KB; sin tocar rig ni tests |
| 2026-11-29 | **Tercer clip** (carril AF): descendente `zangeki1` (90 checks); selector 26 descendente / 14 lateral / 42 sagital de 82 |
| 2026-11-29 | **KO por sangre** (carril J+++++): 150 de sangre, −25, 75 s + heridas, `bleed_mult`; sim 56 % sangre / 40 % órgano / 4 % vida / 0 % stun |
| 2026-11-29 | **Botín en arena** (carril AK): tier por rol, tirada única al caer, HUD y reset sin repetir; 68 checks |
| 2026-11-29 | **Calidad de armadura** (carril AJ): 151 specs de ropa, 4 materiales y 144 armaduras; instancia 0–100 con `level_bonus`; 133 checks |
| 2026-11-29 | **Diálogo M3** (carril AI): 1.904 diálogos, 22.828 líneas, 21.179 acciones y 293 paquetes; sin texto de Kenshi; 135 checks |
| 2026-11-29 | **Tratamientos** (carril AM): venda corta sangrado, botiquín cura partes, cargos por skill médica, tecla `H`; 121 checks |
| 2026-11-29 | **Comparación de clips** (carril AL): 78 checks; los 3 fallan guardia/amago (15 deltas duros), pero el descendente copia el impacto (codo −2.3°) |
| 2026-11-29 | **Equipo instanciado** (carril AO): arma con grada y armadura con calidad 0–100 dentro del luchador; 124 checks |
| 2026-11-29 | **Inventario** (carril AQ): recogida del botín, equipar desde inventario y serializar estado; 155 checks |
| 2026-11-29 | **Mapa M3** (carril AN): `leveldata` resuelto; 403 colocaciones, 172 pueblos medidos y 15.580 edificios; 403/403 cruzan con `towns.json` |
| 2026-11-29 | **Clip descendente calibrado** (carril AP): guardia simétrica y codo plegado; marcas 6.39→4.04, curva 5.91→3.79, duros 5→3 |
| 2026-11-29 | **Guardado/carga** (carril AR): v1 versionado con equipo, inventario y mundo; 168 checks |
| 2026-11-29 | **Guardado v2** (carril AR+): condición de combate (vida por parte, sangre, stun, KO), migración v1→v2; 351 checks |
| 2026-11-29 | **Clip sagital calibrado** (carril AU): 3.33→1.39 marcas, 6.07→4.53 curva; 1 delta duro (6 en total, antes 15) |
| 2026-11-29 | **IA enemiga** (carril AV): approach/attack/block/retreat con alcance y slots medidos; la escuadra P2 pelea y bloquea; 94 checks |
| 2026-11-29 | **Saludo NPC** (carril AW): elige línea del grafo por facción/relación, opciones en HUD con `T`, sin texto de Kenshi; 130 checks |
| 2026-11-29 | **Enums de diálogo** (carril AX): 81 condiciones, 60 acciones, 8 hablantes y comparadores; 151/151 valores con nombre |
| 2026-11-29 | **Enums cableados** (carril AX+): 49/81 condiciones evaluables (`==/< />`, booleanas, `who`, `target`), 31 con `sin_cuerpo`; 3.089 checks |
| 2026-11-29 | **Efectos de diálogo** (carril AY): relación, dinero, items, lock y fin; 131 checks; dinero/lock aún en sesión |
| 2026-11-29 | **Posiciones en world_map** (carril AS2): distancia, más cercano, radio y zona sobre 403 colocaciones; 177 checks |
| 2026-11-29 | **Mundo colombiano** (carril AZ): tono serio, La Pausa, 6 regiones, 12 facciones y 8 asentamientos; **facciones > razas**; tema validado |
| 2026-11-29 | **Facciones en combate** (carril BA): doctrina + multiplicadores 0.9–1.1; Velados no retroceden y Tóxicos huyen; 186 checks |
| 2026-11-29 | **Regiones** (carril BC): 6 regiones con cajas/corredor del río; 275 pueblos y 624 zonas asignados; 17 negativos en el validador |
| 2026-11-29 | **Texto colombiano** (carril BD): 504 líneas originales, 12 facciones × 6 contextos × 7; validador con 19 negativos |
| 2026-11-29 | **Clip pesado** (carril BF): `heavy downcut` con pico al 53 % y 6 poses; distinto del descendente; 123 checks |
| 2026-11-29 | **Topónimos** (carril BB): 348/348 pueblos con nombre colombiano + 34 en reserva; 15 negativos |
| 2026-11-29 | **Clip `bigchop`** (carril BE): 6 poses, 13 tracks, punta a 2.62 m en el amago; 122 checks |
| 2026-11-29 | **Clip combo** (carril BG): 7 poses y 2 picos que caen en `impact_s`/`impact2_s`; 130 checks |
| 2026-11-29 | **Texto en el saludo** (carril BH): `TextPack` con hash propio y placeholders; la tecla `T` pinta la línea real; 144 checks (suite 35) |
| 2026-11-29 | **Selector de seis clips**: pesado, bigchop y combo cableados (42/17/14/2/4/3 de 82); la suite 13 los contrasta contra los JSON |
| 2026-11-29 | **Clips densos** (carril BI): 5 animaciones base muestreadas de la referencia con 12-20 claves y ≤4.5° en las marcas; el selector los usa y cae al clip de 5 poses si no hay volcado |
| 2026-11-29 | **A/B legible** (carril BK): instrucciones antes del par, progreso, tecla R para repetir y resumen con p-valor en pantalla |
| 2026-11-29 | **Pruebas de aceptación** (carril BL): 3 suites con presupuesto (fidelidad, soak 90 s, CPU) que fallan si la calidad baja |
| 2026-11-29 | **14 bases densas** (carril BJ): `chop down static`, `heavy swing`, `desperate attack` y los 6 bloqueos; `bigchopv2` baja de 17.4° a 8.0° con 26 claves |
| 2026-11-29 | **Construcción densa optimizada** (carril BJ): de **972 a 224 ms** (caché de intervalos, una cadena mundial por clave, candidatos 3×→1×); la fidelidad incluso mejora (p95 de bigchopv2 8.1→5.2°) |
| 2026-11-29 | **Combate semiautomático** (carril BR): órdenes + personaje que ataca, bloquea y amaga solo; cadencia medida 1.51 s; 99 checks |
| 2026-11-29 | **Modo partida** (carril BO): 3 orígenes, campamento, reclutar, guardar; 252 checks |
| 2026-11-29 | **Prótesis** (carril BP): 12 modelos por miembro, pérdida al destruirse; 277 checks · **desmembramiento visible** (BQ): 172 checks |
| 2026-11-29 | **Auditoría visual** (carril BT): 8 de 14 bases suspenden por apoyo, deriva, hoja o pops; corrige el carril BS |
| 2026-11-29 | **Pies plantados** (carril BS): IK de 2 huesos por clave; apoyo 0→100 %, deriva 69→1,7 cm, pops de arranque a 0 y hoja fuera del torso; hojas antes/después en `docs/hojas/` |
| 2026-11-29 | **Progresión y viaje** (carril BU): skills por uso (1–100) y viaje con destinos, días y encuentros por facción; 302 checks |
| 2026-11-29 | **Normalizador de kits** (carril BZ): escala/pivote/orientación a 1 u = 1 m con manifiesto y auditoría; 219 checks |
| 2026-11-29 | **Ciclo de caminar** (carril BX): IK de 2 huesos, 0,1 mm de deriva, 100 % de apoyo, bucle 0,000° y andar/correr; 138 checks |
| 2026-11-29 | **Armas propias** (carril BY): 7 mallas en Blender con medidas y validador de forma (450 checks); peinilla curva con vientre a 3/4 y punta roma |
| 2026-11-29 | **Arma visible** (carril CA): lo equipado se empuña de verdad, se oculta la katana fija y se suelta si amputan el brazo; 169 checks |
| 2026-11-29 | **Inventario de mods** (carril CC): 75 mods, 394 mallas medidas, 42 esqueletos y 2.579 clips indexados; 34.104 checks |
| 2026-11-29 | **Integración** (carril CE): matriz de 44 mecánicas; tiendas reales (872 refs), diálogo con estado (18 condiciones) y reputación en encuentros; 130 checks |
| 2026-11-29 | **Plaza jugable** (carril CB): Quebrada Verde 64×64 m con kit CC0 normalizado, 3 NPCs y encuentro; 89 checks |
| 2026-11-29 | **Armaduras propias** (carril CD): 37 piezas × 3 calidades, ropa × 6 facciones y 3 cuerpos, ≤492 tris; 1.823 + 609 checks |
| 2026-11-30 | **Armadura visible** (carril CF): slot → huesos, cuerpo por complexión y ocultación del `M0_Body`; 150 checks; el render monta el arma equipada (+22) |
| 2026-11-30 | **Prótesis instalables** (CE): tecla `9`, reglas del motor, consumo del ítem y guardado; 180 checks; `origins.json` corregido |
| 2026-11-30 | **Pose de guardia** (CG): mano a 1,10 m, hoja a 34,8°, punta a 1,72 m y 1,22 m por delante; arena, plaza y campamento la usan; 83 checks |
| 2026-11-29 | **Skills/atributos** (carril G): 33 skills en 13 familias, 51 plantillas `STATS`, 54 razas y 647 personajes; rango real 0–3000 con outliers marcados (no se recortan); el juego aún no los consume |

## 13. Handoff — cerrar y retomar

**Estado al cerrar:** 2026-11-29. Base verde: `re game -Test` → `== TODO OK ==`,
`== RETIMING OK ==`, `== MODELO OK ==`, `== BRAZO OK ==`, `== CLIP HUESO OK ==`,
`== DANO OK ==` (exit 0). Todo está persistido en archivos; no hay estado solo en la sesión.

### Qué pegarle a la sesión nueva

> Proyecto: `C:\Users\Usuario\Desktop\colombian postaapocalñlipse`.
> Lee `MEMORIA.md` y `CLAUDE.md` antes de tocar nada.
> Verifica con `re game -Test` (48 suites, todas `OK`, exit 0).
> Siguiente tarea: pasar el test A/B ciego con `re game -Play -AB` y mirar
> `game/data/ab_results.csv` (measured debe ganar a uniform).
> MCPs: `ghidra` (servidor HTTP compartido, `re ghidra-status`), `blender`, `godot`;
> el de Godot necesita el editor abierto y
> `godot_enable_toolset("animation,scene_edit,scripts,runtime,project,scene_3d")`.

### Checklist de arranque (2 minutos)

1. `re game -Test` → TODO OK / RETIMING OK / MODELO OK / BRAZO OK / CLIP HUESO OK / DANO OK / LUCHADOR OK / AMAGO OK / INSTANCIAS OK / MODS OK / ZONAS OK / FACCIONES OK / ARMADURA OK / IA ESCUADRA OK / CLIP SELECTOR OK / ECONOMIA OK / ESCUADRA OK / MUNDO OK / CLIP DESCENDENTE OK / BOTIN OK / CALIDAD ARMADURA OK / DIALOGO OK / TRATAMIENTO OK / EQUIPO LUCHADOR OK / INVENTARIO OK / GUARDADO OK / IA ENEMIGA OK / SALUDO OK / EFECTOS OK / MAPA POSICIONES OK / PERFIL FACCIONES OK / CLIP PESADO OK / CLIP BIGCHOP OK / CLIP COMBO OK.
2. `re ghidra-status` → servidor de Ghidra ARRIBA (si no, `re ghidra-up`).
3. Solo si se usa el MCP de Godot: `re game` (editor abierto) y habilitar toolsets.
4. Solo si se modela: Blender → `N` → **MCP for Blender** → Connect
   (también se puede generar el modelo sin GUI con `blender -b -P ...`).

### Pendiente exacto (en orden)

1. **Test A/B ciego** (criterio de salida de M0): `re game -Play -AB`.
   Es a ojo y con teclado; el arnés ya está verificado. Protocolo y muestra
   pre-registrados en `docs/m0-ab-protocolo.md` (por defecto `--rounds=3`,
   14/18 para p<0.05); al terminar, `python scripts/ab_summary.py`.
2. **Segunda pasada del clip** (si el A/B no convence): la hoja apunta
   abajo-adelante por el agarre y el paso no tiene IK.
3. **M1 (carril B, en paralelo)**: armas/armaduras a JSON y fórmula de daño.

### Qué sobrevive al cerrar

- `rea-tools` (Godot, Blender, uv, JDK, Ghidra, MCPs) queda instalado.
- MCPs y skills están en archivos de configuración, no en la conversación.
- `.mcp.json` y `CLAUDE.md` están en la raíz del repo; `MEMORIA.md` es la fuente
  de verdad.
- Lo único no versionado son binarios y dumps (`re/*/dumps`, `tools/`), que se
  pueden regenerar con los scripts.
