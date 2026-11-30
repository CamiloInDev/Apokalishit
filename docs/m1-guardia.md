# M1 — pose de guardia / reposo con arma (carril CG)

> **Qué cierra.** El reposo del rig deja la katana colgando: `grip_rotation_deg
> = -140` con la mano a 0,88 m apunta la hoja **50° abajo-adelante** y la punta
> queda a **1,4 cm del suelo** (`docs/m1-armadura-visible.md` §5.1 y §10.9). En
> las capturas se lee como si el personaje arrastrara un palo. Este carril
> añade `game/scripts/guard_pose.gd` (`GuardPose`): una pose de **guardia con
> el arma adelante y arriba** y el clip de reposo que la reproduce en bucle. Se
> instala en la **arena**, la **plaza** y el **campamento**; sin arma se sigue
> usando el reposo de siempre (`ClipSelector.idle_animation`). No se copia nada
> del juego de origen: solo se usan la geometría medida del rig y la empuñadura
> del catálogo propio.

## 1. Qué se ve

Los siete maniquíes de la hoja, con la armadura de la demo y una malla de arma
cada uno, en la guardia:

![siete armas](m1-guardia/guardia_7_armas.png)

Perfil de la katana: la hoja va adelante y arriba, la mano al pecho, el codo
flexionado y un pie delante del otro.

![perfil](m1-guardia/guardia_perfil.png)

Primer plano del torso y la empuñadura:

![primer plano](m1-guardia/guardia_close.png)

La hoja **no cruza el torso** (pasa 13,8 cm por fuera de la caja del pecho) y
**ninguna punta toca el suelo**. El vértice más bajo de cada arma montada está
entre 1,01 y 1,15 m sobre el suelo (la katana: 1,149 m, que es el pomo, no la
punta).

## 2. La pose, con números

Un solo frame, sobre el rig de 20 huesos, con la convención de `bone_pose.gd`
(pitch + = adelante; yaw + = el torso gira a su derecha; `rest * R`).

| Hueso | Pitch (rad) | Yaw (rad) |
|---|---:|---:|
| `spine` | -0,05 | 0,08 |
| `chest` | -0,07 | 0,20 |
| `upperarm.R` | 0,40 | -0,12 |
| `forearm.R` | 1,00 | — |
| `hand.R` | 0,20 | — |
| `upperarm.L` | 0,18 | — |
| `forearm.L` | 0,30 | — |
| `hand.L` | 0,05 | — |
| `thigh.L` / `shin.L` / `foot.L` | 0,35 / -0,35 / 0,0 | — |
| `thigh.R` / `shin.R` / `foot.R` | -0,35 / 0,35 / 0,0 | — |
| `hips` | — (baja 0,026 m) | — |

Medido sobre el maniquí con la katana de 1,246 m (`weapon_meshes.json`):

| Medida | Valor | Dónde se mide |
|---|---:|---|
| Mano derecha (altura) | **1,100 m** | origen de `hand.R` |
| Mano derecha (adelante) | z **-0,261 m** | delante del torso (-Z) |
| Agarre (palma) | (-0,293, 1,094, -0,326) | centro del mango |
| Dirección de la hoja | (-0,134, **+0,571**, -0,810) | +Y = a la punta |
| Ángulo de la hoja | **34,8° sobre la horizontal** | `asin(dir.y)` |
| Punta | (-0,440, **1,722**, -1,217) | 1,22 m por delante |
| Holgura al torso | **0,138 m** fuera de la caja | muestra cada 1,5 cm de hoja |
| Cadera | 0,924 m | 0,95 - 0,026 |
| Tobillos L / R | 0,100 / 0,100 m | origen de `foot.L/R` |
| Plantas (suela) | **+0,004 m** | punta y talón, planas |
| Paso L / R (z) | -0,147 / +0,147 m | separación 0,295 m |

La sentadilla es **simétrica** (0,35 rad en los dos muslos): al doblar las dos
rodillas por igual los dos tobillos bajan lo mismo y se plantan con un solo
descenso de cadera (con la tibia vertical, el fémur inclinado 0,35 rad acorta
la pierna 0,43 × (1 - cos 0,35) = **0,0261 m**; el tobillo de reposo ya está a
0,10 m). No hay IK: los pies quedan planos por `FOOT = -(THIGH + SHIN)` y no
derivan.

### Las 7 mallas

La pose no depende del arma: mueve los huesos y la malla cuelga de `hand.R`
(`weapon_visual.gd`). Lo único que cambia por malla es `grip_rotation_deg` y el
largo, así que la punta y el ángulo cambian con el arma:

| Malla | Largo (m) | Ángulo | Punta (y) | Vértice más bajo |
|---|---:|---:|---:|---:|
| `katana` | 1,246 | 35,2° | 1,729 | 1,149 |
| `espada_recta` | 1,078 | 40,2° | 1,735 | 1,027 |
| `palo` | 0,760 | 85,2° | 1,767 | 1,008 |
| `machete_peinilla` | 0,640 | 40,2° | 1,462 | 1,038 |
| `maza` | 0,600 | 65,2° | 1,557 | 1,006 |
| `cuchillo` | 0,298 | 15,2° | 1,158 | 1,069 |
| `navaja` | 0,220 | 15,2° | 1,137 | 1,072 |

Las dos armas cortas (`cuchillo`, `navaja`) salen a 15° porque su
`grip_rotation_deg` es -160° (20° más que la katana); siguen por encima de la
horizontal y con la punta a más de 1,1 m. El mínimo duro (≥ 25°) se exige a la
**katana**, que es la malla larga de referencia.

## 3. El clip de reposo

`GuardPose.idle_animation(sk, skel_path, armed)` devuelve una `Animation`:

- **20 tracks**: los 19 huesos de `ClipSelector._complete_rest` + la posición de
  `hips`. Se parte del reposo completo y se sustituyen las claves de los huesos
  posados, así que al volver de un clip denso (20 huesos) no queda ninguno
  congelado con la última pose.
- **Bucle de 2,0 s**, interpolación lineal, primera y última clave idénticas
  (costura medida: 0,00000). En la mitad del bucle hay un vaivén de respiración
  de diseño: pecho +0,014 rad, cadera -0,004 m. DISEÑO, no dato medido.
- La marca `meta("guard_pose", true)` distingue la guardia del reposo base (lo
  usa `sync_idle`).

Muestreando el bucle con un `AnimationPlayer` real en la suite (0, 25, 50, 75 y
100 %): la punta no baja de **1,72 m**, el ángulo no baja de **34,8°**, la mano
sigue a **1,100 m** y los tobillos no se mueven más de **3,9 mm** (el vaivén de
la cadera).

## 4. Cómo se integra

Una sola puerta para los tres escenarios:

```gdscript
# una vez, al montar el maniqui
GuardPose.install_idle(ap, sk, skel_path, fighter)   # elige guardia o reposo
# cada frame (barato: solo reconstruye si cambia "armado")
GuardPose.sync_idle(ap, sk, skel_path, fighter)
# al volver al reposo / al arrancar el paso
GuardPose.play_idle(ap)
GuardPose.play_walk(ap)
```

- **Arena** (`arena_model.gd`): P1 y cada miembro de la escuadra instalan el
  idle después de equipar el arma; `_sync_weapons()` llama a `sync_idle` en el
  tick. Todas las vuelta a `idle` pasan por `GuardPose.play_idle`, y el paso por
  `GuardPose.play_walk`.
- **Plaza** (`plaza.gd`): el maniquí de P1 lleva **su arma del roster** con
  `WeaponVisual` (antes iba siempre desarmado aunque tuviera katana) y el idle
  sale de `install_idle`; `_process` sincroniza arma e idle.
- **Campamento** (`camp.gd`): cada maniquí del roster lleva su arma (y oculta la
  katana integrada del `.glb`); `_sync_roster_look()` en el tick cambia el idle
  al equipar/desequipar.
- **Sin arma** (`is_armed` falso: puños, `unarmed`, Fighter nulo): se devuelve
  `ClipSelector.idle_animation`, exactamente el reposo anterior.

### Transiciones

`BLEND_S = 0,15 s`, dentro de la ventana pedida (0,10-0,20). Godot mezcla desde
la pose que esté sonando, así que la misma llamada sirve para:

- **paso → reposo** y **reposo → paso** (`walk_cycle.gd`);
- **ataque → reposo** (los clips acaban en el reposo viejo y la guardia entra
  mezclada durante 0,15 s).

`walk_cycle.gd` ya instala sus mezclas `idle ↔ walk` (0,12 / 0,15); la guardia
no las cambia.

## 5. Cómo se cambia

Todo vive en `game/scripts/guard_pose.gd`:

1. `PITCH` / `YAW` por hueso (radianes) y `HIPS_DROP_M` (metros).
2. `BREATH_PITCH` / `BREATH_HIPS_M` para el vaivén y `LOOP_S` para el largo.
3. `BLEND_S` para la mezcla de entrada/salida.

Después de tocar la pose, **regenerar la caché de `class_name`** y correr la
suite; los números de arriba son los que comprueba:

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --editor --path game --quit
```

Si se añade una malla de arma nueva (`weapon_meshes.json`), no hay que tocar la
pose: la suite recorre las mallas del JSON y comprueba que ninguna punta toca el
suelo.

## 6. Verificación

```bat
:: la suite del carril (83 checks)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_guard_pose.gd

:: toda la batería
re.cmd game -Test

:: la arena 600 frames sin ventana (sin errores)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game --quit-after 600 scenes/arena_model.tscn

:: las hojas de este doc (abre ventana: sin render no hay imagen)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --path game -s scripts/render_guard_pose.gd
```

**Nombre de la suite para `scripts/game.ps1`: `test_guard_pose.gd`** (no se
edita aquí).

`test_guard_pose.gd` (83 checks):

| Bloque | Qué comprueba |
|---|---|
| 1. módulo | brazo, dos piernas completas, pie adelantado/atrás, `FOOT = -(THIGH+SHIN)`, torso girado, cadera baja, mezcla 0,10-0,20, bucle largo |
| 2. pose base | mano 0,95-1,15 m y adelante, hoja ≥ 25° y +Y, punta ≥ 1,1 m y adelante, sin atravesar el torso (≥ 5 cm), cadera, tobillos 0,09 ± 0,02, plantas planas y sobre el suelo, paso y separación |
| 3. mallas | las 7 de `weapon_meshes.json`: agarre al pecho y punta sobre el suelo; la katana ≥ 1,1 m |
| 4. clip | marca de guardia, 20 tracks, bucle lineal, 2,0 s, costura 0, pecho/mano/cadera animados |
| 5. bucle | 5 muestras con el AnimationPlayer: punta, ángulo, mano, tobillos y pose final == inicial |
| 6. integración | `is_armed` (katana/puños/nulo), `install_idle`, `sync_idle` sin cambios, al desequipar, al equipar, `play_idle` |
| 7. arena | la vuelta del ataque **acaba** en la guardia (se espera la mezcla), anclaje hijo del esqueleto y la malla por el holder, anclaje 0,304 m lejos del reposo y siguiendo a `hand.R` (deriva 0,0000 m), pose pura de la guardia (punta ≥ 1,1 m), escuadra con guardia, paso instalado, `play_walk`/`play_idle`, ida y vuelta al desequipar |
| 8. plaza / campamento | arrancan sin arma con el idle anterior; equipan y usan la guardia; desequipan y vuelven |

## 7. Qué es medido y qué es diseño

| Cosa | Estado | Evidencia |
|---|---|---|
| Geometría del rig (huesos, rests, 0,95 m de cadera, 0,10 de tobillo) | **medido** | `blender/make_m0_mannequin.py`; suite §2 |
| Empuñadura y largo de cada malla (`grip_rotation_deg`, `grip_offset`) | **medido** | `game/data/weapon_meshes.json` |
| Ángulos de la pose, paso, cadera y respiración | **diseño** | este carril; no hay clip de reposo en el volcado |
| Que la hoja quede adelante y arriba, sin cruzar el torso | **medido en la práctica** | suite §2 (holgura 0,138 m) y hojas de este doc |
| Que ningún arma toque el suelo | **medido** | suite §3 y render (vértice más bajo ≥ 1,00 m) |
| Transición 0,15 s | **diseño en ventana pedida** | `BLEND_S`; mezclas de `walk_cycle.gd` intactas |

## 8. Límites

1. **Una mano.** El rig solo tiene dedos en la derecha; no hay guardia a dos
   manos. La izquierda va relajada al costado.
2. **Sin funda ni desenvainar.** El arma aparece montada en la mano
   (`weapon_visual.gd`); no hay clip de envainar/desenvainar ni transición de
   "arma guardada".
3. **Sin IK.** Los pies se plantan por construcción (sentadilla simétrica y
   `FOOT = -(THIGH+SHIN)`), pero no se resuelve terreno irregular ni apoyo en
   pendiente. El paso de `walk_cycle.gd` sí tiene su propio IK de 2 huesos.
4. **No es un clip medido de Kenshi.** El volcado de referencia solo trae
   ataques y bloqueos; la pose es diseño sobre la geometría medida del rig.
5. **La respiración es del torso, no del arma.** Al ser el arma hija de `hand.R`
   el vaivén llega a la hoja, pero no hay animación de muñeca independiente.
6. **Armas cortas.** `cuchillo` y `navaja` quedan a 15° sobre la horizontal
   (su empuñadura está girada 20° respecto a la katana). No tocan el suelo; el
   mínimo de 25° solo se exige a la katana.
7. **La pose no cambia el combate.** Los `clip_*.gd`, `clip_fit.gd`,
   `clip_selector.gd` y el `uniform_variant` del A/B no se tocan: la guardia es
   solo el reposo.
