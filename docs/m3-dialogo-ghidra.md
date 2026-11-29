# M3 — enums de diálogo: lo que dice el binario (carril AX)

> Medido por el **agente AX** (Ghidra, análisis estático local) el 2026-11-29 sobre
> `kenshi_x64.exe` (proyecto Ghidra `kenshi`, binario `/kenshi_x64.exe-009699`).
> Direcciones = `0x140000000 + RVA` de este build.
>
> Aquí **no hay decompilados, ni código, ni texto de Kenshi**: solo nombres de
> enum (identificadores), ids, direcciones y comportamiento descrito. Los nombres
> son los del esquema del motor; el repo público ya publica los mismos enteros.
>
> Cierra el punto 1 de «Qué falta» de [`m3-dialogo.md`](m3-dialogo.md) §8: la
> tabla de enums de `condition name`, `action name`, `speaker`, `who` y
> `target is type`. Salida lista para consumir:
> [`game/data/dialogue_enums.json`](../game/data/dialogue_enums.json).

---

## 1. Resumen ejecutivo

| # | Punto | Estado | Confianza |
|---|---|---|---|
| 1 | `condition name` (DIALOG_ACTION): **81 valores, 0..80**, `DC_NONE`..`DC_HAS_ROBOT_LIMBS` + centinela `DC_END`=80 | cerrado | **confirmado** |
| 2 | `action name` (DIALOG_ACTION): **60 valores, 0..59**, `DA_NONE`..`DA_KNOCKOUT` + centinela `DA_END`=59 | cerrado | **confirmado** |
| 3 | `who` y `speaker`: **`TalkerEnum`, 0..7** (`T_ME`..`T_TARGET_WITH_RACE`) | cerrado | **confirmado** |
| 4 | `target is type`: **`CharacterTypeEnum`, 0..10** (`OT_NONE`..`OT_ADVENTURER`, `OT_END`=10) | cerrado | **confirmado** |
| 5 | `compare by`: **`ComparisonEnum`, 0..2** = igual / menor / mayor | cerrado | **confirmado** (semántica leída) |
| 6 | **Prioridad**: no existe enum. El orden lo da `score bonus` (entero) y las *chances* | cerrado (negativo) | **confirmado** |
| 7 | `tag` de DIALOG_ACTION (-1..14): es un **índice de bit** (máscara de 32), no un enum con nombres | parcial | mecanismo **confirmado** / nombres **no recuperados** |
| 8 | Layout en runtime de `DialogCondition` (16 B) y `DialogAction` (8 B) | cerrado | **confirmado** |

Resultado práctico: los **151 valores distintos** que trae `dialogue.json`
(76 de condición, 53 de acción, 8 de hablante, 5 de `who`, 7 de `target is type`,
3 de `compare by`) resuelven todos a un nombre con esta tabla. Ninguno queda
huérfano (`0` sin nombre) y ninguno se sale del rango del enum.

---

## 2. Método: por qué los nombres del header sirven y las direcciones no

Dos fuentes, y cada una aporta lo que la otra no tiene:

1. **Los headers de `KenshiLib`** (build **1.0.68**, en
   `%USERPROFILE%\rea-tools\RE_Kenshi-src`, fuera de git) declaran los enums con
   sus identificadores y su **orden**. El orden es el dato que hay que creer:
   estos enteros se guardan crudos en el `.mod`/`gamedata.base`, así que
   reordenar un enum rompería todo el contenido publicado. Los identificadores
   son los del propio esquema.
2. **El binario instalado** da la prueba de que ese orden es el de *este* build,
   y las direcciones de quién lo consume.

Lo que el header **no** sirve son las direcciones: su RVA es del 1.0.68. Pero se
puede re-anclar el archivo de diálogo entero con un desplazamiento constante:

| función (header 1.0.68) | RVA .68 | RVA este build | Δ |
|---|---|---|---|
| `Dialogue::_checkCondition` | 0x6761D0 | **0x676950** | +0x780 |
| `Dialogue::getSpeaker` | 0x672470 | **0x672BF0** | +0x780 |
| `DialogLineData::checkConditions` | 0x6787B0 | **0x678F30** | +0x780 |
| `Dialogue::_doActions` | 0x67FDE0 | **0x680560** | +0x780 |
| `DialogLineData(GameData*)` (constructor) | 0x67A8F0 | **0x67B070** | +0x780 |

Cinco de cinco exactos ⇒ el bloque de diálogo de este build es el del header
**+0x780**. Eso es lo que permitió llegar a los dos `switch` que reparten
condiciones y acciones (y comprobar que además el build **ya tiene** las acciones
54..58: `DA_OPEN_NEAREST_GATE` … `DA_KNOCKOUT`, aunque el contenido no las use).

### 2.1 Anclas en el ejecutable

| Qué | VA | Quién lo usa |
|---|---|---|
| cadena `condition name` | `0x1416B7CE0` | constructor de `DialogLineData` `0x14067B070`; bucle de condiciones `0x1402DE310` |
| cadena `action name` | `0x1416FFFB8` | constructor `0x14067B070` |
| cadena `compare by` | `0x1416B7CF8` | constructor; `0x1402DE310` |
| cadena `who` | `0x1416FFFD4` | constructor (campo 3 del `DialogCondition`) |
| cadena `target is type` | `0x141700148` | constructor (`forCertainType`) |
| cadena `speaker` | `0x141700178` | constructor |
| cadenas `conditions` / `effects` | `0x1416B7D08` / `0x1416FFFC8` | constructor (listas del registro tipo 31) |

Los nombres de campo del FCS se localizan así (y no por tabla de punteros): el
motor los busca **por cadena** en un mapa del registro. Por eso `search_strings`
no hace falta y `pe_xref.py grep "^condition name$"` basta.

### 2.2 Las tres funciones que deciden

| Función | VA | Qué hace |
|---|---|---|
| constructor de `DialogLineData` | **0x14067B070** | lee el registro (tipo 19/31) y **convierte** las condiciones/acciones del FCS a structs de runtime |
| `DialogLineData::checkConditions` | **0x140678F30** | recorre la lista de condiciones y llama al repartidor |
| `Dialogue::_checkCondition` (repartidor) | **0x140676950** | `switch` sobre `condition name`; devuelve bool |
| `Dialogue::_doActions` (aplicador) | **0x140680560** | cadena de comparaciones sobre `action name`; aplica el efecto |
| comparador numérico de respaldo | **0x140671530** | relaciones / dinero / reputación |
| `Dialogue::getSpeaker` | **0x140672BF0** | resuelve el hablante a partir de `TalkerEnum` |

---

## 3. Layout medido (por si hace falta en `dialogue.gd`)

`DialogCondition` — **16 bytes**, en el constructor `0x14067B070`:

| offset | campo | nota |
|---|---|---|
| +0x00 | `key` (`DialogConditionEnum`) | el `condition name` crudo |
| +0x04 | `compareBy` (`ComparisonEnum`) | el `compare by` |
| +0x08 | `who` (`TalkerEnum`) | el `who` |
| +0x0C | `value` | el valor a comparar (lo pone la referencia del FCS) |

`DialogAction` — **8 bytes**:

| offset | campo |
|---|---|
| +0x00 | `key` (`DialogActionEnum`) |
| +0x04 | `value` (strid de la referencia del efecto) |

Dos detalles medidos que afectan a la evaluación:

1. **`DC_NONE` = 0 no se materializa**: el constructor **salta** las acciones con
   `action name == 0` (no crea struct). Por eso el contenido nunca usa 0 como
   acción, y `DA_NONE` existe solo como valor por defecto del campo.
2. **`DC_HAS_TAG` (23) y `DC_PERSONALITY_TAG` (26) no llegan al repartidor**:
   el constructor los convierte en **máscaras de bits** (`1 << (tag & 0x1F)`),
   separando «bits que deben estar» de «bits que no». El `tag` del FCS es el
   índice del bit, no un enum con nombres.

### 3.1 Cómo se interpreta `compare by` (medido, no supuesto)

En el repartidor `0x140676950`, para las condiciones **numéricas**:

| `compare by` | comparación |
|---|---|
| 0 (`CE_EQUALS`) | `valor == objetivo` |
| 1 (`CE_LESS_THAN`) | `valor < objetivo` |
| 2 (`CE_MORE_THAN`) | `valor > objetivo` |

Esto **confirma** la hipótesis `comparator_hypothesis` de `m3-dialogo.md` §5.5
(0/1/2 = `==`, `<`, `>`), que hasta ahora estaba marcada como supuesta.

Para las condiciones **booleanas** el `compare by` **no se usa**: el motor
compara `resultado == (valor != 0)`. O sea, en una condición booleana el `value`
del FCS significa «espero que sea verdadero» (`!= 0`), no una comparación.

*Matiz*: en el comparador de respaldo **0x140671530** (camino sin objetivo:
relaciones, dinero, reputación) 0 y 2 hacen lo mismo (`>=`) y solo 1 es `<`.
Son dos caminos distintos y está medido en los dos; el de `dialogue.gd` debe
seguir el del repartidor principal.

---

## 4. `condition name` — 81 valores (0..80)

`DC_NONE`=0 … `DC_HAS_ROBOT_LIMBS`=79, centinela `DC_END`=80.
Los ids **confirmados en el binario** (cuerpo del `switch` identificado y
semántica inequívoca) están en **negrita**; el resto es *probable* (orden del
header + rangos del dato, sin cuerpo leído).

| id | nombre | id | nombre |
|---|---|---|---|
| **0** | **DC_NONE** (siempre verdadera) | 41 | DC_IS_KO |
| **1** | **DC_RELATIONS** | 42 | DC_IS_NEARLY_KO |
| **2** | **DC_PLAYERMONEY** | 43 | DC_SQUAD_IS_DOWN |
| **3** | **DC_REPUTATION** | 44 | DC_IS_DEAD |
| 4 | DC_CARRYING_BOUNTY_ALIVE | 45 | DC_IS_FEMALE |
| 5 | DC_CARRYING_BOUNTY_DEAD | 46 | DC_CARRYING_SOMEONE_TO_ENSLAVE |
| 6 | DC_FACTION_VARIABLE | **47** | **DC_BOUNTY_AMOUNT_ACTUAL** |
| **7** | **DC_IMPRISONED_BY_TARGET** | **48** | **DC_IM_UNARMED** |
| **8** | **DC_IMPRISONED_BY_OTHER** | 49 | DC_TOWN_HAS_FORTIFICATIONS_WALLS |
| **9** | **DC_IS_A_TRADER** | 50 | DC_TARGET_IS_MY_MISSION_TARGET |
| **10** | **DC_FACTION_RANK** | 51 | DC_MY_MISSION_IS_FRIENDLY |
| **11** | **DC_BUILDING_IS_CLOSED_AND_SECURED** | **52** | **DC_I_LOVE_THIS_GUY** |
| **12** | **DC_PLAYER_TECH_LEVEL** | **53** | **DC_I_HATE_THIS_GUY** |
| **13** | **DC_NUM_DIALOG_EVENT_REPEATS** | **54** | **DC_I_SHOULD_SCREW_THIS_GUY_OVER** |
| **14** | **DC_IS_IMPRISONED** | **55** | **DC_I_SHOULD_HELP_THIS_GUY** |
| 15 | DC_IMPRISONMENT_IS_DEATHROW | **56** | **DC_IN_COMBAT** |
| **16** | **DC_TARGET_IN_TALKING_RANGE** | **57** | **DC_WITHIN_TOWN_WALLS** |
| 17 | DC_IN_MY_BUILDING | **58** | **DC_TOWN_WALLS_LOCKED_UP** |
| **18** | **DC_TARGET_LAST_SEEN_X_HOURS_AGO** | **59** | **DC_IS_SLAVE** |
| **19** | **DC_IS_LEADER** | 60 | DC_HAS_A_BASE_NEARBY |
| **20** | **DC_MET_TARGET_BEFORE** | **61** | **DC_TARGET_IS_SLAVE_OF_MY_FACTION** |
| 21 | DC_WEAKER_THAN_ME | **62** | **DC_IS_ESCAPED_SLAVE** |
| 22 | DC_STRONGER_THAN_ME | **63** | **DC_IS_IN_LOCKED_CAGE** |
| **23** | **DC_HAS_TAG** (máscara de bits) | **64** | **DC_WEARING_LOCKED_SHACKLES** |
| **24** | **DC_IS_ALLY** | **65** | **DC_IS_SAME_RACE_AS_ME** |
| **25** | **DC_IS_ENEMY** | **66** | **DC_CAN_AFFORD_BOUNTY** |
| **26** | **DC_PERSONALITY_TAG** (máscara) | **67** | **DC_IS_SNEAKING** |
| **27** | **DC_BROKEN_LEG** | 68 | DC_IS_INDOORS |
| **28** | **DC_BROKEN_ARM** | 69 | DC_HAS_ILLEGAL_ITEM |
| **29** | **DC_DAMAGED_HEAD** | **70** | **DC_USING_MY_TRAINING_EQUIPMENT** |
| 30 | DC_NEARLY_KO | **71** | **DC_STARVING** |
| **31** | **DC_IN_A_NON_PLAYER_TOWN** | 72 | DC_MIXED_GENDER_GROUP |
| 32 | DC_IS_RUNNING | **73** | **DC_TOWN_LEVEL_CURRENT_LOCATION** |
| 33 | DC_COPS_AROUND | **74** | **DC_PLAYERS_BEST_TOWN_LEVEL** |
| 34 | DC_TARGET_SQUAD_SIZE | **75** | **DC_IN_A_PLAYER_TOWN** |
| 35 | DC_SQUAD_SIZE | **76** | **DC_TARGET_CHARACTER_EXISTS** |
| **36** | **DC_IS_PLAYER** | 77 | DC_IS_RECRUITABLE |
| 37 | DC_NUM_BACKPACKS | **78** | **DC_HAS_AI_CONTRACT** |
| 38 | DC_SQUAD_ONLY_ANIMALS | 79 | DC_HAS_ROBOT_LIMBS |
| 39 | DC_IS_OUTNUMBERED | 80 | DC_END (centinela) |
| **40** | **DC_BOUNTY_AMOUNT_PERCEIVED** | | |

Evidencia de los confirmados (todas en `0x140676950` salvo donde se dice):

- **1/2/3** → `0x140671530`: 1 devuelve un **float** (relación de facción) y se
  trunca a entero; 2 lee el **dinero del jugador** (mismo campo `+0x88` que usa
  `DA_GIVE_MONEY`); 3 lee la **reputación** del personaje.
- **7/8** → resuelven el personaje (objetivo o no) y comparan; **9** consulta
  «es comerciante»; **10** es numérica (rango de facción).
- **11/12/13** → los tres primeros casos del `switch`: bandera de
  edificio cerrado/asegurado, nivel de tecnología del jugador (global) y
  **contador de repeticiones del evento** de la conversación.
- **14** → estado de prisionero == 2 (15, el juicio de muerte, no se abrió).
- **16** → compara **distancias** (campo `+0x60` de los dos personajes).
- **18** → tiempo desde la última vez visto (vía `+0x98`).
- **19** → quién es el líder del escuadrón == el personaje evaluado.
- **23/26** → constructor `0x14067B070`: máscaras de bits (ver §3).
- **24/25** → dos consultas gemelas de relación, una por cada lado.
- **27/28/29** → banderas médicas del personaje (pierna, brazo y cabeza dañada;
  el 29 pasa por `MedicalSystem`, `0x140644D80`).
- **36** → el campo `+0x250` del personaje es el jugador.
- **40/47** → importes de recompensa, numéricos (con `compare by`).
- **48** → lista de arma vacía; **52/53/54/55** → cuatro consultas consecutivas
  (amor / odio / traicionar / ayudar), en ese orden exacto.
- **56** → consulta de combate; **57/58** → nivel de muralla > 0 y muralla
  cerrada; **59** → estado de esclavitud == 1; **62** → estado > 1 (escapando);
  el enum de estados es el del header (`NOT_SLAVE`, `IS_SLAVE`,
  `ESCAPING_SLAVE`).
- **61** → dueño del objetivo es una facción mía; **63/64** → jaula cerrada y
  grilletes puestos; **65** → compara **punteros de raza**; **66** → dinero
  del jugador contra la recompensa.
- **67/70** → sigilo y «usa mi equipo de entrenamiento» (compara el objeto con
  el personaje); **71** → **hambre** (compara un float con 1.7); **73/74** → los
  dos son de **pueblo**
  (`lektor<Town*>`, nivel del pueblo actual y el mejor del jugador).
- **75** → pueblo del jugador; **76** → caso especial antes del `switch`:
  `(objetivo != null) == (valor != 0)`; **78** → objeto de **contrato de IA**
  (campo `+0x210`).

---

## 5. `action name` — 60 valores (0..59)

`DA_NONE`=0 … `DA_KNOCKOUT`=58, centinela `DA_END`=59. Evidencia: `_doActions`
**0x140680560**; **confirmado** en negrita.

| id | nombre | id | nombre |
|---|---|---|---|
| 0 | DA_NONE (el constructor la descarta) | 30 | **DA_ARREST_TARGETS_CARRIED_PERSON** |
| **1** | **DA_TRADE** | 31 | DA_ATTACK_TOWN |
| **2** | **DA_TALK_TO_LEADER** | **32** | **DA_ASSIGN_BOUNTY** |
| **3** | **DA_JOIN_SQUAD_WITH_EDIT** | **33** | **DA_CRIME_ALARM** |
| **4** | **DA_AFFECT_RELATIONS** | **34** | **DA_RUN_AWAY** |
| **5** | **DA_AFFECT_REPUTATION** | **35** | **DA_INCREASE_FACTION_RANK** |
| **6** | **DA_ATTACK_CHASE_FOREVER** | **36** | **DA_LOCK_THIS_DIALOG** |
| **7** | **DA_GO_HOME** | **37** | **DA_ASSAULT_PHASE** |
| **8** | **DA_TAKE_MONEY** | **38** | **DA_RETREAT_PHASE** |
| **9** | **DA_GIVE_MONEY** | **39** | **DA_VICTORY_PHASE** |
| **10** | **DA_PAY_BOUNTY** | **40** | **DA_ENSLAVE_TARGETS_CARRIED_PERSON** |
| **11** | **DA_CHARACTER_EDITOR** | **41** | **CHOOSE_SLAVES_SELLING** |
| **12** | **DA_FORCE_SPEECH_TIMER** | **42** | **CHOOSE_SLAVES_BUYING** |
| **13** | **DA_DECLARE_WAR** | **43** | **CHOOSE_PRISONER_BAIL** |
| **14** | **DA_END_WAR** | 44 | CHOOSE_CONSCRIPTION |
| **15** | **DA_CLEAR_AI** | 45 | CHOOSE_RECRUITING |
| **16** | **DA_FOLLOW_WHILE_TALKING** | 46 | CHOOSE_HIRING_CONTRACT |
| **17** | **DA_THUG_HUNTER** | **47** | **SURRENDER_NON_HUMANS** |
| **18** | **DA_JOIN_SQUAD_FAST** | **48** | **CHOOSE_ANIMALS_BUYING** |
| **19** | **DA_REMEMBER_CHARACTER** | **49** | **DA_CLEAR_BOUNTY** |
| **20** | **DA_FLAG_TEMP_ALLY** | 50 | DA_PLAYER_SELL_PRISONERS |
| **21** | **DA_FLAG_TEMP_ENEMY** | 51 | DA_PLAYER_SURRENDER_MEMBER_DIFFERENT_RACE |
| 22 | DA_MATES_KILL_ME | **52** | **DA_SUMMON_MY_SQUAD** |
| **23** | **DA_MAKE_TARGET_RUN_FASTER** | **53** | **DA_REMOVE_SLAVE_STATUS** |
| **24** | **DA_GIVE_TARGET_MY_SLAVES** | **54** | **DA_OPEN_NEAREST_GATE** |
| **25** | **DA_TAG_ESCAPED_SLAVE** | **55** | **DA_ATTACK_STAY_NEAR_HOME** |
| 26 | DA_FREE_TARGET_SLAVE | **56** | **DA_MASSIVE_ALARM** |
| 27 | DA_MERGE_WITH_SIMILAR_SQUADS | **57** | **DA_ATTACK_IF_NO_COEXIST** |
| **28** | **DA_SEPARATE_TO_MY_OWN_SQUAD** | **58** | **DA_KNOCKOUT** |
| **29** | **DA_ARREST_TARGET** | 59 | DA_END (centinela) |

Evidencia (todas en `0x140680560`):

- **1** abre la ventana de **trueque**; **11** abre el **editor de personaje**;
  **53** avisa de que la liberación es gratis y quita el estado de esclavo;
  **54** actúa sobre una **puerta**; **58** escribe el campo de **KO** del
  personaje; **8** avisa del importe pagado y toca el dinero; **9** suma/resta el
  **mismo campo de dinero** que `DC_PLAYERMONEY`.
- **3 y 18** comparten bloque (unirse al escuadrón) y el aviso de escuadrón
  lleno; el booleano que las separa es el editor → 3 con editor, 18 rápido.
- **4/5** llaman a dos métodos distintos del objeto de facción (relaciones /
  reputación); **13/14** a dos métodos consecutivos (declarar / terminar guerra).
- **20/21** aplican un efecto de relación con parámetro 3 y 4 (aliado / enemigo
  temporal); **37/38/39** son tres bloques idénticos de fase de escuadra;
  **41/42/43** tres bloques idénticos de «elegir personajes» (compra/venta/fianza);
  **47/48** usan la lista de objetos raíz (animales).
- **2** comprueba si el objetivo puede hablar por el líder; **34** ejecuta la
  huida; **36** bloquea la conversación en curso; **52** recorre el escuadrón;
  **56** alarma masiva; **57** ataca si no hay coexistencia.
- **19/23/24/25/28/29/30/32/33/35/40/49/55** caen cada una en un bloque propio
  cuya única lectura posible es la del nombre (personaje recordado, huida del
  objetivo, esclavos, arresto con/sin persona cargada, recompensa, etc.).

---

## 6. `TalkerEnum`: `who` y `speaker` (0..7)

Mismo enum para los dos campos (`who` en `DialogCondition`, `speaker` en
línea/diálogo). Confirmado leyendo `checkConditions` (0x140678F30) y
`getSpeaker` (0x140672BF0).

| id | nombre | qué hace en el motor |
|---|---|---|
| 0 | **T_ME** | el que habla / el personaje dueño de la línea (`who == 0` es el que se evalúa por defecto: `checkConditions` solo cambia a objetivo si `who != 0`) |
| 1 | **T_TARGET** | el objetivo de la conversación |
| 2 | **T_TARGET_IF_PLAYER** | el objetivo si es el jugador; si no, cae al maestro de la conversación |
| 3 | **T_INTERJECTOR1** | primer interjector (campo `+0x1C8` del `Dialogue`, confirmado) |
| 4 | **T_INTERJECTOR2** | segundo interjector |
| 5 | **T_INTERJECTOR3** | tercer interjector |
| 6 | **T_WHOLE_SQUAD** | el escuadrón entero (se resuelve al portavoz: mismo camino que `T_ME`) |
| 7 | **T_TARGET_WITH_RACE** | un personaje del escuadrón del objetivo **de una raza concreta** |

El dato usa 0..7 en `speaker` (los 8) y 0..5 en `who`: coherente, porque 6 y 7
solo tienen sentido como hablante.

---

## 7. `target is type` — `CharacterTypeEnum` (0..10)

| id | nombre |
|---|---|
| 0 | OT_NONE (sin filtro) |
| 1 | OT_LAW_ENFORCEMENT |
| 2 | OT_MILITARY |
| 3 | OT_TRADER |
| 4 | OT_CIVILIAN |
| 5 | OT_DIPLOMAT |
| 6 | **OT_SLAVE** |
| 7 | OT_SLAVER |
| 8 | OT_BANDIT |
| 9 | OT_ADVENTURER |
| 10 | OT_END (centinela) |

Confirmado: en `checkConditions` el tipo **6** tiene rama propia y consulta el
estado de esclavitud del objetivo (los valores 1 y 2 de ese estado cuentan como
esclavo) antes de comparar con el tipo del personaje. El resto es el orden del
header; el dato usa 1,2,4,6,7,8,9 (nunca 0, 3, 5, 10).

---

## 8. `compare by` — `ComparisonEnum` (0..2)

| id | nombre | semántica medida |
|---|---|---|
| 0 | CE_EQUALS | `==` |
| 1 | CE_LESS_THAN | `<` |
| 2 | CE_MORE_THAN | `>` |

Ver §3.1 (el matiz del comparador de respaldo).

---

## 9. Prioridad, `tag` y lo que no se cerró

### 9.1 No hay enum de prioridad

`DIALOGUE` y `DIALOGUE_LINE` **no tienen campo `priority`**. El orden de elección
lo dan:

- `score bonus` (entero, medido −6..999 en el dato): es lo que
  `dialogue.gd` usa como peso (`max(1, 1 + score_bonus)`),
- `chance permanent` / `chance temporary`,
- `repetition limit` y las condiciones.

Es decir: la «prioridad» es un **número**, no un enum. No se inventa tabla.

### 9.2 `tag` (-1..14): mecanismo sí, nombres no

El `tag` de `DIALOG_ACTION` se usa como **índice de bit** (`1 << (tag & 0x1F)`,
32 bits) en las dos condiciones de tag (23 y 26). El valor `-1` significa «sin
tag» y el constructor lo descarta. Los **nombres** de esos bits no están:

- no hay enum de tags en los headers de `KenshiLib`,
- no hay tabla de cadenas con esos nombres en el ejecutable (se comprobó
  `personality` → solo el nombre de campo `0x1416FA830`; `tag_`/`character tag`
  → nada; `DA_`/`T_TARGET` → nada: el FCS muestra **números**, no nombres, en
  estos campos).

**Siguiente paso exacto** si se quieren los nombres: buscar quién **rellena** la
máscara de tags de un personaje (el campo que lee `checkTags` en el binario) y
si sale de un enum de `Character.h` o de una lista del FCS; alternativa barata:
como el FCS solo guarda el índice, un volcado del panel de personaje da la
correspondencia sin tocar código.

### 9.3 Lo que queda abierto

1. **Nombres de los 32 bits de `tag`** (§9.2).
2. **Condiciones sin cuerpo leído** (probables, no confirmadas): 4, 5, 6, 15, 17,
   21, 22, 30, 32, 33, 34, 35, 37, 38, 39, 41, 42, 43, 44, 45, 46, 49, 50, 51,
   60, 68, 69, 72, 77, 79. Comparten bloque genérico o caen en un grupo del
   `switch` que no se abrió; el **id y el nombre** no cambian, solo falta el
   detalle de qué leen.
3. **Acciones sin cuerpo leído** (probables): 22, 26, 27, 31, 44, 45, 46, 50, 51.
   Ojo: los **nombres** de las 60 acciones están; lo que falta es el efecto. El
   prototipo aplica un subconjunto (`sin_cuerpo` para estas 9) en §13.
4. **`who` con valor 6/7 dentro de una condición**: nunca aparece en el dato, así
   que no se ha podido comprobar si `checkConditions` los trata como el objetivo
   o como «yo».
5. **El build**: si Kenshi se actualiza, el +0x780 cambia. La receta de §10 se
   repite en minutos; los ids del enum **no** deberían cambiar (están en el
   contenido).

---

## 10. Cómo reproducirlo

```bat
:: 0) regenerar y validar el JSON (lee los dos headers; no toca dialogue.json)
python scripts\export_dialogue_enums.py
python scripts\export_dialogue_enums.py --check   ->  == ENUMS DIALOGO OK ==

:: 1) las cadenas de campo y sus referencias (no hace falta search_strings)
python scripts\ghidra\pe_xref.py grep "^condition name$" "^action name$" "^compare by$"

:: 2) quién las usa (Ghidra MCP, http://127.0.0.1:8765/mcp, binario /kenshi_x64.exe-009699)
::    list_xrefs 0x1416B7CE0  -> 0x14067B070 (constructor) + 0x1402DE310 (bucle)
::    decompile 0x14067B070   -> lee "condition name"/"compare by"/"who"/"tag"
::    decompile 0x140678F30   -> recorre condiciones -> llama 0x140676950
::    decompile 0x140676950   -> switch sobre condition name
::    decompile 0x140680560   -> cadena de comparaciones sobre action name
::    decompile 0x140672BF0   -> getSpeaker(TalkerEnum)

:: 3) re-anclar el bloque si cambia el build: el header 1.0.68 + 0x780 cae en
::    _checkCondition / getSpeaker / checkConditions / _doActions / constructor
```

Los helpers usados están versionados en `scripts/ghidra/` (`pe_xref.py`). Los
enums no se transcriben a mano: `scripts/export_dialogue_enums.py` los genera
leyendo los dos headers y `--check` verifica que cada valor que usa
`dialogue.json` tiene nombre (151 valores, 0 huérfanos) y que el JSON del repo
coincide con lo que dan los headers.

---

## 11. Límites

- **Cero texto y cero código de Kenshi**: solo identificadores de enum, ids,
  direcciones y comportamiento descrito. Los identificadores son los del
  esquema del motor (los mismos que el FCS guarda como enteros).
- Nada de DRM/anti-cheat: todo es lectura estática del ejecutable instalado.
- `dialogue_enums.json` **no** añade semántica nueva al juego: solo pone nombre a
  los enteros que ya viajan. La evaluación sigue siendo de `dialogue.gd`.
- El nombre `DC_TARGET_SQUAD_SIZE` (id 34) viene de un identificador que el
  header entrega con un prefijo de relleno (`NULL_NULL_____DC_TARGET_SQUAD_SIZE`);
  se ha limpiado el prefijo y se deja dicho aquí.

---

## 12. Lo que el juego ya usa (cableado, carril AX)

La tabla no se queda en el JSON: `game/scripts/dialogue.gd` la lee y expone

| función | qué hace |
|---|---|
| `Dialogue.condition_name(n)` / `action_name(n)` / `speaker_name(n)` / `target_type_name(n)` / `compare_name(n)` | nombre del enum medido; `""` si el valor no existe (nunca se inventa) |
| `Dialogue.enums()` / `enum_table(kind)` / `enum_value(kind, nombre)` | tabla completa y el inverso |
| `Dialogue.condition_kind(n)` | `"bool"` (cuerpo leído, compara `value != 0`), `"number"` (compara con `compare by`), `""` (sin cuerpo) |
| `Dialogue.evaluate(cond, world_state)` | una condición con `who`, `tag` y `compare by`; `{evaluable: false, reason: "sin_cuerpo"}` cuando no hay cuerpo |
| `Dialogue.evaluate_node(id, world_state)` | todas las condiciones del nodo + gate `target is type` |
| `Dialogue.target_type_check(declarado, real, slave_state)` | la regla de `target is type` (§4) |

`NpcTalk` (capa del saludo) añade `condition_names`, `effect_names`,
`speaker_name`, `target_type(_name)` al saludo y a las opciones, pinta
`| cond: DC_… | accion: DA_…` en el HUD y ofrece `NpcTalk.evaluate()`.

### 12.1 Condiciones que se evalúan ya (49 de 81)

Las 49 con cuerpo identificado en §4. Las **12 numéricas** son las que el
repartidor lleva al comparador (`compare by`) y el resto son booleanas
(`resultado == (value != 0)`):

| tipo | ids |
|---|---|
| `number` | 1, 2, 3, 10, 12, 13, 18, 40, 47, 66, 73, 74 |
| `bool` | 0, 7, 8, 9, 11, 14, 16, 19, 20, 23, 24, 25, 26, 27, 28, 29, 31, 36, 48, 52, 53, 54, 55, 56, 57, 58, 59, 61, 62, 63, 64, 65, 67, 70, 75, 76, 78 |

7 y 8 (`DC_IMPRISONED_BY_TARGET` / `_OTHER`) salen de la misma rama: resuelven
el carcelero y comparan si **es** o **no es** el personaje.

Consecuencia práctica, medida y **no** intuitiva: en una condición booleana
`value = 0` significa **«espero que sea falso»**. Los dos `c26` de la línea 6071
tienen valor 0, así que un `true` en el estado los **bloquea**; con el estado del
FCS (`false, false, true`) la línea pasa. El test lo cubre en los dos sentidos.

### 12.2 Lo que queda fuera del cableado

- **31 condiciones sin cuerpo** (más `DC_END`): `evaluate` no adivina; devuelve
  `sin_cuerpo` (§9.3.2). Añadir una es leer su rama en `0x140676950` y meter su
  id en `CONDITION_KIND` con `"bool"` o `"number"`.
- **`available` sigue con su contrato viejo** (bool = veredicto del llamador,
  número = estado comparado). No se toca para no cambiar el comportamiento de
  quien ya lo usa; ahora anota `condition_name`, `kind` y `bodies` por condición y
  la vía medida es `evaluate_node`.
- **Efectos**: los 60 nombres se usan para leer y pintar; `DialogueEffects`
  (carril AY, §13) aplica el subconjunto que este juego puede modelar y marca
  `sin_cuerpo` / `sin_modelo` para el resto. `_doActions` completo no se
  reimplementa.

---

## 13. Efectos de línea: `give item` y `change relations` (carril AY)

Este carril no volvió a analizar `_doActions`: usó lo ya medido en §5 y añadió
**dos anclas nuevas** para los campos de línea que el volcado de mods trae y el
base no:

| campo FCS | cadena | VA | xref | qué se concluye |
|---|---|---|---|---|
| `ref.give item` | `give item` | `0x141700060` | `FUN_14067B070` (constructor de `DialogLineData`) en `0x14067C196` | el build **lee el campo** y lo materializa en la línea |
| `ref.change relations` | `change relations` | `0x1417001F8` | `FUN_14067D260` en `0x14067D6CD` | idem: otro constructor/lector de línea |

Comprobado con `scripts/ghidra/pe_xref.py grep "^give item$" "^change relations$"`.
Los dos `xref` son `DATA`: el nombre del campo se busca por cadena en el mapa del
registro (mismo patrón que `condition name`, §2.1).

**Qué queda sin verificar**: quién *consume* los campos ya materializados al
ejecutar la línea. Ese punto no se decompiló. Por eso:

- la **cantidad** de `give item` (`params[0]`) y el **delta con signo** de
  `change relations` salen del dato, no de una suposición;
- la **dirección** de `give item` se deriva del hablante (`TalkerEnum`, §6:
  `T_ME` = dueño de la línea, `T_TARGET` = objetivo) y está marcada como
  derivada en `DialogueEffects`;
- `change relations` se aplica a la pareja **facción de la línea | facción del
  jugador** con la escala de `Faction` (−100..100), que es la que ya usa
  `GameState`.

Semántica de las acciones cableadas (una línea cada una, sin código):

| acción | evidencia | aplicación |
|---|---|---|
| 4 `DA_AFFECT_RELATIONS` | §5: llama al método de relaciones del objeto de facción | con los refs `change relations` de la línea (el parámetro del efecto es la magnitud espejo) |
| 8 `DA_TAKE_MONEY` | §5: avisa del importe y toca el dinero; `DC_PLAYERMONEY` lee `+0x88` | resta `params[0]` si hay fondos |
| 9 `DA_GIVE_MONEY` | §5: mismo campo de dinero que `DC_PLAYERMONEY` | suma `params[0]` |
| 36 `DA_LOCK_THIS_DIALOG` | §5: bloquea la conversación en curso | `world.dialogue_locked` |
| 59 `DA_END` | centinela del enum; 0 usos | cierra el hilo |

Todo lo demás (comercio, editor, IA, escuadra, esclavitud, guerra, recompensas)
tiene cuerpo medido pero **no sistema** en el prototipo: `sin_modelo`, sin
mutación. Las 9 acciones sin cuerpo (22, 26, 27, 31, 44, 45, 46, 50, 51) siguen
`sin_cuerpo` (§9.3.3).

**Siguiente paso exacto** para cerrar la dirección: buscar quién lee los
descriptores que rellenan `FUN_14067B070` / `FUN_14067D260` (campo a campo, no
por nombre) y comprobar si `give item` se resuelve contra el hablante o contra el
objetivo. Mientras tanto, el test usa `T_ME` real (39/39 líneas del volcado) y un
`T_TARGET` sintético para la dirección contraria.
