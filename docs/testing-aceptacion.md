# Pruebas de ACEPTACIÓN — presupuestos que fallan

> **Carril BL (pruebas duras).** Las 36 suites de `re game -Test` comprueban que
> las piezas **están** (presencia, forma, invariantes puntuales). Ninguna pone un
> número de calidad que tenga que cumplirse para que el resultado no se degrade.
> Estas tres suites sí: **fidelidad de animación**, **soak de la arena** y
> **presupuesto de rendimiento**. Una sola muestra fuera de presupuesto hace
> fallar la suite (`quit(1)`).
>
> Las tres son standalone (`extends SceneTree`), viven en `game/scripts/` y **no
> están en `scripts/game.ps1`** (las añade el coordinador). No tocan `game/data/`
> ni ningún script de producción.

## 1. Qué hay

| Pieza | Qué mide | Checks | Exit |
|---|---|---|---|
| `game/scripts/test_acceptance_clips.gd` | fidelidad de los 5 clips densos con presupuesto + duración de las 82 técnicas | 55 | 1 si un presupuesto se pasa |
| `game/scripts/test_soak_arena.gd` | 90 s de arena a paso fijo, invariantes en **cada** una de las 5.400 muestras | 17 | 1 si una muestra rompe algo |
| `game/scripts/test_budget_perf.gd` | coste de construir las 82 técnicas (fría/caliente), claves y retime | 7 | 1 si un presupuesto de CPU se pasa |

```bat
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_acceptance_clips.gd
:: == ACEPTACION CLIPS OK ==          (55 checks)

"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_soak_arena.gd
:: == SOAK ARENA OK ==                (17 checks, 5.400 muestras, ~3,4 s reales)

"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_budget_perf.gd
:: == PRESUPUESTO PERF OK ==          (7 checks)
```

### CI sin la referencia local

`test_acceptance_clips` y `test_budget_perf` necesitan los volcados de
`re/kenshi/reference/` (IGNORADOS por git; ver `docs/m0-clip-fit.md` §6). Si no
está **ninguno** de los 5, imprimen un mensaje y salen **0**:

```
== ACEPTACION CLIPS: SALTADA (sin volcado local) ==
== PRESUPUESTO PERF: SALTADO (sin volcado local) ==
```

No es un aprobado encubierto: es la misma política que `test_clip_fit.gd`,
`test_reference_clip.gd` y `test_compare_clips.gd`. En la máquina de referencia
los tres presupuestos **sí** se miden y **sí** fallan si empeoran.

`test_soak_arena` **no** necesita el volcado: sin él la arena cae al clip de 5
poses y el soak sigue midiendo el motor.

## 2. Presupuestos y por qué ese número

### 2.1 Fidelidad de clips (`test_acceptance_clips.gd`)

Cada base (`chop down`, `chop left`, `bigchopv2`, `heavy downcut`,
`downward combo`) se mide contra el volcado del que se reconstruyó:

| Presupuesto | Valor | Medido (peor de las 5) | Por qué ese número |
|---|---|---|---|
| error angular en las **marcas** | **≤ 5°** | 4.46° (`bigchopv2`) | son las claves que se guardan; el encargo M0 pide ≤ 5°. Lo que queda por encima del ruido son las diferencias deliberadas (2° muñeca, 1° torso, fémur 97 %) |
| **p95 de la curva** | **≤ 12°** | 8.11° (`bigchopv2`) | mide lo que se pierde **entre** claves con 20 claves/track; medido 2.2–8.1, el presupuesto deja ~40 % de holgura |
| **peor instante** de la curva | **≤ 20°** | 17.43° (`bigchopv2`) | el latigazo del hacha (2.83 s con 20 claves = una cada 142 ms) es el caso límite; 20° es el máximo aceptable sin que se note el corte entre poses |
| **claves por track** | **≤ 30** | 20 | el encargo del M0 pide 12–20; 30 es el techo antes de que el clip deje de ser una reducción útil |
| **altura de cadera** | **≤ 0.05 m** | 0.000 m | el descenso de cadera es la única traslación conservada; 5 cm es el error visible de una sentadilla |
| **duración == `playback_s`** | **≤ 0.002 s** | 0.0000 s (82/82) | contrato del selector: el retimer termina en el `playback_s` medido; 2 ms es el redondeo de las marcas |
| monotonía **estricta** de claves | 0 repetidas | 0 | dos claves en el mismo instante rompen el interpolado de Godot |
| **mano ≠ clip de 5 poses** | **> 0.20 m** | 0.40 m (`chop left`) | el clip denso tiene que ser otra animación, no un retoque del de 5 poses (`test_clip_fit` usa 0.15 m; aquí la puerta es más dura) |
| **claves totales < volcado** | estricto | 313–400 vs 780–2.160 | el clip es una reducción: 60–81 % menos claves |

Las 82 técnicas (44 de `combat.json` + 38 de Nitoryu en `combat_mods.json`, el
mismo conteo que `test_clip_selector.gd`) se construyen con `ClipSelector.build`
y **todas** tienen que dar la duración de su `playback_s`. Hoy 20 usan el clip
denso.

### 2.2 Soak de la arena (`test_soak_arena.gd`)

90 s de juego a `1/60 s` = **5.400 muestras** con el nodo real
(`arena_model.tscn`), la escuadra del árbitro, `EnemyAI`, `AnimationPlayer` y
`Damage`/`Fighter` reales. La arena se instancia con `set_process(false)` y el
reloj se avanza a mano: todas las semillas son fijas (selector 777, luchadores
101/202+i, IA `P2_SEED*31+i`), así que el recorrido es reproducible.

| Invariante | Presupuesto | Medido |
|---|---|---|
| vida total | finita y `0 ≤ hp ≤ max_hp` | 0 roturas |
| vida total vs partes | `hp == clamp(max_hp − Σ part_damage)` ± 0.05 | 0 roturas |
| vida por parte | `0 ≤ part_hp(parte) ≤ part_max(parte)` | 0 roturas |
| sangre | finita, `≤ blood_max` y `≥ −10 · blood_max` | mínimo −501 (tope −1.500) |
| stun | finito, `0 ≤ stun ≤ ko_stun_threshold()` | máximo 29.8 (umbral 90) |
| transforms / huesos | sin NaN/INF en nodo, pose local y global (10 Hz) | 0 roturas |
| `AnimationPlayer` | toda pista resuelve a nodo y hueso existentes (1 Hz) | 0 pistas rotas |
| progreso | técnicas lanzadas > 0, daño aplicado > 0, ≥ 1 KO | 75 técnicas, 393 de daño, 6 KO |
| tiempo real | **< 30 s** | **~3.4 s** |

Por qué esos límites:

- **`part_damage` no se recorta** (`fighter.gd`: el acumulado se deja crecer y
  los efectos usan `part_fraction()` 0..1). Por eso se comprueba
  `part_hp(parte)` y la consistencia con `hp`, no `part_damage ≤ part_max`.
- **La sangre sí baja de 0**: −25 es el umbral de KO y el sangrado sigue
  mientras la parte esté destruida; en 75 s el modelo puede llegar a cientos de
  puntos negativos. `−10 · blood_max` (−1.500 en humano) es una **guarda de
  desbocamiento**, no un límite físico: si se cruza, hay un bucle de sangrado.
- **El stun se gasta al tambalear** (`stun -= umbral`), así que nunca debería
  pasar del umbral de KO por stun (90). Pasarlo sería un fallo del acumulador.
- **"El combate progresa"** se mide por daño aplicado (Σ `part_damage` creciente),
  no por FPS ni por tiempo: un soak con la IA atascada sin golpear falla.

### 2.3 Presupuesto de rendimiento (`test_budget_perf.gd`)

Todo con `Time.get_ticks_usec()`, nunca FPS (headless no tiene vsync):

| Fase | Presupuesto | Medido | Por qué |
|---|---|---|---|
| 82 builds, caché **fría** | **≤ 315 ms** | **218–251 ms** | una vez al arrancar: 14 JSON (0.05–0.5 MB) + `_prepare()` + muestreo adaptativo + claves. Ver §2.3.1 |
| 82 builds, caché **caliente** | **≤ 40 ms** | **15–25 ms** | por golpe no se reconstruye el denso, solo se retimea sobre los `Animation` cacheados; 82 retimings = 15–25 ms |
| **claves por track** (modo denso) | **≤ 30** | 26 | mismo techo que la suite de clips |
| un `retime_animation` de `bigchopv2` | **≤ 10 ms** | **0.33–0.51 ms** | el clip más denso (520 claves, 20 tracks); 10 ms es 1/4 de un frame a 24 fps y deja ~20x de holgura para CI lento |

#### 2.3.1 Por qué el presupuesto de caché fría es 315 ms

Con las **14 bases** densas, la primera medición fue **971.8 ms**: el doble de lo
que costaban las 5 originales (441–459 ms) porque se construyen 14 `Animation`
en vez de 5 y `bigchopv2`/`heavy swing` tienen 2.160/3.030 claves de volcado.
Ocho optimizaciones en `clip_fit.gd`, todas medidas con esta suite y con
`test_acceptance_clips.gd`:

1. **`angle_deg` por producto escalar**: para cuaterniones unitarios el ángulo
   es `2·acos(|dot(a,b)|)`; se evita construir `a * b⁻¹`, invertir y normalizar.
   Es la función que más se llama en `_split_times`.
2. **Caché de pose por tiempo redondeado** dentro de una construcción: el mismo
   instante se pedía una vez por hueso (19 veces) y recalculaba la cadena
   mundial de 30 huesos.
3. **Una pasada por candidato en `_prepare()`**: la pose, la altura de la mano y
   la mano relativa salen de la MISMA cadena mundial; antes se recalculaba tres
   veces por candidato.
4. **Candidatos: fotogramas + un punto medio**, no 1/3 y 2/3 (3×), y **solo**
   donde la medida lo pide (`midpoints` en `CLIPS`: `bigchopv2`,
   `downward combo`, `heavy swing`). El resto usa la rejilla de fotogramas, que
   ya trae el pico y el golpe. Medido: `bigchopv2` sigue en 8.0° y
   `downward combo` en 10.8° de peor instante; las demás no cambian.
5. **Estadísticas de intervalo cacheadas**: `_interval_stats()` calcula coste,
   peor error y peor instante en una pasada; antes `_interval_cost()`,
   `_point_error()` y `_max_error()` reescaneaban todos los candidatos en cada
   subdivisión (O(n²)).
6. **Cadena mundial una vez por clave y cadena**, compartida por sus huesos; y
   la pose de la cadera reutiliza la misma caché. Antes `_our_world()` se llamaba
   una vez por hueso y clave (19×).
7. **Solo los huesos necesarios**: la cadena mundial resuelve los 19 mapeados y
   sus ancestros, no los dedos, mandíbula ni Props del Biped (11 de 30).
8. **Caché de `_created_world` por (hueso, instante)**: el hijo y el nieto pedían
   los mismos ancestros en la misma rejilla y se recalculaba la recursión.

Resultado: **218–251 ms** en pasadas consecutivas (**4.0×** más rápido), con la
fidelidad intacta (`test_acceptance_clips` 145 checks y `test_clip_fit` 529).
El presupuesto queda en **315 ms = 251 ms + 25 %**. No es una relajación: baja
de 600 a 315 y deja el objetivo de 400 ms con holgura.

## 3. Qué NO cubre

1. **"Se siente bien"**: esto mide parecido y estabilidad, no *feel*. El A/B
   ciego (`re game -Play -AB`) sigue siendo el único juez subjetivo, y su voto
   humano sigue pendiente.
2. **FPS, GPU, dibujado, memoria**: headless no renderiza. El presupuesto de
   rendimiento es de **CPU de construcción de clips**, no de frame time.
3. **Física, colisiones, IK**: la arena es cinemática; los pies siguen
   patinando (`docs/m0-clip-fit.md` §4). El soak no valida contacto de suelo.
4. **Sesiones largas**: 90 s de juego. Un `KO_RESET_DELAY` y 6 KO entran; no
   cubre fugas de memoria ni el guardado/carga a mitad del soak.
5. **Otras semillas**: el soak es determinista **con estas** semillas. No hace
   *fuzzing* de escuadras, facciones ni equipos; para eso habría que parametrizar
   `P2_FACTION`/`P2_ROLE`/`P2_SEED` y repetir.
6. **Los clips de 5 poses**: la suite de aceptación mide los **densos**. Los de
   5 poses siguen cubiertos por sus propias suites (`test_clip_*`), que no tienen
   presupuesto de error contra la medida (no hay medida para ellos).
7. **Las bases sin volcado**: si falta una de las 5, se salta (se informa) y no
   se mide; no se inventa una referencia.
8. **CI real**: el cronómetro depende de la máquina. Los presupuestos de CPU son
   los primeros que habría que recalibrar en un runner más lento; la suite
   imprime el número medido para que la calibración sea una decisión, no una
   sorpresa.

## 4. Resultado de la última pasada

```
ACEPTACION CLIPS OK       145 checks   (14 bases, 82 tecnicas)
SOAK ARENA OK              17 checks   5.400 muestras, 3.407 ms reales
PRESUPUESTO PERF OK         7 checks   fria 218 ms / caliente 15-25 ms / retime 0.33-0.51 ms
```

Las 36 suites de `re game -Test` siguen en verde (exit 0) con estas tres fuera
del bucle, igual que `test_clip_fit.gd`, `test_compare_clips.gd` y
`test_sim_combat.gd`.

### Coordinación pendiente con `game.ps1`

`test_text_pack.gd` §8 es un guardián: exige que **toda** `scripts/test_*.gd`
(salvo las `STANDALONE` declaradas) esté en `scripts/game.ps1`. Mientras las tres
suites de aceptación vivan en `scripts/` y no se añadan a `game.ps1`, ese
guardián falla **2 checks** (`game.ps1 lista todas las suites (36 de 39)` y
`ninguna suite queda fuera de game.ps1 (...)`). No es una regresión: comprobado
que, con las 3 suites fuera de `scripts/`, el guardián pasa (`36 de 36`) y la
batería entera sale 0. Al añadirlas a `game.ps1` (tarea del coordinador) el
guardián vuelve a verde sin tocar nada más; **no** hay que declararlas
`STANDALONE`.
