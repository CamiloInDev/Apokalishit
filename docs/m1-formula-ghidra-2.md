# M1 — segunda pasada de Ghidra: tabla clase × material y escala de `reach`

> Medido por el **agente N** el 2026-11-29 sobre `kenshi_x64.exe` (proyecto Ghidra
> `kenshi`, binario `/kenshi_x64.exe-009699`). Direcciones = `0x140000000 + RVA`
> del build instalado.
>
> Aquí **no hay decompilados ni código de Kenshi**: se describe comportamiento,
> estructura, direcciones y números. Complementa
> [`m1-formula-ghidra.md`](m1-formula-ghidra.md) (carril F), que dejó la tabla y
> la escala de `reach` sin cerrar (§5 y §7 de ese doc).

---

## 1. Resumen ejecutivo

| # | Punto | Estado | Confianza |
|---|---|---|---|
| 1 | **¿De dónde salen los valores?** De **código, no del FCS**: 16 entradas escritas como literales en el inicializador estático del módulo de armaduras | cerrado | **confirmado** |
| 2 | **Tabla de material** (4 materiales × 2 extremos de grado) → corte, contundente, perforante | cerrada, valores abajo | **confirmado** |
| 3 | **Factores de clase** (4 clases) para corte y contundente | cerrados, valores abajo | **confirmado** |
| 4 | Los dos mapas por eje son **grado 0 y grado 100**, no "min/max" arbitrarios ni dos ejes distintos | cerrado (se ve en la ruta de precio) | **confirmado** |
| 5 | La interpolación usa `t = 0.01·(int)level bonus + Armour+0x220`; `+0x220` = calidad 0..1 | forma confirmada / origen de `+0x220` | **probable** |
| 6 | **Recortes**: corte `[0, 0.9]`, contundente `[0, 0.8]`; **perforante no se recorta** | cerrado | **confirmado** |
| 7 | **Perforante está en porcentaje (0..90), no en 0..1** y se multiplica por `pierce def mult` | cerrado | **confirmado** |
| 8 | **`reach`: la escala es ×0.5** (`long.length → unidades de mundo`), no 0.01 ni 0.1 | cerrado | **confirmado** |
| 9 | **1 unidad de mundo = 0.1 m** (⇒ `reach_m = 0.05 × long.length`) | cerrado por dos vías | **probable** |
| 10 | Extra: el **slot 8 ("shirt")** rebaja las tres resistencias (×0.8 / ×0.8 / ×0.5) y el peso ×0.5 | nuevo | **confirmado** |
| 11 | Extra: los mismos mapas dan **atletismo, velocidad de combate y sigilo** por clase × grado | nuevo | **confirmado** |
| 12 | Corrección de offsets del doc de F (§5): cuatro de los seis son 4× más grandes en bytes | nuevo | **confirmado** |

Lo que queda abierto: **de dónde sale `Armour+0x220`** (la calidad del ítem). Es
un solo float y no bloquea el modelo: con el valor por defecto (1.0) se usa el
extremo "grado 100", que es el que reproduce el juego para armaduras normales
(§2.5). Detalle y siguiente paso en §4.6.

---

## 2. Tabla clase × material

### 2.1 Dónde viven los valores (la pregunta del carril F)

Los cuatro mapas son `boost::unordered_map` de dos tipos:

| Mapa | Dirección | Clave | Valor |
|---|---|---|---|
| clase A (defensa) | `0x142134CE0` | `ArmourClass` 0–3 | `ArmourStats::ArmourClassStatsRef` |
| clase B (precio/velocidad) | `0x142134D20` | `ArmourClass` 0–3 | ídem |
| material A (grado 0) | `0x142134D60` | `ArmourType` 0–3 | `ArmourStats::ArmourMaterialStatsRef` |
| material B (grado 100) | `0x142134DA0` | `ArmourType` 0–3 | ídem |

Los cuatro se construyen y **se rellenan en el mismo sitio**: el inicializador
estático del módulo de armaduras, `0x1415DAC00`, que llama a `0x1408A8F90` (crea
los cuatro mapas y escribe las 16 entradas) y registra el destructor
`0x141668E60`. El **único** otro código que toca esos mapas son los dos
consumidores (`0x140898E90`, la carga de armadura, y `0x140896E20`, la de
precio), y ambos **solo leen**.

Conclusión: **no hay registro FCS detrás**. Los valores son literales en el
código, insertados uno a uno con el *get-or-create* `0x1408A85B0` (clase) y
`0x1408A8820` (material). Insertos:

- clase: `0x1408A9137` … `0x1408A9421` (8 insertos = 4 claves × 2 mapas)
- material: `0x1408A948F` … `0x1408A9817` (8 insertos = 4 claves × 2 mapas)

Es decir: **cerrado el hueco**. El "barrido de tablas estáticas 4×4" de F falló
porque no hay ningún array contiguo: son 16 escrituras sueltas sobre nodos de
hash creados al efecto.

### 2.2 Factores de clase (corte y contundente)

Mismos valores en el mapa A y en el mapa B (la clase no depende del grado en
estas dos columnas):

| `armour_class` | nombre (`ARMOUR_CLASS`) | `+0x08` **factor corte** | `+0x0C` **factor contundente** |
|---|---|---|---|
| 0 | cloth | **0.4** | **0.1** |
| 1 | light | **0.8** | **0.7** |
| 2 | medium | **0.9** | **0.9** |
| 3 | heavy | **1.0** | **1.0** |

Evidencia: `0x140899316` (clase A, corte) y `0x1408994DC` (clase A,
contundente) leen `+0x08` / `+0x0C` de la entrada y multiplican el resultado
interpolado de material. Los literales están en los insertos de `0x1408A91xx`
(clase 0 corte `0.4` = `0x3ECCCCCD`, contundente `0.1` = `0x3DCCCCCD`; clase 3
`1.0`/`1.0`).

### 2.3 Tabla de material (A = grado 0, B = grado 100)

| `material_type` | nombre | **corte** A → B | **contundente** A → B | **perforante** A → B (%) |
|---|---|---|---|---|
| 0 | cloth | **0.00 → 0.10** | **0.00 → 0.30** | **0 → 0** |
| 1 | leather | **0.00 → 0.55** | **0.00 → 0.40** | **0 → 35** |
| 2 | chain | **0.05 → 0.65** | **0.00 → 0.30** | **0 → 60** |
| 3 | plate | **0.10 → 0.85** | **0.00 → 0.60** | **0 → 90** |

Evidencia (lecturas en el *loader*): `0x1408992F4` corte, `0x1408994BA`
contundente, `0x140899412` perforante; en los tres casos el valor de A es el
"desde" y el de B el "hasta" del `lerp` `0x140015B63`. Literales en los insertos
de `0x1408A948F`–`0x1408A9817` (p. ej. plate grado 100 → corte `0x3F59999A` =
0.85, contundente `0x3F19999A` = 0.6, perforante `0x42B40000` = 90.0).

### 2.4 Fórmula y recortes (con las direcciones)

```
t           = 0.01·(int) level bonus + Armour[+0x220]        # ver §2.5, sin recortar
baseCorte   = lerp(t, matA[+0x08], matB[+0x08])
baseBlunt   = lerp(t, matA[+0x0C], matB[+0x0C])
basePierce  = lerp(t, matA[+0x10], matB[+0x10])              # en %

corte        = clamp( claseA[+0x08] · baseCorte  + bonusCorte·t , 0, 0.9 )
contundente  = clamp( claseA[+0x0C] · baseBlunt  + bonusBlunt·t , 0, 0.8 )
perforante   =          basePierce · pierce_def_mult         # sin recorte
```

- `t` **no se recorta** en ninguna de las tres: con `level bonus` = +10 vale 1.1
  y extrapola por encima del extremo "grado 100" (y 0.9 por debajo). Es
  justamente para lo que existe `level bonus` en el FCS.

- Los tres `lerp` comparten el **mismo** `t` (registro `XMM8`, §2.5) y el mismo
  orden A→B (`0x1408992FE`, `0x1408994C4`, `0x14089941C`).
- `claseA` se consulta en `0x140899316` (corte) y `0x1408994DC` (contundente).
  **Perforante no tiene factor de clase** (confirmado: no hay segunda consulta
  en ese bloque).
- `bonusCorte` / `bonusBlunt` son los `cut def bonus` / `blunt def bonus` del
  FCS, y entran **escalados por `t`**: `0x14089937D` los interpola contra 0, es
  decir `bonus·t`. Con `t = 1` el bonus se aplica entero.
- Recorte superior de corte: constante `0.9` en **`0x14168A25C`** (`MINSS` en
  `0x1408993BA`). Recorte de contundente: constante `0.8` en **`0x14168A178`**
  (`MINSS` en `0x140899583`). Los dos llevan suelo 0 (`MAXSS` contra cero).
- **Perforante no se recorta**: entre `0x140899478` y el bloque de contundente
  no hay ningún `MINSS/MAXSS`; solo se multiplica por `pierce def mult`.
  El doc de F daba "0..0.8" para perforante por analogía; **no está en el
  binario**.
- `pierce def mult` se lee del FCS en `0x140899444` (cadena `pierce def mult`,
  `0x141727658`) y multiplica en `0x140899470`.

**Escala de perforante — confirmado que es porcentaje.** El tooltip de armadura
lee `Armour+0x230` en `0x1407A29A9` y lo convierte a entero **sin multiplicar
por 100**; además solo lo muestra si es **> 1.0** (comparación en
`0x1407A29B3` contra la constante `1.0` de `0x14167C308`), cosa que no tendría
sentido con valores 0..1. Los mismos valores se muestran como *"Harpoon
resistance"* (`0x141714D78`). Los otros dos sí se escalan: corte y contundente
se imprimen ×100 (p. ej. `0x1407A1650` hace `blunt × 100` antes de formatear).

### 2.5 El factor de calidad `t`

Secuencia medida (`0x14089929E`–`0x1408992B1`):

```
t = 0.01 · (int) lookup("level bonus")  +  float[Armour + 0x220]
```

- La constante `0.01` está en `0x141682AD8`; el `lookup("level bonus")` es el
  que F ya había visto (`0x141727680`).
- `Armour+0x220` es un float. El *loader* le pone **1.0** cuando la armadura no
  tiene `part coverage` (`0x14089924A`). Su valor por defecto en el resto de los
  casos viene heredado del constructor del ítem y **no se ha localizado el
  setter** (§4.6).
- Interpretación (probable): `+0x220` = **calidad/100** del ítem (0..1). Lo
  respalda que el campo vecino `+0x224` es el grado entero que el tooltip
  imprime como *"{1} Grade"* y que el *loader* usa solo como bandera
  (`0…100`). También lo respalda la ruta de precio: allí el mismo eje se
  interpola con `t = q²` y los valores de B son ~50× los de A.
- Con los datos reales del dump, `level bonus` ∈ {−10…+10}, mediana **0** en las
  144 armaduras ⇒ `t ≈ +0x220`. Con el valor por defecto 1.0 se usan los
  valores de la columna **B**: cloth 0.10 de corte, plate 0.85. Es lo que
  reproduce la sensación del juego (una armadura de grado 0 con 0.0 de corte no
  protege de nada).

### 2.6 Qué son los otros campos de cada entrada

Los mapas son más ricos que la resistencia; quedan documentados porque el
inicializador es la única fuente y conviene no volver a buscarlos:

**Clase** (A = grado 0 → B = grado 100):

| campo | uso localizado | valores |
|---|---|---|
| `+0x04` | ruta de precio (`0x140897AF4`, `0x140897B1D`) | A: 100 / 400 / 800 / 400 · B: 5000 / 30000 / 35000 / 40000 |
| `+0x08` | **factor corte** | 0.4 / 0.8 / 0.9 / 1.0 (igual en A y B) |
| `+0x0C` | **factor contundente** | 0.1 / 0.7 / 0.9 / 1.0 (igual en A y B) |
| `+0x10` | multiplicador de atletismo (`0x14089A20E`, `athletics mult`) | A: 1 / 1 / 0.85 / 0.8 · B: 1 / 1 / 1 / 0.95 |
| `+0x14` | multiplicador de velocidad de combate (`0x14089A2CF`) | A: 1 / 1 / 1 / 0.9 · B: 1 / 1 / 1 / 1 |
| `+0x18` | **factor de sigilo** (`0x14089969E`) | A: 1 / 1 / 0.9 / 0.0 · B: 1 / 1 / 0.9 / 0.4 |

El precio se compone como `lerp(q², claseA[+0x04]·matA[+0x04],
claseB[+0x04]·matB[+0x04])` (`0x140897B3D`–`0x140897B57`).

**Material** (A = grado 0 → B = grado 100):

| campo | uso localizado | valores (cloth / leather / chain / plate) |
|---|---|---|
| `+0x04` | ruta de precio | A: 0.2 / 0.5 / 1.0 / 1.5 · B: 0.8 / 1.0 / 1.5 / 1.5 |
| `+0x08` | **corte** | 0→0.10 / 0→0.55 / 0.05→0.65 / 0.10→0.85 |
| `+0x0C` | **contundente** | 0→0.30 / 0→0.40 / 0→0.30 / 0→0.60 |
| `+0x10` | **perforante (%)** | 0→0 / 0→35 / 0→60 / 0→90 |
| `+0x14` | **densidad / peso** (`0x14089A049` con `total coverage`) | 0.10 / 0.25 / 0.90 / 1.00 (igual en A y B) |
| `+0x18` | sin uso localizado | A: 1 / 1 / 0.9 / 1 · B: 1 / 1 / 0.95 / 1 |
| `+0x1C` | **factor de sigilo** (`0x14089965A`) | A: 1 / 1 / 0.3 / 0.1 · B: 1 / 1 / 0.7 / 0.8 |

El peso se **recalcula** con la densidad: `peso = Σcobertura · 0.05 ·
densidad(material)`, y sustituye al `weight kg` del FCS cuando hay cobertura
(comprobado: Ancient Samurai Armour → 325 · 0.05 · 1.0 = 16.25 kg frente a los
20 kg del registro). Probable.

El **sigilo** es el producto de los dos ejes, no una suma:
`sigilo = lerp(t, matA[+0x1C], matB[+0x1C]) · lerp(t, claseA[+0x18],
claseB[+0x18])`, y encima el `stealth mult` del FCS (`0x14089965A`–`0x1408996C5`).
Así una armadura de plate grado 0 da sigilo 0.1 · 0.0 = 0 y una de cloth 1.0;
encaja con el juego (el plate es incompatible con el sigilo).

### 2.7 Ajuste posterior por slot (nuevo)

Después de calcular las resistencias, el *loader* aplica un correctivo por
**slot** (`lookup("slot")`, cadena `0x141685EE4`, ramas en `0x14089A05E`–
`0x14089A12B`). Solo el slot **8 (shirt)** toca resistencias:

| slot | correctivo | evidencia |
|---|---|---|
| 3 (head) | peso ×1.25 | `0x14089A12B` (const `1.25` en `0x14168BA14`) |
| 5 (body) | — | — |
| 6 (legs) | — | `0x14089A109` |
| **8 (shirt)** | **corte ×0.8, contundente ×0.8, perforante ×0.5, peso ×0.5** | `0x14089A09D` (const `0.5` en `0x14172381C`; el `0.8` es la misma constante del tope) |
| 9 (feet) | — | `0x14089A060` |

Los slots salen de `armors.json` (`slot_raw`). Ejemplo: un "Black Cloth Shirt"
(chain o cloth, slot 8) rinde el 80 % de la resistencia de su material y el 50 %
del perforante.

---

## 3. Escala de `reach`

### 3.1 La conversión es ×0.5

`long.length` se guarda crudo en `Arma+0x200` (confirmado por F). La conversión
a unidades de mundo aparece en **cuatro funciones**, todas con la **misma
constante `0.5`** en **`0x14167E8D8`**:

| sitio | qué hace |
|---|---|
| **`0x140608320`** | getter puro: `alcance(portador) = longitud(arma) · 0.5`. Es el `weaponReach` que F buscaba |
| **`0x140608327`** | el `MULSS` del getter (misma constante) |
| **`0x14060A267`** | `FUN_14060A190` (approach/alcance): `distancia = longitud·0.5 + Personaje[+0x284]` y la pasa a `0x1402AE900` |
| **`0x14060886A`** | `FUN_1406087A0` (volumen del golpe): usa `longitud·0.5` como semilongitud de la caja y desplaza el origen del golpe `0.25·longitud + Personaje[+0x1A0]` en la dirección de ataque |
| **`0x14060CD20`** | `(a + b) − longitud·0.25` (el getter ya devuelve `·0.5`, y aquí se vuelve a dividir) |

No aparece ningún `0.01` ni `0.1` sobre `+0x200`: la receta de F apuntaba bien
al offset, pero la escala es **0.5** (y en dos fórmulas derivadas, 0.25).

### 3.2 De unidades a metros: 1 unidad = 0.1 m (probable)

Dos vías independientes apuntan al mismo número:

1. **Alcances**. Con 1 unidad = 0.1 m, katana (`length` 21) → 1.05 m de alcance;
   wakizashi (16) → 0.80 m; hacha Bull Horn (32) → 1.60 m; elefante (120) →
   6.0 m. Y el término `Personaje[+0x1A0]` que se le suma en `0x14060886A`
   quedan ~0.5 m, coherente con un brazo.
2. **Mapa**. El subsistema de "areasmap" (`0x1408FB580`) construye una rejilla
   de 64×64 celdas de **4608 unidades** (centrada, ±147456). Con 0.1 m/unidad
   son **29.5 km de lado**, el orden de magnitud del mundo de Kenshi.

Queda como **probable** (no hay en el binario una constante "metros por
unidad"); el factor 0.5 sí es **confirmado**.

### 3.3 Tabla práctica

| arma | `reach` (FCS) | alcance (unidades) | metros (si 0.1 m/u) |
|---|---|---|---|
| Wakizashi | 16 | 8.0 | 0.80 |
| Katana | 21 | 10.5 | 1.05 |
| Naginata / Polearm | 28 | 14.0 | 1.40 |
| Plank / Exile Plank | 30 | 15.0 | 1.50 |
| Bull Horn / Fragment Axe | 32 | 16.0 | 1.60 |
| (criatura) elefante | 120 | 60.0 | 6.00 |

El `reach` **no depende de la raza**: es la longitud del arma; la raza/altura
entra por `Personaje[+0x1A0]` y `Personaje[+0x284]`.

---

## 4. Cómo reproducirlo

### 4.1 Corrección de offsets (leer antes de reusar el doc de F)

El doc de F mezcla dos bases para el objeto `Armour`: cuatro offsets están
expresados como índice de `int*` (×4) y dos como byte absoluto. Los offsets
**reales en bytes**:

| campo | byte real | como lo lista F |
|---|---|---|
| resistencia a corte | **0x228** | 0x114 |
| resistencia a perforante | **0x230** | 0x118 |
| `cut into stun` | **0x238** | 0x11C |
| `class` | **0x240** | 0x120 |
| resistencia a contundente | **0x22C** | 0x22C ✔ |
| `material type` | **0x23C** | 0x23C ✔ |
| peso (recalculado) | 0x120 | — |
| calidad (`t`) | **0x220** | — |
| grado (entero, tooltip) | **0x224** | — |

### 4.2 Cadena de llamadas de la tabla

1. `0x1415DAC00` (inicializador estático) → `0x1408A8F90`.
2. `0x1408A8F90` crea los 4 mapas en `+0x00 / +0x40 / +0x80 / +0xC0` desde
   `0x142134CE0` y escribe 16 entradas con los accessors `0x1408A85B0` /
   `0x1408A8820` (thunks `0x14000F2C7` / `0x1400077A7`).
3. Consumo: `0x140898E90` (carga de armadura: 9 lecturas de material y 8 de
   clase) y `0x140896E20` (precio: 2 y 2).

Para ver las 16 entradas de golpe: `list_xrefs` del thunk `0x14000F2C7` y
`0x1400077A7`; los llamadores de `0x1408A8F90` a partir de `0x1408A9137` son
los insertos, y cada uno va seguido de 6–7 escrituras de literales.

### 4.3 Verificación de un valor

`0x1408A948F` (material A, clave 0) escribe `0.2` en `+0x04`, `0` en
`+0x08/+0x0C/+0x10`, `0.1` en `+0x14`, `1.0` en `+0x18/+0x1C`. Todo con
`MOV dword` de literales IEEE-754. Los valores "raros" del decompilador
(`builtin_strncpy(...,"fff?")`) son `0x3F666666 = 0.9`: leer el hex, no el
texto.

### 4.4 Funciones clave nuevas

| Función | Dirección | Qué hace |
|---|---|---|
| inicializador de la tabla | **0x1408A8F90** | crea los 4 mapas y escribe las 16 entradas |
| inicializador estático | 0x1415DAC00 | llama al anterior + `atexit` |
| destructor | 0x141668E60 | libera los 4 mapas (los nombres de tipo confirman la estructura) |
| **getter de alcance** | **0x140608320** | `longitud · 0.5` |
| approach / alcance | 0x14060A190 | `longitud·0.5 + Personaje[+0x284]` → `0x1402AE900` |
| volumen del golpe | 0x1406087A0 | semilongitud `longitud·0.5` |
| resta de alcance | 0x14060CD20 | `(a+b) − longitud·0.25` |
| tooltip de armadura | 0x1407A1650 | corte/contundente ×100 |
| "Harpoon resistance" | 0x1407A29A9 | perforante **sin** escalar, umbral 1.0 |
| loader de arma de fuego | 0x14043C180 | `range` / `range 1` se interpolan **sin escalar** (no ayuda a fijar la unidad) |

### 4.5 Constantes leídas

| VA | valor | uso |
|---|---|---|
| `0x14167E8D8` | **0.5** | `length → unidades` |
| `0x141682AD8` | **0.01** | `level bonus → t` |
| `0x14168A25C` | **0.9** | tope de corte |
| `0x14168A178` | **0.8** | tope de contundente |
| `0x14167C308` | **1.0** | umbral para mostrar harpoon resistance |
| `0x141684440` | **0.5 (double)** | segundo 0.5 de `0x14060886A` |

### 4.6 Lo que queda abierto (y cómo cerrarlo)

**`Armour+0x220` (calidad).** No se localizó el setter. Camino más corto:
`list_xrefs` del *getter* del grado, o buscar las escrituras de `+0x220` y
`+0x224` en la misma función (será un `setGrade`/`setLevel` del ítem). Mientras
tanto, usar `t = 1.0` es lo seguro: es el valor por defecto del *loader* para
las armaduras sin cobertura y el único que da resistencias no nulas con
`level bonus = 0`.

**Trampas del método** (para el siguiente que barra `.text`): el
`disp_scan.py` da falsos positivos (no valida que el byte anterior sea el
ModRM de verdad); `0x140883760`, por ejemplo, no es una lectura de `+0x230`
sino el centro de una instrucción. Y la tabla de RVAs de 4 bytes en
`0x14219F670` **no** son punteros a función de un vtable: es `.pdata`
(`RUNTIME_FUNCTION`), y por eso "aparecen" los accessors ahí.

---

## 5. Qué debería cambiar `game/scripts/damage.gd` / `constants.json`

Ninguno de estos cambios mete valores inventados: todos salen de §2–§3.

1. **`class_material_resistance()` deja de devolver 0.** Implementar con las
   dos tablas de §2.2/§2.3 y un parámetro `quality: float = 1.0`:

   - `cut   = clamp(clase_cut[class] · lerp(q, mat_cut_A[m], mat_cut_B[m]) + cut_def_bonus·q, 0, 0.9)`
   - `blunt = clamp(clase_blunt[class] · lerp(q, mat_blunt_A[m], mat_blunt_B[m]) + blunt_def_bonus·q, 0, 0.8)`
   - `pierce = lerp(q, mat_pierce_A[m], mat_pierce_B[m]) · pierce_def_mult` (**porcentaje, sin recorte**)

2. **Recortes**: hoy `armor_resistance()` recorta con `resistance_min/max`
   (±0.5). Cambiar a `0..0.9` (corte) y `0..0.8` (contundente) y añadir
   `damage.armour_resist_cap_cut = 0.9` y `..._cap_blunt = 0.8` a
   `constants.json`.

3. **Perforante**: hoy es `1.0 − pierce_def_mult` sumado a un 0. Ahora es un
   **producto** y en escala 0..100: `resistencia_perforante =
   base_% · pierce_def_mult`, y al aplicar el daño dividir entre 100 (o
   normalizar en el consumidor; el *loader* no lo hace). Es el único de los
   tres que **no** lleva factor de clase.

4. **Calidad**: añadir `quality` a `hit()`/`armor_resistance()` con default
   **1.0** (documentar que es `t` = `0.01·level_bonus + Armour+0x220`, probable)
   y propagar el `level_bonus` de `armors.json` (hoy no se usa; rango −10..+10
   en las 144 armaduras).

5. **Slot 8 ("shirt")**: multiplicar las tres resistencias por 0.8 / 0.8 / 0.5
   cuando `slot_raw == 8`. Es una regla del motor, no un dato del registro.

6. **Atletismo, velocidad de combate y sigilo** salen de los mismos mapas (clase
   `+0x10`, `+0x14`, `+0x18`; material `+0x1C`) y luego se multiplican por los
   campos del FCS (`athletics mult`, `combat speed mult`, `stealth mult`). Si
   `equipment.gd` acaba modelando movimiento o sigilo, el dato ya está medido;
   no hace falta inventarlo.

7. **`reach`**: añadir a `weapons.json` (o calcular en el juego)
   `reach_m = 0.05 × reach` **si** se acepta 0.1 m/unidad; si se prefiere no
   fijar la unidad, exponer `reach_units = 0.5 × reach` y elegir la escala en un
   solo sitio (`constants.json`: `world.unit_m = 0.1`, estado "probable").
   Comparar distancias en la misma unidad que `reach_units`, que es lo que hace
   el motor (`0x14060A190`).

8. **`constants.json`**: los topes `cut_damage_1/99` y `blunt_damage_1/99`
   siguen con los valores del FCS (20/100); en memoria son 15/75 (×0.75). Es el
   punto 1 del doc de F y sigue pendiente.

9. **`model_status`**: la tabla clase × material y la escala de `reach` pasan de
   `"hipotesis"` a `"confirmado_ghidra"`; el origen de `+0x220` (calidad) queda
   como `"hipotesis"`.
