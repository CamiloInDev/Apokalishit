# Cuarto clip propio M0 — combo descendente de dos tiempos (`downward combo`)

> **Carril BG (biblioteca de clips).** El test A/B ciego salió **sin evidencia**
> (18 pares → 9/9, p = 1.0) porque las 82 técnicas se reparten entre tres clips
> y lo único que cambiaba era el **tiempo**: `Downward combo` usaba el mismo
> clip descendente que `Downward cut`. Este documento cubre el **cuarto clip**:
> un combo de **dos tiempos** (primer corte, rebote/recogida y segundo corte)
> que se lee como dos golpes aunque la línea de tiempo del juego cobre **un**
> impacto. De la referencia se usan **números** (duración, fracciones de tiempo,
> arcos, ángulos); las poses, las constantes y el código son propios. El volcado
> del mod vive en `re/kenshi/reference/` (ignorado por git) y **no se hornea**
> en `game/`.
>
> Última pasada: 2026-11-29, rama `lane-bg`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_combo.gd` | 8 claves / **7 poses distintas** (la guardia se repite), **13 tracks**, dos picos de hoja; `retimer_for` mapea los dos golpes |
| `game/scripts/test_clip_combo.gd` | test **standalone**: **130 checks** |
| `docs/m0-clip-combo.md` | este documento |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_combo.gd
== CLIP COMBO OK == (130 checks)
```

No toca `clip_selector.gd`, `arena_model.gd`, `ab_test.gd`, `scripts/game.ps1`,
`bone_clip.gd`, `clip_downward.gd`, `clip_lateral.gd`, `retiming.gd`,
`bone_pose.gd`, `game/data/` ni `game/scenes/`. El **selector todavía no lo
usa**: la integración (qué técnicas van a este clip) la hace el carril que
posee `clip_selector.gd`, con la lista de §6.

## 2. Qué se midió de `downward combo`

Fuente: `downward-combo.json` (volcado OGRE local, ignorado por git; 30 tracks,
1.350 keyframes, 1,733 s). Se midió con **cinemática directa sobre el volcado**
(clave = delta sobre el bind: posición = bind + delta, rotación = bind × delta),
45 muestras, unidades Kenshi a 0,1 m y ya pasadas al convenio del rig M0
(x derecha negativa, +y arriba, −z adelante). La mano va **relativa a la cadera**:

| fracción | altura | lateral | avance | lectura |
|---|---|---|---|---|
| 0 % | +0,14 | −0,38 | +0,58 | empieza con la hoja adelante (final de otro tajo) |
| 29 % | **+0,92** | −0,30 | 0,00 | **primer pico**: la hoja sobre la cabeza |
| 44 % | +0,74 | −0,33 | +0,17 | empieza a caer |
| 47 % | +0,27 | −0,39 | +0,53 | **primer corte** (caída de 0,47 m en 35 ms) |
| 56 % | +0,22 | +0,13 | +0,52 | fondo del primer corte, ya cruzado a la izquierda |
| 68 % | +0,85 | −0,07 | +0,29 | **rebote**: vuelve a subir |
| 76 % | **+1,00** | −0,06 | +0,11 | **segundo pico** (más alto que el primero) |
| 89 % | +0,17 | −0,15 | +0,61 | **segundo corte**, casi centrado |
| 100 % | +0,14 | −0,16 | +0,61 | se queda con la hoja adelante |

Otras medidas del volcado: arco de altura **0,86 m**, barrido lateral **0,80 m**,
recorrido de la mano **5,53 m**, codo 25–133°, húmero 14–131° de swing, rodilla
−1…−75° (se agacha y se levanta, no baja como un descendente normal), cadera
−0,07…+0,01 m (se hunde dos veces: en el primer corte y en el rebote), ancho de
pies 0,11–0,30 m (da un paso) y yaw de hombros **+44°** en el primer corte frente
a **−24°** en el primer pico (68° de giro); el segundo golpe va casi recto (de 0°
a +1°), o sea es un **tajo vertical**, no un cruce.

**Lo que enseña la medida:** el combo no es "un descendente más largo". La mano
hace **sube–baja–sube–baja** (0,92 → 0,22 → 1,00 → 0,17) y el **segundo pico es
más alto** que el primero. El primer golpe cruza el eje; el segundo cae centrado.
Eso es lo que hay que reproducir para que se lea como combo.

## 3. Los tiempos del FCS (`combat.json`)

`Downward combo` no es solo una animación: trae **dos impactos** y dos eventos.

| dato | valor | % del playback (1,444 s) |
|---|---|---|
| `hesitate_s` | 0,578 | 40,0 % |
| `clash_s` | 0,735 | 50,9 % |
| **`impact_s`** | **0,762** | **52,8 %** |
| evento `Attack` | 0,578 | 40,0 % |
| evento `Attack 2` | 0,939 | 65,0 % |
| **`impact2_s`** | **1,222** | **84,6 %** |
| `cancel_after_s` | 1,372 | 95,0 % |
| `playback_s` | 1,444 | 100 % |
| `combo_hits` | **2** | — |
| `power` | [80, 60] | — |

En la base hay **5 de 44** técnicas con `combo_hits ≥ 2` y un `impact2_s` real:
`Downward combo`, `ma Double punch high`, `ma Double punch mid`,
`ma Double strike` y `ma jump knee`. En los 38 mods hay **14** (los Nitoryu
`off_hand_combo`, `x_cut`, `twin_sweep`, `one_two`, `figure_eight`,
`three_cuts`, `fan_sweep`, `twin_shear`, `two_step`, `head_wrap`, `spin`,
`big_chop_2`, `our_rengeki`, `advancing_three`). Cuatro Nitoryu más declaran
`combo_hits = 2` pero su `impact2_s` cae en el `playback` o antes del impacto
(`twin_overhead`, `cross_slash`, `dash_slash`, `twin_body_cut`): esos **no** son
combo para este clip.

## 4. Las poses (8 claves, 7 poses distintas)

`SRC_MARKS = [0,00 · 0,24 · 0,40 · 0,56 · 0,68 · 0,82 · 0,94 · 1,00]`. La
guardia del reposo se repite al final (recuperación): son **7 poses distintas**
y 8 claves. Medido en el rig (`test_clip_combo.gd`, valores redondeados):

| clave | pose | hombro pitch / yaw | codo | muñeca | yaw torso | mano rel. cadera (x, y, z) | punta de la hoja | codo medido | yaw pecho | rodilla / cadera |
|---|---|---|---|---|---|---|---|---|---|---|
| 0,00 | reposo | 0 / 0 | 0 | 0,40 | 0 | (−0,22, +0,01, +0,04) | (−0,30, **0,03**, −0,83) | 180° | 0° | −57° / −0,104 m |
| 0,24 | pico uno | −1,52 / −1,75 | 2,45 | 1,50 | +1,13 rad | (−0,13, **+0,38**, +0,25) | (−0,31, **2,21**, −0,08) | 40° | −66° | −92° / −0,258 m |
| 0,40 | amago | −1,48 / −0,60 | −1,55 | 0,35 | +0,07 rad | (−0,36, **+0,77**, −0,10) | (−0,93, **2,46**, +0,37) | 91° | −5° | −92° / −0,258 m |
| 0,56 | **corte uno** | +1,02 / −0,45 | 0,20 | −0,30 | −0,68 rad | (**+0,23**, +0,02, **−0,29**) | (+1,27, **0,22**, **−0,62**) | 169° | +47° | −80° / −0,185 m |
| 0,68 | rebote | −1,00 / −0,15 | 2,20 | 1,20 | −0,40 rad | (−0,21, +0,25, −0,10) | (−0,04, **1,94**, −0,73) | 54° | +18° | −98° / **−0,296 m** |
| 0,82 | pico dos | −1,58 / −1,10 | −1,50 | −0,55 | −0,54 rad | (−0,33, **+0,77**, +0,28) | (−0,56, **2,66**, +0,17) | 94° | −31° | −85° / −0,222 m |
| 0,94 | **corte dos** | +1,10 / −0,35 | 0,15 | −0,20 | −0,11 rad | (**+0,00**, −0,02, **−0,40**) | (+0,59, **0,07**, **−1,27**) | 171° | +8° | −78° / −0,189 m |
| 1,00 | recuperación | = reposo | = | = | = | (−0,22, +0,01, +0,04) | (−0,30, 0,03, −0,83) | 180° | 0° | −57° / −0,104 m |

Por qué estos números:

- **Dos coilados y dos desenrollos.** El primero gira fuerte (+0,85 rad de yaw
  de pecho en el pico uno, −0,50 en el corte uno); el segundo es más corto
  (+0,40 en el pico dos, −0,08 en el corte dos). La referencia mide 68° de giro
  de hombros en el primero y 1° en el segundo: el segundo tajo es **vertical**.
- **El segundo pico sube más.** El amago (primer tiempo) deja la punta a 2,46 m
  y el pico dos a **2,66 m** (+0,20 m), con el hombro más atrás (−1,58) y el codo
  plegado −1,50. En el rig, el pico dos es el punto más alto de los cuatro
  clips (el descendente llega a 2,55).
- **El rebote recoge, no corta.** La mano sube de +0,02 a +0,25 m sobre la
  cadera y la hoja pasa de 0,22 m a **1,94 m** por delante (punta a z −0,73):
  el segundo amague se prepara **subiendo** la espada, con la rodilla −98°
  absorbiendo (la cadera toca fondo en **−0,296 m**, el punto más bajo del clip).
  Con la hoja baja el rebote se leía como un tercer corte.
- **El corte dos cae centrado y más adelante.** Mano a x +0,00 (el corte uno
  cruzaba a +0,23) y punta a z **−1,27** (el corte uno a −0,62): segundo tajo
  vertical, más profundo.
- **Sin paso y con el pie plano.** Sentadilla **simétrica** (`SHIN = −2 × THIGH`)
  y `HIPS_DROP = 0,85 × (1 − cos THIGH)`, que es lo que acorta la pierna: el
  tobillo no se mueve (1,4 cm de deriva vertical, 3 mm horizontal) y el pie se
  contragira (`FOOT = −(THIGH + SHIN) = THIGH`) para quedarse plano.

## 5. Tracks y retiming

**13 tracks**: `upperarm.R`, `forearm.R`, `hand.R`, `spine`, `chest`,
`clavícula` (`shoulder.R`, solo yaw) y `thigh/shin/foot` de las dos piernas, más
un `POSITION_3D` en `hips`. El `value` de cada clave es `rest.basis * R` con
`BonePose.local_basis` (pitch sagital + yaw vertical) y el de la cadera es la
**posición local** (`BonePose.local_position`), no el desplazamiento: el test lo
comprueba hueso a hueso contra `BonePose` (mano, pecho, cadera y punta a < 2 cm,
medido 0,000).

`retimer_for(tech)` sustituye a `Retimer.from_technique`, que con 8 marcas solo
mapearía las 4 primeras y **cortaría el segundo golpe**:

| origen | destino | qué |
|---|---|---|
| 0,00 | 0 | guardia |
| 0,24 | 0,55 × `hesitate_s` | pico uno (política del FCS) |
| 0,40 | `hesitate_s` | amago |
| 0,56 | **`impact_s`** | **primer corte (el que cobra el juego)** |
| 0,68 | `impact_s` + 0,30 × hueco | rebote |
| 0,82 | `impact_s` + 0,70 × hueco | pico dos |
| 0,94 | **`impact2_s`** | **segundo corte** |
| 1,00 | `playback_s` | recuperación |

con `hueco = impact2_s − impact_s`. Para `Downward combo` los destinos son
`0 / 0,318 / 0,578 / 0,762 / 0,900 / 1,084 / 1,222 / 1,444`, así que el segundo
pico cae al **75 %** del clip jugado (la referencia lo pone al 76 %) y el
segundo corte al **84,6 %** (la referencia al ~89 %).

Solo se usa el combo completo si la técnica lo declara (`is_combo`):
`combo_hits ≥ 2` **y** `impact_s < impact2_s < playback_s − 0,001`. Si no:

- **técnica de un golpe con cola** → 5 marcas y el clip se **recorta** en
  `SINGLE_END = 0,60` (primer corte + 40 ms de seguimiento): el segundo tiempo
  se descarta, la duración sigue siendo `playback_s` y no aparece un segundo
  pico (el test lo comprueba con `Downward cut`);
- **técnica que termina en el impacto** (`playback_s == impact_s`, como
  `Cut left`) → 4 marcas y el clip dura el impacto.

## 6. Encaje con `combo_hits = 2` y con la línea de tiempo

- **Dos golpes visuales, un impacto cobrado.** El juego (arena, `fighter`,
  `damage`) sigue leyendo `impact_s`; el segundo corte es **visual** y cae en
  `impact2_s`, que ya está en el CSV. El clip se autolimita a
  `impact2_s → playback_s` para que la segunda hoja caiga donde el FCS la mide
  y la recuperación ocupe el resto.
- **El evento `Attack 2` (0,939 s) cae en la subida**, entre el rebote (0,900)
  y el pico dos (1,084): el juego marca "segundo ataque" cuando la espada ya
  vuelve a subir, no cuando impacta. Coherente con el dato.
- **Qué técnicas le corresponden** (misma regla que §3): las 5 de la base y las
  14 de mods con `combo_hits ≥ 2` y `impact2_s` real. El selector **no está
  tocado**; cuando el carril que lo posee lo conecte, la columna `clip` del A/B
  debería ganar un cuarto valor (p. ej. `combo`) y `rest_animation`/`idle` no
  cambian (el idle de la arena ya es un superconjunto de 13 tracks).
- **Control del A/B.** `uniform_variant` reparte las **mismas 8 poses** por
  igual sobre `playback_s` (0,206 s entre claves): aísla el efecto del retiming,
  igual que los otros tres clips.

## 7. Verificación de la forma (medido)

81 muestras del clip de origen (`test_clip_combo.gd`), punta de la hoja
(esquina del AABB de la katana más lejana a la mano):

| medida | combo | referencia |
|---|---|---|
| primer pico de hoja | **2,47 m al 38 %** | mano 0,92 m al 29 % |
| valle entre picos | **−0,36 m** | mano 0,22 m al 56 % |
| segundo pico de hoja | **2,64 m al 81 %** | mano 1,00 m al 76 % |
| segunda caída | **−0,44 m** | mano 0,17 m al 89 % |
| picos de hoja > 1,5 m | **2** | — |
| mano: sube / cae / sube / cae | 0,77 / −0,06 / 0,77 / −0,05 m | 0,92 / 0,22 / 1,00 / 0,17 m |

La columna de la referencia es la **mano** del volcado (es lo único que se pudo
medir sin malla: el volcado OGRE no trae la katana); la del combo es la punta de
**nuestra** hoja, que es el canal con el que se leen los dos tiempos. Lo
comparable entre las dos es la **forma** (dos subidas y dos bajadas, la segunda
más alta), no la altura absoluta.

Y la diferencia con el clip descendente, sobre la **misma** técnica
(`Downward combo`) y 61 muestras normalizadas:

| medida | valor |
|---|---|
| separación media de la mano | **0,19 m** |
| separación máxima de la mano | **0,98 m** |
| separación media en la segunda mitad | **0,37 m** |
| separación media de la punta de la hoja | **0,74 m** |
| picos de hoja | combo **2** / descendente **1** |

Suelo: tobillos a **1,4 cm** de su altura de reposo, puntas a 5,8 cm, deriva del
pie **3 mm**, cadera sin desplazamiento horizontal y **−0,181 m** en el rebote.

## 8. Límites

| límite | por qué | cuánto se nota |
|---|---|---|
| **sin IK** | decisión del M0 (igual que los otros clips) | tobillos a 1,4 cm y pie con 3 mm de deriva; no hay contacto resuelto, pero no patina (no hay paso) |
| **sin giro lateral del muslo** | `BonePose.local_basis` solo compone pitch sagital y yaw vertical | el ancho de pies no cambia (0,20 m); la referencia da un paso (0,11–0,30) |
| **el primer corte entra antes** | el `impact_s` del FCS (52,8 %) cae antes que el fondo medido (56 %) y la marca del pico va a `0,55 × hesitate` (22 %) | el primer pico queda al 38 % (referencia 29 %) y el valle al 50 % (referencia 56 %): el gesto es el mismo, el reparto no |
| **la hoja atraviesa el suelo en los cortes** | el agarre es el fijo de `BoneAttachment3D` y la punta recorre 2,4 m en 0,2 s | mínimo −0,36 / −0,44 m alrededor de los impactos; la pose de impacto está por encima (0,22 / 0,07). Es el mismo recurso que el descendente (−0,38) |
| **sin roll del torso** | el rig M0 tiene `spine` + `chest` y no inclinación lateral | el giro se reparte en dos huesos; el mod rueda el pecho y no se puede copiar |
| **la referencia se midió sin malla** | el volcado OGRE no trae la katana | se comparan **manos**; la punta de la hoja es nuestra y solo se usa para leer los dos tiempos |
| **segundo golpe con hueco mínimo** | en `nitoryu_twin_sweep` los dos impactos distan 43 ms | el segundo tiempo se comprime en 43 ms (el clip no se rompe, pero se lee como un latigazo); es el dato del FCS, no una decisión de pose |
| **no está en el selector** | lo posee otro carril (`clip_selector.gd`) | hasta que se conecte, la arena y el A/B siguen con el clip descendente para `Downward combo` |

## 9. Verificación

```bat
:: test propio (standalone, fuera de game.ps1)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_combo.gd
== CLIP COMBO OK == (130 checks)

:: las 30 suites de la rama (este test NO entra: game.ps1 es de otro carril)
re.cmd game -Test        :: 30 suites verdes
```

Los 130 checks cubren: 13 tracks con huesos reales, `rest * R` con yaw y
`BonePose` vs claves, la clavícula girando, el track de cadera como posición
local y el reposo con los mismos 13 tracks; las 7 poses (guardia, pico uno,
amago, corte uno, rebote, pico dos, corte dos) con sus umbrales medidos; los
**dos picos** de hoja y de mano (conteo, alturas, valle, separación y segunda
caída); la **diferencia** contra `clip_downward` (media, máximo, segunda mitad,
punta y número de picos); el suelo; y el retiming (8 marcas, `impact_s` /
`impact2_s`, monotonía, control uniforme, recorte de un golpe, `Downward combo`
real y las 44 técnicas del CSV).

## 10. Lo que queda

1. **Conectar el selector** (carril que posee `clip_selector.gd`): cuarto valor
   `combo` para las 5 técnicas de la base y las 14 de mods de §3; el A/B debe
   anotar `clip=combo` en el CSV.
2. **Repetir el A/B** con `--mods --rounds=3` cuando el combo y los otros clips
   nuevos estén conectados: ahora sí hay dos animaciones distintas que comparar
   (el A/B de 9/9 midió solo el tiempo).
3. **Medir el combo contra su propia referencia** con `dump_our_clips.gd` +
   `scripts/compare_clips.py` (necesita el volcado local): aquí solo se midió la
   mano del volcado, no hay retarget del combo a nuestro rig.
