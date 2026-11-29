# Comparación numérica de clips M0 — cuánto se parece lo propio a la referencia

> **Carril AL (comparación).** Mide, con números reproducibles, la distancia entre
> los **tres clips propios** (`bone_clip.gd`, `clip_lateral.gd`,
> `clip_downward.gd`) y los dos clips de **referencia** medidos del mod
> (`katana_zangeki1` descendente y `katana_kiriharai` lateral). No cambia ningún
> clip: pone la vara para que la siguiente pasada se discuta con datos.
>
> La referencia es de un **mod de terceros** (Steam Workshop): se carga solo en
> local desde `re/kenshi/reference/` (**ignorado por git**) para mirarla y
> medirla. **Nada de esto se hornea en `game/`** (regla 1 de `CLAUDE.md`,
> `docs/anim-retarget.md` §6). Lo que queda en el repo son las **herramientas** y
> estos números.
>
> Última pasada: 2026-11-29. Rama `lane-al`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/dump_our_clips.gd` | construye los 3 clips con su técnica real y escribe `ours_*.json` + `mca_*_rig.json` (41 muestras, local) |
| `game/scripts/clip_measure.gd` | las medidas (ángulos y metros) y el muestreo, compartidos por el volcado y su test |
| `game/scripts/test_compare_clips.gd` | test **standalone**: 78 checks de invariantes del volcado y de la comparación |
| `scripts/compare_clips.py` | compara `ours_*` con la referencia e imprime tablas, veredicto y ranking (stdlib) |
| `docs/m0-comparacion.md` | este documento |

```bat
:: 1. volcar (necesita el .glb; la referencia es opcional)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/dump_our_clips.gd

:: 2. comparar
python scripts\compare_clips.py
::    el mismo con --strict sale 1 si un delta duro se pasa
python scripts\compare_clips.py --strict

:: 3. test de las invariantes (sale 0; "no disponible" si faltan volcados)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_compare_clips.gd
```

No se tocaron `bone_clip.gd`, `clip_lateral.gd`, `clip_downward.gd`,
`clip_selector.gd`, `arena_model.gd`, `ab_test.gd`, `game/data/`, `game/scenes/`
ni `game.ps1`. El único archivo existente que se tocó es
`scripts/test_ogre_keyframes.py`, y solo para que deje de romperse cuando en
`reference/` hay volcados que no son suyos (los `mca_*` ya lo rompían antes de
esta tarea; ahora se saltan los JSON sin `keyframe_count`/`tracks`).

## 2. Método

### 2.1 Qué se vuelca

| archivo | qué es |
|---|---|
| `ours_sagital.json` | `BoneClip` con la técnica **Downward cut** (`chop down`, 0,863 s) |
| `ours_lateral.json` | `ClipLateral` con **Cut left** (`chop left`, 0,688 s; termina en el impacto) |
| `ours_downward.json` | `ClipDownward` con **Downward cut** (`chop down`, 0,863 s) |
| `mca_katana_zangeki1_rig.json` | `katana_zangeki1` (1,875 s) cargado con `reference_clip.gd` |
| `mca_katana_kiriharai_rig.json` | `katana_kiriharai` (1,667 s) idem |

Cada JSON lleva: `clip`, `duration_s`, `samples` (41), las **marcas** del gesto
(`peak`, `hesitate`, `impact`, normalizadas), `measures` (una lista de 41
números por articulación), `hand` (`[t, x, y, z]` de la mano respecto a la
cadera) y `bones` (`{hueso: [{t, q}]}` con `q` = delta de rotación en el mundo
del rig respecto al rest, el mismo convenio que el volcado de MCA).

**Por qué la referencia se mide sobre nuestro rig.** `mca_*.json` solo trae
cuaterniones de delta y la altura de la cadera: no tiene posiciones de mano ni
de pies, así que no se puede medir en metros. `mca_*_rig.json` es ese mismo clip
retargeteado a `m0_mannequin.glb` y muestreado **por el mismo código** que los
nuestros (`clip_measure.gd`). Es la única forma honesta de poner los dos en la
misma vara, y es el camino que ya usa `docs/anim-retarget.md`.

**Emparejamiento.** `lateral` ↔ `kiriharai` (los dos son barridos laterales).
`sagital` y `downward` ↔ `zangeki1`: es el único descendente medido, así que los
dos se comparan contra el mismo y la diferencia entre ellos dice cuál se parece
más. `sagital` no tiene una referencia propia (`chop down` está volcado del
`.skeleton` pero no retargeteado a nuestro rig: en local solo hay dos
`mca_*.json`).

### 2.2 41 muestras y tiempo normalizado

Las duraciones no coinciden (0,688 s frente a 1,667 s), así que se muestrea
`t = t_s / duración` en 41 puntos (0, 1/40 … 1). Las marcas del `Retimer` se
guardan normalizadas y el comparador mide también **en esas marcas**
(`hesitate` e `impacto`), no solo el promedio de la curva.

Esto compara **forma y tiempo relativo**, no "el mismo fotograma del mismo
golpe": el `hesitate` de `Cut left` (50 %) cae en un punto del clip que en
`kiriharai` corresponde a otro gesto. Las dos lecturas (curva y marcas) se
imprimen justamente porque pueden discrepar.

### 2.3 Qué se mide

Convenio de `scripts/ogre_measure.py`, adaptado al rig M0: `x` = derecha
**negativa**, `y` = arriba, `z` = atrás (**adelante = −z**). Torso con el signo
de `bone_clip.gd`: inclinarse adelante es **negativo**.

| métrica | qué es | unidad |
|---|---|---|
| `shoulder_swing_deg` | ángulo 3D entre el húmero y su rest (0..180) | grados |
| `shoulder_pitch_deg` | pitch sagital firmado del húmero (+ = adelante) | grados |
| `elbow_deg` | flexión del codo (0 = recto), en 3D y descontando el rest | grados |
| `torso_pitch_deg` | inclinación del torso (negativo = adelante) | grados |
| `torso_yaw_deg` | giro del torso por la línea de hombros (+ = hombro derecho atrás) | grados |
| `knee_R_deg` | flexión de la rodilla derecha (negativo = flexionada) | grados |
| `hand_height_m` | mano derecha sobre la cadera | m |
| `hand_forward_m` | mano adelante de la cadera | m |
| `hand_lateral_m` | mano a la derecha (negativo) / izquierda (positivo) | m |
| `stance_width_m` | separación lateral de los tobillos | m |
| `hips_drop_m` | descenso de la cadera respecto al rest | m |
| `step_m` | avance del pie derecho respecto al izquierdo | m |

**Por qué el hombro duro es el swing 3D y no el pitch sagital.** Cuando el brazo
barre en el plano lateral, la proyección sagital del húmero se vuelve ambigua y
**salta de signo**: medido en `kiriharai`, el pitch del hombro va de −56° a
+153° pasando por +139° en plena pasada, lo que da un Δ aparente de **172°** sin
que el brazo esté en otra parte. El swing 3D no tiene ese problema (0..180,
estable) y es el que decide. El pitch sagital se sigue imprimiendo como aviso
porque es la medida de `docs/referencia-kenshi.md` §5 y sí sirve para los clips
que se mueven en ese plano. Lo mismo con codo y rodilla: la flexión se mide en
3D (la proyección daba −160° en el codo del volcado).

### 2.4 Umbrales y veredicto

| articulación | umbral | tipo |
|---|---|---|
| hombro (swing 3D) | 10° | **duro** |
| torso (inclinación) | 10° | **duro** |
| torso (yaw) | 10° | **duro** |
| rodilla R | 15° | **duro** |
| paso | 0,10 m | **duro** |
| codo, pitch sagital, mano (alto/avance/lateral), ancho de pies, cadera | 15° / 0,15 m / 0,10 m / 0,05 m | aviso |

Un delta duro se evalúa en las **dos marcas** (`hesitate` e `impacto`): falla si
cualquiera de las dos se pasa. `compare_clips.py` imprime `FALLO`/`aviso`/`OK` y
sale 0 aunque haya fallos (son medidas, no errores de la herramienta); con
`--strict` sale 1, que es lo que se usaría como puerta de regresión.

La "puntuación" del resumen es `media(|Δ marca| / umbral)` sobre las cinco
articulaciones duras (menor = más cerca). También se imprime la de curva
(`p95 / umbral`), que mira los 41 tiempos y no dos instantes.

## 3. Resultados

### 3.1 `lateral` vs `katana_kiriharai`

Marcas: hesitate 0,50, impacto 1,00. Duración 0,688 s vs 1,667 s.

| articulación | medio | p95 | máx | Δhesitate | Δimpacto | umbral | estado |
|---|---|---|---|---|---|---|---|
| hombro (swing 3D) | 42,72 | 89,45 | 91,63 | −72,30 | +25,12 | 10 | **FALLO** |
| hombro (pitch sagital) | 84,35 | 162,62 | 172,08 | −172,08 | −28,06 | 15 | aviso |
| codo (flexión) | 37,15 | 67,38 | 73,14 | +61,68 | +6,70 | 15 | aviso |
| torso (inclinación) | 6,17 | 12,78 | 13,21 | +7,74 | −12,59 | 10 | **FALLO** |
| torso (yaw) | 44,42 | 114,05 | 128,82 | +34,47 | −128,82 | 10 | **FALLO** |
| rodilla R | 31,62 | 47,23 | 52,21 | +38,52 | −15,44 | 15 | **FALLO** |
| mano (altura) | 0,29 | 0,54 | 0,55 | −0,51 | +0,12 | 0,15 | aviso |
| mano (avance) | 0,44 | 0,69 | 0,74 | −0,35 | +0,44 | 0,15 | aviso |
| mano (lateral) | 0,41 | 0,63 | 0,68 | +0,37 | +0,68 | 0,15 | aviso |
| postura (ancho de pies) | 0,08 | 0,19 | 0,20 | −0,06 | +0,00 | 0,10 | OK |
| cadera (descenso) | 0,11 | 0,17 | 0,18 | +0,18 | −0,01 | 0,05 | aviso |
| paso (L − R) | 0,53 | 0,65 | 0,77 | +0,62 | −0,77 | 0,10 | **FALLO** |

Rangos medidos: **nuestro** swing 0..57°, codo 0..103°, rodilla 0..−39°, mano
0,00..0,25 m; **referencia** swing 17..107°, codo 22..111°, rodilla −24..−71°,
mano 0,11..0,67 m.

Lectura: el codo en el impacto coincide (Δ +6,7°) y el ancho de pies también; el
barrido **cruza el eje** en los dos (nuestro de −0,26 a +0,41 m; el de la
referencia de −0,62 a +0,19). Pero **la mano no sube**: 0,25 m en nuestro pico
frente a 0,67 m en la referencia, y el codo va 62° más doblado en el `hesitate`
(86° vs 24°): el barrido de la referencia es un latigazo con el brazo más
extendido y alto. El yaw de 129° en el impacto **es el espejo a propósito**
(`clip_lateral.gd` barre derecha→izquierda y el mod izquierda→derecha,
`docs/m0-clip-lateral.md` §2): comparado en espejo, `|−52,9 − (−75,9)| = 23°`.

### 3.2 `sagital` vs `katana_zangeki1`

Marcas: hesitate 0,60, impacto 0,77. Duración 0,863 s vs 1,875 s.

| articulación | medio | p95 | máx | Δhesitate | Δimpacto | umbral | estado |
|---|---|---|---|---|---|---|---|
| hombro (swing 3D) | 35,51 | 70,16 | 74,24 | −13,73 | −43,65 | 10 | **FALLO** |
| hombro (pitch sagital) | 44,53 | 158,93 | 177,69 | −74,69 | +32,62 | 15 | aviso |
| codo (flexión) | 72,62 | 131,59 | 132,59 | −20,00 | +68,43 | 15 | aviso |
| torso (inclinación) | 8,62 | 15,69 | 16,36 | +11,47 | +12,77 | 10 | **FALLO** |
| torso (yaw) | 22,84 | 51,09 | 52,17 | +26,20 | +4,57 | 10 | **FALLO** |
| rodilla R | 47,24 | 64,34 | 64,86 | +36,03 | +20,12 | 15 | **FALLO** |
| mano (altura) | 0,30 | 0,76 | 0,78 | −0,22 | +0,16 | 0,15 | aviso |
| mano (avance) | 0,29 | 0,48 | 0,76 | −0,75 | +0,24 | 0,15 | aviso |
| mano (lateral) | 0,23 | 0,50 | 0,53 | −0,31 | −0,37 | 0,15 | aviso |
| postura (ancho de pies) | 0,19 | 0,24 | 0,26 | −0,14 | −0,18 | 0,10 | aviso |
| cadera (descenso) | 0,21 | 0,29 | 0,29 | +0,19 | +0,21 | 0,05 | aviso |
| paso (L − R) | 0,70 | 1,24 | 1,26 | +0,50 | +0,60 | 0,10 | **FALLO** |

Rangos: **nuestro** swing 0..61°, codo 0..84°, rodilla 0..−60°, mano 0..0,23 m;
**referencia** swing 12..117°, codo 10..139°, rodilla −56..−113°, mano
−0,01..0,86 m.

Lectura: el clip sagital es un golpe **más pequeño** que `zangeki1` en todo
(swing 61° vs 117°, mano 0,23 vs 0,86 m, codo 84° vs 139°). Aun así es el que
mejor coincide **en las dos marcas** (3,33): en el impacto la referencia ya ha
bajado el brazo (swing 49°) y el nuestro está abajo (6°), y el yaw coincide
(+4,6°).

### 3.3 `downward` vs `katana_zangeki1`

Marcas: hesitate 0,60, impacto 0,77. Duración 0,863 s vs 1,875 s.

| articulación | medio | p95 | máx | Δhesitate | Δimpacto | umbral | estado |
|---|---|---|---|---|---|---|---|
| hombro (swing 3D) | 28,95 | 80,95 | 121,29 | +121,09 | −22,61 | 10 | **FALLO** |
| hombro (pitch sagital) | 46,82 | 151,05 | 172,30 | +130,82 | +49,60 | 15 | aviso |
| codo (flexión) | 26,30 | 55,66 | 57,05 | +25,75 | −2,30 | 15 | aviso |
| torso (inclinación) | 8,36 | 17,96 | 18,70 | +14,68 | +14,44 | 10 | **FALLO** |
| torso (yaw) | 12,62 | 32,80 | 40,55 | +21,81 | −39,18 | 10 | **FALLO** |
| rodilla R | 60,22 | 78,60 | 80,84 | +56,48 | +40,97 | 15 | **FALLO** |
| mano (altura) | 0,21 | 0,71 | 0,87 | +0,56 | **+0,01** | 0,15 | aviso |
| mano (avance) | 0,33 | 0,53 | 0,76 | −0,75 | +0,29 | 0,15 | aviso |
| mano (lateral) | 0,16 | 0,45 | 0,64 | −0,45 | −0,09 | 0,15 | aviso |
| postura (ancho de pies) | 0,19 | 0,24 | 0,26 | −0,14 | −0,18 | 0,10 | aviso |
| cadera (descenso) | 0,25 | 0,32 | 0,33 | +0,26 | +0,28 | 0,05 | aviso |
| paso (L − R) | 0,74 | 1,12 | 1,12 | +0,90 | +1,07 | 0,10 | **FALLO** |

Rangos: **nuestro** swing 0..170°, codo 0..141°, rodilla 0..−38°, mano
0..0,88 m; **referencia** swing 12..117°, codo 10..139°, rodilla −56..−113°,
mano −0,01..0,86 m.

Lectura: es el que mejor reproduce **el golpe en sí**: en el impacto la mano cae
justo donde la referencia (Δ altura **+1 cm**), el codo también (Δ −2,3°) y el
arco vertical de la mano es el mismo (0,88 m frente a 0,87). Lo que falla es **el
amago**: nuestro hombro sube a 170° de swing (húmero casi vertical hacia arriba)
y la referencia se queda en 117°; y el pico de nuestro clip cae en el 33 %
(0,55 × hesitate) mientras el de `zangeki1` cae en el 53 % de su clip. Por eso
en el `hesitate` el Δ de altura es +0,56 m: a esa altura del gesto la referencia
ya está bajando el arma.

## 4. Veredicto

**Los tres clips fallan las cinco articulaciones duras.** No hay sorpresa: la
vara la pone un mod que mantiene una guardia de katana (rodillas 56–113°, cadera
0,24–0,37 m más baja, pies más abiertos) y nuestro M0 decidió hace dos carriles
una postura más erguida y plantada.

| clip | referencia | marcas | curva | fallos duros |
|---|---|---|---|---|
| `sagital` | `katana_zangeki1` | **3,33** | 6,07 | 5 |
| `downward` | `katana_zangeki1` | 6,39 | **5,91** | 5 |
| `lateral` | `katana_kiriharai` | 6,33 | 6,25 | 5 |

Y qué está más cerca de qué:

- **En las marcas** (`hesitate` + `impacto`) el más cercano a `zangeki1` es el
  **sagital** (3,33): en el impacto ya está abajo y el yaw coincide. En la
  **curva** el más cercano es el **downward** (5,91): reproduce el recorrido y el
  codo del golpe, pero su amago se pasa de alto.
- El **mejor número de toda la tabla** es del `downward` en el impacto: mano a
  +1 cm, codo a 2,3°, mano lateral a 9 cm. El gesto del descendente está bien
  copiado; lo que no está copiado es la **guardia** (postura) y **cuándo** sube
  el arma.
- El `lateral` es el que más se aleja, y no solo por la postura: su mano no sube
  (0,25 vs 0,67 m) y su yaw va al revés **a propósito**.
- **Ninguno está a 10° de la referencia**: el mínimo de swing en una marca es
  13,7° y el de rodilla 15,4° (lateral en el impacto, justo por encima del
  umbral). Los umbrales del encargo no los pasa nadie todavía; sirven como puerta
  para la próxima pasada, no como aprobado.

## 5. Qué tocar si se quiere afinar

Todo esto son **números para el carril de animación**, no cambios hechos. Cualquier
cambio del clip pasa por `re game -Test` y por el A/B ciego: esto mide parecido,
no "se siente mejor".

1. **Postura (los tres clips, la diferencia más sistemática).** La referencia
   flexiona la rodilla **56–113°**; nosotros **38–60°**. Y baja la cadera 0,24 m
   (lateral) y 0,37 m (descendente); nosotros 0,08 y 0,15. Subir `SHIN_*` y
   `HIPS_DROP` hasta que la rodilla ronde −70° y la cadera −0,20 m en el
   impacto, manteniendo los tobillos a 0,08–0,10 m (contragiro del pie, que ya
   está). Eso ataca los Δ de rodilla (+20 a +56°) y de cadera (+0,18 a +0,28 m)
   de una vez. `stance_width_m` dice que la referencia abre los pies a 0,34–0,46 m
   (descendente) y nosotros nos quedamos en 0,20 m: si se quiere copiar la
   guardia, hay que separar los pies, no solo doblar la rodilla.
2. **`downward`: bajar el amago.** `SHOULDER` pasa de −3,00 a ~−1,90 y `ELBOW`
   del amago de 1,40 a ~1,00: el pico de swing bajaría de 170° a ~115–120° (la
   referencia 117) y la mano se quedaría en ~0,85 m, que ya es lo que mide. El
   codo en el `hesitate` (80° vs 54°) también se abre con eso.
3. **`lateral`: subir la mano.** El pico de la referencia está a 0,67 m sobre la
   cadera; el nuestro a 0,25. Subir el codo del pico (`ELBOW` 1,80) y el pitch
   del hombro (−0,70) para que la mano suba sin perder el cruce; y abrir el codo
   antes del impacto (86° → ~24° en el `hesitate`), que es lo que hace el
   latigazo. El yaw **no se toca**: la dirección invertida es una decisión
   (espejo) y contra este clip siempre va a dar ~129°; en espejo son 23°.
4. **Torso: inclinarse más y antes.** La referencia va a −25° en el `hesitate`
   (nuestro −8,8 a −13,7) y a −29° en el impacto (nuestro −13 a −16). Unos
   10–12° más de `SPINE`/`CHEST` negativos en el amago cierran ese Δ sin tocar
   el resto.
5. **Paso: no se toca por esta vía.** El `step_m` de la referencia no es una
   postura, es **patinaje**: al quitarle la raíz horneada (`docs/anim-retarget.md`
   §3.3) sus pies se deslizan −1,15..+0,87 m. Comparar el paso así siempre va a
   fallar. Para medir postura de pies de verdad hace falta un clip de referencia
   con la raíz conservada (o plantar el pie con IK) — `stance_width_m` es lo
   único que se puede comparar hoy.

## 6. Límites

| límite | por qué | cuánto se nota |
|---|---|---|
| **solo 2 clips de referencia** | de los 14 volcados de katana solo 2 están retargeteados a nuestro rig | el `sagital` no tiene pareja propia: se compara contra el descendente |
| **tiempo normalizado, no el mismo gesto** | la duración y el reparto de fases son distintos (el pico de `zangeki1` en 53 %, el nuestro en 33 %) | el Δ en las marcas mezcla pose y tiempo: por eso se imprimen curva y marcas |
| **sin raíz** | los dos caminos tiran el avance (decisión del M0) | el paso no es comparable; el ancho de pies sí |
| **brazo más corto** | 0,50 m el nuestro (0,27 + 0,23) frente a 0,61 m el de Kenshi | los arcos salen ×0,84; la mano no puede llegar tan lejos |
| **proyección sagital** | con el brazo fuera del plano el pitch se vuelve ambiguo (172° aparentes) | el veredicto usa el swing 3D; el pitch solo avisa |
| **la hoja no se mide** | el `BoneAttachment3D` es fijo y no está calibrado contra el mod | lo que se compara es la mano y los huesos, no el plano de la hoja |
| **una sola dirección** | el lateral nuestro barre al revés que `kiriharai` | el yaw del impacto no se puede "arreglar" con estos números |

## 7. Verificación

```bat
re.cmd game -Test
:: 19 suites en verde (esta rama) — el test nuevo NO entra en la lista porque
:: necesita los volcados locales, igual que test_reference_clip.gd

"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_compare_clips.gd
== COMPARACION DE CLIPS OK == (78 checks)

python scripts\compare_clips.py
:: informe + veredicto (sale 0)
python scripts\compare_clips.py --strict
:: el mismo, pero sale 1 si un delta duro se pasa
```

Los 78 checks cubren: técnica y retimer de los tres clips; 41 muestras por
medida; tiempos normalizados monótonos 0..1; medidas finitas y en rango físico;
mano con 41 filas finitas y dentro del alcance; el clip se mueve (swing > 20°,
mano > 0,20 m); marcas del gesto; 19 huesos con 41 claves monótonas y
cuaterniones unitarios; y, si existen los volcados, 41 muestras, medidas
finitas, mano y huesos, y duración igual a la del clip en memoria (para que un
volcado viejo no pase por bueno). Los deltas fuera de umbral se **informan** con
la lista: son el resultado medido, no un fallo de la herramienta.

## 8. Qué falta

1. **Voto humano del A/B** (`re game -Play -AB`): esto dice parecido, no mejor.
2. **Tercer volcado de referencia**: `chop down` (la base del `sagital`) y un
   lateral en la dirección contraria, para poder comparar el `sagital` con su
   propia animación y el `lateral` sin espejo.
3. **La hoja**: calibrar el `BoneAttachment3D` si se quiere comparar el plano de
   la katana y no solo la mano.
4. **IK de dos huesos** si se quiere que el paso y el ancho de pies de la
   guardia se puedan comparar de verdad.
5. Cuando se toque un clip, volver a volcar y comparar: los números de §3 son la
   línea base de esta rama.
