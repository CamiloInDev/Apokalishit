# Integración de mecánicas — matriz de consumo en runtime (carril CE)

> Fecha: **2026-11-29** · Carril **CE** (integración).
> Fuente: `game/scripts/*.gd`, `game/data/*.json` y **pruebas ejecutadas**
> (`game/scripts/test_integration.gd`, suite nueva; más las suites existentes que
> se citan). Nada de Kenshi se copia: solo se usan ids, campos y números del
> volcado local.

## 0. Qué mide este documento (y en qué se diferencia del catálogo)

`docs/mecanicas-catalogo.md` y `game/data/mechanics_index.json` dicen **qué dato
existe** (`implementado` / `dato_listo` / `necesita_re` / `no_extraido`). Eso no
responde a la pregunta que duele: **¿lo usa alguien cuando se juega?**

Aquí cada mecánica tiene un **estado de INTEGRACIÓN**:

| estado | significado | cómo se comprueba |
|---|---|---|
| `completo` | un script de runtime (arena, campamento, viaje, diálogo) lo consume y hay test que lo ejerce | la prueba citada |
| `parcial` | se consume, pero solo una parte de lo que el dato permite (una tecla, un caso, sin persistencia…) | el hueco dice qué falta |
| `solo datos` | el JSON/módulo existe y está validado, pero **ningún** camino de runtime lo lee | `grep` del id del módulo en `game/scripts/*.gd` |
| `huérfano` | hay código de juego, pero **nadie lo llama** (ni tests de runtime) | ídem + la lista de consumidores |

Runtime = lo que corre en `camp.tscn` (campamento), `arena_model.tscn` (combate),
`travel.gd` (viaje) y `npc_talk.gd` (diálogo). Las suites de test **no** cuentan
como consumo.

## 1. Matriz

Leyenda de consumidores: **A** = arena (`arena_model.gd`), **C** = campamento
(`camp.gd` + `run_loop.gd`), **V** = viaje (`travel.gd`), **D** = diálogo
(`npc_talk.gd`).

| # | Mecánica | Módulo / dato | Consumidor en runtime | Estado | Hueco concreto |
|---|---|---|---|---|---|
| 1 | Fases de la técnica (hesitate, impacto, bloqueo, cancelación) | `combat.json` → `combat_data.gd`, `attack_timeline.gd` | A | `completo` | — |
| 2 | Retiming de la animación a los tiempos medidos | `retiming.gd` | A (vía clips) | `completo` | — |
| 3 | Daño por clase × material, `reach`, zona | `damage.gd` | A (P1 y rivales), C (no daña), V | `completo` | — |
| 4 | Heridas por parte (7 partes, fracciones, `death`) | `fighter.gd` + `body_parts.json` | A, C (`rest`, `treat`) | `completo` | — |
| 5 | Sangre, sangrado y KO por sangre (75 s) | `fighter.gd` | A, C (`rest`) | `completo` | — |
| 6 | Stun y KO por stun | `fighter.gd` | A | `completo` | el campamento no lo muestra en el HUD (solo vida/KO) |
| 7 | Amputación (regla + miembro visual) | `fighter.gd`, `limb_visual.gd` | A (visual), C (`rest` cose) | `completo` | la cose de campaña es un apaño (99 % dañado), no prótesis |
| 8 | Prótesis: catálogo, instalación, penalización de skills y movimiento | `prosthetics.gd`, `prosthetics.json`, `fighter.gd` | C (tecla `9`: origen pendiente + baúl), A (las sufre quien las lleva) | `completo` (CE) | el `id` del origen no está en el catálogo: se resuelve a la chatarra de su parte (§2.4) |
| 9 | Medicina: venda / botiquín, cargos por skill | `fighter.gd` (`apply_treatment`) | A (`H`), C (tecla 3 con `LOOP.treat`) | `completo` | — |
| 10 | Equipo: armas del catálogo y armaduras por slot | `weapons.json`, `armors.json` → `fighter.gd` | A, C (`equip_from_stash`) | `completo` | — |
| 11 | Gradas de arma (fabricante × modelo) | `weapon_grades.json` → `equipment.gd` | C (equipa instancias del baúl), A | `parcial` | la **tienda no vende instancias con grada**: ofrece el id de catálogo |
| 12 | Calidad de armadura 0–100 (`level_bonus`) | `armor_grades.json` → `equipment.gd` | C (tienda y `equip_from_stash`), A | `completo` | el precio por calidad es **diseño** (§3) |
| 13 | Peso (kg por ítem, `stash_weight`) | `economy.json` → `fighter.item_weight` | C (HUD del baúl) | `parcial` | se **muestra** pero no limita nada (sin tope de carga) |
| 14 | Inventario y baúl compartido | `fighter.gd`, `run_state.gd` | A (botín), C | `completo` | — |
| 15 | Botín de la arena por rol y tier | `arena_model.gd`, `economy.loot_for` | A, C (`finish_battle`) | `completo` | — |
| 16 | Precio medido (margen, categoría, relación, plaza) | `economy.gd` | C (compra/venta), V (buhonero) | `completo` | la relación de facción del precio se pasa siempre 0 (`MARKET_RELATION`) |
| 17 | **Tiendas / listas de vendedor (159 / 327)** | `economy.json` → `run_loop.shop_offers` | C, V | `completo` (CE) | antes: lista corta a mano. Ahora: tiendas del pueblo medido + stock + calidad |
| 18 | **Vendedores por pueblo (`towns.json`)** | `world_map.shop_ids` → `run_loop` | C, V | `completo` (CE) | 872/872 refs de tienda de pueblo resuelven en `economy.json` |
| 19 | Diálogo medido: grafo, elección, frase propia | `dialogue.json`, `world_text.json` → `dialogue.gd`, `text_pack.gd` | A (`T` saludo), C (`T` charla) | `completo` | — |
| 20 | **Condiciones de diálogo (49/81 evaluables)** | `dialogue.gd` (`available`/`evaluate`) | D (CE) | `completo` (CE) | antes: sin `world_state`, todas pasaban. Ahora se construye y **filtra opciones** |
| 21 | **Efectos de diálogo (dinero, ítems, relaciones)** | `dialogue_effects.gd` | D (CE) → `RunState` | `completo` (CE) | antes: se aplicaban a un `world` suelto que nadie guardaba |
| 22 | Bloqueo de diálogo (`DA_LOCK_THIS_DIALOG`) | `dialogue_effects.gd` | D | `parcial` | se aplica al `world` de la charla; no se persiste (no hay flag en `RunState`) |
| 23 | **Reputación (guardada, -100..100)** | `run_state.reputation` | C (HUD), V (CE), D (CE) | `completo` (CE) | antes: se guardaba y no movía nada |
| 24 | **Relaciones medidas entre facciones (202)** | `factions.json` → `faction.gd` | D (relación por `player_faction`), A (`Faction.relation` si se pasa) | `parcial` | el jugador no tiene facción propia (`origin.player_faction` no existe): la reputación se ancla a `"player"` |
| 25 | Facciones del tema (12) y su doctrina | `world_theme.json`, `faction_profile.gd` | A (arma/doctrina del rival), V (tema del destino), C (voceo) | `completo` | — |
| 26 | Escuadras medidas (967) y composición | `squads.json`, `ai_director.gd` | V (`squad_for`), A (tamaño/rol) | `parcial` | se usa tamaño/rol; **la composición por miembro** (character_id, arma, preset) no se instancia |
| 27 | Paquetes de IA (220) y tareas | `ai_packages.json` → `faction.gd` | nadie | `solo datos` | el comportamiento de la arena es `enemy_ai.gd` (approach/attack/block), no los goals del FCS |
| 28 | IA enemiga en combate | `enemy_ai.gd` | A | `completo` | — |
| 29 | Árbitro de escuadra (`attack_slots`, topes) | `ai_director.gd` | A, V | `completo` | — |
| 30 | Viaje por distancias medidas + días | `travel.gd`, `world_positions.json` | C (`8`) | `completo` | — |
| 31 | Regiones (6) y corredor del río | `world_regions.json`, `town_regions.json` | nadie | `solo datos` | la región que se juega sale de `world_names.json`; los dos JSON de regiones solo los usa `scripts/assign_regions.py` |
| 32 | Topónimos propios (348) | `world_names.json` → `travel.name_of` | C, V, D | `completo` | — |
| 33 | Progresión por uso (1–100) | `progression.gd`, `skills.json` | C (pelea, curar, viajar), D (nivel) | `completo` | — |
| 34 | Skills y plantillas (`STATS`, razas) | `skills.json`, `stat_presets.json`, `race_stats.json` | A, C (preset del roster) | `completo` | `race_stats` entra por preset, no por raza elegida |
| 35 | Guardado/carga v2 (`run_v1` + `GameState`) | `run_state.gd`, `game_state.gd` | C (`6`/`7`) | `completo` | — |
| 36 | Mundo: 348 pueblos, población, guarnición | `towns.json` → `world_map.gd` | V, C (nombre/región), D (nivel de pueblo) | `completo` | la guarnición medida no se instancia en la arena (solo la escuadra del árbitro) |
| 37 | Mapa: 403 colocaciones y 15.580 edificios | `world_positions.json` | V (distancias), C (ancla) | `parcial` | no hay mapa 3D: los edificios no se dibujan |
| 38 | **Hambre / comida** | `economy.json` (`category: food`) | C solo **vende** comida | `solo datos` | no hay hambre, ni comer, ni penalización: `DC_STARVING` se informa como `false` en el diálogo |
| 39 | Clima / biomas | `biomes_weather` en el índice de mecánicas | nadie | `solo datos` | — |
| 40 | Arte/animation: clips medidos y selector | `clip_*.gd`, `clip_selector.gd` | A, C (idle) | `completo` | — |
| 41 | Modelo propio y arma visible | `m0_mannequin.glb`, `weapon_visual.gd` | A, C | `completo` | — |
| 42 | UI/HUD de partida | `camp.gd` (Label), `arena_model.gd` | C, A | `parcial` | texto en un `Label`; sin menús, sin ratón, sin lista desplazable |
| 43 | Mods del workshop (288 técnicas) | `mods_index.json` | nadie | `solo datos` | índice para documentación; `combat_mods.json` lo usa el A/B |
| 44 | Catálogo de mecánicas | `mechanics_index.json` | nadie | `solo datos` | documento de ingeniería, no de juego |

**Resumen por estado** (44 filas): `completo` **31** (6 de ellas cerradas en
este carril), `parcial` **7**, `solo datos` **6**, `huérfano` **0**.

### 1.1 Cómo se verificó cada bloque

| bloque | prueba | qué demuestra |
|---|---|---|
| combate, daño, heridas, sangre, KO | `test_combat`, `test_damage`, `test_body_parts`, `test_fighter`, `test_sim_combat`, `test_soak_arena` | el motor aplica las tablas medidas |
| armas, gradas, calidad | `test_equipment`, `test_armor_grades`, `test_fighter_equipment`, `test_weapon_meshes` | instancias y calidad dentro del luchador |
| economía, botín, tiendas | `test_economy`, `test_arena_loot`, **`test_integration`** | precio de `Economy`, y que la tienda de runtime ofrece productos que **su vendedor declara** |
| diálogo, condiciones, efectos | `test_dialogue`, `test_npc_talk`, `test_dialogue_effects`, `test_text_pack`, **`test_integration`** | opción bloqueada por dinero real y efecto aplicado al `RunState` |
| reputación, facciones, escuadras, IA | `test_faction`, `test_ai_director`, `test_faction_profile`, `test_enemy_ai`, `test_squad_arena`, **`test_integration`** | la tirada de encuentro cambia con la reputación **sin cambiar los dados** |
| viaje, regiones, nombres, mundo, mapa | `test_travel`, `test_world_map`, `test_world_positions` | distancias y destinos medidos |
| progresión, skills | `test_progression`, `test_run_state` | sube por uso y se guarda |
| guardado | `test_game_state`, `test_run_state`, **`test_integration`** | lo aplicado por el diálogo sobrevive a guardar/cargar |
| prótesis, hambre, IA por paquetes, regiones offline | `test_prosthetics`, **`test_integration`** (bloque de prótesis), `grep` de consumidores (§0) + `docs/m1-protesis.md` | instalación en campaña, penalización y guardado; ausencia de llamada en runtime para el resto |

## 2. Los huecos cerrados

### 2.1 Tiendas reales (antes: lista corta de 5 ítems)

- **Antes**: `RunLoop.shop_offers()` iteraba `Origins.shop()` (5 ítems escritos a
  mano). Las **159 listas de vendedor** y **327 tiendas** de `economy.json` no
  las tocaba nadie.
- **Ahora**: `RunLoop.shop_offers(run, opts)`:
  1. el **puesto propio** de `origins.json` va delante (5 ítems: curación, comida,
     un arma barata): es lo que vende La Pausa y hace de **respaldo** si no hay
     dato;
  2. detrás, hasta `MARKET_OFFERS` (5) ofertas de las **tiendas que el pueblo
     declara en `towns.json`** (`WorldMap.town(...).shops`, solo `is_trader`),
     resueltas con `SQUAD_TEMPLATE → VENDOR_LIST → productos`; la lista entera
     nunca pasa de 9 (`SHOP_LIST_MAX`, las teclas del HUD);
  3. si el pueblo no declara tiendas utilizables, se cae a `MARKET_SHOPS`
     (`outpost_crew`, `shop_trade_adv`, `caravan`, `hospital`,
     `shop_weapons_uc`, `shop_armor_uc`, `shop_bar`).
  En Quebrada Verde (`trade_outpost`) el pueblo declara 3 tiendas de comercio y
  la lista sale 5 (puesto) + 4 (medidas) = 9.
- **Precio**: `Economy.price(item, 0, true, {town_id})` (margen y categoría
  medidos; `town_id` activa `ref.trade prices` donde exista).
- **Stock**: 1..3 unidades deterministas por semilla/día/tienda/ítem, con libro
  de existencias (`opts.stock`) que el campamento conserva; la oferta agotada
  desaparece y comprar más de lo que hay falla con `sin stock`.
- **Calidad**: la armadura sale con calidad 25..85 determinista y su precio se
  multiplica por `0.6 + 0.8·(calidad/100)` (**diseño**, §3).
- **Buhonero**: `Travel.merchant_offers(run, opts)` usa ese mismo catálogo con
  −20 % (`MERCHANT_DISCOUNT`), así que hereda las listas medidas.
- **Prueba**: `test_integration` → `_test_real_shops`, `_test_shop_stock`,
  `_test_shop_fallback`, `_test_merchant` (cada oferta se contrasta con
  `RunLoop.shop_has_product`: el ítem tiene que estar en un vendedor de esa
  tienda).

### 2.2 Diálogo con estado (antes: condiciones que nunca se evaluaban)

- **Antes**: `NpcTalk.available(line_id, world_state)` existía, pero los dos
  consumidores (`arena_model.talk_to_target` y nadie más) llamaban **sin**
  estado: siempre salía `world_state_ausente` y todo pasaba. `DialogueEffects`
  se aplicaba a un `world` que no era la partida.
- **Ahora**:
  - `NpcTalk.world_state(run, opts)` construye las dos bolsas del contrato
    `flags` (PNJ, `who == 0`) y `target_flags` (jugador, `who != 0`) con lo que
    el juego ya sabe: dinero (`c2`, `c66`), reputación con la facción (`c3`),
    relación (`c1`), mejor skill como nivel de tecnología (`c12`), población del
    pueblo (`c73`, `c74`), partes rotas (`c27`–`c29`), casi KO (`c30`), KO (`c41`),
    muerto (`c44`), desarmado (`c48`), prótesis (`c79`), en combate (`c56` =
    `false`), esclavo (`c59` = `false`), recompensas (`c40`, `c47` = 0). Lo que
    no está modelado (hambre, eventos, rango) **no se inventa**: queda
    `sin_estado` y la condición pasa avisada.
  - `NpcTalk.choices_visible(line, ws)` separa `visible` / `blocked`.
  - **Hallazgo**: `Dialogue.available` (el filtro que usan las opciones) **no
    distingue `who`**: solo mira `ws.flags`. Por eso `world_state` deja en
    `flags` la **unión** de las dos bolsas (el jugador gana en los ids
    repetidos) y mantiene `target_flags` solo con lo del jugador para
    `Dialogue.evaluate_node`, que sí separa por `who`. Sin la unión, una
    condición de dinero del jugador (`who = 1`) **nunca** bloquearía nada.
  - `NpcTalk.greeting(f, seed, {run: …})` usa ese estado, deriva la relación de
    `run.reputation_of(facción)` (`relation_source = "run.reputation"`) y
    devuelve `visible_choices` / `blocked_choices`.
  - `NpcTalk.apply_choice(line, choice, {run: …})` construye el mundo desde la
    partida, aplica los efectos y **los vuelca a `RunState`**
    (`NpcTalk.sync_run`): `money`, `reputation` (parejas `facción|player`) e
    **ítems al baúl**. Los cambios quedan en el diario (`dN · diálogo: …`).
  - **Campamento**: tecla **`T`** = hablar con la facción del pueblo. Ofrece solo
    las opciones visibles (etiqueta con ids medidos, nunca texto de Kenshi),
    muestra la frase propia del pack y aplica lo elegido; el HUD pinta además la
    reputación con el pueblo.
- **Prueba**: `test_integration` → `_test_world_state`, `_test_dialogue_blocked`
  (opción `1740-gamedata.base` bloqueada con $0 y disponible con $100.000, con la
  condición de dinero leída del dato), `_test_dialogue_effects` (regalo de ítem,
  cobro y cambio de reputación de nodos reales, con el delta calculado del JSON).

### 2.3 Reputación en los encuentros de viaje

- **Antes**: `travel.encounter_for` tiraba 40/30/30 con hash
  `semilla|pueblo|viajes|día`; la reputación se guardaba y no movía nada.
- **Ahora**: `encounter_bands(reputación)` mueve las **bandas** (los dados no
  cambian):

  | reputación con la facción del destino | pelea | buhonero | nada |
  |---|---|---|---|
  | hostil (≤ −25) | **60 %** | 10 % | 30 % |
  | neutral (−24 … 24) | 40 % | 30 % | 30 % |
  | amistosa (≥ +25) | 20 % | **50 %** | 30 % |

  Umbrales y ±20 puntos son **diseño** (§3). El reparto se recorta a 5..90 y
  siempre suma 100. `travel_to` guarda `reputation` y `mood` en `last_travel`
  (sobrevive al guardado) y el diario lo apunta cuando no es neutral. La regla de
  "no dos encuentros seguidos" sigue mandando por encima.
- **Prueba**: `test_integration` → `_test_reputation_bands`,
  `_test_reputation_encounters` (misma semilla y mismo `roll`: neutral pelea ↔
  amistosa buhonero; neutral buhonero ↔ hostil pelea).

### 2.4 Prótesis del origen: de nota del HUD a miembro puesto

- **Antes**: `RunState.prosthetics` se guardaba y el HUD la pintaba "sin efecto
  hasta el carril BP"; **nadie** llamaba a la API del `Fighter`, así que el
  Chatarrero peleaba con el muñón. Además el id del origen
  (`scrap_prosthetic`) **no existe** en `prosthetics.json`, así que ni
  resolviéndolo a mano se podía instalar.
- **Ahora**:
  - `RunLoop.prosthetic_offers(run)` lista las prótesis **pendientes del origen**
    y las del **baúl**, deduplicadas, con `can_attach` y el motivo del rechazo.
  - `RunLoop.prosthetic_id_for(entry)` resuelve el id del origen a la pieza de
    catálogo de su `slot` (puente de código: el id resuelto se pinta en el HUD).
  - `RunLoop.install_prosthetic(run, id)` usa **`Fighter.attach_prosthetic`**
    (vía correcta: el inventario de campaña es el baúl, no el del luchador), y
    solo si tuvo éxito **descuenta la unidad** de la lista del origen o del baúl.
    Reglas que aplica `fighter.gd`, no se reimplementan: solo miembro amputado,
    lado correcto, `engineer` mínimo y una por parte.
  - **Campamento**: tecla **`9`** abre la lista (modo `prosthetic`, `1..N`
    instala, `ESC` vuelve) y el HUD pinta **la prótesis activa por parte con su
    penalización** (`−15 % skills físicas, capacidad ×1.5, fuerza ×0.85,
    velocidad ×0.85`) y, aparte, las pendientes.
  - La instalación **viaja en `combat.prosthetics`** de `GameState` v2: al cargar
    sigue puesta, con capacidad y penalización.
- **Prueba**: `test_integration` → `_test_prosthetics` (éxito, parte sana,
  `engineer` corto, doble instalación, pieza que sale del baúl, penalización en
  `effective_skill` y `move_speed_factor`, HUD y round-trip) y el bloque de
  prótesis de `_test_camp` (tecla `9` y HUD).

## 3. Medido vs. diseño (lo que este carril añade)

| cosa | de dónde sale |
|---|---|
| tiendas del pueblo, vendedores y productos | **medido** (`towns.json`, `SQUAD_TEMPLATE`, `VENDOR_LIST`) |
| precios, margen, categoría, plaza | **medido** (`economy.gd`, `docs/m2-economia.md`) |
| condiciones y efectos del diálogo | **medido** (grafo, enums, refs) |
| reputación guardada y sus umbrales de ánimo | **diseño** (−25 / +25) |
| ±20 puntos de reparto por reputación | **diseño** |
| stock 1..3 por oferta | **diseño** (no hay unidades por ítem en el volcado; el `SQUAD_TEMPLATE` trae `vendor_money` y `refresh_hours`) |
| calidad 25..85 de la mercancía | **diseño** (`docs/m2-economia.md` §2: no hay nivel de mercancía) |
| precio × calidad `0.6 + 0.8·q` | **diseño** (no hay campo que ligue calidad y valor; `m1-armor-grades.md` mide resistencia) |
| `"player"` como facción del jugador | **diseño**: el origen no declara facción y no se inventa una equivalencia medida |
| resolución de `scrap_prosthetic` a `scrap_left_arm` | **puente de código** (`RunLoop.prosthetic_id_for`): el id del origen no está en el catálogo |

## 4. Límites que quedan (y por qué no se tocaron)

- El **stock se rellena al recargar la partida**: no hay reloj de refresco
  (`refresh_hours` está en el dato, pero la partida no modela horas).
- La **tienda no vende instancias con grada** (`katana@ancient/refitted_blade`):
  el producto medido es el tipo, no la grada; el carril de gradas ya sabe
  instanciarlas si algún día el vendedor las declara.
- El **diálogo no persiste el bloqueo** (`DA_LOCK_THIS_DIALOG`): no hay flag en
  `run_v1` y subir el sobre por un flag de conversación no compensa.
- Las **condiciones booleanas de personalidad/etiquetas** (`DC_HAS_TAG`,
  `DC_PERSONALITY_TAG`) no tienen modelo de personalidad: quedan `sin_estado`.
- La **facción del jugador** no existe en el origen: los efectos de relación se
  aplican a pares `facción|player` y se leen como reputación.

## 5. Tests

```bat
:: suite nueva del carril (todavía NO está en game.ps1: hay que añadirla)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_integration.gd
```

Salida: `== INTEGRACIÓN OK (180 checks) ==`.

La suite cubre: tienda con listas medidas (cada producto contrastado contra su
vendedor), stock, precio con calidad, respaldo de la lista corta, buhonero,
bandas de reputación y **mismos dados con distinta reputación**, estado de
mundo, opción bloqueada por condición real, efectos de ítem/dinero/reputación en
el `RunState`, guardado que conserva lo aplicado, **prótesis del origen
instaladas en campaña** (éxito, rechazos, penalización y round-trip) y el
campamento funcionando con `T`, la tienda real y la tecla `9`.

> `test_text_pack.gd` comprueba que **todas** las suites estén en
> `scripts/game.ps1`. Mientras `test_integration.gd` no se añada a esa lista,
> esa suite marca 2 fallos (`51 de 52`, `ninguna suite queda fuera`). El carril
> CE no edita `game.ps1`: la línea a añadir es `test_integration.gd` junto a
> `test_travel.gd`.

## 6. Los siguientes huecos (priorizados, NO implementados)

| # | Hueco | Coste | Valor | Por qué antes que el resto |
|---|---|---|---|---|
| 1 | **Hambre y comida**: los ítems `category: food` solo se venden | M (necesita curva: no hay campo de saciedad en el volcado → diseño) | alto | cierra la economía (comprar comida tiene sentido), la condición `DC_STARVING` y el descanso |
| 2 | **Escuadra por miembro**: `squads.json` da `character_id`, armas y plantillas por miembro | M (instanciar composición en `camp.start_battle`) | alto | hoy los 1..4 rivales son clones; con la composición medida cada facción pelea distinto |
| 3 | **Instancias con grada en la tienda**: la tienda vende el tipo, no `katana@ancient/refitted_blade` | S-M (el producto medido no trae grada: hay que derivarla del pueblo/facción → diseño) | medio | activa `weapon_grades` en el bucle económico (hoy solo se usa al equipar del baúl) |
| 4 | **Persistencia del bloqueo de diálogo y del stock**: `DA_LOCK_THIS_DIALOG` y `refresh_hours` existen y se ignoran | S (dos claves opcionales en `run_v1`) | medio | evita repetir la misma charla/tienda; el sobre admite claves opcionales sin subir versión |
| 5 | **Progresión de `engineer`**: la skill solo se lee al instalar; no sube por usarla | S-M (award de progresión al instalar/reparar) | bajo-medio | cierra el círculo de la progresión con el equipo |

~~Prótesis del origen inertes~~ — **cerrado** (§2.4, tecla `9`).

Fuera de esta lista (a propósito): **mapa 3D** (coste XL, no es integración sino
un carril entero), **IA por paquetes del FCS** (necesita la tabla de enums de
`AI_TASK`, que sigue sin extraer) y **clima/biomas** (sin datos de runtime).
