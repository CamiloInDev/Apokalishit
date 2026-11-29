# Clips densos ajustados a la medida (`clip_fit.gd`)

> **Carril BI (fidelidad de animación).** Los clips del M0 se escribieron a mano
> con 5-7 poses: se parecen al gesto, pero **el A/B ciego salió sin evidencia**
> (18 pares → 9/9, p = 1.0) y al ojo son "la misma animación". Este carril cambia
> la fuente: en vez de elegir poses, **muestrea la trayectoria medida** y escribe
> **12-20 claves por hueso**, con una rejilla distinta por cadena y pequeñas
> diferencias deliberadas para que sea reconstrucción propia.
>
> De la referencia se usan **números** (ángulos, tiempos, alturas), no keyframes:
> el volcado vive en `re/kenshi/reference/` (**ignorado por git**, verificado con
> `git check-ignore`), **no se hornea en `game/assets`** y **no se commitea**. Si
> no está, el generador devuelve el clip de 5 poses de siempre (§6).
>
> Última pasada: 2026-11-29, rama `lane-bi`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_fit.gd` | lee el volcado crudo, elige los instantes por cadena, reconstruye la pose sobre nuestro `Skeleton3D` y devuelve el `Animation` (20 tracks). Cache por esqueleto y nombre. |
| `game/scripts/test_clip_fit.gd` | test **standalone**: **177 checks** (duración, claves, marcas, curva, geometría, diferencias deliberadas, cache, respaldo y retiming por técnica). |
| `docs/m0-clip-fit.md` | este documento. |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_fit.gd
== CLIP FIT OK ==   (177 checks)
```

No se tocaron `clip_selector.gd`, `arena_model.gd`, `ab_test.gd`,
`game.ps1`, `bone_clip.gd` ni los `clip_*.gd` existentes (los cablea el
coordinador, §7), ni `game/data/`. El test **no entra en `game.ps1`**: necesita
los volcados locales, igual que `test_reference_clip.gd` y
`test_compare_clips.gd`.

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
su error baja de 3° o cuando llega a 20. Los instantes son las claves del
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
claves donde hace falta: los brazos del latigazo llegan a 20 y el cuello se queda
en 12.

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
| tiempo de las claves interiores | **≤ 0.2 %** del clip (el encargo pedía ≤ 1 %) | desplazamiento suave `amp · sin(2π · 3t/T)`, acotado a ¼ del hueco para no reordenar | el gesto va unas milésimas antes/después |
| paso más corto | **3 %** | el delta del **fémur** se interpola al 97 % hacia la identidad | el muslo recorre 97 % del paso medido |
| descenso de cadera | **2 %** | `hips_height_m × 0.98` | la sentadilla es 2 % más somera |

Todas quedan **por debajo de 5° / 5 cm** respecto de la medida: es lo que
comprueba el test en las marcas.

## 3. Resultado

### 3.1 Las cinco animaciones base

Medido con `test_clip_fit.gd` (41 tiempos para la curva, todas las claves para
las marcas, 8 segmentos de un solo hueso para la geometría):

| animación | duración | claves/track | claves totales | volcado | marcas máx | curva p95 | curva máx | segmentos p95 / máx | cadera | vs clip de 5 poses (mano) |
|---|---|---|---|---|---|---|---|---|---|---|
| `chop down` | 0.967 s | 12-20 | **313** | 780 | **2.98°** | 2.2° | 4.6° | 2.0° / 3.2° | 0.000 m | 0.64 m |
| `chop left` | 1.067 s | 12-20 | **331** | 840 | **3.30°** | 2.8° | 6.4° | 2.3° / 3.3° | 0.000 m | 0.40 m |
| `bigchopv2` | 2.833 s | 20-20 | **400** | 2.160 | **4.46°** | 8.1° | 17.4° | 8.0° / 11.7° | 0.000 m | 1.08 m |
| `heavy downcut` | 1.633 s | 20-20 | **400** | 1.260 | **4.11°** | 3.3° | 7.3° | 3.1° / 5.8° | 0.000 m | 0.71 m |
| `downward combo` | 1.733 s | 20-20 | **400** | 1.350 | **3.02°** | 4.4° | 8.9° | 3.8° / 6.9° | 0.000 m | 0.88 m |

Lectura:

- **En las marcas** (las claves: lo que de verdad se guarda) las cinco están a
  **≤ 4.5°** de la medida, que es el encargo, y la cadera a **0.000 m**. Lo que
  queda es la diferencia deliberada, no error.
- **Entre claves** la curva se separa más: p95 **2-8°** y peor instante
  **4.6-17.4°** (el peor es el latigazo de `bigchopv2`, 2.83 s con 20 claves =
  una clave cada 142 ms). Eso es el precio del tope de 20 claves, y es lo que
  mide el test (p95 < 12°, máx < 25°).
- **La geometría** (dirección de húmero, antebrazo, fémur y tibia, calculada con
  posiciones y no con los ejes del rest) está a **2-8° p95**: el gesto llega al
  rig con las proporciones del M0, no con las de Kenshi.
- **No son los clips de siempre**: la mano se separa **0.40-1.08 m** y el torso
  **13-32°** del clip de 5 poses en algún instante. Es otra animación, no un
  retoque.
- **Menos claves que el volcado**: 60-81 % menos (313 vs 780 en `chop down`, 400
  vs 2.160 en `bigchopv2`). Nada de una clave por frame ni callbacks: solo
  `ROTATION_3D` (19) y `POSITION_3D` (1, la cadera).

### 3.2 Qué se reconstruye y qué no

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
| **tope de 20 claves** | peor instante 17.4° en `bigchopv2` | el latigazo del hacha recorre ~40° por fotograma a 24 fps; con una clave cada 142 ms la interpolación lineal no puede seguirlo. Subir a 26-30 claves bajaría el máx a ~10°, pero el encargo pide 12-20. |
| **pies que patinan** | igual que en todos los clips | no hay IK ni raíz; el pie sigue la rotación de la pierna |
| **hoja sin calibrar** | — | el `BoneAttachment3D` es fijo: el plano de la hoja es el de la muñeca, y el twist de 2° es justo lo que lo separa del mod |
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
  estas cinco animaciones (**6 de las 44**; las de los mods usan otras bases).

## 6. Respaldo: el juego no depende del volcado

`available()` cachea el `file_exists` y `fitted()` devuelve un clip de 5 poses
(`clip_downward.gd`, `clip_lateral.gd`, `clip_bigchop.gd`, `clip_heavy.gd`,
`clip_combo.gd`) con `fitted = false` y `reason`. El test lo comprueba poniendo
`CLIP_FIT_REFERENCE_DIR` a una carpeta inexistente, limpiando la cache y
recargando. **Consecuencia honesta:** hoy el juego, sin el volcado, sigue
jugando los clips de 5 poses; para que los densos lleguen a una máquina sin
Kenshi hay que **destilar los números** (tabla de ángulos por clave, escrita por
nosotros) a constantes del juego. Eso sería contenido propio y pasaría por el A/B
como cualquier cambio de clip; este carril deja el camino medido y probado.

## 7. Verificación

```bat
:: 1. test del generador (standalone; sin volcado sale 0 diciendo "no disponible")
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_fit.gd
:: == CLIP FIT OK ==  (177 checks)

:: 2. las suites del proyecto (este carril: 34 en verde, exit 0)
re.cmd game -Test
```

Los 177 checks cubren: disponibilidad y parseo de los 5 volcados (30 huesos,
19 mapeados, marcas del gesto); por animación: duración medida, 20 tracks (19 +
cadera), paths reales, 12-20 claves por track, monotonía, cuaterniones unitarios,
que no haya tracks de método/valor, menos claves que el volcado, **marcas < 5°**,
**cadera < 5 cm**, curva p95 < 12° y máx < 25°, segmentos p95 < 10° y máx < 20°,
**`BonePose == claves`** (aplicar las claves a mano da la misma pose a < 1 mm),
las diferencias deliberadas (twist de muñeca 0.8-5°, fémur al 97 %, claves
desplazadas ≤ 1 %), y **distinto del clip de 5 poses** (mano > 0.15 m, torso >
5°); más cache, respaldo y el retiming de las 6 técnicas de `combat.json` que
usan estas bases.

## 8. Qué falta

1. ~~Cablear el selector~~ — **hecho** (`clip_selector.gd`): `build()` usa
   `dense_clip()` si hay volcado, `uniform_times()` para el control del A/B y un
   idle de 20 tracks. Ver `docs/m0-clips.md` §0.1.
2. **A/B ciego con los clips densos** (`re game -Play -AB`): esto mide parecido,
   no "se siente mejor"; y el A/B anterior salió sin evidencia justo porque los
   clips eran la misma plantilla.
3. **Más bases**: `chop-down-static`, `desperate attack`, `heavy swing`,
   `blk-*` y las de Nitoryu ya están volcadas en `re/kenshi/reference/`; añadir
   una entrada a `CLIPS` y un respaldo basta.
4. **Decidir el tope de claves**: 20 es el encargo; con 26-30 el peor instante de
   `bigchopv2` bajaría de 17° a ~10°.
5. **Destilar a constantes** (§6) si los clips densos tienen que jugarse sin la
   referencia local.
6. **IK de dos huesos** si se quiere que el paso deje de patinar y que el ancla
   del pie sea comparable.
