# M1 — tercera pasada de Ghidra: `MedicalSystem`, localización de golpe, stun y sangrado

> Medido por el **agente X** el 2026-11-29 sobre `kenshi_x64.exe` (proyecto Ghidra
> `kenshi`, binario `/kenshi_x64.exe-009699`). Direcciones = `0x140000000 + RVA`
> del build instalado.
>
> Aquí **no hay decompilados ni código de Kenshi**: se describe comportamiento,
> estructura, direcciones y números. Complementa
> [`m1-formula-ghidra.md`](m1-formula-ghidra.md) (§8 dejó `hit location`, stun y
> sangrado abiertos) y [`m1-formula-ghidra-2.md`](m1-formula-ghidra-2.md).

---

## 1. Resumen ejecutivo

| # | Punto | Estado | Confianza |
|---|---|---|---|
| 1 | **No hay tirada ni pesos por parte**: `MedicalSystem` recibe la parte como argumento; no usa `rand()` en ningún sitio | cerrado | **confirmado** |
| 2 | La parte la elige el **atacante**, con el campo `limb` de cada variante de `COMBAT_TECHNIQUE` (0–4; **4 = sin parte concreta**) | cerrado el dato, no el resolutor | **confirmado (dato)** / pendiente (resolutor) |
| 3 | El volumen de golpe es **geométrico** (caja orientada de `0.5·length`, ±15 en Y, +9 de margen, mínimo 100 unidades) y `attack direction` 2/3 la remodela | cerrado | **confirmado** |
| 4 | **Capacidad por parte**: `max = base × factor × virtual(personaje) − offset`; `base` por defecto **100**, no es una tabla del FCS | cerrado | **confirmado** |
| 5 | **HP, desgaste y curación son tres bolsas separadas** (`+0x40`, `+0x44`, `+0x4C`); el ratio de salud es `(HP − desgaste + curación)/max` | cerrado | **confirmado** |
| 6 | **Inservible** = HP < 0; **pierna/brazo deshabilitado** y **derribo** los decide el *bitmask* `collapse part` | cerrado | **confirmado** |
| 7 | **KO por sangre** a sangre ≤ **−25**; el “blood loss KO” arranca un temporizador de `rand(0.25,2)·lerp(t, 60, 10)` s | cerrado | **confirmado** |
| 8 | `knockout time base` (30 s) **no tiene lector directo** en `.text`; tampoco `knockout mult 1/99`, `degeneration mult`, `bodypart degeneration rate` | nuevo | **confirmado (ausencia)** |
| 9 | **Stun**: no hay acumulador por parte. El único uso de `stumble damage max` es el extremo alto de un `lerp` que **resta** de un float del objetivo golpeado (`+0x118`); a los robots (`clase 12`) se les multiplica por `stun recovery rate` | mecanismo cerrado, semántica **no** | **confirmado (aritmética)** / pendiente (significado) |
| 10 | **Sangrado**: `sangre/s = (k·Σ peso_por_parte + efectos temporales) · k′ · 1.2 · race[+0x5C]`; el peso por parte sólo existe con la parte destruida (`0.002·|daño|`) | forma cerrada | **probable** |
| 10b | **Duración del KO por sangre**: `75 s + Σ` términos por herida; al expirar se rearma a `rand(0.25,2)·lerp(t,60,10)` s; **`KO mult` alarga la caída**, no el umbral | cerrado | **confirmado** |
| 11 | **`bleed mult` del arma** (`WEAPON`, katana 1.1 / mazas 0.3) existe y **el modelo no lo usa** | cerrado | **confirmado** |
| 12 | **Severance**: no localizado el lector; el umbral “−100” del texto de la opción coincide con `HP < −capacidad` | abierto | **probable** |

Lo que **no** se cerró: el resolutor `limb → HealthPartStatus` (la función virtual
`+0x1F0` del personaje), el significado exacto de `+0x118`, el lector de
`knockout time base` y la tabla de factores de capacidad por anatomía
(`RACE.combat anatomy`, que no está en nuestros volcados).

---

## 2. El bloque `MedicalSystem` (mapa de trabajo)

Todas las funciones caen en `0x140643xxx`–`0x140652xxx`. La tabla es la que
necesita el siguiente que entre; **no hay nombres de símbolo**, los nombres son
descriptivos y salen del comportamiento.

| Función | Qué hace |
|---|---|
| **`0x14064D0E0`** | **constructor de `HealthPartStatus`** (lee el registro `LOCATIONAL_DAMAGE`) |
| **`0x14064DD10`** | **construye la anatomía**: recorre `RACE.combat anatomy` y crea un `HealthPartStatus` por entrada |
| **`0x140644A70`** | **`applyDamage(parte, vec4)`**: mueve HP y desgaste y recalcula el ratio |
| `0x140646C80` | daño ambiental (ácido): 75 % a HP, 25 % a desgaste, por partes |
| `0x140647010` | daño ambiental en los pies (ácido), 20 % del valor |
| **`0x140644450`** | **puede andar / está destruida** (devuelve 0/1/2) |
| **`0x140649320`** | **`updateDamageState`**: derribo, miembros deshabilitados, KO por sangre |
| `0x140644E60` | agrega el estado global (peor parte, peor ratio, penalización por sangre) |
| `0x1406440A0` | **sangre máxima** (lerp entre `min blood` y `max blood` de la raza) |
| **`0x140646140`** | **`updateBlood(dt)`**: sangrado, recuperación, KO por sangre |
| `0x1406447D0` | fija el **temporizador de KO por sangre** (`+0xA0`) |
| `0x140644980` | variante de la anterior con factor externo y suelo **3.0** |
| `0x140644B00` | peso de sangrado **de una parte** |
| `0x140644680` | suma de `parte[+0x38]·parte[+0x3C]` sobre todas las partes |
| `0x140649A00` | aplica daño a las bolsas de las partes + llama al “stun” |
| `0x14064D800` | igual, con filtro por raza (robot/humano) y sangre |
| `0x140649D50` | **primeros auxilios**: sube la bolsa de curación `+0x4C` |
| `0x140644250` | **“stun”**: resta de `+0x118` (ver §5) |
| `0x140644320` | incapacitado por ratio de salud / umbral secundario |
| `0x140644170` | consulta el conjunto de “miembros deshabilitados” (ids 0–3) |
| `0x140652000` | tick global: decalcos de sangre, muerte, regeneración de sangre |

Y el carril del atacante:

| Función | Qué hace |
|---|---|
| **`0x1406684C0`** | loader de `COMBAT_TECHNIQUE` (aquí entra `limb`) |
| **`0x1406087A0`** | construye el **volumen del golpe** y recoge los objetos que toca |
| **`0x14060A2F0`** | aplica daño a cada objeto golpeado (usa `power` y `limb`) |
| **`0x14060A590`** | orquesta el ataque: elige variante, llama a los dos anteriores |
| `0x140666780` | rama especial de daño con `limb ≠ 4` |
| `0x14033C5A0` | puente ataque → `MedicalSystem` (`personaje + 0x458`) |

---

## 3. Punto 1 — elección de parte (*hit location*)

### 3.1 Lo que **no** existe

- **No hay tirada.** En todo el bloque médico (`0x140643xxx`–`0x140652xxx`) la
  única función que llama a `rand()` es `0x140652000` y lo hace para los
  decalcos de sangre (posición y radio), no para elegir parte. Comprobado
  cruzando los 112 llamadores del `rand01` (`0x1409B1C10`): en ese rango solo
  aparecen `0x1406415E0` (varianza de daño `rand·0.4+0.01`), `0x14064EDC0` y
  `0x140652000`.
- **No hay pesos en el FCS.** `LOCATIONAL_DAMAGE` (type 16) no tiene ningún
  campo de probabilidad; ya lo dijo F y se confirma leyendo el esquema completo
  (13 campos, ninguno de peso).
- `MedicalSystem` **nunca elige**: la parte llega como parámetro. En
  `0x14033C5A0` es `*(ataque + 0x80)` y se pasa tal cual a
  `0x14064D800(víctima.MedicalSystem, daño, parte, mult, atacante)` y a
  `0x140649A00(...)`.

### 3.2 Lo que sí existe: `limb` por variante de técnica

El loader `0x1406684C0` construye un **vector de variantes** dentro de la
técnica: contador en `+0xB8`, datos en `+0xC0`, **registro de 20 bytes**:

| off | campo FCS | notas |
|---|---|---|
| +0x00 | `attack direction N` | 1–3 |
| +0x04 | `power N` | entero × 0.01 (0–1) |
| +0x08 | `anim blocked frame N` | normalizado por `num frames` |
| +0x0C | `anim stop frame N` | idem |
| **+0x10** | **`limb N`** | **por defecto 4** |

Evidencia: los cinco campos se escriben seguidos en el bucle de
`0x1406684C0` (`"attack direction "`, `"power "`, `"limb "`, `"anim blocked
frame "`, `"anim stop frame "` + índice), y **antes** de leerlos se ponen los
valores por defecto `{direction 1, power 100 (×0.01 = 1.0), blocked frame 1.0,
limb 4}` — de ahí que los 16 registros de `combat_techniques.csv` traigan
`limb 1 = limb 2 = 4`. La cadena es
`"limb "` en `0x1416FCF70` (minúsculas, con espacio) y se concatena con el
número de variante; por eso no aparece `"limb 1"` como literal.

Uso confirmado del campo:

- `0x1406087A0` lee `+0x00` (`attack direction`) de la variante elegida y, si
  vale 2 o 3, **remodela la caja del golpe**.
- `0x140666780` compara `records[variante].limb == 4` y **devuelve 0** (no
  aplica daño): 4 significa “sin parte concreta”.
- `0x14060A2F0` pasa el `limb` a la función virtual `+0x1F0` del personaje
  golpeado, junto con el struct de daño, el atacante y la técnica:
  es **el** punto donde el motor resuelve “qué parte”.

### 3.3 El volumen del golpe (lo que sí depende de la geometría)

`0x1406087A0` (ya citada por N como “volumen del golpe”) construye una caja
orientada con estos números, todos literales:

```
semilongitud   = 0.5 · arma[+0x200]                   # length crudo
origen         = arma_origen + 0.25 · length + personaje[+0x1A0]   # dirección de ataque
alto (Y)       = ±15 unidades alrededor del hueso de origen
margen         = +9 unidades
largo mínimo   = 100 unidades
si attack_direction ∈ {2,3}:  la caja pasa a (13, 8, semilongitud)
```

Después lanza una consulta de física (`0x1407862E0`, máscara `0x14`) y filtra
los objetos por tipo, por “¿es el que empuña?” y por la llamada
`+0x3F0(objeto)`. **Lo que devuelve es una lista de objetos, no de partes**:
las partes no salen de aquí.

Conclusión sobre la pregunta del enunciado:

- **Altura/ángulo del arma**: sí, pero **geométricamente** — la caja se estira
  con `length`, se desplaza `0.25·length` en la dirección del golpe y cambia de
  forma con `attack direction` (2/3 la rehacen como (13, 8, semilongitud)). No
  hay una altura de objetivo explícita ni “zona alta/baja” en el cálculo.
- **Raza**: no entra en el volumen; entra en la anatomía (qué partes existen y
  su capacidad) y en `personaje[+0x1A0]`/`[+0x284]` (origen de hombro).
- **Hueso golpeado**: es el criterio real si los colisionadores son por
  miembro (ragdoll), pero **no se ha podido confirmar** que la parte salga del
  hueso: el resolutor está en la virtual `+0x1F0` del personaje y no se
  localizó (ver §8).

### 3.4 Qué implementar mientras tanto

El `PART_CYCLE` determinista de `arena_model.gd` **no es peor** que el motor en
la práctica: el motor tampoco tira dados. Lo que sí se puede hacer medido:

1. Añadir `limb` a `combat.json` (ya está en el FCS: `limb 1`, `limb 2`) y
   usarlo como **filtro**: si `limb != 4`, la parte se restringe a ese
   `body part type` (0 torso, 1 pierna, 2 brazo, 3 cabeza) y, dentro del tipo,
   se elige por lado.
2. `low strike` (bool) está a 0 en **las 16 filas** de `combat_techniques.csv`,
   así que hoy no sirve de sesgo; si se exportan las 44 técnicas completas (o
   las de los mods) sí se puede usar como sesgo hacia piernas.
3. Dejar de llamarlo “pesos”: es una **restricción de técnica**, no una
   probabilidad.

---

## 4. Punto 2 — capacidad y umbrales por parte

### 4.1 `HealthPartStatus`: layout medido

Constructor `0x14064D0E0` (offsets en bytes del objeto):

| off | tipo | qué | origen |
|---|---|---|---|
| +0x00 | ptr | registro `LOCATIONAL_DAMAGE` | parámetro |
| +0x08 | int | **`body part type`** (0 torso, 1 pierna, 2 brazo, 3 cabeza) | FCS |
| +0x10 | ptr | `MedicalSystem` dueño (su `+0xC8` = conjunto de miembros deshabilitados) | parámetro |
| +0x18 | ptr | objeto raíz (de ahí `vtable+0xD0` = raza) | parámetro |
| +0x20 | int | **lado**: 1 izquierda / 2 derecha | derivado de `collapse part` |
| +0x28 | ptr | miembro temporal o robótico instalado | — |
| +0x31 | bool | **`collapses`** | FCS |
| +0x32 | bool | **`death`** | FCS |
| +0x34 | float | **`KO mult`** | FCS |
| **+0x40** | float | **HP** (arranca en el máximo) | calculado |
| **+0x44** | float | **desgaste** (daño que no se cura andando) | 0 |
| **+0x48** | float | **daño acumulado de golpes** (se recorta al máximo) | 0 |
| **+0x4C** | float | **curación temporal** (kit / entablillado) | 0 |
| +0x50 | float | offset restado al máximo | 0 |
| **+0x54** | float | **base de capacidad** (si < 1.0 → **100.0**) | parámetro |
| **+0x58** | float | **factor de capacidad** de la entrada de anatomía | parámetro |
| **+0x5C** | float | factor del personaje = `personaje->vtable[0x238]()` | virtual |
| **+0x60** | float | **ratio de salud** (0..1) | calculado |

```
capacidad = parte[+0x54] · parte[+0x58] · parte[+0x5C] − parte[+0x50]
ratio     = ((HP − desgaste) + curación) / capacidad
```

La misma expresión de `capacidad` aparece **siete veces** (constructor,
`0x140644A70`, `0x140644450`, `0x140644E60`, `0x140649A00`, `0x140649320`,
`0x140649D50`): no es un campo guardado, se recalcula siempre. Si el desgaste
sube, el máximo **no** cambia: lo que baja es el ratio (de ahí el texto del
juego *“The maximum health of the limb will also degrade as it takes damage”*,
que describe el efecto, no el campo).

**Consecuencia fuerte para el modelo**: **no existe una tabla de vida por
parte**. `base` es 100 por defecto y `factor` viene de la entrada de
`RACE.combat anatomy` de esa raza — un dato que **no está en nuestros volcados**
(`RACE` tiene `combat anatomy` como referencia y el dump no la resuelve). Es
decir: la diferencia de aguante entre cabeza, pecho y pierna **no es un número
del FCS**, es `100 × factor(raza, parte) × virtual(personaje)`.

### 4.2 Aplicación del daño: `0x140644A70`

Recibe un vector de **4 flotantes** y una parte:

```
HP       −= v[2] + v[0] + k·v[1]
desgaste += (1 − k)·v[1] + v[3]
ratio     = ((HP − desgaste) + curación) / capacidad        (k = estático 0x142133ED0)
```

Evidencia cruzada:

- El daño ambiental por ácido (`0x140647010`) pone el valor en `v[1]` al 20 %
  (`v = (0, x, 0, 0)`), y el de inmersión (`0x140646C80`) reparte 75/25 entre
  HP y desgaste con el mismo `k`.
- `0x140666780` (rama con `limb ≠ 4`) construye el vector con pares
  `corte/contundente` explícitos: `(2,2,0,0)` para el tipo 1, `(5,1,0,0)` para
  el 5 y `(1,1,0,0)` para el 6, escalados por `(1 − t)` con
  `t = (fuerza/100 + stats[+0x90]·stats[+0x34]/100)/2`.

O sea: el motor tiene **dos bolsas de daño** (HP y desgaste) y una de
**curación temporal**, y el `cut/blunt/pierce` del atacante entra por `v[0..3]`
según el tipo de golpe. El mapeo exacto `cut→v[0]`, `blunt→v[1]`, etc. está
**parcialmente** confirmado (el ácido usa `v[1]` = contundente, y los pares del
golpe desnudo son corte/contundente); el reparto `k` entre HP y desgaste **no**
tiene valor leído (el estático está a cero en el fichero).

### 4.3 Umbrales (lo que hace que una parte “no sirva”)

| Umbral | Efecto | Evidencia |
|---|---|---|
| `HP < 0` | “no puedes luchar ni andar bien” (texto del juego); la parte entra en los recuentos como herida | `0x140644E60` usa `HP − desgaste < 0`; texto en `0x14173AE70` |
| `HP < −capacidad` | **miembro perdido / no puede sostenerse**; `0x140644450` devuelve 2 y `0x140649320` dispara derribo | comparación literal con `−(capacidad)`; el texto de la opción dice “−100” y la capacidad por defecto es 100 |
| `+0x60` del `MedicalSystem` < 0.1 | **incapacitado** (y un segundo umbral en `(100 − v·k)/100`) | `0x140644320`, llamado desde `0x140649320`. Ojo: es un ratio 0..1 del **objeto médico**, no de una parte (candidato: el peor ratio de parte) |
| `sangre ≤ −25` | **KO por sangre** (marca `+0x163`) | `0x140646140` y `0x140649320`, literal `−25.0` |
| `temporizador de sangrado (+0xA0) > 0` | **incapacitado** | `0x140649320`: `if (+0xA0 > 0) → +0x161 = 1` |

### 4.4 Derribo y miembros: `collapse part` es un *bitmask*

`0x140649320` lee **`collapse part` del registro en runtime**
(`lookup("collapse part")` sobre el `LOCATIONAL_DAMAGE` de la parte) y actúa:

| bit | parte (según `type_16`) | efecto |
|---|---|---|
| `0x01` | Head / Chest / Stomach | ninguno directo (marca de torso) |
| `0x02` | Right Arm (y Right Foreleg) | deshabilita el miembro derecho |
| `0x04` | Left Arm (y Left Foreleg) | deshabilita el miembro izquierdo |
| `0x10` | Right Leg | **derribo** (estado 2 = prono) + miembro derecho |
| `0x20` | Left Leg | **derribo** + miembro izquierdo |

Y el constructor usa **el mismo campo para deducir el lado** (`+0x20` = 1 si el
bit es 4 o 0x20, 2 si es 2 o 0x10). Con eso, el índice de miembro que consulta
`0x140644170` queda: `0`/`1` = piernas, `2`/`3` = brazos.

Esto cierra el `PROVISIONAL_LEG_MOVE`: **el cojeo no es un multiplicador de
velocidad**, es que la pierna se **deshabilita** (bits 0x10/0x20) y el personaje
pasa a estado prono. Un `affects move speed` de 0.0 en `type_16` es coherente
con eso.

### 4.5 Duración del KO y del tambaleo

- `knockout time base` = **30 s** (`type_27`). Se guarda en `constantes + 0x64`
  (`0x142133E84`) y **no tiene ninguna lectura directa** en `.text`
  (ver §6.3). No se puede afirmar que sea “la duración del KO” más allá del
  nombre.
- El **temporizador de KO por sangre** (`+0xA0`) es el único tiempo de
  “caída” medido:
  - arranca en **75 + Σ(daño faltante por parte)** cuando la sangre cruza el
    umbral (`0x1406447D0`);
  - se descuenta con `dt` y, cuando le queda **≤ 1 s**, se **rearma** a
    `rand(0.25, 2.0) · lerp(t, 60, 10)` s (es decir, 2,5–120 s por tandas);
  - mientras `+0xA0 > 0` el personaje está incapacitado (`0x140649320`).
- **No hay constante de tambaleo.** `stumble damage max` no es una duración:
  es un **valor** (30 tras ×0.75) que entra como extremo de un `lerp`
  (§5).

---

## 5. Punto 3 — stun: qué hay y qué no

### 5.1 No hay acumulador

Buscado de tres formas (barrido de `rand`, lectura de los offsets
`+0x118`/`+0x11C`/`+0x124`, y `list_xrefs` de todas las constantes de
`type_27`): **no existe** un campo “stun” por parte que suba con los golpes y
baje con el tiempo. Lo que hay:

| Constante | Dónde se usa |
|---|---|
| `stumble damage max` (30) | extremo alto de un `lerp` en `0x140644250` |
| `damage resistance min` (−0.5) | extremo bajo del **mismo** `lerp` |
| `stun recovery rate` (1.0) | multiplica ese valor **sólo** si la clase del golpe es 12 (robots) |
| `cut into stun` (armadura) | **no se aplica aquí**: el `MedicalSystem` no tiene referencia a la armadura ni a su campo `+0x238` en todo el bloque; el valor sólo lo consumen el *loader* de armadura y el tooltip |

O sea: la vía del contundente que F sospechaba (`knockout mult`) **no** pasa
por `knockout mult`; y `cut into stun` **no se aplica en el sistema médico**
(lo lee el *loader* de armadura y el tooltip). Si el juego convierte corte en
aturdimiento, tiene que hacerlo **antes**, en el atacante o en el reparto de
`v[0..3]`.

### 5.2 La función `0x140644250`

```
t  = clamp((100 − v)/100, 0, 1)          # v = valor 0..100 que llega (ver abajo)
s  = lerp(t, −0.5, 30)                   # extremos: resistance min / stumble damage max
si clase_del_golpe == 12:  s ·= stun recovery rate
objeto[+0x118] −= s · mult
```

- `v` llega como parámetro de `0x140649A00`/`0x14064D800`, es decir, **el
  daño del golpe** (el mismo valor que se suma a las bolsas de las partes y que
  se topa con `+0x11C`).
- `mult` es el multiplicador de daño del golpe.
- La clase 12 se compara con `race[+0x7C]` (bool de raza robótica): **los
  robots escalan su “stun” por `stun recovery rate`**; los humanos, no.

**Lo que no está confirmado**: el significado de `+0x118`. Dos lecturas
posibles, ambas compatibles con la aritmética:

1. **Penalización temporal de una característica** (el objeto que llega tiene
   además `+0x11C` como tope y `+0x124` como clase; el constructor de parte
   **no inicializa** esos tres campos, así que probablemente sean de un
   sub-objeto de estadísticas). Encaja con el comportamiento conocido de
   Kenshi: al recibir daño bajas de habilidad temporalmente.
2. **Umbral de tambaleo** que se consume con el golpe.

Lo que sí se puede afirmar: **el stun es instantáneo y proporcional al daño**
(`lerp` acotado por `stumble damage max`), **no** se acumula entre golpes y
**no** tiene recuperación por tiempo en este bloque.

### 5.3 Recomendación

Sustituir el modelo actual de `fighter.gd` (stun acumulado + dos umbrales
30/90) por:

```
penalizacion = min(30, max(0, 30.5·(dano/100) − 0.5)) · mult   # = lerp acotado
```

aplicada como **penalización de skill durante un tiempo corto** (que es lo que
el motor parece hacer), y dejar el KO en manos de la sangre (§6) y de
`HP < 0` (§4.3). El tambaleo como interrupción de la técnica **no tiene
respaldo medido**: es diseño propio y debería seguir marcado como tal.

---

## 6. Punto 4 — sangrado

### 6.1 Las tres bolsas de sangre

En el `MedicalSystem` (no en la parte):

| off | qué |
|---|---|
| **+0x70** | **sangre actual** |
| **+0x74** | **peso de sangrado agregado** (Σ por parte, se recalcula cada tick) |
| **+0x78** | **tasa de sangrado** (puntos de sangre por segundo) |
| **+0xA0** | **temporizador de KO por sangre** (arranca por encima de 75 s; ver §4.5) |

`0x140646140` (`updateBlood(dt)`) es la fórmula:

```
peso   = Σ partes  peso_parte(parte)              # 0x140644B00
peso  += Σ efectos temporales activos             # lista en +0x178 (decalcos/hemorragias)
tasa   = (k1 · peso + efectos) · k2 · 1.2 · raza[+0x5C]
sangre −= tasa · dt
sangre  = min(sangre, sangre_max)                 # 0x1406440A0
si sangre ≤ −25  → KO por sangre
```

con `k1`, `k2` estáticos del bloque `0x142133Dxx` (a cero en el fichero) y
**`raza[+0x5C]` = el `bleed rate` racial** (el mismo número que el tooltip
muestra como *“Racial bleed rate multiplier: x{1}”*).

`peso_parte` (`0x140644B00`) — **el sangrado sí depende de la parte**, y de
forma lineal con el daño:

```
si la parte tiene el bit de miembro deshabilitado y su salud < 0:
      peso = |HP + daño_acumulado| · 0.002
si no:  peso = 0
```

Es decir: **sólo sangran los miembros destruidos** (y las partes vitales vía el
otro camino, `0x1406447D0`, que usa la bandera `death`).

### 6.2 La duración del KO por sangre: `0x1406447D0`

Esta función **no** fija la tasa de sangrado: fija el temporizador `+0xA0`
(cuánto dura el KO por pérdida de sangre). Su forma:

```
factor = lerp(t, bleeding clot rate (0.0025), C(+0x10))
tiempo = 75                                   # blunt damage 99, ×0.75
para cada parte con death:
      tiempo += ((capacidad − (desgaste + HP)) · factor · 0.25 / capacidad) · 100
para cada parte con HP − desgaste < 0:
      tiempo += (|HP − desgaste| · factor · KO mult / capacidad) · 100
tiempo += (|capacidad_total − sangre| · factor · 0.25 / total) · 100 · 2
```

- El **75 inicial** es exactamente `blunt damage 99` (100 × 0.75): la duración
  base de un KO por desangrado son **75 s** más lo que sumen las heridas.
- `C(+0x10)` es el campo que el *loader* rellena con `blunt damage 1` × 0.75 =
  **15.0**. La aritmética es segura; la **intención** no: que el extremo alto
  del “factor” sea el tope de contundente es raro, así que se marca como
  **probable** y pendiente de revisar.
- `t = stats[+0x90] · stats[+0x34] · 0.01`. Con `stats[+0x34] ≈ 1` esto es un
  porcentaje 0..1 del portador (dureza / “toughness”, que en el juego
  exactamente promete *“menos sangrado y menos tambaleo”*, texto
  `0x14172A340`). **El signo está sin confirmar**: con los extremos leídos,
  `t` alto alarga el KO, y no está claro que sea lo que promete la dureza.
- **`KO mult` multiplica la duración del KO de un miembro destruido.** Es el
  único uso que se encontró de ese campo en todo el bloque médico: el
  “KO mult” del FCS **no es un multiplicador del umbral de KO**, es cuánto
  alarga la caída esa parte.
- La variante `0x140644980` (con factor externo) pone un **suelo de 3.0 s** y
  el mismo 75 × 2 inicial.

### 6.3 Constantes del sangrado, con offset exacto

El *loader* `0x14086B2B0` escribe el bloque en el objeto de constantes
(`RBX` = `0x142133E20`). Offsets **relativos al objeto** (F usaba
`0x142133000` como base, de ahí sus `0xE30…`; la resta es 0xE20):

| campo FCS | off | VA | valor en memoria |
|---|---|---|---|
| `damage multiplier` | (se queda en XMM7) | `0x1417222C0` | 0.75 |
| `extra blood loss from bodyparts` | **+0x00** | `0x142133E20` | 1.0 |
| `immediate blood loss` | **+0x08** | `0x142133E28` | 0.2 |
| `bleeding clot rate` | **+0x0C** | `0x142133E2C` | **0.0025** (×0.1) |
| `blunt damage 1` | +0x10 | `0x142133E30` | 15 (×0.75) |
| `blunt damage 99` | +0x14 | `0x142133E34` | 75 |
| `cut damage 1` / `99` | +0x18 / +0x1C | `0x142133E38` / `…3C` | 15 / 75 |
| `pierce damage multiplier` | +0x28 | `0x142133E48` | 0.75 |
| **`stumble damage max`** | **+0x2C** | `0x142133E4C` | **30** (40 × 0.75) |
| `damage resistance min` / `max` | +0x30 / +0x34 | `0x142133E50` / `…54` | −0.5 / 0.5 |
| **`stun recovery rate`** | **+0x38** | `0x142133E58` | **1.0** |
| `blood recovery rate` | **+0x3C** | `0x142133E5C` | **0.3** (×0.1) |
| `base block chance` | +0x44 | `0x142133E64` | 70 |
| `block chance reduction / increase` | +0x48 / +0x4C | `…E68` / `…E6C` | 1.5 / 1.2 (×0.1) |
| `degeneration mult 1` / `99` | +0x50 / +0x54 | `0x142133E70` / `…74` | 1.7 / 0.0 |
| **`knockout mult 1`** | **+0x5C** | `0x142133E7C` | **4.0** |
| **`knockout mult 99`** | **+0x60** | `0x142133E80` | **1.0** |
| **`knockout time base`** | **+0x64** | `0x142133E84` | **30.0** |
| `bodypart degeneration rate` | +0x68 | `0x142133E88` | 1.0 |
| `blunt permanent organ damage` | +0x100 | `0x142133F20` | 0.0 |
| `unarmed damage mult` | +0x104 | `0x142133F24` | 1.5 |
| `min toughness ko point` | +0x170 | `0x142133F90` | 10 |
| `max toughness ko point` | +0x174 | `0x142133F94` | 99 |

**Hallazgo negativo citable**: los campos
`+0x50`/`+0x54` (degeneración 1/99, VAs `0x142133E70`/`…E74`),
`+0x5C`/`+0x60`/`+0x64` (knockout, `0x142133E7C`/`…E80`/`…E84`) y `+0x68`
(degeneración de partes, `0x142133E88`) **no tienen ninguna referencia directa**
en `.text`. Barrido completo de `.text` por `va + 4 + disp32 == dirección`: cero
lecturas. Como los únicos tres `lea` al bloque (`0x140643C70`, `0x140652000`,
`0x1408B1250`) no leen esos offsets, o el bloque se **copia** a otro objeto en
algún punto que no se ha encontrado, o son código muerto en este build. **No
usar `knockout time base` como si estuviera medido en uso.**

### 6.4 El sangrado por arma que el modelo ignora

`WEAPON` tiene **`bleed mult`** (`0x141724FB8`) y `CROSSBOW` tiene
`bleed mult`/`bleed mult 1`. Valores medidos en `weapons.csv`:

| arma | `bleed mult` |
|---|---|
| Nodachi | 1.20 |
| Katana | 1.10 |
| Sabre / Ringed Sabre | 1.00 |
| Iron Club / Heavy Iron Club | **0.30** |

Es un multiplicador por arma del sangrado, justo el dato que falta para que un
corte de katana sangre más que un mazazo. **No hace falta inventarlo.**

---

## 7. Punto 5 — colapso, muerte, `severance` y `stumble damage max`

| Mecanismo | Dónde | Cómo se decide |
|---|---|---|
| **derribo** | `0x140649320` | `collapse part` con bits `0x10`/`0x20` (piernas) → marca “no puede estar de pie” y fuerza estado 2 (prono) |
| **miembro deshabilitado** | `0x140649320` + `0x140644170` | bits `0x02`/`0x04` y la consulta al conjunto `MedicalSystem+0xC8` |
| **en pie / destruida** | `0x140644450` | `HP < −capacidad` → 2 (destruida); `HP < 0` con otros ajustes → 0 (no puede andar) |
| **muerte por parte** | bandera `death` de `type_16` (+0x32) | se usa como **selector de sangrado** de las partes vitales, no como “muere” directo |
| **`collapses`** (+0x31) | cargado en el constructor | **no se encontró lector**; el derribo real va por `collapse part` |
| **`severance`** | no leído en `0x14064xxx` | **abierto**; el texto de la opción (`0x1416CFDE0`) da el umbral: miembro perdido cuando su HP baja de **−100**, y con la variante “rara” sólo si el golpe que lo cruza lo toca |
| **`stumble damage max`** | `0x140644250` | valor 30 (tras ×0.75), extremo alto del `lerp` del “stun” (§5) |

Sobre `severance`: el texto de la opción es explícito y encaja con
`HP < −capacidad`; el lector del bool tiene que estar en el módulo de
inventario/miembros (`SeveredLimbItem`, `0x141BE99E8`), fuera del bloque médico.
El dato utilizable ya lo tenemos: **capacidad por defecto 100 ⇒ umbral −100**.

---

## 8. Qué debería cambiar `fighter.gd` / `game/data/body_parts.json`

Nada de esto inventa números: todos salen de §4–§6. Ordenado por impacto.

1. **Fuera `PROVISIONAL_MAX_HP = 500` y `PART_HP_FRACTION`.** El motor **no**
   reparte una barra global: cada parte tiene su capacidad, y la de por defecto
   es **100** (el constructor sólo cambia ese valor si la entrada de anatomía
   trae algo ≥ 1.0). Cambiar a `part_max = 100 × factor_parte`, con
   `factor_parte = 1.0` mientras no extraigamos `RACE.combat anatomy`
   (documentar que 100 es el valor por defecto medido del constructor, no una
   suposición). **No** repartir 100 entre partes en fracciones distintas sin
   dato: en el motor dos partes del mismo tipo tienen la **misma** capacidad
   salvo que la anatomía de esa raza diga otra cosa.
   Si la arena necesita otra escala para que la pelea dure, que sea **un solo
   factor global** (`capacity_scale`), nunca fracciones por parte: así el
   reparto relativo sigue siendo el medido y el ajuste queda en un sitio.

2. **Separar las tres bolsas**: `hp` (+0x40), `wear` (+0x44) y `bandage`
   (+0x4C). `take_hit()` debe restar a `hp` y a `wear` según `k`, y
   `part_ratio()` debe ser `(hp − wear + bandage) / part_max`. El desgaste
   **no se cura** con descanso normal; el `bandage` sí (primeros auxilios,
   `0x140649D50`).

3. **Umbrales medidos, fuera los provisionales**:
   - `is_usable(part)` ⇔ `hp − wear >= 0` (antes: umbral inventado).
   - `is_severed(part)` ⇔ `hp − wear < −part_max` (con 100 → **−100**, que es
     el número del texto del juego).
   - `is_collapsed()` ⇔ alguna pierna con `hp − wear < −part_max`, o la
     bandera de derribo que pone `collapse part`.
   - Quitar `PROVISIONAL_LEG_MOVE`: la pierna **se deshabilita**, no penaliza
     un 50 %.

4. **`collapse part` deja de ser un índice y pasa a ser un bitmask.** En
   `body_parts.json` está como entero suelto (1, 2, 4, 16, 32). Añadir el mapa
   medido (`0x02` brazo derecho, `0x04` brazo izquierdo, `0x10` pierna derecha,
   `0x20` pierna izquierda, `0x01` torso) y usarlo para (a) el lado de la parte
   — que hoy se deduce del nombre — y (b) qué miembro se deshabilita.

5. **Sangre como recurso propio**, no como HP:
   `blood` (0..max), `bleed_rate` (+0x78) y `blood_ko_timer` (+0xA0).
   - `max_blood` = `lerp(t, raza.min_blood, raza.max_blood)` (la raza ya está
     en `race_stats.json`).
   - `bleed_rate = (Σ peso + efectos) · raza.bleed_rate · arma.bleed_mult · 1.2`.
   - `peso` sólo de partes destruidas (`0.002 · |hp + damage|`).
   - KO a `blood <= −25`; duración `75 s + Σ` términos por herida
     (`0x1406447D0`), rearmada a `rand(0.25,2)·lerp(t, 60, 10)` cuando expira.
   - Añadir `bleed_mult` a `weapons.json` (ya está medido) y usarlo.

6. **Stun**: borrar el acumulador y los umbrales 30/90. Modelar
   `skill_penalty = min(30, 30.5·(daño/100) − 0.5) · mult` como **penalización
   temporal de skill** (que es lo que hace `0x140644250`), y dejar el
   “tambaleo” como diseño propio marcado `PROVISIONAL` hasta que aparezca su
   lector.

7. **`hit location`**: sustituir `PART_CYCLE` por el filtro `limb` de la
   técnica (0–3 = tipo de parte, 4 = cualquiera) y `low strike`. Sigue sin ser
   una tirada, igual que en el motor.

8. **`body_parts.json`**: añadir `capacity_base: 100`, `damage_bag_offsets`
   (documentación de las tres bolsas) y `collapse_mask` derivado. Marcar
   `ko_mult` con su efecto real medido: **alarga el KO por sangre de esa parte
   destruida** (no es un umbral de KO).

9. **`constants.json`**: añadir `stumble_damage_max: 30`,
   `bleeding_clot_rate: 0.0025`, `blood_recovery_rate: 0.3`,
   `immediate_blood_loss: 0.2`, `extra_blood_loss_from_bodyparts: 1.0`,
   `stun_recovery_rate: 1.0`, `blood_ko_threshold: -25`,
   `knockout_mult_1: 4.0`, `knockout_mult_99: 1.0`, `knockout_time_base: 30`,
   y marcar `knockout_time_base` como **sin lector confirmado**.

---

## 9. Cómo reproducirlo

Todo es análisis estático local. El MCP de Ghidra
(`http://127.0.0.1:8765/mcp`, binario `/kenshi_x64.exe-009699`) responde
`decompile_function`, `list_xrefs`, `read_bytes`, `disassemble`,
`search_strings` y `search_symbols_by_name`.

**Nota de estado del MCP**: a diferencia de lo que anotaron F y N,
`search_strings` **sí funciona ahora** (`strings_indexed: true` en
`list_project_binaries`). `search_code` en modo `literal` **no** es fiable
(devuelve símbolos `Unwind@...` que contienen la subcadena de la dirección).

### 9.1 Cadenas nuevas (VA)

| Cadena | VA | Quién la lee |
|---|---|---|
| `knockout mult 1` / `99` / `time base` | `0x141721A90` / `A78` / `A60` | loader de constantes `0x14086B2B0` |
| `stumble damage max` | `0x141721F60` | ídem |
| `bodypart degeneration rate` | `0x141721A40` | ídem |
| `degeneration mult 1` / `99` | `0x141721AC8` / `AA8` | ídem |
| `stun recovery rate` | `0x141722108` | ídem |
| `blood recovery rate` | `0x141722120` | ídem |
| `bleeding clot rate` | `0x141722058` | ídem |
| `immediate blood loss` | `0x141722248` | ídem |
| `extra blood loss from bodyparts` | `0x141722268` | ídem |
| `blunt permanent organ damage` | `0x1417221A8` | ídem |
| `min` / `max toughness ko point` | `0x141721FB8` / `FD8` | ídem |
| **`limb `** | **`0x1416FCF70`** | loader de técnica `0x1406684C0` |
| `attack direction ` | `0x1416FCF80` | ídem |
| `low strike` | `0x1416FCFF0` | ídem |
| `collapse part` | `0x141683540` | constructor de parte `0x14064D0E0`, `updateDamageState` `0x140649320` |
| `KO mult` | `0x1416FC360` | `0x14064D0E0` |
| `collapses` / `death` | `0x1416FC370` / `0x14168A17C` | `0x14064D0E0` |
| `body part type` | `0x141683550` | `0x14064D0E0` |
| `blood loss` / `Blood loss:` | `0x1417157C8` / `0x1417156D0` | panel de personaje `0x1407B0750` |
| texto del umbral de amputación | `0x1416CFDE0` | opciones |
| *“If any of your limbs fall below 0…”* | `0x14173AE70` | tutorial |
| *“The maximum health of the limb will also degrade…”* | `0x141740F2B` | tutorial |

### 9.2 La técnica que ahorra media hora: leer los offsets del *loader* por desensamblado

El decompilado del *loader* **no muestra** las direcciones de cadena (las
construye con `std::string`), así que `search_strings` → `list_xrefs` solo da
la función, no el offset. La forma rápida:

1. `list_xrefs` de la cadena → dirección de la instrucción dentro de
   `0x14086B2B0`.
2. `disassemble` 40 instrucciones desde ahí: el patrón es
   `LEA RDX,[cadena]` → `CALL 0x14004D801` (crea el `std::string`) →
   `CALL 0x140023EC5` (lookup) → `MOVSS/MOV [RBX + off]`.
3. `RBX` = el objeto de constantes ⇒ **ese `off` es el offset real**, sin
   adivinar. Así salieron `+0x2C` (stumble), `+0x38` (stun recovery),
   `+0x5C/0x60/0x64` (knockout) y `+0x68` (degeneración).

### 9.3 Barrido de lecturas por dirección absoluta (mejor que `disp_scan.py`)

`disp_scan.py` da falsos positivos porque no valida el ModRM. Para saber quién
lee un campo del singleton de constantes hay un método exacto y de 15 líneas:

```
para cada offset d de 4 bytes en .text:
    disp = int32 en d
    si  (VA(d) + 4 + disp) == dirección_objetivo:  hay una lectura
```

No depende de la longitud de la instrucción ni del opcode, así que encuentra
`MOVSS`, `MOV`, `CMP`, `LEA` y `ADD` con el mismo código. Resultado de esta
pasada (direcciones de la instrucción):

| campo | lectores |
|---|---|
| `extra blood loss` (`0x142133E20`) | `0x140643C84`, `0x1406524B8`, `0x1408B2ACF` |
| `immediate blood loss` (`…E28`) | `0x140649AE9`, `0x140649E17`, `0x14064D8D1`, `0x140889A14` |
| `bleeding clot rate` (`…E2C`) | `0x1406447FE`, `0x1406449D8`, `0x1408B2712` |
| `stumble damage max` (`…E4C`) | `0x140644295` |
| `damage resistance min` (`…E50`) | `0x1406442C0` |
| `stun recovery rate` (`…E58`) | `0x1406442DB`, `0x140649AF6` |
| `blood recovery rate` (`…E5C`) | `0x1403E7624` |
| `knockout mult/time base/ degeneración` | **ninguno** |

### 9.4 Funciones clave (resumen para copiar y pegar)

```
0x14064D0E0   constructor HealthPartStatus   (+0x40 HP, +0x44 wear, +0x54 base, +0x58 factor)
0x14064DD10   anatomía desde RACE.combat anatomy
0x140644A70   applyDamage(parte, vec4)      (k = estático 0x142133ED0)
0x140644450   puedeAndar / destruida        (HP < −capacidad)
0x140649320   updateDamageState             (collapse part, −25 de sangre, +0xA0)
0x140644E60   agregado de estado global
0x1406440A0   sangre máxima                 (min/max blood de la raza)
0x140646140   updateBlood(dt)               (sangrado, KO)
0x140644B00   peso de sangrado de una parte
0x1406447D0   tasa de sangrado por heridas
0x140644980   variante con suelo 3.0
0x140644250   “stun” (resta de +0x118)
0x140644320   incapacitado (ratio < 0.1)
0x140649D50   primeros auxilios (+0x4C)
0x1406684C0   loader COMBAT_TECHNIQUE       (limb en +0x10 de un registro de 0x14)
0x1406087A0   volumen del golpe             (consulta física 0x1407862E0)
0x14060A2F0   aplica daño por objeto golpeado (usa power y limb)
0x140666780   rama con limb ≠ 4
0x14033C5A0   puente ataque → MedicalSystem (personaje + 0x458)
```

Estáticos citados (todos **a cero en el fichero**, se calibran al arrancar):
`0x142133ED0` (reparto HP/desgaste), `0x142133DD0`, `0x142133DDC`,
`0x142133578` (multiplicador global de sangrado), `0x142133F40`/`F44`,
`0x142133580`, `0x142133EF0`, `0x142133F08`.

### 9.5 Trampas encontradas

- **`list_xrefs` de una dirección de datos** solo devuelve referencias si la
  dirección tiene símbolo. Para `0x142189BF0` devolvía "Symbol not found"; para
  `0x142133E20` sí funcionó (3 referencias). Si falla, usar el barrido de §9.3.
- **`0x142189BF0` no es una vtable**: es `.pdata` (`RUNTIME_FUNCTION`:
  begin/end/unwind en RVAs de 4 bytes). Confirma la advertencia de N. El
  "vtable" que se deduce de ahí está mal.
- **La RTTI de `Character` no lleva a una vtable útil**: el
  `CompleteObjectLocator` está en `0x1842D30` y su `pSelf` en `0x1842D44`, pero
  no hay ninguna referencia al COL desde `.rdata` (la vtable no está en la
  imagen o no se construyó). Leer `vtable+0x1F0` por esa vía da ceros: **no
  seguir por ahí**.
- **`0x14219F670` tampoco es una tabla de punteros**: es `.pdata` (ya lo dijo
  N).
- **`0x140643CF0` no es el constructor de la parte** (parece que sí por los
  offsets `+0x80..+0x124`, pero es el *randomise* de `CharStats`: lo llama
  `0x14064CB30`, el constructor de stats, y suma `rand` a 33 habilidades). Ese
  despiste hizo creer que `+0x118` era un campo de parte.
- **El `limb` no está como cadena literal**: se concatena (`"limb " + n`), por
  eso `search_strings "limb 1"` devuelve vacío y hay que buscar `"limb "`.

### 9.6 Lo que queda abierto y cómo cerrarlo

| Hueco | Receta |
|---|---|
| **resolutor `limb → parte`** | partir de `0x14060A2F0` (`call [vtable+0x1F0]` con el `limb`). La vtable del personaje no está localizable por RTTI; alternativa: buscar funciones con firma `(this, int, float*, obj*, obj*, int) → int` en `0x1405xxxxx`–`0x1406xxxxx` y la que lea `records[v].limb` |
| **significado de `+0x118`** | `0x140644250` es su único escritor. Buscar lectores con §9.3 pero **por desplazamiento** (no por dirección): filtrar `MOV/CMP` con disp32 `0x118` en `0x1406xxxxx` y descartar los que usen otro objeto |
| **`knockout time base` sin lector** | buscar una copia del bloque de constantes (`memcpy` de ~0x1A0 bytes desde `0x142133E20`) o un `lea` del bloque seguido de `[reg+0x64]`. Los tres `lea` conocidos no lo leen |
| **factores de capacidad por anatomía** | `RACE.combat anatomy` es una referencia del FCS que nuestro volcado no resuelve. Hay que exportar la lista de `LOCATIONAL_DAMAGE` por raza (probablemente en `type_16.csv` con un campo de referencia por raza que hoy no se está leyendo) |
| **severance** | el bool no se lee en el bloque médico; ir al módulo de miembros (`SeveredLimbItem`, RTTI `0x141BE99E8`) |
| **extremo alto del factor de sangrado (+0x10)** | hoy lo rellena `blunt damage 1` (15). Revisar si el *loader* escribe en `+0x10` con otro propósito más tarde, o si `0x14086B2B0` se ejecuta dos veces con registros distintos |

---

## 10. Términos y límites

- Análisis **estático**: no se ha ejecutado el juego. Los estáticos del bloque
  `0x142133Dxx`/`Exx` valen 0 en el fichero y se calibran al arrancar, así que
  los números entre paréntesis salen de combinar el *loader* con
  `type_27.csv`.
- Los offsets de las partes (`+0x40`, `+0x44`, `+0x48`, `+0x4C`, `+0x54`,
  `+0x58`, `+0x5C`, `+0x60`) son **de bytes** del objeto `HealthPartStatus`,
  tal como los escribe el constructor `0x14064D0E0`. No confundirlos con los
  de las constantes (misma notación, objeto distinto).
- Las direcciones son de este build. Si Kenshi se actualiza, repetir §9.1 antes
  de dar nada por bueno.
- Este documento **no** contiene código de Kenshi: describe aritmética,
  offsets y decisiones, que es lo que el modelo necesita.
