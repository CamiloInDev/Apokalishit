# Selector de clips M0 — sagital vs lateral por técnica

> **Carril AA (animación).** La arena y el test A/B construían siempre el clip
> sagital (`bone_clip.gd`). Con el segundo clip propio ya medido
> (`clip_lateral.gd`, ver `docs/m0-clip-lateral.md`) hacía falta elegir uno u
> otro **por técnica**: este documento fija la regla, la lista exacta de
> técnicas laterales, cómo lo usan la arena y el A/B y qué queda fuera.
> Última pasada: 2026-12-01 (biblioteca de seis clips). Rama `main`.

## 0. Biblioteca de seis clips (2026-12-01)

El selector ya no reparte solo tres planos: hay **seis clips propios** y el A/B
compara, por fin, **animaciones distintas** (no el mismo clip retimeado).

| `clip` | Módulo | Técnicas | Qué lo distingue |
|---|---|---:|---|
| `sagital` | `bone_clip.gd` | 42 | bloqueos, patadas, mordiscos, `ma chudan`… |
| `descendente` | `clip_downward.gd` | 17 | `chop down` / `chop down static` |
| `lateral` | `clip_lateral.gd` | 14 | `chop left`, `cross`, `spin`, `sweep`, `fan`… |
| `pesado` | `clip_heavy.gd` | 2 | `heavy downcut`, `heavy swing`: pico al 53 %, amago atrás |
| `bigchop` | `clip_bigchop.gd` | 4 | `bigchopv2`: punta a 2.62 m en el amago |
| `combo` | `clip_combo.gd` | 3 | `downward combo`: **dos picos**, en `impact_s` e `impact2_s` |

Prioridad: **lateral → combo → bigchop → pesado → descendente → sagital**. El
orden importa: `heavy downcut v2` contiene "heavy" pero su `animation` es
`bigchopv2` (bigchop manda) y `downward combo` lleva "down" (combo manda).
`test_clip_selector.gd` contrasta las seis listas contra los dos JSON: **82 de
82** técnicas construyen con el clip y la duración medidos.

### 0.1 Modo denso (clips ajustados a la medida)

`build()` intenta primero **el clip denso** de `clip_fit.gd` para la animación
base de la técnica (**14 bases**: `chop down`, `chop left`, `bigchopv2`,
`heavy downcut`, `downward combo`, `chop down static`, `heavy swing`,
`desperate attack` y los seis bloqueos `blk front hi`, `blk rear hi`,
`blk rear left`, `blk right`, `blk thrust`, `block left upper`): 12–26 claves por
hueso muestreadas de la referencia, error **≤ 4.2° en las marcas**, cadera
0.000 m y **≤ 12° en el peor instante** de la curva. Si el volcado local no está
(`re/kenshi/reference/`, ignorado por git; máquina nueva o CI), cae sin avisar
al clip de 5–7 poses. El diccionario devuelto lleva `dense = true` y
`keys_total`; el control uniforme del A/B reparte esas mismas claves por igual
(`uniform_times`), y el idle pasa a **20 tracks** (19 huesos + cadera) para que
un clip denso no deje el cuello o el brazo izquierdo congelados al terminar.

```text
clip                   dur  claves  tope  fuente  marcas  p95   max   vs 5 poses
chop down            0.967    305    20     780    2.98  2.24  4.60   0.64 m
chop left            1.067    334    20     840    3.13  2.73  6.43   0.40 m
bigchopv2            2.833    520    26    2160    4.18  5.24  8.03   1.07 m
heavy downcut        1.633    400    20    1260    4.11  3.93  7.32   0.70 m
downward combo       1.733    400    20    1350    2.83  4.38 10.80   0.88 m
chop down static     1.300    306    20    1020    3.29  2.09  4.98   0.66 m
heavy swing          4.000    400    20    3030    2.27  5.07 10.44   0.87 m
desperate attack     1.667    294    20    1290    2.82  2.52  4.14   0.99 m
blk front hi         0.433    240    20     360    2.24  2.00  2.09   0.86 m
blk rear hi          0.500    240    20     420    2.05  2.00  2.08   0.86 m
blk rear left        0.500    240    20     420    2.27  2.00  2.36   0.83 m
blk right            0.500    240    20     420    2.37  2.01  2.45   0.69 m
blk thrust           0.567    240    20     480    2.14  2.02  2.39   0.63 m
block left upper     1.033    268    20     810    2.84  2.02  4.87   0.69 m
```

`vs 5 poses` es cuánto se desviaba el clip de 5 poses anterior en la mano: la
reconstrucción densa es la que se acerca a la medida. El tope subió **solo** en
`bigchopv2` (20 → 26): baja el peor instante de **17.4° a 8.0°** con +120 claves.
`heavy swing` ya cumple con 20 (10.4°). `chop down`/`chop left` siguen en 20.
Detalle y presupuesto en `docs/m0-clip-fit.md` §3.2.

El coste de construcción con caché fría bajó de **971.8 ms a 218-251 ms**
(14 bases, 82 builds) con las optimizaciones de `_split_times`, la caché de
pose y la cadena mundial por clave; presupuesto **315 ms**
(`docs/testing-aceptacion.md` §2.3.1).

Las bases nuevas entran **solas** por `CF.available(animation)`; no hizo falta
tocar la regla de `kind_of`. `test_clip_selector.gd` sigue en verde: **82/82**
técnicas construyen clip, con `length == playback_s`, y ninguna se queda sin
clip (16 de las 44 de `combat.json` usan una base densa; los mods entran por
`chop down static`, `chop left`, `bigchopv2` y `downward combo`).

```bat
:: suite 13 (dentro de re.cmd game -Test)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_selector.gd
== CLIP SELECTOR OK ==
```

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `game/scripts/clip_selector.gd` | `build()`, `uniform_variant()`, `rest_animation()`, `idle_animation()`: misma API que `BoneClip`, elige el clip por técnica y anota `clip` en el diccionario |
| `game/scripts/arena_model.gd` | usa el selector; el HUD anota `[sagital]` / `[lateral]` |
| `game/scripts/ab_test.gd` | usa el selector; el HUD y el CSV anotan la columna `clip` |
| `game/scripts/test_clip_selector.gd` | suite 13: regla, API, uniforme, reposo, escena y A/B |
| `docs/m0-clips.md` | este documento |

```bat
:: suite 13 (dentro de re.cmd game -Test)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_clip_selector.gd
== CLIP SELECTOR OK ==
```

No se tocaron `bone_clip.gd`, `clip_lateral.gd`, `retiming.gd`, `fighter.gd`,
`damage.gd` ni `game/data/`: el selector solo compone lo que ya existía.

## 2. Regla de selección

Se mira **`id` + `animation`** de la técnica, en minúsculas, y basta con que
aparezca una de estas palabras clave:

| clave | por qué |
|---|---|
| `chop left` | es la animación que la base de Kenshi usa para el corte lateral (yaw de 98°, `chop left` mide 0.24 m de lateral en el impacto). `Cut left` no lleva "left" en el id: se detecta por la animación |
| `cross` | cortes cruzados (`nitoryu_cross_slash`) |
| `x cut` / `x_cut` | la X de dos espadas (`nitoryu_x_cut`) |
| `kiriharai` | el barrido lateral medido en MCA Extended (`katana_kiriharai`, clase **lateral** en `workshop_katana.csv`) |
| `spin` | giro con la hoja barriendo (`nitoryu_spin`) |
| `sweep` | barridos (`nitoryu_twin_sweep`) |
| `fan` | abanico (`nitoryu_fan_sweep`) |
| `figure eight` / `figure_eight` | el 8 cruza el cuerpo dos veces (`nitoryu_figure_eight`) |

Todo lo demás va al clip **sagital**. En particular, **el prefijo `nitoryu_`
NO basta**: `nitoryu_off_hand_downward_cut` y `nitoryu_main_hand_chop` son
cortes descendentes (`chop down`) y se quedan en el sagital. Si algún día se
añade una técnica nueva, se clasifica sola por su `animation` o su `id`; no hay
que tocar código.

## 3. Lista exacta (14 de 82 técnicas)

La regla, aplicada a los JSON versionados, da exactamente estas técnicas.
`test_clip_selector.gd` la contrasta contra los datos, no contra una copia.

**Base (`game/data/combat.json`, 2 de 44):**

| id | `animation` | por qué |
|---|---|---|
| `Cut left` | `chop left` | corte lateral de la base (0.688 s, termina en el impacto) |
| `Cut left static` | `chop left` | la variante estática |

**Mods (`game/data/combat_mods.json`, 12 de 38, Nitoryu/MCA Extended):**

| id | `animation` |
|---|---|
| `nitoryu_cross_slash` | `chop left` |
| `nitoryu_off_hand_cut` | `chop left` |
| `nitoryu_off_hand_cut_static` | `chop left` |
| `nitoryu_off_hand_rising_cut` | `chop left` |
| `nitoryu_off_hand_chest_cut` | `chop left` |
| `nitoryu_main_hand_chest_cut` | `chop left` |
| `nitoryu_twin_body_cut` | `chop left` |
| `nitoryu_x_cut` | `chop down static` (la X cruza igual) |
| `nitoryu_twin_sweep` | `chop down static` |
| `nitoryu_fan_sweep` | `ma chudan` |
| `nitoryu_figure_eight` | `ma 2strike` |
| `nitoryu_spin` | `flyknee` |

## 4. Cómo se usa en la arena y en el A/B

La API imita a `BoneClip` para que el enganche sea mínimo:

```gdscript
const CS := preload("res://scripts/clip_selector.gd")

var clip := CS.build(sk, skel_path, tech)
# {anim, source, retimer, duration, valid, skeleton_path, clip}
var uni := CS.uniform_variant(clip)          # control del A/B
var idle := CS.idle_animation(sk, skel_path) # reposo
```

- **Arena** (`arena_model.gd`): cada ataque construye el clip que toca y guarda
  `clip_kind`; el HUD lo muestra como `Cut left static [lateral] | IMPACTO ...`.
- **A/B** (`ab_test.gd`): `measured` y `uniform` se construyen **del mismo
  clip** (el selector decide una vez por intento); la etiqueta A/B y el orden
  siguen siendo aleatorios e independientes. El CSV conserva sus columnas y
  añade **`clip` al final**, así que `scripts/ab_summary.py` sigue funcionando
  y ahora **desglosa el resultado por clip**. `--mods` suma las 38 técnicas de
  Nitoryu (6 laterales votables); sin el flag la cola es solo la base.
- **Reposo**: `idle_animation()` usa el clip lateral como idle **para los dos**
  porque es un superconjunto (13 tracks: los 12 del sagital + la clavícula). El
  `AnimationPlayer` no toca los tracks que la animación no trae; con un idle de
  12, al terminar un barrido la clavícula se quedaba girada. Es la única
  decisión que no es "elige uno": el reposo es el mismo en ambos clips (pose 0).

## 5. Qué cambia de un clip a otro

| | sagital (`bone_clip.gd`) | lateral (`clip_lateral.gd`) |
|---|---|---|
| tracks | 12 | 13 (añade `shoulder.R`/clavícula) |
| mano en el golpe | baja por el plano del cuerpo | **cruza el eje** (de x −0.35 a +0.41 m) |
| torso | yaw de pecho ±0.35 rad | yaw de pecho 109° entre pico e impacto |
| piernas | paso de 0.48 m | plantado, sentadilla corta |
| tiempos | `Retimer` (pico en 0.55 × hesitate) | el mismo `Retimer` |

Referencia de las poses y las medidas: `docs/m0-clip-lateral.md` §2–§3.

## 6. Límites

| límite | por qué | cuánto se nota |
|---|---|---|
| **2 laterales en la base** | solo `Cut left` y `Cut left static` usan `chop left` en `combat.json` | jugando con katanas de la base, el barrido sale poco; los otros 12 están en los mods (Nitoryu) |
| **el A/B por defecto no ve laterales** | `ab_test.gd` excluye los pares de tiempo ya uniforme y `Cut left` termina en el impacto (`hesitate = 50 %`), así que cae en ese filtro | sin `--mods` la cola es solo la base (6 técnicas, 0 laterales votables). Con `--mods` entran 6 laterales de 38: las otras 6 de Nitoryu son `chop left` y quedan fuera como pares idénticos. Cómo votar: `docs/m0-ab-protocolo.md` §4 |
| **no hay filtro “solo laterales”** | el arnés está pre-registrado y no se cambia a mitad de ronda | para una muestra grande de barridos hay que votar `--mods` con varias rondas (~1/6 de los intentos) o añadir el filtro en una pasada futura |
| **un clip por técnica, no por frame** | el clip se elige antes de atacar | una técnica no mezcla planos; si se quisiera un combo lateral→descendente haría falta encadenar dos clips |
| **sin IK y sin paso (lateral)** | decisión del M0, igual que el clip sagital | los pies se quedan plantados y la hoja no está calibrada contra el mod |
| **`clip` no va en `BoneClip.build`** | el selector lo añade al diccionario | quien llame a `BoneClip` directo y use `ClipSelector.uniform_variant()` se trata como sagital (compatible) |

## 7. Verificación

```bat
re.cmd game -Test        :: 15 suites; la 15 es test_clip_selector.gd
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game scenes/ab_test.tscn -- --auto --mods --trials=2
python scripts\ab_summary.py
```

La suite comprueba: la regla contra los dos JSON (0 mal clasificadas), las 82
técnicas construyen clip válido del tipo correcto y con la duración medida,
`build` conserva las claves de `BoneClip.build` más `clip`, el uniforme
despacha al módulo correcto (13 vs 12 tracks) y conserva las poses, el reposo
resetea la clavícula, `arena_model.tscn` ataca con el clip que dice la regla,
`--mods` mezcla las 38 de Nitoryu sin duplicar (12 laterales) y `ab_test.tscn`
escribe el CSV con la columna `clip` (el archivo que hubiera se restaura al
terminar). La comprobación de la regla se hace con los datos versionados, no
con una copia a mano. El A/B escribe `game/data/ab_results.csv` (ignorado por
git).
