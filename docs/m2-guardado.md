# M2 — Guardado y carga de partida (carril AR)

Un guardado es **un archivo JSON versionado** en `user://save.json`
(`GameState.DEFAULT_PATH`), escrito por `game/scripts/game_state.gd`. Guarda lo
que el juego **sabe serializar hoy**: el personaje (equipo e inventario) y su
**condición de combate** (vida por parte, heridas, sangre, stun y KO), más un
bloque de mundo **opcional**. No guarda NPCs, misiones ni el resto del mundo:
lo que falta está listado en §5.

```
GameState.save(path, fighter, world?)   -> Dictionary
GameState.load(path, fighter?)          -> Dictionary
GameState.exists(path)                  -> bool
GameState.clear(path)                   -> bool
GameState.metadata(path)                -> Dictionary
```

Sin autoload y sin tocar `project.godot`: es un script de utilidades estáticas,
como `Faction` / `WorldMap`. No se ha integrado en la arena (no hay tecla de
guardar); la arena y `damage.gd` siguen intactos.

---

## 1. Esquema del archivo (versión 2)

Ejemplo real de `save()` con un personaje equipado y herido:

```json
{
  "created": "2026-11-29T17:31:05",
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
    "combat": {
      "bleed_rate": 2.88,
      "blood": 143.76,
      "blood_ko_timer": 0.0,
      "blood_loss_accum": 6.24,
      "hp": 118.0,
      "ko_buildup": 6.51020408163265,
      "ko_by_blood": false,
      "ko_by_stun": false,
      "max_hp": 150.0,
      "part_damage": {
        "chest": 12.0,
        "head": 0.0,
        "left_arm": 0.0,
        "left_leg": 0.0,
        "right_arm": 20.0,
        "right_leg": 0.0,
        "stomach": 0.0
      },
      "part_severed": {
        "chest": false,
        "head": false,
        "left_arm": false,
        "left_leg": false,
        "right_arm": true,
        "right_leg": false,
        "stomach": false
      },
      "race_id": "human",
      "stagger_timer": 0.0,
      "stun": 4.51020408163265,
      "version": 1,
      "wound_bleed_mult": 1.2
    },
    "inventory": {
      "bread": 2,
      "steel_bars": 3
    },
    "label": "P1",
    "version": 1,
    "weapon_id": "katana@ancient/refitted_blade"
  },
  "version": 2,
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
| `version` | versión del **archivo**: hoy `2` (`GameState.VERSION`) | `save` |
| `created` | fecha UTC ISO-8601 de **creación de la partida**; se conserva al re-guardar | `save` |
| `player` | **fuente de verdad** del personaje: `Fighter.serialize()` (`version` del bloque de equipo, `label`, `weapon_id`, `armor_id`, `armor_set`, `inventory`) + `combat` | `Fighter` |
| `player.combat` | **condición de la partida**: `Fighter.serialize_combat()` (v2) | `Fighter` |
| `equipment` | espejo de lectura: `weapon_id`, `armor_id`, `armor_set` | `save` |
| `inventory` | espejo de lectura: `id -> cantidad` | `save` |
| `world` | **opcional**: solo se escribe si queda algo tras validar | `save` |
| `world.faction_relations` | `"a\|b" -> entero -100..100` (la clave de `Faction._pair_key`) | llamante |
| `world.town_state` | `town_id -> {campo: valor}` libre | llamante |

### 1.1 `player.combat` (condición de la partida, versión 1)

| Campo | Origen en `Fighter` | Notas |
|---|---|---|
| `version` | `COMBAT_STATE_VERSION` = 1 | versión del bloque, independiente del archivo |
| `max_hp` | `max_hp` | sin él, el daño por parte no significaría lo mismo al cargar |
| `hp` | `hp` | **derivado**: al cargar se recalcula `max_hp − Σ part_damage` |
| `race_id` | `race_id` | de la raza sale la sangre máxima (`race_stats.json`) |
| `part_damage` | `part_damage` | las 7 partes de `Fighter.PARTS`, números ≥ 0 |
| `part_severed` | `part_severed` | las 7 partes, booleanos |
| `blood` | `blood` | puede ser negativo (KO a −25) |
| `bleed_rate` | `bleed_rate` | informativo: al cargar se recalcula |
| `blood_loss_accum` | `blood_loss_accum` | total perdido en la partida |
| `blood_ko_timer` | `blood_ko_timer` | **el único reloj de KO** del modelo (75 s + heridas). No existe un `ko_timer` aparte: el KO por aturdimiento es la bandera `ko_by_stun` |
| `ko_by_blood` | `ko_by_blood` | KO por sangre (sin tocar la vida) |
| `ko_by_stun` | `ko_by_stun` | KO por el segundo umbral de stun (prototipo, apagado por defecto) |
| `stun` | `stun` | acumulado actual |
| `ko_buildup` | `ko_buildup` | acumulado del segundo umbral |
| `stagger_timer` | `stagger_timer` | tambaleo en curso (segundos) |
| `wound_bleed_mult` | `wound_bleed_mult` | `bleed mult` del arma de la última herida; sin él, el sangrado en curso se cortaría |

- **No viajan** `last_damage` ni `last_block_chance`: describen el último golpe,
  no la condición.
- **`stun_ko_enabled` tampoco**: es un interruptor de prototipo por instancia
  (tests, experimentos), no estado de partida; se conserva el del `Fighter`
  destino.
- **`player` manda.** `equipment` e `inventory` existen para poder inspeccionar
  el guardado sin conocer el formato del `Fighter` (HUD de partidas, editor de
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

## 2. Versionado y migración

| Versión del archivo | Qué trae | Cómo se lee |
|---|---|---|
| **1** | personaje (equipo/inventario) y mundo; **sin** `player.combat` | se **migra**: se aplica el equipo y se deja al luchador **sano** (`Fighter.reset()`), aviso `migrado_v1`, `migrated = true`, `migrated_from = 1` |
| **2** | lo anterior + `player.combat` | se aplica personaje y condición |

Reglas de validación:

| Caso | Comportamiento |
|---|---|
| `version` ausente / no numérica / no entera / `< MIN_VERSION` (1) / `> VERSION` (2) | error `version` |
| `version` entera escrita como float (`1.0`, `2.0`) | se acepta |
| v1 sin `combat` | **migración** (sano + aviso) |
| v1 con `combat` válido | se aplica tal cual (híbrido escrito a mano) |
| v2 **sin** `combat` | error `combate` |
| v2 con `combat` que no es objeto | error `combate` |
| `combat` con `version` no entera o ≠ 1 | error `combate` |
| `combat` sin una de las 7 partes o sin un campo del esquema | error `combate` |
| `combat` con un tipo malo (`hp` texto, `ko_by_blood` texto, `severed` no bool…) | error `combate` |
| `combat.max_hp <= 0` o `part_damage` negativo | error `combate` |
| `combat.hp` incoherente con las partes (> 0.5 de diferencia) | **no** invalida: aviso y se recalcula (manda la suma) |
| campo desconocido (raíz, `player`, `equipment`, `combat`, `world`) | se ignora con un aviso en `warnings` |
| parte desconocida dentro de `combat` | se ignora con aviso (compatibilidad hacia delante) |
| `created` no textual | se ignora con aviso; no invalida el guardado |

En un error `combate` el luchador **no se toca**: ni equipo, ni vida, ni sangre.
La validación ocurre entera en `_read()` antes de aplicar nada.

`save()` sobre un archivo **válido** conserva su `created` (la partida no cambia
de fecha porque se vuelva a guardar). Sobre un archivo corrupto o de otra
versión escribe un `created` nuevo.

Para romper el formato se sube `VERSION` y se añade una rama de migración en
`_read()`; `MIN_VERSION` marca hasta dónde se puede leer. Hoy: archivo 2,
migración 1 → 2, bloque `combat` en su versión 1.

---

## 3. API y resultados

### 3.1 `save(path, fighter, world := {})`

```gdscript
var res := GameState.save(GameState.DEFAULT_PATH, fighter, {
    "faction_relations": {"holy_nation|shek_kingdom": -40},
    "town_state": {"admag": {"conquistado": true}},
})
# {ok, path, error, message, version, created, bytes, warnings, player, combat, ...}
```

- `fighter` tiene que exponer `serialize()` **y** `serialize_combat()`; si no,
  `{ok: false, error: "sin_luchador"}` / `"luchador_no_serializable"`.
- El texto JSON se genera **antes** de abrir el archivo: un fallo de
  serialización no deja el guardado a medias.
- `world` vacío (`{}`) no escribe el bloque.

### 3.2 `load(path, fighter := null)`

Aplica `fighter.load_state(player)` y, si hay condición,
`fighter.load_combat(player.combat)`. Devuelve:

| Campo | Significado |
|---|---|
| `ok` | el archivo se leyó y la estructura/versión son válidas |
| `error` / `message` | motivo legible (`""` si `ok`) |
| `version`, `created` | del archivo |
| `state` | objeto JSON crudo (depuración) |
| `player`, `combat` | bloques aplicados (o reconstruidos) |
| `equipment`, `inventory`, `world` | bloques leídos |
| `warnings` | avisos: campos desconocidos, descartes, espejos que no coinciden, ids malos, `hp` recalculado, `migrado_v1` |
| `applied` | se le pasó un `fighter` y se aplicó |
| `fighter_ok` | resultado de `load_state` (ids inexistentes → `false`) |
| `combat_ok` | resultado de `load_combat` (`true` si no había condición) |
| `migrated`, `migrated_from` | v1 migrado y desde qué versión |

- **`load_state` puede devolver `false` y el `load` seguir siendo `ok`**: el
  archivo era válido y lo malo fue un id del equipo. Se avisa en `warnings`.
- Sin `fighter` es una lectura pura (`applied: false`), útil para el menú de
  partidas.
- La migración v1 hace `Fighter.reset()` **antes** de cargar el equipo: la vida,
  la sangre y las heridas vuelven a cero y el aviso lo dice.

### 3.3 `exists`, `clear`, `metadata`

```gdscript
GameState.exists(path)                 # bool; "" -> false
GameState.clear(path)                  # true si existia y se borro
GameState.metadata(path)               # resumen sin aplicar nada
```

`metadata` devuelve `{ok, path, error, message, exists, version, created, bytes,
player_label, weapon_id, armor_slots, inventory_ids, inventory_units, hp, max_hp,
blood, parts_damaged, parts_severed, ko, migrated, faction_relations, towns,
warnings}`. Es barato (lee y valida el archivo) y no necesita un `Fighter`: sirve
para el listado de partidas. `ko` aplica el mismo criterio que `Fighter.is_ko()`
(vida a 0, KO por sangre/stun o una parte `death` destruida). En v1
`hp`/`max_hp`/`blood`/`ko` valen 0/0/0/`false` y `migrated` es `true`: no hay
condición que leer.

### 3.4 Códigos de error

| `error` | Cuándo |
|---|---|
| `ruta_vacia` | `path` vacío o solo espacios |
| `sin_luchador` | `save()` sin `serialize()` / `load()` con algo que no es un `Fighter` |
| `luchador_no_serializable` | `serialize()`/`serialize_combat()` no devolvieron un `Dictionary` |
| `json_no_serializable` | el estado no se pudo convertir a JSON |
| `escritura` | no se pudo abrir/escribir el archivo (`message` trae el error) |
| `no_existe` | no hay archivo en `path` |
| `json_invalido` | archivo vacío, trunco, `null` o texto que no es JSON |
| `estructura` | JSON válido pero no es un objeto, o `player` no es objeto y no hay espejos |
| `version` | ausente, no numérica, menor que `MIN_VERSION` o mayor que `VERSION` |
| `combate` | v2 sin `combat` o `combat` mal formado (la validación es estricta) |

Un guardado corrupto es un **caso esperado**: se usa `JSON.new().parse()` (que no
imprime el `ERROR` del motor) y se devuelve `{ok: false}`. Nunca hay excepción ni
el luchador queda a medias.

---

## 4. Qué se guarda y qué no (versión 2)

| Se guarda | Dónde |
|---|---|
| Arma, con su id de instancia (`tipo@fabricante/modelo`) y su grada | `player.weapon_id` |
| Armadura por slot, con calidad (`slot -> id@nivel`) | `player.armor_set` |
| Inventario (`id -> cantidad`), incluidos ids de instancia | `player.inventory` |
| Vida por parte y partes amputadas | `player.combat.part_damage` / `part_severed` |
| Vida total, vida máxima y raza | `player.combat.hp` / `max_hp` / `race_id` |
| Sangre, pérdida acumulada, sangrado en curso y su arma | `player.combat.blood` / `blood_loss_accum` / `bleed_rate` / `wound_bleed_mult` |
| Stun, acumulado de KO, tambaleo | `player.combat.stun` / `ko_buildup` / `stagger_timer` |
| KO por sangre (con su reloj) y por stun | `player.combat.ko_by_blood` / `blood_ko_timer` / `ko_by_stun` |
| Relaciones de facción modificadas (si el llamante las pasa) | `world.faction_relations` |
| Estado de pueblo (si el llamante lo pasa) | `world.town_state` |

| **No** se guarda | Por qué | Dónde está |
|---|---|---|
| El último golpe (`last_damage`) y la última tirada de bloqueo | transitorios, no son condición | `fighter.gd` |
| `stun_ko_enabled` | interruptor de prototipo por instancia, no estado de partida | `fighter.gd` |
| NPCs, escuadras instanciadas, botín en el suelo | no hay instancias persistentes; el botín es del libro de la ronda | `arena_model.gd`, `ai_director.gd` |
| Posición del jugador, pueblo actual, cámara | no hay escena de mundo jugable todavía | `world_map.gd` |
| Misiones, diálogo elegido, reputación por PNJ | no hay modelo de misión; `dialogue.gd` solo evalúa un grafo | `dialogue.gd` |
| Hora del mundo, clima, `WORLD_EVENT_STATE` | el tipo tiene 0 registros en el volcado | `docs/m2-facciones.md` §8 |
| Tiendas, precios aplicados, dinero | no hay economía viva (`vendor money` vacío) | `docs/m2-economia.md` §8 |
| Familia/relaciones del personaje, heridas permanentes, prisioneros | sin modelo | — |
| Semilla del RNG, `loot_round` de la arena | es estado de la demo, no de la partida | `arena_model.gd` |

---

## 5. Qué falta (en orden sugerido)

1. **Integración en el juego.** No hay tecla de guardar/cargar ni menú de
   partidas: `GameState` está probado pero no conectado. El sitio natural es la
   arena (`F5`/`F9`) o una escena de menú cuando exista.
2. **NPCs y escuadras.** Instanciar `AIDirector`/`WorldMap` requiere ids
   estables por PNJ (hoy las escuadras son plantillas, no individuos) y guardar
   su estado (vivo/KO, equipo, posición).
3. **Mundo vivo.** `town_state` está listo como contenedor, pero nadie lo llena:
   falta la simulación (conquista, guarnición actual, precios locales) y el
   `WORLD_EVENT_STATE` medido.
4. **Misiones y diálogo.** No hay modelo de misión; `dialogue.gd` no guarda el
   progreso del grafo. Habría que añadir `quests` y `dialogue_state` al bloque
   `world` con su propia versión.
5. **Varias ranuras, autosave y metadatos ricos** (`user://saves/slot_N.json`,
   nombre del jugador, hora jugada, captura). `metadata()` ya da la base.
6. **Escritura atómica y checksum.** Hoy se escribe directo (se serializa antes,
   así que no hay archivo a medias por un error de datos; sí podría quedar
   truncado si el proceso muere durante la escritura). Un `.tmp` + renombrado y
   un hash del contenido cerrarían eso.
7. **Ajuste del equilibrio del guardado**: el KO por stun hoy se guarda tal cual
   aunque `ENABLE_STUN_KO` esté apagado por defecto (es un estado de prototipo).
   Cuando el stun deje de ser provisional (§5 de `docs/m2-combate.md`), el
   bloque `combat` puede cambiar: subir su `version` y migrar.

---

## 6. Verificación

```bat
re.cmd game -Test
```

Suite **26** (`game/scripts/test_game_state.gd`, **351 checks**), en
`user://test_game_state_*.json` y limpiada al empezar y al terminar (no toca
`user://save.json`). Comprueba:

- ida/vuelta con arma de instancia, 5 slots con calidad e inventario; los
  espejos coinciden con `player`; sin mundo no se escribe `world`; `save` no
  muta al luchador; un guardado v2 trae `player.combat` con las 7 partes.
- **condición**: pecho/estómago/brazo con daño, brazo amputado, sangre perdida,
  sangrado en curso, stun, `ko_buildup`, tambaleo y KO por stun vuelven exactos
  (`serialize_combat` idéntico); cargar sobre un luchador sano le pisa la
  condición con la guardada; `last_damage` no viaja.
- **KO por sangre**: sangre negativa, reloj de 75 s, pérdida acumulada y
  `wound_bleed_mult` se restauran; sigue siendo KO y no muerte.
- **`max_hp`**: un guardado de 120 se carga en un luchador de 150 y rehace
  `part_max` (head 14.4, chest 30) con `hp = 96`.
- **migración v1**: sin luchador y con un luchador herido y KO; el resultado es
  un luchador sano, con el equipo del v1, `migrated`, `migrated_from = 1` y el
  aviso `migrado_v1`; `metadata` lo informa.
- **combat mal formado** (11 casos: campo ausente, tipo malo, parte negativa,
  parte ausente, `severed` no bool, versión del bloque, `max_hp` 0, `race_id`
  numérica, texto en vez de objeto) → error `combate` y `_snapshot` del luchador
  intacto (vida, sangre, partes, stun, arma, armadura, inventario).
- **v2 sin `combat`** → error `combate`, nada aplicado.
- **`hp` incoherente** con las partes → se avisa y se recalcula.
- **`load_combat` directo**: `null`/texto/`{}`/tipo malo → `false` sin tocar;
  copia defensiva de `serialize_combat`; raza desconocida → `false` y conserva la
  raza aplicando el resto; campos y partes extra no rompen; negativos se
  recortan.
- mundo: relaciones (-40 exacto, 300 → 100 con aviso), `town_state`, parejas sin
  `|` y valores no numéricos descartados, campo de mundo desconocido avisado.
- versión futura/texto/0/ausente → `{ok:false, error:"version"}` sin tocar nada;
  `1.0` se acepta.
- JSON corrupto, vacío, `null`, array, `player` no-objeto y JSON truncado →
  error controlado, sin excepción y sin tocar al luchador.
- archivo ausente: `exists`, `load`, `metadata` y `clear`.
- campos desconocidos en raíz, `player`, `equipment`, `combat` y `world` →
  avisos y carga correcta de lo conocido.
- reconstrucción desde los espejos (sin `player`) y espejos que no coinciden
  (manda `player`, 3 avisos).
- `metadata` (label, arma, slots, ids, unidades, vida, sangre, partes, KO,
  `migrated`) y `clear`.
- `created` se conserva al re-guardar y se refresca sobre un corrupto.
- doble ida/vuelta determinista (condición incluida) y `save`/`load` sin
  luchador.
- invariantes de esquema: `GameState.VERSION == 2`, `MIN_VERSION == 1`,
  `COMBAT_VERSION == Fighter.COMBAT_STATE_VERSION`, `BODY_PARTS == Fighter.PARTS`
  y `PART_HP_FRACTION` == el del motor.

Las otras 25 suites siguen en verde con `re.cmd game -Test`.
