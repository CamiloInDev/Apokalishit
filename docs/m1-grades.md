# M1 — gradas y fabricantes de armas

> Carril M (calidad de armas), 2026-11-29. Fuente: la copia local de los
> volcados en `re/kenshi/dumps/` (fuera de git; se regeneran con
> `docs/kenshi-datos.md`). No se copia contenido de Kenshi: solo se reutilizan
> **nombres de registro, identificadores de datos y números**. Este documento es
> autosuficiente: con él se regenera el JSON sin preguntarle nada a nadie.
>
> Cierra el puesto **#10 del top-10** de `docs/mecanicas-catalogo.md`
> (`weapon_grades`: "convierte el botín en progresión").

## 1. Comandos

```bat
:: regenerar el JSON desde el volcado (base + mods, fusionado)
python scripts\export_weapon_grades.py

:: validarlo (exit 0 = ok, 1 = datos mal, 2 = falta un archivo)
python scripts\validate_weapon_grades.py
```

Salida esperada: `10 fabricantes + 29 modelos`, 3 avisos (dos ids con sufijo de
colisión y un modelo con `overall_level = 0`) y `== GRADAS OK ==` con exit 0.
El exportador imprime 4 avisos: la columna `faction owner` que falta, los dos ids
con sufijo y el renombrado revertido de `Old-Eye Blades`.

Salida: `game/data/weapon_grades.json` (UTF-8 sin BOM, `indent=1`, sin acentos
escapados; mismas convenciones que `weapons.json`).

## 2. Qué hay realmente en el volcado

| Archivo | typecode | Qué es | Filas crudas | Tras el merge |
|---|---|---|---|---|
| `type_51.csv` + `mods/*/type_51.csv` | **51** | `WEAPON_MANUFACTURER`: fabricante con multiplicadores | **18** (base 7, rebirth 10, Newwworld 1) | **10** |
| `type_50.csv` + `mods/*/type_50.csv` | **50** | `MATERIAL_SPECS_WEAPON`: modelo/grada con nivel y escalas | **49** (base 22, rebirth 23, Newwworld 4) | **29** |

Los 18 y 49 son **filas**, no registros: casi todo lo que traen los mods son
parches de registros que ya existen en el base. `Dialogue` no trae ninguno de los
dos ficheros. Tras fusionar por `strid` quedan 10 fabricantes y 29 modelos, que
es lo que consume el juego.

Vocabulario (para no confundir los dos typecodes):

- **Fabricante** (`type_51`) = la "marca" que produce el arma y le pone los
  multiplicadores de daño, precio y peso (`Edgewalkers`, `Catun Scrapmaster`,
  `Ancient`…). Su nombre es el prefijo de calidad que se ve en el juego.
- **Modelo/grada** (`type_50`) = el escalón de calidad concreto (`Rusted Junk`,
  `Mk I`, `Catun No.1`, `Edge Type 3`, `Meitou`). Aporta el **nivel global**
  (1-100), las escalas de malla y un modificador de skill.

La relación es `fabricante → lista de modelos` (`ref.weapon models`, con nivel y
probabilidad) + `fabricante → tipos de arma que puede fabricar`
(`ref.weapon types`, con probabilidad). El JSON resuelve las dos listas; en el
volcado la probabilidad vale 100 en **todas** las referencias, así que hoy no
discrimina nada.

### 2.1 Un aviso sobre los nombres

Los nombres de los modelos en el **base** son provisionales (`001`, `002`,
`003`, `Rusted junk`, `Industrial 004`…); **rebirth los renombra** a la escalera
conocida. Peor: hay un cruce (`930` era `Industrial 008` y pasa a `Mk III`;
`1062` era `Mk III` y pasa a `Mk 0`), así que leer solo el base da nombres
equivocados para esos dos registros. El JSON usa el resultado del merge y guarda
el nombre viejo en `aliases`.

## 3. Esquema de `weapon_grades.json`

`{"meta": {…}, "manufacturers": [...], "materials": [...]}`.

`meta` lleva `version`, `generated_by`, `source`, `merge` (orden, regla, ficheros,
filas por fuente, parcheados, descartados), `counts`, `fields` (de dónde sale cada
campo), `derived_fields`, `missing_fields`, `excluded_fields` y `notes`.

### 3.1 Fabricante (`kind: "manufacturer"`, 10 entradas)

| Campo | Tipo | Unidad / valores | Origen en el dump |
|---|---|---|---|
| `id` | str | slug | derivado de `name` |
| `name` | str | — | `name` (tras el merge) |
| `kind` | str | `manufacturer` | fijo |
| `strid` | str | — | `strid` |
| `cut_mod` | float | **multiplicador** (0.9-1.2 en el volcado) | `float.cut damage mod` |
| `blunt_mod` | float | multiplicador (1.0-1.2) | `float.blunt damage mod` |
| `price_mod` | float | multiplicador (1.0 = precio medio; 0.3-2.0) | `float.price mod` |
| `weight_mod` | float | multiplicador (0.7-1.2) | `float.weight mod` |
| `min_cut` | int | **absoluto**, 1 en todos | `long.min cut damage` |
| `weapon_models` | list | `[{strid, id, name, level, chance}]` | `ref.weapon models` (→ `materials`) |
| `weapon_type_ids` | list[str] | ids de `weapons.json` | `ref.weapon types` (la probabilidad `val0` es 100 en todas y no se exporta) |
| `weapon_types_unresolved` | list[str] | solo si alguna ref no resuelve (hoy no) | ídem |
| `aliases` | list[str] | nombres de otras fuentes (si los hubo) | — |
| `source` | str | `base` \| `rebirth` \| … | primera fuente que lo introduce |
| `patched_by` | list[str] | fuentes posteriores que cambiaron algún campo | — |

### 3.2 Modelo / grada (`kind: "material"`, 29 entradas)

| Campo | Tipo | Unidad / valores | Origen en el dump |
|---|---|---|---|
| `id`, `name`, `strid`, `kind`, `source`, `patched_by`, `aliases` | — | como arriba (`kind: "material"`) | — |
| `cut_mod` … `min_cut` | `null` | **no existen en `type_50`**; se declaran nulos, no se inventan | — |
| `craft_list_fixed` | bool | los modelos viejos siguen en la lista de fabricables | `bool.craft list fixed` |
| `overall_scale` | float | escala global de la malla (1.0) | `float.overall scale` |
| `scale_length` | float | 1.0 | `float.scale length` |
| `scale_thickness` | float | 1.0 | `float.scale thickness` |
| `scale_width` | float | 1.0 | `float.scale width` |
| `specular_mult` | float | 0 = sin brillo (0.0 en las gradas oxidadas) | `float.specular mult` |
| `attack_mod` | int | bonus/penalización a la skill de ataque (0 o 2) | `long.attack mod` |
| `defence_mod` | int | ídem a defensa (0, 2 o -1) | `long.defence mod` |
| `overall_level` | int \| null | nivel global 1-100 | `val0` de `ref.weapon models` del fabricante |
| `used_by` | list[str] | ids de fabricantes que lo listan | derivado de `ref.weapon models` |
| `levels_seen` | list[int] | solo si dos fabricantes le dan niveles distintos (hoy no) | ídem |

`chance` en `weapon_models` es el `val1` de la referencia (probabilidad, 0-100;
100 en todas las del volcado); `level` es el `val0` (nivel global). Ver
`meta.fields`: la descripción del campo en el esquema del FCS dice literalmente
que `val0` es el nivel global 1-100 y `val1` la probabilidad.

### 3.3 Conteos

- **10 fabricantes**; **29 modelos**; 39 registros.
- Por fuente (quién introduce el registro): `base` 29, `rebirth` 6 (3 + 3),
  `Newwworld` 4, `Dialogue` 0.
- Parcheados por mods: **7 fabricantes** (rebirth 7, Newwworld 1, solapan en 1) y
  **20 modelos** (todos rebirth).
- **23/29** modelos tienen nivel; **6** no lo tienen porque ningún fabricante del
  volcado los referencia (`001`, `crossbow` y los 4 de Newwworld).
- **26** referencias de modelo y **161** referencias de tipo de arma, **todas
  resueltas** contra `weapons.json` (0 sin resolver).
- Escalera de niveles observada: `Unknown` 5-10 · `Ancient` 15-25 ·
  `Catun Scrapmaster` 30-40 · `Truth Two` 40-55 · `Old-Eye Blades`/`Homemade`
  50-60 · `Edgewalkers` 70-80 · `Cross` 100 · `Expired` 5-30 · `animal` 0.

## 4. Merge de mods (campo a campo)

Orden fijo: **`base` → `rebirth` → `Newwworld` → `Dialogue`**. Es el mismo que
usa `scripts/export_equipment_json.py` y el que documenta `docs/m1-equipo.md`
§3 (`mods.cfg` del juego no lista estos tres mods, así que no sirve de guía).

Regla: los `.mod` del FCS guardan **solo los campos cambiados**. Un campo vacío
no borra nada; un `strid` nuevo es un registro nuevo; un `strid` conocido solo
sobrescribe los campos no vacíos. Los registros sin `strid` o sin `name` se
descartan y se cuentan en `meta.merge.*.skipped` (hoy 0 y 0).

Qué trajo el merge:

- **3 fabricantes nuevos** (todos rebirth): `animal`, `Cross`, `Expired-`.
- **7 fabricantes parcheados**: rebirth reescribe `ref.weapon models` en 4 y
  `ref.weapon types` en 6; además renombra 3 (`Truth Two` → `Truth Two-`,
  `Old-Eye Blades` → `Skeleton Smiths`, `Metal Purity` → `Ancient`) y cambia
  multiplicadores en 2 (`Edgewalkers` +precio/+corte, `Ancient` +precio).
- **7 modelos nuevos**: `animal`, `Meitou`, `crossbow` (rebirth) y 4 ballestas
  de Newwworld.
- **20 modelos parcheados**: rebirth renombra **12**, cambia `specular mult` y
  `attack/defence mod` en varios y reescribe las rutas de textura (esas rutas
  **no se exportan**).
- **1 choque de nombres real**: `Old-Eye Blades` (`927`) lo renombra rebirth a
  `Skeleton Smiths`, pero Newwworld repite el nombre de base y, al ir después,
  **revierte** el renombrado. Se conserva el nombre de base y `Skeleton Smiths`
  queda en `aliases`; el exportador lo avisa. Si algún día se fija otro orden,
  el nombre canónico cambia: el `id` (`old_eye_blades`) no.

Ids: slug del nombre; si dos registros chocan, el primero por `strid` conserva el
id y el siguiente recibe `_2` (determinista). Hoy pasa dos veces:
`animal` (fabricante) vs `animal_2` (modelo) y `rusting_blade` (`914`) vs
`rusting_blade_2` (`916`, cuyo nombre acaba en guion). El validador los avisa.

## 5. Limitaciones (leer antes de usar los números)

1. **Multiplicador no es daño absoluto.** `cut_mod`, `blunt_mod`, `weight_mod` y
   `price_mod` son factores relativos (1.0 = sin cambio); se aplican sobre el
   arma base de `weapons.json`, no son el daño final ni el precio final.
2. **`value_mult` no existe.** El multiplicador de precio es `price_mod`; no hay
   un campo aparte de valor. Que el motor lo aplique a `long.value` no está
   verificado (la ruta de precio/valor de §5 de `docs/m1-formula-ghidra.md` lee
   un `price mod`, pero no se confirmó que sea el del fabricante).
3. **El nivel 1-100 no es una stat.** `overall_level` es el nivel global que el
   fabricante asigna al modelo; el esquema declara 1-100. El motor no lo usa
   como multiplicador de daño en el código revisado (§5 del doc de Ghidra:
   `level bonus` de la armadura no entra en las resistencias). Su uso exacto
   queda sin confirmar; un registro (`animal`) trae **0**, fuera de ese rango.
4. **`min_cut` es absoluto y plano.** Vale 1 en los 10 fabricantes. El esquema
   lo describe como un suelo ("si el daño es menor, se usa un valor aleatorio
   del mínimo"), pero **no se ha verificado** dónde entra en la fórmula ni si se
   combina con el `min cut mult` del arma (`weapons.json`).
5. **`attack_mod`/`defence_mod` del modelo** son bonus/penalización a la skill
   (mismo nombre de campo que en `WEAPON`). Cómo se apilan con los del arma
   (suma, gana el mayor, solo uno) **no está verificado**.
6. **`specular_mult` y las escalas son visuales.** Escalan malla/brillo; el
   alcance de combate es `long.length` de `WEAPON` (ver §7 de
   `docs/m1-formula-ghidra.md`), no `scale_length`.
7. **Falta `faction owner`.** El esquema del FCS lo declara (fabricante asociado
   a una facción) pero **ninguna** de las tres copias de `type_51.csv` trae la
   columna (el volcado solo emite campos con valor). No se inventa.
8. **6 modelos sin nivel** porque ningún fabricante los referencia; 4 de ellos
   son ballestas de Newwworld, que no traen fabricante en estos dos ficheros.
   Un modelo sin nivel no se puede colocar en la escalera.
9. **No se exportan** `string.company description`, `string.description` ni las
   rutas `.dds` (texto del juego y assets). Los nombres de registro sí.
10. **Depende de los tres mods volcados.** Si se vuelcan más mods, añadirlos a
    `SOURCES` en el exportador: cambian los conteos y los parches.
11. **Los ids con `_2`** son artefactos de colisión, no nombres del juego. No
    usarlos como nombre visible.

## 6. Cómo se combina con `weapons.json` y con la fórmula de §4

El arma "real" de una partida es **un tipo de `weapons.json` × un fabricante ×
un modelo**. El JSON no multiplica nada; deja las piezas separadas para que el
juego decida (y para poder corregir sin regenerar).

### 6.1 Unir las tres tablas

```
arma   = weapons.json.weapons[id]            # tipo base (katana, fragment_axe…)
marca  = weapon_grades.manufacturers[id]     # fabricante (sin espacios)
grada  = weapon_grades.materials[id]         # modelo, si el fabricante lo lista
```

1. El tipo de arma es el de `weapons.json`.
2. El fabricante solo fabrica tipos que aparezcan en `weapon_type_ids`
   (161/161 resueltas). Para "¿qué calidades puede tener esta katana?", filtrar
   fabricantes por `weapon_type_ids` y quedarse con sus `weapon_models`.
3. De la pareja (fabricante, modelo) salen los modificadores y el nivel. La
   `chance` de la referencia sirve para sortear el modelo.

### 6.2 Stats de la instancia

Lo natural (y lo que encaja con los nombres de los campos) es:

```
cut_mult      = arma.damage.cut      * marca.cut_mod
blunt_mult    = arma.damage.blunt    * marca.blunt_mod
weight_kg     = arma.weight_kg       * marca.weight_mod
strength_req  = 2 * weight_kg        # con el peso ya escalado (weapons.json lo trae del base)
value         = arma.value           * marca.price_mod      (sin verificar)
attack_mod    = arma.attack_mod      + grada.attack_mod      (sin verificar)
defence_mod   = arma.defence_mod     + grada.defence_mod     (sin verificar)
```

Ejemplo con la katana (`cut 1.0`, `blunt 0.0`, `2.0 kg`, `500 cats`, `atk +4`,
`def -4`):

| fabricante | `cut_mod` | `price_mod` | `weight_mod` | corte | peso | valor |
|---|---|---|---|---|---|---|
| `Unknown` | 1.0 | 0.3 | 1.0 | 1.0 | 2.0 | 150 |
| `Ancient` | 0.9 | 0.8 | 0.7 | 0.9 | 1.4 | 400 |
| `Edgewalkers` | 1.1 | 1.4 | 1.0 | 1.1 | 2.0 | 700 |

(En el caso de la katana `blunt_mod` no cambia nada porque su `blunt` base es
0.0: el multiplicador no crea daño contundente de la nada.)

### 6.3 Dónde entra en la fórmula de daño

`docs/m1-formula-ghidra.md` §4.1 calcula el corte así:

```
t     = (base_arma + skill · cutMult · mulChar) · kTipo / 200
corte = lerp(minCorte, 75, t)
```

`cutMult` es el `float.cut damage multiplier` del arma. La hipótesis de trabajo
es que el motor guarda en el arma ya **el producto** (`cut` del tipo ×
`cut_mod` del fabricante); en nuestro modelo eso significa pasar `cut_mult` de
§6.2 como `cutMult`. **No está verificado** que el motor multiplique en ese
punto y no, por ejemplo, al cargar el registro; es la comprobación que falta.

Consecuencias que sí se pueden afirmar de la fórmula:

- El corte depende de `cutMult` de forma **lineal** dentro de `t`: subir de 1.0
  a 1.1 (Edgewalkers) sube el término `skill · cutMult` un 10 %, no el daño
  final un 10 % (la curva es un `lerp` entre 15 y 75 y hay un `base_arma` que no
  escala).
- El **contundente usa fuerza y peso**, no la skill (§4.2): `weight_mod` del
  fabricante entra ahí vía el peso del arma, y también en el requisito de fuerza
  (`2 × kg`). Un `weight_mod` de 1.2 sube el peso, el requisito de fuerza y la
  parte contundente a la vez; con fuerza justa, empeora.
- El **mínimo** de corte cambia si no se llega a la fuerza requerida (§4.4:
  el suelo cae al 40 %). Por eso `weight_mod` no es solo cosmético.
- `min_cut` (absoluto, 1) se probaría como suelo del resultado tras el `lerp`;
  el doc del esquema lo describe como "si el daño es menor, se usa un valor
  aleatorio del mínimo". No se ha localizado en el binario.
- `price_mod` afecta al botín/economía, no al combate; `overall_level` es el
  candidato natural para el nivel de calidad que ve el jugador.

### 6.4 Lo que falta para cerrarlo

1. **Verificar en Ghidra** que el `cut damage mod` del fabricante se multiplica
   al `cut damage multiplier` del arma al cargar el registro, y dónde entra
   `min cut damage`.
2. **Verificar** cómo se apilan `attack_mod`/`defence_mod` del modelo con los
   del arma, y si `price_mod` multiplica a `value`.
3. **Del carril del daño** (`damage.gd`): aceptar un `cut_mult`/`blunt_mult`
   ya escalado por la grada, en vez de leer los del arma base.
4. **Del carril A**: un botín con grada solo necesita elegir
   `(fabricante, modelo)` por `weapon_type_ids` y `chance`; no hace falta tocar
   la arena para probarlo.

## 7. `scripts/validate_weapon_grades.py`

Solo librería estándar. Comprueba:

- JSON legible (rechaza `NaN`/`Infinity`) y las tres claves de nivel superior.
- Campos obligatorios, tipos y **campos desconocidos** (una errata como
  `cut_modd` es error, no se ignora).
- `id` único **en todo el fichero** y en formato slug; `name` y `strid` no
  vacíos; `kind` coherente con la lista en la que está.
- `source` y `patched_by` dentro de `base`/`rebirth`/`Newwworld`/`Dialogue`;
  `patched_by` no repite el origen.
- Rangos: multiplicadores 0-3, `min_cut` >= 0, escalas 0-10, `specular_mult`
  0-1, `attack_mod`/`defence_mod` -20..20, nivel 0-100 (aviso si < 1),
  `chance` 0-100.
- Fabricante ↔ modelo: cada `weapon_models[].id` existe, `name`/`strid`/nivel
  coinciden con el modelo y `used_by` cuadra **en los dos sentidos**.
- Tipo: un modelo no puede traer multiplicadores de fabricante (van nulos) y un
  fabricante no puede traer campos de modelo.
- `weapon_type_ids` contra `game/data/weapons.json` (si existe) y slugs válidos.
- `meta.counts` == lo que hay en las listas (incluido `by_source`).
- Ningún valor no finito en todo el árbol (incluye `1e400`).

Sale 1 si hay errores, 2 si falta el fichero. Imprime conteos y avisos.

Casos negativos probados (13/13 salen con el código esperado):

| Caso | Exit |
|---|---|
| id duplicado entre fabricante y modelo | 1 |
| campo obligatorio faltante (`cut_mod`) | 1 |
| nivel del modelo ≠ `overall_level` | 1 |
| campo desconocido | 1 |
| modelo con `price_mod` no nulo | 1 |
| `meta.counts.total` desfasado | 1 |
| id que no es slug | 1 |
| lista de fabricantes vacía | 1 |
| `used_by` incoherente | 1 |
| tipo de arma que no existe en `weapons.json` | 1 |
| multiplicador fuera de rango | 1 |
| `NaN` en el JSON | 1 |
| archivo inexistente | 2 |
