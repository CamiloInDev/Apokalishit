# M2 — IA de escuadra: el árbitro

> Generado por el **agente Z** (carril de IA de escuadra, M2) el 2026-11-29.
> Implementación: `game/scripts/ai_director.gd`. Prueba: 133 checks en
> `game/scripts/test_ai_director.gd` (standalone, **no** está en `game.ps1`).
> Constantes: `scripts/export_constants_json.py` → `game/data/constants.json`
> (`combat` y `faction`, medidos en `type_27`). Datos de entrada: `squads.json`,
> `factions.json`, `ai_packages.json`, `race_stats.json` y `constants.json`,
> todos de solo lectura (`docs/m2-facciones.md`). No toca `fighter.gd`,
> `arena_model.gd`, `damage.gd` ni `equipment.gd`.
> **§9 (carril AV, 2026-11-29)** añade la pieza que faltaba: comportamiento
> mínimo por miembro (`game/scripts/enemy_ai.gd`, suite 27) cableado en la arena.

## 1. Qué es y qué no es

Es el **árbitro** que Kenshi necesita y no tiene todavía en el repo: decide

1. **composición** — qué plantilla de escuadra sale y con cuántos de cada PNJ,
2. **mando** — quién es el líder,
3. **cuántos atacan a la vez** — los *attack slots*,

y resuelve las dos preguntas de datos que faltaban: **qué quiere hacer** la
escuadra (`goals`) y **si puede aparecer** (`can_spawn`).

No es IA de comportamiento: no hay máquina de estados, ni pathfinding, ni
objetivos que se cumplen. `goals()` devuelve el plan tal como está en el FCS,
no lo ejecuta. La arena pasó de duelo 1 vs 1 a 1 vs N (§6) y desde el carril AV
cada miembro se mueve, ataca y bloquea con `enemy_ai.gd` (§9); este árbitro
sigue sin ejecutar goals.

## 2. API

```gdscript
const AIDirector := preload("res://scripts/ai_director.gd")

AIDirector.squad_for(faction_id: String, role := "default", seed := 0) -> Dictionary
AIDirector.attack_slots(faction_id: String, race_id: String, consts := {}) -> int
AIDirector.attack_slots_breakdown(faction_id, race_id, consts := {}) -> Dictionary
AIDirector.goals(package_id: String) -> Dictionary
AIDirector.can_spawn(squad, world_state := {}) -> Dictionary

AIDirector.has_race(race_id) -> bool
AIDirector.race_ids() -> Array            # 54, ordenados
AIDirector.reload()                       # solo tests: relee tablas
```

Todas las funciones devuelven un `Dictionary` con `ok` y `error` (salvo
`attack_slots`, que devuelve `int` y tiene su desglose en
`attack_slots_breakdown`). Nunca lanzan error por un id desconocido: lo
declaran.

### 2.1 `squad_for`

```gdscript
{
  ok, error, faction,
  role_requested, role_used, seed,
  template, template_name,
  members: [{id, count, role, animal[, age]}],   # agregado por id+rol
  leader, leaders: [id],                          # mando
  size, size_uncapped, size_cap, capped,          # recalculado / tope global
  size_range: {min, max},                         # declarado en squads.json
  ai_packages: [id], conditions: [{strid, value}],
  warning
}
```

`role` ∈ `default | bar | roaming | special | residents | default_resident |
any`. `any` junta todos los roles de la facción (deduplicado por plantilla).

Códigos de error:

| `error` | cuándo |
|---|---|
| `faccion_desconocida` | el id no está en `factions.json` |
| `rol_desconocido` | el rol no es ninguno de los siete |
| `rol_sin_plantillas` | la facción no declara escuadras en ese rol **ni en la cadena de reserva** |
| `composicion_vacia` | todas sus plantillas están entre las 68 sin composición |
| `escuadra_desconocida` / `escuadra_invalida` | `can_spawn` con un id/objeto que no es escuadra |

### 2.2 `attack_slots` / `attack_slots_breakdown`

`attack_slots` devuelve el entero que la arena necesita. `breakdown` explica de
dónde sale:

```gdscript
{slots, base, extra, raw, cap, capped, source,
 race, race_known, faction, faction_known}
```

* `base`: `consts` del llamante (`max_num_attack_slots` o `max_attack_slots`) >
  `combat.max_num_attack_slots` de `constants.json` (**medido: 1**) >
  búsqueda por clave en cualquier profundidad del JSON > `DEFAULT_MAX_ATTACK_SLOTS
  = 1` con `source = "provisional"`. Fuentes posibles: `"measured"`,
  `"consts:<clave>"`, `"provisional"`.
* `extra`: `extra_attack_slots` de la raza en `race_stats.json` (0 si la raza no
  existe).
* `slots = clamp(base + extra, 1, MAX_ATTACK_SLOTS_CAP = 8)`.
* `faction_id` se acepta para trazabilidad: **ningún campo medido por facción
  cambia los slots**, así que hoy no altera el resultado.

### 2.3 `goals`

```gdscript
{
  ok, error, package, name, clears_existing_jobs, signal_func,
  channels: {leader: [], squad: [], squad2: [], slave: []},
  goals: [{channel, task, name, start_hour, end_hour, weight, from, depth}],
  inherits_from: [id], chain: [id, padre, abuelo...], leads_to: [id],
  tasks: {task_id: {name, classification, targeting, ending, task}},  # enum crudo
  warning
}
```

`goals` es la lista plana (todos los canales, hijo primero y luego los
padres); `channels` la misma información agrupada. `from` es el paquete que
declara el goal y `depth` su distancia (0 = el propio paquete).
`warning = "paquete_sin_goals"` si tras resolver la herencia no queda nada.

### 2.4 `can_spawn`

Acepta la salida de `squad_for` o el id de una plantilla.

```gdscript
{ok, error, squad, evaluated, conditions, passed, failed: [strid],
 unknown: [strid], warning}
```

* Sin `world_state` (o vacío): `evaluated = false`, `ok = true` y aviso
  `world_state_ausente`. Es la situación de hoy: `WORLD_EVENT_STATE` no está en
  el volcado.
* Con estado: cada condición pasa si el entero del estado **es igual** al
  declarado. Un strid que el estado no trae va a `unknown` y hace `ok = false`
  (conservador: no se engendra lo que no se confirma).
* Acepta `{strid: valor}` o `{"states": {strid: valor}}`.
* Sin condiciones: `ok = true`, `evaluated = false`, `warning =
  "sin_condiciones"`.

## 3. Reglas del árbitro (cada una es una decisión, no un dato)

1. **Peso de la plantilla = `priority`** del `ref.squads` (100 en casi todas).
   Si todas valen 0, uniforme. `count` **no** es probabilidad: es cuántas
   existen en el mundo (p. ej. `cannibal_raid_1` en `roaming` tiene 200).
2. **Reserva de rol**: rol pedido → `default` → `default_resident` → `any`.
   `role_used` dice de dónde salió y `warning` lo avisa. Así la arena no se
   queda sin escuadra cuando el pueblo no declara ese rol.
3. **Plantillas sin composición** (68; casi todas generadores) se descartan,
   aunque estén en la lista de la facción.
4. **Cantidades**: `squad`/`squad2`/animales tiran `min..max`; `max = 0`
   significa *fijo en el mínimo* (comprobado en las 967 plantillas). Los
   líderes no tiran: valen su `min` (1..5).
5. **`choosefrom list`**: cuántos salen lo dicen `num_random_chars` y
   `num_random_chars_max` (0 = fijo en el mínimo); **a quién**, la lista, sin
   reemplazo hasta agotarla. El `chance` de cada entrada no se usa (provisional).
6. **Animales fuera de `size`**: el tamaño declarado del FCS no los cuenta; el
   árbitro tampoco. Se devuelven en `members` con `animal = true` y su `age`
   cruda.
7. **`size` recalculado** = suma de cantidades no animales. Sobre las 967
   plantillas, la suma de mínimos y de máximos coincide exactamente con
   `size.min/max` declarado (comprobado al escribir el árbitro); la suite lo
   verifica en las 150 combinaciones facción/rol que devuelven escuadra. Si no
   cayera, el resultado llevaría `warning = "size_fuera_de_rango"` (no se ha
   visto en el volcado sin recorte).
8. **Tope global de escuadra**: `squad_size_cap()` =
   `min(faction.max_squad_size, faction.max_faction_size)` = `min(10, 30)` =
   **10** (`constants.json`, medido). Si la tirada supera el tope se **recorta
   la tirada ya hecha** (no se trunca el rango), empezando por las últimas
   entradas no líderes y nunca tocando al líder ni a los animales. Se rellena
   `size_uncapped`, `size_cap` y `capped = true`, y se avisa:
   `"max_squad_size: 12 -> 10"`. Si el recorte deja el tamaño por debajo del
   `size.min` declarado (p. ej. `general_epson_army` 21..101), se añade
   `"tope_global_bajo_min_declarado: 10 < 21"`: el dato declarado y el tope
   global se contradicen y queda escrito, no silenciado. El tope de facción solo
   ataría si bajara de 10; hoy no lo hace.
9. **Líder**: el primer `leader` con cantidad > 0. Doce plantillas declaran
   líder con 0: ahí `leader = ""` y `leaders = []`. Los nombres de rango
   (`ranks`) solo existen en 3 facciones y no se aplican.
10. **Determinismo**: `RandomNumberGenerator` con `rng.seed = seed`. Misma
    semilla y mismos datos → misma escuadra exacta (el test compara el JSON
    completo); 50 semillas dan 18 tamaños distintos en `cannibal_raid_1`.

### 3.1 Dos escuadras de ejemplo

`AIDirector.squad_for("cannibals", "bar", 7)`:

| | |
|---|---|
| plantilla | `cannibal_raid_1` (Cannibal raid 1), la única de `bar` |
| miembros | 6 × `cannibal` (`squad`) + 1 × `cannibal` (`leader`) |
| líder | `cannibal` |
| size | **7** (rango declarado 6..25; sin recorte, `capped = false`) |
| paquetes | `cannibal_raid_retreat`, `cannibals_at_home`, `cannibal_patrol_map_short_range` |
| condiciones | ninguna |

`AIDirector.squad_for("united_cities", "roaming", 3)`:

| | |
|---|---|
| plantilla | `empire_army` (Empire army) |
| tirada | 12: 1 `samurai_scout`, 8 `samurai_2`, 2 `samurai_conscript`, 1 `samurai_sergeant` |
| tope | `max_squad_size = 10` → **recortada a 10**: 1 scout + 8 `samurai_2` + 1 sargento; los 2 conscript salen |
| líder | `samurai_sergeant` |
| size | **10** (`size_uncapped = 12`, `capped = true`, aviso `max_squad_size: 12 -> 10`) |
| rango declarado | 8..16 (no se toca: sigue siendo el dato del FCS) |
| paquetes | `patrol_map_short_range` |
| condiciones | `59583-Dialogue.mod = 1` |

`AIDirector.squad_for("united_cities", "special", 5)`:

| | |
|---|---|
| plantilla | `general_epson_army` (General Epson Army, 20..100 + líder) |
| tope | 10 < 21 mínimo declarado → recorte con doble aviso (`max_squad_size: 94 -> 10` y `tope_global_bajo_min_declarado: 10 < 21`) |
| líder | `lord_commander_epson` (el recorte nunca lo toca) |

`mongrel`/`residents` con semilla 12 elige `shop_travel_boots` (2..3), no
`generators`: la plantilla vacía nunca sale.

## 4. Slots de ataque: qué hay medido

`race_stats.json` (54 razas) reparte `extra_attack_slots` así:

| extra | razas | ejemplos |
|---|---|---|
| 0 | 39 | `human`, `shek`, `skeleton`, `hive` |
| 1 | 8 | `bull`, `garru`, `skimmer`, `spider`, `river_raptor`, `swamp_raptor`, `swamp_turtle`, `bull_domesticated` |
| 2 | 6 | `beak_thing`, `black_gorillo`, `gorillo`, `cage_beast`, `robot_guard_spider`, `robot_spider_worker` |
| 3 | 1 | `leviathan` |

Con la base **medida 1** (`combat.max_num_attack_slots`): humano **1**,
`beak_thing` **3** (1+2), `leviathan` **4** (1+3). El tope propio de 8 no
recorta ninguna raza (1 + 3 = 4), pero sí un `consts` absurdo
(`99 + 3 → 8`). Un export viejo sin `combat.max_num_attack_slots` cae a
`DEFAULT_MAX_ATTACK_SLOTS = 1` y lo marca `source = "provisional"`; hoy
`source = "measured"`.

Kenshi expone los slots en opciones: la arena puede inyectar el valor del
jugador por `consts` (`{"max_num_attack_slots": N}`) sin tocar el JSON; el
desglose dirá `source = "consts:max_num_attack_slots"`.

### 4.1 Constantes medidas (`type_27` → `constants.json`)

`scripts/export_constants_json.py` exporta desde `GLOBAL CONSTANTS` (mismas
claves en `source_fields`, `meta.version = 4`; el script es idempotente):

| JSON | campo del FCS | valor | uso |
|---|---|---|---|
| `combat.max_num_attack_slots` | `long.max num attack slots` | **1** | base de `attack_slots` |
| `combat.attack_chance_factor` | `float.attack chance factor` | **0.05** | probabilidad de ataque (catálogo; aún no consumida por el juego) |
| `faction.max_squads` | `long.max squads` | **10** | escuadras simultáneas por facción (exportado; el árbitro no lo aplica todavía) |
| `faction.max_squad_size` | `long.max squad size` | **10** | tope de PNJ por escuadra (`squad_for`) |
| `faction.max_faction_size` | `long.max faction size` | **30** | tope de PNJ por facción (`squad_for`, solo si baja de 10) |

Son valores del registro, no del binario: «medido» aquí significa «leído del
FCS». **Cómo** los usa el motor no está confirmado en Ghidra: aplicar el tope
recortando la tirada es decisión nuestra (§5).

## 5. Medido, derivado y supuesto

| categoría | qué | fiabilidad |
|---|---|---|
| **medido** | roles de escuadra y cantidades (`min/max`, `num random chars`), `priority` de cada `ref.squads`, 1.369 goals con tarea resuelta, 119 aristas de herencia, 179 condiciones crudas, `extra_attack_slots` de las 54 razas, y las 5 constantes de `type_27` de §4.1 | alta: campos del FCS |
| **derivado** | `size` recalculado, reparto por `priority`, cadena de reserva de rol, filtrado de plantillas vacías, `leader` = primer líder con cantidad > 0, `slots = base + extra`, `squad_size_cap = min(max squad, max faction)` | depende de una regla escrita aquí |
| **supuesto** | tope propio de 8 slots, **aplicar** `max squad size` recortando la tirada (y por debajo del mínimo declarado), herencia de goals *aditiva* (hijo primero), condición = igualdad con el entero del estado, `chance` de `choosefrom` ignorado, `attack_chance_factor` sin efecto en el juego | media/baja: el valor es dato, el uso no está confirmado |

Detalles que siguen crudos a propósito:

* **Enum `AI_TASK`**: `tasks[].task` es un entero 14..288 sin tabla de nombres
  (109 valores distintos). `goals()` lo devuelve tal cual junto a `name`,
  `classification` (1..3), `targeting` y `ending`. Sin la tabla no hay
  comportamiento, solo claves.
* **Horas de un goal**: `start_hour`/`end_hour` se conservan crudos. `end_hour`
  vale 0, 24, 100 y 280: 100 y 280 no caben en 0..23, así que el orden
  `val0/val1 = horas, val2 = peso` es hipótesis de `docs/m2-facciones.md`.
* **`WORLD_EVENT_STATE`**: 0 registros en el volcado, 179 referencias. Por eso
  `can_spawn` no puede evaluar nada real todavía.

## 6. Cómo lo usará la arena / M2

El orden previsto (implementado salvo lo marcado; la arena ya monta la escuadra
y, desde el carril AV, la mueve y la hace pelear: ver §9):

```gdscript
# 1. al cargar un pueblo o un encuentro
var squad := AIDirector.squad_for(faction_id, "roaming", world_seed)
if not squad.ok:
    return                      # faccion sin plantillas: no hay patrulla

# 2. condiciones de mundo (cuando exista el estado)
if not AIDirector.can_spawn(squad, world_state).ok:
    return

# 3. instanciar un Fighter por miembro
for member in squad.members:
    if member.animal:
        continue                # los animales no son Fighter (otro carril)
    for i in member.count:
        spawn_fighter(member.id, member.role, member.id == squad.leader)

# 4. cuántos pueden pegarle al jugador a la vez
var slots := AIDirector.attack_slots(faction_id, squad.leader_race, options)

# 5. qué quiere hacer la escuadra mientras no hay pelea
var plan := AIDirector.goals(squad.ai_packages[0])
```

Puntos de integración que necesitan al otro carril:

* **stats por PNJ**: `member.id` es un `character_id` de `race_stats.json`
  (`characters[]`), que ya trae `combat_stats`, `race_ids` y `stats_preset`.
  `fighter.gd` aún no los consume (carril de skills).
* **slots en el targeting**: los slots ya limitan cuántos `Fighter` enemigos
  atacan a la vez y se liberan al caer KO (`arena_model._attacker_indices`,
  §9); falta que el motor elija objetivo entre varios, no solo el que recibe.
* **estado de mundo**: sin `WORLD_EVENT_STATE` exportado, `can_spawn` deja
  pasar todo con aviso. No es un fallo del árbitro, es un dato que falta.

## 7. Verificación

```bat
:: constantes (idempotente: dos pasadas dan el mismo hash)
python scripts\export_constants_json.py

:: 133 checks del arbitro (standalone: NO esta en game.ps1 por encargo)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_ai_director.gd

:: las suites del carril siguen verdes
re.cmd game -Test
```

Qué cubre la suite: las 5 constantes medidas y `squad_size_cap()`; composición
dentro de min/max (por entrada y en total), `size` recalculado, tope global
(tirada recortada, líder intacto, aviso de recorte y de recorte bajo el mínimo
declarado), un solo líder, determinismo por semilla y variedad entre 50
semillas, reserva de rol, plantillas vacías descartadas, los cuatro errores de
id, barrido de las 103 facciones × 5 roles (150 combinaciones con escuadra),
slots 1/3/4 (humano/beak/leviathan) y 1..8 en las 54 razas, tope y suelo de
`consts`, goals con nombre y enum crudo, herencia a 2 niveles, paquete vacío y
las cuatro respuestas de `can_spawn`.

Un worktree recién clonado necesita la caché de Godot antes de que las suites
con `class_name` y el `.glb` funcionen:

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --editor --path game --quit
```

## 8. Límites conocidos

* **73 de 103 facciones no declaran `ref.squads`**: sus escuadras las pone el
  pueblo (`TOWN`) o un mod. `squad_for` devuelve `rol_sin_plantillas`; falta el
  cruce pueblo → escuadras residentes (`docs/m2-facciones.md` §8.6).
* **6 referencias a plantillas vacías** (generadores, estación de batería): se
  filtran, pero indican que la lista de la facción no basta para saber qué se
  puede engendrar.
* **Ninguna plantilla con tropa humana garantiza size > 0**: 119 plantillas son
  solo animales o tienen tropa `0..n`; `size = 0` es un resultado válido.
* **Sin tabla de enums de `AI_TASK`** no se puede pasar de "lista de tareas" a
  "comportamiento"; es trabajo de Ghidra.
* **Sin `WORLD_EVENT_STATE`, campañas ni diplomacia**, `can_spawn` es una
  puerta abierta y las relaciones solo sirven para `is_hostile`/`is_allied`
  (`faction.gd`).
* **`faction.max_squads` (10) se exporta pero no se aplica**: cuántas escuadras
  puede tener vivas una facción exige estado de mundo (población, campañas), y
  `squad_for` construye una sola.
* **El tope de escuadra contradice al dato en 8 plantillas** con `size.min > 10`
  (`general_epson_army`, `shinobi_guards`, `holy_lord_phoenix`…): el árbitro
  recorta y lo avisa. Si Ghidra confirma que `max squad size` no es un tope de
  engendrado, hay que quitar el recorte, no el aviso.
* **Sin población de pueblo** no hay tope al `max = 100` de los asaltos más allá
  del global de 10.

## 9. IA de comportamiento mínima (carril AV)

La escuadra P2 ya **no es decorativa**: cada miembro decide cada frame con
`game/scripts/enemy_ai.gd` y la arena aplica la decisión
(`arena_model._process_enemy_ai`). Es lo mínimo para que el 1 vs N tenga
pelea; no es la IA de Kenshi.

### 9.1 API

```gdscript
const EnemyAI := preload("res://scripts/enemy_ai.gd")

var ai := EnemyAI.new(semilla, CombatData.load_all())
var d  := ai.decide(unit, target, distancia_m, consts, contexto)
# {action, tech, reason, distance, reach_m, cooldown_s, block_chance}
ai.attack_started(unit, d.tech)   # abre cooldown (playback_s + margen)
ai.tick(delta)                    # avanza cooldown / intención de bloqueo
ai.cooldown(unit)                 # segundos que le quedan
ai.reset()                        # nueva ronda (no re-siembra el RNG)
```

`contexto` es opcional y hoy solo trae `target_attacking` (el rival está en
windup/swing), que es lo que habilita la tirada de bloqueo. `unit` y `target`
son `Fighter` y **solo se leen**: la tirada de bloqueo usa el RNG propio
(`Fighter.block_roll` escribiría `last_block_chance` y el rng del luchador) y
el cooldown/la retirada viven en la instancia de `EnemyAI`.

### 9.2 Estados y umbrales

| `action` | Cuándo | Dato / decisión |
|---|---|---|
| `approach` | fuera de `Damage.reach_m(arma) + 0.35 m` | alcance **medido** (`0.05 × reach`, katana 21 → 1.05 m); margen **provisional** |
| `attack` | en alcance, cooldown listo, sin aturdimiento, brazo usable y de pie | técnica por `TechniqueSelector` (pesos `chance` medidos), misma tabla que P1 |
| `block` | el rival ataca, en alcance y la tirada de `Damage.block_chance` sale | probabilidad **medida**; `BLOCK_HOLD_S = 0.6 s` provisional |
| `retreat` | vida ≤ 30 % **o** sangre ≤ 35 %; vuelve a 45 % / 50 % | **provisional** (no hay moral en el FCS) |
| `idle` | aturdido, derribado, brazo inutilizado, KO/muerto, en cooldown o sin técnica | — |

Umbrales en `enemy_ai.gd` (todos marcados PROVISIONAL salvo el alcance y la
probabilidad de bloqueo, que salen de `damage.gd`):

| Constante | Valor | Por qué |
|---|---|---|
| `REACH_MARGIN_M` | 0.35 m | evita oscilar en el borde del alcance |
| `RETREAT_HP_FRACTION` / `RETREAT_BLOOD_FRACTION` | 0.30 / 0.35 | deja pelear a la escuadra casi entera |
| `RETREAT_RESUME_*` | 0.45 / 0.50 | histeresis: la sangre se recupera a 0.3/s y sin ella temblaría |
| `COOLDOWN_MARGIN_S` | 0.20 s | el `playback_s` de la técnica es medido; el margen no |
| `BLOCK_HOLD_S` | 0.60 s | una tirada por ventana de ataque, no 60 por segundo |
| `APPROACH_SPEED_MPS` / `RETREAT_SPEED_MPS` | 1.6 / 1.4 m/s | sin dato de locomoción; se escala por `move_speed_factor()` |

### 9.3 Cómo lo aplica la arena

```
cada frame (delta > 0, sin hit-stop, ronda viva):
  para cada miembro vivo:
    ai.tick(delta); decidir con EnemyAI
    si es el objetivo/hueco de slot:
      approach -> avanza en línea recta hasta 0.8 × alcance (mín. 0.60 m)
      attack   -> construye el clip de SU técnica, lo mete en SU AnimationPlayer
                  y lanza SU AttackTimeline (blocked = tirada de P1)
      block    -> marca la intención; el próximo ESP de P1 la consume y el golpe
                  entra bloqueado (clash al 25 %, factor provisional de fighter)
      retreat  -> se aleja hasta alcance + 1.2 m
    si no tiene hueco: se acerca al anillo de espera (2.2 m delante de P1)
  impacto/clash de la escuadra -> Damage.hit() + Fighter.take_hit() sobre P1
                                  (parte por limb o PART_CYCLE), hit-stop y KO
```

Reglas que se respetan tal cual:

- **`attack_slots`**: solo atacan `max_attackers` unidades (humano 1, `beak_thing`
  3, `leviathan` 4); el resto se coloca y espera. Al caer el objetivo, el
  siguiente hereda el hueco y su IA arranca limpia (sin cooldown heredado).
- **KO por sangre y por parte**: el daño va por la misma vía que el de P1, así
  que la sangre, el stun, las amputaciones y el KO de 75 s funcionan igual.
- **teclas**: `ESP` ataca, `C` amaga, `B` fuerza el bloqueo de P2, `H` trata,
  `G` recoge; ninguna cambia. La IA solo añade que P2 responda.
- **determinismo**: semilla fija por miembro (`P2_SEED * 31 + índice`), RNG y
  `TechniqueSelector` propios. Dos arenas con la misma semilla dan la misma vida
  de P1 y los mismos ataques (lo comprueba la suite).

Ejemplo medido en la suite (escuadra real `berserkers/default`, humana, 1 slot):

| t | Estado | Detalle |
|---|---|---|
| 0.0 s | `approach` | P2-1 a 1.80 m; alcance 1.05 m + 0.35 de margen |
| ~0.6 s | `attack` | a 0.84 m, `Cut left` (0.69 s); P1 bloquea el 70 % → clash |
| ~1.6 s | `idle` | «recuperando 0.89 s» = playback + margen |
| 4.0 s | — | 3 ataques, P1 150 → 143.2 de vida, 4 miembros en pie |

El daño por ataque es bajo porque los miembros usan `P2_PRESET` =
`retired_soldier` (katana 10) y P1 bloquea el 70 % con `ninja_40`; es el dato de
los presets de la demo, no un bug de la IA.

### 9.4 Verificación

```bat
re.cmd game -Test
:: == IA ENEMIGA OK == (suite 27, test_enemy_ai.gd)
```

Cubre: las cinco acciones por distancia, técnica válida para el arma, cooldown
por `playback_s`, bloqueo con la probabilidad medida (y 0 → nunca), retirada por
vida y por sangre con histeresis, determinismo por semilla, que la IA **no muta**
el `Fighter` (`serialize_combat`), ataque real a P1 en la arena, slots 1 vs 3,
consumo de la intención de bloqueo y humo de 240 frames con dos arenas
idénticas.

### 9.5 Qué falta (de la IA, no del árbitro)

* **pathfinding / navmesh**: se mueve en línea recta; sin obstáculos, sin
  esquinas, sin formación real.
* **IK y paso animado**: el clip mueve torso/brazo; las piernas no acompañan el
  desplazamiento (no hay clip de caminar).
* **IA táctica**: no elige objetivo entre varios, no flanquea, no pide refuerzos,
  no huye en grupo; el objetivo es el que rota al caer.
* **órdenes de escuadra**: `goals()`/`AI_TASK` siguen sin tabla de enums, así que
  no hay patrullas, guardias ni trabajos que ejecutar.
* **reacción al amago**: bloquea ataques, no amagos (ver `docs/m2-combate.md` §5).
* **stats por personaje**: todos los miembros comparten `P2_PRESET`; sin el mapa
  rol → `CHARACTER` no hay berserker distinto de berserker.
* **animales**: no son `Fighter`; una escuadra de `beak_thing` en la arena usa
  humanoides con más slots, no la bestia.
* **dificultad**: sin valores medidos de agresividad/moral, los umbrales de esta
  sección son los primeros que hay que tocar con el test A/B de la escuadra.

## 10. Facciones > razas: la doctrina en el motor (carril BA)

> `game/scripts/faction_profile.gd` (nuevo), `fighter.gd`, `enemy_ai.gd` y
> `ai_director.gd`; suite 31 `game/scripts/test_faction_profile.gd` (186 checks).
> Datos de SOLO LECTURA: `world_theme.json`, `race_stats.json`,
> `stat_presets.json`, `factions.json`, `squads.json`. No se toca
> `damage.gd`, `equipment.gd` ni `game/data/`.

### 10.1 La regla

Una sola especie humana. Un humano con `faction_id` saca de su **perfil**
(`world_theme.json`) la doctrina, el `skill_preset`, los slots de ataque y la
sangre de la especie; la **raza** (`race_stats.json`) queda para animales y
máquinas. Sin `faction_id` todo se comporta igual que en §1–§9: ese es el
contrato de compatibilidad y lo comprueba la suite 31.

```gdscript
const FP := preload("res://scripts/faction_profile.gd")
const AIDirector := preload("res://scripts/ai_director.gd")
const EnemyAI := preload("res://scripts/enemy_ai.gd")

FP.profile("procesion_del_clavo")      # doctrina, gear, preset, multiplicadores
FP.doctrine("cortocircuito")           # {aggression, block, feint, morale, retreat, group}
FP.tactics("cortocircuito")            # {group, attack_slots, standoff, cooldown_mult...}
FP.multipliers("los_terrazos")         # {strength, endurance, speed} en 0.9..1.1
FP.attack_slots("guardia_del_llano")   # 2 (base 1 + carga)
FP.creature_race("beak_thing")         # fila de race_stats.json ({} para "human")

var f := Fighter.new("P2", "katana", "", {}, 150.0, 7, "procesion_del_clavo")
f.attack_slots()                       # 2
f.effective_skill("katana")            # base x 1.04 (nunca toca `skills`)
var ai := EnemyAI.new(1, CombatData.load_all())
ai.set_faction("procesion_del_clavo")   # opcional: si no, adopta el del Fighter

AIDirector.squad_for("procesion_del_clavo", "default", 2)  # -> the_holy_nation
AIDirector.attack_slots("cortocircuito", "human")          # 3, del perfil
```

`profile(...)["gear"]` trae las etiquetas del tema y, en `weapon_classes` /
`armor_slots`, su clase medida (`weapons.json.category`) y su slot real
(`armors.json.slot`): `machete_de_penitencia -> hackers`, `cadena_con_clavo ->
blunt`, `tunica_acolchada -> body`. El mapeo es por nombre y va marcado
`gear.provisional = true`; no es todavía un id de catálogo ni una instancia.

### 10.2 Qué mueve cada campo (fórmulas, todas PROVISIONAL salvo los slots base)

| campo del tema | consumidor | cómo entra |
|---|---|---|
| `aggression` | `EnemyAI.contact_distance` | margen de alcance × `(0.5 + agresión/100)`; también empuja el `standoff` del grupo `+0.001` por punto |
| `block` | `EnemyAI.block_bias` | tirada de `Fighter.block_chance` × `(0.6 + 0.8 × bloqueo/100)`, recortada a 0..100 |
| `feint` | `EnemyAI.feint_chance` | se **expone** en la decisión (0..100). La IA todavía no ejecuta amagos |
| `morale` + `retreat` | `EnemyAI.retreat_*_threshold` | umbrales × `(0.5 + retirada/100) × (1.5 − moral/100)`; con 50/50 vale 1.0, el de siempre |
| `group` | `Fighter.attack_slots`, `EnemyAI.contact_distance`, `EnemyAI.attack_started` | slots base 1 + extra de la táctica; `standoff` y multiplicador de cooldown por grupo |
| doctrina (3 ejes) | `Fighter.stat_multiplier` | fuerza = agresión, aguante = moral, velocidad = amago; `1 + (valor − 50) × 0.002`, recortado a **0.9..1.1** |

Los multiplicadores se aplican a la stat **efectiva** (`effective_skill`,
`attack_skill_effective`, `defence_skill_effective`, `toughness_effective`,
`move_speed_factor`, `strength_stat`); el diccionario `skills` conserva el dato
medido de la plantilla para guardado y comparación.

Tácticas de grupo (tabla `GROUP_TACTICS`, PROVISIONAL):

| grupo | slots extra | standoff | cooldown |
|---|---:|---:|---:|
| `solo` | 0 | 0.80 | ×1.00 |
| `pair` | 1 | 0.80 | ×1.00 |
| `squad` | 0 | 0.80 | ×1.00 |
| `line` | 1 | 0.78 | ×1.00 |
| `wall` | 1 | 0.72 | ×1.00 |
| `swarm` | 2 | 0.85 | ×0.85 |
| `charge` | 1 | 0.95 | ×0.90 |
| `siege` | 0 | 0.90 | ×1.05 |
| `ambush` | 0 | 0.60 | ×1.00 |

### 10.3 Las 12 facciones y su efecto mecánico

Alcance de plantada con katana (1.05 m) y umbral de retirada por vida; el de
sangre es el mismo factor sobre 0.35. `bias` = sesgo de bloqueo. `F/A/V` =
multiplicadores de fuerza/aguante/velocidad.

| facción | grupo | slots | retirada (vida) | bias bloq. | amago | plantada | F/A/V |
|---|---|---:|---:|---:|---:|---:|---|
| Los Velados | `line` | 2 | 10.8 % | 1.00 | 25 | 1.26 m | 1.04/1.08/0.95 |
| Los Tóxicos | `swarm` | 3 | 31.5 % | 0.84 | 60 | 1.29 m | 1.02/1.00/1.02 |
| La Banda del Sur | `wall` | 2 | 14.6 % | 0.96 | 35 | 1.24 m | 1.06/1.05/0.97 |
| Los Faros | `squad` | 1 | 21.7 % | 1.12 | 30 | 1.14 m | 0.98/1.03/0.96 |
| Los Salineros | `squad` | 1 | 24.3 % | 1.04 | 40 | 1.10 m | 0.96/1.02/0.98 |
| El Consejo de Aguas | `line` | 2 | 19.2 % | 1.12 | 25 | 1.10 m | 0.97/1.04/0.95 |
| Los Terrazos | `wall` | 2 | 16.9 % | 1.16 | 20 | 1.02 m | 0.96/1.05/0.94 |
| La Contaduría | `siege` | 1 | 21.6 % | 1.12 | 40 | 1.32 m | 1.01/1.02/0.98 |
| Los Fundidores | `squad` | 1 | 21.4 % | 1.08 | 25 | 1.24 m | 1.02/1.01/0.95 |
| Los Consejos de Marea | `ambush` | 1 | 22.8 % | 1.00 | 55 | 0.87 m | 0.95/1.04/1.01 |
| La Casa de la Niebla | `ambush` | 1 | 26.8 % | 0.92 | 60 | 0.84 m | 0.94/1.03/1.02 |
| La Guardia del Llano | `charge` | 2 | 15.8 % | 0.96 | 35 | 1.42 m | 1.03/1.05/0.97 |

Lectura: Los Velados pelean hasta el final y golpean más fuerte; Los Tóxicos
traen un atacante más, amagan y se retiran antes; La Casa de la Niebla espera
muy cerca (emboscada) pero huye pronto; La Guardia del Llano se planta lejos y
carga; la Contaduría asedia (espera más entre golpes, bloquea más).

### 10.4 Escuadras: del tema a los datos medidos

`AIDirector.resolve_faction()` acepta un id del tema y devuelve su homónima
medida (`factions.json`); `squad_for()` la usa y rellena `faction_theme`,
`faction_requested` y `faction_source`. `attack_slots()` con un id del tema sale
del perfil (`slots_source = "faction_profile"`): la raza se ignora a propósito.

| facción propia | medida | ¿exacta? |
|---|---|---|
| Los Velados | `the_holy_nation` | sí |
| Los Tóxicos | `flotsam_ninjas` | sí |
| La Banda del Sur | `dead_cat` | sí |
| Los Faros | `patriotic_militia` | **no** (gremio armado, no mantenedores) |
| Los Salineros | `traders_guild` | sí |
| El Consejo de Aguas | `fisher` | **no** (pescadores de ribera) |
| Los Terrazos | `empire_peasants` | sí |
| La Contaduría | `united_cities` | sí |
| Los Fundidores | `free_traders` | **no** (gremio de comercio) |
| Los Consejos de Marea | `swampers` | sí |
| La Casa de la Niebla | `western_hive` | sí |
| La Guardia del Llano | `shek_kingdom` | sí |

Las doce encuentran escuadra con el rol `default` (cadena de reserva incluida);
las tres aproximadas se marcan con `exact = false` y su `note`.

### 10.5 Verificación

```bat
re.cmd game -Test
:: == FACCIONES OK == (suite 31, test_faction_profile.gd, 186 checks)
```

Cubre el catálogo (12 facciones, regiones, paletas), la doctrina y sus rangos,
los multiplicadores (dentro de 0.9..1.1 y derivados), gear (etiquetas, clases y
slots) y presets, humano por facción vs animal por raza, el comportamiento
intacto sin facción, las stats efectivas, Velados vs Tóxicos (retirada, bloqueo,
amago, plantada, cooldown), los slots por táctica, el arbitro con ids del tema y
un humo de duelo con daño real por `Damage.hit` + `Fighter.take_hit`.

### 10.6 Qué falta (carril BA)

1. **Cablear la arena**: `arena_model.gd` sigue con `P2_FACTION = "berserkers"`
   y `P2_PRESET`; un `p2_faction_theme` opcional aplicaría el perfil a la
   escuadra sin tocar el resto de la demo.
2. **Amago ejecutado**: `feint_chance` se calcula y se publica, pero P2 no
   abre la ventana `AttackTimeline.FEINT/CANCELLED`; falta decidir cuándo.
3. **Moral real**: los umbrales son de doctrina; no leen bajas de la escuadra,
   líder caído, stun acumulado ni estado de mundo. La moral "de grupo" necesita
   el estado de mundo de `docs/m3-colombia.md` §9.3.
4. **Gear a instancias**: el mapeo etiqueta -> clase/slot ya existe
   (`gear.weapon_classes` / `gear.armor_slots`, PROVISIONAL por nombre), pero
   falta elegir el id REAL de `weapons.json`/`armors.json` y su grada/calidad.
   Hoy todos usan el equipo de la demo.
5. **Fuerza en el daño**: `Fighter.strength_stat()` existe, pero la arena sigue
   llamando `Damage.hit(..., skill)` sin el 6.º argumento (fuerza 50); el
   multiplicador de fuerza muerde por la skill de arma, no por la fuerza real.
6. **Persistencia**: `serialize_combat()` no guarda `faction_id` (el esquema
   estricto de `game_state.gd` no lo admite sin subir la versión). Al cargar una
   partida hay que volver a llamar `Fighter.set_faction()`.
7. **Aprobación humana**: nombres, símbolos y números de doctrina son propuesta
   de diseño; se ajustan con el A/B de escuadra.
