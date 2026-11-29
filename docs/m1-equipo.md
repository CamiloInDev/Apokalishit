# M1 — equipo: armas y armaduras

> Carril B (datos), 2026-11-29, **v2: base + mods fusionados**. Fuente: la copia
> local de los volcados en `re/kenshi/dumps/` (fuera de git; se regeneran con
> `docs/kenshi-datos.md`). No se copia contenido de Kenshi: solo se reutilizan
> **nombres de registro e identificadores de datos** y valores numéricos medidos.
>
> Este documento es autosuficiente: con él se regeneran los dos JSON sin
> preguntarle nada a nadie.

## 1. Comandos

```bat
:: regenerar los dos JSON desde el volcado (base + mods, fusionado)
python scripts\export_equipment_json.py

:: validarlos (exit 0 = ok, 1 = datos mal, 2 = falta un archivo)
python scripts\validate_equipment.py
```

Salida esperada: `48` armas (36 jugables), `144` armaduras (107 `armour` + 37
`clothing`), un solo aviso (nombre repetido `Halfpants (colored)`), y
`== EQUIPO OK ==` con exit 0.

Salidas: `game/data/weapons.json` y `game/data/armors.json`.

## 2. Qué hay realmente en el volcado (y qué no)

Esto es lo primero que hay que saber, porque varios nombres de fichero mienten:

| Archivo | typecode | Qué es de verdad | ¿Sirve para M1? |
|---|---|---|---|
| `weapons.csv` + `mods/*/weapons.csv` | **2** | `WEAPON`: tipos de arma (19 base + 29 de mods) | **sí** |
| `type_3.csv` + `mods/*/type_3.csv` | **3** | `ARMOUR`: armadura y ropa (94 base + 50 de mods) | **sí** |
| `type_16.csv` (+ mods) | 16 | `LOCATIONAL_DAMAGE`: partes del cuerpo (9) | sí, para la cobertura |
| `type_7.csv` (+ mods) | 7 | `RACE` (20 en base, **54** tras el merge) | sí, para el campo `races` |
| `armour.csv` | **62** | **`BUILDING_FUNCTIONALITY`**: "armour chain", "well"… | **no**: el nombre engaña |
| `characters.csv` | **0** | **`BUILDING`** (`ceiling placement`, `creates player town`) | no |
| `squads.csv` | **1** | **`CHARACTER`** (`assigns bounties`, `armour grade`) | no |
| `constants.csv` | **55** | **`COLOR_DATA`** (`long.color 1/2`) | no (las constantes del juego son `type_27.csv`) |
| `items.csv` | 4 | `ITEM`: consumibles y materiales (35) | no, fuera de M1 |
| `stats.csv` | 25 | `STATS`: plantilla de habilidades de PNJ (24) | no: no es stats de equipo |

- `items.csv` es lo que se coge del suelo (botiquines, barras de acero,
  linternas): tiene `charges`, `quality`, `item function`, **no** `cut`/`blunt`.
  No entra en estos JSON; si M2 necesita economía, se exporta aparte.
- `stats.csv` define las habilidades de un PNJ (katana, sabres, hackers…), no las
  estadísticas de un objeto.
- El equipo de cuerpo está en `type_3.csv`, no en `armour.csv`.
- El mapa `EXPORTS` de `scripts/kenshi_extract.py` ya está corregido (0 →
  `buildings`, 1 → `characters`, 55 → `colors`, 62 → `building_functions`), así
  que la próxima regeneración no repite los alias mentirosos. Los volcados que
  ya existen **no se renombran**.

## 3. Cómo se regenera (algoritmo del exportador)

`scripts/export_equipment_json.py`, sin dependencias:

1. **Carga y fusiona** por `strid`, en este orden fijo:
   `base` → `rebirth` → `Newwworld` → `Dialogue` (base = `dumps/weapons.csv`,
   `dumps/type_3.csv`, …; mods = `dumps/mods/<mod>/<mismo fichero>`).
   Regla de los `.mod` del FCS: **solo se sobrescribe el campo no vacío**; un
   campo vacío no borra nada. Un `strid` que aparece por primera vez en un mod
   es un registro nuevo.
   - Por qué ese orden: `data\mods.cfg` del juego **no lista** estos tres mods
     (es la lista de mods activos del usuario: Nitoryu, European Weapons Pack,
     Drone…), así que no sirve. Se usa el orden de `docs/kenshi-datos.md`; solo
     afecta a **7 armaduras** que dos mods tocan (rebirth y Newwworld, gana
     Newwworld) y a ningún arma.
   - Los registros sin `strid` o sin `name` se descartan y se cuentan en
     `meta.merge.<lista>.skipped` (hoy: 0 y 0).
2. Índice `strid → parte del cuerpo` con `type_16.csv` (base + mods) y resuelve
   `ref.part coverage`. Cada referencia viene como `id|entero1|entero2|…`; **el
   primer entero es el % de cobertura** (el campo declara `shape 100` en el
   esquema del FCS); los otros no se usan (ver §8).
3. Resuelve `ref.races` con `type_7.csv` (base + mods):
   `17-gamedata.quack` → `Human`, `42031-rebirth.mod` → `Deadhive Soldier`…
4. `long.skill category` → `category`: 0-5 y 8 con nombre (§5); 9 o más son
   juegos de ataque de animales/robots y se emiten como `attack_<n>` sin
   inventar semántica.
5. Redondea todo flotante a **3 decimales** (limpia el ruido de float32:
   `1.100000023841858` → `1.1`).
6. `id` = slug del nombre (`Halfpants [sneaky chain]` →
   `halfpants_sneaky_chain`). Si dos registros quedan con el mismo slug, el
   primero por `strid` conserva el id y los siguientes reciben `_2`, `_3`…
   (determinista) y se avisa por pantalla. Hoy pasa una vez:
   `Halfpants (colored)` → `halfpants_colored` (`1273-gamedata.base`) y
   `halfpants_colored_2` (`64492-rebirth.mod`).
7. Ordena por `id` y escribe `{"meta": {…}, "weapons"|"armors": [...]}` con
   `indent=1`, UTF-8 sin BOM, sin escapar acentos (igual que `combat.json`).
8. Si una referencia o un enum no se puede resolver, **no inventa**: emite un
   aviso y marca el valor como `unknown_<n>` / deja el `strid`.

## 4. `weapons.json` — esquema

`meta` lleva `version` (2), `generated_by`, `source`, `merge`, `counts`
(`total`, `playable`, `by_category`, `by_source`), `derived_fields` y `notes`.

| Campo | Tipo | Unidad / valores | Origen en el dump |
|---|---|---|---|
| `id` | str | slug | derivado de `name` |
| `name` | str | — | `name` (tras el merge) |
| `strid` | str | `<n>-<fichero>` | `strid` |
| `category` | str | `katanas` `sabre` `blunt` `heavy` `hackers` `unarmed` `polearm` / `attack_<n>` | `long.skill category` |
| `skill_category` | int | crudo 0-20 | `long.skill category` |
| `playable` | bool | — | derivado: `category` ∈ categorías jugables |
| `damage.cut` | float | multiplicador 0-2 (animales hasta 4) | `float.cut damage multiplier` |
| `damage.blunt` | float | multiplicador 0-2 | `float.blunt damage multiplier` |
| `damage.pierce` | float | multiplicador 0-1.5 | `float.pierce damage multiplier` |
| `reach` | int | **unidades del FCS, sin escala verificada** | `long.length` ("maximum reach") |
| `weight_kg` | float | kg | `float.weight kg` |
| `strength_required` | float | puntos de fuerza | **derivado: 2 × `weight_kg`** (§8) |
| `value` | int | cats | `long.value` |
| `attack_mod` | int | ± puntos de habilidad | `long.attack mod` |
| `defence_mod` | int | ± puntos de habilidad | `long.defence mod` |
| `indoors_mod` | int | ± puntos | `long.indoors mod` (0 en todas) |
| `armour_penetration` | float | 0-1 | `float.armour penetration` (0 en todas las del volcado) |
| `bleed_mult` | float | multiplicador | `float.bleed mult` |
| `min_cut_mult` | float | multiplicador | `float.min cut damage mult` |
| `can_block` | bool | — | `bool.can block` |
| `material` | int | crudo de `WeaponMaterial` (0/1) | `long.material` |
| `material_cost` | int | unidades de material | `long.material cost` |

**No se exporta `string.description`**: es texto de Kenshi y el repo es público.
Las descripciones del juego las escribimos nosotros (pendiente de M1.1).

Conteos (48, de los que **36 jugables**):

| `category` | n | Registros |
|---|---|---|
| `katanas` | 6 | Katana, Nodachi, Ninja Blade, Topper, Wakizashi, Guardless Katana¹ |
| `sabre` | 6 | Ringed Sabre, Horse Chopper, Longsword¹, Holed Sabre, Foreign Sabre, Desert Sabre |
| `blunt` | 6 | Iron Stick¹, Mercenary Club¹, Iron Club, Heavy Jitte, Jitte, Spiked Club |
| `heavy` | 5 | Fragment Axe, Plank, Falling Sun, Exile Plank, Bull Horn Axe |
| `hackers` | 6 | Long Cleaver, Flesh Cleaver, Combat Cleaver, Moon Cleaver, Short-Cleaver, Paladin's Cross |
| `unarmed` | 2 | `FISTS`, `FISTS- robo` (registros de ataque sin arma) |
| `polearm` | 5 | Polearm, Heavy Polearm, Staff, Naginata, Naginata Katana |
| `attack_*` | 12 | `_dog type weapon`, `_elephant type`, `_robot spider type`, `_spider type`, `_spider type small`, `_skimmer`, `_duck type weapon`, `_gorillo`, `_garru`, `_bull type`, `_bull type weak`, `_giraffe type` (no jugables) |

¹ nombre que les pone el mod (rebirth renombra 8 armas, ver §7). `Flat Topper`
pasa a llamarse `Longsword` **y cambia de categoría** (de hackers a sabre), así
que aparece en la fila de sabres.

Rangos: `weight_kg` 1-20, `reach` 16-120, `value` 0-600.

## 5. `armors.json` — esquema

| Campo | Tipo | Unidad / valores | Origen en el dump |
|---|---|---|---|
| `id` | str | slug | derivado de `name` |
| `name` | str | — | `name` (tras el merge) |
| `strid` | str | — | `strid` |
| `kind` | str | `armour` \| `clothing` | derivado: `armour` si cubre alguna parte |
| `slot` | str | `head` `body` `legs` `shirt` `feet` | `long.slot` (enum `AttachSlot`) |
| `slot_raw` | int | 3/5/6/8/9 | `long.slot` |
| `coverage` | dict | `{parte: %}` 0-100, solo las partes que cubre | `ref.part coverage` (→ `type_16.csv`) |
| `coverage_groups` | dict | `head` `chest` `stomach` `arms` `legs` `forelegs`, siempre las 6 | derivado de `coverage` (máximo por zona) |
| `cut_def_bonus` | float | **bonus, no resistencia**; 0.0 salvo 8 registros con 0.1-0.12 | `float.cut def bonus` |
| `blunt_def_bonus` | float | bonus, puede ser negativo (hasta -0.1 en los mods) | `float.blunt def bonus` |
| `pierce_def_mult` | float | multiplicador | `float.pierce def mult` |
| `hardness` | float | — | `float.hardness` (20 salvo grilletes) |
| `armour_class` | str | `cloth` `light` `medium` `heavy` | `long.class` (enum `ArmourClass`) |
| `class_raw` | int | 0-3 | `long.class` |
| `class_label` | str | etiqueta libre del autor, puede ir vacía | `string.class name` |
| `material_type` | str | `cloth` `leather` `chain` `plate` | `long.material type` (enum `MaterialType`) |
| `material_raw` | int | 0-3 | `long.material type` |
| `level_bonus` | int | ± nivel de calidad (0-100) | `long.level bonus` |
| `weight_kg` | float | kg | `float.weight kg` |
| `value` | int | cats | `long.value` |
| `relative_price_mult` | float | multiplicador de precio | `float.relative price mult` |
| `cut_into_stun` | float | 0-1 (parte del cut que pasa a stun) | `float.cut into stun` |
| `athletics_mult` | float | multiplicador | `float.athletics mult` |
| `combat_speed_mult` | float | multiplicador | `float.combat speed mult` |
| `stealth_mult` | float | multiplicador | `float.stealth mult` |
| `combat_skill_bonus` | int | ± puntos de ataque/defensa | `long.combat skill bonus` |
| `is_locked` | bool | grilletes | `bool.is locked` |
| `lock_level` | int | nivel de ganzúa | `long.lock level` |
| `races` | list[str] | nombres de raza; vacío = cualquiera | `ref.races` (→ `type_7.csv`) |
| `stigma` | int | crudo de `CharacterTypeEnum` (0 = ninguno) | `long.stigma` |

**No se exporta `string.description`** (misma razón que en las armas).

Conteos (144): `armour` 107 / `clothing` 37; por slot `head` 44, `body` 41,
`legs` 30, `shirt` 20, `feet` 9; por clase `light` 45, `cloth` 43, `medium` 34,
`heavy` 22. Cobertura: `chest` 48 registros, `head` 46, `stomach` 45,
`right_arm` 40, `left_arm` 34, `right_leg` 25, `left_leg` 21. Rangos:
`weight_kg` 0-30, `value` 0-13000.

`races` deja de estar casi vacío con los mods (11 refs): el casco de hive vale
solo para las 9 razas hive, `Cap`/`Wool Hat` pasan a `Sundemon`, `Hachigane` a
`Human`+`Sundemon`… Los grilletes bloqueados son 3 (`Prisoner Shackles`,
`Faulty Prisoner Shackles`, `Hive Prisoner Shackles`).

Semántica de `slot` (capa donde se lleva), inferida del uso real de los
registros: `head` = sombrero/casco, `body` = armadura o abrigo exterior,
`shirt` = capa interior (camisas, cota de malla), `legs` = pantalón/faldón,
`feet` = botas/sandalias/grilletes.

## 6. Normalizaciones y decisiones

| Decisión | Por qué |
|---|---|
| Merge campo a campo por `strid`, base primero | es como funcionan los `.mod` del FCS: guardan solo lo cambiado |
| Se emiten **todas** las filas con `name` y stats, incluidas las raras | el criterio es "todos los registros con datos suficientes" |
| `damage` anidado en vez de tres campos sueltos | deja claro que son multiplicadores de tipo, no daño absoluto |
| `coverage` por parte + `coverage_groups` agregado | el juego consume la zona (`arms`) y el detalle queda para el cálculo por miembro |
| `kind` derivado de la cobertura | 37 registros no cubren nada: son ropa (camisetas, pantalones, sandalias, grilletes, la plantilla `REFERENCE`) |
| Enums numéricos → texto **conservando el crudo** (`*_raw`) | si un mapeo se demuestra falso, se rehace el JSON sin perder información |
| Categorías ≥ 9 como `attack_<n>` | son juegos de ataque de animales/robots sin enum documentado; mejor el número que un nombre inventado |
| Id repetido → sufijo `_2`, `_3` por orden de `strid` | los mods traen registros distintos con el mismo nombre visible; el id debe ser único y estable |
| Flotantes a 3 decimales | el volcado trae `float32` (`0.10000000149011612`); 3 decimales no pierde nada observable |
| Sin `two_handed` | **el registro `WEAPON` no guarda empuñadura**; la empuñadura es de la *técnica* (`flags.one_handed` en `combat.json`). Se omite en vez de inventarla |
| `strength_required` derivado | ver §8; es el único campo pedido que no existe en el volcado |
| Sin `string.description` | es texto de Kenshi; el repo es público y solo se reutilizan nombres e identificadores de datos. Las descripciones propias quedan para M1.1 |

Mapeos de enum usados (inferidos; ver §8 para la evidencia):

```
long.skill category (WeaponCategory)   long.slot (AttachSlot)   long.class (ArmourClass)   long.material type (MaterialType)
0 katanas    4 hackers                  3 head                   0 cloth                    0 cloth
1 sabre      5 unarmed                  5 body                   1 light                    1 leather
2 blunt      8 polearm                  6 legs                   2 medium                   2 chain
3 heavy      9+ attack_<n>              8 shirt                  3 heavy                    3 plate
                                        9 feet
```

## 7. Qué trajo el merge (base → base + mods)

| | v1 (solo base) | v2 (base + mods) |
|---|---|---|
| armas | 19 | **48** (19 base + 28 rebirth + 1 Dialogue) |
| armas jugables | 15 | **36** |
| armaduras | 94 | **144** (94 base + 50 rebirth) |
| ropa (`kind=clothing`) | 25 | **37** |
| razas resueltas en `races` | 1 (`Human`) | **11** |

- **Por fuente** (`by_source`, quién introduce el registro): armas
  `base` 19 / `rebirth` 28 / `Newwworld` 0 / `Dialogue` 1; armaduras
  `base` 94 / `rebirth` 50 / `Newwworld` 0 / `Dialogue` 0.
  Newwworld y Dialogue no añaden registros nuevos de equipo, pero **sí parchean**:
  `meta.merge.armors.patched_by_source` = rebirth 81, Newwworld 30, Dialogue 2
  (106 registros tocados, 7 de ellos por dos mods). Armas: rebirth 19,
  Dialogue 1 (20 tocadas).
- **29 armas nuevas** (todas reales salvo los 12 `attack_*`): Exile Plank,
  Bull Horn Axe, Holed Sabre, Foreign Sabre, Desert Sabre, Heavy Jitte, Jitte,
  Spiked Club, Combat Cleaver, Moon Cleaver, Short-Cleaver, Paladin's Cross,
  Falling Sun, Polearm, Heavy Polearm, Staff, Naginata, Naginata Katana,
  `FISTS`, `FISTS- robo`…
- **50 armaduras nuevas**: las variantes Samurai/Ancient Samurai, Crab (casco,
  peto, pantalón, botas), Hive (camisas y chaleco), Empire Samurai, Dyed…,
  `Human Skin`, `Skeleton Mask`, `Sandogasa`, etc.
- **Renombrados por los mods** — armas (8): `Heavy Iron Club` → `Mercenary Club`,
  `Iron Club` → `Iron Stick`, `Slim Katana` → `Guardless Katana`,
  `Flat Topper` → `Longsword`, y los 4 `* type` de animales pasan a `_…`.
  Armaduras (5): `Mask 1/2/3` → `Fog Mask`/`Swamp Ninja Mask`/`Mask Type III`,
  `Police Armour` → `Plate Jacket`, `Ninja Zukin` → `Ninja Mask`.
- **Nombre visible repetido**: `Halfpants (colored)` existe en base
  (`1273-gamedata.base`) y en rebirth (`64492-rebirth.mod`); se distinguen por
  `id` (`halfpants_colored`, `halfpants_colored_2`) y el validador lo avisa.
- **Corrección de la v1**: el mapeo de categorías estaba mal por leer solo el
  base. `8` **no** era "attack_giraffe" sino **`polearm`** (Polearm, Staff,
  Naginata, Heavy Polearm, Naginata Katana están en 8) y `5` es **`unarmed`**
  (`FISTS`). El registro `giraffe type` estaba en 8 de casualidad y el mod lo
  recategoriza a 20. Ver §8.

## 8. Limitaciones (importante para la fórmula de daño)

1. **La resistencia real de la armadura no está en el volcado.** `cut def bonus`
   y `blunt def bonus` son *bonus adicionales* ("stats are generated by class and
   material enums" — descripción oficial del campo en el esquema del FCS). El
   motor calcula la resistencia a partir de `armour_class` × `material_type`
   (y del nivel de calidad 0-100) con una tabla que **no está en ningún CSV**.
   En el base `cut_def_bonus` era 0.0 en los 94 registros; con los mods solo 8
   pasan a 0.1-0.12, y 3 tienen `blunt_def_bonus` negativo. Nada de eso es la
   resistencia final.
2. **No hay stats por calidad.** La calidad (Rusted Junk → Edgewalkers) se genera
   al fabricar: `type_51.csv` (+ mods, 10 fabricantes) × `type_50.csv` (modelos
   con nivel 0-80). `weapons.json` guarda **el tipo base**; la variante de
   calidad no está aplicada.
3. **`reach` no tiene escala.** `long.length` es "maximum reach" en unidades del
   FCS (wakizashi 16, katana 21, hacha de fragmentos 32, elefante 120). Sirve
   para ordenar alcances, no como metros; falta calibrar contra el `.mesh` o el
   binario antes de usarlo en distancias.
4. **`long.material` de las armas es ambiguo**: 0 en la mayoría (probablemente
   `WeaponMaterial.Metal`) y 1 en clubs y ataques de animales. Se guarda el
   entero crudo; no se le pone nombre.
5. **Enteros de `ref.part coverage` sin interpretar** salvo el primero (el %).
   Casi siempre el segundo es 100, a veces 0 (`Armoured Face Plates`); no se usan.
6. **Registros raros incluidos a propósito**: `REFERENCE` (plantilla del editor),
   grilletes (`is_locked`), armaduras de cuerpo no humano (`ARMOUR shek`,
   `Armour Beakthing`), las mallas de pelo `Haircut2{1,2,3}_attachment`, los
   `FISTS` (registros de ataque sin arma, `strid` que no es de fichero), la copia
   `Black Rag Shirt copy` del mod y los 12 `_…` (internos del editor: los mods
   marcan con guion bajo lo que está oculto). No borrarlos en el exportador: son
   datos del juego y filtran por campo.
7. **`class_label` es texto libre del autor** y a veces contradice a
   `armour_class` (`Chainmail` es `light` con etiqueta "Lightweight class",
   `Armour Beakthing` es `medium` con etiqueta "Heavy"). Para reglas, usar
   `armour_class`.
8. **`stigma`** (asociación a un tipo de personaje: 1 policía, 6 esclavo,
   7 asesino, 8 bandido) se guarda crudo; su semántica exacta no está
   documentada en el FCS.
9. **El merge depende de los tres mods volcados** (`rebirth`, `Newwworld`,
   `Dialogue`). Si mañana se vuelcan más mods, añadirlos a `SOURCES` en el
   exportador: el resultado cambia (más registros y más parches).
10. **Nada de esto está en git desde el volcado**: los CSV viven en
    `re/kenshi/dumps/` (ignorado). Los JSON sí se versionan porque son la
    interfaz con Godot.

Evidencia de los mapeos de enum (por si hay que defenderla):

- `skill category`: `Iron Stick`/`Mercenary Club`/`Jitte` = 2 (*blunt*),
  `Fragment Axe`/`Plank`/`Falling Sun`/`Bull Horn Axe` = 3 (*heavy*),
  los cleavers y `Paladin's Cross` = 4 (*hackers*), `FISTS`/`FISTS- robo` = 5
  (*unarmed*), `Polearm`/`Staff`/`Naginata`/`Heavy Polearm`/`Naginata Katana` = 8
  (*polearm*), katanas y sables por nombre. Los 12 `_…` de animales/robots caen
  en 9, 10, 12, 13, 15, 16, 17 y 20, **todas con `can_block=0`** (la firma de
  "no es un arma empuñable").
- `slot`: los 44 registros de slot 3 son sombreros/cascos; 9 son botas,
  sandalias y grilletes; 30 faldones y pantalones; 20 camisas y cotas de malla;
  41 armaduras y abrigos.
- `class`: 0 = ropa (camisetas, pantalones), 3 = todo lo pesado (placas
  samurái, `Tin Can`, grilletes); `fcs.def` da `ArmourClass.GEAR_CLOTH` como
  valor por defecto.
- `material type`: `White Vest`/`Rag Shirt` = 0 (tela), `Leather Shirt` = 1,
  `Chainmail`/`Chain Shirt` = 2, `Flared Helmet`/`Mercenary Plate` = 3.
- **`strength_required` = 2 × `weight_kg`**: regla comunitaria de Kenshi. Encaja
  con las constantes globales de `type_27.csv` (`long.weight strength diff 1x`
  = 20, `float.weight strength diff max` = 1.0, `float.encumbrance base` = 15)
  pero **no está verificada en el binario**. Está aislada en
  `STRENGTH_PER_KG` (exportador) y el validador comprueba que se cumple, así que
  corregirla es cambiar una constante y regenerar.

## 9. `scripts/validate_equipment.py`

Solo librería estándar. Comprueba:

- JSON legible (rechaza `NaN`/`Infinity`) y forma `{"meta":…, lista}`;
  `meta.counts.total` == número de registros.
- Campos obligatorios y tipos de las tablas de §4 y §5.
- `id` único y en formato slug (**error**); `name` vacío es error y `name`
  repetido solo **aviso** (los mods traen nombres repetidos legítimos).
- Ningún valor no finito en todo el árbol (incluye `1e400`, que Python lee
  como `inf`).
- `coverage_groups` == máximo por zona de `coverage`; `kind` coherente con
  `coverage`; `slot`, `armour_class`, `material_type` en el catálogo;
  `coverage` en 0-100; `cut_def_bonus`/`blunt_def_bonus` en **-1..1** (los mods
  usan negativos) y `cut_into_stun` en 0-1.
- En armas: `category` conocida (7 jugables, `attack_<n>` o `unknown_<n>`),
  `playable` coherente, `reach` > 0, `strength_required` == 2 × `weight_kg`,
  daño dentro de rango (techo 3 para armas y 10 para ataques de animales).
- Cruce opcional con `combat.json`: cada categoría jugable debe tener técnicas.
- Imprime conteos por categoría/slot/clase y sale 1 si hay errores (2 si falta
  un archivo).

Casos negativos probados (todos salen != 0): id duplicado, campo obligatorio
faltante, `NaN` en el JSON, `coverage_groups` incoherente, `kind` que contradice
`coverage`, categoría desconocida, `meta.counts.total` desfasado y lista vacía.

## 10. Para la fórmula de daño (siguiente paso, M1)

Ya está en JSON lo que el volcado da: multiplicadores `cut`/`blunt`/`pierce`,
`armour_penetration`, `bleed_mult`, `min_cut_mult`, clase+material de la
armadura, `cut_into_stun`, cobertura por parte y `affects skills` por parte
(0.6 cabeza, 1.0 brazo derecho, 0.25 izquierdo — registros `LOCATIONAL_DAMAGE`
de `gamedata.quack`, todavía sin exportar).

Falta, y no sale de los CSV:

1. **Tabla clase × material → resistencia cut/blunt** (y cómo entra el nivel de
   calidad 0-100). Es una tabla del motor → **Ghidra** (`ARMOUR`/`Damage` en
   `kenshi_x64.exe`) o caja negra.
2. **Constantes del daño**: `type_27.csv` ya las tiene y se pueden usar tal cual
   (`cut damage 1`=20 … `99`=100, `damage multiplier`=0.75,
   `damage resistance max`=0.5/`min`=-0.5, `blunt damage` 20→100).
3. **Escala de `reach`** en metros, para pasar de "21" a distancia de golpe.
4. **Del carril A**: nada bloqueante. Cuando la arena necesite empuñar el arma
   correcta, basta leer `weapons.json` por `category`; si el `BoneClip` va a
   distinguir 1 o 2 manos, el dato está en `combat.json`
   (`flags.one_handed`), no aquí.
