# M1 — calidad por instancia de armadura y specs de ropa

> Carril AJ, 2026-11-29. Cierra el pendiente que dejaron J/V: `damage.gd` ya
> aplicaba `t = 0.01·level_bonus + calidad`, pero **no existía la calidad por
> instancia**. Este carril añade los datos (`armor_grades.json`), el exportador,
> el validador y `Equipment.armor_instance()`; **no toca `damage.gd`**.
>
> Fuentes: `re/kenshi/dumps/` (fuera de git; se regeneran con
> `docs/kenshi-datos.md`), `game/data/armors.json` (carril B) y las medidas de
> Ghidra de `docs/m1-formula-ghidra-2.md` §2 (carriles F/N/V). Los nombres de
> registro y los números se reutilizan; no se copia contenido de Kenshi.

## 1. Comandos

```bat
:: regenerar el JSON (type_47 + mods, armors.json, constants.json)
python scripts\export_armor_grades.py

:: validar (exit 0 = ok, 1 = datos mal, 2 = falta un archivo)
python scripts\validate_armor_grades.py

:: los 12 negativos del validador
python scripts\validate_armor_grades.py --self-test

:: la suite del modulo (133 checks)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_armor_grades.gd

:: todas
re.cmd game -Test
```

Salida esperada del exportador: `151 specs de ropa + 4 materiales + 4 clases`,
2 avisos (dos ids con sufijo `_2`) y `sin avisos` de columnas. El validador:
`== ARMADURA OK ==` con exit 0 y los mismos 2 avisos de sufijo.

## 2. Qué hay realmente en el volcado (y qué no)

Se inspeccionaron los cuatro sitios que el encargo pedía:

| Fuente | typecode | Qué es | Para armadura |
|---|---|---|---|
| `type_51.csv` + mods | **51** | `WEAPON_MANUFACTURER`: fabricante de **armas** con `cut/blunt/price/weight mod` | **nada**: solo armas |
| `type_50.csv` + mods | **50** | `MATERIAL_SPECS_WEAPON`: modelo/grada de **arma** (`Rusted Junk`, `Mk I`, `Edge Type 3`…) | **nada**: solo armas |
| `type_47.csv` + mods | **47** | `MATERIAL_SPECS_CLOTHING`: specs de **textura** de ropa | **texturas**: paint factors, specular y un enum de shader; **sin calidad ni resistencias** |
| `type_3.csv` + mods | **3** | `ARMOUR`: la plantilla de armadura | `level bonus` (−10…+10), `material type`, `class`; **sin `quality`** |

Conteos reales:

- **`type_47`**: 100 filas base + 43 rebirth + 26 Newwworld + 1 Dialogue = 170
  filas, **151 registros** tras el merge (16 parcheados por mods). Por origen:
  base 100, rebirth 29, Newwworld 21, Dialogue 1. **1 retirado** por rebirth
  (`atlas regular`, `bool.REMOVED = 1`) → 150 activos. Columnas útiles:
  `float.paint factor 1/2`, `float.specular mult`, `long.material type`
  (shader: 146 registros con 0, 3 con 1 y 2 con 2) y tres rutas `.dds` que **no
  se exportan**.
- **`type_3` → `armors.json`**: 144 armaduras (94 base + 50 de mods). Por
  material: cloth 51, leather 36, chain 17, plate 40. Por clase: cloth 43,
  light 45, medium 34, heavy 22. `level_bonus`: **17 armaduras con bonus ≠ 0**
  (−10: 5, −5: 1, +5: 7, +7: 1, +10: 3); las otras 127 tienen 0. **Ninguna
  trae `quality`**: el volcado no tiene ese campo.

### 2.1 Las gradas con nombre son de arma, no de armadura

`Rusted Junk`…`Edgewalkers` viven en `type_50`/`type_51` y ya están en
`weapon_grades.json` (10 fabricantes + 29 modelos, `docs/m1-grades.md`). **No
existe una escalera con nombre para armadura**: en el binario el grado es un
entero 0..100 (`Armour+0x224`) y el tooltip imprime literalmente `"{1} Grade"`
(`docs/m1-formula-ghidra-2.md` §2.5). Por eso `armor_grades.json` usa una
escalera **numérica** con 11 anclas de documentación y `label_format:
"{n} Grade"`; no se inventan nombres que el juego no tiene.

### 2.2 Dos campos distintos llamados "material type"

No confundirlos:

- `type_47.long.material type` = **enum de shader de item** (`ItemShader`), 0/1/2.
  Es cosmético.
- `type_3.long.material type` = **material de juego** de la armadura:
  `0 cloth`, `1 leather`, `2 chain`, `3 plate`. Es el que entra en las
  resistencias (`docs/m1-formula-ghidra-2.md` §2.3) y el que exporta
  `armors.json` como `material_type`.

## 3. Esquema de `game/data/armor_grades.json`

`{"meta", "quality_ladder", "materials", "classes", "level_bonus",
"clothing_specs"}`. UTF-8 sin BOM, `indent=1`, sin acentos escapados (mismas
convenciones que el resto).

### 3.1 `meta`

`version`, `generated_by`, `source`, `merge` (orden, regla, ficheros, filas por
fuente, parcheados, saltados), `counts`, `fields`, `derived_fields`,
`missing_fields`, `excluded_fields`, `cross_check` y `notes`.

`counts` incluye: `clothing_specs` 151 (`active` 150, `removed` 1),
`armor_materials` 4, `armor_classes` 4, `quality_levels` 101,
`quality_anchors` 11, `level_bonus_values` 6, `armors_with_level_bonus` 17,
`armors` 144, `armor_by_material`, `armor_by_class`, `clothing_by_shader` y
`by_source`.

### 3.2 `quality_ladder` (la escalera)

| Campo | Valor | Origen |
|---|---|---|
| `min` / `max` / `step` | 0 / 100 / 1 | entero de `Armour+0x224` |
| `anchor_step` | 10 | solo para documentar (11 anclas) |
| `label_format` | `"{n} Grade"` | tooltip del binario |
| `named_tiers` | `false` | **no hay nombres de grada de armadura** |
| `quality_scale` | 0.01 | `constants.json#armour.quality_scale` (medido) |
| `default_quality` | 1.0 | `constants.json#armour.default_quality` (extremo 100) |
| `formula` | `quality = level/100; t = clamp(0.01·level_bonus + quality, 0, 1)` | §2.5 |
| `anchors` | 11 `{level, quality, label}` | derivado |

### 3.3 `materials` (4)

| Campo | Tipo | Unidad | Origen |
|---|---|---|---|
| `id` / `raw` | str / int | `cloth` 0 … `plate` 3 | `armour.material_order` |
| `cut` / `blunt` | [float, float] | [grado 0, grado 100] | `armour.material_base` (Ghidra §2.6) |
| `pierce` | [float, float] | **porcentaje** 0…90 | ídem (se normaliza en `Damage`) |
| `density` | float | multiplicador de peso | mapa de material `+0x14` |
| `stealth` | [float, float] | eje de sigilo A→B | mapa de material `+0x1C` |
| `price` | [float, float] | factor de precio A→B | mapa de material `+0x04` |
| `armors` | int | cuántas armaduras lo usan | derivado de `armors.json` |
| `source` | str | — | doc de Ghidra + `constants.json` |

### 3.4 `classes` (4)

`id`/`raw` (`cloth` 0 … `heavy` 3), `cut_factor`/`blunt_factor` (el perforante
no tiene factor de clase), `price`, `athletics`, `combat_speed`, `stealth`
(extremos A→B), `armors` y `source`. Los pares `cut_factor`/`blunt_factor` se
copian de `constants.json#armour.class_factors`.

### 3.5 `level_bonus`

`field`, `unit`, `min` −10, `max` +10, `median` 0, `observed` (histograma),
`nonzero` 17 y `armors` (las 17 piezas con `{id, name, level_bonus}`). Es el
`long.level bonus` de `ARMOUR`, **de la plantilla**, no de la instancia.

### 3.6 `clothing_specs` (151)

`id`, `name`, `strid`, `shader_type` (enum de shader, 0..2), `paint_factor_1`,
`paint_factor_2`, `specular_mult`, `removed` (bool.REMOVED), `source`,
`patched_by` y `aliases` si el mod lo renombró. **No hay texturas** (rutas
`.dds` excluidas) ni descripciones.

## 4. Fórmula y cómo se instancia

La cadena completa, sin cambios en `damage.gd`:

```
quality = nivel / 100                          # 0..1 (Armour+0x220, probable)
t       = clamp(0.01 · level_bonus + quality, 0, 1)

base(m, eje)  = lerp(A, B, t)                  # A grado 0, B grado 100
cut           = clamp(cut_bonus   + clase_cut   · base_cut,   0, 0.9)
blunt         = clamp(blunt_bonus + clase_blunt · base_blunt, 0, 0.8)
pierce        = clamp(pierce_mult · base_pierce / 100,        0, 0.8)

si slot_raw == 8 ("shirt"): cut × 0.8, blunt × 0.8, pierce × 0.5
```

`Equipment.armor_instance(armor_id, quality)` (nivel 0..100, acepta float y lo
recorta):

- copia en profundidad el registro de `armors.json` (no muta el original);
- añade `quality = nivel/100`, `level` (entero) y `instance_id = "id@nivel"`;
- **conserva `level_bonus`** y el resto del registro (`coverage`, `slot`,
  `material_type`, `armour_class`, `weight_kg`, `value`…);
- añade `applied` (nivel/quality/bonus), `quality_source` y
  `quality_verified: false` (el setter real de `+0x220` no está localizado).

`Damage.quality_t(instancia, consts)` devuelve exactamente `t`. El test lo
comprueba en **las 144 armaduras × 3 niveles** (0, 50, 100).

También: `armor_instance_from_id("id@nivel")`, `armor_by_id()`,
`armor_materials()`, `armor_grades()` y `armor_display_name()`
(`"Armoured Rags (nivel 50, plate, medium)"`).

## 5. Ejemplos numéricos

### 5.1 Plate medium 0 / 50 / 100

`armoured_rags` (plate, medium, `level_bonus` 0, cubre `chest` 90). Sin bonus,
`t = nivel/100`.

| nivel | `quality` | `t` | corte | contundente | perforante |
|---|---|---|---|---|---|
| 0 | 0.00 | 0.00 | **0.090** | 0.000 | 0.000 |
| 50 | 0.50 | 0.50 | **0.4275** | 0.270 | 0.450 |
| 100 | 1.00 | 1.00 | **0.765** | 0.540 | 0.800 |

Cálculo a mano del grado 50: `cut = 0.9 · lerp(0.10, 0.85, 0.5) = 0.9 · 0.475 =
0.4275`; `blunt = 0.9 · lerp(0, 0.60, 0.5) = 0.27`; `pierce = lerp(0, 90, 0.5) =
45 % → 0.45`. En el grado 100 el perforante crudo es 90 % y el tope 0.8 lo
recorta.

### 5.2 El `level_bonus` sí mueve la aguja

`mercenary_plate` (plate, heavy, **−10**, `blunt_def_bonus` 0.10) a nivel 100:

```
quality = 1.0;  t = clamp(1.0 − 0.10) = 0.9
cut  = lerp(0.10, 0.85, 0.9) · 1.0        = 0.775
blunt = 0.10 + lerp(0, 0.60, 0.9) · 1.0   = 0.640
pierce = 90 % · 0.9 = 81 %                → tope 0.8
```

`samurai_helmet` (plate, heavy, **+10**, `cut_def_bonus` 0.10) a nivel 0:

```
quality = 0.0;  t = clamp(0 + 0.10) = 0.1
cut  = 0.10 + lerp(0.10, 0.85, 0.1) · 1.0 = 0.275
blunt = lerp(0, 0.60, 0.1)                = 0.060
pierce = 9 %                              = 0.090
```

Un grado 0 con +10 ya protege más que un plate pelado (0.10 de corte); por eso
el bonus **no** se puede plegar en `quality` sin perder información.

### 5.3 Slot 8 (camisa)

`chain_shirt` (chain, medium, slot 8) a nivel 100 reproduce el ejemplo de
`docs/m1-dano.md` §2.2: corte `0.65 · 0.9 · 0.8 = 0.468`, contundente
`0.30 · 0.9 · 0.8 = 0.216`, perforante `0.60 · 0.5 = 0.30`. A nivel 0: corte
`0.05 · 0.9 · 0.8 = 0.036`, contundente y perforante 0.

### 5.4 Impacto en un golpe

Katana, skill 50, contra `armoured_rags` en el pecho: corte final `27.30` con la
pieza de grado 0 y `7.05` con la de grado 100 (la resistencia de corte pasa de
0.09 a 0.765).

## 6. Medido vs hipótesis

| Pieza | Estado | Evidencia |
|---|---|---|
| Grado de armadura = entero 0..100, tooltip `"{n} Grade"` | **medido** | `Armour+0x224`, `docs/m1-formula-ghidra-2.md` §2.5 |
| `t = 0.01 · level_bonus + calidad` | **medido** | `0x14089929E`–`0x1408992B1`, constante 0.01 |
| `level_bonus` −10…+10 en las 144 | **medido** | `type_3.long.level bonus` → `armors.json` |
| `quality` = float 0..1, por defecto 1.0 | **medido** (loader) / **probable** (semántica) | `+0x220`; el setter no está localizado (§4.6) |
| Tablas clase × material, topes 0.9/0.8, slot 8 | **medido** | §2.2–§2.7, ya en `constants.json` |
| Precio, densidad y sigilo por material/clase | **medido** | mapas `+0x04`/`+0x14`/`+0x1C` y `+0x04`/`+0x10`/`+0x14`/`+0x18` (§2.6) |
| `quality = nivel/100` al instanciar | **hipótesis de modelado** | mapea el grado 0..100 al eje 0..1 que lee `Damage`; el binario no recorta `t` y aquí sí |
| El `level_bonus` se aplica por plantilla | **medido** | es un campo de `ARMOUR`, no de la instancia |
| Generación de la calidad al fabricar (skill → nivel) | **sin medir** | no está en el volcado ni se localizó en Ghidra |

## 7. `scripts/validate_armor_grades.py`

Solo librería estándar. Comprueba forma, campos obligatorios y desconocidos,
ids únicos y slug por lista, rangos (nivel 0..100, paint 0..1, specular 0..10,
shader 0..20, densidades/sigilo 0..1, perforante 0..100), la escalera (min/max/
step, anclas y etiquetas), la coherencia **exacta** de materiales y clases con
`constants.json`, el histograma de `level_bonus` recalculado de `armors.json`,
los `clothing_specs` (ids/strids/source/patched_by/removed), los conteos y
ningún valor no finito.

`--self-test` prueba **12 negativos** (11 mutaciones + archivo inexistente) y
sale 1 si alguno deja de fallar:

| Caso | Exit esperado |
|---|---|
| `quality_ladder.max != 100` | 1 |
| ancla con `quality` incorrecta | 1 |
| material fuera de `constants.json` | 1 |
| id de ropa repetido | 1 |
| campo desconocido en un material | 1 |
| `counts.clothing_specs` desfasado | 1 |
| histograma de `level_bonus` desfasado | 1 |
| armadura de `level_bonus.armors` alterada | 1 |
| `specular_mult` fuera de rango | 1 |
| `NaN` en un material | 1 |
| falta la lista de clases | 1 |
| archivo inexistente | 2 |

## 8. Qué falta

1. **Ghidra**: localizar el setter de `Armour+0x220`/`+0x224` (el `+0x224` es el
   grado que ve el jugador) y la fórmula de fabricación (skill → nivel). Hasta
   entonces `quality = nivel/100` es una hipótesis de modelado marcada en cada
   instancia (`quality_verified: false`).
2. **Cableado**: `fighter.gd`/`armor_slots` todavía equipan el registro pelado
   de `armors.json`; para que la calidad proteja hay que pasar por
   `Equipment.armor_instance()` (carril de J++, no se toca aquí).
3. **Peso recalculado**: el motor sustituye `weight kg` por
   `Σcobertura · 0.05 · densidad(material)` cuando hay cobertura
   (`docs/m1-formula-ghidra-2.md` §2.6). `armor_grades.json` ya expone la
   densidad; falta aplicarlo.
4. **Precio, atletismo, velocidad y sigilo**: los mapas están exportados, pero
   `Damage`/`Fighter` aún no los consumen. El precio usa `t = q²`, no `t`.
5. **Botín/economía**: falta sortear el nivel 0..100 al generar una pieza
   (`economy.gd` ya tiene el precio base, pero no la calidad).
6. **Nombres**: no hay que añadirlos; el juego muestra `"{n} Grade"`. Si algún
   día se quiere una etiqueta propia, es diseño nuestro, no dato medido.
