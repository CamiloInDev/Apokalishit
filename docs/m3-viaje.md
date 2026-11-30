# M3 — viaje y encuentros por el mundo medido

> Carril **BU**. Estado: **funcional y con tests headless**. Desde el campamento
> se eligen 4-6 destinos cercanos con su distancia real, se gasta tiempo de
> marcha y, por el camino, sale una pelea con la facción del destino, un
> buhonero o nada. Fecha: 2026-11-30.
>
> Lo **medido** son los pueblos, sus coordenadas, su región, su población y su
> facción de tema. El **tiempo de marcha**, las probabilidades y los topes son
> **diseño**: nada de eso está en el FCS.

## 1. Cómo se viaja

En el campamento:

| Tecla | Acción |
|---|---|
| `8` | abre la lista de **4-6 destinos cercanos** |
| `1..6` | viaja al destino elegido |
| `ESC` | vuelve al campamento sin viajar |

La lista del HUD trae, por destino: nombre propio, región, facción dominante,
distancia en km, días de marcha y tier de botín:

```
VIAJAR — 1..6 elige · ESC vuelve al campamento
  1) Raudal Grande (El Bajo Monte) · Los Salineros · 1,75 km · 1 día(s) · botín high
  2) Chagra Alta (El Bajo Monte) · Los Velados · 1,85 km · 1 día(s) · botín high
  3) La Chagra (El Bajo Monte) · Los Tóxicos · 2,28 km · 2 día(s) · botín mid
  …
  marcha: 2,0 km/día · hasta 6 destinos · sin dos encuentros seguidos
```

Al viajar:

1. **Pasan los días**: `días = max(1, ceil(km / 2,0))`. El campamento (la
   caravana) se muda al destino: la siguiente lista se calcula **desde allí**, y
   el camino de vuelta aparece en ella.
2. Todos los luchadores vivos ganan **atletismo** (4 XP por día, ver
   `docs/m3-progresion.md`). El camino **no cura**: solo pasa el día.
3. Se tira **un** encuentro: `pelea`, `comerciante` o `nada`.
   - **pelea** → se monta la arena en el acto con la escuadra de la facción del
     destino (teclas de combate de siempre).
   - **comerciante** → se abre la tienda corta con **-20 %**; se cierra con
     `ESC` y el buhonero se va.
   - **nada** → vuelta al campamento con la novedad en el diario.

## 2. Tabla de destinos de ejemplo (Quebrada Verde, día 1)

Ancla del campamento: `trade_outpost` → **Quebrada Verde** (El Bajo Monte).
Es una colocación **medida** de `world_positions.json` elegida como «la plaza de
La Pausa» (**decisión de diseño**: un puesto de trueque en un cruce). Las
distancias salen de las coordenadas medidas, no de una rejilla.

| # | Pueblo (id medido) | Nombre propio | Región | Facción (tema) | km | Días | Botín |
|---|---|---|---|---|---|---|---|
| 1 | `world_s_end` | Raudal Grande | El Bajo Monte | Los Salineros | 1,75 | 1 | high |
| 2 | `farm_ruins` | Chagra Alta | El Bajo Monte | Los Velados | 1,85 | 1 | high |
| 3 | `scout_post` | La Chagra | El Bajo Monte | Los Tóxicos | 2,28 | 2 | mid |
| 4 | `flotsam_village` | Claro Solo | El Bajo Monte | Los Tóxicos | 2,33 | 2 | mid |
| 5 | `guard_outpost` | Caño Angosto | El Bajo Monte | La Contaduría | 2,97 | 2 | mid |
| 6 | `okran_s_fist_override_half_destroyed_2` | Loma de Carbón | Los Altos | Los Velados | 3,07 | 2 | high |

Las tres facciones que pidió el mundo (**Los Velados**, **Los Tóxicos** y **La
Banda del Sur**) están en el mundo propio; con este ancla, la lista inicial trae
a Los Velados y a Los Tóxicos. La Banda del Sur tiene un pueblo a 1,06 km
(`ghost_village`, Bajo Callado), pero es una **ruina sin población** y el filtro
estricto la deja fuera a propósito: no se manda una escuadra a un pueblo vacío.
Cambiar el ancla o relajar el filtro (población > 0) son decisiones de diseño
declaradas y cambiarían la tabla; el test fija esta.

## 3. Cómo se elige el destino

`Travel.destinations(run)`:

1. Toma la posición de referencia del pueblo donde acampa (`WorldMap`).
2. Pide a `WorldMap.towns_in_radius` los pueblos a ≤ **6 km** (60.000 u).
3. Descarta el pueblo actual, los que están a **< 50 m** (colocaciones
   `override` en la misma coordenada), los retirados y los que no tienen
   topónimo propio.
4. Filtro **estricto**: facción de tema distinta de `sin_faccion` y población
   > 0. Si quedan menos de 4, se relaja (entran pueblos sin facción).
5. Deduplica por coordenada redondeada a 10 m (varios `override` comparten
   sitio), ordena por distancia (y por id en empate) y corta a **6**.

Con `world = ""` se usa el **plano de referencia** de `world_positions.json`, el
mismo que particiona `town_regions.json`; los mundos explícitos (`base`,
`Newwworld`, `rebirth`, `Dialogue`) no se mezclan entre sí (ver
`docs/m3-mapa.md` §6).

## 4. Encuentros: deterministas y sin repetición

`Travel.encounter_for(run, destino)` tira con un hash FNV-1a de
`semilla | pueblo | viajes | día` — nada del RNG del motor, así que la misma
partida da la misma secuencia:

| Tirada (0..99) | Resultado | Probabilidad (diseño) |
|---|---|---|
| `< 40` | pelea | 40 % |
| `40..69` | comerciante | 30 % |
| `70..99` | nada | 30 % |

- **No dos encuentros seguidos**: si `run.last_travel.encounter` fue `pelea` o
  `comerciante`, el viaje siguiente sale `nada` sin tirar. La regla se guarda con
  la partida (`last_travel`), así que sobrevive a guardar y cargar.
- En 200 semillas sobre el primer destino el reparto real del hash ronda el
  30-40 % por rama, y el test exige que aparezcan las tres.
- El encuentro se resuelve **una vez por viaje** y la pelea lo **consume**
  (`RunLoop.finish_battle` limpia `pending_encounter`).

La escuadra del destino:

- **Facción**: la del tema que `world_names.json` asigna al pueblo (carril BB,
  puente medido→tema de `docs/m3-colombia.md` §4.8). Si el pueblo no está en el
  archivo, se invierte `FactionProfile.MEASURED_FACTION`.
- **Composición**: `AIDirector.squad_for(faccion, rol, semilla)` con el rol que
  el pueblo declara (`WorldMap.guard_role`: `residents`, `bar`, `roaming`,
  `default_resident` o `default`) y una semilla estable (partida + pueblo).
- **Tamaño**: el de la escuadra recortado a **1..4** y al tope del día
  (`1 + día/2`, el mismo del bucle de partida). Día 1 = 1 rival.
- **Doctrina**: `Fighter.set_faction(tema, false)` aplica multiplicadores
  (±10 %) y slots de la facción **sin** cambiar la plantilla: la dificultad la
  marca el día (`15` → `30` → `retired_soldier`).
- **Arma**: las etiquetas del tema (`gear.weapons`, p. ej.
  `machete_de_penitencia`) se traducen a categoría medida con
  `FactionProfile.weapon_class` y se elige un arma de `weapons.json` de esa
  categoría (determinista). **Límite**: la calidad/grada del arma no se modela;
  la armadura es el set por defecto a la calidad del día.
- **Voz**: el saludo (`T`) usa el pack propio de la facción del destino.

## 5. Botín del destino

`Travel.loot_tier_for(población, agresión)` (**diseño** sobre datos derivados):

| Condición | Tier |
|---|---|
| población ≥ 100 **o** agresión de la facción ≥ 70 | `high` |
| población ≥ 20 **o** agresión ≥ 55 | `mid` |
| resto | `low` |

El campamento lo pasa a la arena (`arena.loot_tier`), así que **el mismo combate
suelta mejor botín en un pueblo grande o de facción dura**. Los pools y niveles
`low/mid/high` son los medidos de `economy.json` (`loot_tiers`); la asignación
por destino es diseño.

## 6. Medido vs. diseño

| Pieza | Origen | Estado |
|---|---|---|
| Pueblos, coordenadas y distancias | `world_positions.json` (carril AN) | **medido** |
| Región de cada pueblo | `town_regions.json` (BC) / `world_names.json` (BB) | **medido** |
| Población (rango derivado) | `towns.json` | **medido/derivado** |
| Facción dominante del pueblo | `world_names.json` + puente `MEASURED_FACTION` | **medido + puente declarado** |
| Composición de la escuadra | `squads.json` vía `AIDirector` | **medido** |
| `attack_slots` de la facción | perfil de tema (BA) | base medida, extra de diseño |
| Marcha diaria (2 km/día) | — | **diseño** |
| Radio (6 km), 4-6 destinos, 50 m de corte | — | **diseño** |
| Probabilidades 40/30/30 y «no dos seguidos» | — | **diseño** |
| Días = distancia / marcha (mínimo 1) | — | **diseño** |
| Tier por población/agresión | — | **diseño** |
| Descuento del buhonero (-20 %) | precios de `Economy` | **diseño** sobre precio medido |
| Arma del rival por categoría del tema | etiqueta del tema → categoría de `weapons.json` | **heurística provisional** |

## 7. Guardado

En el sobre `run_v1` (claves **opcionales**, sin subir versión):

```json
"home_town": "trade_outpost",
"current_town": "farm_ruins",
"trips": 3,
"last_travel": { "town": "farm_ruins", "name": "Chagra Alta", "days": 1,
                 "encounter": "pelea", "day_from": 4, "day_to": 5,
                 "loot_tier": "high" },
"pending_encounter": { "kind": "pelea", "theme_faction": "procesion_del_clavo", ... }
```

- Un guardado anterior al carril no trae estas claves: se carga con el ancla,
  `trips = 0` y sin encuentro pendiente.
- `trips` negativo, `last_travel`/`pending_encounter` que no son objeto o
  `home_town`/`current_town` que no son texto rechazan la carga entera
  (`{ok:false}`), como el resto del sobre.

## 8. API

```gdscript
const TR := preload("res://scripts/travel.gd")

TR.destinations(run)            # 4..6 fichas de destino
TR.travel_to(run, dest)         # gasta días, mueve el campamento, tira encuentro
TR.encounter_for(run, dest)     # "pelea" | "comerciante" | "nada" (no muta)
TR.encounter_setup(run)         # lo pendiente, para battle_setup
TR.merchant_offers(run)         # tienda del buhonero (-20 %)
TR.clear_encounter(run)
TR.km_between(a, b) / TR.days_for_km(km) / TR.loot_tier_for(pop, agresion)
```

`RunLoop.battle_setup` devuelve `enemy_faction` (tema), `enemy_measured`,
`enemy_role`, `enemy_seed`, `loot_tier` y `enemies`; `camp.start_battle` los
aplica a la arena **antes** de `add_child` (`arena.enemy_faction/role/seed`) y
después fija el tier de botín y la voz del saludo. Sin encuentro pendiente manda
la facción del **origen** (`first_fight.faction`).

## 9. Límites

- **Sin mapa 3D ni viaje visual**: el viaje es una lista de teclas, un contador
  de días y un `Label`.
- **Sin hambre, agua, peaje ni clima**: no se descuenta comida; el camino no
  cura ni hace daño.
- **Sin caminos**: la distancia es la recta entre colocaciones; no hay rutas ni
  terreno que frene.
- **Un solo encuentro por viaje** y sin elección: la tirada decide; no hay
  emboscada voluntaria.
- La facción del pueblo viene del **tema** (carril BB), no de su guarnición
  medida: un pueblo con residentes de otra facción pelea igualmente con la suya
  del tema. Es una decisión de coherencia narrativa, marcada.
- El campamento **se muda** al destino (no hay una base fija con almacén
  separado): es la «caravana» del modo partida.
- Los encuentros no escalan por distancia, solo por día.
- El ancla `trade_outpost` es una colocación genérica del mapa medido: si se
  cambia el ancla, cambian los destinos; el test fija la tabla de ejemplo.

## 10. Tests

```bat
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_travel.gd
```

`test_travel.gd` (**170 checks**): ancla y topónimos; 4-6 destinos únicos,
ordenados, dentro de 6 km, con días coherentes, región, facción del tema,
facción medida y población; distancias contra `WorldMap`; tiers; encuentros
deterministas y reparto de las tres ramas; «no dos seguidos»; efectos del viaje
(día, `trips`, pueblo, atletismo, diario); errores; `battle_setup` del encuentro
(facción, tier, 1..4 rivales, consumo al pelear); buhonero con descuento y compra
real; campamento headless con tecla de viaje, HUD, arena de la facción del
destino (doctrina + arma), XP de la pelea y muerte que cierra la partida.

**Nombre para el lanzador:** `test_travel.gd` (suite nueva).
