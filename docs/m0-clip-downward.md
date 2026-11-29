# Tercer clip propio M0 — corte descendente (`zangeki1` medido, poses propias)

> **Carril AF (animación) + carril AP (calibración).** El clip sagital
> (`bone_clip.gd`) y el lateral (`clip_lateral.gd`) cubrían dos planos de golpe;
> este documento cubre el **tercero**: un corte **descendente diagonal** en el que
> la hoja sube por encima de la cabeza y cae adelante. De la referencia se usan
> **números** (duración, fracciones de tiempo, arcos, ángulos); las poses, las
> constantes y el código son propios. El volcado del mod vive en
> `re/kenshi/reference/` (ignorado por git) y **no se hornea** en `game/`.
>
> Última pasada: 2026-11-29, rama `lane-ap`: **guardia y amago recalibrados**
> contra `katana_zangeki1` (§8). Antes de esta pasada: rama `lane-af`.
> El clip **sagital** (`bone_clip.gd`) recibió la misma receta después, en la
> rama `lane-au`: ver `docs/m0-clip-sagital.md`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_downward.gd` | construye el `Animation` de 5 poses (12 tracks) con el tajo descendente, reutiliza `Retimer` y `BonePose` |
| `game/scripts/test_clip_downward.gd` | test **standalone** (también corre en `scripts/game.ps1`): **90 checks** |
| `game/scripts/clip_selector.gd` | elige entre los TRES clips y anota `clip` (`docs/m0-clips.md` §2) |
| `game/scripts/test_clip_selector.gd` | suite 15: la regla de los tres clips (**133 checks**) |
| `docs/m0-clip-downward.md` | este documento |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_downward.gd
```

No toca `bone_clip.gd`, `clip_lateral.gd`, `retiming.gd`, `bone_pose.gd`,
`arena_model.gd`, `ab_test.gd`, `game/data/`, `game/scenes/` ni
`scripts/game.ps1`: la arena y el A/B lo usan a través del **selector**, que sí
se tocó (§5).

## 2. Qué se midió de `katana_zangeki1`

Fuente: MCA Extended (`1975098793`), `katana_zangeki1`. Dos medidas
independientes que coinciden: el `source_profile` del volcado y una re-medida
sobre **nuestro** rig (46 muestras con `reference_clip.gd`, el mismo camino de
`docs/anim-retarget.md` §4).

| medida | valor |
|---|---|
| duración | **1,875 s** (46 muestras a 24 fps) |
| clase del golpe | **descendente** (`stroke_class`); `stroke_u` = +1,85 / **−5,25** / +5,88 u |
| pico de la mano | **53,1 %** en el origen · **52,2 %** medido en el rig M0 |
| latigazo (velocidad máxima) | **62,5 %** en el origen · **60,9 %** medido en el rig M0 |
| mano rel. cadera (x / y / z) | **−0,41..+0,31** / **−0,01..+0,86** / **−0,68..+0,10** |
| arco vertical (rango y) | **0,87 m** (el doble que el del clip sagital) |
| arco lateral (rango x) | 0,72 m |
| recorrido de `hand.R` | **3,39 m** |
| desplazamiento máximo desde el primer frame | **0,745 m** |
| velocidad máxima de la mano | 12,5 m/s |
| codo | **40,9°..169,6°** |
| cadera (solo vertical) | −0,227 m (0,805 → 0,578) |
| pies (y) | 0,049..0,147 m (rest 0,10) |
| punta de la hoja | y **2,45** en el pico; y −0,31 / z −0,25 en el golpe |
| yaw del pecho en el rig M0 | +2° → **−74°** (26 %) → **+62°** (65 %) → +12° (**136° de giro**) |

Cómo se midió: el volcado se carga con `reference_clip.gd` sobre el
`m0_mannequin.glb` y se muestrea 46 veces; se anota la mano **relativa a la
cadera** (el mismo convenio que `docs/anim-retarget.md` §4), la punta de la hoja
(esquina del AABB de la katana más lejana a la mano), el ángulo del codo y el yaw
del pecho. El JSON no entra al repo (`git check-ignore` lo confirma).

**Lo que enseña la medida:** a diferencia del barrido lateral, aquí el eje
dominante es el **vertical**: la mano sube 0,86 m sobre la cadera (la hoja a
2,45 m, por encima de la cabeza) y cae 0,87 m en menos de 0,4 s. El cruce lateral
(+0,31 m) y el avance (−0,68 m) existen, pero son el remate diagonal, no el
golpe. El torso se enrola a la derecha antes del pico y **desenrolla durante la
caída**, con sobrepaso a la izquierda.

## 3. Qué se eligió propio

### 3.1 Poses (5 marcas, las mismas de los otros dos clips)

El `Retimer` reubica las marcas: `pico` en **0,55 × hesitate**, `amago` en el
`hesitate`, `impacto` en el `impact_s` y la recuperación en el `playback_s`. Las
poses de origen están en `SRC_MARKS = [0, 0.28, 0.50, 0.72, 1.00]`.

Ángulos propios (radianes) y lo que dan **medido en el rig** (carril AP, §8):

| pose | hombro pitch / yaw | codo | muñeca | yaw torso (pecho+espina) | mano rel. cadera (x, y, z) | punta de la hoja | codo medido | rodilla / cadera |
|---|---|---|---|---|---|---|---|---|
| reposo | 0 / 0 | 0 | **0,40** | 0 (−9°) | (−0,22, +0,01, +0,04) | (−0,30, y **0,03**, −0,83) | 180° | −57° / −0,104 m |
| pico | **−1,55 / −1,80** | 2,50 | 1,50 | +1,25 rad (72°) | (−0,12, **+0,39**, +0,24) | (−0,33, **y 2,22**, −0,05) | 37° | −92° / −0,258 m |
| amago | **−1,50 / −0,60** | **−1,55** | **0,00** | +0,07 rad (4°) | (−0,38, **+0,76**, −0,12) | (−0,88, **y 2,55**, −0,24) | 91° | −92° / −0,258 m |
| impacto | **+1,02 / −0,45** | 0,20 | −0,20 | −0,61 rad (35°) | (**+0,19**, **+0,01**, **−0,32**) | (+1,19, y 0,25, **z −0,82**) | 169° | −80° / −0,185 m |
| recuperación | 0 / 0 | 0 | **0,40** | 0 (−9°) | (−0,22, +0,01, +0,04) | (−0,30, y **0,03**, −0,83) | 180° | −57° / −0,104 m |

Por qué estos números y no otros:

- **La guardia es la de la referencia.** Rodilla **−57° en el reposo, −92° en el
  gesto y −80° en el impacto** (referencia −56 / −91 / −79) y cadera **−0,10 /
  −0,26 / −0,19 m** (referencia −0,14 / −0,31 / −0,35). La sentadilla es
  **simétrica** (`SHIN = −2 × THIGH`) porque es la única familia de poses que
  deja el tobillo debajo de la cadera sin IK: la pierna se acorta exactamente lo
  que dice `HIPS_DROP` (0,85 × (1 − cos `THIGH`)), así que el **tobillo no se
  mueve** (deriva del pie 0,002 m, tobillos a 1,3 cm de su altura de reposo).
- **El arco sigue siendo vertical.** La mano sube a **+0,76 m** sobre la cadera
  (referencia 0,86) y cae a **+0,01 m**: **0,75 m de caída** (referencia 0,87) y
  un arco medido de **0,82 m**.
- **El hombro ya no se pasa.** En el amago el húmero mide **118° de swing**
  (referencia **117**) y en el pico 93° (referencia 89). Para subir la mano sin
  poner el húmero vertical el **codo va negativo** (−1,55): el antebrazo se
  pliega hacia **arriba por detrás** del hombro, como en una subida de katana
  real. El codo recorre +2,50 → −1,55 pasando por el brazo estirado en el 40 %
  del clip (el latigazo), no por detrás del cuerpo.
- **La hoja pasa por encima de la cabeza.** Punta a **2,22 m** en el pico (con la
  guardia recogida y el codo a 37°, como los 40,9° de la referencia) y a
  **2,55 m** en el amago. En el impacto la punta está en y 0,25 / z −0,82: la hoja
  barre **2,3 m de recorrido vertical** en la segunda mitad del gesto.
- **El torso se enrola y desenrolla de verdad.** Yaw medido: −72° en el pico
  (referencia −74°) y **+42°** en el impacto (yaw del pecho; la **línea de
  hombros**, que es la que puntúa el comparador, va de +70° a −32°). El pico del
  yaw de hombros (+70°) cae en el **32 %** del clip y el de la referencia (+68°)
  en el **30 %**. El sobrepaso a la izquierda se quedó en **−32°** (referencia
  −24°): antes era −60° y ese era el segundo delta duro más grande.
- **El codo se cierra y se abre.** 37° en el pico (la hoja recogida al hombro, la
  guardia de katana de MCA), **91°** en el amago (referencia 101 en su pico) y
  **169°** en el impacto — dentro del rango medido 40,9..169,6°.
- **El cuerpo se queda plantado.** El pie se contragira (`FOOT = −(THIGH + SHIN)`)
  y los tobillos se mueven 1,3 cm de su altura de reposo; los pies no deslizan
  (2 mm de deriva). El ancho de pies **no cambia** (0,20 m frente a 0,34–0,46 de
  la referencia): separarlos pide giro lateral del muslo, que `BonePose` no tiene
  (§4).
- **Nada de raíz**: la cadera solo se mueve en vertical (el mod avanza la pelvis
  1,82 m y eso se descarta, `docs/anim-retarget.md` §3.3). El clip está en el sitio.

### 3.2 Tracks

**12**: `upperarm.R`, `forearm.R`, `hand.R`, `spine`, `chest`,
`thigh/shin/foot` de las dos piernas y un `POSITION_3D` en `hips`. Es
exactamente el juego del clip sagital (sin la clavícula que añade el lateral) y
`test_clip_selector.gd` comprueba que los dos animan los mismos huesos, así que
el idle de 13 tracks de la arena sigue siendo un superconjunto válido.

El `value` de cada clave es `rest.basis * R` con `BonePose.local_basis` (pitch
sagital + yaw vertical) y el de la cadera es la **posición local**, no el
desplazamiento: el test lo comprueba contra `BonePose` hueso a hueso (mano,
pecho, cadera y punta de la hoja a < 2 cm, medido 0,000).

### 3.3 El hombro lleva yaw, y hace falta

Con el torso enrolado 72°, un hombro que solo gire en el plano sagital deja la
mano delante del cuerpo (x +0,05) y la hoja apuntando a la derecha (x −0,95). El
**yaw del hombro** (−1,80 rad en el pico, −0,60 en el amago, **−0,45** en el
impacto) es lo que la deja a la derecha en la subida (x −0,12) y la abre al
cruzar. Equivale a la rotación interna del húmero de una guardia de katana; el
test verifica que la clave con yaw difiere **> 0,20 rad** de la clave solo con
pitch (si no, el clip sería el sagital otra vez). En el impacto el yaw va
**negativo** porque el brazo ya está bajo: el signo positivo que servía con el
brazo alto devolvía la mano al lado derecho (x −0,11).

## 4. Límites

| límite | por qué | cuánto se nota |
|---|---|---|
| **sin IK** | decisión del M0 (igual que los otros dos clips) | los tobillos se mueven 1,3 cm de su altura de reposo y el pie deriva 2 mm; no hay contacto resuelto, pero no patina (no hay paso) |
| **sin giro lateral del muslo** | `BonePose.local_basis` solo compone pitch sagital y yaw vertical; abrir las piernas pide rotación sobre el eje de avance | el **ancho de pies** se queda en 0,20 m (referencia 0,34–0,46) aunque la rodilla y la cadera ya coincidan: es el único delta blando que la pose no puede cerrar |
| **muñeca muy doblada** | el rig no tiene twist de antebrazo y la katana cuelga de `hand.R` con un offset fijo | la hoja se orienta con el **pitch de la muñeca** (0,40 / 1,50 / **0,00** / −0,20 rad). Es el mismo recurso que `bone_clip.gd` (2,2 rad en el pico); el ángulo de la hoja **no está calibrado** contra el mod (su punta en el golpe está en y −0,31 / z −0,25, la nuestra en y 0,25 / z −0,82) |
| **brazos más cortos** | 0,50 m el nuestro (0,27 + 0,23) frente a 0,61 m el de Kenshi | con el swing ya igualado (118° vs 117°), la mano del amago se queda en **0,76 m** frente a 0,86: 0,10 m es exactamente lo que falta de brazo con el hombro a la misma altura |
| **más lento que la referencia** | 5 poses interpoladas linealmente entre marcas | la velocidad máxima medida es **7,8 m/s** frente a 12,5 del volcado; el `Retimer` la vuelve a comprimir por técnica, así que el número absoluto depende de la técnica |
| **el pico no cae al 52 % del clip jugado** | el `Retimer` pone el pico de la marca en `0,55 × hesitate` (política del FCS), no en la fracción del clip de origen | con `Downward cut` (hesitate 0,518 s de 0,863 s) la marca del pico sale al ~33 % del clip jugado, pero la **mano** sube hasta el 60 % (el amago) y la referencia llega a su máximo al 52 %: 8 puntos de diferencia. El impacto queda al 77 % (la referencia al 62 %), y de ahí sale el Δ de swing de la marca `hesitate` (§8) |
| **torso de 2 huesos (y sin roll)** | el rig M0 tiene `spine` + `chest` y el mod tres tramos, y este rig no tiene inclinación lateral | el barrido de la **línea de hombros** de pico a impacto se conserva (101° medidos, 92° la referencia), el reparto en tramos no. El mod, además, **rueda** el torso: su pecho gira 138° con solo 92° de hombros, y sin roll esa relación no se puede copiar (por eso su `torso_yaw` y su yaw de pecho no cuadran entre sí) |
| **sin paso** | los pies plantados son un requisito de este clip | el golpe no "entra" (la raíz no avanza); el mod avanza 1,82 m y se descarta, y su `step_m` (que oscila +0,86 → −1,09 por el patinaje del retarget) no es comparable |
| **un clip por técnica, no por frame** | el clip se elige antes de atacar | una técnica no mezcla planos; para un combo descendente→lateral haría falta encadenar dos clips |

Lo que **no** es un límite: los tiempos. El `Retimer` pone el pico en el 55 % del
`hesitate` y el impacto en el `impact_s` medido; el test comprueba los dos, la
duración = `playback_s`, que las claves son monótonas y que las 44 técnicas del
CSV se retimean sin romper el clip.

## 5. Cómo entra en el selector y en el A/B

> **Ya está conectado:** `game/scripts/clip_selector.gd` elige entre los tres
> clips y la columna `clip` del A/B ya existía (`docs/m0-clips.md`). Aquí solo se
> añade el tercer valor y su lista de técnicas.

Regla (prioridad **lateral → descendente → sagital**), sobre `id` + `animation`
en minúsculas:

| clave | por qué |
|---|---|
| `chop` | `chop down` / `chop down static`: el corte descendente de la base (`Downward cut`) y casi todo Nitoryu |
| `downward` | el nombre explícito (`downward combo`, `nitoryu_off_hand_downward_cut`) |
| `down` | por si la animación se llama solo `down` |
| `zangeki` | el nombre japonés del corte descendente (`katana_zangeki1`) |
| `overhead` | tajos por encima de la cabeza (`nitoryu_twin_overhead`) |
| `heavy` | `heavy downcut`, `heavy downcut v2`, `heavy swing` |

`chop left` también contiene `chop`, pero la **prioridad lateral** lo manda al
clip lateral: `Cut left`, `Cut left static` y los `chop left` de Nitoryu siguen
siendo laterales. El prefijo `nitoryu_` no basta para nada: `nitoryu_spin` es
lateral y `nitoryu_beat_and_cut` se queda en el sagital.

**Lista exacta (26 de 82 técnicas), contrastada contra los JSON por la suite 15:**

- Base (`combat.json`, **6 de 44**): `Downward combo`, `Downward cut`,
  `Downward cut static`, `heavy downcut`, `heavy downcut v2`, `heavy swing`.
- Mods (`combat_mods.json`, **20 de 38**): `nitoryu_big_chop`,
  `nitoryu_big_chop_2`, `nitoryu_double_chop`, `nitoryu_leg_cut`,
  `nitoryu_main_hand_backhand`, `nitoryu_main_hand_chop`,
  `nitoryu_main_hand_level_cut`, `nitoryu_off_hand_backhand`,
  `nitoryu_off_hand_belly_cut`, `nitoryu_off_hand_combo`,
  `nitoryu_off_hand_downward_cut`, `nitoryu_off_hand_downward_cut_static`,
  `nitoryu_off_hand_high_cut`, `nitoryu_off_hand_shoulder_cut`,
  `nitoryu_one_two`, `nitoryu_our_rengeki`, `nitoryu_three_cuts`,
  `nitoryu_twin_overhead`, `nitoryu_twin_shear`, `nitoryu_two_step`.

Reparto final: **26 descendente / 14 lateral / 42 sagital**.

```gdscript
const CS := preload("res://scripts/clip_selector.gd")

var clip := CS.build(sk, skel_path, tech)
# {anim, source, retimer, duration, valid, skeleton_path, clip}
var uni := CS.uniform_variant(clip)          # control del A/B (mismo clip)
var idle := CS.idle_animation(sk, skel_path) # reposo (13 tracks, superconjunto)
```

- **Arena** (`arena_model.gd`): sin cambios; sigue usando el selector y muestra
  `clip_kind`, que ahora puede ser `descendente`.
- **A/B** (`ab_test.gd`): sin cambios; `measured` y `uniform` se construyen del
  mismo clip y el CSV anota `clip=descendente`. `scripts/ab_summary.py` ya
  desglosa por clip.
- **Reposo**: `idle_animation()` sigue siendo el del clip lateral (13 tracks)
  porque es superconjunto de los tres; `rest_animation(kind)` devuelve el juego
  del clip pedido (12 para descendente y sagital).

## 6. Verificación

```bat
:: test propio (standalone)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_downward.gd
== CLIP DESCENDENTE OK == (90 checks)

:: suite 15 (dentro de re.cmd game -Test)
== CLIP SELECTOR OK == (133 checks)

:: todas las suites de la rama
re.cmd game -Test        :: 23 suites verdes (f078578 + esta pasada)

:: la medida contra la referencia (necesita los volcados locales)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/dump_our_clips.gd
python scripts\compare_clips.py
```

Los 90 checks cubren: 12 tracks, `rest * R` con yaw y `BonePose` vs claves;
reposo, pico (mano derecha, hoja arriba, codo cerrado, torso enrolado), amago
(mano más alta, hoja sobre la cabeza, torso desenrollando) e impacto (caída de
0,75 m, cruce a +X, mano adelante, hoja abajo-adelante, codo 169°, giro de 114°);
arco vertical 0,82 m, cruce 0,66 m, recorrido 3,2 m, pico al 55 % y velocidad
máxima después del pico; tobillos 1,3 cm, puntas fuera del suelo, deriva 2 mm y
cadera sin desplazamiento horizontal; rigidez del brazo; y retiming (5 marcas,
pico en 0,55 × hesitate, impacto, duración, monotonía, control uniforme, 4
marcas, `Downward cut` real y las 44 técnicas).

**Tres checks se reescribieron en la pasada AP** (no se eliminó ninguno; el
total sigue en 90):

| check | antes | ahora | por qué |
|---|---|---|---|
| clave de cadera en reposo | `== rest local` | `== rest local + HIPS_DROP[0]` | la pose 0 ya no es la de pie: es la guardia de la referencia (§8) |
| la cadera baja en el impacto | `p3.y − p0.y == HIPS_DROP[3]` | `== HIPS_DROP[3] − HIPS_DROP[0]` | la misma cuenta, relativa a la pose 0 |
| el pico sube la mano | `hand.y` absoluta (+0,35 m) | `hand_rel_hips.y` (+0,35 m) | la mano absoluta depende de lo que baje la cadera; la invariante es la altura **sobre la cadera** |

## 7. Regenerar la medida de referencia

```bat
python scripts\retarget_mca.py      :: si no está el volcado local
```

El JSON de `katana_zangeki1` (105 KB) no se versiona: si se borra, se regenera
con el mod instalado. Sin él, este clip **sigue funcionando** (no lee el JSON);
solo se pierde la medida que justifica los números de §2.

## 8. Calibración AP — guardia y amago (2026-11-29, rama `lane-ap`)

La comparación (`docs/m0-comparacion.md` §3.3, **línea base anterior a esta
pasada**) dejó dos cosas claras: el impacto estaba bien copiado (mano a 1 cm,
codo a 2,3°) y la **guardia** (rodilla, cadera) y el **amago** (swing) no. Esta
pasada toca **solo poses y constantes** de `clip_downward.gd`; el retiming, el
selector y los otros dos clips no se tocan.

### 8.1 Antes / después (mismas 41 muestras, mismas marcas)

Marcas: `hesitate` 0,60 e `impacto` 0,77 del clip jugado (`Downward cut`).

| articulación | Δhesitate antes | Δhesitate ahora | Δimpacto antes | Δimpacto ahora | umbral | estado |
|---|---|---|---|---|---|---|
| hombro (swing 3D) | +121,1 | **+69,1** | −22,6 | **−15,1** | 10 | FALLO (tiempo) |
| torso (inclinación) | +14,7 | **−0,6** | +14,4 | **+1,7** | 10 | **OK** |
| torso (yaw) | +21,8 | +21,6 | −39,2 | **−8,0** | 10 | FALLO (tiempo) |
| rodilla R | +56,5 | **−0,8** | +41,0 | **−0,9** | 15 | **OK** |
| paso (L − R) | +0,90 | +0,94 | +1,07 | +1,09 | 0,10 | FALLO (artefacto) |
| codo (aviso) | +25,8 | +34,4 | −2,3 | −5,7 | 15 | aviso |
| cadera (aviso) | +0,26 | **+0,05** | +0,28 | **+0,16** | 0,05 | aviso |
| mano altura (aviso) | +0,56 | +0,50 | +0,01 | −0,01 | 0,15 | aviso |
| ancho de pies (aviso) | −0,14 | −0,14 | −0,18 | −0,18 | 0,10 | aviso |

| | antes | ahora |
|---|---|---|
| **puntuación de marcas** | 6,39 | **4,04** |
| **puntuación de curva (p95)** | 5,91 | **3,79** |
| deltas duros fuera de umbral | 5 | **3** |
| deltas duros en los tres clips | 15 | 13 |

Y lo que de verdad se ha copiado, medido **en el pico de cada clip** (no en la
misma fracción, que es lo que mide la tabla de arriba):

| medida | nuestro (dónde) | referencia (dónde) | antes |
|---|---|---|---|
| swing del hombro en el pico | **117,9° (60 %)** | 116,8° (52 %) | 170° (55 %) |
| yaw de hombros en el pico | **+70,2° (32 %)** | +68,2° (30 %) | +70° (32 %) |
| sobrepaso del yaw | **−31,6°** | −24,2° | −60° |
| rodilla en las marcas | **−92° / −80°** | −91° / −79° | −34° / −38° |
| inclinación del torso en las marcas | **−25,8° / −27,2°** | −25,2° / −28,9° | −10,5° / −14,5° |
| mano sobre la cadera en el pico | **0,76 m** | 0,86 m | 0,82 m |
| mano en el impacto (lat, alto, avance) | **0,16 / −0,01 / 0,30** | 0,26 / 0,00 / 0,28 | 0,16 / −0,01 / 0,44 |
| tobillos fuera de su altura | **1,3 cm** | — | 2,6 cm |
| deriva del pie | **2 mm** | — | 30 mm |

### 8.2 Qué se cambió y por qué

1. **Guardia (rodillas y cadera).** La referencia flexiona la rodilla 56–113° y
   baja la cadera 0,14–0,37 m; nosotros (antes) 38–60° y 0,05 m. La sentadilla se
   hizo **simétrica** (`THIGH` 0,50 / 0,80 / 0,80 / 0,70, `SHIN` el doble negativo,
   `FOOT = THIGH` para la planta plana) y `HIPS_DROP` es exactamente el
   acortamiento de la pierna (0,85 × (1 − cos `THIGH`)): **la cadera baja sin
   mover el tobillo**. Es la única familia de poses que resuelve el contacto sin
   IK; cualquier otra (el lunge de la referencia, con el muslo a 76°) desplaza
   el pie 30 cm y rompe "los pies no deslizan".
2. **Amago (swing).** El hombro baja de −3,00 a **−1,50** y el codo pasa a
   **negativo (−1,55)**: el antebrazo se pliega hacia arriba por detrás, que es
   lo que hace una subida de katana y lo que hacía la referencia (su codo está a
   101° en el pico). Con el codo positivo había que poner el húmero casi
   vertical para subir la mano, y el swing se iba a 170°; así el húmero se queda
   en **118°** y la mano sube igual a 0,76 m. La muñeca del amago pasa de 3,60 a
   **0,00** porque la hoja ya no necesita el recurso extremo para apuntar arriba
   (punta 2,55 m). La muñeca del reposo sube a **0,40** para que la hoja no
   atraviese el suelo con la nueva inclinación de guardia (punta y 0,03).
3. **Torso.** Inclinación de −10,5/−14,5 a **−25,8/−27,2°** (referencia −25/−29)
   con `SPINE`/`CHEST` más negativos, y un poco de inclinación también en la
   guardia (−9°, la referencia −10,7°). El yaw del impacto se recorta de −66° a
   **−35°** (referencia −23° de línea de hombros): pasarse 40° era el tercer
   delta duro de la lista, tras el swing y el paso.
4. **El impacto no se rompió.** El hombro del impacto sube a 1,02 y el yaw del
   hombro va a −0,45 para que, con el torso ya desenrollado, la mano siga
   cruzando a +X y la hoja barra adelante-abajo (punta 0,25 / −0,82).

### 8.3 Qué queda (y por qué no se puede cerrar aquí)

| queda | cuánto | por qué |
|---|---|---|
| **swing en la marca `hesitate`** | +69° | es **tiempo**, no pose: nuestro impacto cae al 77 % del clip y el de la referencia al 62 %, así que al 60 % ellos ya han bajado la mano. Pico contra pico el swing coincide **a 1°**. Cerrarlo pediría mover el `impact_s` de la técnica (dato del FCS) o poner la pose de impacto en la marca del amago, que rompería el gesto |
| **yaw del torso en `hesitate`** | +21,6° | el mismo desfase: al 60 % la referencia ya ha desenrollado a −18° y nosotros estamos en +4°; en el pico los dos están en +3,5° |
| **paso (`step_m`)** | 0,9–1,1 m | **artefacto**: al quitar la raíz horneada del mod sus pies patinan (+0,86 → −1,09 m en su propio clip). Copiarlo sería copiar el patinaje; `docs/m0-comparacion.md` §5.5 ya lo descarta |
| **ancho de pies** | 0,20 vs 0,34–0,46 m | `BonePose.local_basis` solo compone pitch sagital y yaw vertical; abrir las piernas pide rotación sobre el eje de avance (o IK) |
| **cadera en el impacto** | −0,19 vs −0,35 m | la referencia entra en lunge (muslo a 76°): con los pies plantados y sin IK, bajar más obliga a una rodilla de −113° en el impacto (−79 en la referencia) |
| **mano del amago** | 0,76 vs 0,86 m | el brazo nuestro mide 0,50 m y el de Kenshi 0,61: con el mismo swing (118 vs 117) la mano se queda 0,10 m más baja. Subirla exige volver a poner el húmero vertical (el 170° de antes) |
| **ángulo de la hoja** | — | el agarre es el fijo de `BoneAttachment3D` y no está calibrado contra el mod (su punta en el golpe y −0,31 / z −0,25; la nuestra 0,25 / −0,82): lo que se compara es la mano, no el plano de la hoja |

**Lo que no cambia:** el A/B ciego sigue pendiente y esta pasada **no** dice que
se sienta mejor, solo que se parece más. `docs/m0-comparacion.md` §3.3 y §4
siguen describiendo la línea base anterior; la próxima pasada del carril AL debe
volver a medir con esta versión.
