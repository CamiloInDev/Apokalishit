# M1 — armadura visible (carril CF)

> **Qué cierra.** El catálogo de mallas propias (`game/data/armor_meshes.json`,
> carril CD) existía y estaba validado, pero **el juego no lo ponía**: el
> maniquí enseñaba siempre la armadura modelada dentro de `M0_Body` (peto de
> placas, hombreras, faldón y botas) aunque el `Fighter` fuera desnudo o con un
> jubón. Este carril añade `game/scripts/armor_visual.gd` (`ArmorVisual`), que
> monta sobre el esqueleto del maniquí **el cuerpo base y una malla por slot con
> la armadura equipada**, exactamente con el mismo contrato que
> `WeaponVisual` con el arma. No se copia nada del juego de origen: se usan las
> mallas propias y el vocabulario medido de `armors.json`.

## 1. Qué se ve

Cuatro conjuntos puestos con el motor real (4 figuras, tres cuartos y primer
plano del torso):

![conjuntos](armaduras-cf/cf_conjuntos_frente.png)

De izquierda a derecha: **llanero** (poncho rojo de la Guardia del Llano),
**penitente** (capucha de los Velados, placas soldadas y botas de placa),
**aduanero** (el set de la demo: casco de placas, peto, quijotes, botas y una
camisa de tela) y **harapiento** (tela naranja de la Banda del Sur y sandalias).

![tres cuartos](armaduras-cf/cf_conjuntos_tres_cuartos.png)

Cada figura lleva **el arma equipada** (`WeaponVisual`, la misma katana de la
arena) en la mano; la katana de serie del `.glb` queda oculta. La pose es de
catálogo: el brazo que empuña va 15° adelante y 35° afuera con el antebrazo a
20° (ver §5.1), para que la hoja se vea entera y no toque el cuerpo ni el suelo.

El resto de primeros planos (torso, hombreras y cuello):

- `docs/armaduras-cf/cf_close_aduanero.png`
- `docs/armaduras-cf/cf_close_penitente.png`
- `docs/armaduras-cf/cf_close_harapiento.png`
- `docs/armaduras-cf/cf_close_llanero.png`

Lo que se comprueba en esas imágenes: el peto empieza en la cintura (1.06) y
acaba en el cuello sin flotar; las grebas quedan por debajo de los quijotes con
el hueco de 4 cm de la fábrica; la caña de la bota queda bajo la greba; el casco
deja la cara libre por encima de los ojos; el poncho tapa el torso y deja los
brazos fuera. **No hay pieza flotando ni atravesando el torso**: los binds de
cada pieza coinciden con los rests del maniquí (deriva medida ≤ 2 mm en la
suite) y cada malla cuelga del hueso que ya usaba la fábrica.

## 2. Cómo se monta

Cada GLB de armadura es **una pieza con su armature de 20 huesos**. Se saca su
`MeshInstance3D` de su propio `M0_Rig` y se cuelga del `Skeleton3D` del maniquí
(el truco de `docs/m1-armaduras-propias.md` §4):

```gdscript
var av := ArmorVisual.new()
av.attach(fighter, model_root, skel_path)   # oculta M0_Body y monta el cuerpo
av.refresh(fighter)                          # equipar/cambiar/amputar
av.detach()                                  # vuelve al aspecto base
```

Estructura que deja en el árbol (por luchador):

```
M0_Rig (Skeleton3D del maniquí)
├── M0_Body            (glb, OCULTO: trae la armadura modelada)
├── Body_medio         (malla propia del cuerpo, M0_Dark + M0_Skin)
├── ArmorSlot_head     -> Armor_casco_placas
├── ArmorSlot_body     -> Armor_peto_placas
├── ArmorSlot_legs     -> Armor_quijotes_cuero
├── ArmorSlot_feet     -> Armor_botas
└── ArmorSlot_shirt    -> Armor_jubon_acolchado
```

Cada `ArmorSlot_<slot>` es un `Node3D` identidad hijo del esqueleto y la malla
va dentro con `skeleton = get_path_to(skel)` (`"../.."`). Así hay **un nodo por
slot**, el cambio de armadura sustituye el nodo entero (nunca convive con el
viejo) y `detach` sabe qué quitar.

`refresh()` compara una clave —`cuerpo | id por slot | miembros amputados`— y
solo reconstruye el slot que cambió. Con todo igual **no toca el árbol** (200
`refresh()` seguidos no instancian nada; medido en la suite).

## 3. Mapeo slot → huesos

Lo dicta `bones_used` de cada pieza del catálogo (no hay tabla nueva):

| Slot | Huesos | Qué es |
|---|---|---|
| `head` | `head` (y `chest` en la capucha: esclavina) | cascos, capucha y careta |
| `body` | `spine` + `chest` (+ `shoulder.L/R` en petos y placas) | peto, chaleco, poncho, ruana |
| `shirt` | `spine` + `chest` + `upperarm.L/R` | jubón y camisas (manga) |
| `legs` | `hips` + `thigh.L/R` + `shin.L/R` | quijotes, grebas, placas, pantalón |
| `feet` | `shin.L/R` + `foot.L/R` | sandalias, botas, botas de placa |

El solape vertical lo resuelve la geometría de la fábrica (bandas de
`meta.slot_bands`): torso 1.05–1.57, piernas 0.24–1.055, pies hasta 0.25, cabeza
desde 1.50.

## 4. Mapeo armadura → malla (slot + tier)

El `Fighter` guarda sus piezas en `armor_by_slot` (`armors.json` /
`armor_grades.json`, una por slot). El visual elige la malla del catálogo con
`ArmorVisual.mesh_id_for_slot(slot, pieza, faccion)`:

1. **Tier visual** (`ArmorVisual.tier_for`):

   | Clase (`armour_class`) | Tier | Malla |
   |---|---:|---|
   | `cloth`, `light` | 0 | chatarra / cuero |
   | `medium` | 1 | placas |
   | `heavy` | 2 | soldado pesado |

   Si falta la clase se usa `material_type` (`cloth/leather` → 0, `chain` → 1,
   `plate` → 2). Después **el nivel 0-100 afina un tier**: `≥ 85` sube y `≤ 15`
   baja (una pieza de grado bajo se ve como chatarra aunque su clase sea media).
   Es la primera regla que ata `level` a malla (§9.9 de
   `docs/m1-armaduras-propias.md` dejaba el hueco).
2. **Tela**: si la pieza es `cloth` se usa la **ropa base de la facción**
   (`poncho_`/`ruana_`/`camisa_`/`pantalon_<faccion>`, paleta de
   `world_theme.json`); sin facción, la primera en orden alfabético.
3. **Capas del torso**: la camisa acolchada (`jubon_acolchado`, 468 tris) es
   **1,5 cm más profunda por delante y por detrás** que el peto (AABB del
   catálogo: ±0.130 m frente a ±0.114 m) y se atraviesa debajo de una armadura
   de torso. Por eso, **con algo en el slot `body`** (peto, chaleco, poncho) el
   slot `shirt` usa la camisa de tela de la facción, que sí cabe (holgura de
   2–5 mm). Sin capa de torso se lleva el jubón.
4. **Pies**: una bota de cuero (`light`) no es una sandalia. Solo la tela de
   verdad (`wooden_sandals`) baja a `sandalias`; el resto, mínimo `botas`.

Ejemplos con las 5 piezas de la demo (calidad 70):

| Pieza (`armors.json`) | Slot | Clase | Malla |
|---|---|---|---|
| `armoured_hood` | head | medium plate | `casco_placas` |
| `armoured_rags` | body | medium plate | `peto_placas` |
| `drifter_s_leather_pants` | legs | light leather | `quijotes_cuero` |
| `drifter_s_boots` | feet | light leather | `botas` |
| `chain_shirt` | shirt | medium chain | `camisa_<faccion>` bajo el peto (si no, `jubon_acolchado`) |

Con calidad 95 el mismo `armoured_rags` sube a `placas_soldadas` y con calidad 5
baja a `chaleco_cuero`: **la calidad de la armadura se ve**.

## 5. El cuerpo

`M0_Body` del `.glb` es **una sola malla** con cuerpo *y* armadura modelada
(peto, hombreras, faldón, botas): no se puede ocultar la armadura y dejar la
piel. Por eso el visual lo oculta entero y monta la malla propia del cuerpo,
que va desnuda con un calzón oscuro — la base que la fábrica diseñó para apilar
las cinco capas.

| Complexión | Fichero | Ancho (X) | Alto |
|---|---|---:|---:|
| `delgado` | `body_delgado.glb` | 0.539 m | 1.784 m |
| `medio` | `body_medio.glb` | 0.548 m | 1.784 m |
| `robusto` | `body_robusto.glb` | 0.557 m | 1.784 m |

La complexión sale de `Fighter.complexion` si existe, si no de la raza
(`ArmorVisual.RACE_COMPLEXION`: shek → robusto, colmenas y esqueletos →
delgado, resto → medio), y se puede forzar:

```gdscript
av.attach(f, model_root, skel_path, "robusto")
```

Los aros, los clips y el IK miden **alturas de hueso**, así que la altura no
cambia entre complexiones: solo el grosor.

### 5.1 El arma con el cuerpo nuevo

El cambio de cuerpo **no toca el arma**: `WeaponVisual` cuelga su
`BoneAttachment3D` de `hand.R` y calcula la empuñadura con
`get_bone_global_rest()`, que es del esqueleto, no de la malla. Medido sobre el
maniquí (suite §10) con y sin `ArmorVisual`, y en `body_medio` y `body_robusto`:

| Medida | Sin cuerpo | `body_medio` | `body_robusto` | Catálogo |
|---|---:|---:|---:|---:|
| Escala global del arma | 1,0 | 1,0 | 1,0 | 1,0 |
| Largo del AABB en el mundo | 1,2460 m | 1,2460 m | 1,2460 m | 1,246 m |
| Agarre en el mundo | (-0,24, 0,88, 0) | igual | igual | palma del rig |
| Hoja del agarre a la punta | 1,100 m | 1,100 m | 1,100 m | 1,100 m |
| Vértice más bajo (reposo) | 0,0139 m | 0,0139 m | 0,0139 m | ≥ −0,02 |

**Causa del susto de la primera hoja**: no era escala, ni anclaje, ni altura.
El render no montaba `WeaponVisual`, así que enseñaba la **katana de serie del
maniquí** (`M0_Katana`, también 1,246 m) —la que la arena oculta— en el reposo
del rig: la empuñadura de `weapon_meshes.json` (`grip_rotation_deg` −140°) deja
la hoja **50° abajo-adelante**, con la punta a **1,4 cm del suelo**. Vista de
frente y sin pose, esa hoja larga y fina se lee como una vara clavada. Para la
hoja se monta el arma equipada y se levanta el brazo (pose de catálogo). El
reposo del juego **ya no es ese**: desde el carril CG el idle con arma es la
guardia de `game/scripts/guard_pose.gd` (`docs/m1-guardia.md`), con la hoja
adelante y arriba; sin arma se usa el reposo del rig de siempre.

## 6. Amputación

`LimbVisual` escala el hueso padre del miembro a ~0 (`HIDDEN_SCALE`). Como la
armadura va **skineada al mismo esqueleto**, su parte de ese lado colapsa sola:
al cortar el muslo izquierdo desaparecen la muslera, la greba y la bota
izquierdas, y el lado derecho sigue puesto.

`ArmorVisual` añade una regla por pieza: si **todos** los huesos de la malla
caen dentro del miembro amputado, el slot entero se oculta. Hoy el catálogo no
tiene ninguna pieza de un solo lado (grebas y botas pesan `shin.L` y `shin.R`),
así que esa regla es una red para piezas futuras y el efecto visible lo hace el
skin. Con **prótesis instalada** la pieza vuelve (igual que `WeaponVisual`
vuelve a poner el arma).

## 7. Cableado en la arena

`arena_model.gd` la monta junto al arma, sin tocar el combate:

- `_attach_armor(fighter, visual)` en la construcción de **P1** y de **cada
  miembro** de la escuadra, después de `_equip_demo` (que es quien pone el set).
- `_sync_armor()` en `_process`, al lado de `_sync_weapons()`: un `refresh` por
  luchador y frame, barato cuando nada cambia.
- La ronda nueva (`_reset_round`) no duplica nada: la armadura es del `Fighter`
  y el visual solo la sigue.

## 8. Verificación

```bat
:: la suite del carril (150 checks)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_armor_visual.gd

:: toda la batería
re.cmd game -Test

:: la arena 600 frames sin ventana (sin errores)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game --quit-after 600 scenes/arena_model.tscn

:: las hojas de este doc (abre ventana: sin render no hay imagen)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --path game -s scripts/render_armor_visual.gd
```

**Nombre de la suite para `scripts/game.ps1`: `test_armor_visual.gd`** (no se
edita aquí).

`test_armor_visual.gd` (150 checks):

| Bloque | Qué comprueba |
|---|---|
| 1. catálogo | 37 piezas, 3 cuerpos, 4 conjuntos, tiers 0/1/2 por slot, GLB cargables, ≤ 500 tris |
| 2. mapeo | clase → tier, nivel 85/15, material de respaldo, pies, tela por facción, camisa acolchada vs. peto |
| 3. cuerpo | `M0_Body` oculto, `Body_medio` colgado del esqueleto, 1.784 m, ancho delgado < medio < robusto, raza |
| 4. montaje | peto en `ArmorSlot_body`, skin al esqueleto, AABB del catálogo, deriva ≤ 2 mm |
| 5. slot vacío | sin armadura 0 nodos; equipar/quitar aparece y desaparece |
| 6. cambio | otra armadura = una instancia nueva, un nodo por slot, tela por facción |
| 7. conjunto | 5 piezas + cuerpo = 6 mallas, 200 `refresh()` sin crecer, 3 complexiones |
| 8. amputación | regla por huesos, protesis, colapso del hueso con `LimbVisual` |
| 9. detach | 0 slots, `M0_Body` visible, sin nodos huérfanos, referencias limpias |
| 10. arma | con `body_medio` y `body_robusto`: un solo arma, sin la de serie, largo 1,246 ±2 cm en el mundo, escala 1, agarre y punta del catálogo, ningún vértice bajo −0,02 m, y el cuerpo no mueve ni escala el arma |
| 11. escuadra | P1 y cada miembro con sus 5 piezas, cambio en el tick, reinicio sin duplicar |

## 9. Qué es medido y qué es diseño

| Cosa | Estado | Evidencia |
|---|---|---|
| Nombres y jerarquía de los 20 huesos, rests, binds | **medido** | `blender/make_m0_mannequin.py`; deriva ≤ 2 mm en la suite |
| 5 slots y su semántica | **medido** | `armors.json.slot` (`docs/m1-equipo.md` §5) |
| Clase y material de cada armadura, nivel 0-100 | **medido** | `armors.json`, `armor_grades.json` |
| Cobertura de cada pieza (`bones_used`) | **vocabulario medido**, asignación de diseño | catálogo CD |
| Clase → tier y nivel → ±1 tier | **diseño** | primera regla que ata calidad a malla |
| Raza → complexión | **diseño** | shek ancho / colmena delgado; el resto medio |
| Que la armadura tape y no flote | **medido en la práctica** | binds == rests; hojas de contacto y renders de este doc |
| El cuerpo no mueve ni escala el arma | **medido** | suite §10: agarre y punta iguales con y sin cuerpo, escala 1,0, 1,246 m |

## 10. Límites

1. **Ropa de talla única.** Las piezas están modeladas para el cuerpo medio.
   Las complexiones ±8 % entran en la tolerancia del ±10 % y el AABB no se sale,
   pero el contacto local (hombro del robusto, cintura del delgado) no está
   medido: puede rozar. Ver `docs/m1-armaduras-propias.md` §9.
2. **El cuerpo no es el del `.glb`.** Al equipar se cambia `M0_Body` por
   `body_<complexion>`: se pierde el detalle del maniquí M0 (manos con dedos,
   cara más trabajada) y se gana un cuerpo limpio sin armadura modelada. Es un
   cambio de **malla**, no de esqueleto: los clips, el IK y `LimbVisual` siguen
   igual.
3. **Sin tela ni morphs.** Los pantalones y ponchos son rígidos; el poncho y la
   ruana se pesan al `chest` y al levantar los brazos el brazo puede atravesar
   la tela. No hay simulación ni huesos de falda.
4. **Segmentos rígidos.** Cada trozo va a un solo hueso: la hombrera va a
   `shoulder`, no al brazo, así que con el brazo bajo puede quedar una rendija
   en el hombro. Es la geometría de la fábrica, no un error de montaje.
5. **Sin animación de vestirse.** La pieza aparece montada y desaparece; no hay
   estado "guardado en la mochila".
6. **El tier es visual, no balance.** Dos armaduras de la misma clase y nivel
   se ven igual aunque sus números difieran; la calidad 0-100 solo mueve el
   tier en los extremos (≤ 15 y ≥ 85).
7. **La ropa de tela necesita facción.** Sin `faction_id` se elige la primera
   prenda en orden alfabético (hoy, la Contaduría): es determinista, pero no es
   una elección del jugador.
8. **No hay LOD.** Cada luchador lleva 6 mallas nuevas (cuerpo + hasta 5
   piezas); a 120–492 tris por pieza no se justifica.
9. **El reposo de la empuñadura apunta abajo.** El agarre medido de
   `weapon_meshes.json` (`grip_rotation_deg` −140°) deja la katana 50°
   abajo-adelante: con la mano a 0,88 m, la punta queda a **1,4 cm del suelo**
   (nunca por debajo; medido en la suite §10). Es diseño de `WeaponVisual`, no
   del cuerpo. **Ya tiene carril**: `game/scripts/guard_pose.gd` (carril CG,
   `docs/m1-guardia.md`) sustituye el reposo con arma por una guardia con la
   hoja adelante y arriba (mano a 1,10 m, punta a 1,72 m); sin arma se sigue
   usando este reposo. Las hojas de este doc son anteriores a ese carril y
   siguen usando su pose de catálogo.
