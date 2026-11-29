# M1 — daño v2 (estructura y armadura confirmadas en Ghidra)

> Estado: **`confirmado_parcial`**. La *estructura* de la fórmula y los valores
> de armadura salen del binario (`docs/m1-formula-ghidra.md`, carril F, y
> [`docs/m1-formula-ghidra-2.md`](m1-formula-ghidra-2.md), segunda pasada) y
> están implementados en `game/scripts/damage.gd`. Lo único que sigue `asumido`
> son tres entradas numéricas del atacante (`weapon_base`, `mul_char`,
> `type_mult`) y el origen de la calidad (`Armour+0x220`); eso viaja en cada
> golpe como `PENDING`. Constantes: `game/data/constants.json` (v3), exportadas
> por `scripts/export_constants_json.py`.
>
> Antes de cambiar una fórmula, leer **`docs/m1-formula-ghidra.md`** y
> **`docs/m1-formula-ghidra-2.md`**: son la fuente, este documento es su
> traducción a código.

## 1. Constantes: crudas (`_fcs`) y efectivas

El motor **no aplica** `damage multiplier` al daño final: lo aplica **al cargar**
el registro `GLOBAL CONSTANTS`, sobre los cuatro topes cut/blunt 1 y 99, sobre el
multiplicador global de perforante y sobre `stumble damage max`. Por eso el JSON
exporta las dos caras: sirve para auditar el CSV y para calcular.

| Constante (JSON) | Valor | Origen |
|---|---|---|
| `damage.cut_damage_1_fcs` / `_99_fcs` | 20 / 100 | `float.cut damage 1` / `99` |
| `damage.blunt_damage_1_fcs` / `_99_fcs` | 20 / 100 | `float.blunt damage 1` / `99` |
| `damage.cut_damage_1` / `_99` (efectivo) | **15 / 75** | crudo × 0.75 al cargar |
| `damage.blunt_damage_1` / `_99` (efectivo) | **15 / 75** | crudo × 0.75 al cargar |
| `damage.pierce_multiplier_fcs` | 1.0 | `float.pierce damage multiplier` |
| `damage.pierce_multiplier` (efectivo) | **0.75** | crudo × 0.75 al cargar |
| `damage.damage_multiplier` | 0.75 | `float.damage multiplier` |
| `damage.armour_cap_cut` | **0.9** | literal del loader de armadura (`0x140898E90`) |
| `damage.armour_cap_blunt_pierce` | **0.8** | literal del loader de armadura |
| `armour.caps.cut` / `.blunt` / `.pierce` | **0.9 / 0.8 / 0.8** | mismos topes (`armour` agrupa la tabla, §2.1) |
| `armour.class_factors` | 4 clases × corte/contundente | literales del inicializador `0x1408A8F90` (§2.2 de la 2.ª pasada) |
| `armour.material_base` | 4 materiales × 3 ejes × grado 0/100 | literales de los mapas `0x142134D60`/`0x142134DA0` (§2.3) |
| `armour.slot8_mult` | **0.8 / 0.8 / 0.5** | correctivo del slot 8 (`0x14089A09D`, §2.7) |
| `armour.quality_scale` | **0.01** | `t = 0.01·level bonus + calidad` (`0x141682AD8`, §2.5) |
| `reach.factor` | **0.5** | getter de alcance `0x140608320` (const `0x14167E8D8`) |
| `reach.m_per_unit` / `reach.unit_m` | **0.1** / **0.05** | 1 unidad = 0.1 m (**probable**); `reach_m = 0.05·reach` |
| `damage.resistance_min` / `max` | -0.5 / 0.5 | `damage resistance min/max` — **dureza/toughness, no armadura** |
| `damage.unarmed_multiplier` | 1.5 | `float.unarmed damage mult` (exportado; ver §6) |
| `block.base_block_chance` | 70 | `float.base block chance` |
| `block.block_per_10_up` / `_down` | 12 / 15 | crudos del FCS |
| `block.block_per_level_up` / `_down` | **1.2 / 1.5** | crudo ÷ 10 (el loader ya los guarda así) |

`constants.json` lleva un `source_fields` por clave: las efectivas dicen qué
campo crudo y qué multiplicación las produce; los topes de armadura citan la
función del binario.

## 2. Fórmulas implementadas

`Damage.hit(weapon, armor, part, skill, consts, strength := 50.0)` devuelve
`{cut, blunt, pierce, stun, total, raw, resistance, part, model_status, pending}`.

```
# corte (§4.1): usa la SKILL de arma
t        = clamp((weapon_base + skill·cutMult·mulChar·typeMult) / 200, 0, 1)
min_cut  = cut_damage_1                       si fuerza >= 2·peso_kg
         = 0.4 · cut_damage_1                 si no llega (§4.4)
cut      = lerp(min_cut, cut_damage_99, t)

# contundente (§4.2): usa FUERZA x peso, no la skill
t        = clamp((0.5·weapon_base + 1.5·fuerza·peso_kg)·mulChar / 200, 0, 1)
blunt    = lerp(blunt_damage_1, blunt_damage_99, t)   si weapon.damage.blunt > 0
         = 0                                          si weapon.damage.blunt == 0

# perforante (§4.3): reutiliza la base de corte, sin curva 1/99 propia
pierce   = pierceGlobal·(weapon_base + skill·cutMult·mulChar)·pierceMult
           + pierceMult·10                            si weapon.damage.pierce > 0
         = 0                                          si weapon.damage.pierce == 0

# golpe desnudo (§4.5), weapon = {} o categoria "unarmed"
r        = lerp(clamp(skill, 0, 100)/100, 0.25, 1.0)      # ver §6: ambigüedad
bruto    = max(1, r·(0.9 + fuerza·peso_kg + 10))
mix      = lerp(r, 1.0, 0.4)
blunt    = mix·bruto ;  cut = (1 − mix)·bruto ;  pierce = 0

# armadura (§5 de la 1.ª pasada + §2 de la 2.ª): material base × factor de clase
t        = clamp(0.01·level_bonus + calidad, 0, 1)   # calidad 1.0 si el item no la trae
base(m,k)= lerp(A, B, t)                             # A = grado 0, B = grado 100
cut      = clamp(cut_def_bonus   + factor_clase_corte · base(m,"cut"),   0, 0.9)
blunt    = clamp(blunt_def_bonus + factor_clase_blunt · base(m,"blunt"), 0, 0.8)
pierce   = clamp(pierce_def_mult · base(m,"pierce"), 0, 0.8)   # MULTIPLICA, sin clase
# slot 8 ("shirt"): multiplica DESPUES del clamp por 0.8 / 0.8 / 0.5

# alcance (§3 de la 2.ª pasada)
reach_units = 0.5 · reach      # unidades de mundo (confirmado: getter 0x140608320)
reach_m     = 0.05 · reach     # = reach_units · 0.1 m/unidad (0.1 es probable)

# golpe final y aturdimiento
final(k) = max(0, bruto(k) · (1 − resistencia(k)))
stun     = cut_final · cut_into_stun(armadura de la parte)   # recortado 0..1

# bloqueo (§6 de la ficha): equivalente a la forma anterior, por nivel
chance   = clamp(70 + (def − atk)·1.2   , 0, 100)   si def >= atk
         = clamp(70 − (atk − def)·1.5   , 0, 100)   si atk  > def
```

Sin cobertura de la armadura en esa parte no hay resistencia **ni**
`cut_into_stun`. `resistance` en el resultado trae los tres tipos aplicados.

### 2.1 Armadura: tabla clase × material (medida)

Los 16 valores son literales del inicializador estático de los mapas de armadura
(`0x1408A8F90`), **no** campos del FCS. Fuente y direcciones:
[`docs/m1-formula-ghidra-2.md`](m1-formula-ghidra-2.md) §2.2 y §2.3.

Factores de clase (`armour.class_factors`):

| `armour_class` | corte | contundente |
|---|---|---|
| cloth | 0.4 | 0.1 |
| light | 0.8 | 0.7 |
| medium | 0.9 | 0.9 |
| heavy | 1.0 | 1.0 |

Resistencia base por material (`armour.material_base`), grado 0 → grado 100:

| material | corte | contundente | perforante (%) |
|---|---|---|---|
| cloth | 0.00 → 0.10 | 0.00 → 0.30 | 0 → 0 |
| leather | 0.00 → 0.55 | 0.00 → 0.40 | 0 → 35 |
| chain | 0.05 → 0.65 | 0.00 → 0.30 | 0 → 60 |
| plate | 0.10 → 0.85 | 0.00 → 0.60 | 0 → 90 |

Corte resultante a **grado 100** (factor de clase × base, sin bonus del FCS);
el contundente sale de la misma multiplicación y el perforante **no** lleva
factor de clase:

| material \ clase | cloth | light | medium | heavy |
|---|---|---|---|---|
| cloth | 0.04 | 0.08 | 0.09 | 0.10 |
| leather | 0.22 | 0.44 | 0.495 | 0.55 |
| chain | 0.26 | 0.52 | 0.585 | 0.65 |
| plate | 0.34 | 0.68 | 0.765 | 0.85 |

| material \ clase | cloth | light | medium | heavy |
|---|---|---|---|---|
| cloth (contundente) | 0.03 | 0.21 | 0.27 | 0.30 |
| leather | 0.04 | 0.28 | 0.36 | 0.40 |
| chain | 0.03 | 0.21 | 0.27 | 0.30 |
| plate | 0.06 | 0.42 | 0.54 | 0.60 |

| material | perforante a grado 100 | tras el tope 0.8 |
|---|---|---|
| cloth | 0 | 0 |
| leather | 0.35 | 0.35 |
| chain | 0.60 | 0.60 |
| plate | 0.90 | **0.8** |

Nota de unidades: el perforante está medido en **porcentaje** (0..90) y el
binario no lo recorta. `Damage` lo normaliza a fracción (÷100) antes del tope
0.8, porque el daño se aplica como fracción (`1 − resistencia`). Sin esa
normalización cualquier material con algo de perforante saturaría el tope.

### 2.2 Calidad (`t`), topes y slot 8

- **Calidad**: `t = clamp(0.01·level_bonus + calidad, 0, 1)`. `level_bonus` sale
  de `armors.json` (−10…+10, mediana 0 en las 144). `calidad` = `Armour+0x220`
  si el objeto la trae; si no, **1.0**, que es el valor por defecto del loader y
  el extremo "grado 100" (una armadura de grado 0 con 0.0 de corte no protege de
  nada). El **setter** de `+0x220` sigue sin localizar (§4.6 de la 2.ª pasada).
- El binario **no recorta `t`**: con `level bonus` +10 vale 1.1 y extrapola por
  encima del grado 100. Aquí se recorta 0..1 por decisión del carril V; con
  `calidad = 1.0` y `level_bonus` 0 no cambia nada, y con ±10 el desvío es
  0.1 de resistencia como máximo.
- **Topes**: corte 0.9; contundente y perforante 0.8. Los ±0.5 de
  `resistance_min/max` **no** se usan aquí (son dureza/toughness del personaje).
- **Slot 8 ("shirt")**: después del clamp, corte ×0.8, contundente ×0.8,
  perforante ×0.5 (y el peso ×0.5, que aún no se modela). El resto de slots
  (3, 5, 6, 9) no toca resistencias. Ejemplo real: `chain_shirt` (medium ×
  chain, slot 8) da 0.585·0.8 = **0.468** de corte, 0.27·0.8 = **0.216** de
  contundente y 0.60·0.5 = **0.30** de perforante.

### 2.3 Reach

`reach_m(weapon) = 0.05 · reach`, es decir `0.5 · long.length` (unidades de
mundo, **confirmado**) × 0.1 m/unidad (**probable**). `Damage.reach_units()`
devuelve la comparación del motor y `Damage.reach_m()` los metros.

| arma | `reach` | unidades | metros |
|---|---|---|---|
| Wakizashi | 16 | 8.0 | 0.80 |
| Katana | 21 | 10.5 | **1.05** |
| Bull Horn Axe | 32 | 16.0 | 1.60 |
| (criatura) elefante | 120 | 60.0 | 6.00 |

Nota de implementación: `Damage.hit()` conserva la firma de 5 argumentos y
`strength` es opcional (50 por defecto), así que la arena M2 y `fighter.gd` no
cambian.

## 3. Valores de referencia (calculables a mano)

Katana (`damage.cut = 1.0`, peso 2 kg, fuerza requerida 4), sin armadura:

| skill | t | corte |
|---|---|---|
| 0 | 0 | **15** |
| 50 | 0.25 | **30** |
| 100 | 0.5 | **45** |

La katana **no llega al tope** (75): con `cutMult = 1` y skill 100, `t = 0.5`.
Solo un arma de `cutMult = 2` llega a 75 a skill 100. Con fuerza 3 (< 4) el suelo
cae a 6 y los valores pasan a 6 / 21 / 40.5.

Mazo `mercenary_club` (`blunt = 1.0`, peso 4 kg), contundente por fuerza:

| fuerza | t | contundente |
|---|---|---|
| 2 | 0.06 | **18.6** |
| 10 | 0.3 | **33** |
| 50 | 1.5 → 1 | **75** |

`iron_club` (2 kg, `blunt = 0.85`) a fuerza 50: `t = 0.75` → **60**. El
contundente no depende de la skill: `DMG.blunt_damage()` no la recibe.

Perforante (arma inyectada `cut = 1.0`, `pierce = 0.5`), `pierceGlobal = 0.75`:

| skill | cálculo | perforante |
|---|---|---|
| 0 | 0 + 0.5·10 | **5** |
| 50 | 0.75·50·0.5 + 5 | **23.75** |

Golpe desnudo (`fists`, peso 1 kg; `r = 0.25`, `mix = 0.55`, ver §6):

| fuerza | bruto | corte | contundente |
|---|---|---|---|
| 0 | 2.725 | 1.226 | 1.499 |
| 50 | 15.225 | 6.851 | 8.374 |

Sin arma (`{}`, peso 0) el bruto a fuerza 50 es 2.725 (solo el suelo de 10).

Armadura con la tabla medida (katana a skill 0 → 15 de corte, `t = 1`):

| armadura | material × clase | resist. corte | corte final | stun (× `cut_into_stun`) |
|---|---|---|---|---|
| (ninguna) | — | 0 | **15** | 0 |
| `armoured_rags` (slot 5) | plate × medium → 0.765 | 0.765 | **3.525** | **0.3525** (cis 0.1) |
| `samurai_armour` (slot 5) | plate × heavy → 0.85 | 0.85 | **2.25** | **0.225** (cis 0.1) |
| `chain_shirt` (slot 8) | chain × medium ×0.8 → 0.468 | 0.468 | **7.98** | **3.192** (cis 0.4) |

El stun solo cuenta en partes cubiertas: `armoured_rags` cubre el pecho pero no
la cabeza, así que un golpe a la cabeza no genera aturdimiento por armadura.

## 4. Entradas asumidas (`Damage.MODEL_INPUTS`, estado `asumido`)

Son las únicas incógnitas numéricas de la parte del atacante; si cambian, los
invariantes del test siguen valiendo y solo se mueven los valores.

| Entrada | Valor | Qué es (ficha §4) |
|---|---|---|
| `weapon_base` | 0.0 | hueco virtual `+0x18` de CharStats (base del arma) |
| `mul_char` | 1.0 | campo `+0x34` del portador (multiplicador global de combate) |
| `type_mult` | 1.0 | campo `+0x19C` (multiplicador de tipo o umbral de fuerza) |
| `min_cut` | `cut_damage_1` (15) | suelo de la curva de corte; ×0.4 sin fuerza |
| `min_blunt` | `blunt_damage_1` (15) | suelo de la curva de contundente |
| `weight_mult` | `weapon.weight_kg` | peso del arma como multiplicador (`pesoMult`) |

## 5. Qué queda pendiente (`Damage.PENDING`)

| Pendiente | Cómo se cierra |
|---|---|
| `weapon_base`, `mul_char`, `type_mult` | F: leer el hueco virtual y el campo del portador |
| calidad (`Armour+0x220`) | F: `list_xrefs` del getter de grado / escrituras de `+0x220` |
| recorte final de bloqueo y multiplicador por arma (`+0x70`) | F: `canBlock`/`checkForNeedBlock` |
| dónde entra `unarmed damage mult` (1.5) | F: la rama desnuda de §4.5 no lo incluye; aquí **no** se aplica |
| orden de argumentos del `lerp` desnudo | F: tal cual, `r = 0.25` y `mix = 0.55` constantes (ver §6) |
| `t` recortado 0..1 (el binario no lo recorta) | decisión del carril V; revisar si aparece un caso con `level bonus` ±10 |
| tope 0.8 del perforante (tampoco está en el binario) | decisión del carril V; el binario solo multiplica por `pierce def mult` |

Cerrado en esta pasada: la **tabla clase × material** y la **escala de `reach`**
(`docs/m1-formula-ghidra-2.md` §2 y §3), con las 16 entradas y los correctivos de
slot/calidad ya exportados a `constants.json`.

## 6. Dos suposiciones que conviene tener a la vista

1. **`damage.blunt` solo abre/cierra el contundente.** La fórmula §4.2 no
   multiplica por la magnitud de `damage.blunt`: la base del arma y su mínimo
   viven en `weapon_base`/`min_blunt`, que no se midieron. Por eso se usa
   `damage.blunt > 0` como puerta y el peso (`peso_kg`) como escala; cuando F
   lea `weapon_base`/`min_blunt`, la magnitud del arma entra por ahí.
2. **La rama desnuda, con la notación de F (`lerp(a, b, t)`), da `r = 0.25` y
   `mix = 0.55` constantes**: la skill solo entraría por el término `k` de §4.5,
   que aquí se asume 1. F describe "una mezcla que depende de la skill", así que
   es probable que el orden de argumentos del `lerp` esté transcrito al revés;
   si se confirma `r = lerp(0.25, 1.0, skill01)`, solo cambian
   `Damage.unarmed_damage()` y los valores de la tabla de desnudo. Está en
   `PENDING` y el test lo deja escrito (`desnudo: la skill no cambia el reparto
   con las entradas asumidas`).

## 7. Cómo se regenera y se comprueba

```bat
python scripts\export_constants_json.py     :: type_27 -> game/data/constants.json (v3)
python scripts\validate_equipment.py        :: armas/armaduras (exit 0)
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_damage.gd
re.cmd game -Test                           :: 11 suites (combate, retiming, modelo,
                                            :: brazo, clip, daño, luchador)
```

`test_damage.gd` comprueba **255 checks**: constantes crudas y efectivas
(topes 15/75/0.75), `MODEL_STATUS`/`MODEL_INPUTS`/`PENDING`, valores exactos de
corte (katana 0/50/100, tope con `cutMult = 2`, suelo ×0.4), contundente por
fuerza (mazo, hierro, tope), perforante (suelo, multiplicación, sin curva),
reparto desnudo, topes de armadura 0..0.9/0..0.8, **tabla clase x material con
la matriz 4x4 exacta**, interpolacion por grado, calidad (`t`), correctivo del
slot 8 (incluida `chain_shirt` real), `reach_m`/`reach_units` (katana 21 ->
1.05 m), `stun`, bloqueo y catálogo de técnicas.

## 8. Límites conocidos

- No hay localización de golpe: `hit()` recibe la parte (`chest`, `left_arm`…);
  elegirla es del sistema de combate (M1.1). `type_16.csv` da las 9 partes con
  banderas pero **no** pesos de probabilidad de impacto.
- `armors.json` da cobertura en % por zona, no una probabilidad de impacto.
- La calidad entra en las resistencias por `t = clamp(0.01·level_bonus +
  calidad, 0, 1)`; lo que sigue sin medir es **de dónde sale `Armour+0x220`**
  (el setter): se usa 1.0 mientras no aparezca.
- El daño ya se aplica en la arena M2 (`arena_model.gd` + `fighter.gd`) con esta
  fórmula, pero el bloqueo usa un factor provisional ×0.25
  (`fighter.gd`, ver `docs/m2-combate.md`).
