# M1 — fábrica propia de cuerpos, ropa y armaduras (carril CD)

> **Qué cierra.** El juego tenía un solo maniquí (M0) y ninguna prenda: la
> armadura era un número en `armors.json` (`docs/m1-equipo.md`) y una calidad
> (`docs/m1-armor-grades.md`), pero no había malla que ponerse. Este carril
> añade una **fábrica propia** en Blender que genera, por pieza, GLB separados
> con skin, un catálogo (`game/data/armor_meshes.json`), un validador, una
> suite de Godot y las hojas de contacto para mirarlo.
>
> **Nada se copia del juego de origen** (regla 1 de `CLAUDE.md`): la geometría
> es propia y se apoya en **medidas** del maniquí M0 (1,79 m, 20 huesos,
> hombros a ±0,22 m, cintura 1,05, pecho 1,30–1,50, cráneo 1,58–1,79) y en el
> **vocabulario de datos** de `armors.json` (5 slots medidos:
> `head` / `body` / `legs` / `feet` / `shirt`). Las paletas de facción salen de
> `world_theme.json`.

## 1. Qué hay

| Bloque | Cuánto | Qué |
|---|---:|---|
| Cuerpos | **3** | `delgado` (−8 % de grosor), `medio` y `robusto` (+8 %), 1.200 tris cada uno, 20 huesos |
| Armadura | **13** | 3 por slot (`head`, `body`, `legs`, `feet`) + 1 camisa acolchada, en 3 calidades |
| Ropa base | **24** | camisa, pantalón, poncho y ruana × 6 facciones |
| Conjuntos | **4** | harapiento, aduanero, penitente y llanero (5 slots cada uno) |
| GLB | **40** | uno por pieza + los 3 cuerpos, en `game/assets/models/armor/` |
| Triángulos | 15.072 | 5.184 de armadura + 9.888 de ropa; **por pieza 120–492** (tope 500) |

Todo low-poly con facetas planas, **sin texturas ni UVs** (materiales planos de
paleta) y con la **misma jerarquía de 20 huesos** que el maniquí, así que sirven
los clips de combate, el IK de `walk_cycle.gd` y `WeaponVisual`.

## 2. Comandos

```bat
:: 1. genera los 40 GLB y game/data/armor_meshes.json
"%USERPROFILE%\rea-tools\blender\blender.exe" -b -P blender\make_armor_factory.py
::   ... solo algunas piezas:  -- --only casco_placas,peto_placas
::   ... sin la ropa base:     -- --sin-ropa

:: 2. hojas de contactos en docs/armaduras/ (8 PNG)
"%USERPROFILE%\rea-tools\blender\blender.exe" -b -P blender\render_armor_sheet.py
::   ... solo algunas:          -- --only head,conjunto

:: 3. valida el JSON y mide cada GLB (stdlib, exit 0/1)
python scripts\validate_armor_meshes.py
python scripts\validate_armor_meshes.py --self-test    (10 negativos)

:: 4. importa los GLB nuevos en Godot (una vez por regeneración)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --editor --quit --path game

:: 5. la suite de Godot (609 checks)
"%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_armor_meshes.gd

:: 6. todo
re.cmd game -Test
```

**Nombre de la suite para `scripts/game.ps1`: `test_armor_meshes.gd`** (no se
edita aquí). El validador ya está dentro de `scripts/validate_all.py`
(“mallas de armadura”).

## 3. Catálogo (slot × calidad)

### 3.1 Cuerpos

| id | Grosor | Alto | Tris | Hombros (X) |
|---|---|---:|---:|---|
| `body_delgado` | −8 % | 1.784 m | 1.200 | ±0.270 m |
| `body_medio` | ±0 | 1.784 m | 1.200 | ±0.274 m |
| `body_robusto` | +8 % | 1.784 m | 1.200 | ±0.278 m |

El cuerpo va desnudo (piel) con un calzón oscuro en la cadera: es la base sobre
la que se montan las cinco capas. La altura **no cambia** entre complexiones
(los clips y el IK miden alturas de hueso); solo cambia el grosor en X/Y.
Cada cuerpo trae `regions` (AABB de cabeza, pecho, brazos, piernas y pies) para
que se pueda comprobar dónde cae cada prenda.

### 3.2 Cabeza (3 calidades)

| id | t | Tris | Y (Godot) | Qué es |
|---|---:|---:|---|---|
| `casco_chatarra` | 0 | 388 | 1.556–1.850 | domo de chapa remendada, fleje de óxido remachado, faldón de nuca y cresta |
| `casco_placas` | 1 | 360 | 1.596–1.850 | domo liso, banda de cejas, **nasal**, carrilleras y guardanuca |
| `capucha_mascara` | 2 | 384 | 1.500–1.842 | capucha de tela morada (Velados), esclavina y **careta de acero con ranuras** |

Los dos cascos se apoyan **por encima de los ojos** (1,694): la cara queda
libre. La capucha, en cambio, cubre toda la cabeza y la cara es la careta.

### 3.3 Torso (3 armaduras + 12 prendas)

| id | t | Tris | Y | Cobertura | Qué es |
|---|---:|---:|---|---|---|
| `chaleco_cuero` | 0 | 376 | 1.088–1.502 | chest, stomach | dos cascaras (vientre y pecho), cordones y remaches |
| `peto_placas` | 1 | 468 | 1.062–1.512 | chest, stomach, arms | peto, plackart, gorjal y una hombrera por hombro |
| `placas_soldadas` | 2 | 492 | 1.060–1.516 | chest, stomach, arms | sobrepecho de chatarra, hombreras de dos lamas y cordón de soldadura |
| `poncho_<facción>` | 0 | 320 | 1.066–1.536 | chest, stomach | poncho cerrado, ruedo y cuello de facción |
| `ruana_<facción>` | 0 | 400 | 1.056–1.536 | chest, stomach | ruana abierta de tres paneles (espalda y dos delanteros) con flecos |

### 3.4 Piernas (3 armaduras + 6 prendas)

| id | t | Tris | Y | Qué es |
|---|---:|---:|---|---|
| `quijotes_cuero` | 0 | 368 | 0.556–0.996 | musleras de cuero, correa de rodilla y hebillas |
| `grebas_chatarra` | 1 | 456 | 0.262–0.566 | canillera, placa delantera, rodillera y correas |
| `placas_pierna` | 2 | 488 | 0.276–1.020 | muslera, **rodillera de óxido**, canilla y dos tassets de la cadera |
| `pantalon_<facción>` | 0 | 480 | 0.290–1.038 | cintura, dos perneras hasta el tobillo y bajo de acento |

### 3.5 Pies (3 calidades)

| id | t | Tris | Y | Qué es |
|---|---:|---:|---|---|
| `sandalias` | 0 | 120 | 0.002–0.097 | suela de cuero, cuatro tiras y tobillera |
| `botas` | 1 | 336 | 0.000–0.238 | pie y caña de cuero, suela oscura |
| `botas_placa` | 2 | 480 | 0.000–0.252 | bota, puntera de acero, empeine, canillera curva y remache |

### 3.6 Camisas (1 armadura + 6 prendas)

| id | t | Tris | Y | Qué es |
|---|---:|---:|---|---|
| `jubon_acolchado` | 1 | 468 | 1.070–1.508 | acolchado de hueso, refuerzo de cuero, botones y costura |
| `camisa_<facción>` | 0 | 448 | 1.066–1.508 | camisa de manga, cuello y bajo de acento |

Colores por facción (3 cada una, de `world_theme.json`):

| corto | facción | colores |
|---|---|---|
| `velados` | `procesion_del_clavo` | `#5B2A5E` morado, `#E7DCC4` hueso, `#8C1F1F` rojo seco |
| `toxicos` | `cortocircuito` | `#D7E021` ácido, `#1B1B1B` negro, `#E23C8C` magenta |
| `tandasur` | `arco_quemado` | `#D2621E` naranja quemado, `#141414`, `#EFE6D0` |
| `llano` | `guardia_del_llano` | `#A63C2E`, `#6B3F2A`, `#E0B36A` |
| `salineros` | `los_salineros` | `#E4DCC4`, `#26364F`, `#B08A4F` |
| `contaduria` | `la_contaduria` | `#46545F`, `#9AA7B0`, `#1E2429` |

### 3.7 Conjuntos completos (`meta.sets`)

| id | Facción | Cabeza | Torso | Camisa | Piernas | Pies |
|---|---|---|---|---|---|---|
| `harapiento` | Banda del Sur | casco_chatarra | chaleco_cuero | camisa_tandasur | quijotes_cuero | sandalias |
| `aduanero` | Contaduría | casco_placas | peto_placas | camisa_contaduria | grebas_chatarra | botas |
| `penitente` | Velados | capucha_mascara | placas_soldadas | camisa_velados | placas_pierna | botas_placa |
| `llanero` | Guardia del Llano | casco_placas | poncho_llano | camisa_llano | grebas_chatarra | botas |

## 4. Convención y montaje

```
1 unidad = 1 metro          origen en el suelo, entre los pies
20 huesos                   los del maniquí M0, mismos nombres y jerarquía
mira a −Z en Godot          (en Blender +Y; export_yup=True)
```

Cada GLB es **una pieza con su armature**: raíz `M0_Rig` → `Skeleton3D` →
`MeshInstance3D` con `Skin`. El skin tiene los 20 huesos; la pieza solo pesa los
suyos (`bones_used`) con **un hueso por trozo** (segmentos rígidos: el codo o el
hombro giran en bloque, sin artefactos de peso automático). Los **bind poses del
skin coinciden con los rests del cuerpo** (comprobado: deriva ≤ 2 mm), así que
al equipar no hay salto.

Montaje en Godot (lo que hace la suite):

```gdscript
var cuerpo := load("res://assets/models/armor/body_medio.glb").instantiate()
var skel := cuerpo.find_child("Skeleton3D", true, false) as Skeleton3D

var pieza := load("res://assets/models/armor/armor_peto_placas.glb").instantiate()
var malla := pieza.find_child("*", true, false) as MeshInstance3D   # la primera
malla.get_parent().remove_child(malla)
malla.transform = Transform3D.IDENTITY
skel.add_child(malla)
malla.skeleton = malla.get_path_to(skel)      # "../.." → el Skeleton3D del cuerpo
pieza.free()
```

Como los huesos se llaman igual y los rests son los mismos, la pieza cae en su
sitio (0 mm de deriva) y sigue la animación. Es el mismo contrato que
`WeaponVisual` con el arma.

Paleta (materiales planos, `M0_*` y `Fac_*`):

| Uso | Materiales |
|---|---|
| neutra | `M0_Skin`, `M0_Cloth`, `M0_Dark`, `M0_Leather`, `M0_Leather_d`, `M0_Rust`, `M0_Scrap`, `M0_Steel`, `M0_Steel_d`, `M0_Brass`, `M0_Bone`, `M0_Rope`, `M0_Accent` |
| facción | `Fac_<faccion>_1/2/3` (principal, secundario y acento) |

La armadura es neutra salvo la `capucha_mascara`, que usa la paleta de los
Velados (es una prenda de su rito).

## 5. Cómo se combinan (y por qué no se interpenetran)

**Bandas verticales** (`meta.slot_bands`, en Godot Y):

| slot | banda | qué ocupa |
|---|---|---|
| `head` | 1.50 – 1.95 | cráneo y cuello |
| `body` | 1.05 – 1.57 | cintura, pecho y hombros |
| `shirt` | 1.05 – 1.57 | capa interior del torso |
| `legs` | 0.24 – 1.055 | muslo, rodilla y canilla |
| `feet` | −0.01 – 0.25 | pie y tobillo |

Reglas de capas:

1. **`shirt` debajo de `body`**: la camisa mide 6–9 mm más que el cuerpo y el
   peto 10–18 mm más que la camisa; se pueden llevar juntos sin z-fighting.
2. **`body` no toca `legs`**: la armadura de torso más baja acaba en **1.060** y
   la de piernas más alta en **1.020** (hueco de **4,0 cm** en las 9 parejas). Si
   se cuentan también las prendas de tela (ruana 1.056 y pantalón 1.038), el
   hueco mínimo sigue siendo positivo: **1,8 cm**. El validador falla si no lo
   es.
3. **`feet` debajo de `legs`**: las botas suben a 0.238–0.252 y las grebas
   empiezan en 0.262; el solape de la caña (0.24–0.25) es el cuello de la bota
   bajo la greba, a propósito.
4. **`head` por encima del torso**: la capucha baja a 1.500 (esclavina sobre los
   hombros, hueso `chest`); los cascos, a 1.556–1.596.
5. **Cáscaras huecas**: cada pieza es una pared de 5–14 mm (superficie exterior
   + interior + bordes), nunca un sólido relleno. Por eso dos capas se pueden
   superponer sin que se vea el interior de la de fuera.

## 6. Validación

**`scripts/validate_armor_meshes.py`** (solo stdlib, **1.823 checks**, exit
0/1/2) abre cada GLB y lo mide:

- JSON válido (rechaza `NaN`/`Infinity`) y `meta` completo (5 slots, bandas,
  AABB del cuerpo, tolerancia 10 %, tope 500, paletas).
- **3 cuerpos**: 20 huesos con los nombres del maniquí, skin, 1.74–1.82 m, AABB
  igual al declarado y apoyo en el suelo.
- **Cada pieza**: id slug y único, slot/tier/kind válidos, `covers` coherente
  con su slot, `bones_used` dentro de los 20 huesos, `faction_palette` y
  materiales contra `world_theme.json`.
- **El GLB**: glTF 2, sin texturas, un skin con los 20 huesos, atributos
  `JOINTS_0`/`WEIGHTS_0`, triángulos del GLB = declarados y ≤ 500.
- **AABB**: coincide con el declarado (±1 cm), cae dentro del cuerpo ±10 % y
  dentro de la banda de su slot.
- **Cobertura**: ningún slot con menos de 3 piezas; `head`/`body`/`legs`/`feet`
  con tiers 0, 1 y 2; **body vs legs** con hueco > 0 (y ≥ 1 cm) en las 9 parejas.
- **Conjuntos**: 4 sets con los 5 slots y piezas existentes.

`--self-test` prueba **10 negativos** (id duplicado, 501 tris, AABB fuera,
slot inválido, paleta inventada, falta un cuerpo, pieza sin cobertura, set sin
slot, body/legs chocando y banda movida): los 10 fallan como deben.

**`game/scripts/test_armor_meshes.gd`** (**609 checks**) hace lo mismo desde
Godot, que es lo que consume el juego:

| Bloque | Qué comprueba |
|---|---|
| 1. metadatos | version, generador, unidades, convención, 5 slots, bandas, tope, tolerancia, 3 cuerpos, 4 conjuntos |
| 2. cuerpos | carga, `Skeleton3D` con 20 huesos, skin, alto 1.784 m, apoyo en y=0, ancho, AABB y tris de la tabla |
| 3. piezas | carga, skin, tris ≤ 500, materiales `M0_*`/`Fac_*` sin textura, AABB de la tabla, dentro del cuerpo ±10 %, dentro de su banda, `covers`, `bones_used`, y que la malla cuelgue de su `Skeleton3D` |
| 4. combinaciones | 3 armaduras de body y 3 de legs; hueco vertical mínimo (4,0 cm); las piernas usan las dos canillas |
| 5. conjuntos | los 4 sets montados sobre el cuerpo medio: 5 piezas colgando del **mismo** `Skeleton3D`, AABB intacto, **bind poses == rests** (≤ 2 mm) y torso/piernas sin solape; y el mismo set montado en las **3 complexiones** |

## 7. Las hojas (lo que se ve)

Una PNG por hoja en `docs/armaduras/`, con el nombre y los tris quemados en
cada celda. Cada figura lleva el cuerpo medio (o el que pida la hoja) y la pieza
importada del GLB.

![cabeza](armaduras/hoja_head.png)

`hoja_head.png` — los tres cascos en primer plano: se ve la **cara libre** bajo
el fleje remachado (chatarra), el **nasal y las carrilleras** (placas) y la
**careta con ranuras** dentro de la capucha morada.

![conjunto](armaduras/hoja_conjunto.png)

`hoja_conjunto.png` — arriba, los cuatro conjuntos completos de frente
(harapiento, aduanero, penitente y llanero); abajo, el penitente girado 45°,
90° y 180° para comprobar el volumen, la espalda y que las capas no se
atraviesan.

El resto:

- `hoja_body.png` — los 3 petos y las 12 prendas de torso (ponchos y ruanas).
- `hoja_legs.png` — quijotes, grebas y placas + los 6 pantalones.
- `hoja_feet.png` — sandalias, botas y botas con placa, en plano corto.
- `hoja_shirt.png` — el jubón acolchado y las 6 camisas.
- `hoja_ropa_base.png` — las 4 prendas × 6 facciones (una fila por prenda).
- `hoja_cuerpos.png` — las 3 complexiones, para comparar el grosor.

## 8. Qué es medido y qué es diseño

| Pieza | Estado | Evidencia |
|---|---|---|
| 20 huesos, nombres, jerarquía y rests | **medido** | `blender/make_m0_mannequin.py` (el rig que usan los clips) |
| Altura 1,79 m, hombros ±0,22, cintura 1,05, pecho 1,30–1,50, cráneo 1,58–1,79 | **medido** | el mismo maniquí, que sale de `docs/anim-mesh.md` |
| 5 slots (`head/body/legs/feet/shirt`) y su semántica | **medido** | `long.slot` (enum `AttachSlot`) → `armors.json`, `docs/m1-equipo.md` §5 |
| Tres calidades por slot (0, 1, 2) | **diseño** | la escalera de armadura es un entero 0–100 (`docs/m1-armor-grades.md` §2.1); los tiers son nuestra agrupación |
| 3 colores por facción | **medido** | `world_theme.json` (paleta de las 6 facciones pedidas) |
| Forma de cada pieza (domos, placas, poncho, ruana, botas) | **diseño** | geometría propia; no existe malla de origen que copiar |
| Cobertura por grupos (`chest`, `stomach`, `arms`, `legs`, `forelegs`) | **vocabulario medido**, asignación **de diseño** | `coverage_groups` de `armors.json`; qué cubre cada pieza lo decidimos aquí |
| Presupuesto ≤ 500 tris y cotas de Y | **de diseño** | topes de la fábrica; el validador los vigila |
| Contacto fino (que la tela no roce la piel) | **no medido** | el AABB está dentro del ±10 %; el contacto local no se comprueba |

## 9. Límites

1. **Ropa de talla única.** Las prendas están modeladas para el cuerpo *medio*.
   Las complexiones extremas (±8 %) entran en la tolerancia del ±10 % y el
   AABB no se sale, pero el **contacto local** (hombro del robusto, cintura del
   delgado) no está medido: puede rozar. Generar una variante por complexión es
   multiplicar por 3 las 24 prendas; queda para cuando el juego elija cuerpo.
2. **Sin texturas ni UVs.** Color plano por material; una pieza tiene 1–4
   materiales. No hay desgaste, manchas ni costuras pintadas.
3. **Segmentos rígidos.** Cada trozo va a un solo hueso: el codo y el hombro
   giran en bloque. Es el look barato del maniquí M0 y evita artefactos, pero no
   hay deformación suave.
4. **El poncho y la ruana se pesan al `chest`.** Al levantar los brazos, el
   brazo puede atravesar la tela. No hay simulación de tela ni huesos de falda.
5. **Sin LOD ni morphs.** 120–492 tris por pieza no los piden.
6. **Sin animación de vestirse** ni estado "guardado en la mochila": la pieza
   aparece montada y desaparece.
7. **Nada de animales, prótesis ni armas**: esta fábrica es solo cuerpo, ropa y
   armadura humana. Las prótesis tienen su carril (`docs/m1-protesis.md`).
8. **El juego todavía no las equipa.** Falta el carril de montaje en la arena
   (equivalente a `WeaponVisual`): leer `armor_meshes.json`, elegir pieza por
   slot/calidad y colgarla del `Skeleton3D` como hace la suite. Hoy el catálogo
   es datos + mallas + pruebas.
9. **Los tiles de `tier` no son la calidad 0–100.** Un `armor_instance` de
   `armor_grades.json` puede ser de cualquier nivel; el `tier` de la malla es
   una agrupación visual (chatarra / placas / soldado) y no hay (todavía) una
   regla que ate nivel → malla.

## 10. Trampas de esta fábrica (para no repetirlas)

- `Skin.get_bind_pose()` en Godot devuelve la matriz **inversa** del bind; hay
  que invertirla antes de compararla con `get_bone_global_rest` (lo hace
  `_deriva_bind` en la suite).
- El importador glTF deja los objetos en **modo cuaternión**: para girar una
  figura hay que fijar `rotation_mode = "XYZ"` antes de tocar `rotation_euler`
  (lo hace `render_armor_sheet.py`).
- El addon **BlenderMCP** deja un `Icosphere` suelto en cada
  `import_scene.gltf`; la herramienta de render lo descarta (malla sin padre).
- Tras regenerar los GLB hay que reimportar en Godot
  (`--headless --editor --quit`), como con el maniquí y las armas.
- La cámara de las hojas está en **+Y** y la derecha de la pantalla es **−X**:
  la primera celda va al +X para salir a la izquierda.
