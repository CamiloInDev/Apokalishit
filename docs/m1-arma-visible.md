# M1 — el arma visible en la mano (carril CA)

> **Qué arregla.** El maniquí llevaba **siempre la katana del `.glb`**, fuese con
> lo que fuese: desarmado, con un palo o con una maza. Ahora la mano muestra la
> malla del arma **equipada** (`weapon_<id>.glb`, carril BY), y sin arma se ven
> los **puños** (no queda nada en la mano). La katana integrada del modelo se
> oculta mientras el visual está montado y se restaura al soltarlo.
>
> **Ficheros:** `game/scripts/weapon_visual.gd` (nuevo, `class_name
> WeaponVisual`), cableado en `game/scripts/arena_model.gd`,
> `game/scripts/test_weapon_visual.gd` (suite, **169 checks**) y la herramienta
> de render `game/scripts/render_weapon_hand.gd`.

## 1. Qué se ve con cada arma

La tabla de `game/data/weapon_meshes.json` (`assignments`) decide la malla; no
se toca nada más. En la mano, todas cuelgan del mismo sitio (centro de la palma)
y con la misma orientación de reposo, así que se distinguen por su largo y su
volumen:

| Arma del catálogo | Malla | Largo | Desde el agarre a la punta |
|---|---|---|---|
| `katana`, `guardless_katana`, `ninja_blade`, `nodachi`, `topper`, `wakizashi`, `naginata_katana` | `katana` | 1.246 m | 1.10 m |
| `desert_sabre`, `foreign_sabre`, `holed_sabre`, `horse_chopper`, `longsword`, `ringed_sabre` | `espada_recta` | 1.078 m | 0.99 m |
| `combat_cleaver`, `flesh_cleaver`, `long_cleaver`, `moon_cleaver`, `short_cleaver`, `paladin_s_cross` | `machete_peinilla` | 0.640 m | 0.57 m |
| `bull_horn_axe`, `fragment_axe`, `falling_sun`, `exile_plank`, `plank`, `iron_club`, `mercenary_club`, `spiked_club`, `jitte`, `heavy_jitte` | `maza` | 0.600 m | 0.51 m |
| `polearm`, `heavy_polearm`, `naginata`, `staff`, `iron_stick` | `palo` | 0.760 m | 0.675 m |
| `fists`, `fists_robo` | — (puños) | — | — |

`cuchillo` (0.298 m) y `navaja` (0.220 m) **no tienen tipo de catálogo**, pero sí
malla: `WeaponVisual.mesh_id_for` acepta también un id que **ya sea** una malla,
así que se pueden montar cuando el botín/las manos las den. Cualquier tipo sin
asignación cae a `meta.default_mesh` (`katana`) y los `no_mesh` a puños.

![las siete mallas y los puños](armas/arma_en_la_mano.png)

En la hoja: `katana`, `espada_recta`, `machete_peinilla`, `cuchillo` (fila de
arriba) y `navaja`, `maza`, `palo`, puños (fila de abajo), en la pose de reposo
(`idle`) del maniquí y con la cámara 3/4 del lado de `hand.R`.

## 2. La empuñadura: por qué el `-140` no se aplica tal cual

La convención del arma (BL/BY) es la del JSON:

```
origen = culata (base del mango)     +Y = hacia la punta
+Z = hacia el filo                   metros, escala 1
```

`grip_offset` es el punto de agarre **en el espacio del arma** y
`grip_rotation_deg` es una rotación Euler XYZ **en el espacio del MODELO**: es la
misma convención con la que Blender colocó la katana del maniquí
(`giro = Matrix.Rotation(-140°, X)` con `destino = T(mano − giro · agarre) · giro`
en `blender/make_m0_mannequin.py`). Con `-140` la hoja cuelga abajo/adelante en
reposo y al girar el hombro en el impacto queda horizontal.

El problema es que el arma cuelga de un `BoneAttachment3D` sobre `hand.R`, y en
este rig **el hueso está girado 180° respecto al modelo**. Aplicar `-140` en el
espacio del hueso deja la hoja apuntando **al cielo** (medido: la punta subía a
2.02 m). Lo que se guarda en el anclaje es

```
local = rest_basis⁻¹ · Transform3D(R_json, ancla − R_json · grip_offset)
```

donde `rest_basis` es la orientación **de reposo** del hueso en el espacio del
esqueleto (`Skeleton3D.get_bone_global_rest`). Para la katana eso da una rotación
de `+40°` en el espacio del hueso, que es exactamente la que trae el nodo
`M0_Katana` del `.glb`. **No se ha tocado el JSON**: el valor medido es correcto,
lo que estaba mal era el marco de referencia al consumirlo.

El **ancla** (dónde se agarra) se midió del mango de la katana del maniquí: el
centro de la palma está **7 cm por debajo de la muñeca** a lo largo del hueso y
**2 cm hacia fuera** (`GRIP_ALONG_M`, `GRIP_LATERAL_M`). Con eso la malla nueva
cae **sobre la vieja**: A/B renderizado con la misma cámara y luz da una
diferencia media de 0.0018 por canal (ruido de antialiasing), es decir, la misma
imagen.

![macro de la mano](armas/arma_closeup.png)

Macro del puño con la katana y con el machete: la hoja sale del **puño** (no del
codo), la guarda queda 11 cm por debajo del agarre y la hoja pasa **por fuera de
la pierna** (`x = −0.24 m`; la pierna derecha ocupa `x ∈ [−0.17, −0.03]`). En la
pose de reposo la punta de la katana queda a 3.7 cm del suelo: es la colocación
del propio maniquí, no del visual.

## 3. Cómo se usa

```gdscript
var wv = WeaponVisual.new()
wv.attach(fighter, model_root, skel_path)   # monta el arma EQUIPADA
# ... cada frame (barato: sale si nada cambió)
wv.refresh()                                # o refresh(otro_fighter)
wv.has_weapon                               # true si el arma se ve
wv.current_id                               # "katana", "maza"...; "" = puños
wv.blade_tip_world()                        # punta de la hoja en el mundo
wv.grip_world()                             # centro de la palma
wv.detach()                                 # suelta y restaura el .glb
```

La **arena ya lo hace sola** (`arena_model.gd`):

1. `_attach_weapon(fighter, visual)` tras crear a P1 y a **cada** miembro de la
   escuadra; el `WeaponVisual` se guarda en `visual["weapon_visual"]`;
2. `_sync_weapons()` en el tick, después de `limbs.sync`: `refresh` compara una
   clave (`weapon_id | malla | brazo`) y **no toca el árbol** si no cambió nada.

**Cambiar de arma** = cambiar el `Fighter` y dejar que el siguiente tick lo vea:

```gdscript
f.equip_weapon("desert_sabre")          # o equip_from_inventory(id) / equip(...)
arena._process(0.016)                   # el refresh reconstruye: UN nodo
```

Al reconstruir se saca el nodo viejo del árbol **en el acto** (no se espera al
`queue_free`): nunca conviven dos armas, ni un frame. `built` cuenta las
instanciaciones (los tests comprueban que 200 `refresh()` no instancian nada).

**Desarmar** (`equip_weapon("")`, `weapon` vacío o un tipo `unarmed`) deja la
mano limpia: ningún nodo, `has_weapon = false`.

**Brazo amputado**: si `right_arm` está amputado, el arma **se suelta** (la malla
no se ve: la sostiene la mano, y no hay mano). Al **instalar la prótesis** vuelve
la misma malla (no se reinstancia); al reiniciar el luchador (`Fighter.reset`,
que quita prótesis y amputación) también vuelve. Regla: `WeaponVisual.arm_usable`
= brazo entero **o** prótesis instalada.

**La katana integrada**: `attach` oculta el nodo `M0_Katana` del `.glb` **y** el
`BoneAttachment3D` `hand_R` que lo lleva (solo si no lleva nada más). `detach`
restaura la visibilidad que tenían. El anclaje propio se llama `WeaponGrip` y
cuelga del mismo `Skeleton3D`, así que no se pisan.

## 4. Pruebas

```bat
:: suite nueva (169 checks); nombre para scripts/game.ps1: test_weapon_visual.gd
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_weapon_visual.gd

:: cabecera de la suite completa (el coordinador anade la suite a game.ps1)
re.cmd game -Test

:: la escena real, 600 frames en headless
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game --quit-after 600 scenes/arena_model.tscn
```

Qué cubre `test_weapon_visual.gd`:

| Bloque | Qué comprueba |
|---|---|
| 1. tabla | las 34 armas jugables con malla tienen asignación y GLB que carga; los puños no tienen malla; un tipo sin asignación cae a la de reserva; las instancias `tipo@fabricante/modelo` conservan la malla |
| 2. montaje | un solo `Weapon_katana` colgando de un anclaje sobre `hand.R`, AABB del GLB correcto (1.246 m), katana integrada **y** su anclaje ocultos |
| 3. empuñadura | el agarre cae en la palma (0.0000 m de error), la punta queda a `total − grip_offset` del agarre (±3 cm), la dirección es la del `grip_rotation_deg` del JSON, el giro se consume en el espacio del hueso, la hoja no cruza el torso en guardia |
| 4. puños | desarmar deja 0 nodos, `has_weapon = false`, `blade_tip_world() == ZERO`, la integrada sigue oculta, no se reinstancia |
| 5. cambio | `jitte` → maza y `staff` → palo con **un solo nodo** en el anclaje y en el soporte; el largo de cada malla es el declarado |
| 6. barato | 200 `refresh()` con la misma arma: 0 reconstrucciones, 0 nodos nuevos |
| 7. amputación | sin arma con `right_arm` amputado, vuelve con la prótesis (misma malla) y tras `reset`; la lógica del `Fighter` no se toca |
| 8. las 7 | cada malla se monta con su giro y su largo desde el agarre |
| 9. soltar | `detach` quita el anclaje, restaura el `.glb` y deja el visual limpio |
| 10. arena | P1 y cada miembro con la malla de su `Fighter`, integrada oculta en todos, cambio de arma en el tick, desarmar, amputación de un miembro y reinicio de ronda sin anclajes duplicados |

## 5. Ver el resultado

```bat
:: hojas de contactos: las 7 mallas + puños y un macro de la mano
set WEAPON_SHEET_DIR=%TEMP%\weapon_sheets
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --path game --resolution 640x640 -s scripts/render_weapon_hand.gd
::   -> arma_en_la_mano.png (4x2) y arma_closeup.png (katana | machete)
```

Requiere ventana real: el renderer dummy (`--headless`) no dibuja.

## 6. Límites (lo que NO hay)

1. **Sin funda y sin animación de desenvainar**: el arma aparece en la mano (al
   equipar) y desaparece (al desarmar). No hay estado "envainada".
2. **Sin pose de empuñadura por arma**: `grip_rotation_deg` es la orientación de
   **reposo**; los clips siguen siendo los de katana (`clip_*.gd` no se tocan),
   así que el palo o la maza se mueven con la mecánica de la katana.
3. **La navaja se muestra abierta** (0.22 m). El pivote `hoja` existe en el GLB;
   falta el clip de apertura/cierre.
4. **Sin mano izquierda** para armas a dos manos: `hand.R` es la única mano con
   dedos del rig; el `palo` y la `espada_recta` van a una mano.
5. **Sin funda, cordones ni correas**: nada de equipo colgado del cinturón.
6. **No reorienta el clip**: si el arma es más corta (cuchillo), la hoja no llega
   donde el clip de katana apunta; el daño y el alcance los manda `Damage`
   (`reach` del catálogo), no el visual.
7. **Sin LOD**: 64–176 tris por arma no lo piden.
8. La katana integrada **sigue en el `.glb`** (oculta, no borrada): borrarla
   rompería los tests del modelo y el A/B de colocación. Si algún día se
   reexporta el maniquí sin katana, `WeaponVisual` funciona igual (no encuentra
   `M0_Katana` y no oculta nada).
