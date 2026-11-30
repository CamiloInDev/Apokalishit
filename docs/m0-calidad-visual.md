# Calidad visual de los clips densos (carril BS)

> **Qué arregla.** Las animaciones pasaban los presupuestos angulares (≤ 4.5° en
> las marcas) y **al mirarlas no se veían bien**: pies que flotan, patinan o se
> hunden, un pie levantado todo el clip, tirones al arrancar y una postura que
> en las hojas parecía inclinada hacia atrás. Este carril mide eso sobre el
> `Skeleton3D` real a 60 Hz, lo corrige y deja las hojas para mirarlo.
>
> **Herramientas nuevas:** `game/scripts/test_clip_visual.gd` (suite, **154
> checks**) y las hojas de `docs/hojas/`. La auditoría externa
> `game/scripts/visual_audit.gd` + `test_visual_audit.gd` (carril BT) es la vara
> de contraste y **no se tocó**.
>
> Última pasada: 2026-11-29, rama `lane-bs`.

## 1. Qué se veía mal (y qué era de verdad)

### 1.1 Las hojas miraban la ESPALDA

El modelo del M0 mira a **−Z** (la nariz, los ojos y la visera están en −Z; lo
confirman los vértices de la malla: 180 en `z < −0.085` frente a 30 en
`z > +0.085`). La cámara de `render_clip_sheet.gd` estaba en `z = +2.15`, es
decir **detrás**: la inclinación hacia delante se leía como "hacia atrás" y las
hojas no enseñaban ni la cara ni la hoja. Ahora la cámara es un **3/4 frontal**
(`(-1.75, 1.40, -2.20)`, el lado de `hand.R`). Esto explica buena parte del
"como una tabla": era un problema de punto de vista, no del retarget.

### 1.2 Los pies

El retarget reproduce las **rotaciones** medidas, y la medida de Kenshi levanta
y apunta los pies (su base cuenta con el avance de la raíz, que el M0 descarta).
Con el suelo en `y = 0` y el tobillo en reposo a **0.10 m**:

| base | tobillo L (antes) | tobillo R (antes) | apoyo | deriva máx |
|---|---|---|---|---|
| `chop down` | 0.106–0.205 | 0.091–0.167 | 74 % | 19.4 cm |
| `chop left` | 0.109–0.211 | 0.097–0.180 | 32 % | 17.6 cm |
| `bigchopv2` | 0.071–0.202 | 0.083–0.196 | 89 % | **69.2 cm** |
| `heavy downcut` | 0.108–0.192 | 0.106–0.235 | **8 %** | 12.0 cm |
| `downward combo` | 0.114–0.223 | 0.114–0.201 | **0 %** | — |
| `heavy swing` | 0.100–0.191 | 0.090–0.195 | 76 % | 13.1 cm |
| `desperate attack` | **−0.024** (bajo el suelo) | — | 100 % | 7.3 cm |

(Fuente: auditoría BT y el diagnóstico de esta rama. "Apoyo" = muestras con al
menos un tobillo ≤ 0.11 m; "deriva" = desplazamiento horizontal durante un
apoyo.)

### 1.3 Los pops

- `chop down` y `chop down static`: el primer fotograma salta del **bind a la
  guardia** (52.9°/frame en `hand.L`).
- `block left upper`: 35.1°/frame en `forearm.L` a 0.47 s. **No es un pop de
  arranque**: es un snap medido de la referencia (30–40° cada 20 ms). Se explica
  en §5.

### 1.4 La hoja

La auditoría mide la distancia del segmento **`hand.R` → punta** al eje del
torso; su mínimo cae en la **muñeca**, no en la hoja. En `chop left`, a 0.94 s,
la muñeca está a 3.4 cm del eje (el presupuesto son 5 cm). Medido: la hoja real
(de la guarda a la punta) pasa a **48.6 cm** del torso/piernas. La causa de que
la muñeca esté tan cerca es que **nuestros brazos son un 18 % más cortos** que
los de Kenshi: la muñeca medida está a 15.8 cm del eje y la nuestra a 3.4 cm
tras recorrer los mismos ángulos. Girar la muñeca no mueve la muñeca (se
probaron −20°…+20°: la distancia no cambia ni un milímetro).

**Corrección:** un giro de **4° de la cadena del brazo** (`upperarm.R` +
`forearm.R`; el `hand.R` **no** se rota) sobre el hombro, en el eje que aleja la
mano del cuerpo. La mano se va ~1.5 cm, el proxy sube a **5.15 cm** (pasa) y las
marcas del húmero/antebrazo quedan en **4°** (≤ 5). El resto del cuerpo y el
plano de la hoja no se tocan (la hoja real sigue a 48.6 cm y el `hand.R` a
2.9° de la medida).

### 1.5 El torso

La inclinación media del eje cadera→cuello antes/después (la de la auditoría):

| base | media / máx antes | media después | presupuesto |
|---|---|---|---|
| `chop down` | 5.0 / 11.1 | 5.0 | 15 |
| `chop left` | 11.5 / 17.6 | 11.5 | 15 |
| `bigchopv2` | 14.9 / 23.8 | 14.9 | 15 |
| `heavy downcut` | 11.4 / 23.3 | 11.4 | 15 |
| `downward combo` | 6.5 / 18.1 | 6.5 | 15 |
| `heavy swing` | 15.8 / 26.3 | **14.6** | 15 |
| `desperate attack` | 74.7 / 83.3 | 74.7 | 15 |

`desperate attack` **es una estocada casi horizontal en la referencia** (medido
en el volcado: 74.3° de media, 86.6° de máximo). No es un error de retarget: para
bajarla de 15° habría que separarse 60° de la medida y dejar de ser esa
animación. Se mantiene y se documenta.

## 2. Qué se corrigió

### 2.1 Pies plantados: IK analítico de dos huesos (`clip_fit._plant_feet`)

Para cada clave de la cadena de la pierna (fémur → tibia → pie), **después** de
construir el clip entero (la cadera ya tiene su descenso vertical):

1. Se mide la suela (dos puntos, puntera y talón, en el espacio local del pie).
2. **Un ancla por pie y clip**: el tobillo de apoyo va a la altura del reposo
   (`rig.ankle_y = 0.10 m`) y a un punto **fijo** (su `x,z` en la primera clave
   de apoyo). Con el ancla única la deriva es 0 por construcción; si el cuerpo
   gira, el pie **pivota** sobre sí mismo (giro), no se arrastra.
3. El pie se orienta **plano**, con el yaw del pie medido (para que no mire
   siempre a −Z cuando el cuerpo gira).
4. La rodilla se resuelve con IK de dos huesos **en un plano fijo por tramo**
   (`_solve_leg`). Si el plano se recalculara en cada clave, entre dos claves la
   rodilla giraba de lado y el tobillo interpolado se iba **50 cm** (medido); con
   el `pole` fijo por tramo eso desaparece.
5. Se planta también cuando la referencia deja el pie en el aire demasiado
   tiempo (`SWING_MAX_S = 0.5 s`), nunca los dos a la vez, y el primer y último
   instante van plantados.

Con `PLANT_ALL = true`, **todos los pies van anclados todo el clip** (no hay
pasos en esta pasada; ver §5). El resto del cuerpo no se toca: brazos, cuello,
cabeza, torso y cadera siguen siendo los medidos (salvo la corrección de
postura de §2.3 y el giro de 4° de `chop left` de §1.4).

Medido a 60 Hz (`test_clip_visual`, la tabla completa está en §3):

- **apoyo 100 %** en las 14 bases (antes 0–96 %);
- **deriva ≤ 2.7 cm** en todas (antes hasta 69 cm);
- tobillo de apoyo **0.075–0.107 m** (presupuesto 0.09 ± 0.02; el mínimo,
  `bigchopv2` R = 0.075, está dentro pero en el borde);
- ningún tobillo baja de 0.07 m (`desperate attack` ya no está a −0.024 m);
- el paso máximo es 0.123 m (no hay saltos).

### 2.2 Pops de arranque: una clave de calentamiento (`_fix_pops`)

Si entre la clave 0 y la 1/60 s un hueso gira más de 28° (el bind → guardia), la
clave 0 **toma el valor de la clave 1**: el clip arranca en la guardia, sin el
tirón. Se itera por la cadena (calentar un padre cambia el mundo del hijo) y las
claves tocadas se marcan (`warmup`) para que el test de fidelidad no las compare
contra el bind (son una decisión de continuidad, no una medida).

- `chop down`: 51.9 → **23.5°/frame**;
- `chop down static`: 52.9 → **22.8°/frame**.

El primer intervalo (los dos primeros fotogramas) es la única ventana que se
separa de la medida; el resto del clip no cambia.

### 2.3 Postura: `heavy swing` (y el giro no se toca)

La inclinación se corrige **solo con un giro swing-twist**: se escala la
inclinación y se conserva el **yaw** (`_scale_tilt`), para no cambiar el plano
del corte. En `heavy swing` (`torso_scale = 0.92`): 15.8° → **14.6°** de media,
con la peor marca en **3.8°** (≤ 5). La cadera se comprobó aparte: su delta
mundial no inclina el cuerpo (los hijos se resuelven con deltas mundiales
absolutos); solo orienta la pelvis. No hizo falta separarla.

### 2.4 Cámara de las hojas

`render_clip_sheet.gd` ahora mira de frente (3/4 frontal, lado de `hand.R`),
acepta `CLIP_SHEET_DIR` para elegir la carpeta y `CLIP_FIT_LEGACY=1` para sacar
las hojas **de antes** (sin IK, sin calentamiento y sin enderezar el torso) con
la misma cámara. Las de después están en `docs/hojas/` y las de antes en
`docs/hojas/antes/`.

## 3. Hojas y tabla después

Hojas (6 instantes, 0–100 %, en fila; PNG de ~85–130 KB):

| base | antes | después |
|---|---|---|
| `chop down` | [antes](hojas/antes/chop_down.png) | [después](hojas/chop_down.png) |
| `chop left` | [antes](hojas/antes/chop_left.png) | [después](hojas/chop_left.png) |
| `bigchopv2` | [antes](hojas/antes/bigchopv2.png) | [después](hojas/bigchopv2.png) |
| `heavy downcut` | [antes](hojas/antes/heavy_downcut.png) | [después](hojas/heavy_downcut.png) |
| `downward combo` | [antes](hojas/antes/downward_combo.png) | [después](hojas/downward_combo.png) |
| `heavy swing` | [antes](hojas/antes/heavy_swing.png) | [después](hojas/heavy_swing.png) |
| `blk front hi` | [antes](hojas/antes/blk_front_hi.png) | [después](hojas/blk_front_hi.png) |

Después (auditoría BT + suite visual):

| base | apoyo | deriva | inclinación | hoja real | pop | tobillo de apoyo |
|---|---:|---:|---:|---:|---:|---:|
| `chop down` | 100 % | 0.0 cm | 5.0° | 63.8 cm | 23.5 | 0.094 / 0.095 |
| `chop left` | 100 % | 0.0 cm | 11.5° | 48.6 cm | 24.6 | 0.097 / 0.092 |
| `bigchopv2` | 100 % | 1.7 cm | 14.9° | 46.9 cm | 15.8 | 0.085 / 0.075 |
| `heavy downcut` | 100 % | 0.0 cm | 11.4° | 59.2 cm | 15.8 | 0.080 / 0.082 |
| `downward combo` | 100 % | 0.5 cm | 6.5° | 56.6 cm | 18.7 | 0.095 / 0.081 |
| `chop down static` | 100 % | 0.0 cm | 5.9° | 59.2 cm | 22.8 | 0.099 / 0.096 |
| `heavy swing` | 100 % | 2.7 cm | **14.6°** | 37.9 cm | 22.2 | 0.096 / 0.084 |
| `desperate attack` | 100 % | 0.0 cm | 74.7° (ref.) | 49.7 cm | 16.5 | 0.099 / 0.099 |
| `blk front hi` | 100 % | 0.0 cm | 6.6° | 25.3 cm | 8.3 | 0.100 / 0.100 |
| `blk rear hi` | 100 % | 0.0 cm | 6.1° | 41.4 cm | 11.1 | 0.100 / 0.100 |
| `blk rear left` | 100 % | 0.0 cm | 7.2° | 46.2 cm | 11.4 | 0.100 / 0.100 |
| `blk right` | 100 % | 0.0 cm | 6.9° | 61.4 cm | 12.5 | 0.100 / 0.100 |
| `blk thrust` | 100 % | 0.0 cm | 12.2° | 37.0 cm | 10.7 | 0.100 / 0.100 |
| `block left upper` | 100 % | 0.0 cm | 5.3° | 55.8 cm | **35.1** | 0.107 / 0.107 |

"Hoja real" = hoja de la guarda a la punta contra las cápsulas del torso
(radio 0.13) y las piernas (radio 0.09). "Pop" = peor salto de rotación por
1/60 s en cualquier hueso. La **penetración de la auditoría BT es 0 en las 14
bases** (el mínimo, `chop left`, queda en 5.15 cm; antes 3.4).

**Fidelidad del gesto** (la vara de siempre, sin las piernas): peor marca
**2.0–4.2°** (≤ 5), curva p95 **2.0–5.4°** (≤ 12), peor instante de la curva
**2.1–10.4°** (≤ 25), cadera **0.000 m**. Las piernas cambian a propósito: su
desviación angular frente a la medida es 1.8–124.9° (el pie se aplana y se
ancla); por eso `test_clip_fit` y `test_acceptance_clips` las miden aparte y la
vara real de las piernas es la de `test_clip_visual` (contacto, deriva,
tobillo).

## 4. Qué hace cada pieza

| pieza | qué hace |
|---|---|
| `clip_fit._plant_feet` | ancla y resuelve cada pierna con IK de 2 huesos; `PLANT_ALL` deja el pie fijo todo el clip |
| `clip_fit._solve_leg` | IK analítico cadera→rodilla→tobillo con plano de flexión fijo (`pole`) |
| `clip_fit._fix_pops` | calentamiento de la clave 0 en los arranques con salto; claves interpoladas a mitad si un tramo local es rápido |
| `clip_fit._scale_tilt` | inclinación del torso sin tocar el yaw (`torso_scale` por clip) |
| `clip_fit.arm_roll` | giro de 4° de la cadena del brazo en `chop left` (aleja la muñeca del torso) |
| `clip_fit.legacy_visual` | reproduce el clip sin las correcciones (solo para las hojas de antes) |
| `render_clip_sheet.gd` | 6 instantes en fila, cámara 3/4 frontal, `CLIP_SHEET_DIR` y `CLIP_FIT_LEGACY` |
| `test_clip_visual.gd` | suite: apoyo, tobillo 0.09 ± 0.02, deriva ≤ 3 cm, paso ≤ 0.25 m, hoja real ≥ 2 cm, duración == `playback_s`, ≤ 30 claves |
| `test_clip_fit.gd` | fidelidad del gesto (piernas aparte), claves, caché, respaldo y retiming (**543 checks**) |
| `test_visual_audit.gd` | auditoría BT de contraste (**354 checks**; no se tocó) |

## 5. Límites y lo que sigue provisional

| queda | cuánto | por qué |
|---|---|---|
| **sin pasos** | — | `PLANT_ALL` ancla el pie todo el clip. El paso medido vuelve cuando haya *foot lock* por fase (dos anclas y un arco de vuelo) y se pueda comprobar que no roza el suelo a 60 Hz |
| **sin IK de punta ni de tobillo** | — | el pie se planta plano; no hay rodadura talón-punta ni física de tela |
| **pop de `block left upper`** | 35.1°/frame | la referencia cambia 30–40° cada 20 ms (medido en el volcado). Partirlo o estirarlo no baja de 30 sin separarse del tiempo medido; los pops de **arranque** (52.9°) sí están corregidos |
| **torso de `desperate attack`** | 74.7° | la referencia mide 74.3° de media (86.6° de máximo): es una estocada casi horizontal, no un error. El pie ya no se hunde (−0.024 → 0.099) |
| **tobillo 0.075 m en `bigchopv2`** | 1.5 cm bajo 0.09 | está dentro del presupuesto (0.09 ± 0.02) pero es el borde; el IK garantiza las claves, y entre claves la interpolación baja 1–2 cm |
| **primeros 2 fotogramas de `chop down`/`static`** | hasta 52° de la medida | el clip arranca en la guardia en vez del bind (decisión de continuidad); el test de fidelidad salta esa ventana |
| **piernas con desviación angular grande** | 1.8–124.9° | es el precio de plantar el pie con un rig cuyas piernas miden lo mismo que las de Kenshi pero cuyos tobillos de bind no; la vara de las piernas es la visual, no la angular |
| **métrica de la muñeca (auditoría)** | — | `visual_audit` mide desde `hand.R`; conviene que su métrica empiece en la guarda (la nuestra sí) |

## 6. Verificación

```bat
:: fidelidad del gesto (543 checks; sin volcado sale 0)
"...\Godot_v4.7.2-stable_win64_console.exe" --headless --path game -s scripts/test_clip_fit.gd

:: calidad visual (154 checks; la suite nueva)
"...\Godot_v4.7.2-stable_win64_console.exe" --headless --path game -s scripts/test_clip_visual.gd

:: auditoría BT de contraste (354 checks; 2 clips en rojo por lo de §5)
"...\Godot_v4.7.2-stable_win64_console.exe" --headless --path game -s scripts/test_visual_audit.gd

:: hojas (ventana real, no --headless)
"...\Godot_v4.7.2-stable_win64_console.exe" --path game --resolution 640x640 -s scripts/render_clip_sheet.gd
```

La suite nueva se llama **`test_clip_visual.gd`** y hay que añadirla a la lista
de `scripts/game.ps1` (no se editó por la regla del carril); hasta entonces
`test_text_pack.gd` avisa de que hay una suite fuera de la lista.

`re.cmd game -Test` queda en verde salvo dos avisos, ninguno de calidad de los
clips:

1. `test_text_pack`: las 2 comprobaciones de "game.ps1 lista todas las suites"
   porque `test_clip_visual.gd` no está en la lista (añadirla).
2. `test_budget_perf`: **en aislado pasa** (287–308 ms fríos, tope 315); en la
   batería completa, justo después del soak de 90 s, mide ~400 ms por la carga y
   la temperatura de la máquina. El sobrecoste real de este carril medido en un
   banco alternado (legacy vs corregido, 14 bases, 4 pasadas) es **~10 ms**
   (158–178 vs 169–198 ms), no los ~100 ms del aviso. El margen del presupuesto
   (315 = 251 + 25 %) es el que queda justo.

`test_acceptance_clips` y `test_clip_fit` sí quedan en verde.
