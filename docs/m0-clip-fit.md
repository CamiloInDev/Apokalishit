# Clips densos ajustados a la medida (`clip_fit.gd`)

> **Carril BI (base) / BJ (topes por clip y 9 bases nuevas).** Los clips del M0 se
> escribieron a mano con 5-7 poses: se parecen al gesto, pero **el A/B ciego salió
> sin evidencia** (18 pares → 9/9, p = 1.0) y al ojo son "la misma animación".
> Este carril cambia la fuente: en vez de elegir poses, **muestrea la trayectoria
> medida** y escribe **12-26 claves por hueso**, con una rejilla distinta por
> cadena y pequeñas diferencias deliberadas para que sea reconstrucción propia.
> El tope de claves es **por clip** (20 casi siempre, 26 en `bigchopv2`) y está
> medido: todas las bases quedan en **≤ 12° en el peor instante**.
>
> De la referencia se usan **números** (ángulos, tiempos, alturas), no keyframes:
> el volcado vive en `re/kenshi/reference/` (**ignorado por git**, verificado con
> `git check-ignore`), **no se hornea en `game/assets`** y **no se commitea**. Si
> no está, el generador devuelve el clip de 5 poses de siempre (§6).
>
> Última pasada: 2026-11-29, rama `lane-bj`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_fit.gd` | lee el volcado crudo, elige los instantes por cadena, reconstruye la pose sobre nuestro `Skeleton3D` y devuelve el `Animation` (20 tracks). Tope de claves y `time_wobble` por clip en `CLIPS`. Cache por esqueleto y nombre. Desde el carril BS, **planta los pies con IK de dos huesos** y corrige los pops de arranque (`docs/m0-calidad-visual.md`). |
| `game/scripts/test_clip_fit.gd` | test **standalone**: **543 checks** (duración, claves y tope por clip, cadencia, marcas, curva, geometría, diferencias deliberadas, cache, respaldo y retiming por técnica). Las **piernas** se miden aparte porque el IK las aparta de la medida (la vara de las piernas es `test_clip_visual.gd`). |
| `docs/m0-clip-fit.md` | este documento. |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_fit.gd
== CLIP FIT OK ==   (543 checks)
```

No se tocaron `arena_model.gd`, `ab_test.gd`, `bone_clip.gd` ni los `clip_*.gd`
de 5 poses (los cablea el coordinador, §7), ni `game/data/`. El test necesita
los volcados locales, así que imprime "referencia no disponible" y sale 0 en una
máquina sin Kenshi; el coordinador ya lo lista en `re game -Test`.

## 2. Método

### 2.1 De dónde sale cada pose

El volcado (`scripts/ogre_keyframes.py`) trae los **keyframes LOCALES de OGRE**
de los 30 huesos del Biped a 24 fps. `ClipFit._prepare()` los lee y, para cada
instante candidato, calcula:

```
L(hueso) = bind_rot * clave_rot             (posición: bind + traslación)
W(hueso) = W(padre) * L(hueso)
D(t)     = W(t) * W_bind^-1                 (delta en el mundo del origen)
q        = M * D * M                        (M = diag(1,1,-1), espejo +Z -> -Z)
```

`q` es el **delta de rotación en el mundo de nuestro rig**, ya espejado: el
mismo convenio que `scripts/retarget_mca.py` y `reference_clip.gd`
(`docs/anim-retarget.md` §3). Sobre nuestro `Skeleton3D` la pose local es
`W = q * W_rest` y `L = W(padre)^-1 * W`, que es exactamente lo que se guarda en
el track. El avance de la raíz horneada se descarta (el clip está en el sitio);
**solo se conserva el descenso vertical de la cadera** (`hips_height_m`, en
metros, ×0.1).

### 2.2 Dónde se ponen las claves: rejilla por cadena

Un muestreo uniforme se queda corto en los latigazos y gasta claves donde no
hace falta. `_split_times()` hace **subdivisión adaptativa**: parte el intervalo
de mayor error (error de interpolación por esqueleto, medido contra el volcado)
por el instante que más se desvía, y para cuando la cadena ya lleva 12 claves y
su error baja de 3° o cuando llega al **tope del clip** (`max_keys` en `CLIPS`:
20 en casi todas, **26 en `bigchopv2`**). Los instantes son las claves del
volcado **más dos puntos intermedios por tramo**: los intermedios no añaden
información, pero dejan caer la clave cerca del máximo de curvatura (sin ellos un
latigazo de dos fotogramas se escapa entre muestras).

La rejilla se comparte **por cadena**:

```
torso:  hips, spine, chest, neck, head
brazo R: shoulder.R, upperarm.R, forearm.R, hand.R
brazo L: shoulder.L, upperarm.L, forearm.L, hand.L
pierna R: thigh.R, shin.R, foot.R
pierna L: thigh.L, shin.L, foot.L
```

Por qué: el hueso hijo hereda la rotación del padre. Con una rejilla por hueso,
el error de interpolación del padre se cuela en el mundo del hijo (medido: **25°
en el húmero** de un barrido lateral cuando el torso iba con otra rejilla). Con
una rejilla por cadena el eslabón es coherente y el muestreo sigue gastando
claves donde hace falta: los brazos del latigazo llegan al tope (20, o 26 en
`bigchopv2`) y el cuello se queda en 12.

Las cadenas se generan de la raíz hacia fuera (torso → piernas → brazos) y la
pose local del hijo se resuelve contra el mundo **interpolado** del padre
(`_created_world`), no contra el exacto del volcado, para que el clip sea
autoconsistente.

### 2.3 El truco que costó encontrar: la última clave no puede pasarse del `length`

El último instante candidato se redondeaba a 4 decimales y quedaba **3·10⁻⁵ s
por encima** de `Animation.length`. Godot, con la última clave fuera del rango,
deja el último tramo en **constante**: el clip se quedaba en la penúltima pose y
el último fotograma salía con **26° de error**. Ahora el último candidato es la
duración **exacta**. Lo comprueba `test_clip_fit` en las marcas (≤ 5°).

### 2.4 Diferencias deliberadas (reconstrucción propia, no calco)

| diferencia | cuánto | cómo | qué se nota |
|---|---|---|---|
| twist de muñeca | **2°** | giro sobre el eje del propio hueso (el `Basis` del hueso se multiplica a la derecha por `Basis(UP, 2°)`) | la mano no se mueve de sitio; cambia el plano de la hoja |
| twist de torso | **1°** | ídem en `spine` y `chest` | la línea de hombros gira 1° |
| tiempo de las claves interiores | **≤ 0.2 %** del clip (el encargo pedía ≤ 1 %) | desplazamiento suave `amp · sin(2π · 3t/T)`, acotado a ¼ del hueco para no reordenar. `heavy swing` usa **0.02 %** (0.8 ms): su latigazo medido cambia 64° por fotograma y 8 ms se notaban 7.6° en las marcas | el gesto va unas milésimas antes/después |
| paso más corto | **3 %** | el delta del **fémur** se interpola al 97 % hacia la identidad | el muslo recorre 97 % del paso medido |
| descenso de cadera | **2 %** | `hips_height_m × 0.98` | la sentadilla es 2 % más somera |

Todas quedan **por debajo de 5° / 5 cm** respecto de la medida: es lo que
comprueba el test en las marcas.

## 3. Resultado

### 3.1 Las catorce animaciones base

> **Nota (carril BS).** Esta tabla es la de la pasada de los clips densos. Desde
> el carril de calidad visual las **piernas** se resuelven con IK y quedan fuera
> de las marcas/curva; la del gesto baja o sube ±2° y la vara de las piernas es
> `test_clip_visual.gd`. Los valores vigentes de marcas/curva por clip los
> imprime `test_clip_fit.gd` (543 checks). Ver `docs/m0-calidad-visual.md`.

Medido con `test_clip_fit.gd` (41 tiempos para la curva, todas las claves para
las marcas, 8 segmentos de un solo hueso para la geometría):

| animación | duración | tope | claves/track | claves totales | volcado | marcas máx | curva p95 | curva máx | segmentos p95 / máx | cadera | vs 5 poses (mano) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `chop down` | 0.967 s | 20 | 12-20 | **305** | 780 | **2.98°** | 2.24° | 4.60° | 2.0° / 3.2° | 0.000 m | 0.64 m |
| `chop left` | 1.067 s | 20 | 12-20 | **334** | 840 | **3.13°** | 2.73° | 6.43° | 2.3° / 3.3° | 0.000 m | 0.40 m |
| `bigchopv2` | 2.833 s | **26** | 26-26 | **520** | 2.160 | **4.18°** | 5.24° | 8.03° | 4.4° / 7.1° | 0.000 m | 1.07 m |
| `heavy downcut` | 1.633 s | 20 | 20-20 | **400** | 1.260 | **4.11°** | 3.93° | 7.32° | 3.1° / 5.8° | 0.000 m | 0.70 m |
| `downward combo` | 1.733 s | 20 | 20-20 | **400** | 1.350 | **2.83°** | 4.38° | 10.80° | 3.8° / 6.9° | 0.000 m | 0.88 m |
| `chop down static` | 1.300 s | 20 | 12-20 | **306** | 1.020 | **3.29°** | 2.09° | 4.98° | 1.9° / 3.0° | 0.000 m | 0.66 m |
| `heavy swing` | 4.000 s | 20 | 20-20 | **400** | 3.030 | **2.27°** | 5.07° | 10.44° | 2.7° / 4.2° | 0.000 m | 0.87 m |
| `desperate attack` | 1.667 s | 20 | 12-17 | **294** | 1.290 | **2.82°** | 2.52° | 4.14° | 2.3° / 2.9° | 0.000 m | 0.99 m |
| `blk front hi` | 0.433 s | 20 | 12-12 | **240** | 360 | **2.24°** | 2.00° | 2.09° | 1.4° / 1.4° | 0.000 m | 0.86 m |
| `blk rear hi` | 0.500 s | 20 | 12-12 | **240** | 420 | **2.05°** | 2.00° | 2.08° | 1.4° / 1.4° | 0.000 m | 0.86 m |
| `blk rear left` | 0.500 s | 20 | 12-12 | **240** | 420 | **2.27°** | 2.00° | 2.36° | 1.4° / 1.4° | 0.000 m | 0.83 m |
| `blk right` | 0.500 s | 20 | 12-12 | **240** | 420 | **2.37°** | 2.01° | 2.45° | 1.4° / 1.6° | 0.000 m | 0.69 m |
| `blk thrust` | 0.567 s | 20 | 12-12 | **240** | 480 | **2.14°** | 2.02° | 2.39° | 1.4° / 1.4° | 0.000 m | 0.63 m |
| `block left upper` | 1.033 s | 20 | 12-18 | **268** | 810 | **2.84°** | 2.02° | 4.87° | 1.2° / 2.0° | 0.000 m | 0.69 m |

Lectura:

- **En las marcas** (las claves: lo que de verdad se guarda) las catorce están a
  **≤ 4.2°** de la medida, que es el encargo, y la cadera a **0.000 m**. Lo que
  queda es la diferencia deliberada, no error.
- **Entre claves** la curva se separa más: p95 **2.0-5.2°** y peor instante
  **2.1-10.8°**. Los dos que más se acercan al presupuesto de 12° son
  `downward combo` (10.8°) y `heavy swing` (10.4°, 4 s con un cambio medido de
  **64° por fotograma** en la mano; 20 claves). Aun así quedan dentro.- **La geometría** (dirección de húmero, antebrazo, fémur y tibia, calculada con
  posiciones y no con los ejes del rest) está a **1.2-4.4° p95**: el gesto llega
  al rig con las proporciones del M0, no con las de Kenshi.
- **No son los clips de siempre**: la mano se separa **0.40-1.07 m** y el torso
  **14-32°** del clip de 5 poses en algún instante. Es otra animación, no un
  retoque.
- **Menos claves que el volcado**: 33-87 % menos (313 vs 780 en `chop down`, 520
  vs 2.160 en `bigchopv2`). Nada de una clave por frame ni callbacks: solo
  `ROTATION_3D` (19) y `POSITION_3D` (1, la cadera).
- **Los bloqueos son guardias**, no golpes: en `blk front hi`, `blk rear hi` y
  `blk thrust` el pico de la mano cae en el último fotograma y el "golpe" coincide
  con él. El test admite esa marca degenerada (`impact ≥ peak`) solo en esas seis
  bases; en las de ataque exige `impact > peak`.

### 3.2 Presupuesto de claves: antes / después

El tope subió **solo donde la medida lo pedía**. Antes todas iban a 20; ahora
cada entrada de `CLIPS` declara su `max_keys`:

| base | tope antes | tope ahora | claves antes | claves ahora | peor instante antes | peor instante ahora |
|---|---:|---:|---:|---:|---:|---:|
| `chop down` | 20 | 20 | 313 | 305 | 4.6° | 4.6° |
| `chop left` | 20 | 20 | 331 | 334 | 6.4° | 6.4° |
| `bigchopv2` | 20 | **26** | 400 | **520** | **17.4°** | **8.0°** |
| `heavy downcut` | 20 | 20 | 400 | 400 | 7.3° | 7.3° |
| `downward combo` | 20 | 20 | 400 | 400 | 8.9° | 10.8° |
| `chop down static` | — | 20 | — | 306 | — | 5.0° |
| `heavy swing` | — | 20 | — | 400 | — | 10.4° |
| `desperate attack` | — | 20 | — | 294 | — | 4.1° |
| 6 bloqueos | — | 20 | — | 1.468 | — | 2.1-4.9° |

Coste medido: **+120 claves** en `bigchopv2` (400 → 520; 20 → 26 por track) y
**2.468 claves** de las nueve bases nuevas. `chop down`/`chop left` no se
inflaron: ya bajaban de 7° con 20. El presupuesto del test es
`keys_total ≤ 20 tracks × max_keys` y `max_keys ≤ 30`; el máximo real es 26.

### 3.3 Coste de construcción (caché fría)

El presupuesto de `test_budget_perf.gd` mide **82 builds con caché fría** (una
vez al arrancar): la primera construcción de cada una de las 14 bases más el
retiming de las 82 técnicas. Antes de optimizar: **971.8 ms**. Después:
**218-251 ms** en pasadas consecutivas (**4.0×**), con la misma fidelidad.
Presupuesto: **315 ms** (251 + 25 %).

Qué movió la aguja, medido:

| cambio | de dónde a dónde |
|---|---|
| `angle_deg` por producto escalar (sin `a*b⁻¹`) | acelera todas las comparaciones; no aislado |
| caché de pose por tiempo dentro de la construcción | claves 280 → 90 ms |
| una pasada por candidato en `_prepare` (pose + marcas) | preparación 212 → 115 ms |
| candidatos fotogramas + **un** punto medio (2×, no 3×) | subdivisión 447 → ~180 ms |
| estadísticas de intervalo cacheadas (coste + peor error + peor k) | subdivisión ~180 → ~60 ms |
| puntos medios **solo** en `bigchopv2`/`downward combo`/`heavy swing` | subdivisión ~60 → ~30 ms; preparación ~115 → ~90 ms |
| cadena mundial **una vez por clave y cadena** | claves ~90 → ~40 ms |
| solo huesos necesarios + caché de `_created_world` | claves ~40 → ~35 ms |

El detalle está en `docs/testing-aceptacion.md` §2.3.1. No se tocó el contrato
público (`fitted`, `build`, `retimer_for`, `rig_for`, `CLIPS`).

### 3.4 Qué se reconstruye y qué no

Se conservan: **duración exacta**, el reparto temporal del gesto (pico y golpe en
su sitio), el plano del corte, la inclinación y el giro del torso, el descenso de
cadera y la flexión de codo con el ángulo medido.

No se conservan: el avance de la raíz (decisión del M0), los dedos de pie, la
mandíbula, los huesos de arma (`Prop1/2`), el reparto del torso en **tres**
tramos (el M0 tiene dos: `Spine1` se pierde y el delta mundial conserva la
inclinación total) y el **contacto de suelo** (los pies siguen patinando; no hay
IK).

## 4. Límites medidos

| límite | cuánto | por qué |
|---|---|---|
| **tope por clip** | `bigchopv2` 26; el resto 20 | el latigazo del hacha recorre ~40°/fotograma a 24 fps; con 20 claves (una cada 142 ms) la interpolación lineal no lo seguía y daba 17.4°. Con 26 da **8.03°** (medido) y margen sobre el presupuesto de 12°. `heavy swing` llega a 10.4° con 20: no se sube. |
| **presupuesto de claves** | ≤ 30 por track y ≤ 600 por clip | el encargo; el máximo real es 26 × 20 = 520 |
| **cadencia** | hueco mediano ≤ 250 ms | un track con un tramo muerto dejaría la pose congelada; las bases quedan en 39-241 ms de mediana (241 ms en `heavy swing`, 4 s con 20 claves) |
| **pies plantados (BS)** | ancla única por pie y tobillo a 0.09–0.11 m | `clip_fit._plant_feet` resuelve la pierna con IK de 2 huesos; ver `docs/m0-calidad-visual.md`. Sin pasos en esta pasada |
| **hoja** | 25–64 cm libre del torso | la malla real (guarda → punta) se mide en `test_clip_visual.gd`; la auditoría BT mide desde la muñeca (proxy) |
| **topología del torso** | `hips→chest` y `chest→head` no son comparables (8-16°) | el Biped tiene `Spine`+`Spine1`+`Spine2` y el M0 `spine`+`chest`; la dirección a través de la cadena depende de longitudes que no coinciden. Por eso el test mide **segmentos de un solo hueso** |
| **sin la referencia no hay clip** | el juego usa el de 5 poses | el volcado no se commitea ni se hornea: en una máquina sin Kenshi/el volcado, `fitted()` devuelve el clip de siempre (§6) |
| **brazos 18 % más cortos** | el arco es ×0.84 | 0.50 m los nuestros (0.27 + 0.23) frente a 0.61 m los de Kenshi |
| **una animación por vez** | — | cada clip es una animación base; las técnicas que usan otra animación siguen con su clip |

## 5. Cómo se usa (lo que cablea el coordinador)

```gdscript
const CF := preload("res://scripts/clip_fit.gd")

var fit := CF.fitted(sk, skeleton_path, "chop down")   # 20 tracks, 0.967 s
var anim: Animation = fit.anim                          # ya cacheado
var rt: Retimer = CF.retimer_for(fit, tech)              # marcas del FCS
var played: Animation = rt.retime_animation(anim)        # duración = playback_s
```

- `fit.fitted` dice si se reconstruyó (`false` = respaldo de 5 poses).
- `fit.marks` trae `peak_frac` / `impact_frac` medidos en el volcado (para
  comparar con el reparto del FCS).
- `fit.tracks[hueso]` trae `count`, `ref_times` (instantes del volcado) y
  `key_times` (instantes de la clave, con el desplazamiento deliberado).
- `retimer_for` escala las fases del FCS por `duración / playback_s` porque el
  volcado está a velocidad nativa: `Downward cut` reproduce `chop down` a 0.967 /
  0.863 = 1.12×. Comprobado con todas las técnicas de `combat.json` que usan
  estas bases (**16 de las 44**; los mods usan además `chop down static`,
  `chop left`, `bigchopv2` y `downward combo`, y el selector los retimea igual).

## 6. Respaldo: el juego no depende del volcado

`available()` cachea el `file_exists` y `fitted()` devuelve un clip de 5 poses
según el `fallback` de `CLIPS` (`clip_downward.gd`, `clip_lateral.gd`,
`clip_bigchop.gd`, `clip_heavy.gd`, `clip_combo.gd` o el sagital de
`bone_clip.gd`) con `fitted = false` y `reason`. El test lo comprueba poniendo
`CLIP_FIT_REFERENCE_DIR` a una carpeta inexistente, limpiando la cache y
recargando; se prueba con `chop down`, un bloqueo y `desperate attack`.
**Consecuencia honesta:** hoy el juego, sin el volcado, sigue jugando los clips
de 5 poses; para que los densos lleguen a una máquina sin Kenshi hay que
**destilar los números** (tabla de ángulos por clave, escrita por nosotros) a
constantes del juego. Eso sería contenido propio y pasaría por el A/B como
cualquier cambio de clip; este carril deja el camino medido y probado.

### 6.1 Por qué `desperate attack` se queda en el respaldo sagital

Se midió su mano derecha respecto a la cadera: empieza **0.96 m adelante**, sube a
**0.71 m** sobre la cadera en el pico (54 %) y cae a **0.09 m** en el golpe
(55 %), sin cruzar el eje del cuerpo. No es lateral (`chop left` barre 0.24 m de
lado) y su pico queda por debajo del **0.86 m** del descendente: es un tajo corto
hacia adelante y abajo, así que el respaldo genérico (sagital) es el que menos
miente. Con el volcado presente manda el clip denso, que es el que se juega.

## 7. Verificación

```bat
:: 1. test del generador (standalone; sin volcado sale 0 diciendo "no disponible")
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_fit.gd
:: == CLIP FIT OK ==  (543 checks)

:: 2. las suites del proyecto (39 en verde, exit 0; las 3 de aceptación van aparte)
re.cmd game -Test
```

Los 543 checks cubren: disponibilidad y parseo de los **14 volcados** (30 huesos,
19 mapeados, marcas del gesto, respaldo declarado), que las 14 bases tengan
técnica en `combat.json`; por animación: duración medida, 20 tracks (19 + cadera),
paths reales, **12 hasta el tope del clip** (20 o 26), monotonía, cuaterniones
unitarios, que no haya tracks de método/valor, menos claves que el volcado,
**cadencia** (tracks de 0 a la duración, hueco mediano ≤ 250 ms), **marcas < 5°**,
**cadera < 5 cm**, curva p95 < 12° y máx < 25°, segmentos p95 < 10° y máx < 20°,
**`BonePose == claves`** (aplicar las claves a mano da la misma pose a < 1 mm),
las diferencias deliberadas (twist de muñeca 0.8-5°, fémur al 97 %, claves
desplazadas ≤ 1 %), y **distinto del clip de 5 poses** (mano > 0.15 m, torso >
5°); más cache, respaldo y el retiming de las **16 técnicas de `combat.json`**
que usan estas bases.

## 8. Qué falta

1. ~~Cablear el selector~~ — **hecho** (`clip_selector.gd`): `build()` usa
   `dense_clip()` si hay volcado, `uniform_times()` para el control del A/B y un
   idle de 20 tracks. Ver `docs/m0-clips.md` §0.1.
2. **A/B ciego con los clips densos** (`re game -Play -AB`): esto mide parecido,
   no "se siente mejor"; y el A/B anterior salió sin evidencia justo porque los
   clips eran la misma plantilla.
3. ~~Más bases~~ — **hecho**: `chop down static`, `heavy swing`,
   `desperate attack` y los seis bloqueos están en `CLIPS` con su respaldo y sus
   543 checks. Las de Nitoryu que usan `chop down static`/`chop left` entran
   solas por `animation`.
4. ~~Decidir el tope de claves~~ — **hecho**: por clip en `CLIPS`; 26 en
   `bigchopv2` baja el peor instante de 17.4° a 8.0°, el resto se queda en 20 y
   todas las bases cumplen ≤ 12°.
5. **Destilar a constantes** (§6) si los clips densos tienen que jugarse sin la
   referencia local.
6. ~~IK de dos huesos~~ — **hecho** en el carril BS para plantar el pie de
   apoyo (ancla fija); falta el paso con *foot lock* por fase y el IK de punta
   (`docs/m0-calidad-visual.md` §5).
7. **Bloqueos en el selector**: hoy son densos por `animation`, pero su `clip`
   sigue etiquetado `sagital` (la regla por nombre no distingue una guardia). Si
   el A/B necesita comparar guardias, habrá que añadir una séptima clase.
