# M0 — ciclo de caminar propio (carril BX)

> Estado: **conectado y testeado** (suite `test_walk_cycle.gd`, **138 checks**;
> `test_auto_combat` y el resto de la batería siguen en verde).
> Implementación: `game/scripts/walk_cycle.gd` (nuevo) y
> `game/scripts/walk_clip.gd` (envoltorio de compatibilidad).
> Última pasada: 2026-11-29, rama `lane-bx`.

## 0. Lo primero: no hay clip de caminar medido

Kenshi guarda **564 animaciones** y el volcado de este proyecto solo mide las de
**katana** (ataques y bloqueos): no hay **ninguna** de locomoción
(`docs/referencia-kenshi.md`, `docs/anim-mods.md`). Por tanto:

| pieza | origen |
|---|---|
| fémur 0.43 m, tibia 0.42 m (pierna 0.85 m) | **MEDIDO** (`blender/make_m0_mannequin.py` + `.glb`, comprobado en la suite) |
| tobillo en reposo a 0.10 m, cadera a 0.95 m | **MEDIDO** (rig) |
| suela: puntera/talón a −0.096 m del tobillo | **MEDIDO** (`clip_fit.SOLE_*`, malla del `.glb`) |
| zancada, cadencia, altura de paso, braceo, apoyo, inclinación, mezclas | **DISEÑO** (marcado en el código) |
| el ciclo entero | **DISEÑO**, no es una animación de Kenshi |

No se copia ningún asset ni animación de Kenshi: la referencia se estudia, no se
reutiliza (regla dura 1 del proyecto).

## 1. Cómo se mueve el cuerpo (y por qué no patina)

El clip es **in-place**: una vuelta = un ciclo = **dos pasos**, y el cuerpo no
avanza dentro del esqueleto. Quien avanza es el `Node3D` de la arena. Para que
el pie de apoyo quede **clavado en el mundo**, dentro del esqueleto el tobillo
de apoyo retrocede exactamente a la velocidad del cuerpo:

```
CYCLE_M = 2 × STEP_M                (un ciclo = dos pasos)
fase   += delta × speed / CYCLE_M   (vueltas)
pie    : de +paso/2 a −paso/2 durante el apoyo, LINEAL
mundo  = tobillo + (0, 0, −CYCLE_M × fase_desde_el_apoyo)
```

Como la raíz avanza `CYCLE_M` por ciclo y la fase avanza `speed / CYCLE_M`
vueltas por segundo, el pie se queda en el mismo punto del suelo. **La zancada
manda**: si la velocidad sube, el ciclo dura menos (misma zancada); no hay un
clip por velocidad ni `speed_scale`.

La pierna se resuelve con **IK analítico de 2 huesos** (misma idea que
`clip_fit._solve_leg`: plano de flexión fijado con un `pole` al frente) en cada
clave. El pie va **plano** con la base de reposo (sin rodadura de talón/punta).
La cadera baja en el contacto lo justo para que la pierna de apoyo llegue con el
tobillo a 0.10 m:

```
hips_y(contacto) = 0.10 + sqrt(LEG² − (paso/2)²)   →  0.875 m  (0.95 − 7.5 cm)
bob              = hips_y − 0.9123 m                (simétrico, 2 por ciclo)
```

Durante el vuelo el pie sube con un arco de medio seno (altura de paso) y va de
atrás a delante con un *smoothstep*. Brazos en **contrafase** con la pierna del
mismo lado, torso con una inclinación mínima y cadera con un balanceo lateral
pequeño hacia el apoyo.

## 2. Dos cadencias, la misma lógica

`walk_cycle.PROFILES` tiene dos perfiles con las **mismas fórmulas** y
constantes de diseño distintas. `profile_for_speed()` elige `run` a partir de
**2.4 m/s** (umbral de diseño: el FCS no trae locomoción).

| constante | andar (`walk`) | correr (`run`) |
|---|---:|---:|
| paso `step_m` | 0.70 m | 1.05 m |
| ciclo `cycle_m` | 1.40 m | 2.10 m |
| fracción de apoyo | 50 % (sin vuelo) | 40 % (**10 % de vuelo por paso**) |
| altura de paso `lift_m` | 0.09 m | 0.17 m |
| braceo (hombro) | 0.32 rad | 0.62 rad |
| codo | 0.18 rad (+0.75 el del arma) | 0.75 rad (+0.45 el del arma) |
| inclinación del torso | 0.05 rad | 0.14 rad |
| balanceo lateral de cadera | 0.018 m | 0.010 m |
| tope de cadera | 0.95 m (pierna recta) | 0.92 m (rodilla algo flexionada) |
| velocidad de referencia | 1.45 m/s | 3.60 m/s |
| cadencia a esa velocidad | 1.04 ciclos/s (2.07 pasos/s) | 1.71 ciclos/s (3.43 pasos/s) |

En el juego se usa hoy `walk`: la velocidad de acercamiento de P1 es **1.6 m/s**
→ **1.14 ciclos/s (2.29 pasos/s)**. La retirada (1.9 m/s) usa el mismo clip a
**1.36 ciclos/s**; al subir la zancada no patina, solo acelera el ciclo.

**El brazo del arma**: la mano derecha lleva la katana del maniquí. En el primer
render la hoja **arrastraba por el suelo** (el brazo colgaba con el filo de
1.25 m); por eso el codo derecho va más doblado y el hombro algo levantado
(`weapon_elbow` / `weapon_lift`). En las hojas se ve la hoja en carry, sin tocar
el suelo.

## 3. Cableado (sin tocar la arena)

- `walk_cycle.gd` construye el `Animation` (12 tracks: 11 rotaciones + la
  posición de la cadera; **41 claves** por track, una cada 8.8° de fase;
  **ningún** `TYPE_SCALE_3D`, para no pisar el desmembramiento de
  `limb_visual.gd`).
- `walk_clip.gd` queda como **envoltorio**: misma API que ya usaban
  `arena_model.gd` y `test_auto_combat.gd` (`build`, `phase_advance`,
  `pose_at`, `foot_forward`, `hips_bob`, constantes del perfil de andar) y
  delega en `walk_cycle.gd`. Así la arena no se toca (regla del carril).
- `player_controller.gd` (carril BX) decide **cuándo** se anda y con qué
  **cadencia**: expone `walk_speed()`, `walk_stride()`, `walk_cadence_hz()`
  (= velocidad / zancada), `walk_cycle_s()` y `walk_phase_advance(delta)`; al
  pararse (mantener, atacar, aturdido, KO) pone velocidad y cadencia a cero.
  La arena aplica **la misma** `phase_advance` sobre su `p1_walk_phase`, así que
  las dos fases coinciden (la suite lo comprueba frame a frame).
- **Transición sin pop**: `build()` deja instalados los tiempos de mezcla
  `idle↔walk` (0.12 s al arrancar, 0.15 s al parar) en el `AnimationPlayer` del
  esqueleto. Medido: arrancar **1.5 °/frame** con mezcla frente a **23.8** sin
  ella; parar **8.6** frente a **23.4** (presupuesto 30 °/frame).
- Al pararse, la fase **se congela** (no vuelve a 0): al reanudar el paso sigue
  por donde iba, sin salto.

## 4. Cómo se mide el patinaje (y el resto)

La suite `game/scripts/test_walk_cycle.gd` reproduce el clip en el `Skeleton3D`
real a 120 Hz y mide lo que ve el jugador:

1. **Deriva del pie de apoyo**: para cada muestra en apoyo se calcula la
   posición **en el mundo** del tobillo sumando el avance de la raíz
   (`−CYCLE_M × fase_desde_el_apoyo` en Z) y se toma la distancia máxima al
   primer punto del apoyo. Un pie plantado no se mueve; patinar = deriva.
2. **Altura del pie libre**: mínimo de la **suela** (puntera y talón, con la
   malla del pie) sobre el suelo durante el vuelo.
3. **Apoyo**: fracción de muestras con al menos un tobillo a ≤ 0.11 m.
4. **Bucle**: primer y último keyframe de cada track (rotación < 1° y posición
   < 1 mm) y la pose global del esqueleto en fase 0 y 1.
5. **Continuidad**: peor salto de rotación por 1/60 s (pops).
6. **Contrafase**: a 1/4 de ciclo el pie izquierdo va delante y la mano
   izquierda detrás; a 3/4, al revés.
7. **Sin escala**: ningún track `TYPE_SCALE_3D`.
8. **Cadencia**: `fase_avance(1 s) == velocidad / zancada`, un ciclo recorre
   `CYCLE_M` (error ≤ 3 cm por paso) y la cadencia anda/corre sale de la misma
   fórmula.
9. **Arena**: `PlayerController` pide andar al acercarse, la arena reproduce
   `walk`, la fase avanza a la cadencia medida, al pararse vuelve a `idle` y la
   fase se congela.

### Números medidos (2026-11-29, `lane-bx`)

| medida | andar | correr | presupuesto |
|---|---:|---:|---|
| deriva del pie de apoyo (mundo) | **0.1 mm** | **0.3 mm** | ≤ 3 cm |
| apoyo (al menos un pie) | **100 %** | **85 %** (15 % vuelo) | ≥ 95 % / ≥ 70 % |
| pie libre (suela) | **0.094 m** | **0.174 m** | 0.08–0.20 m |
| tobillo en contacto | 0.100–0.109 m | 0.099–0.107 m | 0.09–0.115 m |
| suelo: mín. de la suela | **0.0038 m** | **0.0028 m** | ≥ −0.01 m |
| bucle (keyframes) | **0.000°** | **0.000°** | < 1° |
| bucle (esqueleto) | **0.000°** | **0.000°** | < 1° |
| pop máximo | **1.9 °/frame** | **3.0 °/frame** | ≤ 30 °/frame |
| torso (máx.) | 2.3° | 6.6° | ≤ 15° |
| recorrido de la mano | 0.31 m | 0.48 m | — |
| cadencia a la velocidad del juego | 1.143 ciclos/s | 1.714 ciclos/s (3.6 m/s) | — |

El **error de zancada** en un ciclo simulado a 1.6 m/s es **1.3 cm** (la fase se
redondea al frame; tope 3 cm). La fase vuelve a 0.99 tras el ciclo (bucle).

## 5. Límites (lo que NO hace)

| queda | por qué |
|---|---|
| **sin IK de punta ni talón** | el pie va plano todo el ciclo: no hay rodadura talón→punta ni flexión del tobillo |
| **sin terreno irregular** | el tobillo se planta a 0.10 m del suelo; una pendiente o un escalón no se corrigen |
| **sin giros resueltos** | la zancada es recta; si la arena gira al objetivo, el pie de apoyo pivota (no se mide la curva) |
| **correr de “compás”** | el apoyo de `run` va casi recto (con tope de cadera 0.92 m); no es biomecánica de carrera medida, es diseño |
| **solo P1** | la escuadra se sigue deslizando sin clip (`docs/m2-ia.md` §9.5) |
| **sin`run` en la arena** | el juego no tiene orden de esprint: `profile_for_speed` ya lo elige, pero la arena instala solo el clip `walk` |
| **el clip es de 1 s nominal** | se reproduce por fase (`seek`), no por `speed_scale`; la cadencia la fija la fase |
| **brazo del arma encogido** | el codo derecho va más doblado que el izquierdo para que la katana no arrastre; es una decisión estética, no medida |

## 6. Verificación

```bat
:: suite del ciclo (138 checks)
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_walk_cycle.gd

:: compatibilidad con el controlador (99 checks; el paso ya es el nuevo)
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_auto_combat.gd

:: hojas para MIRAR (ventana real, no --headless)
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --path game --resolution 720x720 -s scripts/render_walk_sheet.gd
:: -> user://walk_sheets/walk.png y run.png
```

La herramienta nueva es **`render_walk_sheet.gd`** (no es suite): 8 instantes del
ciclo por cadencia, cámara 3/4 lateral, sin mezcla.

> **Para `scripts/game.ps1`** (no se edita desde este carril): añadir
> `'test_walk_cycle.gd'` a la lista de suites. Hasta entonces `test_text_pack`
> avisa de que hay una suite fuera de la lista (2 checks en rojo, ya conocidos).

Suites tocadas: **ninguna**. `test_auto_combat` pasa porque `walk_clip.gd`
conserva su API y porque el perfil de andar mantiene las invariantes que ya
medía (zancada = paso, pierna de apoyo recta, dos bobs simétricos, contrafase,
bucle). `test_clip_visual`, `test_visual_audit` y `test_soak_arena` no cambian
(no se tocó ningún `clip_*.gd`, `clip_fit.gd` ni `clip_selector.gd`).
