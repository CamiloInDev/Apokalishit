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
- **Equipo M1**: 48 armas (36 jugables) + 144 armaduras con mods, con exportador
  reproducible y validador (`game/data/weapons.json`, `armors.json`,
  `docs/m1-equipo.md`).
- **Daño M1**: fórmula de Ghidra + tabla clase×material y `reach` implementados
  (katana 15 → 14.4 cloth / 3.5 plate; `reach = 0.05 × length`), con capacidad
  por zona, stun y slot 8; 255 checks (`game/scripts/damage.gd`,
  `docs/m1-dano.md`).
- **Godot 4.7 M0 funcionando**: máquina de estados + selector por pesos + arena
  con rig articulado. 54 suites headless en verde, 7.857 checks (`re game -Test`).
- **Retiming** implementado: mapa de tiempos `src_marks → dst_marks` y
  `retime_animation()` sobre cualquier `Animation` (`game/scripts/retiming.gd`).
- **Clip de hueso real**: 12 tracks (5 poses con pico al 55 % del hesitate, yaw
  de pecho y cadera), retimeados por técnica; la hoja sube en el amago y el
  cuerpo acompaña el golpe (`game/scripts/bone_clip.gd` + `test_bone_clip.gd`,
  78 checks).
- **Clip lateral propio**: `kiriharai` medido y recreado (13 tracks, arco
  lateral 0.75 m, 75 checks; `game/scripts/clip_lateral.gd`,
  `docs/m0-clip-lateral.md`). El selector por técnica está en AA.
- **Selector de clip**: 6 clips por técnica — 42 sagital / 17 descendente /
  14 lateral / 2 pesado / 4 bigchop / 3 combo de 82 (`clip_selector.gd`,
  `docs/m0-clips.md`).
- **Clips densos**: **14 bases** (ataques y bloqueos) reconstruidas desde la
  referencia medida con 12–26 claves por hueso (≤4.5° en las marcas). El
  selector los usa y, sin el volcado local, cae al clip de 5 poses
  (`game/scripts/clip_fit.gd`, `docs/m0-clip-fit.md`, 529 checks).
- **Pruebas de aceptación**: 3 suites con presupuesto que **fallan** si baja la
  calidad: fidelidad (≤5° en marcas, p95 ≤12°), soak de 90 s sin NaN y 82
  builds en **224 ms frío / 21,6 ms caliente** (topes 315/40)
  (`docs/testing-aceptacion.md`).
- **Combate semiautomático**: órdenes (`1..N`/click objetivo, `ESPACIO` atacar,
  `F` mantener, `R` retirar, `M` manual); el personaje se acerca, elige técnica
  por pesos, bloquea por skill y amaga solo (`player_controller.gd`,
  `walk_clip.gd` provisional, `docs/m2-control.md`, 99 checks).
- **Modo partida**: 3 orígenes (uno **sin nada**), campamento con día, dinero,
  roster, vender, comprar, tratar, **reclutar**, pelear, guardar; muerte = fin
  (`run_state.gd`, `run_loop.gd`, `camp.tscn`, `docs/m3-partida.md`, 252 checks).
- **Prótesis robóticas**: 12 modelos (3 calidades × 4 miembros), solo en parte
  amputada, con penalización y pérdida (`prosthetics.gd`,
  `docs/m1-protesis.md`, 277 checks).
- **Amputación visible**: miembro escalado a cero, muñón en la articulación y
  resto en el suelo (`limb_visual.gd`, `docs/m2-desmembramiento.md`, 172 checks).
- **Auditoría visual**: mide contacto del pie, deriva, penetración de la hoja y
  pops; hoy **suspenden 8 de 14 bases** y el carril BS las corrige
  (`visual_audit.gd`, `docs/testing-visual.md`).
- **Armaduras propias**: 37 piezas por slot × 3 calidades + ropa base × 6 facciones + 3 cuerpos, ≤492 tris, catálogo en `armor_meshes.json` (`make_armor_factory.py`, `docs/m1-armaduras-propias.md`, 1.823 + 609 checks).
- **Arma visible**: el maniquí empuña la malla del arma **equipada** (7 mallas propias, tabla `assignments`), oculta la katana integrada y suelta el arma si amputan el brazo derecho (`weapon_visual.gd`, `docs/m1-arma-visible.md`, 169 checks).
- **Ciclo de caminar**: IK de 2 huesos con **0,1 mm de deriva** en el pie de apoyo, 100 % de contacto, bucle sin costura (0,000°) y andar/correr; transición con mezcla de 0,12–0,15 s (`walk_cycle.gd`, `docs/m0-caminar.md`, 138 checks). Sustituye el paso provisional.
- **Progresión**: skills suben usándolas (1–100, curva de diseño) y se guardan
  por luchador (`progression.gd`, `docs/m3-progresion.md`, 132 checks).
- **Viaje**: 4–6 destinos por distancia real, días de marcha y encuentros
  deterministas por región/facción (`travel.gd`, `docs/m3-viaje.md`, 170 checks).
- **Normalizador de kits**: escala, pivote y orientación a 1 u = 1 m con
  manifiesto y auditoría (`blender/kit_normalize.py`, `docs/assets-normalizado.md`).
- **Pies plantados**: IK de 2 huesos al construir el clip; apoyo 74→100 %,
  deriva 69→1,7 cm, pops de arranque corregidos, hoja fuera del torso
  (`clip_fit.gd`, `docs/m0-calidad-visual.md`, `docs/hojas/` antes/después,
  154 checks).
- **Clip descendente**: `zangeki1` recreado (90 checks); con los seis clips el
  descendente queda en 17 de 82 (`clip_downward.gd`,
  `docs/m0-clip-downward.md`).
- **Clip pesado**: `heavy downcut` con pico al 53 % y 6 poses, distinto del
  descendente (`game/scripts/clip_heavy.gd`, `docs/m0-clip-heavy.md`, 123 checks).
- **Clip `bigchop`**: 6 poses, 13 tracks, punta a 2.62 m en el amago
  (`game/scripts/clip_bigchop.gd`, `docs/m0-clip-bigchop.md`, 122 checks).
- **Clip combo**: 7 poses, 13 tracks, **dos picos** que caen en `impact_s` e
  `impact2_s` (`game/scripts/clip_combo.gd`, `docs/m0-clip-combo.md`, 130 checks).
- **Arnés del test A/B ciego**: `re game -Play -AB` (measured vs uniform;
  etiqueta y orden desacoplados, tecla 4 "eran iguales", `R` repite el par,
  `--rounds=N`; instrucciones, progreso y resumen con p-valor **en pantalla**;
  votos a `game/data/ab_results.csv`, guía en `docs/m0-ab-como-votar.md`). Falta el
  voto humano.
- **Modelo low-poly propio**: maniquí v2 de 1.848 tris, 20 huesos, manos/pies/cara,
  ropa por placas y **katana real de 1.246 m** (152 tris) en `BoneAttachment3D`,
  generado por script (`blender/make_m0_mannequin.py`).
- **Blender + MCP** instalados; se puede modelar por CLI (`blender -b -P ...`)
  sin GUI ni addon.
- **Símbolos Ghidra**: solo 771 de 7.630 son candidatos válidos (headers = build
  1.0.68). No confiar sin verificar.
- **Referencia medida**: parser de keyframes OGRE (`scripts/ogre_keyframes.py`):
  564 animaciones, 997k keyframes, 14 clips de katana volcados y medidos. Nuestro
  clip desvía 69° en el amago, 34° en el torso y 50° en la rodilla
  (`docs/referencia-kenshi.md`).
- **Skills/atributos M1**: 33 skills (13 familias), 51 plantillas `STATS`, 54 razas
  y 647 personajes en JSON (`game/data/skills.json`, `stat_presets.json`,
  `race_stats.json`, `docs/m1-skills.md`). El juego aún no los consume.
- **Mods del workshop**: 74 `.mod` extraídos (`docs/mods-fcs.md`): 288 técnicas
  nuevas, 287 animaciones, 42 armas y 6.309 armaduras; índice en
  `game/data/mods_index.json`. Nitoryu aporta 38 técnicas usables ya.
- **Gradas de arma**: 10 fabricantes y 29 modelos/materiales con mods de precio,
  peso y daño (`game/data/weapon_grades.json`, `docs/m1-grades.md`).
- **Instancias de arma**: tipo × fabricante × modelo con `cut/blunt/weight/price`
  aplicados y `strength_required` recalculado (`game/scripts/equipment.gd`,
  `docs/m1-instancias.md`, 99 checks).
- **Vida por zona**: 7 partes con fracciones, `affects skills/move`, `death` y
  `severance`, stun/KO (`game/scripts/fighter.gd`, `docs/m2-combate.md`).
- **Armadura por piezas**: 5 slots reales (head/body/legs/feet/shirt), una pieza
  por parte por cobertura, stun por pieza; HP 150 a escala del daño nuevo
  (94 checks, `game/scripts/fighter.gd`).
- **MedicalSystem medido**: no hay tirada de parte; la técnica trae `limb`
  (4 = sin parte), KO a −25 con 75 s y piernas/brazos por bitmask
  (`docs/m1-formula-ghidra-3.md`).
- **Armadura y reach medidos**: tabla clase×material y `reach = 0.05 × length`
  integrados en `damage.gd` (`docs/m1-formula-ghidra-2.md`).
- **Retarget de referencia**: clip de MCA a nuestro rig (19/20 huesos, arcos y
  tiempos exactos; 37 checks). Solo referencia: no se hornea en el juego
  (`scripts/retarget_mca.py`, `docs/anim-retarget.md`).
- **Facciones/IA M2**: 103 facciones, 967 escuadras y 220 paquetes de IA con
  202 relaciones (`game/data/factions.json`, `squads.json`, `ai_packages.json`,
  `docs/m2-facciones.md`); falta la tabla de enums de `AI_TASK` y el estado de
  mundo.
- **Árbitro de IA**: composición por facción/rol, líder, `attack_slots` medidos
  (1 + racial; beak 3, leviathan 4) y topes 10/30 (`game/scripts/ai_director.gd`,
  `docs/m2-ia.md`, 133 checks).
- **Economía M2**: 541 items, 159 listas de vendedor, 327 tiendas y 21 grupos de
  loot; precio con margen medido y supuestos marcados (`game/data/economy.json`,
  `game/scripts/economy.gd`, `docs/m2-economia.md`, 113 checks).
- **Limb/KO**: `limb` 0..4 por técnica manda la parte golpeada (11 de 44), KO
  por sangre 75 s y piernas/brazos deshabilitados (`game/scripts/fighter.gd`,
  `docs/m2-combate.md`, 144 checks).
- **Arena 1 vs N**: escuadra del árbitro, máximo de atacantes por `attack_slots`
  y rotación al KO (`game/scripts/arena_model.gd`, 51 checks).
- **Balance medido**: simulador de duelos con el motor real; TTK 17 golpes /
  45 s y KO 56 % por sangre, 40 % por órgano, 4 % por vida, 0 % por stun
  (`docs/m2-balance.md`, `game/scripts/sim_combat.gd`, 59 checks).
- **Botín en arena**: tier por rol, tirada única al caer y reset sin repetir
  (`game/scripts/arena_model.gd`, `docs/m2-economia.md`, 68 checks).
- **Calidad de armadura**: 151 specs, 4 materiales y 144 armaduras; instancia
  0–100 con `level_bonus` (`game/data/armor_grades.json`,
  `game/scripts/equipment.gd`, `docs/m1-armor-grades.md`, 133 checks).
- **Mallas de referencia**: parser OGRE propio (554 mallas, 75 checks): katana
  1.18–1.27 m, hoja 4.3–4.7 cm, guarda 10–11 cm; 0.1 m/unidad confirmado
  (`scripts/ogre_mesh.py`, `docs/anim-mesh.md`).
- **Pueblos M3**: 348 pueblos, 151 con guarnición y 293 con población; modelo
  `world_map.gd` (`game/data/towns.json`, `docs/m3-mundo.md`, 139 checks).
- **Diálogo M3**: 1.904 diálogos, 22.828 líneas y 293 paquetes **sin texto de
  Kenshi** (`game/data/dialogue.json`, `game/scripts/dialogue.gd`,
  `docs/m3-dialogo.md`, 135 checks).
- **Tratamientos**: venda corta el sangrado, botiquín cura partes, cargos por
  skill médica; tecla `H` (`game/scripts/fighter.gd`, `docs/m2-combate.md`,
  121 checks).
- **Comparación de clips**: medida numérica vs la referencia (78 checks); los
  tres clips calibrados: sagital **1.39 marcas / 4.53 curva**, descendente
  4.04 / 3.79 y lateral 4.29 / 4.78; **6 deltas duros** en total
  (`scripts/compare_clips.py`, `docs/m0-comparacion.md`).
- **Equipo instanciado**: arma con grada (`katana@ancient/refitted_blade`) y
  armadura con calidad 0–100 dentro del luchador (`game/scripts/fighter.gd`,
  `docs/m2-combate.md`, 124 checks).
- **Inventario**: recogida del botín, equipar desde inventario y serializar el
  estado (`game/scripts/fighter.gd`, `docs/m2-economia.md`, 155 checks).
- **Mapa M3**: `leveldata` resuelto; 403 colocaciones, 172 pueblos medidos y
  15.580 edificios; cruce 403/403 con `towns.json` (`game/data/world_positions.json`,
  `docs/m3-mapa.md`).
- **Guardado/carga**: v2 versionado con equipo, inventario, mundo y estado de
  combate (vida por parte, sangre, stun, KO) y migración v1→v2
  (`game/scripts/game_state.gd`, `docs/m2-guardado.md`, 351 checks).
- **IA enemiga**: approach/attack/block/retreat con alcance medido, slots y
  cooldowns (`game/scripts/enemy_ai.gd`, `docs/m2-ia.md`, 94 checks).
- **Saludo NPC**: elige línea del grafo por facción/relación y muestra opciones
  con `T`, sin texto de Kenshi (`game/scripts/npc_talk.gd`,
  `docs/m3-dialogo.md`, 130 checks).
- **Enums de diálogo**: 81 condiciones, 60 acciones, 8 hablantes y comparadores;
  151/151 valores con nombre y **49/81 condiciones evaluables** con
  `world_state` (`game/data/dialogue_enums.json`, `docs/m3-dialogo-ghidra.md`);
  faltan los efectos y 31 condiciones sin cuerpo.
- **Efectos de diálogo**: relación, dinero, items, lock y fin
  (`game/scripts/dialogue_effects.gd`, `docs/m3-dialogo.md`, 131 checks).
- **Mundo colombiano**: tono serio ("La Pausa", año 61), 6 regiones, 12 facciones
  y 8 asentamientos; **facciones > razas** (`docs/m3-colombia.md`,
  `game/data/world_theme.json`). Las tres pedidas son Los Velados, Los Tóxicos
  y La Banda del Sur.
- **Facciones en combate**: doctrina + multiplicadores 0.9–1.1; los Velados no
  retroceden, los Tóxicos huyen (`game/scripts/faction_profile.gd`, 186 checks).
- **Posiciones**: `world_map` con distancia, más cercano, radio y zona sobre las
  403 colocaciones medidas (`game/scripts/world_map.gd`, 177 checks).
- **Regiones**: 6 regiones con cajas y corredor del río; 275 pueblos (172 medidos
  + 103 derivados) y 624 zonas asignados (`game/data/world_regions.json`,
  `town_regions.json`, `docs/m3-regiones.md`).
- **Texto colombiano**: 504 líneas originales por facción y contexto
  (`game/data/world_text.json`, `docs/m3-texto.md`); `TextPack` y la tecla `T`
  ya muestran la línea real (`game/scripts/text_pack.gd`, suite 35).
- **Topónimos**: 348/348 pueblos con nombre colombiano + 34 en reserva
  (`game/data/world_names.json`, `docs/m3-nombres.md`); falta consumirlos en el
  juego.
- **Animaciones de mods**: 42 esqueletos del workshop, 2.579 filas y 821 nombres
  nuevos (`docs/anim-mods.md`); top 3 MCA Extended, MCA y Nitoryu. El impacto
  visual cae al 47–63 %, no al 77 % del FCS.

## Reglas duras

1. Nunca copiar assets, modelos, animaciones ni código de Kenshi **al juego**.
   Sí se pueden extraer en local (`re/kenshi/reference/`, ignorado) para
   observarlos y medirlos: la referencia se estudia, no se reutiliza.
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
re game -Play -AB  :: test A/B ciego (katanas; ESC termina y escribe CSV).
                   ::   `--mods` = 38 pares (biblioteca completa, ~8 min);
                   ::   `--rounds=N` repite; `-DryRun` solo imprime el comando.
re game -Test     :: tests headless (combate + retiming + modelo + brazo + clip + dano + luchador + amago + instancias + mods + zonas + facciones + armadura + ia + selector + economia + escuadra + mundo + descendente + botin + calidad + dialogo + tratamiento + equipo + inventario + guardado + ia_enemiga + saludo + efectos + posiciones + perfil_facciones + clips nuevos + texto + clip denso + aceptacion)
re blender        :: abre Blender (MCP incluido)
re ghidra-up      :: arranca el servidor MCP de Ghidra (compartido, HTTP 8765)
re ghidra-down    :: lo para
re ghidra-status  :: estado + log del MCP de Ghidra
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
| `ghidra` | **servidor único compartido** en `http://127.0.0.1:8765/mcp` (`re ghidra-up`, autostart al iniciar sesión) | ninguno; el proyecto ya está analizado |
| `blender` | `uvx mcp-for-blender` (stdio) | **Blender abierto** con el addon conectado |
| `godot` | `uvx godot-editor-mcp` (stdio) | **Godot abierto** con el addon `godot_mcp` (ya habilitado) |

MCP de Ghidra: **no se lanza por sesión**. Antes cada cliente abría su propio
`pyghidra-mcp` con lock exclusivo del proyecto y, al abrir una segunda sesión, el
lanzador mataba el servidor de la primera (`Connection closed ... code 255`).
Ahora hay un solo proceso persistente y los clientes se conectan por HTTP; no
pueden matarse entre ellos. Nombre del binario en el proyecto:
`/kenshi_x64.exe-009699`. Direcciones = `0x140000000 + RVA`.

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
   generarlo con `--headless --editor --quit` tras clonar **y cada vez que se
   integran scripts nuevos con `class_name`** (si no, las suites arrancan sin
   error visible pero los `RunState`/`Origins`… no existen: "Identifier not
   found", checks que no se ejecutan y verde falso). En scripts headless,
   usar `preload()` y no anotar tipos con `class_name`.
5. Los `.mod` de Kenshi guardan **solo campos cambiados**: merge campo a campo
   (base + mods), nunca reemplazo por registro.
6. **`Skeleton3D.set_bone_pose_rotation()` rompe la jerarquía** en Godot 4.7.2
   si el `rest` local del hueso no es identidad (hombros, caderas…): incluso la
   pose identidad desplaza a los hijos. Usar `set_bone_pose(bone, rest * R)`,
   encapsulado en `game/scripts/bone_pose.gd`.
7. Un `.glb` regenerado **no se reimporta** en modo `-s`; hay que borrar
   `game/.godot/imported/<archivo>-*` y correr `--headless --editor --quit`.
8. **El MCP de Ghidra es un servidor compartido, no uno por sesión.** El
   proyecto Ghidra usa lock exclusivo; con dos `pyghidra-mcp` (uno por cliente)
   el segundo mata al primero. Por eso `ghidra` se declara como remoto
   (`http://127.0.0.1:8765/mcp`) y el lanzador stdio `ghidra-mcp.cmd` queda solo
   como plan B. Nunca volver a ponerlo en stdio en `.mcp.json` ni en
   `opencode.json`. La tarea de arranque es `%APPDATA%\...\Startup\ghidra-mcp.vbs`.

## Siguiente paso

1. **A/B ciego**: ejecutado con **18 pares → 9/9, p=1.0**. El reparto temporal
   solo no se percibe con un clip genérico: el siguiente paso es la **biblioteca
   de clips distintos** (BE/BF/BG), no repetir la votación.
2. **Biblioteca de clips** por animación base (`bigchopv2`, `heavy downcut`,
   `downward combo`, …): cada una con poses propias y luego repetir el A/B con
   `--mods --rounds=3`.
3. **M1 (carril B, en paralelo)**: armas/armaduras a JSON y fórmula de daño.

## Idiomas

Responder en **español**. Código y nombres de archivo en inglés o español
consistente con lo existente.
