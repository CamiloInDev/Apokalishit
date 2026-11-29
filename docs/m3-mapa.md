# M3 — mapa: coordenadas de pueblos y edificios

> Carril **AN** (spike de mapa/coordenadas, 2026-11-29). Fuente: copia local de
> `Kenshi/data/` (misma que usan los demás carriles). **No se copia contenido de
> Kenshi al repo**: se leen los binarios en local y se exportan solo posiciones y
> ids numéricos.
>
> Respuesta corta: **sí hay coordenadas**. Los `leveldata` de Kenshi son el mismo
> contenedor que los saves y llevan la **lista de pueblos colocados** con posición
> absoluta y los **edificios de cada zona**. 403 colocaciones, 172 pueblos con
> posición medida, 624 zonas con 15.580 edificios. Lo que falta: 5 ficheros
> antiguos (`filetype` 10/13), la altura absoluta de los edificios y la rejilla
> `zona (i,j) → coordenada`.

## 1. Comandos

```bat
:: leer los leveldata y escribir el JSON (stdlib, sin dependencias)
python scripts\parse_leveldata.py

:: validar el JSON contra towns.json (rangos, cruce y 12 casos negativos)
python scripts\validate_world_positions.py
```

Salida esperada:

| comando | resultado |
|---|---|
| exportador | `mundos: 4  colocaciones: 403  zonas: 624  edificios: 15580`, `pueblos con posicion: 275 (172 medidas, 103 por override)`, `zonas colgadas de un pueblo: 383/624`, `ficheros ilegibles: 5` |
| validador | `== MAPA OK == (12 negativos, 0 errores)`, exit 0 |

Salida: `game/data/world_positions.json` (1,7 MB) y `docs/m3-mapa.md` (este
documento).

## 2. El formato (verificado, no supuesto)

`leveldata.level` y `zone.X.Y.zone` **no son FCS**: son el contenedor de los
saves (`filetype 15`, el mismo que documenta `FORMATO.md` de kenshi-modkit) con
`next_id`, registros y una cola de pools de ids. Se reimplementó el lector con la
librería estándar en `scripts/parse_leveldata.py` y **se verificó que consume
695 de los 700 `zone.*.zone` del árbol hasta el último byte** (el lector falla si
sobra o falta algo, no "arregla" nada); los 5 restantes se rechazan con motivo y
están listados en `meta.unreadable_files` (§8).

```text
cabecera   = L filetype + L next_id + L n_registros           (filetype 15)
registro   = L instance_count + L typecode + L id
             + S nombre + S strid + L mod_data_type
             + 7 secciones tipadas con la cuenta delante:
                 bool n*(S clave + ?)     float n*(S clave + F)
                 long n*(S clave + L)     vec3  n*(S clave + F F F)
                 vec4 n*(S clave + F F F F)  string n*(S clave + S)
                 filename n*(S clave + S)
             + extra     L n * (S categoria + L m + m*(S strid + L L L))
             + instances L n * (S strid + S objetivo + F F F pos
                                + F F F F rot + L m + m*S estado)
cola       = [L cantidad + L valor*]* hasta el final (pools de ids)
S = L longitud + bytes (sin NUL)   L = int32 LE   F = float32 LE   ? = 1 byte
```

Tres trampas confirmadas:

1. **Hay dos `filetype` distintos con el mismo cuerpo de registro.** Las 28 zonas
   del mod rebirth que vienen en `filetype 16` (FCS antiguo: cabecera con
   autor/descripción y sin cola) se leen con el mismo lector; sin eso se perdían
   28 zonas y 1.340 edificios.
2. **`filetype` 16 aparece incluso en ficheros llamados `.zone`.** El nombre no
   dice el formato; hay que leer los 4 primeros bytes.
3. **La `y` de los edificios no es la altura.** El `buildinglist` guarda
   posiciones *relativas* (mediana 3,8 u; el recorrido dentro de una zona tiene
   mediana 27 u y percentil 90 de 256 u) y la altura absoluta vive en otro campo
   (`world Y pos`, en los registros typecode 35). No se mezcla con la `y` de los
   pueblos, que sí es absoluta.

### Typecodes que importan (inferidos por lo que referencian, no por el FCS)

| typecode | qué es | dónde | qué aporta |
|---|---|---|---|
| **38** | lista de pueblos colocados (`0-townlist`) | `leveldata.level` | **posiciones de pueblo** |
| **30** | lista de edificios (`0-buildinglist`, `4-roadlist`, `5-roadfoliage`) | `zone.*.zone`, `leveldata.level` | **edificios** / carreteras / vegetación |
| **94** | estado de pueblo (rejilla de zonas) | `leveldata.level` | **celdas de zona** por pueblo |
| **35** | objeto colocado (mueble, puerta, cartel) | `zone.*.zone` | `world Y pos`, dueño, plantilla |
| 53 | tramo de carretera (polilínea) | `leveldata.level` | solo Newwworld: 2.109 tramos |
| 41 / 83 / 42 | marcadores, estados, objetos con vida | `zone.*.zone` | no usados |

### Los cuatro "mundos" del árbol

Cada carpeta con `leveldata.level` es un **mundo completo y distinto**, no una
capa de parches: los mods recolocan pueblos (Catun está en `(-31.720, 50.154)` en
la base y en `(-6.933, 81.717)` en rebirth). Y se construyeron uno encima de otro
—dentro del `leveldata.level` de rebirth hay objetos `N-Newwworld-INGAME` y dentro
del de Dialogue, `N-rebirth-INGAME`—, así que el orden de dependencia es
`base → Newwworld → rebirth → Dialogue`.

| mundo | `leveldata.level` | registros | zonas | edificios |
|---|---|---|---|---|
| `base` | `data/leveldata.level` | 1 (20 instancias) | 24 (`leveldata/` + 1 en `newland/leveldata/`) | 985 |
| `Newwworld` | `newland/leveldata/Newwworld/leveldata.level` | 2.494 (2.109 carreteras, 382 estados, 1 townlist) | 299 | 9.030 |
| `rebirth` | `newland/leveldata/rebirth/leveldata.level` | 593 (590 estados, 1 townlist) | 273 (28 en ft16) | 4.256 |
| `Dialogue` | `newland/leveldata/Dialogue/leveldata.level` | 326 (324 estados, 1 townlist) | 28 | 1.309 |

## 3. Pueblos: la tabla que cruza con `towns.json`

El registro `0-townlist` (typecode 38) es una lista de instancias:

```text
(strid del objeto de mundo, strid del TOWN del FCS, posicion, rotacion, estados)
("10-base-INGAME",         "1081-gamedata.base",      (17426,2; -99,0; 81043,2), (0,0,0,0), [])
```

El segundo campo es el **strid del registro TOWN** del FCS: cruza **403 de 403**
(100 %) con `game/data/towns.json` por `strid`, sin heurísticas. Así se obtiene
el `id`/nombre del pueblo y sus facciones, población y guarnición.

Resultado: **403 colocaciones** (base 20, Newwworld 78, rebirth 286, Dialogue 19),
**172 pueblos distintos con posición medida** y **275 con posición de referencia**
(los otros 103 la heredan por la cadena `ref.override town`; 73 pueblos no tienen
posición en ningún mundo).

Dos cosas que hay que saber al leerlas:

1. **Un pueblo puede estar colocado varias veces.** Los pueblos genéricos
   (`temple_outpost` 38 veces, `ancient_labs`, `bark`…) se instancian por el mapa.
   Por eso el JSON exporta `placements[]` (cada colocación) y `towns[]` (la tabla
   por pueblo con todas sus apariciones y una posición de referencia).
2. **`y` = −99 es "sin altura".** En el mundo base solo 2 de 20 traen altura
   (y valen 0: `catun`, `mercenary_base`); el resto trae el centinela. En los mods
   sí hay alturas reales (máximo 5.054,3 u). El JSON marca cada caso con
   `y_status`: `measured`, `sentinel` (−99) o `flat` (0 en el townlist base).

Los 20 pueblos del mundo base, medidos:

| pueblo | strid | x | z | y |
|---|---|---|---|---|
| eyesocket | 1081-gamedata.base | 17426,2 | 81043,2 | −99 |
| skinner_s_roam | 1078-gamedata.base | 12427,7 | 104742,6 | −99 |
| heft | 961-gamedata.base | 64413,4 | 95894,8 | −99 |
| fort_simion | 964-gamedata.base | 29886,2 | 105287,9 | −99 |
| traders_edge | 1074-gamedata.base | −3272,6 | 63365,9 | −99 |
| brink | 962-gamedata.base | −4827,3 | 46069,0 | −99 |
| port_south | 1202-gamedata.base | −12201,6 | 84839,0 | −99 |
| mercenary_base | 1223-gamedata.base | −22037,2 | 63749,0 | 0 |
| megaprison | 1200-gamedata.base | 19147,6 | 94172,4 | −99 |
| catun | 33-gamedata.quack | −31719,8 | 50154,3 | 0 |
| shark | 1079-gamedata.base | −23292,8 | 14479,1 | −99 |
| clownsteady | 1364-gamedata.base | 15147,1 | 31340,8 | −99 |
| cannibal_village | 1224-gamedata.base | 34149,3 | 29895,3 | −99 |
| cannibal_village_2 | 2144-gamedata.base | 5104,2 | 15814,9 | −99 |
| telbooze | 1073-gamedata.base | 17135,2 | 64110,9 | −99 |
| bark | 1076-gamedata.base | 69313,9 | 78760,7 | −99 |
| stone_camp_ii | 1785-gamedata.base | −22421,2 | 38745,0 | −99 |
| police_hq | 1201-gamedata.base | 44390,9 | 79363,6 | −99 |
| temple_outpost | 1075-gamedata.base | 27196,7 | 67447,2 | −99 |
| black_scratch | 1032-gamedata.base | 38769,8 | 90780,7 | −99 |

Unidades: **1 u = 0,1 m**, confirmado por el tamaño del mapa (±150.000 u = 30 km
de lado, ≈900 km², lo que mide Kenshi) y por los radios de pueblo (`size radius`
350 u = 35 m). El JSON da las coordenadas en unidades y el `meta.units` lo dice.

## 4. Edificios por zona

Cada `zone.X.Y.zone` trae un `0-buildinglist` con las instancias
`(objeto, BUILDING del FCS, posicion, cuaternion, estados)`:

```text
704-gamedata.base  (-30751,8, -61,0, 50051,6)  yaw -71,3°  estado "0-base-S23"
```

- **624 zonas con edificios, 15.580 edificios.** x/z **absolutas** (los edificios
  de una zona caen alrededor de su pueblo, no alrededor de 0). La `y` es relativa
  (ver §2) y el giro se saca del cuaternio `(w, x, y, z)` → `yaw = 2·atan2(y,w)`,
  normalizado a (−180, 180].
- **20.943 instancias no son edificios**: o no tienen objetivo, o apuntan a un
  objeto de mundo (`1300-base-INGAME`) en vez de a un `BUILDING` del FCS. Se
  cuentan pero no se exportan (no llevan geometría: posición 0,0,0).
- **71 ficheros de zona no tienen ningún edificio** (solo slots vacíos) y **5 no
  se pudieron leer** (§8).
- 6 edificios del tipo `18938-Newwworld.mod` traen `|y| > 10.000`: la `y` de ese
  tipo no es una altura. Están avisados en `meta.warnings`.

### Cómo se ata una zona a un pueblo

Dos caminos, y el JSON dice cuál se usó (`zones[].link`):

1. **`zone_cell` (medido, 305 zonas).** El estado del pueblo (typecode 94) declara
   `zones_count` y pares `zone_x_i` / `zone_y_i`: la rejilla de zonas que ocupa. Su
   campo `instance` es el strid del objeto de mundo del pueblo, el mismo de la
   instancia del townlist. Cuando una sola colocación reclama la celda `(i, j)` de
   la zona, ese es el enlace. La distancia pueblo → centroide de la zona sale con
   **mediana 404 u (40 m)**, lo que valida la rejilla contra las coordenadas.
2. **`nearest` (derivado, 78 zonas).** Si nadie reclama la celda, se cuelga de la
   colocación más cercana del mismo mundo, solo hasta 2.000 u (200 m). Se guarda
   la distancia para poder auditarlo.

Quedan **241 zonas sin pueblo** (ruinas y campamentos sueltos que no están en
ningún townlist). No se les inventa dueño.

## 5. Esquema de `world_positions.json`

```text
meta        version, generated_by, source, units, axes, y_sentinel, link_radius,
            merge_order, counts, derived_fields, missing_fields, unresolved,
            unreadable_files, notes, warnings
worlds[]    id, leveldata, zone_dirs, placements, zones, buildings,
            leveldata_filetype, zone_filetypes
placements[] id, world, world_object, town, town_name, town_strid,
            x, y, z, y_status, rotation[4], yaw, states[], zone_cells[[i,j]]
towns[]     id, name, strid, removed, override_town, placements[], worlds[],
            positions_by_world{world:{x,y,z,placement,y_status}},
            position{x,y,z,world,placement,y_status,derived[,from]}
zones[]     world, index[i,j], file, filetype, building_count, centroid[x,z],
            bounds{x[x0,x1], y_rel[y0,y1], z[z0,z1]}, buildings[], link,
            nearest_placement, nearest_distance
buildings[] [edificio, x, y, z, yaw, estados[]]
```

Medido vs derivado (`meta.derived_fields` lo repite):

- **Medido**: `placements` (posición, rotación, estados), `zone_cells`,
  `zones[].buildings`, `bounds`, `centroid`, `filetype`.
- **Derivado**: `zones[].link`/`nearest_placement`/`nearest_distance` (la celda es
  medida; la elección por distancia no), `placements[].yaw` (del cuaternio),
  `placements[].y_status`, `towns[].position` (preferencia: mundo base; si no
  está, el primer mundo de la cadena) y `towns[].position.derived` (heredada por
  `override_town`).

`towns[]` tiene una fila por cada uno de los 348 pueblos de `towns.json`, así que
la unión con la población, la facción y la guarnición es directa por `id`.

## 6. API en Godot (`game/scripts/world_map.gd`)

> Carril **AS2**. Carga perezosa y de solo lectura de `world_positions.json`,
> dentro de la misma clase que ya leía `towns.json`. No mezcla mundos ni toca
> `scripts/game.ps1` (el enganche a `re game -Test` lo hace el carril padre).

```gdscript
const WM := preload("res://scripts/world_map.gd")

WM.world_ids()                        # ["base", "Newwworld", "rebirth", "Dialogue"]
WM.positions_data()                   # JSON crudo (solo lectura)
WM.has_position("catun")              # true
WM.has_position("catun", "rebirth")   # true

WM.town_position("catun")             # referencia (base primero)
WM.town_position("catun", "rebirth")  # esa colocación concreta
WM.distance_towns("catun", "traders_edge")
WM.distance_towns("catun", "admag", "base")
WM.nearest_town(0.0, 0.0, "base")
WM.nearest_town(0.0, 0.0)             # sobre posiciones de referencia
WM.towns_in_radius(-31719.8, 50154.3, 30000.0, "base")
WM.zone_for_town("catun")
WM.zone_for_town("catun", "base")
WM.position_status("catun")
```

| función | devuelve |
|---|---|
| `town_position(id, world := "")` | `{id, name, world, x, y, z, y_status, has_altitude, derived, placement[, from]}` o `{}` |
| `distance_towns(a, b, world := "")` | distancia euclídea en **x/z** (unidades) o `-1.0` si falta alguno |
| `nearest_town(x, z, world := "")` | la forma de `town_position` + `distance`, o `{}` |
| `towns_in_radius(x, z, r, world := "")` | Array de esa forma + `distance`, ordenado de cerca a lejos |
| `zone_for_town(id, world := "")` | `[{world, index, file, centroid, building_count, link, nearest_distance, placement}]` |
| `position_status(id)` | `{ok, id, name, status, error, world, worlds, x, z, y_status, has_altitude, derived}` |
| `world_ids()` / `positions_data()` | 4 mundos en orden / JSON crudo |

Reglas de la API (medidas contra el volcado, no supuestas):

1. **Mundo vacío = posición de referencia** (`towns[].position`): base primero;
   si el pueblo no está en la base, el primer mundo de la cadena. Un **mundo
   explícito nunca cae a otro**: `town_position("admag", "base")` da `{}` aunque
   admag exista en rebirth.
2. **Una derivada solo existe sin mundo.** `cannibal_village_override` tiene
   `position.derived = true` y `from = "flotsam_village"`; pedir
   `town_position(id, "rebirth")` da `{}` porque no es una colocación de ese
   pueblo. `position_status` sí la clasifica como `"derivada"`.
3. **`y` no es altura salvo `measured`.** `has_altitude` es
   `y_status == "measured"`; `sentinel` (-99) y `flat` (0) se conservan tal cual
   para no inventar alturas. Las distancias usan solo x/z.
4. **Un pueblo genérico se coloca muchas veces** (`spider_camp_marker` 24 veces
   en rebirth), pero `positions_by_world` guarda **una fila por pueblo y mundo**
   (223 pares): `nearest_town` y `towns_in_radius` cuentan cada pueblo una vez.
5. **`zone_for_town` no inventa dueño**: usa `zones[].nearest_placement` y el
   `town` de esa colocación. Suma las 383 zonas enlazadas (305 por celda, 78 por
   distancia) y deja fuera las 241 sin pueblo. `link` y `nearest_distance`
   viajan en el resultado para poder auditar.

Ejemplos con los datos actuales (1 u = 0,1 m):

```text
catun -> traders_edge          referencia (base)   31.365,4 u  = 3,1 km
catun -> eyesocket             base                58.047,0 u  = 5,8 km
eyesocket -> heft              base                49.278,5 u  = 4,9 km
nearest_town(0, 0, "base")     cannibal_village_2  16.618,2 u  = 1,7 km
towns_in_radius(catun, 30 km, base)  = 4: catun, stone_camp_ii,
                                       mercenary_base, brink
zone_for_town("catun")         base [12,21] (nearest, 116 edificios)
                               rebirth [30,49] (zone_cell, 132 edificios)
position_status("catun")       medida, base, flat, 2 mundos
position_status("bark_override_prosperous_2")  ausente, sin_posicion
```

`game/scripts/test_world_positions.gd` (177 checks) comprueba la carga, los
recuentos (348 / 275 / 172 / 103 / 73), las distancias conocidas, `nearest`,
radios en base y rebirth, las zonas por pueblo, los cuatro estados, los pares
pueblo-mundo y que no haya NaN/Inf:

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_world_positions.gd
```

Límites de esta capa: no expone las 403 colocaciones una a una ni los 15.580
edificios (para eso está `positions_data()` o un futuro `placements_of`), no
resuelve la rejilla `zona (i,j) -> coordenada` y no usa la `y` de edificios
(relativa). La capa de mapa colombiana (escala, origen, qué mundo es la
referencia) sigue pendiente de decisión de diseño.

## 7. Qué está medido y qué no

| dato | valor | estado |
|---|---|---|
| pueblos colocados | 403 (base 20, Newwworld 78, rebirth 286, Dialogue 19) | medido |
| cruce con `towns.json` por `strid` | 403/403 | medido |
| pueblos con posición medida | 172 de 348 | medido |
| pueblos con posición de referencia | 275 de 348 (103 por `override_town`) | medido + derivado |
| pueblos sin posición en ningún mundo | 73 | no existe el dato |
| zonas con edificios | 624 | medido |
| edificios | 15.580 | medido (x/z) |
| zonas atadas a un pueblo | 383 (305 por celda, 78 por distancia) | medido + derivado |
| zonas sin pueblo | 241 | no está el dato |
| slots sin edificio | 20.943 | contado |
| ficheros ilegibles | 5 (zona del mundo base, `filetype` 10/13) | pendiente |
| carreteras | 2.109 tramos / 25.797 puntos | disponible, no exportado |

## 8. Límites (lo que no hay, y por qué no se inventa)

1. **5 zonas del mundo base en `filetype` 10/13** —`zone.8.17`, `zone.15.15`,
   `zone.16.17`, `zone.19.19`, `zone.19.23`—. El registro se lee igual hasta la
   sección `instances`, pero ahí el layout cambia (tras el cuaternio de la primera
   instancia hay 3 enteros de más antes del siguiente registro). Sus edificios
   faltan: por la rejilla aproximada caen cerca de Cannibal Village, pero **no se
   afirma**. La posición del pueblo sí está (sale del townlist).
2. **La rejilla `zona (i, j) → coordenada` no tiene relación afín exacta.** Ajuste
   lineal con las 23 zonas base: pendiente ≈ 9.100 u por índice, residuo ±2.300 u;
   en los mods el residuo sube a ±25.000 u. Sirve como etiqueta y para identificar
   zonas, no para posicionar. El enlace bueno es `zone_cell`.
3. **La altura absoluta de los edificios** no se exporta: está en el campo
   `world Y pos` de los registros typecode 35 (uno por objeto), que habría que
   casar con cada instancia del `buildinglist` por el id de estado.
4. **El nombre del pueblo dentro del `.zone` no existe.** Los registros se llaman
   `0` y el strid es un id de guardado (`0-base-S23`, donde `S23` = typecode 35 en
   hex). El nombre solo llega por el townlist.
5. **Los mods de mundo no son capas de parches**: recolocan los pueblos. El JSON no
   mezcla sus coordenadas; cada una va con su `world`.
6. **`interiors.level`** (9,4 MB, 17.280 registros) trae los muebles de interior en
   coordenadas **locales al edificio**: no sirve para el mapa y no se exporta.
7. **`roads.level` y 5 `.zone` del base son versiones viejas del contenedor.**
   `roads.level` es `filetype` 13 y mide 12 bytes; de las 5 zonas legadas, dos son
   `filetype` 10 y tres `filetype` 13 (de 528 a 34.047 bytes). No aportan
   posiciones de pueblo.
8. **Los 2 pueblos retirados** (`cannibal_village_2`, `port_south`) siguen
   colocados en el townlist de la base: `removed` es una bandera del FCS, no un
   borrado en el leveldata. El JSON conserva la posición.
9. **2 `leveldata - Copy*.level`** en la carpeta de Newwworld son copias de
   seguridad del autor del mod: el juego carga `leveldata.level` y nada más. Se
   excluyen y se listan en `meta.unresolved.backups`.

## 9. Siguiente paso exacto

1. ~~**Consumidor en Godot**~~ **hecho (carril AS2)**: `world_map.gd` lee
   `world_positions.json` en carga única y expone `town_position`,
   `distance_towns`, `nearest_town`, `towns_in_radius`, `zone_for_town` y
   `position_status` (§6). Falta que el mapa visual y la arena usen esas
   posiciones en vez de una rejilla; `zone_of(i, j)` (rejilla inversa) no
   existe porque no hay relación afín fiable.
2. **Capa de mapa para el mundo colombiano**: decidir escala y origen (los datos
   vienen en unidades de 0,1 m y ±15 km por eje) y qué mundo es la referencia
   (`base` es el coherente; los mods son mapas alternativos).
3. **Descifrar `filetype` 13** (5 zonas base, con Cannibal Village dentro). El
   punto exacto donde se rompe está documentado: tras `pos`+`rot` de la primera
   instancia aparecen 3 enteros donde el ft15 pone la lista de estados. Con eso
   saldrían los edificios que faltan.
4. **Carreteras** (typecode 53, solo en el leveldata de Newwworld): 2.109 tramos
   con polilínea, listos para `world_positions.json` en un paso aparte.
5. **Alturas**: casar `world Y pos` (typecode 35) con cada edificio por el id de
   estado para tener `y` absoluta.

## 10. Regenerar y validar

```bat
python scripts\parse_leveldata.py
python scripts\validate_world_positions.py
```

`validate_world_positions.py` comprueba la forma del JSON, `meta.counts` contra
las listas, rangos de coordenadas (±200.000 u), coherencia de `y` con `y_status`,
ids correlativos, el cruce con `towns.json` (id, nombre y strid), que las
posiciones derivadas copien a su origen, `bounds`/`centroide` contra los edificios,
`link` coherente con `zone_cells` y 12 **casos negativos** (cada mutación tiene
que fallar). No entra en `re game -Test`: es la suite del carril AN, como
`test_world_map.gd` lo es del carril AG.
