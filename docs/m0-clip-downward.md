# Tercer clip propio M0 — corte descendente (`zangeki1` medido, poses propias)

> **Carril AF (animación).** El clip sagital (`bone_clip.gd`) y el lateral
> (`clip_lateral.gd`) cubrían dos planos de golpe; este documento cubre el
> **tercero**: un corte **descendente diagonal** en el que la hoja sube por encima
> de la cabeza y cae adelante. De la referencia se usan **números** (duración,
> fracciones de tiempo, arcos, ángulos); las poses, las constantes y el código son
> propios. El volcado del mod vive en `re/kenshi/reference/` (ignorado por git) y
> **no se hornea** en `game/`. Última pasada: 2026-11-29. Rama `lane-af`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_downward.gd` | construye el `Animation` de 5 poses (12 tracks) con el tajo descendente, reutiliza `Retimer` y `BonePose` |
| `game/scripts/test_clip_downward.gd` | test **standalone** (no está en `scripts/game.ps1`): **90 checks** |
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

Ángulos propios (radianes) y lo que dan **medido en el rig**:

| pose | hombro pitch / yaw | codo | muñeca | yaw torso (pecho+espina) | mano rel. cadera (x, y, z) | punta de la hoja | codo medido |
|---|---|---|---|---|---|---|---|
| reposo | 0 / 0 | 0 | 0 | 0 | (−0,22, 0,00, 0,00) | y 0,06 | 180° |
| pico | **−2,20 / −1,80** | 2,50 | 1,50 | +1,25 rad (72°) | (−0,17, **+0,47**, +0,29) | (+0,14, **y 2,18**, −0,49) | 37° |
| amago | **−3,00 / −0,60** | 1,40 | **3,60** | +0,07 rad (4°) | (−0,36, **+0,82**, +0,08) | (−0,07, **y 2,55**, −0,67) | 100° |
| impacto | **+0,80 / +0,30** | 0,20 | −0,40 | −1,15 rad (66°) | (**+0,17**, **−0,01**, **−0,44**) | (+0,89, y 0,14, **z −1,00**) | 169° |
| recuperación | 0 / 0 | 0 | 0 | 0 | (−0,22, 0,00, 0,00) | y 0,06 | 180° |

Por qué estos números y no otros:

- **El arco es vertical.** La mano sube a **+0,82 m** sobre la cadera (referencia
  0,86) y cae a **−0,01 m**: **0,85 m de caída** (referencia 0,87). El arco total
  medido en el clip es **0,88 m**, frente a los 0,44 m del clip lateral.
- **La hoja pasa por encima de la cabeza.** Punta a **2,18 m** en el pico (con la
  guardia recogida y el codo a 37°, como los 40,9° de la referencia) y a
  **2,55 m** en el amago. En el impacto la punta está en y 0,14 / z −1,00: la hoja
  barre **2,4 m de recorrido vertical** en la segunda mitad del gesto.
- **El torso se enrola y desenrolla de verdad.** Yaw medido: −72° en el pico
  (referencia −74°), −4° en el amago (referencia −8° a mitad de clip) y **+69°** en
  el impacto (referencia +62°): **141° de giro** entre pico e impacto. El
  sobrepaso a la izquierda es lo que cruza la mano a +X (+0,17 m; la referencia
  llega a +0,31 en su máximo).
- **El codo se cierra y se abre.** 37° en el pico (la hoja recogida al hombro, la
  guardia de katana de MCA), 100° en el amago y **169°** en el impacto — dentro
  del rango medido 40,9..169,6°.
- **El cuerpo se queda plantado.** Sentadilla corta (cadera −0,07 m, rodillas
  0,68 rad) y el pie se contragira (`FOOT = −(THIGH + SHIN)`): los tobillos se
  mueven 2,6 cm de su altura de reposo y los pies no deslizan (3,0 cm de deriva).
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
**yaw del hombro** (−1,80 rad en el pico, −0,60 en el amago, +0,30 en el
impacto) es lo que la deja a la derecha en la subida (x −0,17) y la abre al
cruzar. Equivale a la rotación interna del húmero de una guardia de katana; el
test verifica que la clave con yaw difiere **> 0,20 rad** de la clave solo con
pitch (si no, el clip sería el sagital otra vez).

## 4. Límites

| límite | por qué | cuánto se nota |
|---|---|---|
| **sin IK** | decisión del M0 (igual que los otros dos clips) | los tobillos se mueven 2,6 cm de su altura de reposo y el pie deriva 3,0 cm; no hay contacto resuelto, pero no patina (no hay paso) |
| **muñeca muy doblada** | el rig no tiene twist de antebrazo y la katana cuelga de `hand.R` con un offset fijo | la hoja se orienta con el **pitch de la muñeca** (1,5 / **3,6** / −0,4 rad). Es el mismo recurso que `bone_clip.gd` (2,2 rad en el pico), pero aquí el 3,6 del amago está por encima de lo anatómico: el ángulo de la hoja **no está calibrado** contra el mod |
| **brazos más cortos** | 0,50 m el nuestro (0,27 + 0,23) frente a 0,61 m el de Kenshi | el arco vertical es 0,88 m frente a 0,87 (la escala no se nota aquí porque el arco lo hace el hombro); el cruce lateral es 0,64 frente a 0,72 |
| **más lento que la referencia** | 5 poses interpoladas linealmente entre marcas | la velocidad máxima medida es **8,2 m/s** frente a 12,5 del volcado; el `Retimer` la vuelve a comprimir por técnica, así que el número absoluto depende de la técnica |
| **el pico no cae al 52 % del clip jugado** | el `Retimer` pone el pico en `0,55 × hesitate` (política del FCS), no en la fracción del clip de origen | con `Downward cut` (hesitate 0,518 s de 0,863 s) el pico sale al ~33 % del clip jugado; el *orden* (pico → amago → caída → impacto → recuperación) sí se conserva y el test lo comprueba |
| **torso de 2 huesos** | el rig M0 tiene `spine` + `chest` y el mod tres tramos | el giro total se conserva (141° medidos), el reparto en tramos no |
| **sin paso** | los pies plantados son un requisito de este clip | el golpe no "entra" (la raíz no avanza); el mod avanza 1,82 m y se descarta |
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
re.cmd game -Test        :: 15 suites verdes (b91a786)
```

Los 90 checks cubren: 12 tracks, `rest * R` con yaw y `BonePose` vs claves;
reposo, pico (mano derecha, hoja arriba, codo cerrado, torso enrolado), amago
(mano más alta, hoja sobre la cabeza, torso desenrollando) e impacto (caída de
0,85 m, cruce a +X, mano adelante, hoja abajo-adelante, codo 169°, giro de 141°);
arco vertical 0,88 m, cruce 0,64 m, recorrido 3,65 m, pico al 55 % y velocidad
máxima después del pico; tobillos 2,6 cm, puntas fuera del suelo, deriva 3,0 cm y
cadera sin desplazamiento horizontal; rigidez del brazo; y retiming (5 marcas,
pico en 0,55 × hesitate, impacto, duración, monotonía, control uniforme, 4
marcas, `Downward cut` real y las 44 técnicas).

## 7. Regenerar la medida de referencia

```bat
python scripts\retarget_mca.py      :: si no está el volcado local
```

El JSON de `katana_zangeki1` (105 KB) no se versiona: si se borra, se regenera
con el mod instalado. Sin él, este clip **sigue funcionando** (no lee el JSON);
solo se pierde la medida que justifica los números de §2.
