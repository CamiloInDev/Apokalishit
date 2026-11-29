# Clip sagital M0 — calibración de la guardia, el amago y el torso (`bone_clip.gd`)

> **Carril AU (calibración del clip sagital).** `bone_clip.gd` es el clip que usan
> la **arena** y el **test A/B ciego** para 42 de las 82 técnicas (las que no son
> laterales ni descendentes, `docs/m0-clips.md`). Hasta esta pasada era el único
> de los tres clips propios sin recalibrar: mantenía la postura erguida y el
> amago corto de la primera pasada, y en la comparación numérica
> (`docs/m0-comparacion.md` §3.2) fallaba las cinco articulaciones duras.
>
> Esta pasada le aplica **la misma receta** que funcionó en el descendente
> (`docs/m0-clip-downward.md` §8) y en el lateral (`docs/m0-clip-lateral.md` §6):
> guardia simétrica, amago con el codo plegado, torso inclinado y yaw recortado.
> Solo se tocan **poses y constantes** de `bone_clip.gd` y los umbrales de
> `test_bone_clip.gd` que esas poses contradicen (§5). La API (`build`,
> `rest_animation`, `uniform_variant`, `source_pose`, `source_yaw`,
> `source_hips_drop`, `ANGLES`, `HIPS_DROP`, `SRC_MARKS`, 12 tracks) queda
> **idéntica**: `test_clip_selector.gd` comprueba que el selector sigue viendo lo
> mismo.
>
> Última pasada: 2026-11-29, rama `lane-au`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/bone_clip.gd` | 5 poses (12 tracks) del corte sagital; retimeado con `Retimer` |
| `game/scripts/test_bone_clip.gd` | suite 5 de `re.cmd game -Test`: **78 checks** |
| `game/scripts/test_clip_selector.gd` | suite 15: el selector y la compatibilidad de la API (**133 checks**) |
| `game/scripts/dump_our_clips.gd` + `scripts/compare_clips.py` | la medida contra `katana_zangeki1` (§2) |
| `docs/m0-clip-sagital.md` | este documento |

```bat
:: test propio
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_bone_clip.gd
== CLIP HUESO OK == (78 checks)

:: la medida (necesita los volcados locales de la referencia, ignorados por git)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/dump_our_clips.gd
python scripts\compare_clips.py
```

No se tocan `clip_lateral.gd`, `clip_downward.gd`, `clip_selector.gd`,
`arena_model.gd`, `ab_test.gd`, `retiming.gd`, `bone_pose.gd`, `game/data/`,
`game/scenes/` ni `scripts/game.ps1`.

## 2. Antes / después (mismas 41 muestras, mismas marcas)

Marcas de `Downward cut`: `hesitate` 0,60 e `impacto` 0,77 del clip jugado. La
referencia es `katana_zangeki1` (MCA Extended) retargeteada a **nuestro** rig: es
el único descendente medido, así que el sagital se compara contra él igual que el
descendente (`docs/m0-comparacion.md` §2.1).

| articulación | Δhesitate antes | Δhesitate ahora | Δimpacto antes | Δimpacto ahora | umbral | estado |
|---|---|---|---|---|---|---|
| hombro (swing 3D) | −13,73 | **+0,65** | −43,65 | **−3,20** | 10 | **OK** |
| torso (inclinación) | +11,47 | **+1,33** | +12,77 | **+2,08** | 10 | **OK** |
| torso (yaw) | +26,20 | **+0,76** | +4,57 | **+2,24** | 10 | **OK** |
| rodilla R | +36,03 | **+2,87** | +20,12 | **+0,35** | 15 | **OK** |
| paso (L − R) | +0,50 | +0,47 | +0,60 | +0,60 | 0,10 | FALLO (artefacto) |
| codo (aviso) | −20,00 | **+2,86** | +68,43 | **−5,24** | 15 | **OK** |
| mano altura (aviso) | −0,22 | **+0,05** | +0,16 | **+0,04** | 0,15 | **OK** |
| mano avance (aviso) | −0,75 | **−0,08** | +0,24 | **+0,08** | 0,15 | **OK** |
| mano lateral (aviso) | −0,31 | **−0,03** | −0,37 | **−0,10** | 0,15 | **OK** |
| ancho de pies (aviso) | −0,14 | −0,14 | −0,18 | −0,18 | 0,10 | aviso |
| cadera (aviso) | +0,19 | **+0,04** | +0,21 | **+0,11** | 0,05 | aviso |

| | antes | ahora |
|---|---|---|
| **puntuación de marcas** | 3,33 | **1,39** |
| **puntuación de curva (p95)** | 6,07 | **4,53** |
| deltas duros fuera de umbral (sagital) | 5 | **1** |
| deltas duros en los tres clips | 10 | **6** |

Curva (41 muestras): el p95 del swing baja de **70,16° a 53,30°**, el de la
rodilla de **64,34° a 23,57°**, el del yaw de **51,09° a 22,29°** y el del torso
de **15,69° a 11,13°**. El del paso no se mueve (1,24: es el artefacto de §6).

Y lo que de verdad se ha copiado, medido **en las mismas marcas**:

| medida | antes (hesitate / impacto) | ahora | referencia |
|---|---|---|---|
| swing del hombro | 34,9° / 5,8° | **49,2° / 47,4°** | 48,6° / 49,4° |
| codo | 34,4° / 85,9° | **57,3° / 11,5°** | 54,4° / 15,0° |
| inclinación del torso | −13,7° / −16,4° | **−23,9° / −27,2°** | −25,2° / −28,9° |
| yaw de hombros | +8,4° / −19,2° | **−17,2° / −21,1°** | −17,9° / −22,9° |
| rodilla R | −54,8° / −59,1° | **−88,0° / −79,0°** | −90,9° / −79,2° |
| mano (lateral, alto, avance) en el impacto | −0,10 / 0,17 / 0,41 m | **+0,17 / 0,05 / 0,23 m** | +0,26 / 0,00 / 0,16 m |
| cadera | −0,115 / −0,145 m | **−0,269 / −0,240 m** | −0,306 / −0,350 m |
| tobillos fuera de su altura | 1,0 cm | **0,0 cm** | — |
| deriva del pie | 1,0 cm | **0,1 cm** | — |

En el pico (33 % del clip jugado, donde cae la marca `peak`): swing **88,7°**
(la referencia 89,1 en su 33 %), codo 149° (referencia 134), mano **0,63 m sobre
la cadera** (referencia 0,58) y la punta de la hoja a **y 1,65 m**.

## 3. Poses medidas en el rig (5 marcas)

| pose | hombro pitch / yaw | codo | muñeca | yaw torso | mano rel. cadera (x, y, z) | codo medido | rodilla / cadera | punta de la hoja |
|---|---|---|---|---|---|---|---|---|
| reposo | 0 / 0 | 0 | 0,40 | 0 | (−0,22, +0,01, +0,04) | 0° | −57° / −0,104 m | (−0,30, 0,92, −0,83) |
| pico | **+1,72 / −0,80** | 2,60 | 3,25 | +1,13 rad (65°) | (−0,14, **+0,63**, −0,09) | 149° | −86° / −0,241 m | (−0,59, **1,65**, −1,00) |
| amago | +1,40 / −0,30 | 1,00 | 0,90 | −0,32 rad (−18°) | (+0,06, +0,31, **+0,59**) | 57° | −88° / −0,269 m | (−0,42, 2,09, −0,45) |
| impacto | +1,10 / −0,75 | **−0,20** | 0,50 | −0,40 rad (−23°) | (**+0,17**, +0,05, +0,23) | **11°** | −79° / −0,240 m | (+1,18, 0,84, −0,91) |
| recuperación | 0 / 0 | 0 | 0,40 | 0 | (−0,22, +0,01, +0,04) | 0° | −57° / −0,104 m | (−0,30, 0,92, −0,83) |

Convenio de signo el de siempre (`docs/referencia-kenshi.md` §2.4): pitch positivo
= el hueso va adelante (para `spine`/`chest`, que apuntan arriba, positivo =
atrás). La mano va **relativa a la cadera** (x derecha negativa, −z adelante).

## 4. Qué se cambió y por qué

1. **Guardia (rodillas y cadera).** La referencia flexiona la rodilla 56° en su
   guardia y baja la cadera 0,145 m; nosotros (antes) 0° y 0,000 m. La sentadilla
   se hizo **simétrica** (`THIGH` 0,494, `SHIN` −1,000, `FOOT` = `THIGH`) y
   `HIPS_DROP` = el acortamiento exacto de la pierna (0,85 × (1 − cos 0,494) =
   0,104 m): la cadera baja **sin mover el tobillo** (deriva 0,0 cm, la punta de
   los pies sigue a 0,044 m). La rodilla medida es **−57,3°** en las cinco poses
   de reposo (referencia −55,8) y la cadera −0,104 (referencia −0,145): el Δ de
   cadera en las marcas cae de +0,19/+0,21 a +0,04/+0,11.
   La guardia se inclina **−9,2°** (referencia −10,7): el torso de una guardia de
   katana no va derecho.
2. **Amago (swing, altura y codo).** Antes el brazo subía poco y por detrás: la
   mano se quedaba 0,08 m **atrás** de la cadera y 0,04 m de alto. Ahora el pico
   sube la mano **0,63 m** con el hombro a +1,72 y el codo plegado 2,60 (swing
   88,7°, la referencia 89,1), y en el `hesitate` la mano ya va **adelante y
   bajando** (0,31 m de alto, 0,59 m por delante, swing 49, codo 57) porque la
   referencia en su `hesitate` está a mitad de la bajada (0,26 m de alto y 0,68 m
   por delante). El codo recorre 2,60 → 1,00 → **−0,20** y el húmero **nunca pasa
   por el reposo**: el brazo se queda adelantado de principio a fin, así que el
   swing no hace un pozo a mitad de clip (con el pico "arriba-atrás" el swing caía
   a 4,8° en el 50 % del clip y el p95 se iba a 92,85; así se queda en 53,30).
3. **Torso.** Inclinación de −13,7/−16,4 a **−23,9/−27,2°** en las marcas
   (referencia −25,2/−28,9) y −5,4° en el pico (referencia −6,0), con `SPINE` y
   `CHEST` más negativos. El **yaw** se reparte distinto: +65° en el pico
   (referencia +67,9) y **−17/−21°** en el amago y el impacto (referencia
   −17,9/−22,9). Antes el pico se quedaba en +19° (el torso no acompañaba la
   subida) y el desenrollo llegaba tarde (+8° en el `hesitate`, Δ +26°). Ahora el
   desenrollo ocurre **entre el pico y el `hesitate`**, que es lo que hace el mod.
4. **Impacto.** El codo se **extiende** (−0,20 → 11,5° medidos, la referencia 15)
   en vez de quedarse doblado 86°, y el hombro va a 1,10 con yaw −0,75 y el codo
   negativo: la mano acaba **0,05 m sobre la cadera, 0,23 adelante y 0,17 a la
   izquierda** (referencia 0,00 / 0,16 / 0,26) con swing 47,4 (referencia 49,4).
   Antes la mano se quedaba 0,17 m alta, 0,41 adelante y 0,10 a la **derecha**
   (Δ lateral −0,37). La hoja sigue barriendo adelante (punta z −0,91).
5. **Piernas del gesto.** El paso se conserva (0,50 m en el impacto: pie derecho
   −0,24, izquierdo +0,26) pero ahora el muslo y la pantorrilla de **cada** pierna
   se resuelven para que las dos acorten lo mismo: con la rodilla a −88° la
   pierna se acorta 0,269 m y `HIPS_DROP` baja exactamente eso, así que los dos
   tobillos se quedan a 0,100 m (antes el impacto quedaba 1 cm alto y el pie
   derivaba 1 cm). Sin IK, esa igualdad es la única forma de que ningún pie se
   hunda: `HIPS_DROP` es una sola altura para las dos piernas.
6. **La muñeca solo orienta la hoja.** 0,40 en la guardia (la punta no atraviesa
   el suelo con la cadera 0,104 m más baja), 3,25 en el pico (punta a y 1,65),
   0,90 en el amago y 0,50 en el impacto (punta a y 0,84 con la hoja adelante).

## 5. Test: ocho checks reescritos (no se eliminó ninguno)

78 → **78 checks**. Ningún invariante se quitó; seis se reescribieron porque la
pose nueva los contradice y dos porque la medida nueva mueve el número:

| check | antes | ahora | por qué |
|---|---|---|---|
| clave de cadera en reposo | `== rest local` | `== rest local + HIPS_DROP[0]` | la pose 0 ya no es la de pie: es la guardia (rodilla −57) |
| reposo: torso derecho | `abs(chest.z) < 0,01` | la guardia inclina el torso −6..−14° (medido −9,2) | la guardia de la referencia inclina −10,7° |
| reposo: brazo en el plano | `abs(dz) < 0,10` | `< 0,20` (medido 0,12) | con el torso inclinado el hombro queda 0,12 m por delante de la mano que cuelga |
| pico: mano por debajo del hombro | `dy < −0,20` | `dy > +0,05` (medido +0,12) | la referencia en su pico tiene la mano **por encima** del hombro (+0,13) |
| pico: mano atrás | `dz > +0,15` | la mano sube **> 0,45 m sobre la cadera** (medido 0,63) | con el húmero adelantado la mano ya no va atrás: la invariante útil es que suba |
| impacto: rodilla | −45..−70° | **−70..−88°** (medido −79,0) | la referencia mide −79,2 y el clip −79,0 |
| impacto: codo | `> 60°` (proyección sagital) | **5..30° en 3D** (medido 11,5) | la referencia mide 15,0; la proyección da −9,2 porque el hombro lleva yaw −0,75 (§6) |
| impacto: punta de la hoja | y 0,8..1,8 | **y 0,5..1,4** (medido 0,63) | la referencia la tiene a −0,31 (casi en el suelo); el agarre fijo no baja más |

Invariantes que **no** se han tocado: 12 tracks y `rest * R`; la clave de cadera es
la posición local; reposo con la mano colgando; el torso va adelante desde el
amago; los tobillos a su altura y las plantas en el suelo; el paso ≥ 0,40 m con el
pie derecho adelante; `BonePose` y las claves coinciden (0,000 m); el brazo no se
estira; el retiming (5 marcas, pico en 0,55 × hesitate, impacto, duración,
monotonía, control uniforme, 4 marcas y las 44 técnicas).

## 6. Límites que quedan (y por qué no se cierran aquí)

| límite | cuánto | por qué |
|---|---|---|
| **paso (`step_m`)** | +0,47/+0,60 | **artefacto**: al quitar la raíz horneada del mod sus pies patinan (−0,94 → −1,09 m en su propio clip). Copiarlo sería copiar el patinaje (`docs/m0-comparacion.md` §5.5) |
| **ancho de pies** | 0,20 vs 0,34–0,38 m | `BonePose.local_basis` solo compone pitch sagital y yaw vertical; abrir las piernas pide rotación sobre el eje de avance (o IK) |
| **swing en el 50 % del clip** | −53° | la referencia llega a **su** máximo (115°) al 50 % y cae a 49° al 60 %; nuestro reparto de fases pone el pico al 33 % (`0,55 × hesitate`, política del FCS) y el `hesitate` al 60 %. Con 5 poses no se puede tener el máximo en los dos sitios: se copia el punto que puntúa (la marca) y el pico de la referencia casi exacto (88,7 vs 89,1) |
| **cadera en el impacto** | −0,240 vs −0,350 m | la referencia entra en un lunge muy profundo; con los dos pies plantados y sin IK, bajar más obliga a una rodilla de −100° en el impacto (−79 en la referencia) y a que la otra pierna se hunda |
| **yaw del torso en la subida** | −20 a −24° | el p95 del yaw (22,3°) sale de que el mod ya va coilado +63° al 20 % del clip y nosotros +39: el coilado es más "tardío" por el mismo reparto de fases |
| **codo del pico** | 149 vs 134° | el codo plegado 2,60 es lo que sube la mano 0,63 m sin que el húmero pase por el reposo; menos plegado baja la mano |
| **ángulo de la hoja** | — | el agarre es el fijo de `BoneAttachment3D`: la punta del impacto está a 0,63 (la referencia −0,31). Lo que se compara es la mano, no el plano de la hoja |
| **una sola referencia** | — | `chop down` (la base del sagital) no está retargeteado a nuestro rig: el sagital se sigue midiendo contra `zangeki1`, que es el descendente. Si algún día se vuelca, esta tabla se rehace |

**Lo que no cambia:** el A/B ciego sigue pendiente y esta pasada **no** dice que
se sienta mejor, solo que se parece más. `docs/m0-comparacion.md` §3.2 y §4
describen la línea base anterior; la próxima pasada del carril AL debe volver a
medir con esta versión.

## 7. Verificación

```bat
:: 1. test propio (standalone)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_bone_clip.gd
== CLIP HUESO OK == (78 checks)

:: 2. las 26 suites de la rama
re.cmd game -Test        :: 26 suites verdes

:: 3. la medida contra la referencia (necesita los volcados locales)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/dump_our_clips.gd
python scripts\compare_clips.py
::    sagital   katana_zangeki1    1.39   4.53  1 fallo(s)

:: 4. smoke del A/B (que siga escribiendo el CSV)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game scenes/ab_test.tscn -- --auto --trials=2
::    "clips en la cola: 2 sagital / 0 lateral"; game/data/ab_results.csv con clip=sagital
```

`test_compare_clips.gd` (78 checks) y `test_reference_clip.gd` también en verde:
no leen `bone_clip.gd`, pero el volcado (`ours_sagital.json`) que comprueban se
regenera con este clip.

## 8. Regenerar la medida de referencia

```bat
python scripts\retarget_mca.py      :: si no está el volcado local
```

El JSON de `katana_zangeki1` (105 KB) no se versiona: si se borra, se regenera con
el mod instalado. Sin él este clip **sigue funcionando** (no lee el JSON); solo se
pierde la medida que justifica los números de §2.
