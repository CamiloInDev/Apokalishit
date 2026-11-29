# M2 — Guardado y carga de partida (carril AR)

Un guardado es **un archivo JSON versionado** en `user://save.json`
(`GameState.DEFAULT_PATH`), escrito por `game/scripts/game_state.gd`. Guarda lo
que el juego **sabe serializar hoy**: el personaje (equipo e inventario, vía
`Fighter.serialize()`) y un bloque de mundo **opcional**. No guarda el combate
en curso, ni NPCs, ni misiones: lo que falta está listado en §5.

```
GameState.save(path, fighter, world?)   -> Dictionary
GameState.load(path, fighter?)          -> Dictionary
GameState.exists(path)                  -> bool
GameState.clear(path)                   -> bool
GameState.metadata(path)                -> Dictionary
```

Sin autoload y sin tocar `project.godot`: es un script de utilidades estáticas,
como `Faction` / `WorldMap`. No se ha integrado en la arena (no hay tecla de
guardar); la arena y `fighter.gd` siguen intactos.

---

## 1. Esquema del archivo (versión 1)

Ejemplo real de `save()` con un personaje equipado:

```json
{
  "created": "2026-11-29T17:20:52",
  "equipment": {
    "armor_id": "armoured_rags@70",
    "armor_set": {
      "body": "armoured_rags@70",
      "head": "armoured_hood@70"
    },
    "weapon_id": "katana@ancient/refitted_blade"
  },
  "inventory": {
    "bread": 2,
    "steel_bars": 3
  },
  "player": {
    "armor_id": "armoured_rags@70",
    "armor_set": {
      "body": "armoured_rags@70",
      "head": "armoured_hood@70"
    },
    "inventory": {
      "bread": 2,
      "steel_bars": 3
    },
    "label": "P1",
    "version": 1,
    "weapon_id": "katana@ancient/refitted_blade"
  },
  "version": 1,
  "world": {
    "faction_relations": {
      "holy_nation|shek_kingdom": -40
    },
    "town_state": {
      "admag": {
        "conquistado": true
      }
    }
  }
}
```

| Bloque | Contenido | Quién lo escribe |
|---|---|---|
| `version` | entero, hoy `1` (`GameState.VERSION`) | `save` |
| `created` | fecha UTC ISO-8601 de **creación de la partida**; se conserva al re-guardar | `save` |
| `player` | **fuente de verdad** del personaje: `Fighter.serialize()` (`version`, `label`, `weapon_id`, `armor_id`, `armor_set`, `inventory`) | `Fighter` |
| `equipment` | espejo de lectura: `weapon_id`, `armor_id`, `armor_set` | `save` |
| `inventory` | espejo de lectura: `id -> cantidad` | `save` |
| `world` | **opcional**: solo se escribe si queda algo tras validar | `save` |
| `world.faction_relations` | `"a\|b" -> entero -100..100` (la clave de `Faction._pair_key`) | llamante |
| `world.town_state` | `town_id -> {campo: valor}` libre | llamante |

- **`player` manda.** `equipment` e `inventory` existen para poder inspeccionar
  el guardado sin conocer el formato del `Fighter` (HUD de partidas, un editor de
  guardados) y para reconstruir el personaje si un archivo no trae `player`
  (escrito a mano o por otra herramienta). Si los espejos no coinciden con
  `player`, se carga `player` y se avisa.
- **Los ids no se validan aquí.** Validar contra `weapons.json`,
  `armors.json` o `economy.json` es trabajo de `Fighter.load_state()`, que
  descarta lo que no existe y devuelve `false` (`docs/m2-combate.md` §1.10).
  `GameState` solo comprueba la **estructura** (tipos y rangos), que es lo único
  que puede impedir leer el archivo. Así un guardado de una versión anterior del
  catálogo no se rechaza en bloque: se carga lo que sigue existiendo.
- **`world` tampoco valida ids**: `town_state` es libre y una relación con una
  facción que ya no está se conserva (el consumidor decide). Solo se valida la
  forma: pareja con `|`, valor numérico, rango -100..100 (fuera de rango se
  recorta con aviso).

---

## 2. Versionado

| Regla | Comportamiento |
|---|---|
| `version` ausente | error `version`: *"el guardado no trae version"* |
| `version` no numérica | error `version` |
| `version < MIN_VERSION` (1) | error `version` |
| `version > VERSION` | error `version`: *"guardado de version 99; este juego solo entiende hasta la 1"* |
| `version` entera escrita como float (`1.0`) | se acepta (`int(1.0) == 1`) |
| `created` no textual | se ignora con aviso; no invalida el guardado |
| campo desconocido (raíz, `player`, `equipment`, `world`) | se ignora con un aviso en `warnings` |

`save()` sobre un archivo **válido** conserva su `created` (la partida no cambia
de fecha porque se vuelva a guardar). Sobre un archivo corrupto o de otra
versión escribe un `created` nuevo.

Cuando haya que romper el formato se sube `VERSION` y se añade una rama de
migración en `_read()`; `MIN_VERSION` marca hasta dónde se puede leer. Hoy solo
existe la 1, así que no hay migraciones.

---

## 3. API y resultados

### 3.1 `save(path, fighter, world := {})`

```gdscript
var res := GameState.save(GameState.DEFAULT_PATH, fighter, {
    "faction_relations": {"holy_nation|shek_kingdom": -40},
    "town_state": {"admag": {"conquistado": true}},
})
# {ok, path, error, message, version, created, bytes, warnings, player, ...}
```

- `fighter` tiene que exponer `serialize()`; si no, `{ok: false, error: "sin_luchador"}`.
- El texto JSON se genera **antes** de abrir el archivo: un fallo de
  serialización no deja el guardado a medias.
- `world` vacío (`{}`) no escribe el bloque.

### 3.2 `load(path, fighter := null)`

Aplica `fighter.load_state(player)` y devuelve:

| Campo | Significado |
|---|---|
| `ok` | el archivo se leyó y la estructura/versión son válidas |
| `error` / `message` | motivo legible (`""` si `ok`) |
| `version`, `created` | del archivo |
| `state` | objeto JSON crudo (depuración) |
| `player` | bloque aplicado (o reconstruido) |
| `equipment`, `inventory`, `world` | bloques leídos |
| `warnings` | avisos: campos desconocidos, descartes, espejos que no coinciden, ids malos |
| `applied` | se le pasó un `fighter` y se llamó a `load_state` |
| `fighter_ok` | resultado de `load_state` (ids inexistentes → `false`) |

- **`load_state` puede devolver `false` y el `load` seguir siendo `ok`**: el
  archivo era válido y lo malo fue un id del equipo. Se avisa en `warnings`.
- Sin `fighter` es una lectura pura (`applied: false`), útil para el menú de
  partidas.
- **No toca vida, sangre, stun ni heridas.**

### 3.3 `exists`, `clear`, `metadata`

```gdscript
GameState.exists(path)                 # bool; "" -> false
GameState.clear(path)                  # true si existia y se borro
GameState.metadata(path)               # resumen sin aplicar nada
```

`metadata` devuelve `{ok, path, error, message, exists, version, created, bytes,
player_label, weapon_id, armor_slots, inventory_ids, inventory_units,
faction_relations, towns, warnings}`. Es barato (lee y valida el archivo) y no
necesita un `Fighter`: sirve para el listado de partidas.

### 3.4 Códigos de error

| `error` | Cuándo |
|---|---|
| `ruta_vacia` | `path` vacío o solo espacios |
| `sin_luchador` | `save()` sin `serialize()` / `load()` con algo que no es un `Fighter` |
| `luchador_no_serializable` | `serialize()` no devolvió un `Dictionary` |
| `json_no_serializable` | el estado no se pudo convertir a JSON |
| `escritura` | no se pudo abrir/escribir el archivo (`message` trae el error) |
| `no_existe` | no hay archivo en `path` |
| `json_invalido` | archivo vacío, trunco, `null` o texto que no es JSON |
| `estructura` | JSON válido pero no es un objeto, o `player` no es objeto y no hay espejos |
| `version` | ausente, no numérica, menor que `MIN_VERSION` o mayor que `VERSION` |

Un guardado corrupto es un **caso esperado**: se usa `JSON.new().parse()` (que no
imprime el `ERROR` del motor) y se devuelve `{ok: false}`. Nunca hay excepción ni
el luchador queda a medias.

---

## 4. Qué se guarda y qué no (versión 1)

| Se guarda | Dónde |
|---|---|
| Arma, con su id de instancia (`tipo@fabricante/modelo`) y su grada | `player.weapon_id` |
| Armadura por slot, con calidad (`slot -> id@nivel`) | `player.armor_set` |
| Inventario (`id -> cantidad`), incluidos ids de instancia | `player.inventory` |
| Relaciones de facción modificadas (si el llamante las pasa) | `world.faction_relations` |
| Estado de pueblo (si el llamante lo pasa) | `world.town_state` |

| **No** se guarda | Por qué | Dónde está |
|---|---|---|
| Vida por parte, sangre, stun, tambaleo, KO, heridas | `Fighter.serialize()` es del **personaje**, no de la partida (§1.10) | `fighter.gd` (`part_damage`, `blood`, `stun`…) |
| NPCs, escuadras instanciadas, botín en el suelo | no hay instancias persistentes; el botín es del libro de la ronda | `arena_model.gd`, `ai_director.gd` |
| Posición del jugador, pueblo actual, cámara | no hay escena de mundo jugable todavía | `world_map.gd` |
| Misiones, diálogo elegido, reputación por PNJ | no hay modelo de misión; `dialogue.gd` solo evalúa un grafo | `dialogue.gd` |
| Hora del mundo, clima, `WORLD_EVENT_STATE` | el tipo tiene 0 registros en el volcado | `docs/m2-facciones.md` §8 |
| Tiendas, precios aplicados, dinero | no hay economía viva (`vendor money` vacío) | `docs/m2-economia.md` §8 |
| Familia/relaciones del personaje, heridas permanentes, prisioneros | sin modelo | — |
| Semilla del RNG, `loot_round` de la arena | es estado de la demo, no de la partida | `arena_model.gd` |

---

## 5. Qué falta (en orden sugerido)

1. **Estado de combate en el guardado.** Añadir a `player` (o a un bloque
   `condition`) `part_damage`, `blood`, `stun`, `ko_by_blood`… Necesita una API
   de `Fighter` para serializar la condición (`load_state` no la toca a
   propósito). Sube `VERSION` a 2 y migra v1 → v2 (los viejos entran con el
   personaje entero).
2. **Integración en el juego.** No hay tecla de guardar/cargar ni menú de
   partidas: `GameState` está probado pero no conectado. El sitio natural es la
   arena (`F5`/`F9`) o una escena de menú cuando exista.
3. **NPCs y escuadras.** Instanciar `AIDirector`/`WorldMap` requiere ids
   estables por PNJ (hoy las escuadras son plantillas, no individuos) y guardar
   su estado (vivo/KO, equipo, posición).
4. **Mundo vivo.** `town_state` está listo como contenedor, pero nadie lo llena:
   falta la simulación (conquista, guarnición actual, precios locales) y el
   `WORLD_EVENT_STATE` medido.
5. **Misiones y diálogo.** No hay modelo de misión; `dialogue.gd` no guarda el
   progreso del grafo. Habría que añadir `quests` y `dialogue_state` al bloque
   `world` con su propia versión.
6. **Varias ranuras, autosave y metadatos ricos** (`user://saves/slot_N.json`,
   nombre del jugador, hora jugada, captura). `metadata()` ya da la base.
7. **Escritura atómica y checksum.** Hoy se escribe directo (se serializa antes,
   así que no hay archivo a medias por un error de datos; sí podría quedar
   truncado si el proceso muere durante la escritura). Un `.tmp` + renombrado y
   un hash del contenido cerrarían eso.
8. **Guardado del equipo sin ids duplicados**: hoy el arma equipada no está en
   el inventario y las piezas tampoco; al cargar hay que respetar esa regla
   (la cumple `load_state`). Si algún día se guardan contenedores habrá que
   reconciliar.

---

## 6. Verificación

```bat
re.cmd game -Test
```

Suite **26** (`game/scripts/test_game_state.gd`, **168 checks**), en
`user://test_game_state_*.json` y limpiada al empezar y al terminar (no toca
`user://save.json`). Comprueba:

- ida/vuelta con arma de instancia, 5 slots con calidad e inventario; los
  espejos coinciden con `player`; sin mundo no se escribe `world`; `save` no
  muta al luchador.
- cargar sobre un luchador **herido** restaura equipo/inventario y deja
  **intactos** vida, sangre, daño por parte y stun.
- mundo: relaciones (-40 exacto, 300 → 100 con aviso), `town_state`, parejas sin
  `|` y valores no numéricos descartados, campo de mundo desconocido avisado.
- versión futura/texto/0/ausente → `{ok:false, error:"version"}` sin tocar nada;
  `1.0` se acepta.
- JSON corrupto, vacío, `null`, array, `player` no-objeto y JSON truncado →
  error controlado, sin excepción y sin tocar al luchador.
- archivo ausente: `exists`, `load`, `metadata` y `clear`.
- campos desconocidos en raíz, `player`, `equipment` y `world` → avisos y carga
  correcta de lo conocido.
- reconstrucción desde los espejos (sin `player`) y espejos que no coinciden
  (manda `player`, 3 avisos).
- `metadata` (label, arma, slots, ids, unidades, pueblos) y `clear`.
- `created` se conserva al re-guardar y se refresca sobre un corrupto.
- doble ida/vuelta determinista y `save`/`load` sin luchador.

Las otras 25 suites siguen en verde con `re.cmd game -Test`.
