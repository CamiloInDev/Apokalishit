# Nitoryu — 38 técnicas de mod jugables hoy (M0)

> Generado por `scripts/export_combat_mods.py` a partir del volcado del mod
> (`re/kenshi/dumps/mods_workshop/3812165089/`, ignorado por git) y validado por
> `scripts/validate_combat_mods.py`. Consumo en Godot:
> `game/data/combat_mods.json` + `game/scripts/test_combat_mods.gd` (suite 9).
> Última actualización: 2026-11-29.

## 1. Qué son

38 `COMBAT_TECHNIQUE` del mod del workshop `3812165089` que **no traen animación
propia**: apuntan a 8 animaciones de la **base ya medida**, así que sus tiempos
salen con la misma fórmula que `combat.json` y se pueden usar sin esperar a que
se midan las animaciones nuevas de los mods.

| | |
|---|---|
| Técnicas | **38** (todas `attack`, ninguna `block`) |
| Animaciones de origen | 8 de la base: `chop left`, `chop down`, `chop down static`, `downward combo`, `bigchopv2`, `flyknee`, `ma chudan`, `ma 2strike` |
| Combos | 20 de 1 golpe, 18 de 2 golpes |
| `playback_s` | 0.688 s … 2.576 s |
| `power` | 70..100 (el segundo valor puede bajar a 50) |
| `chance` | 0.8, 1.0, 3.0, 4.0 (pesos, no probabilidad) |
| Arma | **asumida `katanas`** (ver §5) |

No se copia nada del mod ni de Kenshi: solo nombres, ids, tiempos y pesos. El
juego sigue sin usar mallas, texturas ni código de ninguno de los dos.

## 2. Cómo se regenera

```bat
python scripts\export_combat_mods.py     :: dump -> game/data/combat_mods.json
python scripts\validate_combat_mods.py   :: esquema, rangos, convivencia con combat.json
re.cmd game -Test                        :: 9 suites (la 9ª es test_combat_mods.gd)
```

Fórmula (idéntica a `scripts/export_combat_json.py`):

```
playback_s = duracion_animacion / anim_speed_mult
fraccion   = valor                si num_frames <= 1
           = valor / num_frames   si num_frames  > 1
tiempo_s   = fraccion * playback_s
```

Qué campo del FCS produce cada fase:

| fase en `combat.json` | campo del FCS | significado |
|---|---|---|
| `phases.hesitate_s` | `float.anim hesitate point` | amago: punto de compromiso (antes se puede renunciar) |
| `phases.impact_s` | `float.anim stop frame 1` | primer impacto |
| `phases.impact2_s` | `float.anim stop frame 2` | segundo impacto (solo si `combo_hits >= 2`) |
| `phases.clash_s` | `float.anim blocked frame 1` | golpe contra el arma si el rival bloquea |
| `phases.cancel_after_s` | `float.acceptable end time` | ventana de cancelación de la cola |
| `playback_s` | `duracion / float.anim speed mult` | fin del clip (fin de la recuperación) |
| `combo_hits` | `long.num techniques` | golpes que dispara |
| `power` | `long.power 1/2` | reparto de daño entre los dos golpes |
| `chance` | `float.chance` | peso del sorteo del selector |
| `distance` / `distance_static` | `float.attack distance` / `... min vs static` | alcance; `-999`/`99` = solo estático |
| `directions` | `long.attack direction 1/2` | código de dirección del FCS (sin mapear, ver §5) |
| `weapons` | `bool.katanas`… | categoría de arma (**el FCS de este mod la deja vacía**, ver §5) |
| `events` | `ref.events` | referencia de sonido + porcentaje (ver §5) |

Las duraciones base salen de `re/kenshi/dumps/anim_all.csv`
(`male_skeleton`); además el exportador lleva la copia medida embebida
(`BASE_DURATIONS`) para poder trabajar sin el volcado completo y avisa si
discrepan más de 0.01 s.

## 3. Las 8 animaciones de la base

| animación | dur (s) | usada por |
|---|---:|---|
| `chop left` | 1.067 | 7 técnicas |
| `chop down` | 0.967 | 2 |
| `chop down static` | 1.300 | 15 |
| `downward combo` | 1.733 | 2 |
| `bigchopv2` | 2.833 | 3 |
| `flyknee` | 2.667 | 3 |
| `ma chudan` | 1.600 | 4 |
| `ma 2strike` | 1.900 | 2 |

`playback = dur / speed`, y el speed del mod mueve cada técnica en una franja
amplia: `three cuts` corre a 0.75 y `off-hand cut` a 1.55. De ahí que dos
técnicas con la misma animación tengan `playback` distinto (1.733 vs 0.688).

## 4. Las 38 con sus tiempos

`amago` = `hesitate_s`, `impacto` = `impact_s`, `fin` = `cancel_after_s`
(`acceptable end time`). Todo en segundos. `power` = `power 1/2`.

| técnica | `id` | animación | playback | amago | impacto | fin | combo | power | chance |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| Nitoryu X cut | `nitoryu_x_cut` | chop down static | 1.182 | 0.473 | 0.532 | 1.123 | 2 | 80/80 | 0.8 |
| Nitoryu advancing three | `nitoryu_advancing_three` | flyknee | 2.319 | 0.464 | 1.113 | 1.971 | 2 | 80/90 | 0.8 |
| Nitoryu beat and cut | `nitoryu_beat_and_cut` | ma chudan | 1.333 | 0.800 | 0.960 | 1.267 | 1 | 100/100 | 1.0 |
| Nitoryu big chop | `nitoryu_big_chop` | bigchopv2 | 2.179 | 0.436 | 1.003 | 1.853 | 1 | 100/100 | 1.0 |
| Nitoryu big chop 2 | `nitoryu_big_chop_2` | bigchopv2 | 2.179 | 0.436 | 1.046 | 1.853 | 2 | 70/70 | 1.0 |
| Nitoryu cross slash | `nitoryu_cross_slash` | chop left | 0.688 | 0.344 | 0.688 | 0.654 | 2 | 70/70 | 0.8 |
| Nitoryu dash slash | `nitoryu_dash_slash` | flyknee | 1.778 | 0.356 | 1.316 | 1.511 | 2 | 90/90 | 3.0 |
| Nitoryu double chop | `nitoryu_double_chop` | chop down static | 1.300 | 0.780 | 0.871 | 1.235 | 1 | 100/100 | 1.0 |
| Nitoryu dual cut | `nitoryu_dual_cut` | ma chudan | 1.333 | 0.800 | 0.960 | 1.267 | 1 | 100/100 | 1.0 |
| Nitoryu fan sweep | `nitoryu_fan_sweep` | ma chudan | 1.333 | 0.800 | 0.933 | 1.267 | 2 | 70/70 | 0.8 |
| Nitoryu figure eight | `nitoryu_figure_eight` | ma 2strike | 1.583 | 0.633 | 0.792 | 1.504 | 2 | 70/70 | 0.8 |
| Nitoryu head wrap | `nitoryu_head_wrap` | ma 2strike | 1.583 | 0.633 | 0.792 | 1.504 | 2 | 75/80 | 0.8 |
| Nitoryu leg cut | `nitoryu_leg_cut` | chop down static | 1.000 | 0.600 | 0.660 | 0.950 | 1 | 100/100 | 1.0 |
| Nitoryu main-hand backhand | `nitoryu_main_hand_backhand` | chop down static | 1.000 | 0.500 | 0.660 | 0.950 | 1 | 100/50 | 1.0 |
| Nitoryu main-hand chest cut | `nitoryu_main_hand_chest_cut` | chop left | 0.970 | 0.485 | 0.970 | 0.921 | 1 | 100/50 | 1.0 |
| Nitoryu main-hand chop | `nitoryu_main_hand_chop` | chop down static | 1.000 | 0.500 | 0.660 | 0.950 | 1 | 100/50 | 1.0 |
| Nitoryu main-hand level cut | `nitoryu_main_hand_level_cut` | chop down static | 1.000 | 0.500 | 0.660 | 0.950 | 1 | 100/50 | 1.0 |
| Nitoryu off-hand backhand | `nitoryu_off_hand_backhand` | chop down static | 1.000 | 0.500 | 0.660 | 0.950 | 1 | 100/50 | 1.0 |
| Nitoryu off-hand belly cut | `nitoryu_off_hand_belly_cut` | chop down static | 1.000 | 0.500 | 0.660 | 0.950 | 1 | 100/50 | 1.0 |
| Nitoryu off-hand chest cut | `nitoryu_off_hand_chest_cut` | chop left | 0.970 | 0.485 | 0.970 | 0.921 | 1 | 100/50 | 1.0 |
| Nitoryu off-hand combo | `nitoryu_off_hand_combo` | downward combo | 1.444 | 0.578 | 0.762 | 1.372 | 2 | 80/60 | 0.8 |
| Nitoryu off-hand cut | `nitoryu_off_hand_cut` | chop left | 0.688 | 0.344 | 0.688 | 0.654 | 1 | 100/50 | 1.0 |
| Nitoryu off-hand cut static | `nitoryu_off_hand_cut_static` | chop left | 0.736 | 0.368 | 0.736 | 0.699 | 1 | 80/100 | 1.0 |
| Nitoryu off-hand downward cut | `nitoryu_off_hand_downward_cut` | chop down | 0.863 | 0.518 | 0.665 | 0.820 | 1 | 100/100 | 1.0 |
| Nitoryu off-hand downward cut static | `nitoryu_off_hand_downward_cut_static` | chop down static | 1.083 | 0.217 | 0.834 | 1.029 | 1 | 100/100 | 1.0 |
| Nitoryu off-hand high cut | `nitoryu_off_hand_high_cut` | chop down static | 1.000 | 0.500 | 0.660 | 0.950 | 1 | 100/50 | 1.0 |
| Nitoryu off-hand rising cut | `nitoryu_off_hand_rising_cut` | chop left | 0.970 | 0.485 | 0.970 | 0.921 | 1 | 100/50 | 1.0 |
| Nitoryu off-hand shoulder cut | `nitoryu_off_hand_shoulder_cut` | chop down static | 1.000 | 0.500 | 0.660 | 0.950 | 1 | 100/50 | 1.0 |
| Nitoryu one-two | `nitoryu_one_two` | chop down static | 1.300 | 0.520 | 0.585 | 1.235 | 2 | 70/80 | 0.8 |
| Nitoryu our rengeki | `nitoryu_our_rengeki` | bigchopv2 | 2.576 | 0.515 | 1.005 | 2.189 | 2 | 70/80 | 0.8 |
| Nitoryu spin | `nitoryu_spin` | flyknee | 2.319 | 0.464 | 0.835 | 1.971 | 2 | 80/90 | 4.0 |
| Nitoryu step cut | `nitoryu_step_cut` | ma chudan | 2.041 | 0.816 | 1.000 | 1.939 | 1 | 80/60 | 1.0 |
| Nitoryu three cuts | `nitoryu_three_cuts` | chop down static | 1.733 | 0.693 | 0.659 | 1.647 | 2 | 70/70 | 0.8 |
| Nitoryu twin body cut | `nitoryu_twin_body_cut` | chop left | 0.970 | 0.485 | 0.698 | 0.921 | 2 | 70/70 | 1.0 |
| Nitoryu twin overhead | `nitoryu_twin_overhead` | chop down | 0.863 | 0.518 | 0.665 | 0.820 | 2 | 70/70 | 0.8 |
| Nitoryu twin shear | `nitoryu_twin_shear` | chop down static | 1.083 | 0.650 | 0.715 | 1.029 | 2 | 70/70 | 0.8 |
| Nitoryu twin sweep | `nitoryu_twin_sweep` | chop down static | 1.083 | 0.650 | 0.715 | 1.029 | 2 | 70/70 | 0.8 |
| Nitoryu two step | `nitoryu_two_step` | downward combo | 1.444 | 0.578 | 0.722 | 1.372 | 2 | 70/80 | 0.8 |

## 5. Cómo usarlas en el selector (sin romper el filtro por arma)

`combat_mods.json` es una **lista con el mismo esquema** que `combat.json`, así
que `CombatData`, `AttackTimeline` y `TechniqueSelector` la consumen sin cambios
(un campo de más no molesta a nadie):

```gdscript
var base := CombatData.load_all()                                  # 44
var mods := CombatData.load_all("res://data/combat_mods.json")     # 38
var todas := base + mods                                           # 82
var sel := TechniqueSelector.new(todas, 1234)
sel.pick("katanas", 0.0, 60.0)
```

Lo que hay que respetar:

1. **El filtro por arma sigue mandando.** `TechniqueSelector.candidates()` exige
   que `weapons` contenga el arma pedida. Las 38 del mod no traen categoría en el
   FCS (`bool.katanas`… todos a 0), así que el exportador les pone
   `weapons: ["katanas"]` **y lo declara en `derived`**. Si mañana se empuña otra
   arma, se cambia el arma asumida en el exportador (`FALLBACK_WEAPON`) y se
   regenera: no se toca el selector ni el JSON a mano.
2. **`weapons` nunca puede quedar vacío.** Con `weapons: []` la técnica no saldría
   nunca para un arma concreta y las 38 quedarían invisibles; por eso el
   exportador nunca lo escribe vacío: si el FCS no marca ninguna, pone el arma
   asumida (`FALLBACK_WEAPON`) y lo declara en `derived`.
3. **Ids disjuntos.** Los ids son `slug(nombre)` con prefijo del mod
   (`nitoryu_…`), y el validador comprueba que no choquen con los 44 de la base:
   los dos ficheros pueden convivir en el mismo selector sin pisarse.
4. **`kind`**: las 38 son `attack`; no hay bloqueos nuevos.
5. **`distance`**: llega tal cual del FCS (`-999`/`99` = solo estático). El
   selector ya ignora `distance <= 0`, así que esas técnicas no se descartan por
   alcance.
6. **Mezclar o no es una decisión de diseño**, no del exportador: hoy
   `combat.json` (la base) es lo único que usan la arena y el test A/B. Para
   probar las 38 en la arena hay que añadir el fichero donde se cargue la lista;
   el A/B ciego no las incluye y no se ha tocado.

## 6. Qué NO está verificado

| cosa | estado |
|---|---|
| **Categoría de arma** | El mod **no marca ninguna** (`bool.katanas`… a 0). `weapons: ["katanas"]` es **asumido** (M0 empuña katana) y está en `derived`; no es un dato medido. |
| **Eventos** | `ref.events` solo da una referencia de sonido y un porcentaje (`95378-sfx.mod\|80`). El `time_s` se calcula como `pct × playback_s`, igual que en la base (`Attack@0.551s(80%)`), pero **la base del porcentaje no está verificada para el mod**; el nombre del evento es la referencia del registro, no un nombre legible. Está en `derived`. |
| **`clash_s`** | Sale de `float.anim blocked frame 1`, que aquí nunca se usa como bloqueo (las 38 son de ataque). Solo entra en juego si el rival bloquea; ese valor no se ha podido contrastar con nada. |
| **Animaciones propias de Nitoryu** | El mod trae su propio esqueleto (`Nitoryu_L3_*`); esas animaciones **no están medidas**, así que sus tiempos no se usan en ninguna técnica de este JSON. |
| **Las 2 de MCA** | `Cut left katana` y `heavy downcut v2 katana` (mod `1975098793`) también usan animación base y el exportador las recogería solas, pero su volcado no está en este worktree: hoy el JSON trae 38 y el exportador avisa y sigue. Basta con volcar ese mod en `re/kenshi/dumps/mods_workshop/1975098793/` y regenerar. |
| **`direction` 1/2** | Códigos del FCS (`1`, `2`, `3`) sin mapear a una dirección del mundo; se exportan como texto, igual que en la base. |
| **Dos golpes al mismo tiempo** | `nitoryu_twin_overhead` y `nitoryu_cross_slash` tienen `impact2_s == impact_s` (los dos `stop frame` coinciden en el FCS). `AttackTimeline` dispara los dos impactos en el mismo paso, pero en el juego se sentirían como uno. |
| **Amago después del golpe** | `nitoryu_three_cuts` tiene `hesitate_s` 0.693 > `impact_s` 0.659: es **dato del mod**, no del exportador. El validador lo marca como aviso y la suite fija que es la única. |
| **`chance` 3.0 y 4.0** | Son pesos del sorteo, no probabilidades: `Nitoryu spin` y `dash slash` salen mucho más a menudo que el resto. |

## 7. Verificación

```bat
python scripts\export_combat_mods.py
python scripts\validate_combat_mods.py
re.cmd game -Test
```

Salida esperada:

```
3812165089 (nitoryu): 38 tecnicas usables, 0 sin animacion medida (se mediran aparte)
38 tecnicas -> game\data\combat_mods.json

   convivencia: 44 tecnicas de la base + 38 de mods, ids disjuntos
AVISO nitoryu_three_cuts: hesitate_s 0.693 > impact_s 0.659 (amago medido despues del golpe: dato del mod)
== MODS OK ==

== MODS OK ==        (suite 9, test_combat_mods.gd, 31 checks)
```

La suite 9 comprueba además que `combat.json` sigue con sus 44 técnicas y sin
`source_mod`/`derived`, o sea que este carril no ha tocado la base.

> **Al integrar en `main`:** la lista de `scripts/game.ps1` que trae este carril
> se hizo sobre 8 suites y `main` ya lleva 9 (`test_equipment.gd`, carril de
> instancias). Al fusionar, la línea del `foreach` tiene que quedar con las diez:
> `test_combat`, `test_retiming`, `test_model`, `test_arm`, `test_bone_clip`,
> `test_damage`, `test_fighter`, `test_feint`, `test_equipment`,
> `test_combat_mods`. Los demás archivos de este carril son nuevos y no chocan.
