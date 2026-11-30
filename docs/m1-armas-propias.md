# M1 — armas propias: 7 mallas low-poly medidas

> **Carril BY.** Familia de armas **propias** para el juego, generadas por script
> en Blender, exportadas como GLB separados y con metadatos medidos. No se copia
> ninguna malla del juego de origen (regla 1 de `CLAUDE.md`): de allí solo se
> usan **números**, y los de la katana vienen de `docs/anim-mesh.md` §4.

## 1. Qué hay

| Arma | Tipo | Largo total | Hoja | Ancho de hoja | Tris | Fichero |
|---|---|---|---|---|---|---|
| `katana` | espada | **1.246 m** | 0.968 m | 4.5 cm | **152** | `weapon_katana.glb` |
| `espada_recta` | espada | 1.078 m | 0.897 m | 4.8 cm | 176 | `weapon_espada_recta.glb` |
| `machete_peinilla` | machete | 0.640 m | 0.500 m | **6.6 cm** | 196 | `weapon_machete_peinilla.glb` |
| `cuchillo` | cuchillo | 0.298 m | 0.190 m | 3.0 cm | 132 | `weapon_cuchillo.glb` |
| `navaja` | plegable | 0.220 m | 0.102 m | 1.8 cm | 124 | `weapon_navaja.glb` |
| `maza` | contundente | 0.600 m | — | 7.6 cm (cabeza) | 136 | `weapon_maza.glb` |
| `palo` | palo | 0.760 m | — | 3.1 cm | 64 | `weapon_palo.glb` |

Todas por debajo de **300 tris** y con la **paleta del maniquí** (`M0_Steel`,
`M0_Edge`, `M0_Grip`, más `M0_Wood` y `M0_Brass` para las cachas de madera y los
pasadores, creados con el mismo helper). Materiales planos, sin texturas ni UVs.

La **katana es la misma pieza del maniquí**: se importan los helpers, la paleta y
`KATANA` de `blender/make_m0_mannequin.py` y se copian sus anillos, así que mide
lo mismo (1.246 m, 152 tris, hoja 4.5 cm, guarda 11 cm). Aquí solo cambia el
origen (la culata del mango en `y=0`) y el signo del filo.

## 2. Comandos

```bat
:: 1. genera los 7 GLB y game/data/weapon_meshes.json
"%USERPROFILE%\rea-tools\blender\blender.exe" -b -P blender\make_weapons.py

:: 2. hojas de contactos (3 vistas por arma) en docs/armas/
"%USERPROFILE%\rea-tools\blender\blender.exe" -b -P blender\render_weapons.py
::   ... solo algunas:  -- --only katana,maza

:: 3. valida el JSON y mide los GLB (stdlib, exit 0/1)
python scripts\validate_weapon_meshes.py

:: 4. suite de Godot (carga cada GLB y lo cruza con el JSON)
re.cmd game -Test          :: cuando el coordinador añada la suite a game.ps1
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_weapon_meshes.gd
```

**Nombre de la suite para `scripts/game.ps1`: `test_weapon_meshes.gd`** (no se
edita aquí). El validador ya está dentro de `scripts/validate_all.py`
(“mallas de arma”).

## 3. Convención del arma (la que llega al GLB)

```
origen  = empuñadura (base del pomo / culata), NO el centro del arma
+Y      = hacia la punta
+Z      = hacia el filo (en las contundentes, hacia el frente)
metros, escala 1, sin rotaciones ni escalas de nodo
```

Cómo se consigue: Blender trabaja Z-up y el exportador glTF lleva
`(x, y, z)_blender -> (x, z, -y)_gltf`. Por eso la hoja se modela en **+Z**
(→ +Y en Godot) y el filo en **−Y** (→ +Z en Godot). El origen se deja en la
culata (`z=0` en Blender, `y=0` en Godot) con `a_cota_cero()`.

Cada arma trae en el JSON:

| Campo | Qué es |
|---|---|
| `total_length_m` | AABB en Y del GLB (lo que mide el arma de punta a culata) |
| `blade_length_m` | de la guarda/virola a la punta (0 en maza y palo) |
| `blade_width_m` | ancho máximo de la hoja (en maza, la cabeza) |
| `tris` | triángulos del GLB (los mismos que cuenta Godot) |
| `grip_offset` | punto de agarre en espacio del arma: `[0, y, 0]` |
| `grip_rotation_deg` | giro Euler XYZ que lleva `+Y` del arma a la pose de la mano (la katana usa **−140°**, la misma del maniquí) |
| `parts` | piezas con su **pivote**: hoja, guarda, mango, virola, cabeza… |
| `materials` | materiales `M0_*` que usa |

En la **navaja** los pivotes importan: `hoja` y `cachas` son **nodos distintos**
del GLB, y el nodo `hoja` tiene su origen en la **bisagra** (`y=0.118`) para
poder girarla con una animación sin tocar las cachas. La hoja se exporta
**abierta** (0.22 m) para que el AABB sea el del arma en uso; cerrada vuelve a
los 0.118 m de las cachas.

## 4. Diseño de cada arma

- **katana** — medidas **medidas** (`docs/anim-mesh.md` §4: 20 katanas de
  1.18–1.27 m, hoja 4.3–4.7 cm, guarda 10.1–11.6 cm). Sori de 3 cm, kissaki,
  tsuba octogonal de 11 cm y tsuka de 26 cm con pomo.
- **espada_recta** — hoja recta de 0.90 m y 4.8 cm, sección de bisel plano con
  lomo grueso, guarda en cruz de 15 cm y pomo. Proporción de espada de una mano.
- **machete_peinilla** — la pieza colombiana que faltaba: **0.50 m de hoja y
  6.6 cm de ancho máximo** (relación 7.6), pero con forma de peinilla y no de
  cuchillo grande: el **vientre** (la masa) cae al **75 %** de la hoja, el filo
  sube en línea suave desde z=+0.025 hasta +0.055, el **lomo va casi recto**
  hasta 3/4 y solo se curva al final (+5.4 cm) para encontrarse con el filo, y
  la **punta es roma** (1.2 cm de frente, sobre el filo, sin simetría de lanza).
  El eje recorre **4.6 cm** en z: curva suave, no sable. Cachas de madera de
  13 cm y virola de acero.
- **cuchillo** — hoja de 19 cm y 3 cm con punta caída, mango de madera y
  virola. Es el arma de la mochila, no de la mano en el combate.
- **navaja** — plegable: cachas de 12 cm con pasador de latón y hoja de 10.2 cm
  con punta de lanza; bisagra marcada para animar la apertura.
- **maza** — 0.60 m: mango de madera, virola y cabeza facetada de 8 caras de
  7.6 cm.
- **palo** — 0.76 m de madera con empuñadura de cuero de 17.5 cm y punta algo
  más gruesa.

Las proporciones de las seis últimas son **diseño** (el juego de origen no las
tiene): lo medido es la katana y los topes de presupuesto (tris, largo, ancho de
hoja) que vigila el validador.

## 5. Hojas de contactos

Cada arma tiene su hoja en `docs/armas/weapon_<id>_hoja.png`, con tres paneles y
una nota quemada (nombre, largo y tris):

| Panel | Qué muestra |
|---|---|
| `perfil` | ortográfica, **escala fija de 1.45 m de alto** para todas: la familia se compara de un vistazo. El **filo mira a la derecha** (Godot +Z) y una **regla de 1 m con marcas de 5 cm** da la escala. |
| `3/4` | perspectiva encuadrada al arma: volumen, filo y guarda. |
| `punta` | macro del último tramo: punta, bisel y lomo. |

La navaja lleva un cuarto panel **`plegada`**: la hoja girada **180° sobre el
eje de la bisagra** y separada 1.4 cm en X (el grueso de las cachas), de modo
que queda **paralela a la empuñadura y apoyada en su cara**. Eso demuestra que
el pivote está donde dice el JSON: si estuviera en otro sitio, la hoja no
cerraría sobre las cachas.

![katana](armas/weapon_katana_hoja.png)

![machete_peinilla](armas/weapon_machete_peinilla_hoja.png)

El resto: `docs/armas/weapon_espada_recta_hoja.png`,
`weapon_cuchillo_hoja.png`, `weapon_navaja_hoja.png`, `weapon_maza_hoja.png`,
`weapon_palo_hoja.png`.

## 6. De la malla al arma del catálogo

`weapon_meshes.json` no solo lista las 7 mallas: trae la tabla
**`assignments`** que lleva cada tipo jugable de `game/data/weapons.json` a una
malla, por categoría y con excepciones:

| Categoría | Malla |
|---|---|
| `katanas` | `katana` (6 tipos) |
| `sabre` | `espada_recta` |
| `hackers` | `machete_peinilla` (los cleavers son machetes) |
| `blunt` | `maza` |
| `polearm` | `palo` |
| `heavy` | `maza` |

Excepciones: `iron_stick` y `staff` van a `palo`; `naginata_katana` a `katana`;
`jitte` y `heavy_jitte` a `maza`. **34 de 34 armas jugables con malla** tienen
asignación; `fists` y `fists_robo` están en `meta.no_mesh` (arma desnuda) y
cualquier tipo sin malla cae a `meta.default_mesh` (`katana`).

## 7. Validación

**`scripts/validate_weapon_meshes.py`** (stdlib, 450 checks, exit 0/1) abre cada
GLB y lo mide: cabecera `glTF` v2, sin texturas, triángulos del GLB iguales a
los declarados y ≤300, AABB en Y igual al largo declarado (±2 cm), origen en la
empunadura, punta en +Y, medidas dentro de rango por arma, nodos de la navaja
con su pivote y el cruce completo con `weapons.json`. También comprueba que no
haya nombres de marcas ni del juego de origen en ids, ficheros ni piezas.

El **filo en +Z no se puede probar con el AABB**, así que se mide la sección del
primer anillo de la hoja: en el filo el bisel es largo (el vértice está a 17 mm
de sus vecinos en la katana) y en el lomo la cara es corta (4 mm). Si alguien
gira la hoja, la relación se invierte y el validador falla.

La **forma de la peinilla** también se mide, sobre los anillos de la hoja: el
ancho máximo tiene que ser el declarado (6.6 cm), el vientre tiene que caer al
**68–82 %** de la hoja y el eje solo puede desviarse **3–5 cm** del recto
(hoy 4.6 cm). Así una hoja que vuelva a parecer un cuchillo recto no pasa.

**`game/scripts/test_weapon_meshes.gd`** (152 checks) hace lo mismo desde Godot,
que es lo que de verdad consume el juego: carga cada GLB como `PackedScene`,
calcula el AABB con las transformaciones de nodo, cuenta triángulos, comprueba
que los materiales son `M0_*` sin textura (`albedo_texture == null`), que la
hoja es plana (ancho en Z, grosor en X) y que la navaja tiene `hoja`/`cachas`
con la hoja pivotando en la bisagra, además de la cobertura de `weapons.json`.

## 8. Qué falta

1. **Consumirlas en el juego.** Hoy el rig y la arena siguen usando la katana
   del maniquí; `equipment.gd` y `fighter.gd` no leen `weapon_meshes.json`. El
   siguiente paso es un `weapon_visual.gd` que instancie
   `weapon_<assignments[tipo]>.glb` en el `BoneAttachment3D` del hueso `hand.R`
   con `grip_offset` y `grip_rotation_deg`.
2. **Animar la navaja**: el pivote está, falta el clip de apertura/cierre y
   decidir si se abre al desenvainar.
3. **Empuñadura por arma**: `grip_rotation_deg` es una pose de reposo razonable,
   no la transición desde el clip de ataque.
4. **Variedad de materiales**: la paleta es la del maniquí; las gradas de arma
   (`weapon_grades.json`) podrían teñir la hoja por fabricante.
5. **Sin LODs**: 64–176 tris por arma no lo piden.
