# Retarget de una animación de mod al rig M0 — prueba de concepto

> **Carril U (spike).** Demuestra que una animación de un mod de Kenshi se puede
> **traer a nuestro rig de 20 huesos para mirarla y medirla**, sin copiarla al
> juego. Fuente: `1975098793` (More Combat Animation, Extended Edition, male),
> los dos clips que pide `docs/anim-mods.md` §5.3: `katana_zangeki1`
> (descendente) y `katana_kiriharai` (lateral).
>
> **Esto NO es contenido del juego.** El volcado vive en
> `re/kenshi/reference/` (**ignorado por git**, comprobado con
> `git check-ignore`), no se commitea y nada de este camino se hornea en
> `game/assets`. Los mods son de terceros y su licencia es la del Workshop
> (no redistribuible); además la regla 1 de `CLAUDE.md` prohíbe reutilizar
> assets de Kenshi. Ver §6.
>
> Última pasada: 2026-11-29. Rama `lane-u`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `scripts/retarget_mca.py` | lee el `.skeleton` del mod, mapea los huesos y escribe los deltas de rotación en el mundo de nuestro rig |
| `game/scripts/reference_clip.gd` | carga ese JSON y construye un `Animation` (19 tracks `ROTATION_3D` + 1 `POSITION_3D`) sobre el `Skeleton3D` |
| `game/scripts/test_reference_clip.gd` | test **standalone** (no está en `scripts/game.ps1`): 37 checks |
| `re/kenshi/reference/mca_katana_*.json` | volcado local, ignorado por git |

Regenerar y comprobar:

```bat
python scripts\retarget_mca.py
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_reference_clip.gd
```

Si no está el mod, los dos salen **0** diciendo "referencia no disponible": no
es un fallo, es que no hay nada que medir.

## 2. Mapeo de huesos

19 de los 20 huesos del rig M0; el que falta es `root` y es a propósito.

| rig M0 (20) | Biped del mod (30) | notas |
|---|---|---|
| `hips` | `Bip01 Pelvis` | incluye el giro de cadera; la traslación solo en vertical (§3.3) |
| `spine` | `Bip01 Spine` | |
| `chest` | `Bip01 Spine2` | hereda la rotación acumulada de Spine+Spine1+Spine2 |
| `neck` | `Bip01 Neck` | |
| `head` | `Bip01 Head` | |
| `shoulder.L/R` | `Bip01 L/R Clavicle` | |
| `upperarm.L/R` | `Bip01 L/R UpperArm` | húmero (0,285 m en el mod; 0,27 m en el M0) |
| `forearm.L/R` | `Bip01 L/R Forearm` | antebrazo (0,324 m; 0,23 m) |
| `hand.L/R` | `Bip01 L/R Hand` | muñeca/mano |
| `thigh.L/R` | `Bip01 L/R Thigh` | |
| `shin.L/R` | `Bip01 L/R Calf` | |
| `foot.L/R` | `Bip01 L/R Foot` | |

**Los 11 que se tiran** (y por qué no hay que echarlos de menos):

| hueso del mod | motivo |
|---|---|
| `Bip01` | **raíz horneada**: avanza la pelvis 1,82 m en `zangeki1` y −0,73 m en `kiriharai`. Se quita o el personaje patina |
| `Bip01 Spine1` | el rig M0 tiene un hueso de torso menos; el delta mundial de `Spine2` ya arrastra su inclinación |
| `Bip01 L/R Toe0` | el rig M0 no tiene dedos de pie (el hueso `foot` va del tobillo a la punta) |
| `Bip01 L/R Toe0Nub`, `HeadNub`, `JawNub` | nubs de OGRE, no son huesos |
| `Bip01 Jaw` | el rig M0 no tiene mandíbula |
| `Bip01 Prop1`, `Prop2` | huesos de arma: la katana del M0 cuelga de `hand.R` con su `BoneAttachment3D` |

## 3. Método

### 3.1 Por qué delta mundial y no rotación local

Los dos rigs **no comparten ejes de hueso**: el Biped de 3ds Max orienta cada
hueso sobre +X, y nuestro `.glb` tiene sus propios rests (el húmero apunta a −Z,
el pie a +Z, el muslo a −Y). Trasladar la rotación local de un hueso a otro
daría una pose con los brazos cruzados aunque los números fueran "correctos".

Se transporta, hueso a hueso, el **cambio de orientación en el mundo**:

```
W(t)    = rotación mundial del hueso en el instante t   (bind * clave, y la cadena de padres)
D       = W(t) * W_bind^-1                              (delta en el mundo del origen)
q       = M * D * M                                     (M = el cambio de sistema, §3.2)
W_M0(t) = q * W_rest_M0                                 (sobre nuestro rig)
L(t)    = W_M0(padre)^-1 * W_M0                         (pose local que va en el track)
```

`rest * delta` sigue siendo la idea (`bone_clip.gd`), solo que el `rest` es el
**mundial** del rig M0 y el delta ya viene girado al espacio de nuestro mundo.
La conversión a local se hace en `reference_clip.gd` sobre el `Skeleton3D` vivo,
así que no hay que duplicar en Python los rests del `.glb` (que además el
importador de Godot no deja adivinar: mírese el `Basis.y` del pie del M0).

Ventaja: la cadena se resuelve igual aunque el mod tenga 30 huesos y el nuestro
20, y un hueso doblado en el origen dobla en el destino **aunque su rest apunte a
otro lado**. Cuando el codo del mod está a 41° (guardia de katana), el nuestro
está a 41°; cuando está a 159° (extensión del corte), el nuestro a 159°
(medido, §4.3).

### 3.2 El cambio de sistema es un ESPEJO, no un giro de 180°

- Kenshi mira a **+Z** (los dedos de los pies y la cabeza van a +Z) con la
  derecha en **−X** (`Bip01 R Hand` en x = −1,88).
- El maniquí M0 mira a **−Z** (la nariz, en +Y de Blender, cae en −Z al pasar a
  glTF) con la derecha también en **−X** (`hand.R` en x = −0,22).

Los dos tienen la derecha en −X, así que el cambio de sistema que conserva la
anatomía es `M = diag(1, 1, −1)` (el eje de avance se invierte). En cuaterniones
(x, y, z, w) eso es **(−x, −y, z, w)**: el eje se refleja y el ángulo cambia de
signo, y el resultado sigue siendo una rotación.

Un giro de 180° sobre Y también lleva +Z a −Z, pero además lleva +X a −X: la
mano derecha del mod acabaría en el lado izquierdo del M0 y el corte saldría
cruzado hacia el otro lado. Se probó por la geometría (la mano tiene que seguir
saliendo del hombro derecho, x < −0,22) y por el resultado: el corte pasa de
x = −0,41 a +0,31, igual que en el origen (−0,32 → +0,45).

### 3.3 Raíz horneada: fuera el avance, dentro el descenso

| clip | avance de pelvis (medido) | qué se hace |
|---|---|---|
| `katana_zangeki1` | **+1,82 m** en Z | se descarta: en el juego el avance lo pone el movimiento, no el clip |
| `katana_kiriharai` | −0,73 m | ídem |

Pero el mod **también baja la cadera** 0,07–0,37 m para compensar la flexión de
rodillas. Si se quita entera, el personaje flota 0,25–0,40 m (medido: los pies a
0,25–0,52 m cuando el reposo está en 0,10). Por eso el volcado guarda
`hips_height_m` (solo la Y) y `reference_clip.gd` mete un track `POSITION_3D`
en `hips`, la misma idea que `HIPS_DROP` de `bone_clip.gd`. Con eso los pies
quedan en 0,05–0,26 m.

El desplazamiento **horizontal** de la cadera sigue a cero: el clip está en el
sitio (comprobado, < 0,00001 m).

### 3.4 Muestreo y formato

- **24 fps**, que es la rejilla real de los keyframes de MCA (46 claves en
  1,875 s): 46 y 41 muestras. No se remuestrea a otra cosa ni se retima nada:
  la duración del clip es exactamente la medida.
- `bones: {hueso: [{t, q}]}` con `q` = delta mundial en el rig destino. Se
  quitan los saltos de hemisferio (q y −q son el mismo giro) al construir los
  tracks, para que la interpolación no recorra el camino largo.

## 4. Resultado

### 4.1 Los dos clips

| | `katana_zangeki1` | `katana_kiriharai` |
|---|---|---|
| duración | 1,875 s | 1,667 s |
| clase (medida en el origen) | descendente | lateral |
| huesos mapeados | 19/20 | 19/20 |
| muestras | 46 @ 24 fps | 41 @ 24 fps |
| **recorrido de `hand.R`** (respecto a la cadera) | **3,40 m** | **3,04 m** |
| **desplazamiento** (máx. desde el primer frame) | **0,746 m** | **0,672 m** |
| rango x / y / z de la mano | −0,41..+0,31 / −0,01..+0,86 / −0,64..+0,10 | −0,70..+0,19 / +0,11..+0,67 / −0,69..+0,31 |
| cadera (solo vertical) | −0,372..0 m | −0,239..0 m |
| pies (y) | 0,05..0,26 | 0,09..0,19 |
| codo | 40,8..169,6° | 69,4..158,1° |

El mismo arco medido en el **origen** con la mano del mod: 3,93 m de recorrido y
0,88 m de desplazamiento en `zangeki1`. La diferencia (×0,85) es la del brazo:
0,50 m el nuestro (0,27 + 0,23) frente a 0,61 m el de Kenshi. El gesto es el
mismo; el alcance no.

### 4.2 Se lee como un corte

Medido en el rig M0 (vista lateral, z = avance, y = altura):

| instante | mano `hand.R` (rel. cadera) | qué está pasando |
|---|---|---|
| 0,00 s | (−0,15, +0,14, −0,37) | guardia: mano delante, codo doblado 123° |
| 0,47 s | (−0,29, +0,60, +0,10) | hoja arriba y atrás (pico alto de la guardia) |
| 0,94 s | (−0,22, +0,85, −0,17) | **amago**: la mano 0,85 m sobre la cadera, por encima de la cabeza |
| 1,17 s | (+0,31, +0,00, −0,28) | **golpe**: la mano cae 0,87 m, cruza a +X y termina adelante |
| 1,88 s | (−0,00, +0,08, −0,40) | recuperación delante |

Es un descendente diagonal de derecha a izquierda, que es lo que el mod mide:
`golpe_u = +1,85 / −5,25 / +5,88` u (×0,1 m, con +Z adelante). El pico de la mano
en 53 % y el latigazo en 62,5 % caen donde dice `docs/anim-mods.md` §5.3.

### 4.3 El codo no se "rompe": el guardia dobla así

El primer susto del spike fue ver el codo a 41° y la mano a 0,18 m del hombro en
el tramo 0,39–0,55 s. **No es un artefacto**: el propio `katana_zangeki1` dobla
el codo así en esos mismos frames (medido en el `.skeleton`: 41° y 0,215 m
hombro→mano). Es la guardia de katana de MCA, con la hoja recogida al hombro.

| t | codo en el mod | codo en el M0 | hombro→mano mod / M0 |
|---|---|---|---|
| 0,47 s | 40,8° | 41,0° | 0,215 / 0,178 m |
| 1,17 s | 158,9° | 159,2° | 0,599 / 0,492 m |

Por eso el test **no** exige un codo estirado, sino que se quede en rango humano
(20–175°) y que la mano nunca entre en el hombro.

## 5. Qué se pierde

| se pierde | por qué | cuánto se nota |
|---|---|---|
| **avance de la raíz** | decisión: el clip tiene que estar en el sitio | el mod avanza 1,8 m; el M0 se queda quieto y el personaje "golpea sin entrar". El paso de los pies sí se ve (§5, pies) |
| **traslación salvo la Y de la cadera** | ídem | el cuerpo no se desplaza; la altura sí |
| **Spine1** (un tramo de torso) | el rig M0 tiene 2 huesos de torso y el mod 3 | la inclinación **total** se conserva (va en el delta mundial); se pierde el reparto en tramos |
| **dedos de pie (`Toe0`)** | el rig M0 no los tiene | el pie del M0 va del tobillo a la punta: no hay "roll" del metatarso |
| **mandíbula** | no hay hueso | solo afecta a poses de grito |
| **huesos de arma (`Prop1/Prop2`)** | la katana del M0 cuelga de `hand.R` con un offset fijo | **la hoja no está calibrada**: la mano va bien, el ángulo de la hoja no es el del mod |
| **contacto con el suelo** | no hay IK | los pies siguen la rotación de piernas y **patinan**: en `zangeki1` el pie derecho recorre ~0,8 m en Z a 5–25 cm del suelo |
| **escala del gesto** | brazos 18 % más cortos | el arco es 0,85× el del mod |
| **twist axial "limpio"** | el delta es mundial, no descompuesto en swing/twist | el giro del antebrazo se transfiere como orientación absoluta; se ve bien, pero no se puede leer como "twist del cúbito" |

Lo que **no** se pierde: el tiempo (duración exacta), el pico y el latigazo, el
plano del corte, la inclinación del torso, el descenso de cadera y el gesto del
brazo con su flexión de codo.

## 6. Límites legales

- El `.skeleton` es de un **mod de terceros** del Workshop (app `233860`). No se
  redistribuye: ni el fichero, ni los keyframes, ni el JSON derivado.
- El volcado va a `re/kenshi/reference/`, que está en `.gitignore`
  (`.gitignore:17  re/*/reference/`). Verificado con `git check-ignore`: el JSON
  **no** entra en el repo y `git status` no lo ve.
- **Nada de esto se usa en el juego**: `reference_clip.gd` solo se llama desde
  `test_reference_clip.gd`; la arena y el clip jugable (`bone_clip.gd`) no lo
  conocen. El test es standalone y no está en `scripts/game.ps1` justo por eso.
- Lo que sí se puede usar es lo de siempre: **números**. Duraciones, fracciones
  de tiempo, ángulos y desplazamientos en metros, como en
  `docs/anim-mods.md` §7.

## 7. Qué falta para usarlo como referencia de poses

El spike contesta que **sí funciona**: el gesto, el tiempo y la flexión llegan
al rig M0 con fidelidad medible. Para pasar de "mirar" a "usar" falta:

1. **Decidir qué se extrae.** Dos caminos:
   - *Poses de referencia*: leer del volcado los ángulos de hombro, codo, torso,
     cadera y rodilla en el amago (53 %) y en el golpe (62,5 %) y llevarlos a
     `bone_clip.gd` como constantes propias — es lo que ya hace el clip de
     `main`, pero con los números de MCA en vez de los de `chop left`.
   - *Clip completo observado*: dejarlo como está (local) y mirarlo frame a
     frame para juzgar el reparto temporal.
2. **Contacto de suelo**, si se quiere que el paso no patine: IK de dos huesos
   por pierna o plantar el pie con el ángulo medido. Hoy los pies están a la
   altura correcta pero se deslizan.
3. **Agarre de la hoja**: calibrar el offset de `BoneAttachment3D` (o añadir un
   hueso de arma) si hace falta juzgar el plano de la hoja y no solo la mano.
4. **Raíz opcional**: un track de avance horizontal si el clip tiene que
   "entrar" (y entonces sí hace falta el retiming de la locomoción).
5. **El juicio sigue siendo el A/B ciego** (`re game -Play -AB`). Este spike no
   dice que la animación se sienta mejor, dice que se puede medir.

Si se autoriza, el siguiente paso natural es **un clip propio inspirado en la
referencia** (ángulos y tiempos medidos, keyframes escritos por nosotros), nunca
el volcado del mod. Eso ya sería contenido del juego y pasaría por el A/B como
cualquier otro cambio de `bone_clip.gd`.
