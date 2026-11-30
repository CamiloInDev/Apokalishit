# Auditoría visual objetiva de los clips densos (`visual_audit.gd`)

> **Carril BT (auditoría visual).** Los clips densos cumplen los presupuestos
> angulares contra la referencia medida (≤ 4.5° en las marcas,
> `docs/m0-clip-fit.md`) y **al ojo fallan**: los pies patinan o flotan, el
> torso va rígido y la hoja cruza el cuerpo. Este carril no corrige los clips:
> **mide lo que se ve** para que la corrección tenga números y deja una suite
> que no deja volver atrás.
>
> Herramienta: `game/scripts/visual_audit.gd` · suite
> `game/scripts/test_visual_audit.gd` · volcado
> `user://visual_audit.json`. Última pasada: 2026-11-29, rama `lane-bt`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/visual_audit.gd` | motor de medida: reproduce el `Animation` de `clip_fit.gd` en el `Skeleton3D` real y mide pies, torso, hoja y continuidad. No modifica `clip_fit.gd` ni los `clip_*.gd`. |
| `game/scripts/test_visual_audit.gd` | suite **y línea de comandos**: mide las 14 bases, imprime la tabla, escribe el JSON y **falla** con el valor medido cuando un presupuesto se incumple. |
| `docs/testing-visual.md` | este documento. |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_visual_audit.gd
```

Sin el volcado local (`re/kenshi/reference/`, ignorado por git) no hay clips
densos que auditar: imprime las bases saltadas y sale **0**, igual que
`test_clip_fit.gd`.

## 2. Qué mide cada métrica

El motor muestrea el clip a **60 Hz** con un mínimo de **60 muestras** por base
(`samples = max(61, ceil(duración × 60) + 1)`), así que `dt ≤ 1/60 s` siempre.
En cada muestra lee la **pose global de los huesos** que deja el `Animation`
reproducido, no los tracks: es lo que ve el jugador.

Convenio del rig (`blender/make_m0_mannequin.py`): suelo en `y = 0`, tobillo en
reposo a **0.10 m**, cadera a 0.95 m, cuello a 1.50 m, hoja de la katana de
**1.246 m** (`docs/anim-mesh.md` §4) colgada de `hand.R`.

### 2.1 Apoyo y deslizamiento (`feet`)

Por pie (`foot.L`, `foot.R`) y en cada muestra:

- **altura del tobillo** = `y` del origen del hueso `foot.*` − 0 (el suelo).
- **velocidad horizontal** = distancia en el plano `(x, z)` entre muestras / `dt`,
  en m/s (se informan máximo y p95).
- **contacto** = tobillo a **≤ 0.11 m**. El reposo está a 0.10 m: 1 cm de holgura
  para el balanceo del pie, sin dar por plantado un pie que se ha levantado.
- **deriva por apoyo**: para cada tramo de contacto consecutivo, distancia
  horizontal entre el primer y el último instante del tramo. Es lo que patina un
  pie que sigue en el suelo: si está plantado, la deriva es 0.
- **apoyo del clip** = fracción de muestras con **al menos un** pie en contacto.

Se informa además la **ventana** del peor apoyo (`drift_window_s`) en el JSON,
para localizar el tramo que patina.

### 2.2 Torso (`torso`)

- **inclinación** = ángulo del vector `hips → neck` contra la vertical (`+Y`):
  0° = erguido. Se dan mínimo, media y máximo.
- **velocidad angular** = ángulo entre el vector de la muestra anterior y el
  actual / `dt`, en °/s.
- **tabla**: inclinación media > 15° **y** recorrido (máx − mín) < 3°: el cuerpo
  va inclinado y no se mueve, como un tablón.
- **latigazo**: velocidad angular > 400 °/s.

### 2.3 Hoja (`blade`)

El eje de la hoja se reconstruye desde el hueso `hand.R` en la **dirección real
del arma**: el nodo `M0_Katana` (`BoneAttachment3D` de `hand.R`) da la
orientación y la longitud sale del eje largo de su AABB (1.246 m). La métrica es
la **distancia mínima segmento–segmento** entre ese eje y el eje `hips → neck`.

- **hoja libre** = distancia mínima en todo el clip (se da el instante).
- **penetración** = `max(0, 0.05 − hoja libre)`. Un valor > 0 es un fallo.

Se usa el eje del torso y no la malla porque es independiente de la ropa y del
ancho del modelo: 5 cm ya es la hoja cruzando la silueta del cuerpo.

### 2.4 Continuidad (`continuity`)

Para los 19 huesos del rig, ángulo entre la rotación global de dos muestras
consecutivas, **normalizado a 1/60 s**:

```
pop = ángulo(rot_anterior, rot_actual) × (1/60) / dt
```

`dt` puede ser menor de 1/60 s en los clips cortos (61 muestras sobre 0.43 s),
por eso se normaliza: el presupuesto está escrito **por fotograma**. Se informa
el hueso y el instante del peor pop. También se cuenta cualquier `NaN` en
posiciones o rotaciones.

### 2.5 Nota (0–100)

| medida | peso | 0 puntos cuando |
|---|---:|---|
| apoyo | 25 | apoyo 0 % |
| deriva | 30 | deriva ≥ 13 cm |
| torso | 15 | inclinación media ≥ 35° |
| hoja | 15 | hoja libre 0 cm |
| continuidad | 15 | pop > 30 °/f o NaN |

Además **cada presupuesto incumplido resta 15 puntos**: un clip con dos
defectos graves no aprueba por compensación. La nota es un resumen; lo que
manda es la lista de fallos con su número.

## 3. Umbrales y por qué

| presupuesto | umbral | por qué |
|---|---:|---|
| contacto del clip | **≥ 60 %** | más de la mitad del gesto con al menos un pie en el suelo; por debajo el clip se lee como flotar/saltar |
| deriva por apoyo | **≤ 3 cm** | 3 cm repartidos en un apoyo no se ven a la distancia de la arena; más es patinar |
| inclinación media | **≤ 15°** | una guardia neutra mide 3–9° (medido en los bloqueos: 5.3–12.2°); 15° ya es estar doblado |
| hoja libre | **≥ 5 cm** | el eje del torso es el núcleo del cuerpo; a menos de 5 cm la hoja cruza la silueta |
| pop | **0** > 30 °/1/60 s | 30° en un fotograma son 1800 °/s: por debajo se lee movimiento rápido, por encima un tirón |
| NaN | **0** | una pose no finita rompe el render y el guardado |

El latigazo de torso (> 400 °/s) y la "tabla" se **informan** como nota, no como
fallo: un golpe pesado puede tener un torso rápido legítimo; los presupuestos
del encargo no los incluyen.

## 4. Resultado medido (2026-11-29, con el volcado local)

Las 14 bases, muestreadas a 60 Hz. `apoyo` = % del clip con un pie en contacto;
`deriva` = peor apoyo de cada pie; `tobillo` = altura mín–máx; `hoja` = distancia
mínima al eje del torso; `pop` = peor salto por 1/60 s.

| base | apoyo | deriva L/R | tobillo L (m) | tobillo R (m) | inclinación media/máx | hoja libre | pop | nota |
|---|---:|---:|---|---|---|---:|---|---:|
| `chop down` | 74 % | 3.5 / **19.4** | 0.106–0.208 | 0.091–0.167 | 5.0 / 11.1 | 27.8 cm | **51.9°** `hand.L` | 10 |
| `chop left` | **32 %** | 0.0 / **17.6** | 0.109–0.213 | 0.097–0.176 | 11.5 / 17.6 | **3.6 cm** | 24.6° | 9 |
| `bigchopv2` | 89 % | **69.2 / 42.4** | 0.070–0.210 | 0.083–0.213 | 14.9 / 23.8 | 31.2 cm | 15.8° | 40 |
| `heavy downcut` | **8 %** | **4.6 / 12.0** | 0.108–0.194 | 0.106–0.242 | 11.4 / 23.3 | 31.0 cm | 16.2° | 6 |
| `downward combo` | **0 %** | 0.0 / 0.0 | 0.124–0.223 | 0.114–0.199 | 6.5 / 18.1 | 36.7 cm | 18.7° | 60 |
| `chop down static` | 61 % | 0.0 / 0.4 | 0.139–0.162 | 0.101–0.120 | 5.9 / 11.1 | 37.0 cm | **52.9°** `hand.L` | 70 |
| `heavy swing` | 76 % | **13.1 / 11.0** | 0.099–0.193 | 0.090–0.195 | **15.8** / 26.3 | 23.6 cm | 22.2° | 24 |
| `desperate attack` | 100 % | **7.3 / 7.3** | **−0.024–0.016** | **−0.008–0.081** | **74.7** / 83.3 | 44.2 cm | 16.5° | 27 |
| `blk front hi` | 100 % | 0.0 / 0.0 | 0.086 | 0.090 | 6.6 / 9.0 | 37.0 cm | 8.3° | 100 |
| `blk rear hi` | 100 % | 0.0 / 0.0 | 0.086 | 0.090 | 6.1 / 8.6 | 39.2 cm | 11.1° | 100 |
| `blk rear left` | 100 % | 0.0 / 0.0 | 0.086 | 0.090 | 7.2 / 9.0 | 34.0 cm | 11.4° | 100 |
| `blk right` | 100 % | 0.0 / 0.0 | 0.086 | 0.090 | 6.9 / 9.0 | 29.0 cm | 12.5° | 100 |
| `blk thrust` | 100 % | 0.0 / 0.0 | 0.086 | 0.090 | 12.2 / 14.3 | 33.1 cm | 10.7° | 100 |
| `block left upper` | 100 % | 0.0 / 0.0 | 0.103 | 0.103 | 5.3 / 7.3 | 14.4 cm | **35.1°** `forearm.L` | 70 |

Velocidad angular máxima del torso: entre 12 °/s (bloqueos) y 166 °/s
(`desperate attack`). **Ninguna base supera el latigazo de 400 °/s** y ninguna
sale "tabla" (la que más se acerca, `heavy swing`, con 15.8° de media, recorre
19.1°).

## 5. Qué falla hoy (20 comprobaciones, 8 de 14 bases)

**Pies que flotan o patinan** (lo más grave, y lo que el presupuesto angular no
veía):

1. `downward combo`: **0 % de apoyo**. Los tobillos no bajan de **0.114 m** en
   todo el clip (0.124–0.223 el izquierdo): el personaje va en el aire.
2. `heavy downcut`: **8 % de apoyo**, y la deriva del pie derecho es de **12 cm**
   en un apoyo de 50 ms (0.633–0.683 s).
3. `chop left`: **32 % de apoyo** y **17.6 cm** de deriva con el pie derecho
   entre 0.771 s y el final.
4. `bigchopv2`: el pie izquierdo **patina 69.2 cm** durante un apoyo de 200 ms
   (0.517–0.717 s); el derecho, 42.4 cm.
5. `chop down`: el pie derecho **se arrastra 19.4 cm** durante un apoyo de
   0.387 s a 0.967 s (el 67 % del clip). El izquierdo deriva 3.5 cm.
6. `heavy swing`: deriva **13.1 / 11.0 cm**.
7. `desperate attack`: deriva **7.3 cm** en los dos pies y, además, el tobillo
   izquierdo baja a **−0.024 m**: el pie atraviesa el suelo.

**Torso:**

8. `desperate attack`: inclinación media **74.7°** (máx 83.3°), con el cuerpo
   casi horizontal y las piernas estiradas detrás (ver la hoja de contactos).
9. `heavy swing`: **15.8°** de media, justo por encima del presupuesto.

**Hoja:**

10. `chop left`: la hoja pasa a **3.6 cm** del eje del torso (penetración
    **1.4 cm**) a mitad del barrido. Es el "cruza el cuerpo" que se ve.

**Continuidad:**

11. `chop down` y `chop down static`: **51.9°** y **52.9°** por fotograma en
    `hand.L` a los **0.03 s**: es el salto de la primera clave (bind → guardia)
    del volcado, que la reconstrucción conserva.
12. `block left upper`: **35.1°** por fotograma en `forearm.L` a 0.47 s.

Los seis bloqueos y `chop down static` en pies/torso están **limpios**: sirven
de control de que la medida no inventa defectos.

## 6. Cómo se ejecuta

```bat
:: 1. la suite (tabla + JSON + veredicto; exit 0 si todo cumple)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_visual_audit.gd
```

- Tabla en consola: `clip | apoyo | deriva | inclinación | penetración | pop |
  nota`, y debajo, por clip, **cada número medido** y cada fallo.
- JSON completo en `user://visual_audit.json`
  (Windows: `%APPDATA%\Godot\app_userdata\colombian-posta-m0\`), con los
  umbrales, las 14 medidas, la ventana de cada deriva, el hueso y el instante
  de cada pop y la nota.
- **Sin volcado**: sale 0 con la lista de bases saltadas (§1).
- La suite **no está en `scripts/game.ps1`**: la lista el coordinador. El nombre
  que tiene que añadir es `'test_visual_audit.gd'` (suite 42). Mientras no esté,
  `test_text_pack.gd` la echa en falta en su comprobación de "ninguna suite queda
  fuera de `game.ps1`" — es el guardián que ya existía, no un fallo nuevo.

### 6.1 Estado actual y forma de uso

Hoy la suite sale **roja**: **20 presupuestos** incumplidos en **8 de las 14
bases** (§5). Es intencionado: el carril de corrección la usa como lista de
trabajo (cada fallo lleva el número y el instante) y, cuando los clips estén
arreglados, la misma suite se pone verde sin tocar umbrales. **No se relajan
los presupuestos para que pase.**

## 7. Qué NO cubre

- **Estética.** Que el gesto quede bonito, contundente o legible no se mide.
- **Ropa, armadura, manos y cara.** Solo huesos; la deformación de la malla, el
  vuelo de las placas y los dedos no entran.
- **Expresividad e intención.** Un clip puede cumplir todo y ser soso, o tener
  un defecto expresivo deliberado.
- **La calidad concreta de la pose.** 15° de torso puede ser un lanzamiento o
  un error: la métrica dice el ángulo, no el motivo.
- **Colisión de la hoja con brazos, piernas o cabeza.** Solo se mide contra el
  eje cadera–cuello; una hoja que atraviesa el muslo no se detecta.
- **La planta del pie.** Se mide el tobillo, no la punta ni el talón: un pie
  con el tobillo a 0.10 m y la punta bajo el suelo no se distingue.
- **El clip retimeado por técnica.** Se audita la animación base a su duración
  nativa; cada técnica la reproduce a otro `playback_s` (`clip_fit.retimer_for`),
  que en el tiempo solo escala, no cambia la pose.
- **IK, contacto real y raíz.** La auditoría mide el defecto que ya está
  documentado (`docs/m0-clip-fit.md` §4: sin IK los pies patinan); no propone ni
  valida la solución.
- **El A/B ciego y el "se siente bien".** Eso sigue siendo `re game -Play -AB`
  y `docs/m0-ab-como-votar.md`.

## 8. Detalles de implementación que conviene saber

1. **La primera aplicación de `seek` se pierde** tras `play` + `pause` en Godot
   4.7.2 (medido): el primer muestreo leería la pose de reposo y el salto
   reposo → primer fotograma se colaría como un pop de ~50°. El motor hace dos
   `seek` de calentamiento antes del bucle.
2. **La hoja se lee del nodo del arma**, no de un eje inventado: si el `.glb`
   cambia de nombre, se busca la malla más alargada (relación ≥ 5:1) para no
   confundirla con el cuerpo (1.79 × 0.56 × 0.27).
3. **El JSON guarda la ventana de la peor deriva** y el instante del peor pop:
   sin eso, "patina 69 cm" no dice *dónde*.
4. **`NaN`**: se comprueban posiciones y rotaciones de cada hueso y muestra.

## 9. Qué falta

1. **Arreglar los 12 defectos** de §5 en el carril de clips (BS): contacto,
   IK o ancla de pie, limpieza de la primera clave, `desperate attack`.
2. **Cablear la suite** en `scripts/game.ps1` cuando el coordinador decida
   (nombre: `test_visual_audit.gd`).
3. **Añadir la planta del pie** (punta/talón) al apoyo: hoy solo el tobillo;
   haría falta un eje de pie o el hueso de la punta, que el rig no tiene.
4. **Medir la hoja contra brazos y piernas**, no solo contra el torso.
5. **Repetir la medición con el clip retimeado** por técnica si se quiere ver
   el patinaje a la velocidad real de cada una (hoy la base).
