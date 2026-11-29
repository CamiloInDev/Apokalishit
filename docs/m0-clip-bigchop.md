# Cuarto clip propio M0 — golpe pesado por encima de la cabeza (`bigchopv2` medido, poses propias)

> **Carril BE (biblioteca de clips).** El A/B ciego salió **sin evidencia**
> (18 pares → 9/9, p = 1.0) porque las 82 técnicas usan tres clips que comparten
> el mismo reparto de fases: subir, amagar y bajar en 5 poses. La conclusión no
> es repetir la votación, es **una biblioteca de clips distintos**: cada
> animación base con poses propias. Este documento cubre la primera pieza
> nueva: **`bigchopv2`** (la animación de `heavy downcut v2`, 2,024 s de
> playback), un hachazo pesado de dos manos que **se arquea hacia atrás** antes
> de caer y que **tarda medio clip en volver**.
>
> De la referencia se usan **números** (duración, fracciones de tiempo, ángulos,
> arcos); las poses, las constantes y el código son propios. El volcado del mod
> vive en `re/kenshi/reference/` (ignorado por git) y **no se hornea** en
> `game/`.
>
> Última pasada: 2026-11-29, rama `lane-be`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_bigchop.gd` | construye el `Animation` de **6 poses (13 tracks)** con el hachazo pesado; reutiliza `Retimer` y `BonePose` |
| `game/scripts/test_clip_bigchop.gd` | test **standalone**: **122 checks** (tracks, poses, arco, suelo, retiming y diferencia con el descendente) |
| `docs/m0-clip-bigchop.md` | este documento |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_bigchop.gd
== CLIP GOLPE PESADO OK ==
```

No toca `bone_clip.gd`, `clip_downward.gd`, `clip_lateral.gd`,
`clip_selector.gd`, `retiming.gd`, `bone_pose.gd`, `arena_model.gd`,
`ab_test.gd`, `game/data/`, `game/scenes/` ni `scripts/game.ps1`: el **selector
lo cablea el coordinador** (§6). El test tampoco está en `game.ps1` (lo posee
otro carril), igual que `test_clip_downward.gd`.

## 2. Qué se midió de `bigchopv2`

Fuente: `re/kenshi/reference/bigchopv2.json` (30 huesos, 2.160 keyframes) y
`re/kenshi/reference/medidas.json` (`scripts/ogre_measure.py`, unidades de
0,1 m). La técnica que la usa es **`heavy downcut v2`** (`game/data/combat.json`).

| medida | valor |
|---|---|
| duración de la animación | **2,833 s**; la técnica la juega a ×1,4 → **playback 2,024 s** |
| `hesitate` | **20 %** (t 0,567 s) |
| pico de la mano | **30 %** (t 0,85 s) |
| `impact` | **45 %** (t 1,275 s) |
| `reach` (fin del gesto) | 74 % (t 2,097 s) |
| recuperación (impacto → fin) | **55 % del clip** |
| torso (inclinación) | reposo **−6,5°** · amago **+6,1°** · pico **+6,2°** · impacto **−22,2°** · reach −26,7° |
| húmero derecho | reposo **+21,7°** · amago −35,7° · pico **−108,7°** · impacto **+8,3°** |
| codo derecho | reposo +40,9° · amago −72,2° · pico −70,2° · impacto **+6,9°** (casi recto) |
| muñeca der. rel. hombro | amago **(−0,43, −0,13, −0,25) m** · pico **(−0,16, +0,32, −0,06) m** · impacto **(+0,10, −0,49, +0,17) m** |
| cadera (pelvis) | reposo y 0,892 m · amago 0,905 · impacto **0,760** (−0,13 m) |
| avance de la pelvis | **2,32 m** de raíz horneada (se descarta, `docs/anim-retarget.md` §3.3) |
| piernas en el impacto | muslo R **+58,0°** / rodilla R −48,1° · muslo L **−10,8°** / rodilla L −1,9° |
| paso entre pies en el impacto | 0,92 m (lunge); ancho 0,24 m; punta más alta 0,03 m |
| cabeza | baja de 1,63 a 1,30 m entre el amago y el impacto |

**Lo que enseña la medida.** Es el único corte medido que **se arquea hacia
atrás**: el torso va +6° en el amago (los descendentes van −10 a −25) y cae a
−22° en el impacto, o sea **28° de latigazo**. La mano sube hasta 0,32 m **por
encima del hombro** en el pico y cae 0,81 m hasta 0,49 m por debajo en el golpe:
la hoja termina baja y adelante. Y el ritmo es el inverso al de los otros
clips: el impacto llega al **45 %** y la vuelta ocupa **el 55 % restante**
(`impact2_s` = `playback_s`).

**Lo que NO se midió:** la punta de la hoja. `medidas.json` no trae la malla de
la katana de este clip, solo la muñeca; el plano de la hoja es, por tanto, el
de nuestra muñeca (§5).

## 3. Qué se eligió propio

### 3.1 Poses (6 marcas)

Las 5 marcas de los otros clips (`reposo → pico → amago → impacto →
recuperación`) se quedan cortas: no hay sitio para el **asentamiento** que hace
lenta la vuelta. Se añade una sexta pose entre el impacto y la recuperación.
`SRC_MARKS = [0, 0,22, 0,42, 0,62, 0,82, 1,00]`.

Ángulos propios (radianes) y lo que dan **medido en el rig**:

| pose | hombro pitch / yaw | codo | muñeca | clavícula yaw | torso (espina+pecho) | mano rel. cadera (x, y, z) | punta de la hoja (y, z) | hombro medida | codo medido | torso medido | rodilla / cadera |
|---|---|---|---|---|---|---|---|---|---|---|---|
| reposo | 0 / 0 | 0 | **0,40** | 0 | −0,16 / −0,08 | (−0,22, +0,01, +0,04) | (0,03, −0,83) | 14° | 180° | −9° | −57° / −0,104 m |
| carga | **−1,55 / −0,20** | **−0,80** | −0,20 | −0,15 | 0,00 / 0,02 | (−0,16, **+0,65**, +0,51) | (**1,79**, +1,68) | 88° | 134° | 0° | −80° / −0,200 m |
| amago | **−1,90 / −0,20** | **−1,50** | **−0,60** | −0,08 | 0,10 / 0,06 | (−0,18, **+0,77**, +0,35) | (**2,62**, +0,33) | 100° | 94° | **+6°** | −89° / −0,250 m |
| impacto | **+0,74 / −0,10** | +0,20 | **+0,30** | +0,12 | −0,42 / −0,22 | (−0,09, **−0,05**, **−0,33**) | (0,21, **−1,43**) | 9° | **169°** | **−24°** | **−99°** / −0,300 m |
| asentamiento | +0,55 / −0,10 | +0,25 | +0,30 | +0,06 | −0,36 / −0,20 | (−0,13, −0,04, −0,26) | (0,17, −1,34) | 6° | 166° | −21° | −96° / −0,280 m |
| recuperación | 0 / 0 | 0 | 0,40 | 0 | −0,16 / −0,08 | (−0,22, +0,01, +0,04) | (0,03, −0,83) | 14° | 180° | −9° | −57° / −0,104 m |

La punta de la hoja va en coordenadas del **mundo** (y, z) y **z negativo es
adelante** (el M0 mira a −Z): la guardia la deja a 0,83 m adelante y casi en el
suelo, el amago a 2,62 m de alto, y el impacto a 0,21 m de alto y 1,43 m
adelante. La mano va **relativa a la cadera**, el mismo convenio que
`docs/m0-clip-downward.md` §3.1.

Por qué estos números y no otros:

- **El amago se arquea.** `SPINE`/`CHEST` van **positivos** en el amago (+0,10 /
  +0,06 → **+5,8°** medidos, la referencia +6,1) porque `spine`/`chest` apuntan
  hacia arriba y el signo positivo los echa **atrás**. En el impacto caen a
  −0,42 / −0,22 → **−23,9°** (referencia −22,2): **30° de latigazo**, el doble
  que el descendente, que va inclinado adelante todo el clip.
- **La hoja sube 2,62 m.** Con el codo **negativo** (−1,50) el antebrazo se
  pliega hacia arriba por detrás del hombro (la misma receta que el descendente,
  `docs/m0-clip-downward.md` §3.1) y el húmero se queda a **−109°**, o sea 19°
  pasada la vertical como el **−108,7** de la referencia. La mano pasa a
  **0,77 m sobre la cadera** (la referencia, 0,32 m sobre el hombro) y la punta
  de la hoja a **2,62 m**, por encima de la cabeza.
- **El brazo cae de verdad.** En el impacto el hombro baja a 0,74, el codo se
  estira (169° interiores ≈ 11° de flexión, la referencia 6,9) y la mano queda
  **0,50 m por debajo del hombro y 0,33 m adelante**: el hachazo acaba con la
  hoja a **0,21 m del suelo y 1,43 m por delante**. El descendente acaba con la
  punta a 0,25 m de alto pero solo 0,82 m adelante.
- **La muñeca solo orienta la hoja** (−0,60 en el amago, +0,30 en el golpe):
  es el recurso del agarre fijo de `BoneAttachment3D` (§5).
- **La clavícula** (`shoulder.R`) lleva el hombro **atrás** en la carga
  (−0,15) y **adelante** al cruzar (+0,12): son 15° de recorrido que dan el
  alcance del hachazo de dos manos. Sin ese track el clip serían 12 huesos y el
  hombro no acompañaría.

### 3.2 Piernas resueltas sin IK: la cadera avanza y el tobillo no se mueve

La cadera **no solo baja**: se va **7 cm atrás** en el amago (peso en el pie de
atrás) y **5 cm adelante** en el golpe (paso de peso). Sin IK, mover la cadera
mueve los pies… salvo que se resuelva la pierna: es una cadena de dos segmentos
(muslo 0,43 m, pantorrilla 0,42 m) y, para un desplazamiento `(d, h)` de la
cadera, el tobillo se queda en su sitio si

```
muslo   = θ + α        con  θ = atan2(−d, 0,85 − h)
pantorrilla(rel.) = −(α + β)      (la rodilla medida, en radianes)
pie     = −(muslo + pantorrilla)  (planta plana)
α = acos((R² + L1² − L2²) / (2 R L1))   β = acos((R² + L2² − L1²) / (2 R L2))
R = hypot(d, 0,85 − h)
```

| pose | cadera (y, z) | muslo | pantorrilla | pie | rodilla |
|---|---|---|---|---|---|
| reposo | (−0,104, 0,000) | 0,493 | −1,000 | 0,506 | −57° |
| carga | (−0,200, +0,050) | 0,764 | −1,394 | 0,630 | −80° |
| amago | (−0,250, +0,070) | 0,885 | −1,561 | 0,676 | −89° |
| impacto | (−0,300, −0,050) | 0,759 | −1,727 | 0,968 | −99° |
| asentamiento | (−0,280, −0,030) | 0,769 | −1,669 | 0,900 | −96° |
| recuperación | (−0,104, 0,000) | 0,493 | −1,000 | 0,506 | −57° |

Medido: **tobillos a 9 mm** de su altura de reposo, **pies sin deslizar** (3 mm
de deriva) y **punta a 0,044 m** (ninguna se hunde). La cadera recorre **7,0 cm
atrás y 4,9 cm adelante** sin que el pie se mueva: el `HIPS_DROP` de los otros
clips solo tenía `y`; aquí lleva `y` y `z` (`source_hips_drop` devuelve el
vector completo, el nombre se conserva por compatibilidad).

La rodilla llega a **−99°** en el impacto (la referencia −48° con el muslo a
+58°): la referencia **entra en lunge** y separa los pies 0,92 m; nosotros
mantenemos los pies plantados y cambiamos el lunge por una sentadilla más
profunda (§5).

### 3.3 Tracks: 13 (los 12 del descendente + la clavícula)

`shoulder.R`, `upperarm.R`, `forearm.R`, `hand.R`, `spine`, `chest`,
`thigh/shin/foot` de las dos piernas y un `POSITION_3D` en `hips`. La clavícula
solo lleva **yaw** (girar un hueso que apunta a −X sobre el eje X no hace nada),
y el test comprueba que la clave con yaw difiere de la clave sin él.

El `value` de cada clave es **`rest.basis * R`** con `BonePose.local_basis`
(pitch sagital + yaw vertical) y el de la cadera es la **posición local**
(`rest + desplazamiento`), no el desplazamiento. El test lo comprueba contra
`BonePose` hueso a hueso (mano, pecho, cadera y punta de la hoja a < 2 cm;
medido **0,000** en el amago y en el impacto).

El clip de reposo lleva los **mismos 13 tracks** y es una **guardia fija**
(rotaciones y cadera constantes de 0 a 1 s). Los otros clips meten en el reposo
las claves del gesto; aquí no: el test comprueba que la cadera no se mueve.

### 3.4 Retiming de 6 marcas

`ClipBigchop.retimer_for()` mapea las 6 poses a:

| marca | destino | con `heavy downcut v2` |
|---|---|---|
| reposo | 0 | 0 s |
| carga | 0,55 × hesitate | **0,223 s** (11 %) |
| amago | hesitate | **0,405 s** (20 %) |
| impacto | impact_s | **0,911 s** (45 %) |
| asentamiento | impact + 0,5 × (playback − impact) | **1,468 s** (72 %) |
| recuperación | playback_s | **2,024 s** (100 %) |

La recuperación ocupa el **55 %** del clip y su primera mitad es un
**seguimiento**: del impacto al asentamiento el torso solo se mueve **3,0°**
(el descendente, con las mismas fases, se endereza 8,9°). Si la técnica termina
en el impacto (`playback_s == impact_s`, p. ej. `Cut left`), el retimer se queda
en **4 marcas** y el clip se corta en el golpe, como los demás.

`uniform_variant` (el control del A/B) reparte las **6** poses por igual sobre la
duración: funciona con cualquier número de marcas porque las lee del retimer.

## 4. Diferencias medibles con el clip descendente

Mismo rig, misma técnica (`heavy downcut v2`) y mismo motor de medida:

| medida | pesado (`clip_bigchop`) | descendente (`clip_downward`) | umbral del test |
|---|---|---|---|
| tracks | **13** (con clavícula) | 12 | distintos |
| poses | **6** | 5 | distintas |
| torso en el amago | **+0,16 rad (+6°)** | −0,67 rad (−25°+pecho) | > 20° de diferencia (medido **48°**) |
| cadera en el impacto | **−0,300 m** | −0,185 m | > 0,02 m |
| cadera en Z | **±0,07 m** | 0 (solo vertical) | > 0,03 m |
| diferencia máxima de mano (todo el clip) | — | — | > 0,25 m (medido **0,65 m**) |
| diferencia máxima de la punta (todo el clip) | — | — | > 0,40 m (medido **2,56 m**) |
| en el impacto: mano | (−0,09, −0,05, −0,33) | (+0,15, −0,00, −0,34) | > 0,20 m (medido **0,25 m**) |
| en el impacto: punta de la hoja | y 0,21 / z **−1,43** | y 0,18 / z −0,94 | > 0,40 m (medido **0,85 m**) |
| a mitad de la vuelta: torso | **3,0°** de cambio | 8,9° | < 60 % del descendente |

En el **pico** (amago) el pesado deja la punta a **2,62 m** y el descendente a
2,55 m, pero el pesado la deja **casi vertical y 0,33 m detrás de la cadera**
(z +0,33) mientras el descendente la lleva 0,24 m **adelante** (z −0,24). Los
dos clips comparten el final (los dos remates acaban bajos y adelante): lo que
cambia es **la trayectoria, la hoja y la vuelta**.

## 5. Límites

| límite | cuánto | por qué |
|---|---|---|
| **sin paso de verdad** | la cadera avanza 0,05 m, los pies no se mueven | la referencia entra en lunge (muslo R +58°, L −11°, 0,92 m entre pies). Separar los pies pide rotación del muslo sobre el eje de avance —que `BonePose.local_basis` no compone: solo pitch sagital y yaw vertical— o IK de punta |
| **tobillo muy doblado en el golpe** | 0,97 rad (55°) | el pie se queda plano por contragiro; con la rodilla a −99° y el pie plantado no hay otra. Se nota como tobillo de bisagra, no como pie roto |
| **el pico de la mano cae al 19 %** | la referencia lo pone al 30 % | la marca de pico del FCS va a 0,55 × hesitate y el hesitate es el 20 %: el gesto llega arriba 0,2 s antes. El pico **de la marca** (11 %) y el de la **mano** (19 %) están a 11 puntos del mod. Moverlo pediría cambiar la política del retimer en este clip |
| **"swing" del húmero** | 100° medidos vs 130 de la referencia | **no es una diferencia de postura**: el bind de Kenshi cuelga el húmero +21,7° adelante y el nuestro recto. En orientación absoluta los dos están a −109° (19° pasada la vertical). La métrica de `clip_measure` resta el rest |
| **la hoja** | — | el agarre es el fijo de `BoneAttachment3D`; el plano de la hoja es el de la muñeca y **no está calibrado** contra el mod (de este clip no hay medida de la punta, §2) |
| **brazos más cortos** | 0,50 m los nuestros vs 0,61 de Kenshi | la mano del amago queda a **0,77 m** sobre la cadera; la referencia sube **0,32 m** sobre el hombro. Con el húmero en la misma orientación (109°), lo que falta es brazo (0,50 vs 0,61 m) |
| **torso de 2 huesos y sin roll** | — | el rig M0 tiene `spine` + `chest`; el mod, tres tramos y además rueda el pecho |
| **sin desplazamiento de raíz** | la pelvis avanza 0,05 m (no 2,32) | la raíz horneada del mod se descarta (`docs/anim-retarget.md` §3.3); el clip está en el sitio |
| **un clip por técnica** | — | `bigchopv2` es una animación; las otras técnicas descendentes siguen en `clip_downward.gd` hasta que tengan su clip |

## 6. Cómo entra en el selector (lo cablea el coordinador)

Técnicas que usan `bigchopv2` (**4 de 82**):

- base (`combat.json`): **`heavy downcut v2`**;
- mods (`combat_mods.json`): **`nitoryu_big_chop`**, **`nitoryu_big_chop_2`**,
  **`nitoryu_our_rengeki`**.

Sugerencia de cableado (no hecho aquí, `clip_selector.gd` es del coordinador):

1. `const CBP := preload("res://scripts/clip_bigchop.gd")`,
   `const CLIP_PESADO := "pesado"`.
2. Prioridad **lateral → pesado → descendente → sagital**. Clave del pesado:
   `"bigchop"` en `animation` (las 4 técnicas la llevan) y, como refuerzo, los
   `id` `"heavy downcut v2"` y `"nitoryu_big_chop*"`. Ojo: `heavy downcut`
   (sin `v2`) usa **otra** animación (`heavy downcut`) y ya tiene su clip
   (`clip_heavy.gd`, carril BF); la palabra `heavy` manda al descendente, así
   que el orden importa.
3. `build`: `CBP.build(...)` para `CLIP_PESADO`; `uniform_variant`:
   `CBP.uniform_variant(measured)`; `rest_animation`: `CBP.rest_animation(...)`.
4. El idle de la arena (`ClipLateral.rest_animation`, 13 tracks) ya es un
   superconjunto válido: este clip también tiene 13.

## 7. Verificación

```bat
:: 1. test propio (standalone, 122 checks)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_bigchop.gd
== CLIP GOLPE PESADO OK ==

:: 2. las 31 suites de la rama
re.cmd game -Test            :: 31 suites verdes, exit 0
```

Los 122 checks cubren: 13 tracks y sus paths; `rest * R` en hombro, pecho y
clavícula; la cadera local con `y` y `z`; el reposo fijo; las 6 poses
(mano, punta, codo, torso, rodilla, cadera); `BonePose == claves` en el amago y
en el impacto (mano, pecho, cadera, punta); la rigidez del brazo; el arco
vertical (0,82 m), el recorrido (2,84 m), la punta (2,62 m), el pico de la mano
en el clip jugado (19 %), la velocidad máxima **después** del pico (58 %); los
tobillos (9 mm), la punta (0,044 m), la deriva del pie (3 mm) y el avance de la
cadera (±0,07 m); el retiming (6 marcas, pico en 0,55 × hesitate, impacto en
`impact_s`, asentamiento a mitad, recuperación del 55 %, monotonía, control
uniforme, 4 marcas y **las 44 técnicas** del CSV); y la diferencia con el
descendente (tracks, poses, torso, cadera, manos y hojas).

## 8. Regenerar la medida de referencia

```bat
python scripts\ogre_measure.py <ruta a male_skeleton.skeleton> ^
  re\kenshi\dumps\combat_timings.csv re\kenshi\reference\medidas.json
```

El JSON de `bigchopv2` (371 KB) no se versiona. Sin él, este clip **sigue
funcionando** (no lee el JSON); solo se pierde la medida que justifica los
números de §2.
