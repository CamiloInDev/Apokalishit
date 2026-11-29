# Mecánicas de Kenshi — catálogo y análisis de huecos

> Fecha: **2026-11-29** · Carril C (mecánicas, M1–M2)
> Fuente: copia local `re/kenshi/dumps/` (75 archivos, **no versionada**) +
> `game/scripts/*.gd`, `game/data/*.json`, `docs/*.md`.
> Índice legible por máquina: `game/data/mechanics_index.json`
> (validador: `python scripts/validate_mechanics_index.py`).
>
> **Nada de este documento viene del ejecutable.** Todo sale de tablas del FCS
> (`gamedata.base` + 3 mods) y de los `.skeleton` de OGRE. Las fórmulas del
> motor (daño, probabilidad de bloqueo, XP) **no están** en esos datos: solo sus
> puntos de anclaje numéricos, que permiten ajustar una curva pero no prueban su
> forma. Donde se supone algo, se dice.

---

## 0. Reglas de lectura

### 0.1 Estados

| estado | significado |
|---|---|
| `implementado` | un script de `game/` lo usa hoy, y hay un test o una lectura de código que lo demuestra |
| `dato_listo` | los registros/campos están extraídos y limpios; falta código de juego |
| `necesita_re` | falta la **fórmula o el enum** del binario; los datos solos no alcanzan |
| `no_extraido` | el tipo existe en el esquema pero no hay registros en el volcado |

En las tablas de mecánicas, **`reg`** son los registros de la fuente que
respaldan esa mecánica; no suman un total, porque una misma fila (p. ej. la de
`CONSTANTS`) respalda varias mecánicas a la vez.

### 0.2 Medido, derivado o supuesto

| categoría | ejemplos | fiabilidad |
|---|---|---|
| **medido** | tiempos de las 44 técnicas, duración de 564 clips, `cut/blunt/pierce` por arma, `cut/blunt def bonus` por armadura, `base block chance` | alta: son valores del FCS, con su campo citado |
| **derivado** | `playback_s = duration / anim_speed_mult`, `hesitate_s = fracción × playback_s`, `strength_required = 2 × peso` | alta si la fórmula está probada; **la última es una regla nuestra, no de Kenshi** |
| **supuesto** | etiquetas de enums (`long.skill category` 0–12, `long.slot`, `long.class`, `long.body part type`), "70 % de bloqueo es un *roll* por golpe", "el daño escala lineal entre skill 1 y 99" | **baja**: se apoya en nombres y en el contexto, no en el binario |

### 0.3 Trampa: los nombres de archivo del volcado engañan

El exportador (`scripts/kenshi_extract.py`, mapa `EXPORTS`) bautiza los CSV por
*typecode*, y **cuatro nombres no corresponden al contenido**. Comprobado
cruzando las columnas de cada CSV con `fcs_schema.json`: el tipo real coincide en
75/76 o 49/49 campos y le saca más de 20 al segundo candidato, sin ambigüedad.

| archivo del volcado | typecode | **qué es de verdad** | evidencia |
|---|---|---|---|
| `characters.csv` | 0 | **`BUILDING`** (edificios) | 75/76 campos de `BUILDING`; filas: `sign2- -clothes`, `Small Table`, `barrel` |
| `squads.csv` | 1 | **`CHARACTER`** (plantillas de PNJ) | 49/49 campos de `CHARACTER`; filas: `Cannibal`, `Temple Inquisitor` |
| `armour.csv` | 62 | **`BUILDING_FUNCTIONALITY`** (producción) | `ref.armour crafts`, `bool.is production building`; filas: `armour chain`, `well` |
| `constants.csv` | 55 | **`COLOR_DATA`** (colores) | solo `long.color 1/2`; filas: `hair brown`, `sepia` |
| `type_3.csv` | 3 | **`ARMOUR`** (armadura y ropa) | 68/73 campos; filas: `Mask 2`, `Samurai Boots` |
| `type_27.csv` | 27 | **`CONSTANTS`** (constantes globales, 1 registro) | 93/96 campos; fila: `GLOBAL CONSTANTS` |

Nadie debe leer `armour.csv` como armaduras ni `characters.csv` como
personajes. El carril B llegó a la misma conclusión por su lado y ya exporta
desde `type_3.csv` (`docs/m1-equipo.md`).

### 0.4 Volumen por fuente

| fuente | registros | qué aporta |
|---|---|---|
| `gamedata.base` | **9.399** | el esqueleto: 16 técnicas, 19 armas, 94 armaduras, la constante global |
| `rebirth.mod` | **8.571** | el grueso: 44 técnicas, 47 armas, 131 armaduras, 551 PNJ, 831 escuadras |
| `Newwworld.mod` | **2.511** | mundo: 72 biomas, 520 piezas de edificio, 645 mallas de vegetación |
| `Dialogue.mod` | **39.077** | 18.677 líneas de diálogo + 17.455 acciones de diálogo |
| **total CSV** | **59.558** | 349 de ellos en typecodes 99–111 **sin esquema** |

Los `.mod` guardan **solo los campos cambiados**: los conteos de esta tabla son
*registros por fuente*, no registros tras merge. El merge es campo a campo
(`scripts/kenshi_combat.py:39-63` lo hace para las técnicas).

### 0.5 Lo que este catálogo no puede saber

1. **Las fórmulas.** `CONSTANTS` da los extremos (`cut damage 1 = 20`,
   `cut damage 99 = 100`), no la curva ni el orden de las operaciones.
2. **Los enums.** `long.skill category` (0–12), `long.slot`, `long.class`,
   `long.classification/enum/targeting` de `AI_TASK` y `long.body part type` son
   enteros sin tabla de nombres en `fcs.def`. Sus etiquetas aquí son supuestas.
3. **Los 11 tipos sin esquema** (99–111, 349 registros) y el typecode **31**
   (`DIALOG_ACTION`, 21.225 registros): `fcs.def` trae 74 tipos / 1.876 campos y
   estos no están. Del 31 se conocen 11 columnas por su nombre
   (`action name`, `compare by`, `condition name`, `tag`, `who`, `action value`…).
4. **El mapeo evento → sonido.** Los eventos son nombres de estado (`Attack`,
   `Footsteps`), no el `.wav`.

---

## 1. Familia `combate`

**Tipo**: `COMBAT_TECHNIQUE` (tc 17, 40 campos) + tabla derivada
`combat_timings.csv` (39 columnas) + `ANIMATION` (tc 24) + `ANIMATION_EVENT`
(tc 105) + `LOCATIONAL_DAMAGE` (tc 16) + `CONSTANTS` (tc 27).
**Registros**: 60 crudos (16 base + 44 rebirth) → **44 técnicas únicas**
(34 ataque, 6 bloqueo, 4 esquiva); 44 con animación resuelta.

Campo → uso: `anim hesitate point` (amago) · `anim stop frame 1/2` (impacto, 1 o 2
del combo) · `anim blocked frame 1/2` (choque contra bloqueo) · `acceptable end
time` (cancelación) · `anim speed mult` + `num frames` (a segundos) · `events`
(% de avance) · `num techniques` + `power 1/2` · `attack direction 1/2` ·
`chance` · `attack distance` / `min vs static` · `min/max skill` · flags de arma
(`katanas`, `sabre`, `blunt`, `hackers`, `heavy weapons`, `polearm`, `unarmed`) ·
`1 handed`, `use L/R arm`, `limb 1/2`, `max simultaneous hits`, `max
encumbrance`, `is block`, `is dodge`, `is prone`, `is stumble dodge`,
`gains ground`, `low strike`, `disabled`.

### 1.1 Qué consume el M0 hoy (verificado en código)

| mecanismo | dónde | comprobación |
|---|---|---|
| fases `windup → hesitate → swing → impact → recovery` | `game/scripts/attack_timeline.gd:94-117` | test `test_combat.gd` (hesitate, impacto, fin) |
| 2 impactos de combo | `attack_timeline.gd:99-108`; `combo_hits` en `combat.json` | 5 técnicas con `combo_hits=2` |
| eventos temporizados | `attack_timeline.gd:74-78` | 34 de 44 con eventos; test `test_events` |
| cancelación | `attack_timeline.gd:89-92` | test `test_cancel` |
| bloqueo binario + clash + retroceso | `attack_timeline.gd:81-87`, `arena.gd:155-160` | test `test_blocked` |
| selección por pesos (`chance`) con arma + distancia + skill | `technique_selector.gd:17-52` | test `test_selector` (desviación < 0,05 en 3.000 tiradas) |
| hit-stop de 100 ms | `arena.gd:14` (`HIT_STOP`) | **constante de diseño, no medida** |
| retiming del clip a los tiempos medidos | `retiming.gd:98` | 40 checks |
| clip de hueso (9 tracks `ROTATION_3D`) | `bone_clip.gd` | 47 checks |
| A/B ciego measured vs uniform | `scenes/ab_test.tscn`, `ab_test.gd` | arnés listo, falta voto humano |

`game/data/combat.json` tiene 44 entradas × 16 claves: `id, kind, animation,
playback_s, phases{5}, events, combo_hits, power[2], directions[2], distance,
distance_static, chance, min_skill, max_skill, weapons, flags{3}`.
**No exporta** `limb 1/2`, `max simultaneous hits`, `max encumbrance`,
`is dodge`, `is prone` ni `use L/R arm`: están en el CSV crudo pero no llegan al
juego (ver §9, huecos de exportador).

> **Fuera de esta rama (al escribir esto).** En el worktree de `main` había, sin
> commitear, `game/scripts/damage.gd`, `game/scripts/test_damage.gd`,
> `game/data/constants.json` y `docs/m1-dano.md`: un modelo de daño marcado
> `model_status = "hipotesis"`, con las constantes **medidas** puestas y la
> *forma* sin confirmar. Su propio documento dice que no se aplica aún en la
> arena. Este catálogo lo cuenta como `necesita_re`: el dato está, la fórmula no
> y el combate no lo consume todavía. Si eso aterriza en `main`, cambian los
> estados de `damage_curves`, `armour_reduction` y `block_chance` — no los
> conteos.

### 1.2 Mecánicas

| id | mecánica | dato de partida | reg | estado |
|---|---|---|---|---|
| `tech_phases` | fases y tiempos por técnica | `combat_timings.csv` (hesitate/impact/clash/end) | 44 | `implementado` |
| `combo_hits` | combo de 2 golpes | `num techniques`, `power 1/2` | 44 | `implementado` |
| `timed_events` | eventos al % exacto | `events` + `ANIMATION_EVENT` (18) | 44 | `implementado` |
| `cancel_window` | ventana de cancelación | `acceptable end time` | 44 | `implementado` |
| `block_clash` | bloqueo binario + clash | `anim blocked frame 1/2` | 44 | `implementado` |
| `hit_stop` | congelación en el impacto | ninguno (constante propia 0,10 s) | 0 | `implementado` |
| `weapon_matrix` | matriz técnica × categoría de arma | flags de arma | 60 | `implementado` |
| `attack_distance` | filtro por alcance | `attack distance`, `min vs static` | 60 | `implementado` |
| `skill_gate` | puerta de skill por técnica | `min/max skill`, `chance` | 60 | `implementado` |
| `block_chance` | **probabilidad** de bloquear | `CONSTANTS: base block chance = 70`, `+12 por 10 niveles`; `STATS: defence` | 3 | `necesita_re` |
| `damage_curves` | daño cut/blunt/pierce | `CONSTANTS: cut/blunt damage 1→99 = 20→100`, `damage multiplier = 0,75`, `pierce damage multiplier`, `unarmed damage mult = 1,5` | 3 | `necesita_re` |
| `armour_reduction` | reducción por armadura | `ARMOUR: cut/blunt def bonus`; `CONSTANTS: damage resistance min/max = -0,5/0,5` | 257 | `necesita_re` |
| `stagger_ko` | aturdimiento y KO | `CONSTANTS: knockout mult 1→99 = 4→1`, `knockout time base`, `stun recovery rate`, `stumble damage max`; `LOCATIONAL_DAMAGE: KO mult` | 3 | `necesita_re` |
| `attack_slots` | cuántos rivales pegan a la vez | `CONSTANTS: max num attack slots`; `RACE: extra attack slots`; técnica: `max simultaneous hits` (99 = sin tope) | 3 | `necesita_re` |
| `feint_hesitate` | amago: desistir en la ventana | `anim hesitate point` (la ventana ya existe; el "arrepentirse" no) | 44 | `dato_listo` |
| `dodge_techniques` | esquivas con tiempos | `is dodge` + 4 técnicas `Dodge back*` | 44 | `dato_listo` |
| `prone_stumble` | derribo / tropezón | `is prone`, `is stumble dodge`, `ANIMATION: big stumble` | 44 | `dato_listo` |
| `locational_damage` | daño por parte del cuerpo | `LOCATIONAL_DAMAGE` (11 partes: KO mult, move, skills, severance) | 11 | `dato_listo` |
| `limb_targeting` | qué miembro ataca cada técnica | `limb 1/2`, `use L/R arm` | 60 | `dato_listo` |
| `attack_direction` | dirección del corte (enum 1–9) | `attack direction 1/2` | 60 | `dato_listo` |
| `encumbrance_limit` | carga máxima por técnica | `max encumbrance` (999 = libre) | 60 | `dato_listo` |

**Huecos de combate.** (a) En esta rama no hay **HP ni daño**: `arena.gd:150`
solo hace hit-stop; ninguna fórmula tiene dónde enchufarse (el esqueleto de
`damage.gd` de otra rama todavía no entra en la arena). (b) El bloqueo es un
booleano que activa el jugador (`arena.gd:164`), no una tirada del rival.
(c) `hit_stop` es nuestro, no medido: Kenshi no expone ese valor en ninguna
tabla. (d) `chance` es casi plano: 37 técnicas valen 1,0 y solo 7 tienen otro
peso (0,15 · 0,4 ×3 · 0,5 · 1,5 · 10), así que el selector real del motor debe
usar más que `chance` (probablemente `attack chance factor = 0,05` y las puertas
de skill). (e) `attack distance` vale 0 en 12 técnicas: el dato es grueso.

---

## 2. Familia `atributos`

**Tipos**: `STATS` (tc 25, 33 campos, **62 registros**), `RACE` (tc 7, 88
campos, **99**), `CHARACTER` (tc 1, 59 campos, **988**), `LOCATIONAL_DAMAGE`
(tc 16, **11**) y `CONSTANTS` (tc 27, 93 campos, **3 registros**: base +
rebirth + Newwworld, con recortes distintos).

`STATS` no son "los stats del jugador": son **plantillas de habilidad de PNJ**
(`hire medic`, `retired soldier`, `maxxed`). Los 33 campos son el catálogo de
skills: `attack`, `defence`, `dodge`, `dexterity`, `strength`, `toughness2`
(toughness), `perception`, `athletics`, `stealth`, `swimming`, `unarmed`,
`katana`, `sabres`, `blunt`, `hackers`, `heavy weapons`, `poles`, `turrets`,
`bow`, `robotics`, `medic`, `lockpicking`, `thievery`, `assassin`, `engineer`,
`science`, `cooking`, `farming`, `labouring`, `armour smith`, `weapon smith`,
`bow smith`, `ff`.

| id | mecánica | dato de partida | reg | estado |
|---|---|---|---|---|
| `skill_table` | las 33 skills y sus valores por plantilla | `STATS` (33 campos) | 62 | `dato_listo` |
| `xp_curve` | ritmo y castigo de XP | `CONSTANTS: exp gain multiplier = 3`, `skill diff xp 0x penalty = 25`, `2x bonus = 10`, `xp rate athletics/strength/toughness` | 3 | `necesita_re` |
| `toughness_ko_point` | umbral de KO por toughness | `CONSTANTS: min/max toughness ko point = 10/99` | 3 | `necesita_re` |
| `strength_encumbrance` | peso que puedes cargar antes de penalizar | `CONSTANTS: weight strength diff 1x/max`, `encumbrance base = 15`, `carry weight mult`; `RACE: strength` | 3 | `necesita_re` |
| `bleed_blood` | sangrado y recuperación | `CONSTANTS: bleed rate = 0,015`, `bleeding clot rate`, `immediate blood loss = 0,2`, `blood recovery rate`; `RACE: max/min blood` | 3 | `necesita_re` |
| `race_multipliers` | multiplicadores raciales | `RACE: combat move speed mult`, `athletics mult`, `dexterity`, `strength`, `extra attack slots`, `self healing` | 99 | `dato_listo` |
| `hunger_starvation` | hambre y ayuno | `CONSTANTS: hunger rate`, `bed hunger rate`, `starvation time`; `RACE: hunger rate` | 3 | `dato_listo` |
| `robot_wear` | desgaste y reparación de robots | `CONSTANTS: robot wear rate`, `robot medic speed mult`; `RACE: is robot`, `heal stat` | 3 | `dato_listo` |

**Hueco**: las curvas. `cut damage 1 = 20` y `99 = 100` describen una recta de
dos puntos; el escalado real puede ser por tramos, con armadura y con
`damage multiplier` aplicado antes o después. Sin el binario, se ajusta por caja
negra y se marca como *modelo*, no como *medición*.

---

## 3. Familia `equipo`

**Tipos**: `WEAPON` (tc 2, 43 campos, **68**), `WEAPON_MANUFACTURER` (tc 51,
**18**), `MATERIAL_SPECS_WEAPON` (tc 50, **49**), `ARMOUR` (tc 3, 72 campos,
**257**), `MATERIAL_SPECS_CLOTHING` (tc 47, **170**), `CONTAINER` (tc 46, **28**),
`ATTACHMENT` (tc 6, **103**), `CHARACTER_PHYSICS_ATTACHMENT` (tc 87, **4**),
`MATERIAL_SPEC` (tc 44, **259**).

Del arma: `cut/blunt/pierce damage multiplier` (0–2; 4 en garras), `armour
penetration`, `weight kg`, `long.length` (alcance), `attack mod` / `defence mod`
(±), `long.skill category` (enum 0–12), `long.value`, `can block`, `bleed mult`,
multiplicadores por tipo de víctima (`human/animal/robot damage mult`).
De la armadura: `cut def bonus`, `blunt def bonus`, `pierce def mult`, `weight
kg`, `value`, `slot` (enum), `class` (0–3), `ref.part coverage`, `ref.material`,
y bonus a skills (`combat attk/def bonus`, `dodge mult`, `stealth mult`…).
Del fabricante: `cut/blunt damage mod`, `price mod`, `weight mod`,
`min cut damage` — **los grados** de Kenshi.

**Estado real en el repo (no lo produce este carril)**: `game/data/weapons.json`
exporta **19 armas de base** (15 jugables) y `game/data/armors.json` exporta
**94 piezas** (69 armadura + 25 ropa, 66 de base + 26 de mods). Es decir,
`weapons.json` cubre 19 de los **68** registros `WEAPON` del volcado: las 47
armas de `rebirth.mod` y las 18 gradas de `WEAPON_MANUFACTURER` **no** están en
el JSON. Ninguno de los dos JSON lo consume todavía el combate. En el worktree de
`main` había además `game/data/constants.json` (el `type_27` exportado) sin
commitear.

| id | mecánica | dato de partida | reg | estado |
|---|---|---|---|---|
| `weapon_stats` | perfil del arma (daño, alcance, peso, mods) | `WEAPON` (43 campos) | 68 | `dato_listo` |
| `weapon_grades` | grados de fabricante | `WEAPON_MANUFACTURER` (10 campos) | 18 | `dato_listo` |
| `armour_stats` | defensa, peso, cobertura | `ARMOUR` (72 campos) | 257 | `dato_listo` |
| `equipment_slots` | slots de cabeza/torso/piernas/pies/arma/mochila | `long.slot` en `ARMOUR`, `ITEM`, `CONTAINER` | 257 | `dato_listo` |
| `clothing_containers` | ropa, contenedores y anclajes | `MATERIAL_SPECS_CLOTHING` + `CONTAINER` + `ATTACHMENT` | 305 | `dato_listo` |
| `material_specs` | materiales (visual y propiedades) | `MATERIAL_SPEC` + `MATERIAL_SPECS_WEAPON` | 308 | `dato_listo` |
| `weapon_anim_category` | qué animación usa cada categoría | `skill category animation override` | 68 | `dato_listo` |

---

## 4. Familia `facciones_ia`

**Tipos**: `FACTION` (tc 10, 64 campos, **161**), `CHARACTER` (tc 1, **988**),
`SQUAD_TEMPLATE` (tc 52, 57 campos, **1.166**) + `UNIQUE_SQUAD_TEMPLATE`
(tc 63/77, **5**), `FACTION_TEMPLATE` (tc 78, **4**), `AI_TASK` (tc 22, 4
campos, **143**), `AI_PACKAGE` (tc 72, **275**), `FACTION_CAMPAIGN` (tc 93, **295**),
`DIPLOMATIC_ASSAULTS` (tc 70, **5**), `SINGLE_DIPLOMATIC_ASSAULT` (tc 71, **11**),
`TOWN` (tc 13, **436**).

Lo que hace que una escuadra se comporte: `ref.stats`, `ref.race`, `ref.weapons`,
`ref.clothing`, `ref.faction`, `long.combat stats` / `ranged` / `stealth` /
`unarmed`, `long.stats randomise`, `long.armour grade` + `upgrade chance`,
`long.wages`, `money min/max`, `ref.dialogue package`, `ref.AI Goals`. En
`FACTION`: `default relation`, `ref.relations`, `business relations`, `rank0-7`,
`ref.squads`, `ref.residents`, `ref.special squads`, `bounty amount/chance`,
`run away ratio of squad size`, `squad formation`.

| id | mecánica | dato de partida | reg | estado |
|---|---|---|---|---|
| `faction_table` | facciones, rangos y política | `FACTION` | 161 | `dato_listo` |
| `faction_relations` | matriz de relaciones y bandos | `ref.relations`, `default relation`, `business relations` | 161 | `necesita_re` |
| `npc_templates` | plantillas de PNJ (stats, raza, arma, ropa) | `CHARACTER` (59 campos) | 988 | `dato_listo` |
| `squad_templates` | composición de escuadras | `SQUAD_TEMPLATE` + `UNIQUE` | 1171 | `dato_listo` |
| `spawn_stats` | stats y equipo al aparecer | `combat stats`, `stats randomise`, `armour grade`, `ref.weapon level` | 1166 | `dato_listo` |
| `ai_packages` | paquetes de comportamiento | `AI_PACKAGE` (`ref.Squad AI Goals`…) | 275 | `dato_listo` |
| `ai_tasks` | tareas de IA | `AI_TASK: classification/ending/enum/targeting` (enums sin doc) | 143 | `necesita_re` |
| `diplomacy_campaigns` | campañas y asaltos diplomáticos | `FACTION_CAMPAIGN` + `DIPLOMATIC_ASSAULTS` + `SINGLE` | 311 | `dato_listo` |
| `bounties` | recompensas y patrullas | `bounty amount/fuzz/chance`, `assigns bounties` | 161 | `dato_listo` |
| `town_population` | qué vive en cada pueblo | `TOWN` + `BUILDING` + `BUILDING_FUNCTIONALITY` + `BUILDING_PART` | 3184 | `dato_listo` |

**Hueco**: `AI_TASK` son **4 enteros** (`classification`, `ending`, `enum`,
`targeting`). Sin la tabla de enums no hay comportamiento, solo una clave. Es el
ejemplo más claro de "dato completo, semántica ausente".

---

## 5. Familia `economia`

**Tipos**: `ITEM` (tc 4, 35 campos, **416**), `VENDOR_LIST` (tc 49, 16 campos,
**187**), `RESEARCH` (tc 21, **275**), `ITEM_PLACEMENT_GROUP` (tc 83, **30**),
`NEST_ITEM` (tc 86, **20**), `NEW_GAME_STARTOFF` (tc 64, **23**) + los campos de
precio de `CONSTANTS` (`global price mult`, `trade price mult`, `trade profit
margins = 0,2`, `food/clothing/armor/sword/robotics/loot price mult`).

| id | mecánica | dato de partida | reg | estado |
|---|---|---|---|---|
| `item_catalog` | ítems con valor, peso y slot | `ITEM` | 416 | `dato_listo` |
| `vendor_lists` | qué vende cada tendero y con cuánto dinero | `VENDOR_LIST` + `vendor money`/`vendors refresh time` en `SQUAD_TEMPLATE` | 187 | `dato_listo` |
| `price_model` | cómo se forma el precio | `CONSTANTS` (multiplicadores) + `value` de `ITEM`/`WEAPON` | 3 | `necesita_re` |
| `research_tree` | árbol de investigación | `RESEARCH` (`ref.requirements`, `level`, `time`, `money`) | 275 | `dato_listo` |
| `loot_tables` | botín de contenedores y nidos | `ITEM_PLACEMENT_GROUP` + `NEST_ITEM` + `loot price mult` | 50 | `dato_listo` |
| `new_game_start` | arranques de partida | `NEW_GAME_STARTOFF` | 23 | `dato_listo` |

**Hueco**: `trade profit margins = 0,2` dice cuánto margen hay, no cómo se
combina con facción, reputación y `profitability` del ítem. Y `VENDOR_LIST` solo
tiene sentido con `SQUAD_TEMPLATE`: son datos entrelazados, no una tabla suelta.

---

## 6. Familia `mundo_dialogo`

**Tipos**: `DIALOGUE` (tc 18, 32 campos, **2.203**), `DIALOGUE_LINE` (tc 19,
37 campos, **23.889**), `DIALOG_ACTION` (tc 31, **21.225**, *sin esquema*),
paquetes de diálogo (tc 73 **385** + tc 84 **317**), `BIOMES` (tc 28, **137**),
`BIOME_GROUP` (tc 95, **92**), `WEATHER` (tc 80, **77**), `SEASON` (tc 81, **59**),
`MAP_FEATURES` (tc 69, **329**), `PERSONALITY` (tc 26, **34**),
`ANIMAL_CHARACTER` (tc 76, **62**), `WILDLIFE_BIRDS` (tc 68, **8**),
`ANIMAL_ANIMATION` (tc 5, **68**).

`DIALOGUE` trae `for enemies`, `locked`, `monologue`, `one at a time`,
`chance permanent/temporary`, `repetition limit`, `score bonus`, condiciones
(`ref.conditions`) y `ref.lines`. `DIALOGUE_LINE` añade 34 campos `text0..text33`,
`speaker`, `target race/faction/is type`, `ref.effects`, `ref.change AI`.

| id | mecánica | dato de partida | reg | estado |
|---|---|---|---|---|
| `dialogue_records` | conversaciones y líneas | `DIALOGUE` + `DIALOGUE_LINE` | 26092 | `dato_listo` |
| `dialogue_conditions` | condiciones y acciones de diálogo | `DIALOG_ACTION` (tc 31, sin esquema) | 21225 | `necesita_re` |
| `dialogue_packages` | paquetes por arquetipo de PNJ | tc 73 + tc 84 | 702 | `dato_listo` |
| `biomes_weather` | biomas, clima y estaciones | `BIOMES` + `BIOME_GROUP` + `WEATHER` + `SEASON` + `MAP_FEATURES` | 694 | `dato_listo` |
| `wildlife_combat` | fauna hostil y sus armas | `ANIMAL_CHARACTER` + `WILDLIFE_BIRDS` + `ANIMAL_ANIMATION` + armas `dog/elephant/giraffe type` | 138 | `dato_listo` |
| `world_state` | estado de mundo y eventos | `WORLD_EVENT_STATE`: en el esquema, **0 registros** | 0 | `no_extraido` |

**Hueco honesto**: `DIALOGUE_LINE` y `DIALOG_ACTION` son el 75 % de todos los
registros del volcado y su valor para el feel de combate es **casi nulo**. Es el
sitio donde es más fácil perder semanas. `world_state` no existe en el volcado:
fcs.def declara el tipo, ningún `.base`/`.mod` lo trae.

---

## 7. Familia `animacion` (transversal)

**Fuentes**: `anim_all.csv` (**564 clips**, 365 `.skeleton`), `ANIMATION`
(tc 24, 63 campos, **197**), `ANIMAL_ANIMATION` (tc 5, **68**),
`ANIMATION_EVENT` (tc 105, **18**), `ANIMATION_FILE` (tc 112, **1**).

| id | mecánica | dato de partida | reg | estado |
|---|---|---|---|---|
| `measured_clips` | duración real de cada clip | `anim_all.csv` (`skeleton`, `animation`, `duration_s`, `tracks`) | 564 | `dato_listo` |
| `retiming` | remapear un clip a los tiempos medidos | `retiming.gd` + `combat_timings.csv` | 44 | `implementado` |
| `bone_clip` | clip propio de 9 tracks sobre `Skeleton3D` | `bone_clip.gd` | 1 | `implementado` |
| `animation_records` | flags y velocidades por animación | `ANIMATION` (`loop`, `play speed`, `max/min speed`, `damage ideal`) | 197 | `dato_listo` |

Los clips **no se usan**: se miden y se descartan (regla dura 1). Lo que viaja al
juego es la *duración* y la *posición de las fases*, no el asset.

---

## 8. Convivencia: qué se combina y qué exige estado global

### 8.1 Tres capas

| capa | mecánicas | estado que necesita |
|---|---|---|
| **1. por golpe** (sin estado global) | `tech_phases` × `combo_hits` × `timed_events` × `cancel_window` × `block_clash` × `weapon_matrix` × `attack_distance` × `skill_gate` × `hit_stop` | solo la técnica elegida y el reloj del golpe |
| **2. por combatiente** (estado local, compartido entre dos) | `skill_table` × `weapon_stats` × `armour_stats` × `equipment_slots` × `locational_damage` × `stagger_ko` × `bleed_blood` × `attack_slots` | HP, partes del cuerpo, stamina, quién está trabado con quién |
| **3. global** (mundo) | `faction_relations`, `price_model`, `vendor_lists`, `town_population`, `dialogue_*`, `world_state`, `ai_packages`/`ai_tasks` | facciones, precios, población, estado de mundo |

La capa 1 es la que el M0 ya tiene y **no tiene conflictos**: cada una de esas
mecánicas lee campos distintos de la misma fila de `COMBAT_TECHNIQUE`. Se pueden
añadir en cualquier orden y el A/B ciego sigue midiendo lo mismo (tiempo).

### 8.2 Combinaciones que sí funcionan sin fricción

- **técnica × arma × skill × bloqueo**: son filtros independientes del selector
  (`technique_selector.gd:17-33`) y pesos (`:37-52`). Añadir `damage_curves` no
  cambia la elección.
- **fases × evento × hit-stop**: el evento cae en un tiempo del mismo reloj que
  el impacto; el hit-stop congela el reloj, así que no desincroniza.
- **retiming × cualquier técnica**: el clip solo conoce `hesitate_s`,
  `impact_s` y `playback_s`; sirve igual para las 44.
- **arma × armadura**: no se tocan entre sí hasta que exista `damage_curves`;
  el producto (multiplicador de arma × bonus de armadura × curva de skill) hay
  que decidirlo una vez.

### 8.3 Combinaciones que exigen estado global o un árbitro

| combinación | por qué |
|---|---|
| `attack_slots` × cualquier ataque | alguien tiene que decidir cuántos golpean a la vez; no es local al golpe |
| `block_chance` × `dodge_techniques` × impacto | hay que fijar **el orden** (¿bloqueo, esquiva o golpe?) y es desconocido |
| `damage_curves` × `armour_reduction` × `locational_damage` | el daño atraviesa arma → armadura → zona → KO; una sola decisión de orden |
| `price_model` × `vendor_lists` × `faction_relations` | el precio depende de quién compra y de su relación |
| `dialogue_conditions` × todo | las condiciones leen estado de mundo, facción, ítem en mano |
| `stagger_ko` × `attack_slots` | un KO libera su slot: cambio de estado compartido en el mismo tick |

**Regla práctica**: la capa 1 se implementa ya; la capa 2 en cuanto haya HP; la
capa 3 solo cuando exista un mundo que la consuma (M2/M3). Meter capa 3 antes
de tiempo es lo que rompería el M0.

---

## 9. Top 10 de mecánicas a implementar después

Ordenadas por **impacto en el feel ÷ coste**, con el dato del que se parte. El
impacto se mide contra el criterio de salida de M0: *que alguien que jugó Kenshi
note el combate sin que se lo digan*.

| # | mecánica | coste | impacto | por qué ahora | dato de partida |
|---|---|---|---|---|---|
| 1 | `damage_curves` | L | alto | sin daño, un impacto no significa nada: hoy `arena.gd:150` solo congela 100 ms | `CONSTANTS`: `cut/blunt damage 1→99 = 20→100`, `damage multiplier 0,75`, `pierce damage multiplier`, `unarmed damage mult 1,5`; `WEAPON`: multiplicadores y `power 1/2` |
| 2 | `armour_reduction` | L | alto | la armadura es la mitad de la decisión "¿me pongo esto o corro?"; necesita el orden de operaciones del punto 1 | `ARMOUR`: `cut/blunt def bonus`, `pierce def mult`, `class`, `weight`; `CONSTANTS`: `damage resistance min/max = -0,5/0,5`; `MATERIAL_SPEC` |
| 3 | `block_chance` | M | alto | hoy el bloqueo es un interruptor del jugador (`arena.gd:164`); Kenshi lo tira por skill | `CONSTANTS`: `base block chance 70`, `+12 por 10 niveles`, `block chance reduction per 10levels`; `STATS`: `defence`, `dodge` |
| 4 | `attack_slots` | M | alto | el 1 vs N de Kenshi es su seña: no te comen cinco a la vez porque hay *slots* | `CONSTANTS`: `max num attack slots`; `RACE`: `extra attack slots`; técnica: `max simultaneous hits` (31 en 99 = sin tope, 10 en 1) |
| 5 | `locational_damage` | M | alto | herir el brazo, cojear, caer KO: es lo que hace memorable un combate | `LOCATIONAL_DAMAGE` (11 partes con `KO mult`, `affects move speed`, `affects skills`, `severance`, `death`) |
| 6 | `stagger_ko` | M | medio | sin aturdimiento no hay ritmo: el golpe fuerte no "corta" al rival | `CONSTANTS`: `knockout mult 1→99 = 4→1`, `knockout time base 30`, `stun recovery rate`, `stumble damage max` |
| 7 | `skill_table` | M | alto | `block_chance`, `damage_curves` y `skill_gate` necesitan el mismo sustrato de skills | `STATS` (33 skills, 62 plantillas), `CHARACTER: combat stats`/`stats randomise`, `RACE` |
| 8 | `feint_hesitate` | M | alto | la ventana ya está medida y hoy se desaprovecha: amagar y castigar el amago es *el* duelo de Kenshi | `anim hesitate point` (0,344 s en `Cut left`), `acceptable end time`, `cancel_after_s` ya en `combat.json` |
| 9 | `dodge_techniques` | S | medio | 4 esquivas medidas y baratas; hoy las 4 están en `combat.json` sin usarse | `is dodge` + `Dodge back`, `Dodge back fall`, `Dodge back fly` (clips de 1,03 a 2,03 s) |
| 10 | `weapon_grades` | S | alto | convierte el botín en progresión con 18 registros y una tabla de multiplicadores | `WEAPON_MANUFACTURER`: `cut/blunt damage mod`, `price mod`, `weight mod`, `min cut damage` |

**Fuera del top 10 a propósito**: `xp_curve` (medio, y no se nota en una pelea
de 10 s), `ai_tasks` (necesita enums del binario), `dialogue_*` y
`town_population` (capa 3: no hay mundo todavía), `world_state` (no extraído).

**Nota de estado**: los puestos 1, 2 y 3 ya tienen un **esqueleto de modelo** en
otra rama (`game/scripts/damage.gd`, `model_status = "hipotesis"`). Lo que falta
ahí no es más código, sino (1) que Ghidra confirme la forma y (2) enchufarlo a
la arena con HP. El orden de esta tabla no cambia: sin confirmación, tocar el
feel sería balancear a ciegas.

### Qué haría falta de fuera

**De Ghidra** (no lo toqué):
1. La función de **daño**: orden de `cut/blunt/pierce` × arma × armadura × zona
   × `power`, y dónde entra `damage multiplier`.
2. La **tirada de bloqueo**: ¿`base block chance` es porcentaje por golpe?,
   ¿qué resta `block chance reduction per 10levels`?
3. La **curva de skill 1→99**: si es recta o por tramos, y si `cut damage 1/99`
   son los extremos reales.
4. Los **enums**: `long.skill category` (0–12), `long.slot`, `long.class`,
   `long.body part type`, `AI_TASK.classification/enum/targeting`.
5. El **reparto de slots** de ataque (`max simultaneous hits` vs `max num attack
   slots` vs `extra attack slots`).

**Del carril A**:
1. **HP y resolución de golpe** en la arena: hoy `impact` solo hace hit-stop; no
   hay dónde enchufar daño. Un `fighter.gd` con HP/partes basta (si `damage.gd`
   aterriza, esto es lo único que falta para ver el modelo en pantalla).
2. Un **rival con skills y bloqueo automático**, para que `block_chance` no sea
   un interruptor.
3. Un estado **`feint`/`cancelled`** en `attack_timeline.gd` (la ventana existe,
   el aborto no).
4. Que el **A/B ciego** pueda comparar también "con daño" vs "sin daño" cuando
   exista, sin tocar el CSV actual.

---

## 10. Regenerar y validar

```bat
:: el JSON se valida sin dependencias
python scripts/validate_mechanics_index.py

:: los dumps no están en git: se regeneran (ver docs/kenshi-datos.md)
python scripts\kenshi_extract.py "%K%\data\gamedata.base" re\kenshi\dumps
```

El validador comprueba: claves de primer nivel, campos obligatorios de cada
mecánica, estados y familias válidos, ids únicos, `registros` entero ≥ 0,
`depende_de` apuntando a ids existentes, y que no haya dependencias circulares.
Imprime un resumen por familia y sale con código ≠ 0 si algo falla.
