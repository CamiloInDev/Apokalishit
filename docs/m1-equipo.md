# M1 — equipo: armas y armaduras

> Generado por el **carril B** (datos) el 2026-11-29. Fuente: la copia local de
> los volcados en `re/kenshi/dumps/` (fuera de git; se regeneran con
> `docs/kenshi-datos.md`). No se copia contenido de Kenshi: solo se reutilizan
> **nombres de registro e identificadores de datos** y valores numéricos medidos.
>
> Este documento es autosuficiente: con él se regeneran los dos JSON sin
> preguntarle nada a nadie.

## 1. Comandos

```bat
:: regenerar los dos JSON desde el volcado
python scripts\export_equipment_json.py

:: validarlos (exit 0 = ok, 1 = datos mal, 2 = falta un archivo)
python scripts\validate_equipment.py
```

Salida esperada del validador: `19` armas (15 jugables), `94` armaduras
(69 `armour` + 25 `clothing`), `== EQUIPO OK ==`, exit 0.

Salidas: `game/data/weapons.json` y `game/data/armors.json`.

## 2. Qué hay realmente en el volcado (y qué no)

Esto es lo primero que hay que saber, porque dos de los cuatro archivos que
parecían relevantes **no contienen equipo**:

| Archivo | typecode | Qué es de verdad | ¿Sirve para M1? |
|---|---|---|---|
| `weapons.csv` | **2** | `WEAPON`: tipos de arma (19) | **sí** |
| `type_3.csv` | **3** | `ARMOUR`: armadura y ropa (94: 66 base + 26 de 5 mods + 2 plantillas) | **sí** |
| `type_16.csv` | 16 | `LOCATIONAL_DAMAGE`: partes del cuerpo (9) | sí, para la cobertura |
| `type_7.csv` | 7 | `RACE` (20) | sí, para el campo `races` |
| `armour.csv` | **62** | **`BUILDING`/producción**: "armour chain", "well"… | **no**: el nombre engaña |
| `items.csv` | 4 | `ITEM`: consumibles y materiales (35) | no, fuera de M1 |
| `stats.csv` | 25 | `STATS`: plantilla de habilidades de PNJ (24) | no: no es stats de equipo |

- `items.csv` es lo que se coge del suelo (botiquines, barras de acero,
  linternas): tiene `charges`, `quality`, `item function`, **no** `cut`/`blunt`.
  No entra en estos JSON; si M2 necesita economía, se exporta aparte.
- `stats.csv` define las habilidades de un PNJ (katana, sabres, hackers…), no las
  estadísticas de un objeto. Los multiplicadores de arma están en `weapons.csv`.
- El equipo de cuerpo está en `type_3.csv`, no en `armour.csv`.

## 3. Cómo se regenera (algoritmo del exportador)

`scripts/export_equipment_json.py`, sin dependencias:

1. Lee `weapons.csv` (typecode 2) → una entrada por fila.
2. Lee `type_3.csv` (typecode 3) → una entrada por fila.
3. Construye un índice `strid → parte del cuerpo` con `type_16.csv` y resuelve
   `ref.part coverage`. Cada referencia viene como
   `id|entero1|entero2|entero3;id|…`; **el primer entero es el % de cobertura**
   (el campo declara `shape 100` en el esquema del FCS). Los otros dos enteros no
   se usan (ver §7, punto 5).
4. Resuelve `ref.races` con `type_7.csv` (`17-gamedata.quack` → `Human`).
5. Redondea todo flotante a **3 decimales** (limpia el ruido de float32:
   `1.100000023841858` → `1.1`).
6. `id` = slug del nombre: minúsculas, sin acentos, todo lo que no sea
   `[a-z0-9]` → `_`, colapsado. Ej.: `Halfpants [sneaky chain]` →
   `halfpants_sneaky_chain`. El exportador **aborta** si dos registros producen
   el mismo `id`.
7. Ordena por `id` y escribe `{"meta": {…}, "weapons"|"armors": [...]}` con
   `indent=1`, UTF-8, sin escapar acentos (igual que `combat.json`).
8. Si una referencia o un enum no se puede resolver, **no inventa**: emite un
   aviso por pantalla y marca el valor como `unknown_<n>`.

## 4. `weapons.json` — esquema

`meta` lleva `version`, `generated_by`, `source`, `counts` (`total`,
`playable`, `by_category`), `derived_fields` y `notes`.

| Campo | Tipo | Unidad / valores | Origen en el dump |
|---|---|---|---|
| `id` | str | slug | derivado de `name` |
| `name` | str | — | `name` |
| `strid` | str | `<n>-<fichero>` | `strid` |
| `category` | str | `katanas` `sabre` `blunt` `heavy` `hackers` `polearm` / `attack_*` | `long.skill category` |
| `skill_category` | int | crudo 0-12 | `long.skill category` |
| `playable` | bool | — | derivado: `category` ∈ categorías jugables |
| `damage.cut` | float | multiplicador 0-2 (animales hasta 4) | `float.cut damage multiplier` |
| `damage.blunt` | float | multiplicador 0-2 | `float.blunt damage multiplier` |
| `damage.pierce` | float | multiplicador 0-1.5 | `float.pierce damage multiplier` |
| `reach` | int | **unidades del FCS, sin escala verificada** | `long.length` ("maximum reach") |
| `weight_kg` | float | kg | `float.weight kg` |
| `strength_required` | float | puntos de fuerza | **derivado: 2 × `weight_kg`** (§7) |
| `value` | int | cats | `long.value` |
| `attack_mod` | int | ± puntos de habilidad | `long.attack mod` |
| `defence_mod` | int | ± puntos de habilidad | `long.defence mod` |
| `indoors_mod` | int | ± puntos | `long.indoors mod` (0 en todos) |
| `armour_penetration` | float | 0-1 | `float.armour penetration` (0 en todas las del volcado) |
| `bleed_mult` | float | multiplicador | `float.bleed mult` |
| `min_cut_mult` | float | multiplicador | `float.min cut damage mult` |
| `can_block` | bool | — | `bool.can block` |
| `material` | int | crudo de `WeaponMaterial` (0 en las 15 armas; 1 en las 4 de animales y en `Iron Club`) | `long.material` |
| `material_cost` | int | unidades de material | `long.material cost` |

**No se exporta `string.description`**: es texto de Kenshi y el repo es público.
Las descripciones del juego las escribimos nosotros (pendiente de M1.1).

Conteos (19): katanas 6 (`Katana`, `Nodachi`, `Ninja Blade`, `Topper`,
`Slim Katana`, `Wakizashi`), hackers 3 (`Flat Topper`, `Flesh Cleaver`,
`Long Cleaver`), sabre 2 (`Ringed Sabre`, `Horse Chopper`), heavy 2
(`Fragment Axe`, `Plank`), blunt 2 (`Iron Club`, `Heavy Iron Club`) y 4 ataques
de animales/robot (`giraffe type`, `elephant type`, `dog type weapon`,
`robot spider type`, `playable: false`).

## 5. `armors.json` — esquema

| Campo | Tipo | Unidad / valores | Origen en el dump |
|---|---|---|---|
| `id` | str | slug | derivado de `name` |
| `name` | str | — | `name` |
| `strid` | str | — | `strid` |
| `kind` | str | `armour` \| `clothing` | derivado: `armour` si cubre alguna parte |
| `slot` | str | `head` `body` `legs` `shirt` `feet` | `long.slot` (enum `AttachSlot`) |
| `slot_raw` | int | 3/5/6/8/9 | `long.slot` |
| `coverage` | dict | `{parte: %}` 0-100, solo las partes que cubre | `ref.part coverage` (→ `type_16.csv`) |
| `coverage_groups` | dict | `head` `chest` `stomach` `arms` `legs` `forelegs`, siempre las 6 | derivado de `coverage` (máximo por zona) |
| `cut_def_bonus` | float | 0-1, **bonus, no resistencia** | `float.cut def bonus` (**0.0 en los 94**) |
| `blunt_def_bonus` | float | 0-1, bonus | `float.blunt def bonus` (0.0-0.4) |
| `pierce_def_mult` | float | multiplicador | `float.pierce def mult` |
| `hardness` | float | — | `float.hardness` (20 en todos menos los grilletes) |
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

Conteos (94): por slot `head` 32, `body` 20, `legs` 20, `shirt` 15, `feet` 7;
por clase `light` 36, `cloth` 25, `medium` 21, `heavy` 12; origen
`gamedata.base` 66, `chris_r.mod` 11, `clothes_v1.mod` 6,
`small_changes_otto.mod` 5, `clothes_v2.mod` 3, `armor_otto.mod` 1, y 2
plantillas del editor con `strid` sin fichero (`SHACKLES`, `REFERENCEARMOUR`).

Cobertura: `head` en 34 registros, `chest` 28, `stomach` 27, `right_arm` 25,
`left_arm` 23, `left_leg` 18, `right_leg` 18 (un registro puede cubrir varias).

Semántica de `slot` (capa donde se lleva), inferida del uso real de los
registros: `head` = sombrero/casco, `body` = armadura o abrigo exterior,
`shirt` = capa interior (camisas, cota de malla), `legs` = pantalón/faldón,
`feet` = botas/sandalias/grilletes.

## 6. Normalizaciones y decisiones

| Decisión | Por qué |
|---|---|
| Se emiten **todas** las filas con `name` y stats, incluidas las raras | el criterio es "todos los registros con datos suficientes"; las raras quedan marcadas por sus propios campos (`kind`, `is_locked`, `races`, `strid` de plantilla) |
| `damage` anidado en vez de tres campos sueltos | deja claro que son multiplicadores de tipo, no daño absoluto |
| `coverage` por parte + `coverage_groups` agregado | el juego consume la zona (`arms`) y el detalle queda para el cálculo por miembro |
| `kind` derivado de la cobertura | 25 registros no cubren nada: son ropa (camisetas, pantalones, sandalias, grilletes, la plantilla `REFERENCE`) |
| Enums numéricos → texto **conservando el crudo** (`*_raw`) | si un mapeo se demuestra falso, se rehace el JSON sin perder información |
| Flotantes a 3 decimales | el volcado trae `float32` (`0.10000000149011612`); 3 decimales no pierde nada observable |
| Sin `two_handed` | **el registro `WEAPON` no guarda empuñadura**; la empuñadura es de la *técnica* (`flags.one_handed` en `combat.json`). Se omite en vez de inventarla |
| `strength_required` derivado | ver §7; es el único campo pedido que no existe en el volcado |
| Sin `string.description` | es texto de Kenshi; el repo es público y solo se reutilizan nombres e identificadores de datos. Las descripciones propias quedan para M1.1 |

Mapeos de enum usados (inferidos; ver §7 para la evidencia):

```
long.skill category (WeaponCategory)   long.slot (AttachSlot)   long.class (ArmourClass)   long.material type (MaterialType)
0 katanas    5 polearm                  3 head                   0 cloth                    0 cloth
1 sabre      8 attack_giraffe           5 body                   1 light                    1 leather
2 blunt      9 attack_elephant          6 legs                   2 medium                   2 chain
3 heavy     10 attack_dog               8 shirt                  3 heavy                    3 plate
4 hackers   12 attack_spider            9 feet
```

## 7. Limitaciones (importante para la fórmula de daño)

1. **La resistencia real de la armadura no está en el volcado.** `cut def bonus`
   y `blunt def bonus` son *bonus adicionales* ("stats are generated by class and
   material enums" — descripción oficial del campo en el esquema del FCS). El
   motor calcula la resistencia a partir de `armour_class` × `material_type`
   (y del nivel de calidad 0-100) con una tabla que **no está en ningún CSV**.
   Por eso `cut_def_bonus` es 0.0 en los 94 registros y no debe leerse como
   "esta armadura no protege de cortes".
2. **No hay stats por calidad.** La calidad (Rusted Junk → Edgewalkers) se genera
   al fabricar: `type_51.csv` (7 fabricantes, `float.cut damage mod`,
   `float.blunt damage mod`, `float.price mod`, `float.weight mod`) ×
   `type_50.csv` (22 modelos con nivel 0-80, `long.attack mod`,
   `long.defence mod`). `weapons.json` guarda **el tipo base**; la variante de
   calidad no está aplicada.
3. **`reach` no tiene escala.** `long.length` es "maximum reach" en unidades del
   FCS (katana 21, wakizashi 16, hacha de fragmentos 32, elefante 80). Sirve para
   ordenar alcances, no como metros; falta calibrar contra el `.mesh` o el
   binario antes de usarlo en distancias.
4. **`long.material` de las armas es ambiguo**: 0 en las 15 armas (probablemente
   `WeaponMaterial.Metal`) y 1 en el `Iron Club` y en los 4 ataques de animales.
   Se guarda el entero crudo; no se le pone nombre.
5. **Tercer entero de `ref.part coverage` sin interpretar.** Casi siempre es 100,
   a veces 0 (`Armoured Face Plates`, `ARMOUR shek`). No se usa ni se expone.
6. **Registros raros incluidos a propósito**: `REFERENCE` (plantilla del editor),
   `Prisoner Shackles`/`Faulty Prisoner Shackles` (`is_locked`), `ARMOUR shek` y
   `Armour Beakthing` (armadura de cuerpo no humano), `Haircut2{1,2,3}_attachment`
   (mallas de pelo declaradas como armadura, 5 % de cobertura de cabeza). No
   borrarlos en el exportador: son datos del juego y filtran por campo.
7. **`class_label` es texto libre del autor** y a veces contradice a
   `armour_class` (`Chainmail` es `light` con etiqueta "Lightweight class",
   `Mask 2` es `light` con etiqueta "Medium"). Para reglas, usar `armour_class`.
8. **`stigma`** (asociación a un tipo de personaje: 1 policía, 6 esclavo,
   7 asesino, 8 bandido) se guarda crudo; su semántica exacta no está documentada
   en el FCS.
9. **Nada de esto está en git desde el volcado**: los CSV viven en
   `re/kenshi/dumps/` (ignorado). Los JSON sí se versionan porque son la
   interfaz con Godot.

Evidencia de los mapeos de enum (por si hay que defenderla):

- `skill category`: `Heavy Iron Club`/`Iron Club` = 2 (son *blunt*),
  `Fragment Axe`/`Plank` = 3 (*heavy*), `Long/Flesh Cleaver` y `Flat Topper` = 4
  (*hackers*), katanas y sables por nombre. 8/9/10/12 = los cuatro registros
  `giraffe type`, `elephant type`, `dog type weapon`, `robot spider type`
  (y `fcs.def` documenta `WeaponCategory.ATTACK_GIRAFFE` como "attack type").
- `slot`: los 32 registros de slot 3 son sombreros/cascos; 7 son botas,
  sandalias y grilletes; 20 faldones y pantalones; 15 camisas y cotas de malla;
  20 armaduras y abrigos.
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

## 8. `scripts/validate_equipment.py`

Solo librería estándar. Comprueba:

- JSON legible (rechaza `NaN`/`Infinity`) y forma `{"meta":…, lista}`;
  `meta.counts.total` == número de registros.
- Campos obligatorios y tipos de las tablas de §4 y §5.
- `id` único y en formato slug; `name` único y no vacío.
- Ningún valor no finito en todo el árbol (incluye `1e400`, que Python lee
  como `inf`).
- `coverage_groups` == máximo por zona de `coverage`; `kind` coherente con
  `coverage`; `slot`, `armour_class`, `material_type` en el catálogo;
  `coverage` en 0-100; `cut_def_bonus`/`blunt_def_bonus`/`cut_into_stun` en 0-1.
- En armas: `category` conocida, `playable` coherente, `reach` > 0,
  `strength_required` == 2 × `weight_kg`, daño dentro de rango (techo 3 para
  armas y 10 para ataques de animales).
- Cruce opcional con `combat.json`: cada categoría jugable debe tener técnicas.
- Imprime conteos por categoría/slot/clase y sale 1 si hay errores (2 si falta
  un archivo).

## 9. Para la fórmula de daño (siguiente paso, M1)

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
