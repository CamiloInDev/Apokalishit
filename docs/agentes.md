# Agentes en paralelo — carriles y protocolo

> Dos agentes trabajan el mismo repo. **Este archivo es el contrato**;
> `MEMORIA.md` sigue siendo la fuente de verdad del proyecto. Si hay conflicto,
> manda el código. Última actualización: 2026-11-29.

## Regla de oro

**Un agente = un worktree = una rama.** Nunca dos agentes en la misma carpeta:
el índice de git es único y un `git add -A` se lleva el trabajo del otro.

```bat
git worktree add "C:\Users\Usuario\Desktop\apokalishit-b" -b lane-b main
```

## Carriles

| Carril | Rama / carpeta | Archivos que posee | MCP |
|---|---|---|---|
| **A — feel M0** | `main` / repo original | `game/scripts/bone_clip.gd`, `ab_test.gd`, `arena_model.gd`, `swing_clip.gd`, `game/scenes/ab_test.tscn`, `game/scripts/test_bone_clip.gd` | **Godot editor** (9080) |
| **B — equipo M1** | `lane-b` / `Desktop\apokalishit-b` | `scripts/*.py`, `game/data/weapons.json`, `game/data/armors.json`, `docs/m1-equipo.md` | **Ghidra** (HTTP 8765) |
| **C — mecánicas** | `lane-c` / `Desktop\apokalishit-c` | `docs/mecanicas-catalogo.md`, `game/data/mechanics_index.json`, `scripts/validate_mechanics_index.py` | — |
| **D — maniquí v2** | `lane-d` / `Desktop\apokalishit-d` | `blender/make_m0_mannequin.py`, `game/assets/models/m0_mannequin.glb`, `blender/renders/` | Blender (solo CLI) |
| **E — referencia** | `lane-e` / `Desktop\apokalishit-e` | `scripts/ogre_*.py`, `docs/referencia-kenshi.md`, `re/kenshi/reference/` (ignorado) | — |
| **F — Ghidra M1** | `lane-f` / `Desktop\apokalishit-f` | `docs/m1-formula-ghidra.md` | **Ghidra** (HTTP 8765) |

Los assets de referencia (mallas, esqueletos, keyframes) se extraen **solo en
local** a `re/kenshi/reference/` (ignorado por git) para observar y medir. Nunca
se copian al juego ni se publican.

Compartidos (`MEMORIA.md`, `CLAUDE.md`, `README.md`, este archivo): **solo se
tocan al cerrar una tarea**, en un commit propio y corto. Nunca a mitad de obra.

## Protocolo de git

1. Al empezar y antes de empujar: `git pull --rebase origin main`.
2. **`git add <rutas>` explícitas. Prohibido `git add -A` y `git commit -a`.**
3. Commits pequeños con prefijo: `feat(M0):`, `data(M1):`, `docs:`, `test:`.
4. Nunca `push --force`; nunca reescribir `main` (las ramas de carril sí se
   pueden rebasar).
5. Al terminar: actualizar `MEMORIA.md §13` y la tabla de estado de este
   archivo (qué, tests, qué queda, hora), commit y push.
6. Si dos carriles necesitan el mismo archivo, **no se toca**: se anota aquí
   como reclamo con hora y se turna.

## Límites del entorno (no negociables)

- **Ghidra MCP**: servidor HTTP compartido en `127.0.0.1:8765`. Ambos pueden
  consultarlo a la vez; no lo relances ni lo mates (`re ghidra-status`).
- **Godot editor MCP**: `ws://127.0.0.1:9080`, **una sola instancia**. Solo el
  carril A lo maneja (escenas, animación, runtime). El carril B usa headless.
- **Blender MCP**: `localhost:9876`, una sola instancia. Si se abre, se avisa
  aquí y se suelta al terminar.
- **Reimportar** (`godot --headless --editor --quit`) no se corre a la vez que
  el otro carril: serializar.

## Estado

| Fecha/hora | Carril | Estado |
|---|---|---|
| 2026-11-29 09:25 | A | clip de cuerpo en `main` (`016df3b`), 5 suites verdes (47 checks). Siguiente: voto humano del A/B. |
| 2026-11-29 09:25 | B | **en curso**: armas/armaduras a JSON + validador. Sin commits: los integra A. |
| 2026-11-29 09:25 | C | **en curso**: catálogo de mecánicas + `mechanics_index.json` + validador. Sin commits. |
| 2026-11-29 09:25 | D | **en curso**: maniquí v2, mismo rig, solo malla/katana + renders. Sin commits. |
| 2026-11-29 09:35 | E | **en curso**: keyframes y medidas de referencia (local, ignorado), informe en `docs/referencia-kenshi.md`. Sin commits. |
| 2026-11-29 09:45 | B | **integrado** en `main` (`5599296`): 19 armas + 94 armaduras + exportador + validador; `python scripts/validate_equipment.py` -> EQUIPO OK |
| 2026-11-29 10:05 | A | **daño M1 (esqueleto)**: `damage.gd` + `test_damage.gd` (46 checks), constantes de `type_27`, fórmula marcada como hipótesis. 6 suites verdes. |
| 2026-11-29 10:05 | F | **en curso**: fórmula de daño, tabla clase×material y escala de reach en Ghidra. Sin commits. |
| 2026-11-29 10:30 | C | **integrado** en `main` (`bc72ff9`): 62 mecánicas en 7 familias + índice + validador; top-10 al final del doc |
| 2026-11-29 10:30 | D | **integrado** en `main` (`1d595e5`): maniquí v2 (1.848 tris, katana 96), 6 suites verdes; renders en `blender/renders/` (ignorado) |
| 2026-11-29 11:20 | G | **integrado** en `main` (`6108b08`): 33 skills, 51 plantillas, 54 razas, 647 personajes; `python scripts/validate_skills.py` -> SKILLS OK |
| 2026-11-29 11:40 | F | **integrado** en `main` (`14dcd83`): fórmula de daño/armadura confirmada en Ghidra; helpers en `scripts/ghidra/` |
| 2026-11-29 11:40 | L | **en curso**: `damage.gd` v2 con la fórmula de F (topes 15/75, corte por skill, contundente por fuerza, armadura 0..0.9/0..0.8). Sin commits. |
| 2026-11-29 12:00 | J | **integrado** en `main` (`9e5d265`): `fighter.gd` (HP, skills, bloqueo) + arena con daño, KO y HUD; 7 suites verdes. Seguimiento: amago/cancelación. |
| 2026-11-29 12:20 | J | **integrado** en `main` (`29248ea`): amago con ventana `[0, hesitate_s)` (`FEINT`/`CANCELLED`), 51 checks, 8 suites. Siguiente: daño por zona y stun. |
| 2026-11-29 12:40 | K | **integrado** en `main` (`baf21ca`): FCS de los 74 `.mod`; 288 técnicas, 42 armas, 6.309 armaduras. |
| 2026-11-29 12:40 | M | **integrado** en `main` (`e807390`): 10 fabricantes y 29 modelos de grada; validador con 13 negativos. |
| 2026-11-29 13:00 | L | **integrado** en `main` (`6b87403`): `damage.gd` v2 con la fórmula de Ghidra, 107 checks. |
| 2026-11-29 13:00 | I | **integrado** en `main` (`25560ad`): clip v2 de 5 poses, 12 tracks, 78 checks. |
| 2026-11-29 13:05 | O | **en curso**: 38 técnicas Nitoryu a `combat_mods.json` + suite 9ª. |
| 2026-11-29 13:05 | Q | **integrado** en `main` (`40a34de`): `equipment.gd` (tipo×grada), 99 checks, 9 suites. |
| 2026-11-29 13:20 | H | **integrado** en `main` (`7e72411`): 42 esqueletos de mods, 821 nombres nuevos, top 3 de katana. |
| 2026-11-29 13:20 | U | **en curso**: spike de retarget de `katana_zangeki1` (MCA) a nuestro rig; sin tocar el juego. |
| 2026-11-29 13:35 | T | **en curso**: facciones, escuadras y paquetes de IA (M2) + modelo mínimo; sin tocar `game.ps1`. |
| 2026-11-29 13:50 | N | **integrado** en `main` (`faff517`): tabla clase×material y `reach = 0.05 × length` medidos. |
| 2026-11-29 14:00 | J+ | **integrado** en `main` (`f8789ef` + `a896c21`): vida por zona, efectos, stun/KO; 112 checks. |
| 2026-11-29 14:00 | U | **integrado** en `main` (`30c0475`): retarget de MCA (19/20 huesos, 37 checks, solo referencia). |
| 2026-11-29 14:05 | V | **integrado** en `main` (`975e426`): tabla clase×material, calidad, slot 8 y `reach` en `damage.gd`; 255 checks, 12 suites. |
| 2026-11-29 14:05 | W | **en curso**: segundo clip propio lateral (`kiriharai`) a partir de las medidas. |
| 2026-11-29 14:20 | T | **integrado** en `main` (`cbf9d91`): 103 facciones, 967 escuadras, 220 paquetes de IA; 87 checks, suite 12. |
| 2026-11-29 14:40 | W | **integrado** en `main` (`11fc48e`): clip lateral `kiriharai` (13 tracks, arco 0.75 m, 75 checks). |
| 2026-11-29 14:45 | AA | **en curso**: selector sagital/lateral en arena y A/B (suite 13). |
| 2026-11-29 14:45 | AB | **en curso**: economía/loot (`economy.json`, `economy.gd`). |
| 2026-11-29 15:00 | J++ | **integrado** en `main` (`832f632`): armadura por piezas (5 slots, 94 checks), suite 13. |
| 2026-11-29 15:20 | X | **integrado** en `main` (`66205cd`): `MedicalSystem`; `limb` por técnica, KO −25/75 s, piernas por bitmask. |
| 2026-11-29 15:25 | J+++ | **en curso**: exportar `limb` a `combat.json`/`combat_mods.json` y usarlo en la arena; KO 75 s. |
| 2026-11-29 15:40 | Z | **integrado** en `main` (`f51ef04`): árbitro de IA (109 checks), suite 14. |
| 2026-11-29 16:00 | AA | **integrado** en `main` (`14819d1`): selector sagital/lateral (89 checks), suite 15. |
| 2026-11-29 16:15 | Z+ | **integrado** en `main` (`075674d`): slots 1+racial y topes 10/30 medidos; 133 checks. |
| 2026-11-29 16:35 | AB | **integrado** en `main` (`6a13312`): economía/loot (113 checks), suite 16. |
| 2026-11-29 16:35 | J+++ | **integrado** en `main` (`6da9082`): `limb` por técnica y KO 75 s; 144 checks. |
| 2026-11-29 16:55 | AD | **integrado** en `main` (`a885028`): arena 1 vs N con escuadra, slots y rotación; 51 checks, suite 17. |
| 2026-11-29 17:10 | AE | **integrado** en `main` (`1393c66`): simulador de combate (57 checks); balance medido y defectos detectados. |
| 2026-11-29 17:25 | AC | **integrado** en `main` (`4db2eb3`): parser de mallas OGRE (554 mallas, 75 checks). |
| 2026-11-29 17:30 | AH | **en curso**: katana del maniquí a 1.2 m / guarda 10 cm. |
| 2026-11-29 17:45 | J++++ | **integrado** en `main` (`892b1c2`): stun de bloqueo, brazo inutilizado y KO por stun off; TTK 22 golpes. |
| 2026-11-29 18:00 | AG | **integrado** en `main` (`39e79cb`): 348 pueblos, guarniciones y población; 139 checks, suite 18. |
| 2026-11-29 18:15 | AH | **integrado** en `main` (`02c244a`): katana de 1.246 m y 152 tris; 18 suites verdes. |
| 2026-11-29 18:30 | AF | **integrado** en `main` (`f10c0c4`): tercer clip descendente (90 checks), suite 19. |
| 2026-11-29 18:45 | J+++++ | **integrado** en `main` (`a5b1256`): KO por sangre; sim 56 % sangre / 40 % órgano / 4 % vida. |
| 2026-11-29 19:00 | AK | **integrado** en `main` (`fc8ee06`): botín en arena (68 checks), suite 20. |
| 2026-11-29 19:15 | AJ | **integrado** en `main` (`9708c66`): calidad de armadura (133 checks), suite 21. |
| 2026-11-29 19:30 | AI | **integrado** en `main` (`96b3db9`): diálogo M3 (135 checks), suite 22. |
| 2026-11-29 19:45 | AM | **integrado** en `main` (`fb2c097`): tratamientos (121 checks), suite 23. |
| 2026-11-29 20:00 | AL | **integrado** en `main` (`ef421fb`): comparación numérica de clips (78 checks, fuera de `game.ps1`). |
| 2026-11-29 20:15 | AO | **integrado** en `main` (`3a8cf13`): equipo instanciado (124 checks), suite 24. |
| 2026-11-29 20:30 | AQ | **integrado** en `main` (`6e8d27c`): inventario y recogida (155 checks), suite 25. |
| 2026-11-29 20:45 | AN | **integrado** en `main` (`c84727c`): mapa M3 (403 colocaciones, 15.580 edificios). |
| 2026-11-29 21:00 | AP | **integrado** en `main` (`5f32c50`): clip descendente calibrado (4.04/3.79). |
| 2026-11-29 21:15 | AR | **integrado** en `main` (`695ae37`): guardado/carga (168 checks), suite 26. |
| 2026-11-29 21:30 | AR+ | **integrado** en `main` (`32f6eca`): guardado v2 con condición de combate; 351 checks. |
| 2026-11-29 21:45 | AT | **integrado** en `main` (`b618a54`): clip lateral calibrado (4.29/4.78). |
| 2026-11-29 22:00 | AU | **integrado** en `main` (`1780429`): clip sagital calibrado (1.39/4.53). |
| 2026-11-29 22:15 | AV | **integrado** en `main` (`2b2d14f`): IA de enemigo (94 checks), suite 27. |
| 2026-11-29 22:30 | AW | **integrado** en `main` (`75dcd6e`): saludo NPC (130 checks), suite 28. |
| 2026-11-29 22:45 | AX | **integrado** en `main` (`3e96435`): enums de diálogo (151/151 valores). |
| 2026-11-29 23:00 | AX+ | **integrado** en `main` (`625bb7c`): 49/81 condiciones evaluables; 3.089 checks. |
| 2026-11-29 23:20 | AS2 | **integrado** en `main` (`fe5ca7e`): posiciones en `world_map` (177 checks). |
| 2026-11-29 23:20 | AY | **integrado** en `main` (`969a600`): efectos de diálogo (131 checks), suite 29. |
| 2026-11-29 23:20 | AZ | **integrado** en `main` (`b2399a8`): mundo colombiano y 12 facciones; renombradas las 3 pedidas. |
| 2026-11-29 23:35 | BA | **en curso**: `FactionProfile` y facciones > razas en `fighter`/`enemy_ai` (doctrina + ±10 %). |
| 2026-11-29 23:35 | BB | **en curso**: topónimos colombianos para los 348 pueblos. |
| 2026-11-29 23:35 | BC | **en curso**: 6 regiones sobre las coordenadas y `town_regions.json`. |
| 2026-11-30 00:00 | BA | **integrado** en `main` (`76a997c`): facciones > razas (doctrina + ±10 %), 186 checks, suite 31. |
| 2026-11-30 00:15 | BC | **integrado** en `main` (`6e1221c`): regiones (275 pueblos, 624 zonas); validador único 18 OK. |
| 2026-11-30 00:30 | BD | **integrado** en `main` (`1bcaf17`): texto colombiano (504 líneas); validador único 19 OK. |
| 2026-11-30 00:45 | BF | **integrado** en `main` (`e6bc27e`): clip pesado (123 checks). |
| 2026-11-30 00:45 | BB | **integrado** en `main` (`8d0b5ce`): 348 topónimos + 34 reserva; validador único 20 OK. |
| 2026-11-30 01:00 | BE | **integrado** en `main` (`bff94c6`): clip `bigchop` (122 checks). |
| 2026-11-30 01:15 | BG | **integrado** en `main` (`f180c7d`): clip combo de dos tiempos (130 checks), suite 34. |
| 2026-11-30 01:35 | BH | **integrado** en `main` (`aa55aa0`): texto en el saludo (`TextPack`), 144 checks, suite 35. Resuelto el choque de `game.ps1`; la suite ya no cuenta a mano. |
| 2026-11-30 02:00 | Coordinador | **selector de seis clips** cableado (pesado, bigchop, combo); suite 13 ampliada; 82/82 técnicas con clip y duración medidos. |
| 2026-11-30 02:30 | BI | **integrado** en `main` (`cf0e5b9`): clips densos (177 checks) y cableados al selector con respaldo; suite 36. |
| 2026-11-30 03:00 | BK | **integrado** (`bd04e9b`): A/B autoexplicativo (instrucciones, progreso, R y resumen con p-valor). |
| 2026-11-30 03:15 | BL | **integrado** (`914671b`): 3 suites de aceptación con presupuesto; 39 suites, 4.409 checks. |
| 2026-11-30 03:45 | BJ | **integrado** (`d72c658`): 14 bases densas; `bigchopv2` de 17.4° a 8.0°; 529 checks. Presupuesto de caché fría a 1200 ms (temporal) hasta la optimización. |
| 2026-11-30 04:15 | BJ | **integrado** (`c27f559`): construcción densa **972 → 224 ms** (tope 315); fidelidad sin regresión (p95 5.24°). 39 suites, 4.853 checks. |

## Datos de trabajo en `lane-b`

`re/kenshi/dumps` (75 archivos, 7,8 MB) está **copiado** dentro del worktree, no
enlazado: puedes leerlo y regenerarlo sin tocar el carril A. Los binarios de
Kenshi no se copian; el análisis ya vive en el proyecto Ghidra del MCP (8765).

Si necesitas correr Godot en `lane-b`, primero genera su caché con
`godot --headless --editor --path game --quit` **dentro del worktree**: cada
worktree tiene su propio `.godot` y no interfiere con el editor del carril A.
No lo corras a la vez que el otro carril si el editor está abierto en el suyo.

`main` = `c8a751d`, 5 suites headless en verde, empujado a
`https://github.com/CamiloInDev/Apokalishit`.

## Cómo reportar

Al cerrar una tarea, en el chat y en `MEMORIA.md §13`:

1. qué cambió (archivos),
2. qué test/comando lo verifica y su resultado,
3. qué queda / qué necesita del otro carril,
4. hora y commit.
