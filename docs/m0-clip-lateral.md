# Segundo clip propio M0 — corte lateral (`kiriharai` medido, poses propias)

> **Carril W (animación).** El clip sagital de `bone_clip.gd` cubre un golpe; este
> documento cubre el **segundo**: un barrido **lateral** que cruza el eje del
> cuerpo. De la referencia solo se usan **números** (tiempos, ángulos, arcos); las
> poses, las constantes y el código son propios. El volcado del mod vive en
> `re/kenshi/reference/` (ignorado por git) y **no se hornea** en `game/`.
> Última pasada: 2026-11-29. Rama `lane-w`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_lateral.gd` | construye el `Animation` de 5 poses (13 tracks) con el barrido lateral, reutiliza `Retimer` y `BonePose` |
| `game/scripts/test_clip_lateral.gd` | test **standalone** (no está en `scripts/game.ps1`): 75 checks |
| `docs/m0-clip-lateral.md` | este documento |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_lateral.gd
```

No toca `bone_clip.gd`, `retiming.gd`, `arena_model.gd`, `ab_test.gd`,
`game/data/`, `game/scenes/` ni `scripts/game.ps1`: el clip todavía no lo usa
nadie más que su test (§5).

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
| codo | **69,4°..158,1°** |
| cadera (solo vertical) | −0,239..0 m |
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
mismo sentido que ya insinúa el yaw de `bone_clip.gd` (+0,35 en el amago,
−0,35 en el impacto). Se conserva la magnitud, no la curva.

## 3. Qué se eligió propio

### 3.1 Poses (5 marcas, las mismas del clip sagital)

El `Retimer` reubica las marcas: `pico` en **0,55 × hesitate**, `amago` en el
`hesitate`, `impacto` en el `impact_s` y la recuperación en el `playback_s`.
Las poses de origen están en `SRC_MARKS = [0, 0.28, 0.50, 0.72, 1.00]`.

Ángulos propios (radianes) y lo que dan **medido en el rig**:

| pose | hombro pitch / yaw | codo pitch / yaw | muñeca pitch / yaw | pecho yaw | mano rel. cadera (x,y,z) | punta de la hoja | codo |
|---|---|---|---|---|---|---|---|
| reposo | 0 / 0 | 0 / 0 | 0 / 0 | 0 | (−0,22, 0, 0) | y 0,06 | 180° |
| pico | −0,70 / −1,30 | 1,80 / +0,90 | 1,50 / −0,10 | +0,70 | (−0,30, +0,25, +0,16) | **y 2,08**, z +0,01 | 77° |
| amago | −0,40 / −1,10 | 1,50 / +0,60 | 1,40 / −0,05 | +0,45 | (−0,26, +0,15, +0,02) | **y 2,11**, z −0,20 | 94° |
| impacto | 1,10 / −0,30 | 0,50 / +0,30 | 0,20 / **+1,25** | −0,70 | (**+0,41**, +0,24, −0,25) | y 0,72, **z −1,10** | 151° |
| recuperación | 0 / 0 | 0 / 0 | 0 / 0 | 0 | (−0,22, 0, 0) | y 0,06 | 180° |

Por qué estos números y no otros:

- **La mano cruza el eje de verdad.** Pasa de x −0,35 a +0,41 m (barrido
  **0,75 m**; la referencia 0,89 m en su rig, con brazos 18 % más largos).
  El clip sagital solo movía el brazo en el plano del cuerpo.
- **El barrido lo hace el torso**, no solo el hombro: el pecho gira **109°**
  entre el pico y el impacto (la referencia ~100°). A eso se suman la
  clavícula (−0,40 rad en el impacto) y el yaw del hombro.
- **La hoja sube en el amago** (punta a 2,08–2,11 m, por encima de la cabeza) y
  **barre adelante y abajo en el impacto** (z −1,10, y 0,72). El yaw de la
  muñeca (+1,25) es lo que devuelve la hoja al plano del corte: sin él, el yaw
  acumulado del brazo la dejaba apuntando hacia atrás.
- **El codo barre doblado y se abre al impactar**: 77° en el pico (la mano queda
  a 0,31 m del hombro), 151° en el impacto. La referencia mide 69–158°.
- **El cuerpo se queda plantado.** Sentadilla corta (cadera −0,08 m) con
  rodillas 0,68 rad; el pie se contragira (`FOOT = −(THIGH + SHIN)`) y las
  plantas se quedan planas.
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
| **sin IK** | decisión del M0 (igual que el clip sagital) | los tobillos se mueven 3,7 cm de su altura de reposo y el pie deriva 3,1 cm; no hay contacto resuelto, pero no patina (no hay paso) |
| **agarre fijo de la hoja** | la katana cuelga de `hand.R` con el `BoneAttachment3D` del maniquí | el plano de la hoja es el que deja la muñeca, no el que mediría el mod; por eso el yaw de muñeca se elige a ojo medido (la punta va adelante y abajo, pero no está calibrada contra el original) |
| **brazos más cortos** | 0,50 m el nuestro (0,27 + 0,23) frente a 0,61 m el de Kenshi | el arco es 0,75 m frente a 0,89 (×0,84, la misma proporción que mide el retarget) |
| **dirección invertida** | decisión de pose (§2) | el gesto es el espejo del volcado; no se puede comparar fotograma a fotograma con él |
| **sin paso** | los pies plantados son un requisito de este clip | el golpe no "entra" (la raíz no avanza); si algún día se quiere, hace falta track de avance y retiming de locomoción |
| **44 técnicas, un solo clip** | el clip no distingue técnica: solo cambia el tiempo | hoy el contenido de la pose es el mismo para todas |

Lo que **no** es un límite: los tiempos. El `Retimer` pone el pico en el 55 %
del `hesitate` (como el clip v2) y el impacto en el `impact_s` medido; el test
comprueba los dos, la duración = `playback_s` y que las 44 técnicas del CSV se
retimean sin romper el clip.

## 5. Cómo entraría en el selector y en el A/B

> **Ya está conectado (carril AA):** `game/scripts/clip_selector.gd`, la regla,
> la lista exacta de técnicas laterales y el CSV con columna `clip` están en
> `docs/m0-clips.md`. Este apartado se conserva como plan original.

Cuando se escribió este clip **no** estaba conectado a propósito: la arena
(`arena_model.gd`) y el test A/B (`ab_test.gd`) eran de otro carril. La API imita a
`BoneClip` para que el enganche sea pequeño:

```gdscript
# igual que hoy con BoneClip:
var clip := ClipLateral.build(sk, skel_path, tech)   # {anim, source, retimer, duration, valid}
var uni := ClipLateral.uniform_variant(clip)          # control del A/B
```

1. **Selector** (`technique_selector.gd`): elegir clip por la clase del ataque.
   Las técnicas laterales ya existen en los datos (la base llama `chop left` a
   un corte lateral y `docs/anim-mods.md` §5.3 marca `kiriharai` como lateral);
   falta una marca `kind` en `combat_data.gd` o una lista de ids laterales.
   Cuando el id sea lateral, `arena_model.gd` construye `ClipLateral`; si no,
   `BoneClip`.
2. **A/B** (`ab_test.gd` + `ab_summary.py`): añadir una fila más al CSV
   (`clip=sagital|lateral`) o una segunda ronda comparando lateral-medido
   contra lateral-uniforme. El control uniforme ya está (`uniform_variant`) y
   conserva las mismas poses: aísla el retiming, no el contenido.
3. **Criterio de salida del M0**: el voto humano. Si el lateral no gana al
   sagital en el A/B, no entra; se corrige con datos (ángulos, tiempo), no a ojo.

Lo que falta para el enganche, en orden: (a) marcar las técnicas laterales,
(b) construir uno u otro clip en la arena, (c) añadir la fila al A/B,
(d) voto humano.

## 6. Verificación

```bat
:: test propio (standalone)
godot --headless --path game -s scripts/test_clip_lateral.gd
== CLIP LATERAL OK == (75 checks)

:: suites del proyecto (11 en esta rama; el clip no entra en ninguna)
re.cmd game -Test
```

Los 75 checks cubren: tracks y `rest * R`; pose de reposo, pico, amago e
impacto (mano a la derecha, hoja arriba, cruce a +X, mano adelante, giro del
torso de 109°); arco lateral 0,75 m y recorrido 2,33 m; tobillos < 5 cm, puntas
< 7 cm, deriva < 4 cm y cadera sin desplazamiento horizontal; rigidez del brazo;
`BonePose` vs claves; retiming (5 marcas, pico en 0,55 × hesitate, impacto,
duración, monotonía, control uniforme, 4 marcas y las 44 técnicas).

## 7. Regenerar la medida de referencia

```bat
python scripts\retarget_mca.py      :: si no está el volcado local
```

El JSON de `katana_kiriharai` (94 KB) no se versiona: si se borra, se regenera
con el mod instalado. Sin él, este clip **sigue funcionando** (no lee el JSON);
solo se pierde la medida que justifica los números de §2.
