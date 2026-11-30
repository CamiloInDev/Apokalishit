# M2 — desmembramiento visible (carril BQ)

> **Carril BQ (presentación).** Hasta hoy `Fighter.part_severed` era una bandera
> de lógica: la vida por zona bajaba, `is_severed()` devolvía `true` y el HUD
> pintaba `·sev`, pero **el miembro seguía en la malla**. Este carril hace que
> una amputación **se vea**: desaparece el miembro, queda un muñón en la
> articulación y el trozo cae al suelo.
>
> Rama `lane-bq`. No toca `fighter.gd`, ni los clips, ni el balance: solo lee el
> estado lógico y lo dibuja.

| Ruta | Qué |
|---|---|
| `game/scripts/limb_visual.gd` | **nuevo**. Oculta el hueso del miembro, crea el muñón y el resto del suelo; `sync()` reconcilia lógica → malla |
| `game/scripts/test_limb_visual.gd` | **nuevo**. Suite de **172 checks** (mapeo, muñón, clips, limpieza, arena) |
| `game/scripts/arena_model.gd` | **3 líneas** (marcadas `# BQ: desmembramiento visual`): instancia, dos `sync()` en el tick y `clear_all()` en el reinicio |

## 1. Cómo se oculta el miembro (escala, no rotación)

El miembro se oculta **escalando a casi cero el hueso que lo gobierna**:

```
sk.set_bone_pose_scale(bone, Vector3.ONE * HIDDEN_SCALE)   # HIDDEN_SCALE = 0.001
```

- El skin de la malla multiplica por la escala del hueso: el hueso **y todos sus
  hijos** (antebrazo/mano, espinilla/pie) colapsan al punto de la articulación, y
  con ellos la geometría asignada. A 0.001 el miembro queda en ~1 mm: invisible a
  la distancia de la arena pero **sin matriz singular** (una escala 0 exacta deja
  normales y tangentes degeneradas en el skin).
- No se usa `Skeleton3D.set_bone_pose_rotation()`: la **regla 6** del proyecto
  dice que ese setter rompe la jerarquía en Godot 4.7.2 cuando el `rest` local no
  es la identidad (hombros, caderas, cuello). Aquí no se rota nada: la rotación y
  la posición que escriben los clips quedan intactas.
- El estado lógico **no se toca**: `LimbVisual` solo **lee** `is_severed(part)`.
  No escribe `part_severed`, ni `part_damage`, ni `hp`. La prueba lo comprueba
  (`part_damage` y `hp` idénticos antes y después de `sync()`).

### 1.1 Mapeo parte → hueso (rig de 20 huesos, `blender/make_m0_mannequin.py`)

| `Fighter` | hueso escalado | hueso del muñón (padre) |
|---|---|---|
| `left_arm` | `upperarm.L` | `shoulder.L` |
| `right_arm` | `upperarm.R` | `shoulder.R` |
| `left_leg` | `thigh.L` | `hips` |
| `right_leg` | `thigh.R` | `hips` |
| `head` | `head` | `neck` |

`chest`, `stomach` y cualquier otra parte **no son amputables** (no tienen
`severance` en `type_16`): `apply()` devuelve `false`.

## 2. Qué se ve al amputar

1. **El miembro desaparece** de la malla (escala ~0 del hueso que lo gobierna).
2. **Queda un muñón**: un cilindro corto y troncocónico (más fino en la punta que
   en la articulación) colgado del **hueso padre** con un `BoneAttachment3D`.
   Como cuelga del padre y no del hueso escalado (que no sirve de anclaje a
   escala ~0), el muñón **acompaña al cuerpo**: sigue al torso cuando el clip lo
   inclina y cae con el maniquí cuando el KO lo tumba (`rotation_degrees.z = 75`).
   - Se coloca con la **transformación de reposo** del hueso oculto dentro de su
     padre: nace exactamente en la articulación (error medido 0.000 m en los 5
     casos) y apunta hacia donde apuntaba el miembro.
   - Tamaños: brazo 0.13 m de alto (r 0.062 → 0.046), pierna 0.15 m (r 0.088 →
     0.066), cuello 0.09 m (r 0.080 → 0.062). Son medidas a ojo sobre el
     maniquí, **no** dato de Kenshi.
   - Material mate color piel oscura (`0.42, 0.29, 0.26`). Sin textura.
3. **El trozo cae al suelo**: un cilindro tumbado (0.42 m brazo, 0.55 m pierna,
   0.20 m cabeza) en la **posición del hueso en el instante de la amputación**,
   separado 0.35 m del cuerpo en horizontal para que no quede debajo, a 0.05 m del
   suelo y con un giro fijo por parte (sin RNG: dos ejecuciones dan el mismo
   resto). Es hijo del contenedor de la arena, así que **no se tumba con el
   cuerpo** cuando este cae KO.

### 2.1 El resto **no es botín** (decisión)

Un miembro amputado **no entra en el sistema de botín**: no está en
`Economy.loot_for`, no aparece en `loot_log`, no lo ve `Fighter.pick_up` ni la
tecla `G`, y desaparece al reiniciar la ronda (`clear_all()`). Motivo: el botín
está medido por pools de `economy.json` y ligado a la caída del rival
(`docs/m2-economia.md`); un brazo no es un `item` de ese catálogo y meterlo habría
exigido inventar un id, un precio y un peso. Si M2 quiere carne como recurso, es
un `item` nuevo, no este carril.

## 3. Las dos llamadas de la arena

`arena_model.gd` no se ha reescrito: solo se engancha en **un sitio** (el tick,
donde ya se tickeaba a los luchadores) y en el reinicio de ronda.

```gdscript
# _process(): junto al tick de cada Fighter
f1.tick(delta)
limbs.sync(f1, p1, self)                            # BQ: desmembramiento visual
for unit in enemy_units:
    unit.fighter.tick(delta)
    limbs.sync(unit.fighter, unit.visual, self)     # BQ: desmembramiento visual

# _reset_round(): ronda nueva = cuerpo entero
limbs.clear_all()                                   # BQ: desmembramiento visual
```

`sync(fighter, visual, holder)` **reconcilia** cada frame:

| estado lógico | estado visual | acción |
|---|---|---|
| `is_severed(part)` y no oculto | miembro visible | escalar hueso + muñón + resto |
| `not is_severed(part)` y oculto | miembro oculto | escala 1 + retirar muñón y resto |
| `is_severed(part)` y oculto | escala pisada | `enforce()` la reaplica |

Por qué así y no en `_on_impact`:

- cubre **todas** las vías de daño con un solo punto (`_on_impact` de P1,
  `_on_clash`, `_on_enemy_impact` de la escuadra y el futuro combate
  semiautomático del carril BR): lo que manda es el `Fighter`, no el callback;
- el **reset** se limpia solo aunque otra rama reescriba `_reset_round` (la
  bandera baja y `sync` restaura al frame siguiente; además `clear_all()` lo hace
  en el acto);
- **P1 también puede perder un miembro** (los PNJ pegan): el `sync` de `f1` lo
  cubre igual que a la escuadra.

El estado va **por esqueleto** dentro de un mismo `LimbVisual` (la arena comparte
una instancia entre P1 y los 4-6 rivales): ocultar el brazo de P2-2 no restaura
el de P1.

## 4. Por qué la escala no se pisa (y la red de seguridad)

Los clips de `clip_*.gd` y `clip_fit.gd` solo añaden tracks
`TYPE_ROTATION_3D` y `TYPE_POSITION_3D` (cadera). **Ninguno añade
`TYPE_SCALE_3D`** (0 coincidencias en `game/scripts`), así que el
`AnimationPlayer` nunca escribe la escala de la pose.

Medido, no supuesto: `test_limb_visual.gd` reproduce un clip de **5 poses**
(`bone_clip.gd`) y un clip **denso** (20 tracks × 20 claves; el denso real de
`clip_fit.gd` usa la misma forma, 19 rotaciones + posición de cadera), hace
`seek()` por varios frames y comprueba en cada uno que `upperarm.L` y `head`
siguen a 0.001; después vuelve al `idle` y lo vuelve a comprobar. Los volcados de
`re/kenshi/reference/` están en `.gitignore`, así que en un worktree limpio el
test usa el denso sintético y, si el volcado existe, **además** el de verdad
(`chop left`).

Aun así hay **red de seguridad**: `enforce()` compara la escala de cada miembro
oculto con `HIDDEN_SCALE` y la reaplica si algo la movió; `sync()` lo llama cada
frame. Está probado forzando la escala a 1 a mano: `enforce()` y `sync()`
devuelven `repaired = 1` y el miembro vuelve a desaparecer.

## 5. Límites (lo que este carril NO hace)

- **Sin física del miembro**: el resto no cae, no rueda, no se puede patear; es
  un cilindro estático en el suelo.
- **Sin sangre ni herida**: no hay chorro, ni charco, ni textura de corte, ni
  animación de dolor (`ref.injury anims` sigue sin usar, `docs/m2-combate.md`
  §12).
- **Sin malla de muñón propia**: el muñón es un cilindro, no la geometría real
  cortada del maniquí. Tampoco hay soldadura del hueco en el skin: al escalar a
  0.001 el hombro puede enseñar un borde fino si se mira de cerca.
- **Sin gore ni mutilación de la escuadra ajena al golpe**: se aplica a la parte
  que la técnica manda (`limb` de la variante) o a la rotación `PART_CYCLE`, no a
  una tirada nueva de parte.
- **Sin daño nuevo**: la amputación sigue saliendo de la fórmula de `fighter.gd`
  (parte con `severance` a fracción 1). Este carril no cambia cuándo se amputa.
- **Sin sonido**: no hay SFX de corte.

## 6. Tests

```bat
:: la suite nueva, sola (172 checks)
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_limb_visual.gd

:: la escena de la arena, sin ventana, 240 frames
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game --quit-after 240 scenes/arena_model.tscn
```

La suite debe añadirse a la lista de `scripts/game.ps1` como
**`test_limb_visual.gd`** (este carril no edita ese fichero).

Qué comprueba (172 checks):

| bloque | qué |
|---|---|
| mapeo | cada una de las 5 partes oculta **su** hueso y **solo ese** (los otros 19 a escala 1); `chest` no es amputable; `apply(null)` = `false` |
| colapso | medido sobre el rig: la mano cae al hombro (0.000 m), el pie a la cadera (0.001 m), la escala global de la cabeza baja a ~0 y el cuello no se mueve |
| muñón | existe, es `BoneAttachment3D`, cuelga del padre correcto, trae su cilindro y nace en la articulación (error < 5 cm; medido 0) |
| clips | 5 poses y denso (sintético + real si hay volcado) no pisan la escala; ninguno trae `TYPE_SCALE_3D`; el idle tampoco |
| limpieza | `clear` devuelve la escala a 1 y libera el muñón; `clear_all` deja el rig entero; cabeza amputada no rompe (posiciones finitas, pies en el suelo) |
| lógica | `sync()` no cambia `part_severed`, `part_damage` ni `hp`; el reset de la ronda restaura y retira el resto |
| red | escala forzada a 1 → `enforce()` y `sync()` la reparan |
| arena | `arena_model.tscn` real: amputar el objetivo oculta el brazo de **su** esqueleto, deja muñón y resto hijo de la arena; `_reset_round()` limpia |

## 7. Medido / deducido / elegido

| cosa | de dónde |
|---|---|
| qué partes tienen `severance` | `type_16` (`body_parts.json`), ya en `fighter.gd` |
| parte → hueso | rig propio de 20 huesos (`blender/make_m0_mannequin.py`) |
| que la escala sobrevive a los clips | medido en el test (no hay tracks de escala) |
| tamaño y color del muñón y del resto | **elegidos** a ojo sobre el maniquí |
| resto = no botín | **decisión** (ver §2.1) |
| el resto no tiene física | límite declarado (§5) |
