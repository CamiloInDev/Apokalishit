# M3 — diálogo: grafo, condiciones y elección

> Carril **AI** (2026-11-29). Fuente: copia local del volcado en
> `re/kenshi/dumps/` (fuera de git; se regenera con `docs/kenshi-datos.md`).
>
> **Cero texto de Kenshi.** El repo es público: de cada línea solo viajan
> `pages` (cuántas cajas de texto), `chars` (longitud) y un hash corto. Ni una
> frase, ni los `name` de los registros (que en `DIALOGUE` son frases).
>
> Con este documento se regenera `dialogue.json` y queda claro **qué está
> medido, qué es derivado y qué no existe** en el volcado.

## 1. Comandos

```bat
:: regenerar el JSON desde el volcado (base + mods, fusión campo a campo)
python scripts\export_dialogue.py

:: validar forma, ids, refs internas/externas, grafo, counts y 12 negativos
python scripts\validate_dialogue.py

:: invariantes de la API en Godot (headless; suite propia, NO va en game.ps1)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_dialogue.gd

:: saludo de PNJ + tecla T de la arena (headless; suite 28, SI va en game.ps1)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_npc_talk.gd

:: efectos de dialogo aplicados (headless; suite 29, SI va en game.ps1)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_dialogue_effects.gd
```

Salida esperada:

| comando | resultado |
|---|---|
| exportador | `dialogos 1904`, `lineas 22828`, `acciones 21179`, `paquetes 293`, `word_swaps 292`, `world_states 152`; grafo `23431 enlaces, 20940 alcanzables, 67 ciclos` |
| validador | `== DIALOGO OK == (12 negativos, 0 errores)`, exit 0 |
| test Godot | `216 checks`, `== DIALOGO OK ==`, exit 0 |
| test del saludo | `149 checks`, `== SALUDO OK ==`, exit 0 |
| test de efectos | `131 checks`, `== EFECTOS OK ==`, exit 0 |

Salidas: `game/data/dialogue.json` (6,2 MB, compacto) y
`game/scripts/dialogue.gd`.

## 2. Qué hay realmente en el volcado

**Corrección al encargo**: el volcado **no trae typecodes 32..36**. La familia de
diálogo es esta (verificada por la firma de campos, no por el nombre del
fichero):

| Fichero | tc | Tipo FCS | Filas (base + mods) | Tras fusion | Se usa para |
|---|---|---|---|---|---|
| `type_18.csv` | **18** | `DIALOGUE` | 351 + 288 + 1 + 1.563 = **2.203** | **1.904** | conversación: condiciones y líneas de entrada |
| `type_19.csv` | **19** | `DIALOGUE_LINE` | 3.080 + 2.128 + 4 + 18.677 = **23.889** | **22.828** | línea: hablante, texto, condiciones, efectos, siguiente |
| `type_31.csv` | **31** | `DIALOG_ACTION` | 2.609 + 1.160 + 1 + 17.455 = **21.225** | **21.179** | primitiva de condición/efecto |
| `type_73.csv` | **73** | `DIALOGUE_PACKAGE` | 37 + 123 + 225 = **385** | **293** | paquete de conversaciones por arquetipo |
| `type_84.csv` | **84** | `WORD_SWAPS` | 192 + 33 + 92 = **317** | **292** | variante de diálogo (sustitución de palabras) |
| `type_110.csv` | **110** | `WORLD_EVENT_STATE` | 0 + 58 + 97 = **155** | **152** | estado de mundo (**0 en base**) |

Los `.mod` guardan **solo los campos cambiados**. La fusión es por `strid` y
**campo a campo**, en el orden `gamedata.base → rebirth.mod → Newwworld.mod →
Dialogue.mod`; una celda vacía significa «sin cambio» y gana el último que define
el campo. Un `strid` repetido en varios ficheros es el **mismo** registro (mod
que lo copia o lo retoca): por eso los conteos bajan tras la fusión (1.046 de las
22.828 líneas vienen de más de un fichero).

Trampas confirmadas:

1. **`DIALOGUE_LINE` y `DIALOG_ACTION` son el 75 % del volcado** y no traen
   esquema propio: los nombres de campo son la única documentación.
2. **`WORLD_EVENT_STATE` sí existe… pero solo en mods.** Los 152 registros vienen
   de `rebirth` (58) y del taller (97). En `gamedata.base`: **0**. Por eso las
   condiciones de mundo se evalúan solo si el llamador pasa el estado.
3. **`DIALOGUE` no declara facción casi nunca.** Solo **6** de los 1.904
   diálogos traen `ref.my faction` o `ref.target faction`; el vínculo real vive
   en las líneas (360 con facción) y en las condiciones. `pick` solo puede
   filtrar por lo declarado.
4. **Hay ciclos de verdad**: 67 componentes (598 líneas, el mayor de 54) y 2
   bucles de un nodo. No son un error: son bucles de conversación. Todo recorrido
   va con visitados.
5. **`ref.lines` lleva una probabilidad cruda** (0/50/66/100). El 0 se lee como
   «sin valor» (la chance real la manda `DIALOGUE_LINE.chances`); es una
   convención derivada, está marcada en `meta.derived_fields`.

### Qué NO está (y por eso no se inventa)

- **El texto.** No se copia: solo `pages`, `chars` y `hash` (12 hex). Total
  medido: 1.770.285 caracteres en 45.150 cajas, **no exportados**.
- **El enum.** *Ya no falta:* el volcado trae el entero, no la tabla, y la tabla
  está medida (carril AX): `condition name` (81), `action name` (60),
  `speaker`/`who` (8), `target is type` (11) y `compare by` (3) viven en
  `game/data/dialogue_enums.json` y en
  [`m3-dialogo-ghidra.md`](m3-dialogo-ghidra.md). Los enteros siguen viajando
  crudos; el nombre se pide con `Dialogue.*_name()`.
- **`CAMPAIGN` (tc 93).** `trigger campaign` y `lock campaign` apuntan a un tipo
  que no se exporta aquí; quedan con `id: null` y `strid` crudo (87 refs).
- **Posición/escena.** El diálogo no trae dónde ocurre; eso es del mundo.
- **Vínculo por personaje.** `ref.is character` existe en las líneas, no en
  `DIALOGUE`: `pick(npc, …)` no puede filtrar por PNJ y lo dice.

## 3. Esquema de `dialogue.json`

```text
meta            version, generated_by, source, legal, typecodes, defaults,
                counts, merge, unresolved, unresolved_examples,
                derived_fields, missing_fields, notes, warnings
dialogues[]     id, removed, speaker, target_is_type, chances, repetition_limit,
                score_bonus, for_enemies, monologue, locked, one_at_a_time,
                once_only, conditions[], lines[], world_state[], refs{}
lines[]         id, removed, speaker, target_is_type, chances, repetition_limit,
                score_bonus, flags{owner,interjection}, conditions[],
                effects[], next[], world_state[], refs{}, text{pages,chars,hash}
actions[]       id, removed, kind, tag, condition{name,compare_by,who,var},
                action{name,value,compare}
packages[]      id, removed, dialogs[{id,param}], inherits_from[{id,param}]
word_swaps[]    id, removed, speaker, target_is_type, chances, repetition_limit,
                score_bonus, persistent_use, lines[], world_state[], refs{}
world_states[]  id, removed, player_involvement, has_notes,
                npc_is[], npc_is_not[], player_ally[], player_enemy[]
```

`id` = `strid` del registro (estable y único; los nombres humanos se descartan).
El JSON va **compacto y sin defaults**: si `speaker` no está, el registro no
declara hablante (≠ 0); si `chances` no está, es 100/100; `target_is_type`,
`repetition_limit` y `score_bonus` valen 0; `next[].chance` vale 100;
`world_state[].value` vale 0. Todo eso está en `meta.defaults`.

Referencias (`meta.typecodes`):

| campo | apunta a | refs |
|---|---|---|
| `conditions[]` | `DIALOGUE_ACTION` (kind `condition`/`both`) | 10.604 |
| `effects[]` | `DIALOGUE_ACTION` (kind `action`/`both`) | 4.959 |
| `next[]` / `lines[]` | `DIALOGUE_LINE` | 23.431 |
| `world_state[]` | `WORLD_EVENT_STATE` | 895 |
| `refs.*` | facción, raza, personaje, item, paquete, IA, campaña | — |

`refs` es un diccionario de claves fijas (`my_faction`, `target_faction`,
`in_town_of`, `my_race`, `my_subrace`, `target_race`, `is_character`,
`target_carrying_character`, `give_item`, `target_has_item`,
`target_has_item_type`, `change_relations`, `has_package`, `change_ai`,
`ai_contract`, `delivery_ai_package`, `set_ai_package`, `interrupt`, `locks`,
`unlocks`, `unlock_but_keep_me`, `crowd_trigger`, `trigger_campaign`,
`lock_campaign`). Cada valor es `{id, params}` (o lista). Los ids se resuelven
contra `factions.json`, `race_stats.json`, `economy.json` y `ai_packages.json`;
lo que no resuelve queda `id: null` + `strid` y se cuenta en
`meta.unresolved` (`target_race` 2, `ai_contract` 1, campañas 87).

## 4. `DIALOG_ACTION`: la primitiva

21.179 registros, de los que **12.651 son condición**, **6.259 efecto** y
**2.269 llevan ambos campos** (0 vacíos). Un registro es:

```text
condition: {name 0..79, compare_by 0..2, who 0..5, var}
action:    {name 0..53, value, compare}
tag:       -1..14 (compartido; -1 = sin tag; es el INDICE de un bit)
```

El **valor** a comparar no está en la acción: lo pone la referencia
(`ref.conditions … |valor|0|0`). Los efectos llevan hasta 3 parámetros
(`ref.effects … |v0|v1|v2|`). El entero viaja crudo; su **nombre** sale del enum
medido (`Dialogue.condition_name(0..80)`, `action_name(0..59)`) y `dialogue.gd`
expone además `evaluate(cond, world_state)` / `evaluate_node(id, world_state)`
con la semántica del binario (§11).

## 5. Medido vs derivado

**Medido** (viaja del FCS sin interpretación): ids, hablante, banderas,
probabilidades, límite de repetición, `score bonus`, condiciones, efectos,
enlaces y sus parámetros, referencias resueltas, estado de mundo y todos los
conteos de registros.

**Derivado** (marcado en `meta.derived_fields`):

1. **`text`**: `pages`, `chars` y `hash` se calculan del texto; el texto no sale.
2. **Grafo**: `graph_*` y `cycle_*` (Tarjan iterativo sobre 22.828 nodos y
   23.431 enlaces). `graph_reachable_lines` = líneas alcanzables desde algún
   `DIALOGUE`/`WORD_SWAPS`; `orphan` = el resto (1.888).
3. **`next[].chance` 0 → 100**: convención de «sin valor» (ver §2.5).
4. **`pick`**: peso = `max(1, 1 + score_bonus) × chance_permanent/100`; los
   candidatos se ordenan por id y el sorteo usa `hash(npc|faccion|relacion|seed)`
   (determinista, reproducible).
5. **`available`**: si el llamador pasa un número, el comparador `compare_by`
   0/1/2 se lee como `==`, `<`, `>` y el resultado lo marca con
   `comparator_hypothesis: true`. **Ya no es hipótesis**: el repartidor del
   binario usa exactamente esos tres (`docs/m3-dialogo-ghidra.md` §3.1). Lo que
   sigue siendo contrato del llamador es el significado de `flags`: un **bool es
   un veredicto ya aplicado** y un **número es el estado** a comparar. La vía
   medida (valor 0 = «espero falso», tag como máscara, `who`) es
   `evaluate_node`.

## 6. `dialogue.gd`

```gdscript
Dialogue.line(id) / dialogue(id) / action(id) / package(id) / world_state(id)
Dialogue.node(id)            # línea, diálogo o word_swap; {} si no existe
Dialogue.choices(id)         # ids de salida en orden del FCS
Dialogue.next(id, choice)    # "" primera, índice o id; {end:true} al final
Dialogue.walk(id, choice, 20)# recorre con visitados (los ciclos no cuelgan)
Dialogue.available(id, world_state)
Dialogue.pick(npc, faction, relation, seed)
Dialogue.resolved_conditions(id)   # condición cruda + valor + nombre
Dialogue.condition_name(n) / action_name(n) / speaker_name(n)
Dialogue.target_type_name(n) / compare_name(n)   # "" si no existe
Dialogue.enums() / enum_table(kind) / enum_value(kind, nombre)
Dialogue.condition_kind(n)   # "bool" | "number" | "" (sin cuerpo leído)
Dialogue.evaluate(cond, world_state)       # una condición, semántica medida
Dialogue.evaluate_node(id, world_state)    # todas + gate `target is type`
Dialogue.target_type_check(declarado, real, slave_state)
```

`available(id, world_state)` acepta:

```gdscript
{
  "flags": { "<action id>": true, "c26": 3, 26: false },   # por id o por enum
  "world_states": { "59744-Dialogue.mod": true },
  "strict": false,       # true = una condición desconocida bloquea
}
```

Sin `flags` ni `world_states` devuelve `ok = true`, `world_state_present = false`
y un aviso `world_state_ausente` (el `WORLD_EVENT_STATE` del juego base no está
en el volcado). Con estado, evalúa lo que el llamador sepa y deja pasar lo demás,
salvo `strict`.

`pick` respeta `for_enemies` (relación < 0) y las 6 facciones declaradas; un
`npc` no filtra porque el vínculo por personaje está en las líneas, no en
`DIALOGUE` (lo informa en `note`).

Ejemplos reales del JSON (solo ids y números):

| nodo | qué trae |
|---|---|
| `6071-Dialogue.mod` (línea) | hablante 0; 3 condiciones (`8218` c26 valor 0, `12262` c26 valor 0, `16821` c53 who 1 valor 1); 1 salida → `13806-Escapes.mod`; texto 2 cajas / 44 chars |
| `15155-Dialogue.mod` (línea) | `my_faction: united_cities`; chance 10/10; repetición 4; 3 condiciones, 1 efecto, 2 salidas; estado de mundo `59744-Dialogue.mod` |
| `13613-Escapes.mod` (diálogo) | monólogo; 50 % permanente; repetición 4; 1 condición; entra por `13614-Escapes.mod` |

## 7. Límites legales

- **Cero texto de Kenshi** en el JSON, en este documento o en los tests. Los
  tests lo vigilan: ningún registro con `name` y ningún campo `string.*`.
- El `hash` es un resumen de 12 hex; no permite reconstruir la frase.
- Los ids (`strid`) y los enteros de enum son datos estructurales, no contenido.
- Nada de código del motor: el grafo se reimplementa en GDScript propio.

## 8. Qué falta

1. ~~**Tabla de enums** de `condition name`, `action name`, `speaker`, `who` y
   `target is type`.~~ **Cerrado** (carril AX): 81 + 60 + 8 + 8 + 11 + 3 valores
   en `game/data/dialogue_enums.json`, con evidencia en
   [`m3-dialogo-ghidra.md`](m3-dialogo-ghidra.md). Los 151 valores que usa el
   volcado resuelven; de las 81 condiciones, **47 tienen cuerpo leído** y se
   evalúan (`evaluate_node`); las 34 restantes quedan `sin_cuerpo` y listadas.
2. **Estado de mundo del juego base**: 0 registros. Los 152 de mods sirven para
   probar la evaluación, no para el mundo propio.
3. **Vínculo por personaje y por pueblo**: existen en las líneas
   (`is_character`, `in_town_of`), pero `DIALOGUE` no los declara; `pick` no
   puede hilar una conversación concreta por PNJ todavía.
4. **Campañas** (tc 93): `trigger campaign` queda como strid crudo.
5. **Texto propio**: cuando el juego tenga guion colombiano, irá en otro fichero
   (`Dialogue.text` no lo pone aquí a propósito).
6. **Integración**: `dialogue.gd` no toca la arena ni `ai_director.gd`. El
   **saludo** ya está conectado (`npc_talk.gd` + tecla `T`, §10), pero sin texto,
   sin estado de mundo y sin UI de opciones.

## 9. Regenerar y validar

```bat
python scripts\export_dialogue.py
python scripts\validate_dialogue.py
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path game -s scripts/test_dialogue.gd
```

`validate_dialogue.py` comprueba campos, tipos, ids únicos, rangos, refs internas
y externas, la coherencia `kind`↔campos, el grafo recalculado (enlaces,
alcanzables, ciclos, bucles), `meta.counts`, `meta.unresolved`, la ley (nada de
texto ni `name`) y ejecuta **12 casos negativos** (cada mutación tiene que
fallar). `test_dialogue.gd` hace **216 checks** y **no** está en
`scripts/game.ps1`: es la suite del carril AI. `test_npc_talk.gd` (suite 28, 149
checks) sí va en `re game -Test` desde el carril AW: cubre el saludo y la tecla
`T` de la arena.

Los enums se regeneran y validan aparte (carril AX):

```bat
python scripts\export_dialogue_enums.py          :: los dos headers -> dialogue_enums.json
python scripts\export_dialogue_enums.py --check  :: == ENUMS DIALOGO OK == (151 valores)
```

## 10. Saludo de PNJ: `npc_talk.gd` y la tecla `T` (carril AW)

`game/scripts/npc_talk.gd` es la capa que une un PNJ con el grafo medido. No
añade datos: elige, cuenta y presenta. **Cero texto de Kenshi**: devuelve ids,
recuentos y las condiciones crudas que ya viajan en `dialogue.json`.

```gdscript
NpcTalk.greeting(fighter, seed, opts)   # saludo completo (dict, con nombres)
NpcTalk.choices(line_id, world_state)   # salidas con ids/tipos/nombres
NpcTalk.available(line_id, world_state) # Dialogue.available + aviso explícito
NpcTalk.evaluate(line_id, world_state)  # Dialogue.evaluate_node (vía medida)
NpcTalk.summary(greeting)               # la línea del HUD
NpcTalk.short_id("6071-Dialogue.mod")   # -> "6071"
```

`greeting` acepta un `Fighter` (usa `label`) o un `Dictionary` con `label` y,
opcional, `faction`. `opts`:

| clave | efecto |
|---|---|
| `faction` | id de `factions.json` del PNJ (`""` = solo universales) |
| `player_faction` | facción del jugador: la relación sale de `Faction.relation` (medido) |
| `relation` | entero explícito; manda sobre `player_faction`. `< 0` = hostil (admite `for_enemies`) |
| `npc` | id para el hash (por defecto `label`) |
| `world_state` | el dict de `Dialogue.available` (`flags`, `world_states`, `strict`) |

Devuelve `{ok, npc, faction, relation, relation_source, seed, dialogue, line,
speaker, speaker_name, text{pages,chars,hash}, conditions, condition_names,
effects, effect_names, target_type, target_type_name, world_state_refs, choices,
available, candidates, weight, for_enemies, note}`. Un PNJ nulo, sin `label` o un
id desconocido dan `ok = false` con `note`; nunca revientan.

Ejemplo real (ids y números, sin texto):

```
greeting(P2-1, seed 7, {faction: berserkers, relation: -1})
  dialogue 95673-__Mourn.mod, line 95674-__Mourn.mod, speaker 0 (T_ME)
  text {pages: 1, chars: 20, hash: a286d62d4f92}, 0 condiciones, 1 salida
  -> summary: "P2-1 [berserkers]: linea 95674 (1 cajas, 0 condiciones) -> opciones: 95675"
```

Cuando la línea trae condiciones/efectos, el HUD añade sus nombres medidos
(hasta 3 y `+N`):

```
P2-1 [berserkers]: linea 65096 (3 cajas, 1 condiciones) -> opciones: 65100, 65101
  | cond: DC_HAS_TAG | accion: DA_FOLLOW_WHILE_TALKING
```

`choices` devuelve por salida `{id, kind, exists, chance, conditions,
condition_names, effects, effect_names, target_type, target_type_name,
speaker_name, pages, chars, world_state_refs, available_ok, warning}`. Los
recuentos siguen ahí; los nombres salen de `dialogue_enums.json` y el valor crudo
de cada condición de `Dialogue.resolved_conditions(id)`.

`available` sin `flags`/`world_states` devuelve `ok = true`,
`world_state_present = false`, `advised = true` y el aviso
`world_state_ausente` (el `WORLD_EVENT_STATE` del juego base sigue con 0
registros). Es la postura honesta: **no finge** que las condiciones se cumplen.

En la arena (`arena_model.gd`, tecla `T` = acción `talk_npc`, 84) el saludo del
objetivo se pinta en una línea extra del HUD y **no interrumpe nada**: no toca
`tl` ni su reloj, ni la vida, ni la IA, ni el botín, ni la línea de estado del
combate. La semilla es `TALK_SEED + índice del rival + ronda`, así que el mismo
rival de la misma ronda saluda igual; al caer el rival y en `reset` la línea se
borra. `talk_faction`, `talk_relation`, `talk_player_faction` y `talk_seed` son
variables de instancia (los tests las cambian sin tocar el combate). Detalle del
HUD: `docs/m2-combate.md` §1.11.

**Qué falta para un diálogo jugable** (nada de esto se simula):

1. **Texto propio**: guion colombiano en otro fichero; `NpcTalk` seguirá
   devolviendo metadatos y será esa capa la que ponga la frase.
2. **Estado de mundo**: sin `WORLD_EVENT_STATE` del juego base (0 registros), las
   condiciones solo se evalúan si el llamador trae `flags`; falta el estado real
   del mundo propio. La tabla de enums ya está (§11) y 49 de 81 condiciones se
   evalúan con la semántica del motor.
3. **UI de opciones**: elegir respuesta, avanzar con `Dialogue.next`/`walk`,
   aplicar `effects` y cerrar el hilo. `NpcTalk.apply_choice` ya avanza y aplica
   los efectos cableados (§12), pero la tecla `T` sigue **mostrando** el grafo:
   falta la tecla/UI que llame a `apply_choice` y pinte el resultado.
4. **Vínculo por personaje y pueblo**: `is_character`/`in_town_of` viven en las
   líneas, no en `DIALOGUE`; `pick` no puede atar una conversación a un PNJ
   concreto (lo dice en `note`).
5. **Relación jugador-facción**: no hay facción de P1 modelada; la demo usa
   `relation = -1` (hostil) y lo marca. Con `player_faction` la relación sí sale
   del dato medido.

## 11. Enums medidos y evaluación (carril AX)

`game/data/dialogue_enums.json` (`{kind: {valor: nombre}}`, solo nombres e ids)
con la evidencia en [`m3-dialogo-ghidra.md`](m3-dialogo-ghidra.md):

| kind | valores | rango | usa el volcado |
|---|---|---|---|
| `condition` | 81 | 0..80 (`DC_END`=80) | 0..79 (76 distintos) |
| `action` | 60 | 0..59 (`DA_END`=59) | 1..53 |
| `who` / `speaker` | 8 | 0..7 (`T_ME`..`T_TARGET_WITH_RACE`) | 0..5 / 0..7 |
| `target_is_type` | 11 | 0..10 (`OT_END`=10) | 1,2,4,6,7,8,9 |
| `compare_by` | 3 | 0..2 (`CE_EQUALS/LESS/MORE`) | 0..2 |

**Ningún nombre se inventa**: fuera de rango o nombre que no existe → `""`
(`Dialogue.enum_value` devuelve `-1`). Desconocido nunca es «lo que sea».

### 11.1 Qué se evalúa ya (semántica del binario)

`Dialogue.evaluate(cond, world_state)` evalúa **una** condición; `evaluate_node`
evalúa todas las de un nodo y añade el gate `target is type`. Reglas medidas
(`docs/m3-dialogo-ghidra.md` §3.1, §12):

- **Booleanas** (`condition_kind(id) == "bool"`): el motor calcula un bool y lo
  compara con **`value != 0`**. O sea, `value = 0` significa **«espero que sea
  falso»**; `compare by` no se usa. En `available` un bool de `flags` es un
  veredicto ya aplicado por el llamador, así que esa regla no entra ahí: por eso
  existe la vía medida.
- **Numéricas** (`"number"`): `compare by` 0 `==`, 1 `<`, 2 `>`.
- **`who`**: 0 (`T_ME`) evalúa con `flags`; cualquier otro valor evalúa con
  `target_flags` (si no viene, cae a `flags` y lo marca con `who_fallback`).
- **`tag`** (condiciones 23 y 26): el campo es el **índice del bit** de una
  máscara de 32; si el estado es un entero se prueba el bit, y si es bool se usa
  tal cual.
- **`target is type`**: 0 = cualquiera; 6 (`OT_SLAVE`) admite además los estados
  de esclavitud 1 y 2; el resto, igualdad.

Las **49 condiciones con cuerpo leído** son:
0, 1, 2, 3, 7, 8, 9, 10, 11, 12, 13, 14, 16, 18, 19, 20, 23, 24, 25, 26, 27,
28, 29, 31, 36, 40, 47, 48, 52, 53, 54, 55, 56, 57, 58, 59, 61, 62, 63, 64,
65, 66, 67, 70, 73, 74, 75, 76, 78 (12 numéricas: 1, 2, 3, 10, 12, 13, 18, 40,
47, 66, 73, 74). Cada resultado dice `condition_name`, `kind`, `needs` (qué dato
hay que pasar: `relation`, `player_money`, `town_level`, `tag_mask`…), `who`,
`compare_name`, `state`, `evaluated` y `reason`.

Ejemplo (línea 6071, la de los ejemplos de arriba):

```
evaluate_node("6071-Dialogue.mod", {flags: {8218: false, 12262: false, 16821: true}})
  ok = true, 3/3 evaluadas con cuerpo, failed = []
evaluate_node("6071-Dialogue.mod", {flags: {8218: true, ...}})
  ok = false, 1 falla: DC_PERSONALITY_TAG (su valor FCS es 0: espera falso)
```

### 11.2 Qué sigue en `probable`

- **31 condiciones sin cuerpo leído** (más `DC_END`) → `evaluate` devuelve
  `{evaluable: false, reason: "sin_cuerpo"}` y el nombre sí lo da. Son 4, 5, 6,
  15, 17, 21, 22, 30, 32, 33, 34, 35, 37, 38, 39, 41, 42, 43, 44, 45, 46, 49,
  50, 51, 60, 68, 69, 71, 72, 77, 79.
- **Nombres de los 32 bits de `tag`**: el mecanismo está, la lista no existe en
  el ejecutable (`m3-dialogo-ghidra.md` §9.2).
- **`available` mantiene su contrato viejo** (bool = veredicto del llamador,
  número = estado). No se cambia para no romper a quien ya lo usa; la vía medida
  es `evaluate_node`, y `available` ahora anota `condition_name`/`kind`/`bodies`
  por condición.
- Las **acciones** tienen nombre (60) y **se aplica un subconjunto** con
  `DialogueEffects` (§12); `_doActions` completo no se reimplementa: lo que el
  motor hace en sistemas que este juego no tiene se marca `sin_modelo` y no muta.

## 12. Efectos aplicados: `dialogue_effects.gd` (carril AY)

`game/scripts/dialogue_effects.gd` es la única capa que **muta** el estado a
partir del volcado. No añade semántica: aplica lo que el campo y el enum dicen, y
lo que no tiene cuerpo medido o no tiene sistema en este juego **no se aplica**.

```gdscript
DialogueEffects.apply(action, ctx)        # un efecto (estricto)
DialogueEffects.apply_node(node_id, ctx)  # effects + refs del nodo, transaccional
DialogueEffects.treat(ctx, item_id, part) # curar con un item del inventario
DialogueEffects.summary(result)           # línea de HUD
DialogueEffects.modeled_actions()         # tabla cableada
DialogueEffects.action_evidence(action)   # evidencia escrita de cada acción
```

`ctx` = `{fighter, world, relation, npc, player_faction, speaker}`. `world` es un
Dictionary mutable: `faction_relations` (la forma exacta de `GameState.save`:
`{"a|b": -100..100}`), `money` y `dialogue_locked`.

### 12.1 Qué se aplica y con qué evidencia

| acción / campo | qué hace | evidencia | requisito |
|---|---|---|---|
| `4 DA_AFFECT_RELATIONS` | cambia la relación de facción | `m3-dialogo-ghidra.md` §5 (4 llama al método de relaciones) + `ref.change relations` (facción + delta con signo) | `player_faction` y los refs de la línea |
| `8 DA_TAKE_MONEY` | resta `params[0]` del dinero | §5 (8 toca el dinero y avisa del importe) | `world.money` y fondos |
| `9 DA_GIVE_MONEY` | suma `params[0]` | §5 (9 usa el mismo campo que `DC_PLAYERMONEY`) | `world.money` |
| `36 DA_LOCK_THIS_DIALOG` | bloquea el hilo | §5 (36 bloquea la conversación en curso) | `world` |
| `59 DA_END` | cierra el hilo | centinela del enum; **0 usos** en el volcado | — |
| `ref.give item` | entrega `params[0]` unidades al inventario (o las saca) | campo de `DIALOGUE_LINE` (presente en los mods, materializado por el constructor `0x14067B070`); dirección **derivada** del hablante | `fighter` |
| `ref.change relations` | aplica cada facción con su delta y recorta a −100..100 | campo de `DIALOGUE_LINE` leído por `FUN_14067D260`; params −100..+200 en el volcado | `player_faction` |

La dirección de `give item` es la única pieza **derivada** de esta tabla: el
hablante de la línea entrega (`T_ME` → entra al inventario del jugador;
`T_TARGET` → el jugador entrega y sale). El volcado solo usa `T_ME` (39/39
líneas con `give item`); la dirección contraria se admite por `speaker` y se
prueba con un ctx sintético. El punto exacto de aplicación en runtime no se ha
decompilado (ver `m3-dialogo-ghidra.md` §13).

`DA_AFFECT_RELATIONS` **no se aplica dos veces**: cuando la línea declara
`ref.change relations`, el parámetro del efecto es el espejo de la magnitud y se
aplican los refs; el plan queda en `skipped` con `delegado_a_refs`.

### 12.2 Qué NO se aplica (y por qué)

| motivo | acciones | efecto |
|---|---|---|
| `desconocida` | id que no resuelve en `dialogue_enums.json` | aborta el nodo, no muta |
| `descartada_por_el_constructor` | `0 DA_NONE` | no muta (el constructor la salta) |
| `sin_cuerpo` | 22, 26, 27, 31, 44, 45, 46, 50, 51 | no muta (falta leer su rama) |
| `sin_modelo` | 1, 3, 5, 6, 7, 10, 11, 13, 14, 15, 16, 17, 18, 19, 20, 21, 23, 24, 25, 28, 29, 30, 32–35, 37–43, 47–58 | no muta: comercio, editor, IA, escuadra, esclavitud, guerra, recompensas… no existen en el prototipo |

`apply()` es **estricto**: una acción `sin_modelo` devuelve `ok = false` con su
razón y cero cambios. `apply_node()` **omite** las `sin_modelo` (las lista en
`skipped`) y solo aborta si una acción es desconocida o si una acción cableada
falla (item que no existe, fondos insuficientes, sin `player_faction`). En ese
caso **no se commitea nada**: se planifica sobre un sandbox y se aplica al final.

### 12.3 Curar / venda

**No hay acción de curar ni de venda en los 60 nombres** del enum. No se inventa
una: `DialogueEffects.treat(ctx, item_id, part)` reutiliza
`Fighter.apply_treatment` (venda `basic_first_aid_kit`, botiquín
`standard_/advanced_first_aid_kit`) y gasta **una unidad** del inventario. Si el
tratamiento falla, el item no se gasta. Es la primitiva para el guion propio, no
un efecto del volcado.

### 12.4 Ejemplo real (solo ids y números)

```text
apply_node("51005-Dialogue.mod", {world:{}, player_faction:"united_cities"})
  ok = true, applied = 1 (change_relations), changes = 2
  flotsam_ninjas|united_cities  -75   (base 0)
  the_holy_nation|united_cities -25   (base -100 +75)
  segunda pasada con la pareja holy a 90 -> +100 y clipped = true

apply_node("60137-Dialogue.mod", {fighter})
  ok = true, applied = 1 (give_item)
  building_material x5

apply_node("1534124-__Fixes.mod", {fighter, world:{}})
  ok = true, applied = 3: give_item grog x1, give_item sake x1, lock
  world.dialogue_locked = true  (apply_choice posterior -> dialogo_bloqueado)

apply_node("15319-Dialogue.mod", {world:{money:1000}})
  ok = true: 1000 - 300 = 700

apply_node("15319-Dialogue.mod", {world:{money:100}})
  ok = false, reason = sin_dinero, money = 100 (sin mutar)
```

### 12.5 `NpcTalk.apply_choice`

```gdscript
NpcTalk.apply_choice(line_id, choice_id, ctx) -> Dictionary
NpcTalk.effects_summary(result) -> String
```

`choice_id` es id de salida, índice o `""` (la primera). Valida con
`Dialogue.choices`, avanza con `Dialogue.next` y aplica los efectos del **nodo
destino** con `DialogueEffects.apply_node`. Devuelve `{ok, line, choice, next,
end, effects, applied, skipped, failed, changes, summary, note}`. `end` es
verdadero si el nodo destino no tiene salidas o si trae `DA_END`. Un
`world.dialogue_locked` corta la elección (`dialogo_bloqueado`). Si algo falla,
`next` se informa pero **no se muta nada** (`ok = false`).

### 12.6 Suite 29

`game/scripts/test_dialogue_effects.gd` (**131 checks**, en `re game -Test`):
item entra/sale, relación cambia y se recorta, dinero, bloqueo y fin, venda y
botiquín, desconocida/`sin_cuerpo`/`sin_modelo` sin mutar, transacción del nodo,
`apply_choice`, barrido de las 60 acciones y de los 196 refs reales (45
`give_item` + 151 `change_relations`), y ley (ni texto ni `name`).

### 12.7 Límites y qué sigue

1. **Dinero**: `Fighter` no tiene monedero y `GameState.save` solo conserva
   `faction_relations` y `town_state`; `world.money` y `dialogue_locked` viven
   en la sesión. Persistirlos exige ampliar `GameState` (otro carril).
2. **Quests/campañas**: `trigger campaign` sigue con `strid` crudo (tc 93 no
   exportado). No hay efecto de misión que aplicar.
3. **Reputación, IA, escuadra, comercio, esclavitud, guerra**: cableados en
   `_doActions` pero sin sistema en el prototipo; quedan `sin_modelo`.
4. **UI**: `apply_choice` existe, pero la tecla `T` de la arena todavía solo
   muestra el grafo; falta la tecla/panel que elija y pinte el resumen.
5. **Confirmar la dirección de `give item`/`change relations`** en el runtime
   (Ghidra: quién lee los campos que materializan los constructores
   `0x14067B070` y `0x14067D260`). Hoy la dirección de `give item` está marcada
   como derivada.

