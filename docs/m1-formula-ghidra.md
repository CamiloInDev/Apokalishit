# M1 — fórmula del daño: lo que dice el binario (carril F)

> Medido por el **agente F** (Ghidra, análisis estático local) el 2026-11-29 sobre
> `kenshi_x64.exe` (proyecto Ghidra `kenshi`, binario `/kenshi_x64.exe-009699`).
> Direcciones = `0x140000000 + RVA` del build instalado (no coincide con los
> headers de KenshiLib, que son del 1.0.68; ver §2).
>
> Aquí **no hay decompilados ni código de Kenshi**: se describe comportamiento,
> estructura y direcciones. Los volcados y binarios no están en git.
>
> Complementa a [`m1-dano.md`](m1-dano.md) (modelo en `game/scripts/damage.gd`,
> marcado como hipótesis). Este documento dice **qué partes de esa hipótesis
> sobran, cuáles se confirman y cuáles hay que cambiar**.

---

## 1. Resumen ejecutivo

| # | Punto | Estado | Confianza |
|---|---|---|---|
| 1 | **Layout en memoria de `GLOBAL CONSTANTS`** (type 27): 22 campos con su offset exacto, y el *loader* que los rellena | cerrado | **confirmado** |
| 2 | `damage multiplier` (0.75) **se aplica al cargar**, no al final: los topes efectivos son 15 y 75, y el multiplicador global de perforante queda en 0.75 | cerrado | **confirmado** |
| 3 | Estructura de la curva skill→daño: `lerp(mín, máx, t)` con `t` dependiente de la skill y de los multiplicadores del arma | cerrado en forma | **confirmado (forma)** / probable (valores de entrada) |
| 4 | **Corte** usa *skill de arma*; **contundente** usa **fuerza × peso del arma** (no la skill); **perforante** reutiliza la base de corte y suma un término fijo | cerrado | **confirmado** |
| 5 | Estructura del golpe que produce el atacante: 6 flotantes, en orden `cut, blunt, pierce, ?, multiplicador, ?` | cerrado | **confirmado** |
| 6 | Penalización por fuerza insuficiente: el **mínimo** de daño cae a **0.4×** | cerrado | **probable** |
| 7 | **Armadura**: resistencia = `bonus(FCS) + factor(clase) × base(material)`, recortada a **0..0.9 (corte)** y **0..0.8 (contundente/perforante)**; perforante **multiplica** por `pierce def mult` y **no** lleva factor de clase | mecanismo cerrado, **tabla NO extraída** | mecanismo **confirmado** / tabla **sin confirmar** |
| 8 | **Bloqueo**: base 70; los coeficientes por 10 niveles **se guardan ya divididos por 10** (1.2 y 1.5 por nivel) | constantes cerradas, fórmula a medias | **confirmado** (constantes) / **probable** (fórmula) |
| 9 | **reach**: `long.length` se guarda **crudo** (int→float, sin escalar) en el atacante (+0x200); la conversión a distancia de mundo ocurre al usarlo | almacenamiento cerrado, escala **sin confirmar** | almacenamiento **confirmado** / escala **sin confirmar** |
| 10 | **hit location** (qué parte se elige y con qué peso) | **no encontrado** | **sin confirmar** |
| 11 | **stun / bleed**: constantes localizadas y mapeadas (no hay fórmula) | parcial | **probable** |

Lo que **no** se pudo cerrar: la tabla clase×material (los valores), la escala de
`reach` y la fórmula exacta de bloqueo (falta el recorte). En §7 queda el
siguiente paso exacto para cada uno.

---

## 2. Antes de nada: los símbolos de `symbols.csv` no sirven aquí

Los RVA de `KenshiLib` (build 1.0.68) **no caen en la misma función** en el
binario instalado. Comprobado: `CharStats::_calculateBlockChance` (0x884B20 en
los headers) decompila a un `switch` de 39 casos sobre un id de stat, y cinco
símbolos consecutivos del bloque `Gear` (0x8A3AE0–0x8A3B20) caen todos dentro de
**una** función destructora de árbol. Usar los símbolos como pista de *nombre*,
nunca como dirección.

Lo que sí funciona, y es el método de todo este documento:

1. **Cadenas** del ejecutable → dirección (`lea` RIP-relativa).
2. **Cadenas de campo del FCS** (`base block chance`, `cut def bonus`, `length`…)
   referenciadas por el *loader*: el motor **busca los campos por nombre** en un
   mapa clave→valor dentro del registro (`registro + 0x1B8`), con el helper
   `0x1400B0AB0(contenedor, nombre)`. Eso convierte cada nombre de campo en un
   ancla hacia el código que lo consume.
3. **`list_xrefs`** de Ghidra sobre esa dirección → función contenedora →
   `decompile_function` → seguir llamadas.
4. Búsqueda de **desplazamientos de estructura** (instrucciones `MOVSS` con
   `disp32` conocido) para encontrar quién lee/escribe un campo concreto.
5. **Localizar el singleton** de constantes probando qué base hace coincidir más
   offsets conocidos (§3).

`lerp(a, b, t) = (b − a)·t + a` está en **`0x140015B63`** (tres floats de entrada).
`getStat(portador, id…)` está en **`0x1406457E0`**; el `switch` grande que lee el
stat por id es **`0x140884AC0`**.

---

## 3. `GLOBAL CONSTANTS` en memoria (la pieza que faltaba)

El registro `GLOBAL CONSTANTS` (typecode 27) se copia a un singleton del juego al
arrancar. El **loader** es **`0x14086B2B0`** (`param_1` = objeto de constantes,
`param_2` = registro). Es la función que contiene las cadenas `base block chance`
(0x1417220D0), `cut damage 1` (0x141722180), `cut damage 99` (0x141722158),
`damage resistance min/max`, `weight strength diff 1x`…

El singleton está en **`0x142133E20`** (probable, ±4 bytes: se dedujo por
coincidencia de 22 de 22 offsets; §10.3 explica cómo re-confirmarlo en un minuto).

Cada campo es un `float`/`int` de 4 bytes en `0x142133E20 + índice·4`. Índices
**medidos en el loader** (el orden no es el del CSV: es el del struct en runtime):

| idx | offset | campo del FCS | nota |
|---|---|---|---|
| 4 | 0xE30 | `blunt damage 1` | **× 0.75 al cargar** |
| 5 | 0xE34 | `blunt damage 99` | **× 0.75 al cargar** |
| 6 | 0xE38 | `cut damage 1` | **× 0.75 al cargar** |
| 7 | 0xE3C | `cut damage 99` | **× 0.75 al cargar** |
| 8 / 9 | 0xE40 / 0xE44 | `bow damage 1` / `99` | sin escalar |
| 10 | 0xE48 | `pierce damage multiplier` | **× 0.75 al cargar** |
| 11 | 0xE4C | `stumble damage max` | × 0.75 |
| 12 / 13 | 0xE50 / 0xE54 | `damage resistance min` / `max` | ±0.5 sin escalar |
| 14 | 0xE58 | `stun recovery rate` | |
| 15 | 0xE5C | `blood recovery rate` | × 0.1 al cargar |
| 16 | 0xE60 | `attack chance factor` | 0.05 |
| **17** | **0xE64** | **`base block chance`** | **70** |
| **18** | **0xE68** | **`block chance reduction per 10levels`** | **× 0.1 → 1.5 *por nivel*** |
| **19** | **0xE6C** | **`block chance increase per 10levels`** | **× 0.1 → 1.2 *por nivel*** |
| 20 / 21 | 0xE70 / 0xE74 | `degeneration mult 1` / `99` | |
| 23 / 24 / 25 | | `knockout mult 1` / `99` / `time base` | |
| 26 | 0xE88 | `bodypart degeneration rate` | |
| 65 | 0xF24 | `unarmed damage mult` | 1.5 |
| 66 | 0xF28 | `max num attack slots` | |
| 68 | **0xF30** | **`weight strength diff 1x`** | **20.0 (se guarda como float)** |
| 69 | **0xF34** | **`weight strength diff max`** | **1.0** |
| 70 | 0xF38 | `weapon inventory weight mult` | |
| 74 | 0xF48 | `encumbrance base` | 15 |

**Consecuencia 1 (importante para `damage.gd`)**: `damage multiplier` = 0.75 no
es un factor que se aplique al daño final; **se aplica a los cuatro topes
cut/blunt 1 y 99, al multiplicador de perforante y a `stumble damage max` en el
momento de cargar el registro**. En memoria los topes valen **15 y 75** y el
multiplicador global de perforante **0.75**.

**Consecuencia 2**: `block chance ... per 10levels` se guarda **dividido por 10**.
El motor no multiplica por 12/15 y luego divide; trabaja con **1.2 y 1.5 por
nivel de diferencia**. La asimetría (sube 1.2, baja 1.5) es de diseño, no un
error de lectura.

---

## 4. Daño del atacante (corte, contundente, perforante)

Todo el bloque de estadísticas de combate vive en **`0x140882000`–`0x140888000`**
(`CharStats`). Los tres getters son **virtuales** y los llama
`getTotalAttackDamageFor`.

### 4.1 Corte — `0x140883BA0` (`getAttackCuttingDamage`)

Evidencia doble: (a) es el valor que se imprime en el tooltip del arma junto a la
cadena `Weapon cutting damage:` (0x1417266B8, función `0x140892120`);
(b) es el primer flotante del struct que arma `getTotalAttackDamageFor`.

```
t        = (base_arma + skill·cutMult·mulChar) · kTipo / 200
corte    = lerp(minCorte, corte99, t)
```

- `skill` = `getStat(portador, 0x12)` → skill de arma equipada (0–100).
- `cutMult` = multiplicador `float.cut damage multiplier` del arma (0–2).
- `base_arma` = hueco virtual `+0x18` de CharStats (valor base del arma/manos).
- `mulChar` = campo del portador `+0x34`, escrito desde un virtual; multiplicador
  global de combate (1.0 en el caso normal).
- `kTipo` = campo `+0x19C`. Es el **mismo** campo que el loader del arma compara
  con la fuerza disponible (§4.4): o es un multiplicador de tipo, o el umbral de
  fuerza; su papel exacto **no está confirmado**. Se asume multiplicador 1.0.
- `corte99` = `GLOBAL CONSTANTS[7]` (75 en memoria).
- `minCorte` = campo `+0x1AC`, que **no** es el 15 fijo: se calcula al cargar el
  arma (ver §4.4).

El `/200` es la normalización: con `cutMult·mulChar = 2` y skill 100, `t = 1`;
con una katana (`cutMult ≈ 1`) a skill 100, `t ≈ 0.5`. Es decir, **la katana
nunca llega al tope de la curva**: el tope está pensado para armas de
multiplicador 2. Esto contradice la recta `skill/99` de `m1-dano.md` §2.

### 4.2 Contundente — `0x140883C60` (`getAttackBluntPower`)

Segundo flotante del struct de daño. **No usa la skill de arma: usa la fuerza.**

```
t       = (0.5·base_arma + 1.5·fuerza·pesoMult) · mulChar / 200
contund = lerp(minContund, contund99, t)
```

- `fuerza` = `getStat(portador, 1)` (stat 1 = fuerza; coincide con la rama sin
  arma, que también usa el stat 1 más un +10 fijo).
- `pesoMult` = hueco virtual `+0x10` del portador, derivado del **peso del arma**
  (es el mismo valor que en la rama sin arma multiplica a la fuerza).
- `contund99` = `GLOBAL CONSTANTS[5]` (75); `minContund` = campo `+0x1B0`.
- Los coeficientes **0.5 / 1.5** son literales en el código: el peso del arma
  pesa **tres veces más** que la base del arma en la parte contundente.

Esto explica por qué un mazo pega más que una katana en contundente y por qué la
fuerza importa: es exactamente el `weight strength diff` de las constantes.

### 4.3 Perforante — `0x140883D10` (`getAttackPierceDamage`)

Tercer flotante. **Reutiliza la base de corte** (misma expresión
`base_arma + skill·cutMult·mulChar`) y añade un término fijo:

```
perforante = pierceGlobal · (base_arma + skill·cutMult·mulChar) · pierceMult
             + pierceMult · 10
```

- `pierceGlobal` = estático **`0x142133DF8`** (bloque contiguo a las constantes;
  valor de runtime = 0.75 tras el escalado de §3).
- `pierceMult` = campo `+0x1A8` del portador (multiplicador de perforante del
  arma, `float.pierce damage multiplier` proyectado al personaje).
- El `+ pierceMult·10` es un suelo: un arma perforante siempre hace algo aunque
  la skill sea 0. **No hay una curva 1/99 propia para perforante** (confirmado:
  el loader solo guarda `pierce damage multiplier`, no hay `pierce damage 1/99`
  en type 27). La hipótesis de `m1-dano.md` ("perforante usa la base de corte")
  es **correcta**.

### 4.4 Fuerza insuficiente: el mínimo cae a 0.4×

Al cargar el arma (`0x140897F30`, la función que hace `lookup("length")`) se
comparan **dos campos del portador** que se rellenan en ese mismo momento
(`+0x1A0` frente a `+0x19C`, compatibles con *fuerza disponible* frente a *fuerza
requerida* por el peso):

```
si disponible(+0x1A0) <= requerida(+0x19C):
      minCorte   = estático 0x142133DE8
      minContund = (sin tocar)
si no (fuerza insuficiente):
      minContund(+0x1B0) = estático 0x142133DE0
      minCorte(+0x1AC)   = 0.4 × estático 0x142133DE0
```

Es decir: cuando el personaje no llega a la fuerza que pide el peso del arma, el
**suelo** de daño de corte se queda en el **40 %** del normal (y el de contundente
cambia de referencia). `weight strength diff 1x` = 20 y `max` = 1.0 encajan con
la regla comunitaria `fuerza_requerida = 2 × peso_kg` que ya usa el exportador
(`docs/m1-equipo.md` §7): 20 es el grano del penalizador y 1.0 su tope (100 %).
Los dos estáticos (0x142133DE0 / 0x142133DE8) están **fuera** del struct de
constantes (0x40 bytes antes); son copias calibradas hechas al arrancar.

### 4.5 El struct del golpe — `0x1408868B0` (`getTotalAttackDamageFor`)

Rellena seis flotantes en el buffer que le pasan:

| offset | contenido |
|---|---|
| +0x00 | corte (4.1) |
| +0x04 | contundente (4.2) |
| +0x08 | perforante (4.3) |
| +0x0C | 0 (o el reparto sin arma, ver abajo) |
| +0x10 | campo `+0x1A4` del portador (multiplicador de golpe / sangrado) |
| +0x14 | entero `+0x1C0` (índice de técnica o tipo) |

**Rama sin arma** (el portador está en estado "puños", comprobación `+0x1F0 == 5`):

```
r      = lerp(stat01(+0x190)·0.01, 0.25, 1.0)
bruto  = r · (0.9·k·mulChar·K + fuerza·pesoMult + 10)   ; mínimo 1.0
mix    = lerp(r, 1.0, 0.4)
contundente = mix · bruto      ; corte = (1 − mix) · bruto
```

O sea, el golpe desnudo **reparte** el daño entre contundente y corte con una
mezcla que depende de la skill, con un suelo de 10 y un mínimo de 1. Esto no está
en `damage.gd` (hoy aplica 1.5 al contundente y punto).

---

## 5. Armadura: mecanismo confirmado, tabla pendiente

El armazón de stats de una armadura se construye en **`0x140898E90`** (carga el
registro `ARMOUR`; es la misma función que busca `cut def bonus`, `blunt def
bonus`, `pierce def mult`, `cut into stun`, `level bonus`, `part coverage`).
Los valores quedan **cacheados en el objeto**; el tooltip de armadura
(`0x1407A1650`) **no los recalcula**: lee valores ya calculados.

Campos de la armadura ya calculados (offset en **bytes** del objeto; el loader
recibe `param_1` como `int*`, así que `param_1 + 0x45` = byte 0x114 y así):

| offset | qué es | recorte aplicado |
|---|---|---|
| +0x114 | resistencia a **corte** | `clamp(0, 0.9)` |
| +0x118 | resistencia a **perforante** | `clamp(0, 0.8)` |
| +0x11C | **`cut into stun`** (parte del corte que pasa a aturdimiento) | `clamp(0, 1)` |
| +0x22C | resistencia a **contundente** | `clamp(0, 0.8)` |
| +0x120 | **`class`** (enum `ArmourClass`, 0–3) | — |
| +0x23C | **`material type`** (enum `MaterialType`, 0–3) | — |

Los dos últimos son literales: `lookup("class")` escribe en 0x120 y
`lookup("material type")` en 0x23C. **La descomposición clase × material es
literal**: el material da la resistencia base y la clase da un factor que
multiplica.

```
base(material)   = lerp(tablaMatA[material], tablaMatB[material], t)
factor(clase)    = tablaClase[clase]        ; campos +8 (corte) y +0xC (contundente)

corte        = clamp( bonus_corte_FCS        + factor_clase[+8]  · base(material), 0, 0.9 )
contundente  = clamp( bonus_contundente_FCS  + factor_clase[+0xC] · base(material), 0, 0.8 )
perforante   = clamp( pierce_def_mult_FCS    · base(material), 0, 0.8 )
```

Evidencia:

- Dos **mapas hash**, `0x142134DA0` y `0x142134D60`, consultados seguidos con la
  **misma clave** (`&armadura + 0x23C`, o sea el material); el resultado se
  interpola con `0x140015B63`. Son dos tablas por material (probablemente mín/máx
  o dos ejes del material).
- Un tercer mapa, `0x142134CE0`, indexado por `&armadura + 0x120` (la clase),
  devuelve una entrada cuyo `+8` multiplica al corte y `+0xC` al contundente.
  **Ese es el factor de clase**, no de calidad.
- Accesores: `0x1408A8820` (mapas de material) y `0x1408A85B0` (mapa de clase).
  Son `get-or-create` sobre un mapa clave→registro, así que las tablas **están
  pobladas en runtime**, no son arrays de floats en `.rdata` (por eso falló el
  barrido de tablas estáticas 4×4: cero candidatas con referencias desde código).
- Los **mismos** mapas los usa el código de **precio/valor** (`0x140896E20`:
  busca `value`, `class`, `material type`, `part coverage`, `relative price
  mult`, `price mod` y hay un cuarto mapa, `0x142134D20`, también por clase). O
  sea: son tablas de **factores clase × material compartidas por defensa y
  precio**, no cuatro tablas independientes.
- El orden real de operaciones, leído en la función: material → lerp → asignar →
  multiplicar por la clase → sumar el bonus del FCS → recortar.
- `level bonus` se busca justo **antes** de todo esto pero **no entra en ninguna
  de las tres resistencias**: no se ha encontrado dónde se aplica la calidad
  (probablemente en `value`/precio y en la durabilidad, no aquí).
- Los `cut def bonus` / `blunt def bonus` del FCS **se suman** (encaja con la
  descripción "stats are generated by class and material enums" y con que en el
  volcado sean 0.0: son *extra*).

**Corrección importante**: el recorte de la resistencia de armadura **no** es
±0.5. `damage resistance min/max` (±0.5) son otra cosa (resistencia por dureza /
toughness del personaje). La armadura recorta a **0..0.9 / 0..0.8** y **no
permite resistencia negativa**.

**Lo que NO se pudo extraer**: los **valores** de las tablas (4 materiales × 2
tablas + 4 clases × 2 factores ≈ 16 números). Las claves son los enums que ya
están en `armors.json` (`material_type`, `armour_class`) pero los mapas se llenan
en runtime; no hay ningún array de 16 floats contiguo en `.rdata` (se comprobó con
un barrido de 16 floats monótonos en [0,1] con referencias desde código: cero
candidatos). El siguiente paso exacto está en §10.4.

---

## 6. Bloqueo

Constantes confirmadas (§3): base **70**, y por nivel **+1.2 / −1.5** (ya
divididas). La cadena `base block chance` y `block chance increase/reduction per
10levels` se leen en el loader de constantes y nadie más las toca.

Función candidata: **`0x1408837A0`**, que devuelve un *multiplicador* de bloqueo:

```
base_arma = campo del arma +0x70

si (portador en estado "sin arma / derribado / KO"):
        resultado = 70 · base_arma
si (rasgo concreto del portador):
        resultado = (1 + (1 − ratio)·1.5) · base_arma
si (otro rasgo):
        resultado = ratio_arma · base_arma
si no:
        resultado = 0.8 · base_arma
```

- `ratio` = campo `+0x190` del portador (0–1), el mismo que usan las velocidades
  de ataque/bloqueo.
- El `70` sin normalizar aparece como **chance en porcentaje**, y el
  `(1 + (1−x)·1.5)` es un factor con el coeficiente de **reducción** por nivel:
  a `x = 1` no penaliza, a `x = 0` multiplica por 2.5.
- La misma expresión aparece en el tooltip de modificadores del personaje con la
  etiqueta **"Encumbrance effect:"**, y la base 70 con **"Resting/KO state:"**.

**Interpretación (probable, no confirmada)**: la probabilidad de bloqueo es

```
chance = 70 + 1.2·(defensa − ataque)        si defensa > ataque
chance = 70 − 1.5·(ataque − defensa)        si ataque > defensa
```

con un **multiplicador por arma** encima y un recorte que **no se ha encontrado**
(la función candidata devuelve multiplicadores, no el porcentaje final; el
recorte a 0..100 debe estar en `CombatClass::canBlock` / `checkForNeedBlock`, que
son los que consumen el resultado).

Que los coeficientes sean **por nivel** y no "por 10 niveles con división" explica
la asimetría: 1.2 sube, 1.5 baja; con un diferencial de 20 niveles el que va por
delante gana +24 puntos y el que va por detrás pierde 30.

---

## 7. `reach`: qué se sabe y qué falta

**Confirmado**: al cargar el arma (`0x140897F30`) se hace `lookup("length")` y el
valor se guarda **crudo**, sin ninguna escala:

```
campo +0x200 (float)  =  (float) valor_entero_de_long.length
```

O sea: katana = **21.0**, elefante = **80.0**, tal cual el volcado. **La escala a
metros no está en el almacenamiento**: se aplica al comparar distancias.

Pistas para el siguiente paso:

- El arma de fuego sí tiene un conversor dedicado: `Gear::getRangeInUnits` existe
  en los headers (0x434700 en el .68) y el loader de `GunClass` interpola
  `"range"` / `"range 1"` por calidad. Si el arma cuerpo a cuerpo reutiliza ese
  mismo camino, la escala estará ahí.
- Candidata exacta a mirar: la función que **lee +0x200** y multiplica por una
  constante. Receta en §9: `disp_scan.py 0x200`, quedarse con las que caen en la
  zona de combate (`0x14043xxxx`–`0x14044xxxx`, `0x14060xxxx`) y descartar las de
  UI. Las constantes plausibles son 0.01 (cm→m) o 0.1 (dm→m).
- En los headers, `CombatClass::weaponReach` está al lado de `canBlock` y
  `getCurrentWeaponLength`; en este build el bloque `CombatClass` está en
  `0x140607xxx`–`0x14060Axxx` (zona de `blockState`/`_blockHit`), así que
  `weaponReach` debería estar en ese vecindario.
- **No depende de la raza por lo que se ve**: el valor guardado es el del arma sin
  corregir por altura; si la raza influye, lo hace en el hueso de origen del
  ataque, no en `length`.

---

## 8. Hit location, stun y sangrado

- **Hit location**: **no encontrado**. No hay pesos de probabilidad de impacto en
  el FCS (`LOCATIONAL_DAMAGE`, type 16, solo da banderas por parte: afecta
  skills, KO, mutilación) y no se localizó la elección de parte en el binario. Lo
  que sí está mapeado son las **constantes** que entran después:
  - `cut into stun` → +0x11C de la armadura (recorte 0..1): fracción del corte que
    se convierte en aturdimiento de esa pieza.
  - `blunt permanent organ damage`, `extra blood loss from bodyparts`,
    `immediate blood loss`, `bleed rate` (×0.1), `bleeding clot rate`,
    `knockout mult 1/99`, `knockout time base`, `stun recovery rate`,
    `bodypart degeneration rate` — todas en el singleton de §3.
- **Stun**: la vía es `cut into stun` (armadura) + `stun recovery rate`; el
  aturdimiento por contundente parece ir por `knockout mult` (probable).
- Conclusión honesta: hay **constantes** para stun y sangrado, pero **no** hay
  fórmula ni pesos de parte; eso queda para una segunda pasada de Ghidra sobre
  `MedicalSystem` (bloque `0x140643xxx`–`0x140646xxx`, donde están `applyDamage`,
  `updateDamageState` y `applyWearDamage`).

---

## 9. Qué debería cambiar `game/scripts/damage.gd`

Ordenado por impacto. Ninguno de estos cambios mete valores inventados: todos
salen de §3–§6. Los que dependen de la tabla (punto 3) siguen devolviendo 0 hasta
que se extraiga.

1. **Recorte de resistencia de armadura: 0..0.9 / 0..0.8, y sin negativos.**
   Hoy `armor_resistance()` recorta a `resistance_min/max` (±0.5) de las
   constantes. Esos ±0.5 son la resistencia por dureza del personaje, **no** la de
   la armadura. Cambiar a: corte `clamp(x, 0.0, 0.9)`, contundente y perforante
   `clamp(x, 0.0, 0.8)`. Añadir esos dos topes a `constants.json` como
   `damage.armour_resist_cap_cut = 0.9` y `..._blunt_pierce = 0.8` (medidos, no
   inventados).

2. **Perforante: multiplicar, no restar.** Hoy
   `armor_resistance()` hace `1.0 - pierce_def_mult` y lo trata como bonus. El
   motor **multiplica** la resistencia base por `pierce def mult`
   (`res_perforante = base × pierce_def_mult`, recortada a 0..0.8). Cambiar la
   rama `"pierce"` a un multiplicador y dejar el `+ bonus` solo para corte y
   contundente. Y en `weapon_damage()`, el perforante no es "base de corte ×
   pierce": es `pierceGlobal · (base + skill·cutMult·mul) · pierceMult +
   pierceMult·10` (el `+10·pierceMult` es un suelo que hoy falta).

3. **`skill_factor`: quitar la recta 1..99.** El motor no interpola por
   `(skill−1)/98`: usa `t = (base_arma + skill·cutMult·mulChar·k)/200` y luego
   `lerp(min, max, t)`, con `min` dependiente del arma y de la fuerza (§4.4).
   Efecto observable: **una katana a skill 100 no llega al tope de la curva**
   (t ≈ 0.5), mientras que un arma de `cutMult = 2` sí. Si se quiere conservar la
   API, dejar `skill_damage(kind, skill, consts)` pero pasarle también
   `weapon.damage[kind]` y un `weapon_base` nuevo, y documentar que
   `weapon_base`/`mulChar` se asumen 0/1.0 hasta medirlos (son las dos únicas
   entradas numéricas de la fórmula del atacante que no se leyeron del binario).

4. **Contundente escala con fuerza, no con la skill de arma.** Añadir un
   parámetro `strength` a `weapon_damage()`/`hit()` y usar
   `t = (0.5·base_arma + 1.5·fuerza·pesoMult)·mulChar/200`. `pesoMult` sale del
   peso del arma (campo derivado `strength_required` de `weapons.json`), y
   conviene exponer `strength_factor()` con la regla de §4.4: si
   `fuerza < 2 × peso_kg`, el **mínimo** de daño de corte baja a `0.4 ×`.
   Eso convierte la regla `strength_required = 2 × weight` (hoy aislada en
   `STRENGTH_PER_KG`) en algo que el modelo **usa**.

5. **Golpe desnudo: reparto corte/contundente, no solo contundente.** La rama sin
   arma produce `bruto = r·(…+fuerza·pesoMult+10)` con mínimo 1.0 y lo reparte
   `contundente = mix·bruto`, `corte = (1−mix)·bruto`,
   `mix = lerp(r, 1.0, 0.4)`, `r = lerp(skill01, 0.25, 1.0)`. Hoy
   `weapon_damage({})` solo devuelve contundente × 1.5. Cambiarlo (el 1.5 de
   `unarmed damage mult` sigue siendo válido como multiplicador global).

6. **`block_chance`: mantener la forma, añadir el multiplicador de arma y el
   tope pendiente.** La fórmula de `damage.gd` (`base + (def−atk)/10 · 12|15`) es
   **equivalente** a la del motor (1.2 / 1.5 por nivel), así que no hay que
   tocarla: solo documentar que 12/15 ya vienen divididos por 10 en memoria y que
   falta el multiplicador por arma (campo +0x70 del arma) y el recorte final
   (`0..100` es lo razonable pero **no está medido**).

7. **`cut_into_stun`**: usarlo. `armors.json` ya lo trae (0..1) y el motor lo
   aplica recortado a `[0,1]`. Añadir a `hit()` un campo `stun` =
   `corte_final × cut_into_stun` de la armadura de la parte.

8. **`model_status`**: pasar de `"hipotesis"` a dos estados. Lo que queda
   confirmado (estructura de corte/contundente/perforante, el 0.75 en los topes,
   los recortes 0.9/0.8, el multiplicar del perforante, 1.2/1.5 por nivel) puede
   marcarse `"confirmado_ghidra"`; lo que sigue en el aire (tabla clase×material,
   `weapon_base`, `mulChar`, escala de reach, recorte de bloqueo) queda
   `"hipotesis"` y el test de invariantes sigue igual.

---

## 10. Cómo reproducir la búsqueda

Todo es análisis estático local; el MCP de Ghidra (`http://127.0.0.1:8765/mcp`)
responde `decompile_function`, `list_xrefs`, `search_symbols_by_name`,
`read_bytes`. **`search_strings` y `search_code` no están disponibles**: el
servidor tiene el índice de cadenas sin construir (`strings_indexed: false`), así
que las cadenas se buscan leyendo el PE en local (script auxiliar, ver abajo).

### 10.1 Cadenas y funciones, por dirección

| Cadena | VA | Quién la usa |
|---|---|---|
| `base block chance` | 0x1417220D0 | loader de constantes 0x14086B2B0 |
| `cut damage 1` / `99` | 0x141722180 / 0x141722158 | idem |
| `block chance increase/reduction per 10levels` | 0x141722070 / 0x1417220A0 | idem |
| `damage resistance min` / `max` | 0x141722208 / 0x141722228 | idem |
| `weight strength diff 1x` | (mismo bloque 0x1417220xx) | idem |
| `cut def bonus` | 0x141727670 | loader de armadura 0x140898E90 |
| `blunt def bonus` | 0x141727640 | idem |
| `cut into stun` | 0x141727630 | idem |
| `level bonus` | 0x141727680 | idem |
| `length` | 0x1416D7758 | loader de arma 0x140897F30 |
| `Weapon cutting damage:` | 0x1417266B8 | tooltip de arma 0x140892120 |
| `Cut resistance` | 0x141714DC0 | tooltip de armadura 0x1407A1650 |
| `material type` / `class` | (bloque 0x141722xxx) | loader de armadura 0x140898E90 |
| `Weapon weight:` | 0x141726B88 | tooltip de arma |

### 10.2 Funciones clave

| Función | Dirección | Qué hace |
|---|---|---|
| `lerp(a,b,t)` | 0x140015B63 | (b−a)·t + a |
| `getStat` | 0x1406457E0 | stat por id (0..100) |
| switch de stats | 0x140884AC0 | lee el campo del id |
| **loader de constantes** | **0x14086B2B0** | llena el singleton 0x142133E20 |
| **getAttackCuttingDamage** | **0x140883BA0** | corte (§4.1) |
| **getAttackBluntPower** | **0x140883C60** | contundente (§4.2) |
| **getAttackPierceDamage** | **0x140883D10** | perforante (§4.3) |
| **getTotalAttackDamageFor** | **0x1408868B0** | struct de 6 flotantes (§4.5) |
| **loader de arma** | **0x140897F30** | `length` +0x200, mínimos +0x1AC/+0x1B0 |
| **loader/stat de armadura** | **0x140898E90** | +0x114/+0x118/+0x11C/+0x22C; claves +0x120/+0x23C |
| accesor de tablas de material | 0x1408A8820 | clave `armadura+0x23C` (material) |
| accesor de tabla de clase | 0x1408A85B0 | índice `armadura+0x120` (clase) |
| bloqueo (multiplicador) | 0x1408837A0 | §6 |
| tooltip de arma | 0x140892120 | etiqueta↔getter (§4.1) |
| tooltip de armadura | 0x1407A1650 | lee 0x114 y 0x11C (cacheados) |

### 10.3 Técnicas (scripts auxiliares)

Los tres helpers están versionados en `scripts/ghidra/` (`pe_xref.py`,
`disp_scan.py`, `find_singleton.py`); son ~40 líneas cada uno y se rehacen en un
minuto:

1. **`pe_xref.py str|grep "texto"`** — parsea cabeceras PE, busca cadenas ASCII y
   devuelve `VA = 0x140000000 + RVA`. Con `ref <RVA>` lista los `lea` RIP-relativos
   (REX + `0F`/`8D` + ModRM mod=00 rm=101 + disp32) que apuntan a esa VA. Sirve
   porque las cadenas **no** están en una tabla de punteros: solo se usan por
   `lea` desde código.
2. **`find_singleton.py`** — recoge todas las referencias RIP-relativas de `.text`
   a una ventana de datos y prueba qué base hace coincidir más offsets conocidos
   (con los 22 índices de §3). Fue lo que dio `0x142133E20`.
3. **`disp_scan.py <disp>`** — busca `MOVSS`/`MOVSD` cuyo `disp32` es el dado
   (`0x1AC`, `0x200`, `0x114`…). Sirve para encontrar quién lee/escribe un campo
   de estructura; es lo que llevó del tooltip (offset 0x45 de un `float*`) al
   armazón real (byte 0x114 del objeto).

### 10.4 Próximos pasos exactos

- **Tabla clase×material** → los tres mapas se llenan en runtime. Ya se sabe qué
  entra en cada uno (`MaterialType` 0–3 y `ArmourClass` 0–3, §5) y qué sale
  (`float` por material, `(cut, blunt)` por clase). Falta el **relleno**:
  buscar quién **inserta** en `0x142134DA0` / `0x142134D60` / `0x142134CE0` /
  `0x142134D20` (referencias fuera de `0x140897xxx`–`0x14089Axxx`); si el relleno
  es un bucle sobre un array estático de 16 floats, ese array es la tabla y se lee
  directo. Alternativa cara pero segura: con el juego en marcha, volcar los mapas
  con un debugger (16 entradas).
- **Escala de `reach`** → `disp_scan.py 0x200`, filtrar por la zona de combate y
  mirar la constante que multiplica. Comprobar contra una pareja conocida
  (wakizashi 16 / katana 21 / elefante 80) y el alcance real en la arena.
- **Recorte de bloqueo** → xrefs de `0x1408837A0` y leer
  `canBlock`/`checkForNeedBlock` (`0x140607B70`/`0x140607C50` en el .68, en este
  build en torno a `0x140607xxx`–`0x14060Axxx`).
- **Hit location / stun** → `MedicalSystem` (`0x140643xxx`–`0x140646xxx`):
  `applyDamage` y `updateDamageState`.

---

## 11. Términos y límites

- No se ha ejecutado el juego: todo es estático. Los **valores** de los estáticos
  del bloque `0x142133Dxx`/`0x142133Exx` son **0 en el fichero** (se rellenan al
  arrancar), así que los números entre paréntesis (15/75, 0.75, 1.2, 1.5) salen
  de combinar el *loader* con el registro `GLOBAL CONSTANTS` medido en
  `type_27.csv`, no de leer memoria en caliente.
- Eso deja **dos incógnitas numéricas** en la fórmula del atacante: `base_arma`
  (hueco virtual +0x18) y `mulChar` (+0x34). Se asumen 0 y 1.0; si alguno no lo
  es, la curva de corte se desplaza.
- Las direcciones son de este build. Si el juego se actualiza, hay que repetir
  §10.1 (las cadenas cambian de sitio) antes de dar nada por bueno.
