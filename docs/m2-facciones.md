# M2 — facciones, escuadras e IA

> Generado por el **agente T** (carril M2) el 2026-11-29. Fuente: la copia local
> del volcado en `re/kenshi/dumps/` (fuera de git; se regenera con
> `docs/kenshi-datos.md`). **No se copia contenido de Kenshi**: solo nombres de
> campo, ids y valores numéricos. Las descripciones del esquema local se leen
> para clasificar y **no** se transcriben.
>
> Este documento es autosuficiente: con él se regeneran los tres JSON y se
> entiende qué está medido y qué es hipótesis.

## 1. Comandos

```bat
:: regenerar los tres JSON desde el volcado
python scripts\export_factions_json.py

:: validarlos (0 = ok, 1 = datos mal, 2 = falta un archivo)
python scripts\validate_factions.py

:: probar los 15 casos negativos del validador (0 = los detecta todos)
python scripts\validate_factions.py --selftest

:: invariantes del modelo en Godot (headless)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_faction.gd
```

Salida esperada: `103` facciones, `202` relaciones, `967` escuadras (`68` sin
composición), `126` tareas y `220` paquetes de IA, `== FACIONES OK ==` (exit 0).
Con `--selftest`: `== SELFTEST OK (0 fallos) ==`. El test de Godot imprime
87 checks y `== FACCIONES OK ==`.

Salidas: `game/data/factions.json`, `game/data/squads.json`,
`game/data/ai_packages.json`. Modelo: `game/scripts/faction.gd`.

## 2. Qué hay realmente en el volcado

| Archivo | typecode | Qué es | Registros (base + mods) | Tras merge |
|---|---|---|---|---|
| `factions.csv` | **10** | `FACTION` | 30 + 131 = **161** | **103** |
| `type_52.csv` | **52** | `SQUAD_TEMPLATE` (escuadras de verdad) | 112 + 1054 = **1166** | **965** |
| `type_77.csv` | **77** | `UNIQUE_SQUAD_TEMPLATE` | 2 + 0 = **2** | **2** |
| `type_72.csv` | **72** | `AI_PACKAGE` | 69 + 206 = **275** | **220** |
| `type_22.csv` | **22** | `AI_TASK` | 84 + 59 = **143** | **126** |
| `type_13.csv` | **13** | `TOWN` (solo para el cruce facción→pueblo) | 39 + 397 = **436** | **348** |
| `constants.csv` | **55** | `COLOR_DATA` (¡no son constantes!) | 24 + 46 = **70** | **57** |
| `type_76.csv` | **76** | `ANIMAL_CHARACTER` (para nombrar animales de escuadra) | 10 + 52 = **62** | 62 |
| `squads.csv` | **1** | **`CHARACTER`**: plantillas de PNJ, **no escuadras** | 988 | 647 |

Tres trampas, ya conocidas pero que aquí vuelven a morder:

1. **`squads.csv` no son escuadras.** Es `CHARACTER`. Las escuadras están en
   `type_52.csv`. Aquí `squads.csv` solo se usa **indirectamente**: los ids de
   PNJ de las escuadras se resuelven contra `game/data/race_stats.json`, que ya
   lo exporta el carril de skills.
2. **`constants.csv` es `COLOR_DATA`**, no las constantes del motor (esas están
   en `type_27.csv`, carril de daño). Los colores de facción salen de ahí.
3. **`type_63.csv` no es `UNIQUE_SQUAD_TEMPLATE`.** Sus 3 registros (`bar`,
   `police`, `civilian default`) solo traen `layout exterior/interior` y
   `ref.building`: es otra tabla (layouts). Las escuadras únicas son
   `type_77.csv` y son **2**, no 5; el catálogo de mecánicas sumaba 63+77.
   La referencia `ref.special squads` de `FACTION` apunta a esos dos.

Los `.mod` guardan **solo los campos cambiados** y a veces el registro entero
otra vez. En el CSV se ve como celdas vacías (sin cambio) o como una copia
completa con algunos valores distintos. Por eso el merge es obligatorio: 49 de
las 103 facciones, 162 de las 965 escuadras y 55 de los 220 paquetes vienen de
más de un fichero.

## 3. Cómo se regenera

`scripts/export_factions_json.py`, sin dependencias:

1. Lee `<archivo>` de base y `mods/{rebirth,Newwworld,Dialogue}/<archivo>`.
   Comprueba el **typecode** de cada CSV contra la tabla de §2 y aborta si no
   cuadra (así nadie confunde `constants.csv` con `CONSTANTS`).
2. Fusiona **por `strid` y campo a campo** en el orden
   `gamedata.base → rebirth.mod → Newwworld.mod → Dialogue.mod`. Celda vacía =
   sin cambio (no cero). Gana el **último que define** el campo. Cada
   sobreescritura con valor distinto se cuenta en `meta.merge.overwrites`
   (facciones 295, escuadras 337, paquetes 50).
   Ese orden es el del volcado; `mods.cfg` es del perfil del usuario y no lista
   estos tres mods, así que no hay orden oficial que copiar. Si la partida carga
   en otro orden, se cambia `MOD_ORDER` y se regenera.
3. Redondea los flotantes a 3 decimales (`0.10000000149011612` → `0.1`).
4. `id` = slug del nombre (`The Holy Nation` → `the_holy_nation`); si dos
   registros producen el mismo slug, el segundo lleva `_2`, `_3`… **No se
   descarta ninguno.** Los nombres genéricos del FCS (`SQUAD_TEMPLATE`,
   `AI PACKAGE`, `TOWN`…) producen ids pobres pero estables, y el `strid` viaja
   siempre al lado.
5. Las referencias del volcado son `strid|v0|v1|v2` (el exportador de
   `records.jsonl` escribe siempre 3 enteros, aunque el campo use 1). Se
   resuelven a ids cuando el destino está en otro JSON del repo; el crudo se
   conserva y lo que no resuelve queda `null` y se cuenta en
   `meta.counts.unresolved_*`.
6. Los PNJ se resuelven contra `race_stats.json` (mismo volcado) y los animales
   contra `type_76.csv` por nombre (`Beak Thing`, `Goat`…): un animal **no** es
   un `CHARACTER`, así que su `character_id` es siempre `null`.
7. `meta.counts` guarda **todo** lo que el validador luego recalcula: si un
   número no cuadra, el validador falla.

## 4. `factions.json` — 103 facciones

`meta` lleva `version`, `generated_by`, `source`, `counts`, `merge`, `rules`,
`enums`, `limitations` y `notes`.

| Campo | Tipo | Origen (columna del FCS) |
|---|---|---|
| `id`, `name`, `strid`, `source`, `sources` | str | nombre y `strid` fusionados |
| `flags.anti_slavery` | bool | `bool.anti slavery` |
| `flags.heals_strangers` | bool | `bool.heals strangers` |
| `flags.not_real` | bool | `bool.not real` |
| `flags.offers_bounties` | bool | `bool.offers bounties` |
| `flags.allow_slaves_weapons` | bool | `bool.allow slaves weapons` |
| `default_relation` | int -100..100 | `long.default relation` |
| `enemy_threshold` | int | `long.enemy classification` (máx. relación enemiga; −10 por defecto) |
| `business_relation_min` | int | `long.business relations` |
| `fundamental_type` | int | `long.fundamental type` (enum sin tabla) |
| `squad_formation` | int | `long.squad formation` (enum sin tabla) |
| `trustworthy` | float -100..100 | `float.trustworthy` |
| `road_preference` | float 0..1 | `float.road preference` |
| `run_away_ratio_of_squad_size` | float 0..1 | `float.run away ratio of squad size` |
| `run_away_ratio_relative_to_enemy` | float | `float.run away ratio relative to enemy` |
| `max_prosperity`, `roaming_population` | int | `long.max prosperity`, `long.roaming population` |
| `num_ranks`, `num_negative_ranks` | int | `long.num ranks`, `long.num negative ranks` |
| `ranks[]` | `{code, name}` | `string.rank0..7` y `string.negative rank0..5` (solo los no vacíos) |
| `color` | `{strid,name,color1,color2,hex1,hex2}` \| null | `ref.color` → `COLOR_DATA` |
| `races[]` | `{race_id, strid, percent}` | `ref.races` → ids de `race_stats.json` |
| `relations[]` | `{faction_id, strid, value, raw[3]}` | `ref.relations` (val0 = relación) |
| `allies[]`, `enemies[]` | ids | **derivados** (ver abajo) |
| `squads` | `{default,bar,roaming,special,residents,default_resident}` | `ref.squads`, `ref.bar squads`, `ref.roaming squads`, `ref.special squads`, `ref.residents`, `ref.default resident` |
| `ai.goals[]` | `{task_id, strid, start_hour, end_hour, weight, raw[3]}` | `ref.AI Goals` |
| `ai.fallback_id` | id \| null | `ref.AI fallback` |
| `legal_system_id` | id \| null | `ref.legal system` (lo añaden los mods) |
| `towns[]` | ids | cruce con `type_13.csv` (`ref.faction`) |

### 4.1 Relaciones: lo que hay y lo que no

- **202 aristas declaradas** sobre 103 facciones: una matriz llenísima sería
  103×102 = 10.506; Kenshi solo declara **202 parejas** (≈2 %). Todo lo demás
  cae en `default_relation` (0 en casi todas, −10 o −100 en los bandidos).
- Valores observados: `-100` (77), `-50` (6), `0` (64), `15/20/25` (3),
  `50` (8), `60` (2), `75` (3), `100` (39).
- `enemies` = parejas con `value <= enemy_threshold` de la facción que declara.
  `allies` = `value >= 50` (**umbral propio**, Kenshi no lo publica).
- El segundo entero de cada relación vale 0 o 100 y **no tiene significado
  documentado**: se conserva en `raw` y no se usa.
- **150 de las 202 aristas están declaradas en un solo sentido**, y **3 parejas
  se contradicen** entre sí: `adventurers_guild/anti_slavers` (15 vs 25),
  `manhunters/slave_traders` (100 vs 75) y `spiders/wildlife` (0 vs 100).
  `faction.gd` hace la relación **simétrica** y, en caso de conflicto, gana la
  primera declaración en orden de fichero (alfabético); `relation_conflict()`
  lo delata. Es una decisión nuestra, no del motor.

### 4.2 Color y razas

- 31 de 103 facciones declaran `ref.color`; las 31 resuelven. `hex1/hex2` se
  derivan del entero con `#%06X` (paquete RGB). Cuadra con `grey` = `#8D8D8D`,
  `white` = `#FFFFFF` y `gold` = `#ECCA62`, pero **no** con la entrada llamada
  `Red` (`#F4F037`): el mapeo del entero es **hipótesis** y así se marca.
- `races[]` es un **porcentaje relativo** por raza (`ref.races`); el esquema dice
  que debería sumar 100, pero el volcado trae 150, 3000 y 1500. No se normaliza:
  se conserva el número crudo. 57 facciones declaran razas (163 referencias,
  todas resueltas).

### 4.3 Rangos y pueblos

- Solo 3 facciones tienen nombres de rango (`United Cities`, `Ninja Thieves`,
  `The Holy Nation`); el resto deja `ranks` vacío aunque declare `num_ranks`.
- 70 facciones tienen al menos un pueblo; 326 de los 348 `TOWN` declaran
  `ref.faction` y todos resuelven. `towns_with_faction` = `town_links` = 326.

## 5. `squads.json` — 967 plantillas (965 normales + 2 únicas)

`size.min/max` = suma de `squad` + `squad2` + líderes + `num random chars`.
**Los animales no cuentan como PNJ** (van en su propia entrada con `animal_name`).

| Rol (`members[].role`) | Columna | Forma declarada | Cómo se lee |
|---|---|---|---|
| `squad` | `ref.squad` | `(min, max)` | `min=v0`, `max=v1`; **`max=0` = fijo en `min`** |
| `squad2` | `ref.squad2` | `(min, max)` | segunda mitad de la escuadra, igual |
| `leader` | `ref.leader` | `(n)` | `min=max=v0`; `v1` (0/100) **se ignora**: 0 no significa "no sale" (532 escuadras con líder lo llevan a 0) |
| `random` | `ref.choosefrom list` | `(chance)` | `chance=v0`; **cuántos** salen lo dice `num_random_chars` |
| `animal`/`animal2` | `ref.animals`/`animals2` | `(min,max,age%)` | `min`, `max`, `age` (100 = adulto, pero el volcado trae −10..250) |

Otros campos: `faction` (resuelta) + `faction_strid`, `kind` (`squad`/`unique`),
`num_random_chars`, `num_random_chars_max` (0 = fijo en min), `composition_empty`,
`flags` (regenerates, roaming military, dont multiply, patrol approaches towns,
is trader, sells home, malnourished, persistent), `links` (housemates /
prisoners / slaves ya resueltos a ids de escuadra; `nest_raw`), `ai_packages[]`
(resueltos a `ai_packages.json`), `spawn_state_raw[]` (`ref.world state`, ver
§8) y, en las únicas, `unique.missions_raw` y `unique.replacement_time`.

- **2069 entradas de composición** en 899 escuadras con contenido; **68 vacías**
  (plantillas base, tiendas que usan otro mecanismo o restos de mods). Se marcan
  con `composition_empty` en vez de inventar miembros.
- `max=100` aparece en 64 referencias de tropa: `size.max` lo suma tal cual
  (una plantilla como `Mercenary gate guard` da 201). Es un **tope declarado**,
  no una tirada; el juego deberá acotarlo con la población del pueblo.
- 4 referencias de PNJ no resuelven (`1371-gamedata.base`, de otro mod no
  extraído): quedan `null` y se cuentan en
  `meta.counts.unresolved_character_refs`.
- **179 condiciones de aparición** (`ref.world state`) repartidas en 121
  escuadras: se guardan como `{strid, value}` crudo porque el tipo
  `WORLD_EVENT_STATE` **no está en el volcado** (ver §8). No se evalúan.
- Los animales resuelven **100 %** contra `type_76.csv` por nombre.

### 5.1 Dos ejemplos

`Cannibal home guards` (`2609-gamedata.base`, facción `cannibals`, base + rebirth):

| rol | personaje | min..max |
|---|---|---|
| squad | `cannibal` | 9..13 |
| leader | `cannibal_chief` | 2..2 |

`size` 11..15 · `ai_packages` = `cannibals_at_home`.

`Raiders Assault` (`1692-gamedata.base`, sin facción: la pone el pueblo):

| rol | personaje | min..max |
|---|---|---|
| squad | `raider` | 15..100 |
| leader | `raid_boss` | 1..1 |

`size` 16..101 · es el caso típico del `max=100` (asalto escalado).

## 6. `ai_packages.json` — 126 tareas y 220 paquetes

`tasks[]`: `{id, name, strid, source, sources, classification, ending, targeting,
task}`. Son **4 enteros** del FCS (`long.classification`, `long.ending`,
`long.targeting`, `long.enum`) sin tabla de nombres. Valores vistos:
`classification` 1..3 (1 = 5 tareas, 2 = 84, 3 = 37) y 109 valores distintos de
`task` (14..288). El esquema local solo da **un** nombre por enum (el valor por
defecto: `TP_NON_URGENT`, `TEE_NOTHING`, `TARGET_SPECIFIC`, `IDLE`); no se
traduce ningún entero.

`packages[]`: `{id, name, strid, source, sources, clears_existing_jobs,
signal_func, unloaded_func, goals{leader,squad,squad2,slave},
inherits_from[], leads_to[], contract_end{delivery_raw,passive_raw}}`.

- **1369 goals** (leader 738, squad 512, squad2 58, slave 61), todos con su
  tarea resuelta.
- `inherits_from`: 119 aristas en 96 paquetes; `leads_to`: 2. La herencia se
  exporta plana (el comportamiento se compondría al cargar).
- `clears_existing_jobs` en 23 paquetes; `signal_func` crudo (0..32).
- `contract_end` guarda `strid` de `DIALOGUE` **sin resolver** (no hay tabla de
  diálogo en `game/data`).

Cada goal es `{task, strid, start_hour, end_hour, weight, raw[3]}`. El orden de
los tres enteros sale del esquema local (`val0/val1` = horas, `val2` = peso),
pero `end_hour` vale 0, 24 o 100 y también **280**: 100 y 280 no caben en 0..23.
Se conserva crudo y se marca como hipótesis. `faction.gd` los expone con
`Faction.goals(package, canal)`.

## 7. Lo que está medido y lo que es hipótesis

| categoría | qué | fiabilidad |
|---|---|---|
| **medido** | las 103 facciones, 202 relaciones con su valor, `default relation`, `enemy classification`, banderas, rangos, 31 colores (enteros), 163 refs de raza, 967 plantillas, 2069 entradas de composición, 179 condiciones de aparición y 1369 goals (enteros) | alta: son campos del FCS citados |
| **derivado** | `size` (suma), `allies/enemies`, `hex` del color, `towns` por cruce, `composition_empty`, `id` por slug | depende de una regla nuestra, escrita |
| **supuesto** | `ALLY_MIN = 50`, el desempate de las 3 parejas en conflicto, el significado de `val1` en relaciones/líderes, el orden de los 3 enteros de un goal, el paquete RGB del color | baja: sin el binario no se puede confirmar |

## 8. Qué falta para IA (y en qué orden)

1. **Tabla de enums de `AI_TASK`** (`taskType` 14..288, `taskPriority`,
   `TaskEndEvent`, `TaskTargetType`). Sin ella hay clave, no comportamiento.
   Es trabajo de Ghidra/MCP, no de datos: el FCS no trae la tabla.
2. **Significado de los 3 enteros de un goal** (horas y peso): confirmar el
   orden y qué es `100`/`280`.
3. **`WORLD_EVENT_STATE`**: el tipo existe en el esquema y **0 registros** en el
   volcado (`docs/mecanicas-catalogo.md` §6), pero las escuadras lo referencian
   **179 veces**. Sus strids (`59585-Dialogue.mod`, `1531881-rebirth.mod`…) no
   están en ningún CSV: las condiciones de aparición se quedan en
   `spawn_state_raw` sin poder evaluarse.
4. **Campañas y diplomacia**: `FACTION_CAMPAIGN` (295 registros) y
   `DIPLOMATIC_ASSAULTS` (5) + `SINGLE_DIPLOMATIC_ASSAULT` (11) quedan fuera;
   son las que convierten `enemies` en ataques concretos.
5. **Paquetes de diálogo y `VENDOR_LIST`**: referencias presentes y sin
   resolver (fuera de este carril).
6. **Población de pueblo**: `TOWN.residents` + `ref.roaming squads` + el
   multiplicador de tamaño de escuadra de las opciones (que no está en el FCS).
   Aquí solo se exporta el enlace facción→pueblo.
7. **Un árbitro de comportamiento**: los goals dicen *qué* quiere la escuadra,
   no *quién* lo hace ni cuántos atacan a la vez (`attack_slots`, carril de
   combate). El puente es `Faction.goals()`; la decisión no existe todavía.

## 9. Regenerar y validar (recordatorio)

```bat
python scripts\export_factions_json.py && python scripts\validate_factions.py
python scripts\validate_factions.py --selftest
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_faction.gd
```

El validador comprueba: forma de los tres JSON, `meta.counts` recalculado entero,
ids únicos y slug, `strid` sin separadores, rangos (relaciones, probabilidades,
ratios, edades, `min<=max`), referencias cruzadas (facción↔facción,
facción↔escuadra, escuadra↔PNJ de `race_stats.json`, escuadra↔animal,
paquete↔tarea, paquete↔paquete), `allies`/`enemies` recalculados y `hex` del
color. `--selftest` prueba 15 casos negativos y un JSON con `NaN`.
