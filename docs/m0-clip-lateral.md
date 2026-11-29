# Segundo clip propio M0 — corte lateral (`kiriharai` medido, poses propias)

> **Carril W (animación) + carril AT (calibración).** El clip sagital de
> `bone_clip.gd` cubre un golpe; este documento cubre el **segundo**: un barrido
> **lateral** que cruza el eje del cuerpo. De la referencia solo se usan
> **números** (tiempos, ángulos, arcos); las poses, las constantes y el código son
> propios. El volcado del mod vive en `re/kenshi/reference/` (ignorado por git) y
> **no se hornea** en `game/`.
> Última pasada: **2026-11-29, rama `lane-at`**: guardia, amago y torso
> recalibrados contra `katana_kiriharai` (§6). Antes de esta pasada: rama `lane-w`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_lateral.gd` | construye el `Animation` de 5 poses (13 tracks) con el barrido lateral, reutiliza `Retimer` y `BonePose` |
| `game/scripts/test_clip_lateral.gd` | test **standalone** (no está en `scripts/game.ps1`): **76 checks** |
| `game/scripts/clip_selector.gd` | elige entre los tres clips y anota `clip` (`docs/m0-clips.md` §2) |
| `docs/m0-clip-lateral.md` | este documento |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_lateral.gd
```

No toca `bone_clip.gd`, `clip_downward.gd`, `retiming.gd`, `bone_pose.gd`,
`clip_selector.gd`, `arena_model.gd`, `ab_test.gd`, `game/data/` ni
`game/scenes/`: la arena y el A/B lo usan a través del **selector** (§5).

## 2. Qué se midió de `katana_kiriharai`

Fuente: MCA Extended (`1975098793`), `katana_kiriharai`, 1,667 s. Dos medidas
independientes que coinciden:

| medida | valor |
|---|---|
| duración | 1,667 s (41 muestras a 24 fps) |
| clase del golpe (`workshop_katana.csv`) | **lateral** |
| `golpe_u` (Kenshi, u) | **+7,48 / −2,02 / +4,26** → eje dominante x |
| pico de la mano | 59,4 % de la duración |
| latigazo (velocidad máxima) | **46,9 %**, o sea *antes* del pico |
| recorrido de `hand.R` (rel. cadera, rig M0) | **3,04 m** |
| desplazamiento máximo desde el primer frame | **0,67 m** |
| rango x / y / z de la mano (rel. cadera) | **+0,19..−0,70 / +0,11..+0,67 / −0,69..+0,31** |
| barrido lateral (x) | **0,89 m** |
| velocidad máxima de la mano | **10,6 m/s** (0,38 m por muestra de 1/40) |
| codo | **69,4°..158,1°** (flexión 22–111° medida como plegado) |
| cadera (solo vertical) | −0,239..−0,074 m |
| pies (y) | 0,09..0,19 m (rest 0,10) |
| yaw del pecho en el rig M0 | +25° en el 40 % → **−76°** en el 100 % (**~100° de giro**) |

Cómo se midió: el volcado se carga con `reference_clip.gd` sobre el
`m0_mannequin.glb` y se muestrea 40 veces; se anota la mano **relativa a la
cadera** (el mismo convenio que `docs/anim-retarget.md` §4) y se busca el máximo
de velocidad y el punto más alto. El JSON no entra al repo (`git check-ignore`
lo confirma).

**Dirección del volcado:** el mod empieza con la mano cruzada (x +0,19), da el
latigazo hacia la derecha (x −0,70) y termina el pico con la hoja arriba; es un
barrido *izquierda → derecha*. Nuestro clip elige la contraria (derecha →
izquierda): es el corte cruzado natural con la katana en la mano derecha y el
mismo sentido que ya insinuaba el yaw de `bone_clip.gd` (+0,35 en el amago,
−0,35 en el impacto). Se conserva la magnitud, no la curva; por eso el yaw se
compara **en espejo** (§6.3).

## 3. Qué se eligió propio

### 3.1 Poses (5 marcas, las mismas del clip sagital)

El `Retimer` reubica las marcas: `pico` en **0,55 × hesitate**, `amago` en el
`hesitate`, `impacto` en el `impact_s` y la recuperación en el `playback_s`.
Las poses de origen están en `SRC_MARKS = [0, 0.28, 0.50, 0.72, 1.00]`.

Ángulos propios (radianes) y lo que dan **medido en el rig** (carril AT, §6):

| pose | hombro pitch / yaw | codo pitch / yaw | muñeca pitch / yaw | pecho yaw | mano rel. cadera (x, y, z) | punta de la hoja | codo medido | rodilla / cadera |
|---|---|---|---|---|---|---|---|---|
| reposo | 0 / 0 | 0 / 0 | **0,35** / 0 | 0 | (−0,22, +0,00, +0,01) | y **0,16**, z −0,95 | 0° | **−48° / −0,074 m** |
| pico | **−1,30 / −1,45** | 1,10 / +0,90 | **2,00** / −0,10 | +0,70 | (−0,41, +0,34, +0,38) | y **1,83**, z −0,35 | 63° | **−52,7° / −0,088 m** |
| amago | **−1,55 / −0,80** | **1,20 / +0,60** | **2,20** / −0,05 | +0,06 | (**−0,53**, **+0,40**, +0,15) | y **1,86**, z −0,45 | 69° | **−70,5° / −0,156 m** |
| impacto | **+0,62 / −0,30** | 0,50 / +0,30 | 0,20 / **+1,25** | −0,70 | (**+0,29**, +0,17, **−0,21**) | y 0,74, **z −1,17** | 151° | **−34,4° / −0,038 m** |
| recuperación | 0 / 0 | 0 / 0 | 0,35 / 0 | 0 | (−0,22, +0,00, +0,01) | y 0,16, z −0,95 | 0° | −48° / −0,074 m |

Por qué estos números y no otros:

- **La mano cruza el eje de verdad.** Pasa de x **−0,53** (extremo derecho, en el
  amago) a **+0,29** m: barrido **0,82 m** (la referencia 0,89 m en su rig, con
  brazos 18 % más largos). El clip sagital solo movía el brazo en el plano del
  cuerpo.
- **El barrido lo hace el torso**, no solo el hombro: el pecho gira **108°**
  entre el pico y el impacto (la referencia ~100°). A eso se suman la clavícula
  (−0,40 rad en el impacto) y el yaw del hombro.
- **La hoja sube en el amago** (punta a **1,86 m**, por encima de la cabeza) y
  **barre adelante y abajo en el impacto** (z −1,17, y 0,74). El yaw de la muñeca
  (+1,25) es lo que devuelve la hoja al plano del corte: sin él, el yaw acumulado
  del brazo la dejaba apuntando hacia atrás.
- **El codo barre doblado y se abre al impactar**: 63° en el pico (la mano a 0,43 m del
  hombro), 69° en el amago y 151° en el impacto. La referencia mide
  69°–158° de *flexión*, o sea 22°–111° plegados.
- **El cuerpo se queda plantado.** Sentadilla **simétrica** (`SHIN = −2 × THIGH`,
  `FOOT = THIGH`) con la cadera a −0,07 / −0,16 / −0,04 m; los tobillos se mueven
  **0,9 cm** de su altura de reposo y los pies derivan **2 mm** (§4, §6.2).
- **Nada de raíz**: la cadera solo se mueve en vertical (el mod avanza la pelvis
  −0,73 m y eso se descarta, `docs/anim-retarget.md` §3.3). El clip está en el
  sitio.

### 3.2 Tracks

13: `shoulder.R` (clavícula), `upperarm.R`, `forearm.R`, `hand.R`, `spine`,
`chest`, `thigh/shin/foot` de las dos piernas y un `POSITION_3D` en `hips`.
Los 12 del clip sagital + la clavícula. El `value` de cada clave es
`rest.basis * R` con `BonePose.local_basis` (pitch sagital + yaw vertical) y el
de la cadera es la **posición local**, no el desplazamiento: el test lo comprueba
contra `BonePose` hueso a hueso.

## 4. Límites

| límite | por qué | cuánto se nota |
|---|---|---|
| **sin IK** | decisión del M0 (igual que los otros dos clips) | los tobillos se mueven **0,9 cm** de su altura de reposo y el pie deriva **2 mm**; no hay contacto resuelto, pero no patina (no hay paso) |
| **agarre fijo de la hoja** | la katana cuelga de `hand.R` con el `BoneAttachment3D` del maniquí | el plano de la hoja es el que deja la muñeca, no el que mediría el mod. El yaw de muñeca se elige a ojo medido (+1,25 en el impacto) |
| **muñeca muy doblada** | el rig no tiene twist de antebrazo y con el brazo barriendo DE LADO el giro sagital de la muñeca ya no apunta la hoja hacia arriba | el pico y el amago piden **2,00 / 2,20 rad** para dejar la punta a 1,83–1,86 m (`bone_clip.gd` usa 1,50 y `clip_downward.gd` 2,20): el mismo recurso extremo que el descendente, no un ángulo anatómico |
| **brazos más cortos** | 0,50 m el nuestro (0,27 + 0,23) frente a 0,61 m el de Kenshi | la mano del amago se queda en **0,40 m** sobre la cadera frente a 0,67, y a **−0,53 m** de lateral frente a −0,70: el punto de la referencia está a 0,67 m de su hombro y el nuestro solo alcanza 0,50. Con el mismo swing (108 vs 106) la diferencia es de brazo, no de pose |
| **el amago compara momentos distintos** | el `Retimer` pone el amago en el `hesitate` y la técnica `Cut left` tiene el `impact_s` al final del clip; el `impact_frac` de la referencia es 0,469 | en la marca de impacto nos comparamos con el **último frame** del mod (su seguimiento, ya enderezado), no con su golpe. De ahí que su rodilla esté en −24 y su torso a −0,8: nosotros copiamos esa parte (rodilla −34, torso −0,9) sin abandonar la pose cruzada |
| **dirección invertida** | decisión de pose (§2) | el gesto es el espejo del volcado; el yaw crudo no se puede comparar (en espejo, 22° de diferencia; §6.3) |
| **sin paso** | los pies plantados son un requisito de este clip | el golpe no "entra" (la raíz no avanza); el `step_m` del mod (+0,74 → −0,68) es su patinaje de retarget y no se copia |
| **44 técnicas, un solo clip** | el clip no distingue técnica: solo cambia el tiempo | hoy el contenido de la pose es el mismo para todas |

Lo que **no** es un límite: los tiempos. El `Retimer` pone el pico en el 55 %
del `hesitate` (como el clip v2) y el impacto en el `impact_s` medido; el test
comprueba los dos, la duración = `playback_s` y que las 44 técnicas del CSV se
retimean sin romper el clip.

## 5. Cómo entra en el selector y en el A/B

> **Ya está conectado (carril AA):** `game/scripts/clip_selector.gd`, la regla,
> la lista exacta de técnicas laterales y el CSV con columna `clip` están en
> `docs/m0-clips.md`. Este apartado se conserva como plan original.

La API imita a `BoneClip` para que el enganche sea pequeño:

```gdscript
var clip := ClipLateral.build(sk, skel_path, tech)   # {anim, source, retimer, duration, valid}
var uni := ClipLateral.uniform_variant(clip)          # control del A/B (mismas poses)
```

Reparto actual: **14 laterales / 26 descendente / 42 sagital** de 82 técnicas.
El A/B anota `clip=lateral` y `scripts/ab_summary.py` desglosa por clip. El
criterio de salida del M0 sigue siendo el **voto humano**: esto mide parecido,
no "se siente mejor".

## 6. Calibración AT — guardia, amago y torso (2026-11-29, rama `lane-at`)

La comparación (`docs/m0-comparacion.md` §3.1, **línea base anterior a esta
pasada**) dejaba claro que el clip lateral era el que más se alejaba: la mano no
subía (0,25 m frente a 0,67), el swing del húmero se quedaba en 34° frente a 106,
la guardia era 20° más erguida y el torso no acompañaba. Se aplica la misma
receta que funcionó en el descendente (`docs/m0-clip-downward.md` §8). Esta
pasada toca **solo poses y constantes** de `clip_lateral.gd`; el retiming, el
selector y los otros dos clips no se tocan.

### 6.1 Antes / después (mismas 41 muestras, mismas marcas)

Marcas de `Cut left`: `hesitate` 0,50 e `impacto` 1,00 del clip jugado.

| articulación | Δhesitate antes | Δhesitate ahora | Δimpacto antes | Δimpacto ahora | umbral | estado |
|---|---|---|---|---|---|---|
| hombro (swing 3D) | −72,30 | **+1,57** | +25,12 | **+3,24** | 10 | **OK** |
| torso (inclinación) | +7,74 | **−0,44** | −12,59 | **−0,15** | 10 | **OK** |
| torso (yaw) | +34,47 | **+5,38** | −128,82 | −129,78 | 10 | FALLO (espejo, §6.3) |
| rodilla R | +38,52 | **+0,13** | −15,44 | **−10,86** | 15 | **OK** |
| paso (L − R) | +0,62 | +0,65 | −0,77 | −0,74 | 0,10 | FALLO (artefacto) |
| codo (aviso) | +61,68 | **+44,49** | +6,70 | +6,70 | 15 | aviso |
| cadera (aviso) | +0,18 | **+0,08** | −0,01 | +0,04 | 0,05 | aviso |
| mano altura (aviso) | −0,51 | **−0,27** | +0,12 | **+0,05** | 0,15 | aviso |
| mano lateral (aviso) | +0,37 | **+0,10** | +0,68 | **+0,56** | 0,15 | aviso |
| ancho de pies (aviso) | −0,06 | −0,06 | +0,00 | +0,00 | 0,10 | OK |

| | antes | ahora |
|---|---|---|
| **puntuación de marcas** | 6,33 | **4,29** |
| **puntuación de curva (p95)** | 6,25 | **4,78** |
| deltas duros fuera de umbral | 5 | **2** |
| deltas duros en los tres clips | 13 | **10** |

Y lo que de verdad se ha copiado, medido **en el punto equivalente de cada clip**
(no en la misma fracción, que es lo que mide la tabla de arriba):

| medida | nuestro (dónde) | referencia (dónde) | antes |
|---|---|---|---|
| swing del hombro en su máximo | **107,9° (50 %)** | 106,3° (50 %) | 34° (50 %) |
| rodilla en el amago | **−70,5°** | −70,6° | −32° |
| inclinación del torso en el amago | **−17,0°** | −16,6° | −8,8° |
| mano sobre la cadera en el amago | **0,40 m** | 0,67 m | 0,15 m |
| mano lateral en el amago | **−0,53 m** | −0,70 m | −0,26 m |
| codo (plegado) en el amago | **69°** | 24° | 86° |
| barrido lateral de la mano | **0,82 m** (−0,53 → +0,29) | 0,89 m (−0,70 → +0,19) | 0,75 m |
| yaw del pecho (cara) pico → golpe | **108°** | ~100° | 109° |
| tobillos fuera de su altura | **0,9 cm** | — | 3,7 cm |
| deriva del pie | **2 mm** | — | 31 mm |

### 6.2 Qué se cambió y por qué

1. **Guardia (rodillas y cadera).** La referencia flexiona la rodilla 52° en la
   guardia y 70,6° en el amago, y baja la cadera 0,13–0,24 m; nosotros (antes)
   39° y 0,06 m. La sentadilla se hizo **simétrica** (`THIGH` 0,42 / 0,46 /
   0,615 / 0,30, `SHIN` el doble negativo, `FOOT = THIGH` para la planta plana) y
   `HIPS_DROP` es exactamente el acortamiento de la pierna (0,85 × (1 −
   cos `THIGH`)): **la cadera baja sin mover el tobillo**, así que la deriva
   vertical del tobillo cae de 3,7 cm a 0,9 cm y el deslizamiento del pie de
   31 mm a 2 mm. Rodilla medida: −48 / −52,7 / −70,5 / −34,4 (la
   referencia −52 / −53 / −71 / −24).
2. **Amago (swing y altura).** El hombro pasa de −0,40 a **−1,55** y el codo de
   1,50 a **1,20** con el yaw del hombro recortado a −0,80: el húmero mide
   **107,9° de swing** (referencia 106,3) y la mano sube de 0,15 a **0,40 m**
   sobre la cadera, extendida al lado derecho (−0,53 m). No se sube más porque
   el punto de la referencia está a 0,67 m de su hombro y nuestro brazo mide
   0,50 (§4). La muñeca va a **2,00 / 2,20** porque con el brazo barriendo de
   lado el pitch de la muñeca ya no orienta la hoja hacia arriba (medido: con
   1,35 la punta se queda en y 0,33).
3. **Torso.** Inclinación de −8,8/−13,4 a **−17,0/−0,9°** (referencia −16,6/−0,8),
   o sea se inclina en el gesto y **se endereza al golpear**. El yaw del amago
   pasa de +0,45 a **+0,06**: la referencia cruza por cero en el `hesitate` y
   desenrolla *después*; así el Δ del amago baja de +34° a **+5,4°**.
4. **El impacto no se rompió.** La mano sigue cruzando a +0,29 (barrido 0,82 m
   desde el amago), la hoja barre adelante (z −1,17), el pecho gira 108° entre
   pico y golpe y el codo se abre a 151°. Lo que cambia es que el hombro del
   impacto baja a 0,62 (swing 35, la referencia 32 en su último frame) y el
   torso llega enderezado.

### 6.3 Qué queda (y por qué no se puede cerrar aquí)

| queda | cuánto | por qué |
|---|---|---|
| **yaw del torso en el impacto** | −129,8° crudo; **22,1° en espejo** | el yaw va invertido **a propósito** (§2): nuestra línea de hombros termina en −53,9° y la suya en +75,9°. Comparados en espejo (tomando el valor absoluto: 53,9° frente a 75,9°) la diferencia es 22,1°; el número crudo suma los dos signos. Cerrarlo pediría dar el corte al revés o deshacer el cruce del impacto |
| **paso (`step_m`)** | 0,74 m | **artefacto**: al quitar la raíz horneada del mod sus pies patinan (−0,68 → +0,74 m en su propio clip). Copiarlo sería copiar el patinaje; `docs/m0-comparacion.md` §5.5 ya lo descarta |
| **mano del amago** | 0,40 vs 0,67 m de altura; −0,53 vs −0,70 de lateral | el brazo nuestro mide 0,50 m y el de Kenshi 0,61: el punto de la referencia está a 0,67 m de su hombro. Para igualar la altura habría que renunciar a 0,2 m de lateral, que es la identidad de este clip |
| **codo del amago** | 69° vs 24° | con el codo más estirado la mano llega más lejos, pero la hoja deja de apuntar arriba (medido: punta y 1,41 con codo 0,60 y muñeca 2,20). Se prioriza la hoja y el barrido |
| **ángulo de la hoja** | — | el agarre es el fijo de `BoneAttachment3D` y no está calibrado contra el mod: lo que se compara es la mano, no el plano de la hoja |
| **ancho de pies** | 0,20 vs 0,18–0,40 m | `BonePose.local_basis` solo compone pitch sagital y yaw vertical; abrir las piernas pide rotación sobre el eje de avance (o IK) |

**Lo que no cambia:** el A/B ciego sigue pendiente y esta pasada **no** dice que
se sienta mejor, solo que se parece más. `docs/m0-comparacion.md` §3.1 describe
la línea base anterior; la próxima pasada del carril AL debe volver a medir con
esta versión.

### 6.4 Test: cinco checks reescritos (no se eliminó ninguno)

75 → **76 checks** (uno se partió en dos). Ningún invariante se quitó:

| check | antes | ahora | por qué |
|---|---|---|---|
| clave de cadera en reposo | `== rest local` | `== rest local + HIPS_DROP[0]` | la pose 0 ya no es la de pie: es la guardia de la referencia (§6.2) |
| diferencia de cadera pico→impacto | `== HIPS_DROP[3]` | `== HIPS_DROP[3] − HIPS_DROP[0]` | la misma cuenta, relativa a la pose 0 |
| cadera en el impacto (`_test_ground`) | `dy < −5 cm` | **dos** checks: el amago baja ≥5 cm y el impacto sigue bajo el rest aunque menos que el amago | la referencia **sube** en su seguimiento (rodilla −52 → −24): exigir que el impacto sea el punto más bajo contradice el dato medido |
| amago: la mano viaja al centro | `x_amago > x_pico` | `x_amago < x_pico` (extremo del coilado) y el cruce se mide **desde el amago** (`impacto − amago > 0,55`) | en esta versión el extremo derecho del barrido cae en el amago (50 %), que es justo donde la referencia tiene su extremo (−0,70); el pico es la subida |
| codo en el pico acerca la mano | `< rest − 0,10 m` | `< rest − 0,05 m` (medido 0,427 vs 0,500) | el pico ahora sube el húmero 86° de swing: el pliegue es menor, pero el codo sigue cerrando la mano |

## 7. Verificación

```bat
:: test propio (standalone)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_lateral.gd
== CLIP LATERAL OK == (76 checks)

:: suite 15 (dentro de re.cmd game -Test)
== CLIP SELECTOR OK == (133 checks)

:: todas las suites de la rama
re.cmd game -Test        :: 25 suites verdes

:: la medida contra la referencia (necesita los volcados locales)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/dump_our_clips.gd
python scripts\compare_clips.py
```

Los 76 checks cubren: 13 tracks y `rest * R`; pose de reposo, pico, amago e
impacto (mano a la derecha, hoja arriba, cruce a +X, mano adelante, giro del
torso de 108°); arco lateral 0,81 m y recorrido 2,80 m; tobillos < 5 cm, puntas
< 7 cm, deriva < 4 cm y cadera sin desplazamiento horizontal; rigidez del brazo;
`BonePose` vs claves; retiming (5 marcas, pico en 0,55 × hesitate, impacto,
duración, monotonía, control uniforme, 4 marcas y las 44 técnicas).

## 8. Regenerar la medida de referencia

```bat
python scripts\retarget_mca.py      :: si no está el volcado local
```

El JSON de `katana_kiriharai` (94 KB) no se versiona: si se borra, se regenera
con el mod instalado. Sin él, este clip **sigue funcionando** (no lee el JSON);
solo se pierde la medida que justifica los números de §2.
