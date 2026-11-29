# Referencia Kenshi — esqueletos, keyframes y poses de katana

> **Carril E (referencia).** Esto es una medición. Los `.skeleton` y los volcados
> viven solo en local (`re/kenshi/reference/`, ignorado por git) y **no entran al
> juego**: al juego solo llegan números (constantes y docs propios).
> Última pasada: 2026-11-29. Fuente: copia local de Kenshi (Steam), build 1.0.65.

## 1. Qué se ha medido

| Cosa | Cifra |
|---|---|
| `.skeleton` recorridos | **365** (264 en `[Serializer_v1.80]`, 100 en `[Serializer_v1.10]`, 1 vacío) |
| Animaciones con tracks | **564** en 30 esqueletos |
| Keyframes leídos | **997.406** |
| Tracks no monótonos | **0** |
| Duraciones que no cuadran con `anim_all.csv` | **0** de 555 (tolerancia 1e-3) |
| Esqueleto humano (`male_skeleton`) | 30 huesos, **174 animaciones**, 209.460 keyframes |
| Esqueleto femenino (`female_skeleton`) | 30 huesos, **166 animaciones**, 246.600 keyframes |
| Animaciones de katana volcadas a JSON | **14** (14.640 keyframes) |

Los volcados que se miden aquí son los que usa el M0: `chop left`, `chop down`,
`chop down static`, `downward combo`, `bigchopv2`, `desperate attack`,
`heavy downcut`, `heavy swing` y los 6 bloqueos (`block left upper`, `blk right`,
`blk rear left`, `blk thrust`, `blk front hi`, `blk rear hi`).

Las animaciones de katana son **idénticas en duración** en `male_skeleton` y
`female_skeleton` (solo difieren 4 de las 166 comunes, y ninguna es de katana).

## 2. Formato y método

### 2.1 Chunks (OgreSkeletonFileFormat.h, little-endian)

| id | chunk | contenido |
|---|---|---|
| `0x1000` | SKELETON_HEADER | versión en texto hasta `\n`; **sin campo length** |
| `0x1010` | BLENDMODE | `uint16` |
| `0x2000` | BONE | nombre hasta `\n` + `uint16` handle + `vec3` posición + `quat` (x,y,z,w) [+ `vec3` escala] |
| `0x3000` | BONE_PARENT | `uint16` hijo + `uint16` padre |
| `0x4000` | ANIMATION | nombre hasta `\n` + `float` duración (s) + hijos |
| `0x4010` | ANIMATION_BASEINFO | nombre de la animación base (ninguna de Kenshi lo usa) |
| `0x4100` | TRACK | `uint16` índice de hueso + keyframes |
| `0x4110` | KEYFRAME | `float` tiempo + `quat` + `vec3` traslación [+ `vec3` escala] |
| `0x5000` | ANIMATION_LINK | otro `.skeleton` + `float` escala |

El layout del KEYFRAME se deduce de su longitud: payload 20 = solo rotación,
32 = rotación + traslación, 44 = + escala. Así se leen igual los ficheros v1.10
y v1.80.

### 2.2 Tres trampas del formato (verificadas, no son suposiciones)

1. **El `length` del BONE no cuenta el nombre.** En `male_skeleton` los dos
   primeros huesos declaran 36 (`6 + 30`) aunque el primero se llame `Bip01`
   (6 bytes) y el segundo `Bip01 Pelvis` (13). El avance real es
   `id + length + nombre + 30`, así que el parser avanza por estructura y
   comprueba que lo siguiente sea un chunk conocido. Con `length` se desalinea
   en el segundo hueso.
2. **Los cuaterniones van en orden (x, y, z, w)**, no (w, x, y, z). Se ve en el
   pie en rest: `(-0.068, -0.009, 0.003, 0.998)` es un giro pequeño (w al final);
   leído como wxyz sería un giro de 172°.
3. **Los keyframes son DELTAS sobre el bind pose**, no transforms locales
   absolutos:

   ```
   rot_local(t) = rot_bind * rot_keyframe(t)
   pos_local(t) = pos_bind + pos_keyframe(t)
   ```

   En `chop left` solo llevan traslación la raíz (hasta 7.6 u), los dos props del
   arma (6.5 y 1.1 u) y `Spine` (≤ 2 cm); los otros 27 huesos son ceros (ruido
   menor que 1e-3 u).

   Evidencia: tomando la rotación del keyframe como absoluta el esqueleto se
   pliega (cabeza por debajo de la pelvis, pies a la altura de la cadera). Con
   `bind * key` y sin sumar la traslación, las puntas de los pies quedan a
   0.10–0.13 m del suelo; sumándola caen en `y = 0.00–0.02 m`. Ese es el criterio
   que usa el test.

### 2.3 Unidades

Kenshi trabaja en unidades propias. La estatura medida (punta del pie → coronilla)
es **19.64 u**. Se adopta **1 u ≈ 0.1 m** (estatura 1.96 m) porque cuadra con el
resto del cuerpo: pie 2.01 u = 0.20 m, cabeza 2.17 u = 0.22 m, antebrazo 3.24 u =
0.32 m, muslo 4.39 u = 0.44 m. No es un valor leído del juego: es una calibración
declarada. Todos los ángulos son independientes de ella.

### 2.4 Convenio de signo (el mismo de `bone_clip.gd`)

Ángulo **positivo = el hueso va hacia adelante** del personaje. Para un brazo
colgando que sube adelante, positivo; para el torso (que apunta hacia arriba) que
se inclina adelante, **negativo**. El plano sagital es `(adelante = +Z,
arriba = +Y)`; en el rest los pies apuntan a `+Z`.

El codo y la rodilla se miden como **giro del segmento hijo respecto al padre**
(`flex()` en `scripts/ogre_measure.py`). Calcularlo restando ángulos medidos
desde `+Y` daba el signo cambiado en cuanto la pierna pasaba de la vertical: una
rodilla flexionada 61° salía como `+61` en vez de `-61`.

## 3. Mapa de archivos

### En la instalación (solo lectura)

```
<Kenshi>/data/character/meshes/male_skeleton/male_skeleton.skeleton    174 anims
<Kenshi>/data/character/meshes/female_skeleton/female_skeleton.skeleton 166 anims
<Kenshi>/data/animal/meshes/*.skeleton                                  resto (v1.10)
<Kenshi>/data/items/armour/meshes/Drifter2_pants_Light Armour.skeleton  118 enlaces
<Kenshi>/data/items/weapons/mesh/katana0X[_bare|_sheath].mesh           mallas de arma
```

### En el repo

| Ruta | Qué |
|---|---|
| `scripts/ogre_keyframes.py` | parser de chunks + keyframes, inventario CSV y volcado JSON |
| `scripts/ogre_measure.py` | medidas de rest, poses en amago/impacto y comparación con el clip propio |
| `scripts/test_ogre_keyframes.py` | autochequeo (163 checks) |
| `scripts/ogre_skeleton.py` | parser viejo (solo duraciones); se conserva para el inventario histórico |
| `re/kenshi/dumps/anim_keyframes.csv` | inventario nuevo: `path, animation, duration_s, tracks, keyframes, first_s, last_s, duration_delta, monotonic, base_info` |
| `re/kenshi/dumps/anim_all.csv` | inventario viejo, usado como contraste |
| `re/kenshi/reference/*.json` | **14 animaciones + `index.json` + `medidas.json`** (ignorado por git) |

Cada JSON de animación lleva: versión del fichero, duración, los 30 huesos con
`parent`, `position` y `rotation_xyzw` del bind, y por hueso la lista de keyframes
`[tiempo_s, [qx,qy,qz,qw], [x,y,z]]`.

### Sobre las animaciones enlazadas

- `0x4010 BASEINFO`: soportado; **ninguna** animación de Kenshi lo usa.
- `0x5000 ANIMATION_LINK`: solo `Drifter2_pants_Light Armour.skeleton` declara
  enlaces (**118**), todos a ficheros `..._chop left.skeleton` que **no existen**
  en disco (son restos de la pipeline de autoría). El parser los lee y
  `linked_skeletons()` los resolvería si existieran; en el juego real esas
  animaciones heredan del esqueleto del personaje.
- `goat_fur.skeleton` tiene 5 animaciones con **0 tracks** (idle1/2/3, run, walk):
  se listan con `tracks=0` en vez de descartarlas.

## 4. Medidas de rest (bind pose)

| medida | unidades Kenshi | ~metros |
|---|---|---|
| estatura (punta pie → coronilla) | 19.639 | 1.964 |
| torso pelvis → cuello | 6.167 | 0.617 |
| spine (pelvis → spine2) | 3.172 | 0.317 |
| cuello (neck → head) | 1.394 | 0.139 |
| cabeza (head → headnub) | 2.165 | 0.216 |
| clavícula | 1.650 | 0.165 |
| brazo (hombro → codo) | 2.849 | 0.285 |
| antebrazo (codo → muñeca) | 3.244 | 0.324 |
| muslo (cadera → rodilla) | 4.394 | 0.439 |
| pantorrilla (rodilla → tobillo) | 4.608 | 0.461 |
| pie (tobillo → punta) | 2.008 | 0.201 |
| cadera → suelo | 9.923 | 0.992 |

| proporción | valor |
|---|---|
| pierna / estatura | 0.458 |
| brazo / estatura | 0.310 |
| torso / estatura | 0.314 |
| muslo / pierna | 0.488 |
| pantorrilla / pierna | 0.512 |
| brazo (hombro-codo) / brazo total | 0.468 |
| antebrazo (codo-muñeca) / brazo total | 0.532 |
| cabeza / estatura | 0.110 |

Comparado con nuestro maniquí (`blender/make_m0_mannequin.py`: 1.78 m, muslo
0.43, pantorrilla 0.42, brazo 0.27, antebrazo 0.23): las proporciones de pierna
son casi iguales (0.50 vs 0.46 de la estatura), pero **nuestro antebrazo es
proporcionalmente más corto** (0.53 del brazo en Kenshi vs 0.46).

## 5. Poses de katana: amago e impacto

Instante de cada marca: `t_anim = valor_de_combat_timings × anim_speed_mult`.
Fracción = `t_anim / duración`. Ángulos en grados, positivo = adelante.

| técnica | anim | amago % | impacto % | torso A | torso I | hombro R A | hombro R I | codo R A | codo R I | muñeca R A | muñeca R I |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Cut left | chop left | 50 | 100 | -22.5 | -22.4 | -48.2 | -8.1 | 9.9 | 10.7 | 113.4 | 64.3 |
| Downward combo | downward combo | 40 | 53 | -8.4 | -10.9 | 81.2 | 19.3 | 114.0 | 72.5 | -83.3 | 160.8 |
| Downward cut | chop down | 60 | 77 | -19.7 | -22.2 | -3.8 | 0.8 | 79.2 | 76.6 | 131.4 | 129.7 |
| Downward cut static | chop down static | 20 | 77 | -11.4 | -23.0 | 127.4 | 24.6 | 103.6 | 34.6 | -75.6 | 124.9 |
| heavy downcut | heavy downcut | 20 | 76 | 0.0 | -20.9 | -29.1 | 13.5 | -37.4 | 9.8 | 74.4 | 78.6 |
| heavy downcut v2 | bigchopv2 | 20 | 45 | 6.1 | -22.2 | -35.7 | 8.3 | -72.2 | 6.9 | 17.7 | 86.6 |
| ground attack L/R | desperate attack | 0 | 2 | -87.2 | -84.7 | 41.5 | 39.0 | 34.7 | 41.9 | -172.6 | -169.7 |

Piernas y pies en el impacto:

| técnica | muslo R I | rodilla R I | muslo L I | rodilla L I | paso punta (u) | paso tobillo (u) | anchura (u) | punta más alta (u) |
|---|---|---|---|---|---|---|---|---|
| Cut left | 47.0 | -60.6 | 10.5 | -56.6 | -6.11 | -5.58 | 2.90 | 0.25 |
| Downward combo | 53.1 | -49.3 | 45.0 | -83.2 | -5.50 | -4.76 | 2.58 | 0.36 |
| Downward cut | 49.1 | -50.7 | 19.3 | -73.6 | -6.46 | -6.03 | 3.10 | 0.01 |
| Downward cut static | 46.6 | -52.5 | 11.9 | -63.6 | -6.42 | -5.99 | 2.22 | 0.17 |
| heavy downcut | 57.5 | -42.0 | 9.8 | -19.9 | -8.48 | -6.96 | 2.50 | 0.50 |
| heavy downcut v2 | 58.0 | -48.1 | -10.8 | -1.9 | -9.23 | -7.54 | 2.40 | 0.34 |

(paso negativo = el pie izquierdo queda detrás del derecho; anchura = separación
lateral entre tobillos; ambos en unidades, ×0.1 para metros.)

Dos hechos que cambian la lectura del clip:

- **El pico del amago no cae en el `hesitate point`.** La mano más alta llega al
  **36 %** en `chop down`, **30 %** en `bigchopv2`, **26 %** en `chop down static`
  y **70 %** en `chop left`; el `hesitate` del FCS está en 60 %, 20 %, 20 % y
  50 % respectivamente. Es decir: en los cortes descendentes el arma ya está
  bajando cuando el dato marca "hesitate".
- **Hay desplazamiento de raíz horneado**: la pelvis avanza 0.73 m en `chop left`,
  0.59 m en `chop down`, 1.63 m en `heavy downcut` y 2.32 m en `bigchopv2`. Y la
  cadera **baja** 0.10–0.15 m respecto al bind durante el gesto.

## 6. Comparación con nuestro clip (`game/scripts/bone_clip.gd`)

Cómo se compara (sin trampa): `Retimer` estira los tramos para que la pose
`raised` caiga en `hesitate_s` y `struck` en `impact_s`, así que ambas cosas se
miran **en el mismo instante normalizado**. Nuestro clip se evalúa con su cadena
2D sagital (mismos huesos, sin IK); la muñeca se compara relativa al hombro,
en metros.

| articulación | Kenshi amago | nuestro `raised` | Δ | Kenshi impacto | nuestro `struck` | Δ |
|---|---|---|---|---|---|---|
| **Cut left** hombro | -48.2 | -117.5 | **+69.3** | -8.1 | 71.6 | -79.7 |
| codo | 9.9 | 51.6 | -41.7 | 10.7 | 8.6 | +2.1 |
| muñeca | 113.4 | 65.9 | +47.5 | 64.3 | -20.1 | +84.4 |
| torso | -22.5 | +12.0 | **-34.5** | -22.4 | -16.0 | -6.4 |
| muslo R | 55.1 | 5.7 | +49.4 | 47.0 | 17.2 | +29.8 |
| rodilla R | -58.2 | -20.1 | -38.1 | -60.6 | -10.3 | **-50.3** |
| muñeca rel. hombro (m) | (-0.41, -0.45) | (-0.45, +0.03) | 0.48 m de altura | (-0.03, -0.37, +0.24 lat) | (+0.48, -0.12) | 0.52 m de adelanto |

| articulación | Kenshi amago | nuestro `raised` | Δ | Kenshi impacto | nuestro `struck` | Δ |
|---|---|---|---|---|---|---|
| **Downward cut** hombro | -3.8 | -117.5 | +113.7 | 0.8 | 71.6 | -70.8 |
| codo | 79.2 | 51.6 | +27.6 | 76.6 | 8.6 | **+68.0** |
| muñeca | 131.4 | 65.9 | +65.5 | 129.7 | -20.1 | +149.8 |
| torso | -19.7 | +12.0 | -31.7 | -22.2 | -16.0 | -6.2 |
| muslo R | 50.3 | 5.7 | +44.6 | 49.1 | 17.2 | +31.9 |
| rodilla R | -46.5 | -20.1 | -26.4 | -50.7 | -10.3 | -40.4 |
| muñeca rel. hombro (m) | (+0.26, -0.31) | (-0.45, +0.03) | | (+0.28, -0.31) | (+0.48, -0.12) | |

| articulación | Kenshi amago | nuestro `raised` | Δ | Kenshi impacto | nuestro `struck` | Δ |
|---|---|---|---|---|---|---|
| **heavy downcut v2** hombro | -35.7 | -117.5 | +81.8 | 8.3 | 71.6 | -63.3 |
| codo | -72.2 | 51.6 | -123.8 | 6.9 | 8.6 | -1.7 |
| muñeca | 17.7 | 65.9 | -48.2 | 86.6 | -20.1 | +106.7 |
| torso | +6.1 | +12.0 | -5.9 | -22.2 | -16.0 | -6.2 |
| muslo R | 40.2 | 5.7 | +34.5 | 58.0 | 17.2 | +40.8 |
| rodilla R | -46.1 | -20.1 | -26.0 | -48.1 | -10.3 | -37.8 |

Nuestro clip completo (las 4 poses de origen, en grados y metros):

| pose | hombro | codo | muñeca | torso | muslo R | rodilla R | muslo L | rodilla L | muñeca rel. hombro (adelante, arriba) | paso |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 rest | -20.1 | 28.6 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | (-0.06, -0.48) | 0.00 |
| 1 raised | -117.5 | 51.6 | 65.9 | +12.0 | +5.7 | -20.1 | +5.7 | -20.1 | (-0.45, +0.03) | 0.00 |
| 2 struck | 71.6 | 8.6 | -20.1 | -16.0 | +17.2 | -10.3 | -11.5 | -2.9 | (+0.48, -0.12) | 0.37 |
| 3 rest | -20.1 | 28.6 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | (-0.06, -0.48) | 0.00 |

(El clip propio se comprobó con su propia geometría: con esas poses los tobillos
quedan a 0.10–0.12 m, o sea los pies a ~1–2 cm del suelo, como dice `MEMORIA`.)

## 7. Las tres diferencias más grandes

1. **El amago está donde no toca y en el plano equivocado.** Nuestro `raised`
   sube el brazo a -117° (casi vertical atrás) y deja la muñeca **0.48 m por
   encima** de donde la deja Kenshi en `Cut left` (-48°, muñeca 0.45 m *por
   debajo* del hombro). Además `chop left` es un corte **lateral**: la mano cruza
   0.24 m a la izquierda en el impacto (azimut 98°), y nuestro clip solo se mueve
   en el plano sagital. Δ hombro 69°, Δ codo 42°.
2. **El torso cabecea al revés.** Kenshi mantiene una inclinación adelante
   constante (torso -22.4° en el impacto y -22.5° ya en el amago); nuestro clip
   se echa **atrás +12°** en el amago y solo llega a -16° en el impacto. Δ 34.5°
   en el amago: es la diferencia de pose más grande de todas.
3. **La postura es demasiado erguida y el paso corto.** Kenshi ataca con las
   rodillas flexionadas 47–61°, la cadera 0.10–0.15 m más baja que el bind y los
   pies separados 0.56 m (tobillos) / 0.61 m (puntas). Nuestro clip va con la
   rodilla a -10° (casi recta), la cadera a 0.95 m fija y 0.37 m de paso:
   Δ rodilla 50°, Δ paso 0.19–0.24 m. Nuestro `struck` además deja la muñeca
   0.52 m más adelante y 0.25 m más alta que el impacto medido.

(Extra, no es pose pero afecta al feel: Kenshi avanza la raíz 0.6–0.7 m en un
corte normal. Nuestro clip no tiene track de posición.)

## 8. Tres recomendaciones concretas para la siguiente pasada

Todas son números que pueden entrar en `bone_clip.gd` (carril A) tal cual; el
«cómo» es suyo. Las tres se validan con `re game -Test` y el A/B.

1. **Tiempo — adelantar el pico del amago.** El pico real está al 26–36 % de la
   animación en los cortes descendentes, no en el `hesitate` (20–60 %). Añadir
   una marca intermedia: `SRC_MARKS = [0.0, 0.55·h, 0.40, 0.65, 1.0]` con la
   pose `raised` en la primera y una pose intermedia (brazo bajando) en la de
   0.40, o mover `raised` de 0.40 a ~0.30. Efecto buscado: el arma llega arriba
   antes y empieza a caer antes del impacto; hoy el golpe sale "sin recorrido".
2. **Pose del amago — bajar el brazo y abrir el plano.** `SHOULDER` de -2.05 a
   **-0.80 rad**, `ELBOW` de 0.90 a **0.17 rad**, `WRIST` de 1.15 a **~0.60**
   (con eso la muñeca queda a -0.35 m atrás y -0.36 m abajo del hombro, frente a
   -0.41/-0.45 medidos). Y añadir **giro de torso** (yaw de `chest`, ±0.35 rad:
   -0.35 en el amago, +0.35 en el impacto) para que el corte cruce a la
   izquierda, como el azimut de 98° de `chop left`; el clip actual no tiene ese
   eje y por eso el golpe se lee "de frente".
3. **Postura — bajar la cadera y doblar la rodilla delantera.** Añadir al
   impacto: cadera -0.15 m (track de posición de `root`/`hips`), `THIGH_R`
   0.30 → **0.85 rad**, `SHIN_R` -0.18 → **-1.05 rad**, `THIGH_L` -0.20 →
   **+0.15 rad**, `SHIN_L` -0.05 → **-0.95 rad**. Con la cadena 2D de nuestro rig
   eso da pies plantados (tobillos a 0.08–0.10 m) y un paso de 0.48 m (medido:
   0.56 m de tobillo). Y en el amago, `SPINE`/`CHEST` de +0.14/+0.07 a
   **-0.20/-0.10 rad** para que el torso no se eche atrás.

## 9. Cómo regenerar

```bat
:: 1. dumps de datos (si no estan): ver docs/kenshi-datos.md
python scripts\kenshi_extract.py "%K%\data\gamedata.base" re\kenshi\dumps
python scripts\kenshi_extract.py "%K%\data\rebirth.mod" re\kenshi\dumps\mods\rebirth
python scripts\ogre_skeleton.py  "%K%\data" re\kenshi\dumps\anim_all.csv
python scripts\kenshi_combat.py

:: 2. inventario con keyframes (564 animaciones, 997k keyframes)
python scripts\ogre_keyframes.py "%K%\data" re\kenshi\dumps\anim_keyframes.csv

:: 3. volcado de las animaciones de katana a JSON local (ignorado por git)
python scripts\ogre_keyframes.py "%K%\data\character\meshes\male_skeleton" ^
    re\kenshi\reference --skeleton male_skeleton.skeleton ^
    --dump "chop left" --dump "chop down" --dump "chop down static" ^
    --dump "downward combo" --dump "bigchopv2" --dump "desperate attack" ^
    --dump "heavy downcut" --dump "heavy swing" --dump "block left upper" ^
    --dump "blk right" --dump "blk rear left" --dump "blk thrust" ^
    --dump "blk front hi" --dump "blk rear hi"

:: 4. medidas + comparacion con el clip propio
python scripts\ogre_measure.py ^
    "%K%\data\character\meshes\male_skeleton\male_skeleton.skeleton" ^
    re\kenshi\dumps\combat_timings.csv re\kenshi\reference\medidas.json --tables
```

(`%K%` = carpeta de Kenshi. `--tables` imprime las tablas de este documento.)

## 10. Test

```bat
python scripts\test_ogre_keyframes.py
== OGRE KEYFRAMES OK == (163 checks)
```

Comprueba: parser sobre ficheros sintéticos v1.80, v1.10, keyframes de 32 y 44
bytes y de solo rotación; fichero vacío; el esqueleto real (30 huesos, 174
animaciones, `chop left` con 30 tracks / 840 keyframes y 1.0667 s); monotonía y
que el último keyframe caiga en la duración; cuaterniones unitarios; los 14 JSON
de `reference/` contra el `.skeleton`; y las medidas (estatura, proporciones,
pies en el suelo, el corte descendente baja la mano). Sin Kenshi instalado los
bloques externos se saltan y sigue saliendo 0 (`KENSHI_DIR` apunta a otra ruta).

## 11. Mallas de katana (opcional, no hecho)

Están en `data\items\weapons\mesh\`, en `[MeshSerializer_v1.8]` (la versión del
`.mesh` no coincide con la del `.skeleton`):

| familia | ficheros | qué es |
|---|---|---|
| katanaS / 04 / 05 / 06 / 07 | `katana##.mesh` (+ `04F`, `04R`) | arma en la mano |
| `*_bare.mesh` | `katana##_bare.mesh` | hoja desenvainada |
| `*_sheath.mesh` | `katana##_sheath.mesh` | vaina |
| decorativas | `data\meshes\katana0X.mesh`, `buildings\...\katana0X.mesh` | props/estanterías |

Para observarlas en Blender (nunca para el juego):

1. `OgreMeshUpgrader` (herramientas de OGRE) convierte `v1.8` a una versión que
   entiende el importador, y luego el addon **blender2ogre** (`io_scene_ogre`)
   las abre directamente; o
2. `assimp export katana05_bare.mesh katana05_bare.obj` (Assimp lee OGRE) y se
   importa el `.obj`;
3. el `.mesh` referencia materiales `.material` de Kenshi: sin ellos se ve gris.

No se convirtió ninguna: no hacía falta para las medidas de huesos y el encargo
la marcaba como opcional.

## 12. Límites

- Solo se han volcado las **14** animaciones de katana del M0. El inventario
  cubre las 564, pero no hay JSON de todas (serían ~120 MB en `reference/`).
- El `reference/` no se versiona: si se borra, se regenera con el comando de §9.
- La calibración de unidades (0.1 m/u) es una decisión, no un dato del juego; los
  ángulos y las proporciones no dependen de ella.
- El `hesitate point` del FCS no coincide con el pico visual del amago (§5). Se
  reportan los dos: el instante medido y el pico real.
- La comparación con nuestro clip es **sagital**. Nuestro clip no tiene eje
  lateral ni track de raíz, así que las componentes laterales y el avance se
  citan como diferencia, no como delta calculado.
- No se ha tocado `game/`, ni `MEMORIA.md`, ni `CLAUDE.md`, ni `docs/agentes.md`.
