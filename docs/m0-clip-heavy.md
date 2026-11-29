# Cuarto clip propio M0 — golpe pesado (`heavy downcut`, poses propias)

> **Carril BF (biblioteca de clips).** El A/B ciego de M0 se hizo con **un solo
> clip genérico retimeado** y salió sin evidencia (18 pares → 9/9, p = 1,0):
> el reparto temporal solo no se percibe si el gesto es el mismo. Este carril
> empieza la biblioteca con el clip que **más se separa** de los tres que había:
> `heavy downcut`, la técnica de 1,167 s con el `hesitate` al 20 % y el impacto
> al 75,5 %. De la referencia se usan **números** (fracciones de tiempo, tiempos
> absolutos, ángulos medidos y desplazamientos); las poses, las constantes y el
> código son propios. El volcado del mod vive en `re/kenshi/reference/`
> (ignorado por git) y **no se hornea** en `game/`.
>
> Última pasada: 2026-11-29, rama `lane-bf`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_heavy.gd` | construye el `Animation` de 6 poses (13 tracks) del golpe pesado y **su propio mapa de tiempos** de 6 marcas |
| `game/scripts/test_clip_heavy.gd` | test **standalone**: **123 checks** (no está en `scripts/game.ps1`) |
| `docs/m0-clip-heavy.md` | este documento |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_heavy.gd
== CLIP GOLPE PESADO OK == (123 checks)
```

No toca `clip_selector.gd`, `arena_model.gd`, `ab_test.gd`, `bone_clip.gd`,
`clip_downward.gd`, `clip_lateral.gd`, `retiming.gd`, `bone_pose.gd`,
`game/data/`, `game/scenes/` ni `scripts/game.ps1`: el clip existe, se mide y se
prueba, pero **todavía no lo elige nadie** (§8).

## 2. Qué se midió de `heavy downcut`

Fuente: `heavy downcut` del volcado local (`re/kenshi/reference/medidas.json` y
`heavy-downcut.json`, 30 huesos / 1.260 keyframes), medido por
`scripts/ogre_measure.py`. No hay volcado retargeteado de este clip, así que los
números son **de Kenshi** (unidades × 0,1 = metros) y los de nuestro rig salen de
este test.

| medida | valor |
|---|---|
| duración de la animación | **1,6333 s** a 24 fps |
| velocidad de la técnica | **1,4** → `playback_s` **1,167 s** |
| `hesitate_frac` / `impact_frac` | **0,20** / **0,755** (el impacto llega 0,33 s después del pico) |
| **`peak_frac`** (pico de la mano) | **0,52** de la animación → **0,607 s** de playback |
| mano rel. hombro (reposo / hesitate / pico / impacto) | (0,38, −0,38, −0,20) / (−0,41, −0,37, −0,16) / (**−0,16, +0,32**, −0,06) / (+0,16, **−0,50**, +0,20) m |
| hombro (pitch) en el pico / impacto | **−108°** / +14° |
| codo (flexión) en el pico / impacto | **−70°** / **+10°** |
| inclinación del torso (reposo / pico / impacto) | −6,5° / **+6,3°** / **−20,9°** |
| cadera (pelvis) reposo / pico / impacto | 0,912 / 0,879 / **0,780 m** (−3,4 cm / −13,2 cm) |
| rodilla en el pico / impacto | −12…−78° (lunge asimétrico) / −20…−42° |
| pies (separación en z) reposo → impacto | 0,600 → **0,848 m** (paso de 0,25 m) |
| avance de la raíz (`root_avance_m`) | 1,628 m (**se descarta**, como en los otros clips) |
| punta de la hoja en el golpe (`prop2`) | z +0,595 m: la hoja termina **adelante** |

**Lo que enseña la medida:** en `heavy downcut` el arma **no está arriba** en el
`hesitate`; a esa altura (20 %) la mano todavía cuelga 0,37 m **bajo** el hombro y
el pico real llega al **52 %**. El gesto es un amago largo (0,37 s de subida) con
una caída lenta (0,27 s) y una recuperación que se lleva el último cuarto del
clip. Esto es exactamente lo que **no** puede hacer la política de 5 marcas de
`retiming.gd`, que pone el pico en `0,55 × hesitate` (para `heavy downcut`:
11 % del clip) porque está calibrada con `chop down`.

## 3. Qué se eligió propio

### 3.1 El mapa de tiempos (6 marcas, no 5)

`Retimer` es genérico (N marcas); lo que cambia es **quién decide** las marcas.
`clip_heavy.gd` las pone con los dos números medidos, `peak_frac` y
`impact_frac`:

| marca | origen (s) | destino | por qué |
|---|---|---|---|
| guardia | 0,00 | 0,000 | arranque |
| subida | 0,30 | `hesitate_s` = 0,233 | en la referencia el arma **arranca** aquí, no está arriba |
| **amago** | 0,52 | **0,52 × playback** = 0,607 | **el pico medido de la mano** |
| **impacto** | 0,755 | `impact_s` = 0,881 | dato del FCS |
| sobrepaso | 0,88 | impacto + 0,55 × (playback − impacto) = 1,038 | cola del golpe |
| recuperación | 1,00 | `playback_s` = 1,167 | cierre |

Con eso, la **subida** va de 0,233 a 0,607 s (**0,374 s**, la referencia 0,37) y
la **caída** de 0,607 a 0,881 s (**0,274 s**, la referencia 0,27). El pico sale al
**53 %** del clip jugado (referencia 52 %) y la velocidad máxima al 68 % (la
referencia llega después del pico, igual). Una técnica que termina en el impacto
(`playback == impact`, como `Cut left`) usa **4 marcas** y se queda en el golpe.

### 3.2 Poses (6) medidas en el rig

Mano **relativa a la cadera** (x derecha negativa, −z adelante), codo en el
ángulo interior (180° = recto; flexión = 180 − valor), y yaw de la **línea de
hombros** (positivo = hombro derecho atrás).

| pose | hombro pitch/yaw | codo | muñeca pitch/yaw | torso pitch | yaw hombros | mano rel. cadera (x, y, z) | punta de la hoja | codo | swing | rodilla | cadera | paso |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| guardia | 0 / 0 | 0 | 0,40 / 0 | −9,2° | 0° | (−0,22, +0,01, +0,04) | (−0,30, 0,03, −0,83) | 180° | 14° | −57° | −0,104 m | 0 |
| subida | −0,95 / −0,55 | −0,50 | 1,40 / 0,55 | −3,0° | 42° | (−0,04, **+0,38**, +0,58) | (−0,72, 0,29, +0,14) | 151° | 62° | −59° | −0,110 m | 0 |
| **amago** | **−1,85 / −1,30** | **−1,60** | 0,05 / −0,25 | **+4,8°** | **73°** | (0,00, **+0,75**, **+0,47**) | (+0,27, **2,63**, **+1,04**) | 88° | 101° | −61° | −0,115 m | 0 |
| **impacto** | **+1,05 / −0,35** | 0,15 | 0,70 / 1,15 | **−29°** | −47° | (**+0,33**, **+0,03**, **−0,24**) | (+0,67, 0,28, **−1,28**) | 171° | 50° | −48° | −0,140 m | **−0,315 m** |
| sobrepaso | +1,25 / −0,30 | 0,05 | 0,60 / 0,95 | −31° | **−61°** | (+0,44, +0,08, −0,18) | (**+1,20**, 0,43, −1,05) | 177° | 66° | −54° | **−0,175 m** | −0,343 m |
| recuperación | = guardia | | | | | | | | | | | |

Por qué estos números:

- **El amago va arriba y ATRÁS.** La mano sube a **0,75 m** sobre la cadera (el
  amago del descendente está a 0,76: la misma altura) y queda **0,47 m por
  detrás** de la cadera, cuando el del descendente está **0,12 m por delante**
  (−0,16 m en el pico de su clip retimeado, §4): **0,59–0,65 m de diferencia en
  profundidad**, que es la diferencia que este clip viene a enseñar. La
  referencia mide la mano 0,32 m **sobre el hombro** en su pico. La hoja pasa por encima de la cabeza (punta 2,63 m) y apunta
  **atrás** (z +1,04); el descendente la tiene a 2,55 m pero mirando adelante.
- **El torso se arquea y se enrola.** En el amago inclina **+4,8°** (hacia atrás;
  la referencia +6,3) y la línea de hombros gira **73°** (el descendente 4°). En
  el impacto cae a **−29°** adelante (la referencia −20,9) y cruza a **−47°**: el
  pecho gira **136°** entre amago e impacto. Ese cambio de signo en la
  inclinación es la firma del golpe pesado: carga atrás y cae encima.
- **El codo se pliega por detrás y se abre del todo.** Interior 151° → **88°** en
  el amago (flexión 92°, la referencia 101 en su pico) → **171°** en el impacto
  (flexión 9°, la referencia 10). Con `ELBOW` negativo el antebrazo se pliega
  **hacia arriba por detrás** del hombro, que es lo que sube la mano sin poner el
  húmero vertical.
- **Paso corto, sin IK.** Las tres primeras poses son una sentadilla simétrica
  (`SHIN = −2 × THIGH`, `FOOT = THIGH`). En el impacto y el sobrepaso el **pie
  derecho avanza** con la pantorrilla vertical (`SHIN = −THIGH`, `FOOT = 0`) y el
  izquierdo se queda plantado con la simétrica de otro ángulo; los dos ángulos se
  resuelven para acortar la pierna **lo mismo**
  (0,42 × (1 − cos `t_step`) = 0,85 × (1 − cos `t_plant`)), así que la cadera baja
  exactamente eso y **las dos plantas quedan planas**. Medido: paso **0,315 m**
  (sobrepaso 0,343), tobillos a **4 mm** de su altura en las seis poses y a
  **1,7 cm** en los fotogramas intermedios, el pie plantado deriva **1,3 mm** y el
  del paso **vuelve a su sitio** (0,000 m) en la recuperación.
- **Sobrepaso.** La sexta pose no es la quinta: después del impacto la hoja sigue
  **0,53 m** a la izquierda (x +0,67 → +1,20), el torso cruza otros 14° y la
  cadera **sigue bajando** (−0,140 → −0,175 m). El descendente no tiene nada de
  eso: su cadera sube en cuanto pasa el golpe.
- **La hoja barre adelante.** Al final del golpe la punta está en **z −1,28**
  (el descendente −0,61 en el mismo instante de la misma técnica): el pesado
  **llega 0,67 m más adelante**. Se consigue con el yaw de muñeca (**1,15 rad**),
  porque con el yaw acumulado del brazo (−1,6 rad) la hoja apuntaría hacia atrás.

### 3.3 Tracks (13)

`shoulder.R` (clavícula), `upperarm.R`, `forearm.R`, `hand.R` (con **yaw**),
`spine`, `chest`, `thigh/shin/foot` de las dos piernas y un `POSITION_3D` en
`hips`. Es el juego del lateral (13) con el yaw de muñeca: el **idle de 13
tracks** de la arena sigue siendo un superconjunto válido (§8). El `value` de
cada clave es `rest.basis * R` con `BonePose.local_basis` y el de la cadera es la
**posición local**; el test lo comprueba contra `BonePose` hueso a hueso (mano,
pecho, cadera y punta de la hoja a 0,000 m).

## 4. Diferencia medida contra el clip descendente

Misma técnica (`heavy downcut`), mismo rig, 41 muestras de cada clip retimeado
(`test_clip_heavy.gd` §6):

| medida | pesado | descendente |
|---|---|---|
| el pico de la mano llega a | **0,613 s (53 %)**¹ | 0,233 s (20 %) |
| mano en el pico (sobre la cadera) | 0,75 m | 0,70 m (0,76 en su pose de amago) |
| mano en el pico (profundidad, + = atrás) | **+0,48 m** | −0,16 m |
| inclinación del torso en el pico | **+4°** (atrás) | −26° (adelante) |
| yaw de hombros en el pico | **70°** | 4° |
| paso máximo | **0,34 m** | 0,00 m |
| recorrido de la mano | **4,16 m** | 3,25 m |
| punta de la hoja en el impacto | **−1,28 m** | −0,61 m |
| punta de la hoja más alta | 2,58 m | 2,41 m |
| cadera: impacto → 55 % de la cola | **0,810 → 0,775 m** (baja) | 0,765 → 0,810 m (sube) |

Y los arcos del clip de origen:

| arco | pesado | descendente |
|---|---|---|
| vertical | 0,82 m | 0,82 m |
| lateral | **0,94 m** | 0,66 m |
| profundidad (atrás→adelante) | **0,88 m** | 0,56 m |
| recorrido | **4,18 m** | 3,27 m |
| pico de altura | 53 % | 50 % |
| velocidad máxima | 10,5 m/s al 68 % | 7,9 m/s al 70 % |

¹ La marca del retimer cae en **0,607 s** (52 % del playback, el `peak_frac`
medido); la muestra de 41 puntos más cercana es 0,613 s.

El clip es, por tanto, **medible y no una variante de color**: el mismo gesto no
se puede confundir con el descendente (§6 lo comprueba en 12 checks).

## 5. Límites

| límite | por qué | cuánto se nota |
|---|---|---|
| **sin IK** | decisión del M0 (igual que los otros tres clips) | el paso se resuelve igualando el acortamiento de las dos piernas: tobillos a 4 mm en las poses y **1,7 cm** en los intermedios; el pie plantado deriva 1,3 mm y el del paso vuelve a 0,000 m |
| **paso de 0,31–0,34 m** | la raíz no avanza (se descarta el avance de 1,63 m del mod) | el golpe no "entra" en el espacio: el cuerpo da el paso pero vuelve. La referencia separa los pies 0,25 m, así que la magnitud es la correcta |
| **la punta roza el suelo** | el agarre es fijo (`BoneAttachment3D`) y la katana mide 1,25 m | con muestreo fino de 25 pasos la punta baja a **−4 cm** justo antes del impacto (el clip descendente llega a −37 cm a mitad de la caída); el test exige > −10 cm |
| **la mano baja 8 cm por debajo de la cadera** | interpolación FK entre el amago y el impacto: el brazo pasa por extendido | se recupera en el impacto (+3 cm). Es un artefacto de 1–2 fotogramas |
| **la recuperación barre la hoja hacia adelante** | la muñeca deshace 0,95 rad de yaw entre el sobrepaso y la guardia | a 92–96 % del clip la punta está en z −1,23 (delante) antes de volver; se nota poco y no rompe nada |
| **ancho de pies 0,20 m** | `BonePose.local_basis` solo compone pitch sagital y yaw vertical; abrir las piernas pide rotación sobre el eje de avance | la referencia mide 0,25–0,35 m |
| **ángulo de la hoja no calibrado** | el agarre es el fijo del maniquí | se compara la **mano**; el plano de la hoja es el de la muñeca |
| **6 marcas, no 5** | el pico cae al 52 % del clip, no al `0,55 × hesitate` | quien lea `clip_measure.marks()` verá `dst[1]` como "peak" cuando en este clip `dst[1]` es el `hesitate` y el pico es `dst[2]`. **No se ha tocado** `clip_measure.gd`; si el clip entra en el volcado comparador hay que añadir esa regla |
| **cadera 0,14 m más alta que la referencia en el golpe** | la referencia entra en lunge de 0,132 m con los pies libres | con los dos pies plantados y sin IK, bajar más obliga a doblar la rodilla del pie plantado y hundir el otro |

## 6. Verificación (123 checks)

```bat
:: el test propio (standalone, ~25 s)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_heavy.gd
== CLIP GOLPE PESADO OK ==
```

Cubre: **13 tracks** con `rest * R` y el yaw del hombro, del pecho y de la
muñeca; la guardia, la subida, el amago (lo más alto y lo más atrás, arqueado y
coilado), el impacto (caída de 0,72 m, cruce a +X, hoja a −1,28), el sobrepaso
(hoja +0,53 m, cadera −0,175) y el paso (0,315 m, los dos tobillos a su altura,
el pie plantado sin deslizar y el del paso de vuelta); los arcos (0,82 / 0,94 /
0,88 m y 4,18 m de recorrido); `BonePose` contra las claves (0,000 m); la
rigidez del brazo; el retiming de 6 marcas (hesitate, pico al 52 %, impacto,
sobrepaso, playback), la monotonía, el control uniforme del A/B, la técnica de 4
marcas y las **44 técnicas** del CSV; y **13 comparaciones medidas contra
`ClipDownward`** con la misma técnica (12 checks).

## 7. Reproducir la medida de la referencia

```bat
python scripts\ogre_measure.py        :: medidas.json (ya está en re/kenshi/reference)
```

Sin los volcados locales el clip **sigue funcionando** (no los lee); solo se
pierde la tabla de §2.

## 8. Qué falta (fuera de este carril)

1. **Conectarlo al selector.** `clip_selector.gd` no se toca aquí (lo posee otro
   carril): hoy `heavy downcut`, `heavy downcut v2` y `heavy swing` siguen
   cayendo en el clip descendente por la regla `heavy` de
   `docs/m0-clip-downward.md` §5. Lo que hace falta es una rama que devuelva
   `ClipHeavy.build()` y anote `clip = "pesado"`; la API es la misma
   (`build`, `source_animation`, `rest_animation`, `uniform_variant`,
   `source_pose`, `source_yaw`, `source_hips_drop`, `ANGLES`, `YAW`,
   `HIPS_DROP`, `SRC_MARKS`) y el idle de 13 tracks ya es superconjunto.
2. **Repetir el A/B** con la biblioteca (`--mods --rounds=3`): aquí solo se
   demuestra que el gesto es **distinto y medible**, no que se sienta mejor.
3. **Los otros dos clips de la biblioteca** (`bigchopv2` de `heavy downcut v2`
   y `downward combo`) siguen pendientes: cada uno pide su propio mapa de
   tiempos (sus `peak_frac` y `impact_frac` están en `medidas.json`).
4. **`clip_measure.marks()`** necesita una marca explícita de "pico" para los
   clips de 6 marcas si el volcado comparador los va a incluir (§5).
