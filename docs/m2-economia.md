# M2 — economía: ítems, vendedores, botín y precio

> Carril **AB** (2026-11-29). Fuente: copia local del volcado en
> `re/kenshi/dumps/` (fuera de git; se regenera con `docs/kenshi-datos.md`).
> **No se copia contenido de Kenshi**: solo nombres de campo, ids y valores
> numéricos. Las descripciones del esquema local se leen para clasificar y
> **no** se transcriben.
>
> Con este documento se regeneran `economy.json` y el modelo, y queda claro
> **qué está medido y qué es hipótesis**.

## 1. Comandos

```bat
:: regenerar el JSON desde el volcado (base + mods, fusión campo a campo)
python scripts\export_economy.py

:: validar campos, ids, rangos, refs y counts (0 = ok, 1 = datos mal, 2 = falta archivo)
python scripts\validate_economy.py

:: invariantes del modelo en Godot (headless; suite propia, NO va en game.ps1)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_economy.gd
```

Salida esperada:

| comando | resultado |
|---|---|
| exportador | `items 541 · vendors 159 · shops 327 · loot_groups 21 · towns 7` |
| validador | `== ECONOMIA OK == (10 negativos, 0 errores)`, exit 0 |
| test Godot | `113 checks`, `== ECONOMIA OK ==`, exit 0 |

Salidas: `game/data/economy.json` (≈740 KB) y `game/scripts/economy.gd`.

## 2. Qué hay realmente en el volcado

| Fichero | tc | Tipo FCS | Filas (base + mods) | Tras merge | Se usa para |
|---|---|---|---|---|---|
| `items.csv` | **4** | `ITEM` | 35 + 232 + 19 + 130 = **416** | **314** | valor, peso, flags, ingredientes |
| `type_46.csv` | **46** | `CONTAINER` | 13 + 15 = **28** | **19** | mochilas (valor) |
| `type_86.csv` | **86** | `NEST_ITEM` | 13 + 4 + 3 = **20** | **16** | huevos / basura de nido (valor) |
| `type_49.csv` | **49** | `VENDOR_LIST` | 29 + 139 + 19 = **187** | **159** | qué vende cada tendero |
| `type_52.csv` | **52** | `SQUAD_TEMPLATE` | 112 + 831 + 38 + 185 = **1166** | **327 con vendedores** | tienda: `buy mult`, refresco |
| `type_83.csv` | **83** | `ITEM_PLACEMENT_GROUP` | 12 + 15 + 3 = **30** | **21** | botín de contenedores |
| `type_13.csv` | **13** | `TOWN` | 39 + 348 + 24 + 25 = **436** | **7 con `trade prices`** | precio local por ítem |
| `type_27.csv` | **27** | `CONSTANTS` | 1 + 1 + 1 = **3** | **1** | multiplicadores de precio |
| `weapons.csv` / `type_51.csv` | 2 / **51** | `WEAPON` / `WEAPON_MANUFACTURER` | ya fusionados | 48 / 10 | valor base y `price_mod` |
| `type_3.csv` | **3** | `ARMOUR` | ya fusionado | 144 | valor y `relative price mult` |

Los tipos de equipo **no se vuelven a fusionar aquí**: se leen
`weapons.json`, `armors.json` y `weapon_grades.json` (ya validados por sus
carriles) para reutilizar sus ids y su `value`.

### Qué NO se encuentra (y por eso no está)

- **No existe un tipo `TRADER`.** El tendero es un `SQUAD_TEMPLATE` (tc 52) que
  referencia una `VENDOR_LIST` (tc 49); el precio no vive en el PNJ.
- `type_45.csv` es `MATERIAL_SPECS_COLLECTION` (materiales de edificio) y
  `type_47.csv` es `MATERIAL_SPECS_CLOTHING` (pintura/texturas): **cero**
  economía. Se inspeccionaron y se descartaron.
- **`vendor money` = 0 en los 112 `SQUAD_TEMPLATE` del volcado base.** Solo
  algunos mods lo llenan (p. ej. `bank` 15.000–30.000). La caja del tendero no
  se puede modelar con el volcado.
- **`money item prob/min/max` = 0** en las 29 `VENDOR_LIST` base; los mods lo
  llenan y a veces en **porcentaje** (60, 100), no en 0..1: el exportador lo
  normaliza y lo anota.
- **`ref.trade prices` solo lo trae 1 pueblo base** (Stone Camp II) y el mod
  rebirth lo replica en 6. Es la única prueba de ajuste de precio por plaza.
- `ITEMS_CULTURE` (que trae `trade prices` e `illegal goods` globales) **no
  viene en los volcados**.
- `CROSSBOW`, `LIMB_REPLACEMENT` y `MAP_ITEM` no se exportan: 243 refs de
  vendedores quedan sin resolver (`meta.counts.refs_unresolved`) y se cuentan,
  no se inventan.
- El **nivel/calidad de la mercancía** de cada tienda no tiene campo medido.

## 3. Esquema de `economy.json`

```text
meta                  fuentes, merge, counts, derived_fields, missing_fields, notas
constants             multiplicadores de precio de type_27 (BASE, sin mods)
constants_merged      los mismos tras aplicar los mods + `changed_by_mods`
items[]               id, name, strid, kind, category, function, base_value,
                      weight_kg, slot, stackable, trade_item, food_crop,
                      artifact, profitability, charges, ingredients[], source,
                      patched_by, ingredient_value   (+ relative_price_mult en equipo)
vendors[]             id, name, strid, items_count, money_item{}, products[],
                      unresolved{}, shop_ids[], source, patched_by
shops[]               id, name, strid, vendors[], is_trader, buy_mult,
                      vendor_money, fill_total, refresh_hours, buys_stolen,
                      buys_illegal, source, patched_by
loot_groups[]         id, name, strid, respawn_min_hours, respawn_max_hours,
                      products[], unresolved[], source, patched_by
town_trade_prices[]   id, name, strid, trade_prices[{item, pct}], source
loot_tiers[]          id (low/mid/high), min_value, max_value, pool
```

`items` mezcla las cinco fuentes con **un solo espacio de ids** (slug del
nombre, sufijo `_2`, `_3`… si colisiona): 541 entradas =
`item 314 · weapon 48 · armour 144 · container 19 · nest 16`.
`391` tienen `base_value > 0`; por categoría destacan `document 139` (libros y
notas del mod Dialogue), `material 100`, `armour 107`, `clothing 37`.

Cada producto de vendedor o de botín lleva `{id, kind, chance, val1, val2}`.
`kind` puede ser `item`, `weapon`, `armour`, `container`, `manufacturer`,
`armour_blueprint`, `research`, `map`, `crossbow` o `robotics`. Solo los cuatro
primeros se pueden resolver hoy; el resto se cuenta en `unresolved`.

## 4. Fórmula del precio

```text
mv    = base_value × cat_mult × global_price_mult
        × (trade_item ? trade_price_mult : 1)
        × (town_pct / 100)                       # solo si se pasa town_id

j     = jitter(id) × trade_profit_margins        # jitter ∈ [-1, 1)
buy   = round(mv × (1 + j) × (1 − 0.15·rel))
sell  = clamp(round(mv × (1 − j) × sell_factor
                    × (1 + 0.15·rel) × buy_mult), 0, buy)

sell_factor = 1.0                  si trade_item      (precio completo)
            = 1 − margins/2        si no-trade        (spread del mercader)
            = loot_price_mult      si loot y no es arma/armadura (0.15)
            = loot_price_mult_gear si loot y es arma/armadura   (0.15)
            = loot_price_mult_player_* si loot + crafted
```

`cat_mult` (medido en `type_27`, base):

| categoría | constante | valor |
|---|---|---|
| `food crop` | `food price mult` | **2.0** |
| arma | `sword price mult` | **1.1** |
| armadura | `armor price mult` | **1.6** |
| ropa | `clothing price mult` | **1.0** |
| plano (`item function` 11) | `blueprint price mult` | **1.5** |
| resto | — | 1.0 |

`trade_item` es el flag del FCS: *"si es true el jugador siempre puede venderlo
a precio completo"*. Por eso un bien de comercio no lleva el recorte de botín.

### Medido vs hipótesis

| pieza | estado | de dónde sale |
|---|---|---|
| `base_value` | **medido** | `long.value` / `value` del registro |
| `global/trade/categoría/loot price mult` | **medido** | `type_27` base |
| rango de variación ±`trade_profit_margins` | **medido** | esquema: *"0.5 significa precios del 50 % al 150 %"* |
| `ref.trade prices` (porcentaje por ítem y plaza) | **medido** | `TOWN` (1 pueblo base + 6 del mod) |
| `buy mult` de la tienda | **medido** | `SQUAD_TEMPLATE` (policía 0.25, ladrones 0.5) |
| reparto del margen compra/venta (`1±j`) | **hipótesis** | el rango está medido; que sea el spread, no |
| `jitter` estable por id | **hipótesis** | en Kenshi depende de la plaza; tabla incompleta |
| relación de facción ±15 % a ±100 | **hipótesis** | sin constante en el FCS |
| spread del mercader en no-trade (`−margins/2`) | **hipótesis** | el esquema no lo dice |
| cortes de botín 250 / 1000 | **elegidos por el carril** | los pools salen de los datos |
| impuestos / tasas | **no existen** | no hay campo en el FCS: no se modelan |
| valor por ingredientes | **hipótesis NO reproducida** | ver abajo |

`economy.gd` devuelve en cada precio `verified{}` y `unverified[]`, así que el
juego puede pintar el precio como dato o como aproximación.

### El valor por ingredientes no cuadra

El esquema dice que, si un ítem tiene `ingredients`, el precio se calcula desde
ellos y se le suma `profitability`. Con los números del volcado **no se
reproduce**:

| ítem | `base_value` | ingredientes × (1+prof) |
|---|---|---|
| Steel bars | 100 | 1.200 |
| Hemp | 50 | 37,5 |
| Chainmail Sheets | 1.000 | 400 |
| Advanced First Aid Kit | 1.000 | 1.100 |

Por eso el precio usa `base_value` y `ingredient_value` se exporta solo como
dato comparable (los tests comprueban el desvío).

### Ejemplos (base, sin mods)

| consulta | compra | venta | por qué |
|---|---|---|---|
| `price("steel_bars")` | 96 | 96 | 100 × (1 − 0.039); trade item |
| `price("water")` | 101 | 99 | 50 × food 2.0 = 100; jitter +0.009 |
| `price("bread")` | 249 | 249 | 300; no es food crop, no lleva ×2 |
| `price("bread", 0, true, {"town_id": "stone_camp"})` | 274 | 274 | 249 × 110 % local |
| `price("katana")` | 635 | 419 | 500 × 1.1 = 550; jitter +0.154; venta −10 % |
| `price("katana", -100)` | 730 | 356 | enemigo: +15 % compra, −15 % venta |
| `price("steel_bars", 0, false, {"loot": true})` | — | 16 | 0.15 de botín |
| `price("steel_bars", 0, false, {"buy_mult": 0.25})` | — | 26 | precio de policía / fence |

## 5. Vendedores, tiendas y botín

- **159 listas de vendedores** (29 base + 130 de mods). Las grandes:
  `all_trade_goods` (60 productos, `items count` 100), `trade_goods`,
  `item_vendor_adv`, `bar`. Cada una trae `items_count`, que es cuántos ítems
  saca el motor de la lista (40 / 80 / 100 según la lista).
- **327 tiendas** (`SQUAD_TEMPLATE` con `ref.vendors`), con `buy_mult`,
  `refresh_hours` (24 h normal; 99999 = nunca) y `fill_total`.
  La policía y el gremio de ladrones pagan menos (`buy mult` 0.25 y 0.5).
- **21 grupos de botín**: `general_items`, `food`, `general_weapons`,
  `general_armor`, `food_ingridients`, `writings`, `slaver_loot_store`…
  Guardan `respawn_min/max` (24–48 h) y los productos con su `chance`.
- **Botín por nivel** (`loot_for(tier, seed)`): se agregan los grupos medidos y
  se parte por valor — `low 1..250` (230 ítems), `mid 251..1000` (82),
  `high 1001..120000` (50). El RNG es propio (mulberry32) y el reparto es
  ponderado por `chance` (0 cuenta como 1). Misma semilla, mismo botín.

### 5.1 Botín al caer en la arena (carril AK) y recogida (carril AQ)

El modelo ya **suelta botín en la arena**: cuando un rival cae (KO o muerte) se
tira `Economy.loot_for(tier, seed)` una sola vez. No hay tirada por golpe: lo
que cae se anota en la ronda y **se recoge en el inventario de P1** (carril AQ,
automático al caer; `G` para lo pendiente).

```text
al caer el objetivo (arena_model._target_down → _roll_loot)
  tier     = LOOT_TIER_BY_ROLE[rol de la escuadra]   # hipótesis, ver abajo
  seed     = 202 + índice_del_miembro·17 + ronda·101
  drops    = Economy.loot_for(tier, seed)            # 1..3 tipos, qty 1..3
  unit.looted = true                                 # una tirada por caída
  P1.pick_up(drops)                                  # + curva de recogida (abajo)
```

| rol de escuadra | nivel | por qué |
|---|---|---|
| `default`, `residents`, `bar` | `low` | población y guarnición normal |
| `roaming` | `mid` | patrulla que vive del camino |
| `special` | `high` | élite / objetivo especial |
| otro / vacío | `low` | fallback, marcado (`loot_tier_source = fallback`) |

**Qué está medido y qué no.** Los **niveles y sus pools** salen de
`loot_groups`/`loot_tiers` (medidos, §5). La **asignación rol → nivel es
hipótesis de demo**: el FCS no trae ningún campo que ligue facción o rol a un
nivel de botín, y `SQUAD_TEMPLATE` no guarda un `loot group`. Se elige por el
rol para que la escuadra de la demo (`berserkers`/`default`) caiga en `low`;
cambiarla es tocar `LOOT_TIER_BY_ROLE` en `arena_model.gd`.

**Repetición.** La semilla depende del **miembro** y de la **ronda**; la ronda
avanza en cada `reset`, así que el mismo enemigo vuelve a la vida con otro
botín. `loot_log` se vacía en el reset (el libro de la ronda), pero el
**inventario de P1 no se vacía**: lo recogido es suyo y sobrevive a las rondas.
Dos arenas con la misma ronda y el mismo miembro dan el mismo botín.

**HUD.** Una línea con el botín de la ronda y otra con el inventario:

```text
P1 inv: mercenary_leather_armour×2  (10.0 kg)
botin (low): mercenary_leather_armour×2 (P2-1) · meat×1 (P2-2)
```

y la línea de la caída añade `botin: <ids>` y `recogido: <ids>`. El valor
(`value`, `price`) se calcula y se muestra, pero **no se ingresa**: no hay caja
(`vendor money` no está en el volcado, §8).

**Recogida (carril AQ).** `Fighter.pick_up(drop)` suma `id -> cantidad` (acepta
`{id, qty}`, `{item_id, qty}` y listas), rechaza ids desconocidos y cantidades
inválidas sin romper, y `inventory_text()`/`inventory_weight()` dan la línea del
HUD. `equip_from_inventory(id)` equipa un arma o armadura recogida (cambia lo
anterior al inventario y conserva `id@calidad`). La arena lo hace **automático**
al caer (`auto_pickup = true`); `G` (`pick_up`) repite la recogida y es
idempotente. El botín de la demo (`low`, semilla 202) da
`mercenary_leather_armour×2` (10 kg) y en otras rondas piezas como
`karuta_zukin`, ya equipables. Detalle y límites: `docs/m2-combate.md` §1.10.

**Límites (a propósito).**

- **Sin peso máximo ni penalización:** el peso se calcula (kg del catálogo) y se
  pinta, pero no limita la carga (`encumbrance` no está en el volcado).
- **Sin caja de tendero:** no hay monedas, ni `vendor money`, ni refresco; el
  botín no se vende (el precio se puede calcular con `Economy.price`).
- **Sin tirada por golpe:** solo al caer; un golpe que deja vivo no suelta nada.
- **Una vez por caída:** `unit.looted` lo impide aunque se llame dos veces.
- **Sin grupos por facción:** el `loot group` de un `ITEM_PLACEMENT_GROUP`
  concreto no se elige; se usa el pool del nivel.
- **Sin contenedores ni objetos del mundo:** los drops pasan del libro de la
  ronda al inventario en un paso (no hay cuerpo que abrir ni suelo).
- **Calidad/grada del botín:** los drops son ids pelados; una armadura recogida
  se equipa como catálogo (grado 100). El sorteo al fabricar/saquear no está
  localizado.

Suites: `game/scripts/test_arena_loot.gd` (68 checks, suite 20) y
`game/scripts/test_inventory.gd` (155 checks, suite 25) de `re game -Test`.

### 5.2 Tratamientos: los items que curan (carril AM)

La economía ya tenía los items médicos en `economy.json`, pero nadie los
consumía. Ahora `Fighter.apply_treatment(item_id, part)` (§1.8 de
`docs/m2-combate.md`) los usa **sin gastar inventario y sin mutarlos** (desde el
carril AQ hay inventario, pero el tratamiento no lo descuenta): lee `function`
y `charges` del catálogo y devuelve lo que costaría.

| item id | `function` | `charges` | `base_value` | tratamiento |
|---|---|---|---|---|
| `basic_first_aid_kit` | 1 | 150 | 200 | **venda** (decisión de demo, ver abajo) |
| `standard_first_aid_kit` | 1 | 400 | 500 | botiquín |
| `advanced_first_aid_kit` | 1 | 1.000 | 1.000 | botiquín |
| `splint_kit` | 2 | 100 | 600 | **no modelado** (falta fractura) |
| `advanced_splint_kit` | 2 | 100 | 1.500 | **no modelado** |
| `medical_supplies` | 0 | 1 | 200 | material, no cura |

`item function` es un enum del `ITEM` (no del FCS de economía):
`1` botiquín, `2` entablillado, `3` comida, `8` drogas, `11` planos,
`12` robótica, `13` documento. `medical_supplies` es un **material de
fabricación**: no cura por sí solo.

El gasto sale de dos constantes medidas de `type_27`, no del precio:
`medkit drain 1` **20.0** y `medkit drain 99` **0.5** cargos por pase,
interpoladas por la skill `medic` (1..99); `heal rate mult` **0.25** decide
cuánto cura un pase (`part_max × 0.25`). `constants.json` v4 no las exporta
todavía: `fighter.gd` las lleva con su campo de origen.

**Qué falta (marcado, no inventado):**

- **No existe item «venda»** en el `items.csv` base: el modelo usa el botiquín
  básico como venda. Si se quiere una venda real hace falta un item propio (o
  un campo de tipo de uso).
- **`splint_kit` / `advanced_splint_kit`** existen y se venden, pero no hay
  modelo de fractura (`collapse part` es derribo, no fractura): se rechazan con
  error claro.
- **Inventario sin consumo y sin caja:** desde el carril AQ hay inventario
  (`docs/m2-combate.md` §1.10), pero `apply_treatment` **no descuenta** `charges`
  ni consume `medical_supplies`, y no hay precio de compra/venta del
  tratamiento. El resultado informa de `charges` y `charges_available`.
- **Sin skill/tiempo:** el motor cura por tiempo (`medic speed mult` 3.0,
  `resting heal rate mult` 2.0) y da XP (`XP rate medic 1/99`, 15/150). Aquí un
  pase es instantáneo y la skill solo abarata cargos.
- **Sin `vendor money`:** los botiquines se pueden comprar/vender con
  `Economy.price` (son `trade_item`), pero la caja del tendero sigue sin
  volcado (§8).

Suite: `game/scripts/test_treatment.gd` (121 checks, suite 23 de
`re game -Test`), que además comprueba que el catálogo **no se muta**.

## 6. Qué falta de Ghidra

1. **Cómo se combinan** los multiplicadores de `type_27` (¿se multiplican entre
   sí? ¿el de categoría pisa al global?). Aquí se multiplican.
2. **Cuándo se tira** `trade profit margins`: por ítem, por ciudad, por tienda
   o al abrir el comercio. Aquí es estable por id.
3. **Qué toca `buy mult`** exactamente (¿venta del jugador? ¿compra? ¿ambas?) y
   cómo interactúan `buys stolen` / `buys illegal` con el precio.
4. **Reparto compra/venta**: si el motor usa un spread fijo, `margins` o el
   `profitability` del ítem.
5. **Valor por ingredientes**: la fórmula del esquema no reproduce `value`; hay
   que ver el cálculo real.
6. **Dónde entra `quality`** y el nivel de la mercancía de cada tienda.
7. **Relación de facción / reputación**: no hay constante en el FCS; el ±15 %
   es una aproximación declarada.
8. **`vendor money` real**: por qué el volcado base lo deja a 0 y de dónde sale
   la caja del tendero en ejecución.
9. **`ITEMS_CULTURE`**: la tabla global de `trade prices` e `illegal goods` no
   está en el volcado; sin ella no se puede cerrar el ajuste por cultura.

## 7. Tests y verificación

`game/scripts/test_economy.gd` (113 checks, fuera de `game.ps1`):

- cargan las tablas y los conteos de `meta.counts` cuadran;
- ids únicos y toda ref de ítem/arma/armadura/ingrediente resuelve;
- **ningún precio ≤ 0** con valor > 0 y **compra ≥ venta** en los 391 ítems;
- la relación sube/baja la compra y mejora la venta, con recorte a ±100;
- `food crop` ×2 solo en `water`, no en `bread`; `sword` ×1.1 en la katana;
- venta de botín 0.15 y `buy mult` 0.25 de la policía;
- `ref.trade prices` aplica el 110 % de Stone Camp (bread 249 → 274);
- `vendor_items` no inventa (desconocido → `[]`) y no viene vacío en los reales;
- botín determinista por semilla, bandas de valor respetadas y estable entre 12
  semillas (≥ 3 resultados distintos);
- ids desconocidos → `{}` / `[]` sin reventar (aviso, no error).

`scripts/validate_economy.py` comprueba forma, tipos, campos desconocidos,
ids, rangos, refs cruzadas, `counts` y bandas de botín, y ejecuta **10 casos
negativos** (id repetido, valor negativo, flag no booleana, margen fuera de
rango, producto colgando, counts descuadrados, tienda → vendor inexistente,
hueco entre tiers, campo desconocido, ingrediente inexistente). Si alguno pasa
la validación, sale con 1.

El consumo de los items médicos lo prueba `game/scripts/test_treatment.gd`
(121 checks, **sí** va en `re game -Test`, suite 23): usa `charges` y
`function` del catálogo y comprueba que no se muta (§5.2).

El inventario y la recogida del botín los prueba `game/scripts/test_inventory.gd`
(155 checks, **sí** va en `re game -Test`, suite 25): `pick_up` y sus rechazos,
texto/peso, `equip_from_inventory` con ids pelados y `id@calidad`,
`serialize`/`load_state`, que el combate no cambia y que la arena recoge el
botín (automático y `G`) sin duplicar y sin perderlo en el reset (§5.1).

## 8. Límites conocidos

- **Sin caja de tendero** (`vendor money` vacío): no hay economía de escasez.
- **El inventario no vende ni limita carga:** el botín se recoge y se equipa
  (§5.1, `docs/m2-combate.md` §1.10), pero no hay tienda, ni precio aplicado al
  inventario, ni peso máximo. El valor del botín se calcula y se muestra.
- **243 refs sin resolver** a `research` (132), `map` (50), `robotics` (41) y
  `crossbow` (20): esos catálogos no se exportan todavía.
- **Precio no es balance**: cada factor sale de arriba o va marcado. Si se
  quiere un precio de juego, se ajusta el `consts` de `price()`, no los datos.
- Los globales usan el FCS **base**: el mod rebirth reescribe 9 de los 14
  campos de precio (comida 2.0 → 0.5, espada 1.1 → 0.4…). Los valores con mods
  están en `constants_merged` para que el desvío sea visible.
