# M3 — mundo: pueblos, guarnición y vendedores

> Carril **AG** (2026-11-29). Fuente: copia local del volcado en
> `re/kenshi/dumps/` (fuera de git; se regenera con `docs/kenshi-datos.md`).
> **No se copia contenido de Kenshi**: solo nombres de campo, ids y valores
> numéricos. Las descripciones del esquema local se leen para clasificar y **no**
> se transcriben.
>
> Con este documento se regenera `towns.json` y el modelo, y queda claro **qué
> está medido, qué es derivado y qué no existe** en el volcado.

## 1. Comandos

```bat
:: regenerar el JSON desde el volcado (base + mods, fusión campo a campo)
python scripts\export_towns.py

:: validar campos, ids, refs, counts y 11 casos negativos
python scripts\validate_towns.py

:: invariantes del modelo en Godot (headless; suite propia, NO va en game.ps1)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_world_map.gd
```

Salida esperada:

| comando | resultado |
|---|---|
| exportador | `348 pueblos (346 activos, 2 retirados)`, `326 con facción`, `274 con residentes`, `151 con guarnición`, `872 tiendas`, `1598 vendedores`, `297 condiciones`, `3 layouts` |
| validador | `== PUEBLOS OK == (11 negativos, 0 errores)`, exit 0 |
| test Godot | `139 checks`, `== MUNDO OK ==`, exit 0 |

Salidas: `game/data/towns.json` (≈ 1,4 MB) y `game/scripts/world_map.gd`.

## 2. Qué hay realmente en el volcado

| Fichero | tc | Tipo FCS | Filas (base + mods) | Tras merge | Se usa para |
|---|---|---|---|---|---|
| `type_13.csv` | **13** | `TOWN` | 39 + 348 + 24 + 25 = **436** | **348** | el registro del pueblo |
| `type_63.csv` | **63** | layouts de edificio | 3 | **3** | `bar`, `police`, `civilian default` |
| `type_86.csv` | **86** | `NEST_ITEM` | 13 + 4 + 3 = **20** | — | comprobar el tipo; los ids salen de `economy.items` |
| `factions.csv` | 10 | `FACTION` | ya fusionado | 103 | `ref.faction` → id, nombre y color |
| `type_52.csv` | 52 | `SQUAD_TEMPLATE` | ya fusionado | 967 | residentes, bar, roaming y tiendas |
| `type_72` / `type_22` | 72 / 22 | `AI_PACKAGE` / `AI_TASK` | ya fusionado | 220 / 126 | llegan al pueblo por la escuadra |
| `constants.csv` | 55 | `COLOR_DATA` | ya fusionado | 57 | el color llega por `FACTION.ref.color` |

Los `.mod` guardan **solo los campos cambiados**. La fusión es por `strid` y
**campo a campo**, en el orden `gamedata.base → rebirth.mod → Newwworld.mod →
Dialogue.mod`; una celda vacía significa «sin cambio» y gana el último que define
el campo. 74 de los 348 pueblos vienen de más de un fichero.

Trampas confirmadas:

1. **`type_63` no son escuadras.** Sus 3 filas (`bar`, `police`,
   `civilian default`) solo traen `layout exterior/interior` y `ref.building`.
2. **`ref.world state` existe pero su tipo no.** `WORLD_EVENT_STATE` está en
   `fcs_schema.json`, pero ningún `.base`/`.mod` lo trae: **0 registros**. Por eso
   las condiciones se guardan crudas y no se evalúan.
3. **`bool.REMOVED`.** El mod rebirth retira 2 pueblos (`Cannibal Village 2`,
   `Port South`). Se exportan con `removed: true` para no perder el dato; el
   modelo no los devuelve en `towns_of()` salvo que se pida.

### Qué NO está (y por eso no se inventa)

- **Posiciones / coordenadas.** `TOWN` no tiene campo de posición y el volcado no
  trae el mapa. Solo hay radio (`size radius`, `town radius mult`) y número de
  centros (`num centrepoints`). `NEW_GAME_STARTOFF` tiene `start pos X/Z`, pero es
  el arranque del jugador, no el pueblo.
- **`BUILDING`.** `ref.debris building` apunta a un tipo que no se volcó: **1.022
  refs** quedan con el strid crudo y `building: null`.
- **`MATERIAL_SPEC` / `ITEMS_CULTURE`.** `ref.material` y `ref.trade culture`
  quedan crudos (37 refs de cultura).
- **Población declarada.** `TOWN` no tiene el campo. La población es derivada
  (§4).
- **Layout por pueblo.** `TOWN` no referencia `type_63`; solo hay 3 layouts
  globales. El edificio de `bar` (`611-gamedata.base`) tampoco se puede resolver.

## 3. Esquema de `towns.json`

```text
meta            version, generated_by, source, counts, merge, unresolved,
                derived_fields, missing_fields, notes, warnings
layouts[]       id, name, strid, source, sources, layout_exterior, layout_interior,
                building_strid, building_id, building_resolved
towns[]         id, name, strid, source, sources, removed, type,
                faction, faction_strid, faction_name, color, flags, radius,
                centrepoints, nest_resident_population, artifacts,
                unexplored_name,
                residents[], default_resident, bar_squads[], roaming_squads[],
                population, garrison[],
                shops[], vendors[], trade_prices[],
                conditions[], buildings[], debris[], loot_spawn[], trade_culture[],
                material_strid, override_town
```

| Campo | Origen (columna del FCS) | Nota |
|---|---|---|
| `id`, `name`, `strid`, `source`, `sources` | nombre y `strid` fusionados | `id` = slug del nombre; 12 nombres repetidos llevan `_2`, `_3`… |
| `removed` | `bool.REMOVED` | 2 en el volcado |
| `type` | `long.type` | enum `TownType` sin tabla: se conserva el entero 0..10 |
| `faction` / `faction_name` / `faction_strid` | `ref.faction` | 326 resueltos; 22 sin facción |
| `color` | `FACTION.ref.color` | 161 pueblos; el mapeo entero→hex es hipótesis del carril de facciones |
| `flags` | `distant mesh`, `is public`, `is secret`, `residents override`, `spawn in town centre` | booleanos |
| `radius` | `size radius`, `town radius mult`, `no-foliage range` | flotantes |
| `centrepoints` | `num centrepoints` | clusters de basura |
| `nest_resident_population` | `nest resident population` | es de nidos, no población urbana |
| `artifacts` | `gear/item artifacts min/max value` | 0 = sin artefactos |
| `unexplored_name` | `string.unexplored name` | opcional |
| `residents[]` | `ref.residents` | `count` = v0, `priority` = v1 |
| `default_resident` | `ref.default resident` | relleno por defecto |
| `bar_squads[]` | `ref.bar squads` | `count` = v0, `chance_pct` = v1 (0..100) |
| `roaming_squads[]` | `ref.roaming squads` | `weight` = v0 (peso/población ligada) |
| `population` | **derivado** | ver §4 |
| `garrison[]` | **derivado** | residentes con composición, no tenderos y `count > 0` |
| `shops[]` / `vendors[]` | **derivado** | intersección con `economy.json` |
| `trade_prices[]` | `ref.trade prices` | copiados de `economy.town_trade_prices` (7 pueblos) |
| `conditions[]` | `ref.world state` | `{strid, value, raw}`; no se evalúan |
| `buildings[]` | `ref.debris building` | crudo: `BUILDING` no está |
| `debris[]` | `ref.debris` | resuelto a `economy.items` (kind `nest`) cuando existe |
| `loot_spawn[]` | `ref.loot spawn` | resuelto a `economy.vendors` |
| `trade_culture[]` | `ref.trade culture` | crudo: `ITEMS_CULTURE` no está |
| `material_strid` | `ref.material` | crudo: `MATERIAL_SPEC` no está |
| `override_town` | `ref.override town` | `{strid, id}`; 117, todos resuelven |

## 4. Medido vs derivado

**Medido** (viaja del FCS sin interpretación): nombre, `strid`, facción, banderas,
radios, artefactos, listas de residentes/bar/roaming con sus enteros crudos,
condiciones, precios locales, basura/botín y el `removed`.

**Derivado** (marcado en `meta.derived_fields` y en el propio registro):

1. **`population`** = Σ `count × size` de las plantillas de `ref.residents`. Si el
   pueblo no declara residentes, el esquema dice que se usan los de la FACCIÓN
   (`faction.squads.residents`); entonces `source = "faction"`. Se marca
   `declared: false` para que nadie lo confunda con un dato del motor. Rango
   `min..max`, no un número exacto. Ejemplo: Port North `36..36`, Mongrel
   `113..437` (fallback de facción).
2. **`garrison`** = residentes que tienen composición, `flags.is_trader = false`,
   no son tienda y `count > 0`. Es una lectura razonable de «quién defiende», no
   un campo del FCS. 151 pueblos y 234 escuadras.
3. **`shops` / `vendors`** = los residentes o bar squads que coinciden con una
   `SQUAD_TEMPLATE` de `economy.shops` (por `strid`). 872 enlaces a tienda y 1.598
   enlaces a lista de vendedor en 229 pueblos.
4. **`color`** = el color ya derivado por el carril de facciones.

## 5. `world_map.gd` y `spawn_guards`

`WorldMap` es **solo lectura**: carga `towns.json` una vez y no crea escenas ni
toca `arena_model.gd`, `fighter.gd`, `ai_director.gd` ni `faction.gd`.

```gdscript
WorldMap.town("port_north")        # {} si no existe
WorldMap.towns_of("slave_traders") # 25 registros activos
WorldMap.garrison("port_north")    # [{squad, name, count, source}]
WorldMap.population("mongrel")     # {min,max,source,declared,note}
WorldMap.spawn_guards("port_north", 42)
```

`spawn_guards(pueblo, semilla)`:

1. Elige rol según lo que el pueblo declara: `residents` > `bar` > `roaming` >
   `default_resident` > `default`.
2. Pide la escuadra a `AIDirector.squad_for(faccion, rol, semilla)` (topes y
   tiradas de M2).
3. La pasa por `AIDirector.can_spawn` **sin estado de mundo**: el árbitro deja
   pasar y avisa `world_state_ausente: WORLD_EVENT_STATE no esta en el volcado`.
4. Devuelve `ok`, `template`, `size`, `members`, `leader`, `ai_packages`,
   `spawn_gate` y `template_in_town`.

Aviso honesto: el árbitro tira de las plantillas de la **facción**, no de la lista
del pueblo. `template_in_town` dice si la plantilla elegida estaba entre las que
el pueblo declara. Para Port North el rol pedido es `residents`, pero Slave
Traders no declara residentes de facción: el árbitro cae a `default` y devuelve
`slaver_caravan`. Es la limitación de reutilizar el árbitro de M2 sin tocarlo.

Determinismo: la misma semilla produce la misma plantilla, tamaño, miembros y
líder (comprobado en la suite).

## 6. Conteos

| Dato | Valor |
|---|---|
| pueblos | 348 (346 activos + 2 `REMOVED`) |
| con facción | 326 (22 sin facción) |
| con residentes declarados | 274 |
| con población derivada | 293 (274 del pueblo + 19 de facción) |
| con guarnición | 151 (234 escuadras) |
| con tienda / vendedores | 229 / 229 |
| enlaces tienda / vendedor | 872 / 1.598 |
| con condiciones | 126 (297 refs) |
| con color | 161 |
| con precios locales | 7 (42 filas) |
| con override town | 117 (todos resuelven) |
| refs a edificio sin resolver | 1.022 (tipo no volcado) |
| refs a cultura sin resolver | 37 (tipo no volcado) |
| layouts | 3 |

Ejemplos:

| pueblo | facción | población | guarnición | vendedores |
|---|---|---|---|---|
| Port North | `slave_traders` | 36..36 | `work_camp_gate_guard` ×3 | `bar`, `wealthy_house`, `stone_camp_shop` |
| Mongrel | `mongrel` | 113..437 (facción) | 5 escuadras de facción | 0 |
| Dust Bandit Camp | `dust_bandits` | — | — | — |
| _Cannibal Village (override) | `cannibals` | 24..42 | 0 | 3 (1 condición cruda) |
| Cannibal Village 2 | `cannibals` | — | — | `removed: true` |

## 7. Qué falta para M3

1. **Posiciones.** Sin coordenadas no hay mapa. Haría falta el volcado del mundo
   (`.zone`/`gamedata` de mapa) o una tabla propia de posiciones; inventarlas
   rompería la regla de «medido o marcado».
2. **`WORLD_EVENT_STATE`.** Sin estado de mundo no se puede decidir si un
   `override town` o un nido aparece; las 297 condiciones quedan como dato.
3. **`BUILDING` / `MATERIAL_SPEC` / `ITEMS_CULTURE`.** Los edificios del pueblo y
   su cultura de precios necesitan esos tipos, que no están en el volcado.
4. **Diálogo.** El pueblo solo aporta el enlace por facción/escuadra; las líneas
   (`DIALOGUE`/`DIALOGUE_LINE`/`DIALOG_ACTION`) son otro carril y
   `DIALOG_ACTION` sigue sin esquema.
5. **Layout por pueblo.** Solo hay 3 layouts globales de edificio; el mapa real de
   cada pueblo vive en el mundo, no en el FCS.
6. **Población exacta.** El rango derivado no sustituye a una simulación de
   residentes; sirve para dimensionar la guarnición y los puestos de trabajo.

## 8. Regenerar y validar

```bat
python scripts\export_towns.py
python scripts\validate_towns.py
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path game -s scripts/test_world_map.gd
```

`validate_towns.py` comprueba campos, ids, rangos, refs contra
`factions.json` / `squads.json` / `economy.json`, coherencia de la población y la
guarnición, `meta.counts` y `meta.unresolved`, y ejecuta **11 casos negativos**
(cada mutación tiene que fallar). `test_world_map.gd` hace **139 checks** y **no**
está en `scripts/game.ps1`: es la suite del carril AG.
