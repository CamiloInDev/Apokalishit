# Mallas de Kenshi — prueba de concepto: de `.mesh` a OBJ para medir

> **Carril AC (spike).** Demuestra que una malla `.mesh` de OGRE (Kenshi o sus
> mods) se puede leer **sin Blender, sin assimp y sin herramientas de OGRE**,
> volcarla a OBJ y medir largo, ancho de hoja y guarda de una katana.
>
> **Esto NO es contenido del juego.** La malla se lee en local y el volcado va a
> `re/kenshi/reference/mesh/`, que está en `.gitignore` (`.gitignore:17`,
> `re/*/reference/`). No se commitea, no se copia a `game/assets` y nada de este
> camino lo consume el juego. Ver §6.
>
> Última pasada: 2026-11-29. Rama `lane-ac`.

## 1. Qué hay

| Pieza | Qué hace |
|---|---|
| `scripts/ogre_mesh.py` | parser de `MeshSerializer` (`v1.8`, `v1.40`, `v1.100`) + volcado OBJ + JSON de medidas |
| `scripts/test_ogre_mesh.py` | test standalone (stdlib), 75 checks; sin Kenshi sale 0 con "no disponible" |
| `re/kenshi/reference/mesh/*.obj` + `*.json` | volcado local, **ignorado por git** |

```bat
:: una malla (OBJ en metros + JSON) -> re\kenshi\reference\mesh\
python scripts\ogre_mesh.py "C:\...\Kenshi\data\items\weapons\mesh\katana04F_bare.mesh"

:: un directorio entero, primeras N
python scripts\ogre_mesh.py "%K%\data\items\weapons\mesh" --limit 20

:: sin OBJ, solo medidas
python scripts\ogre_mesh.py <malla> --no-obj

:: otra carpeta de salida
python scripts\ogre_mesh.py <malla> --out re\kenshi\reference\mesh

python scripts\test_ogre_mesh.py
== OGRE MESH OK == (75 checks)
```

## 2. Qué se puede leer

Los `.mesh` son chunks con cabecera de 6 bytes (`uint16 id` + `uint32 longitud`
que incluye la cabecera). Lo que el parser interpreta:

| chunk | contenido | estado |
|---|---|---|
| `0x1000` | `[MeshSerializer_v1.8]` / `v1.100` … | leído (versión) |
| `0x3000` | `uint8 skeletallyAnimated` + contenido | leído |
| `0x4000` | submesh: material (string), `shared`, nº índices, índices | leído |
| `0x4010` | operación (`4` = lista de triángulos) | leído |
| `0x4100` | asignación vértice→hueso: `uint32` vértice, `uint16` hueso, `float` peso | leído (informativo) |
| `0x5000` | geometría: `uint32` nº vértices + declaración + buffers | leído |
| `0x5100`/`0x5110` | declaración: `source, tipo, semántica, offset, índice` (10 bytes) | leído |
| `0x5200`/`0x5210` | vertex buffer: `bind`, `stride`, datos crudos | leído |
| `0x6000` | `.skeleton` vinculado (string) | leído |
| `0x9000` | bounds: min(3), max(3), radio | leído y **cruzado** con el AABB |
| `0xA000`/`0xA100` | nombre de cada submesh | leído |
| `0xC000` | niveles de LOD | se salta |

De la declaración se aprovechan **posición, normal, UV0 y tangente** (la
tangente se lee pero no se exporta). El JSON lleva:

```json
{"file": "...", "vertices": 852, "triangles": 284,
 "aabb": {"min": [...], "max": [...], "size": [...], "size_m": [...]},
 "materials": ["StaticObject"],
 "profile": {"axis": "y", "slices": 24, "max_width_m": 0.1014,
             "median_width_m": 0.0474, "widths_m": [[...], ...]},
 "submeshes": [{"name": "submesh0", "material": "...", "triangles": 284, ...}],
 "bounds_file": {"min": [...], "max": [...], "radius": 10.27}}
```

**Lo que no se lee** (y no hace falta para medir):

- `.material` / `.program` / texturas `.dds`: sin ellos la malla se ve gris.
  No se resuelven rutas ni shaders.
- animaciones de morph/pose dentro del `.mesh` (`0xB4xx`, `0xB5xx`), edge lists
  (`0xB0xx`) y LODs (`0xC000`): se saltan por longitud.
- colores de vértice (se leen como bytes, no se exportan) y los pesos de hueso
  no se vuelcan al OBJ (para eso haría falta el `.skeleton`, §7).

### 2.1 Dos trampas del formato, ya resueltas

1. **El `offset` del elemento de vértice son 2 bytes, no un `size_t`.** OGRE en
   x64 escribe 20 bytes por elemento; los `.mesh` de Kenshi, 10:
   `uint16 source, uint16 tipo, uint16 semántica, uint16 offset, uint16 índice`.
   Se comprobó con la declaración real (posición 0, normal 12, UV 24, tangente
   32 sobre un stride de 44) y con el tamaño declarado de cada chunk, que cuadra
   al byte. El parser acepta también la variante de 20 por si aparece.
2. **En v1.8 (y v1.40) las longitudes de `0x3000` y `0x4000` vienen cortas.**
   `katana05_bare.mesh` declara 57114 bytes de submesh donde hay 57216, y
   `female_skeleton.mesh` declara 1.489.546 bytes de contenido donde hay
   1.489.711 (165 más). Por eso el recorrido es **estructural** (por chunks y
   campos, no por longitud declarada) y el parser avisa en `warnings`. Las
   longitudes de geometría (`0x5000`, `0x5100`, `0x5200`) sí son fiables.

Con eso, **554 de 554** mallas parseadas sin fallo: las 394 del Workshop
(`233860`), las 88 de `data\items\weapons\mesh` y 72 de
`data\character\meshes`. Versiones vistas: 1.8 (7), 1.40 (105) y 1.100 (282)
en el Workshop.

## 3. Pipeline

```
.mesh (Kenshi, local)  →  ogre_mesh.parse_mesh  →  MeshData
                                                  ├─ .obj  (metros, para mirar en Blender)
                                                  └─ .json (medidas)
```

- **Escala del OBJ:** `--scale 0.1` por defecto, es decir, el OBJ sale en
  **metros** (1 u de Kenshi = 0.1 m; es la convención del proyecto, ver
  `docs/referencia-kenshi.md` §2, no un dato del fichero). Con `--scale 1` sale
  en unidades del juego.
- **Ejes:** se copian tal cual del espacio local de la malla (las armas tienen
  el eje largo en **Y**). Blender, al importar OBJ con sus valores por defecto
  (*forward* −Z, *up* Y), lo gira a su Z-up: la pieza se ve de pie, con la hoja
  hacia arriba. No se reorienta nada en el fichero.
- **Blender:** `File > Import > Wavefront (.obj)`. Como no hay materiales, se ve
  gris; para mirar la forma es suficiente. El OBJ lleva `o`/`g`/`usemtl` por
  submesh (los nombres salen de `0xA000`: `submesh0`, `submesh1`…).
- **Herramientas de terceros** (`assimp export`, `OgreMeshUpgrader` +
  *blender2ogre*): siguen siendo una alternativa válida, pero aquí no están
  instaladas y este spike no las necesita. El parser es stdlib pura.

Medir sin exportar es igual de fácil:

```python
import sys; sys.path.insert(0, "scripts")
import ogre_mesh as om
m = om.parse_mesh(r"...\katana04F_bare.mesh")
print(m.stats()["aabb"]["size_m"], m.stats()["profile"]["max_width_m"])
```

## 4. Resultado medido

Con 1 u = 0.1 m, las 20 mallas de katana de `data\items\weapons\mesh`:

| malla | versión | v/tri | largo | hoja | guarda |
|---|---|---|---|---|---|
| `katana04F_bare` | 1.100 | 852 / 284 | **1.226 m** | 4.7 cm | 10.1 cm |
| `katana04R_bare` | 1.100 | 804 / 268 | 1.226 m | 3.8 cm | 10.4 cm |
| `katanaS_bare` | 1.100 | 498 / 166 | 1.182 m | 4.7 cm | 10.1 cm |
| `katana05_bare` | 1.8 | 984 / 328 | 1.269 m | 4.3 cm | 11.4 cm |
| `katana06_bare` | 1.8 | 846 / 282 | 1.264 m | 4.3 cm | (pomo)* |
| `katana07_bare` | 1.8 | 822 / 274 | 1.271 m | 4.3 cm | 11.6 cm |
| `katana04F` / `04FX` | 1.100 | 1230 / 410 · 1590 / 530 | 1.232 / 1.371 m | 4.7 cm | 10.1 cm |
| `katana05` / `07` | 1.8 | 942 / 314 · 720 / 240 | 1.284 / 1.282 m | 5.4 cm | 11.4 / 11.6 cm |
| `*_sheath` (4) | — | 366–426 / 122–142 | 0.91–0.96 m | — | — |

\* el perfil por franjas es una heurística: en `katana06_bare` la franja más
ancha cae en el pomo y no en la tsuba. La medida de **largo** no depende de
ella; la de guarda sí.

Lo que dicen estos números:

- **1.18–1.37 m de largo total** y **0.91–1.13 m de hoja** (de la guarda a la
  punta). Es un orden de magnitud razonable para una katana de Kenshi: el juego
  estiliza el arma, no es una katana real de 1.0 m.
- **Hoja de 3.8–5.5 cm de ancho y ~0.6 cm de grosor** en las `_bare`; tsuba de
  10–11.6 cm. El JSON trae la sección por franjas (`profile.widths_m`) para
  poder mirarla: el salto entre franja y franja es el sitio de la guarda.
- **Cruce con el FCS:** `reach` de la katana = 21 y la fórmula medida da
  `reach_m = 0.05 × 21 = 1.05 m` (`docs/m1-dano.md`). Nuestra hoja mide
  0.91–1.13 m: el FCS y la malla cuadran dentro del ±10 %, y las dos vías
  sostienen 1 u = 0.1 m. No se cierra más porque no se sabe si `long.length`
  incluye el mango.
- **El AABB calculado cuadra con el chunk `0x9000` del fichero** al 1e-3 en las
  tres katanas y en la porra: los vértices se leen bien (no hay desalineación
  de stride ni de declaración). Es el check más fuerte del test.

## 5. Test

```bat
python scripts\test_ogre_mesh.py
== OGRE MESH OK == (75 checks)
```

Comprueba: una malla sintética v1.100 (4 vértices, 2 triángulos, material,
nombre de submesh, bounds, declaración pos/normal/uv) y su OBJ/JSON; que
strip y fan se cuenten bien; que la cabecera mala y el fichero truncado fallen;
v1.8; tres mallas reales (una katana v1.100, otra v1.8 y una porra) con
vértices, triángulos y AABB > 0, AABB == bounds del fichero, largo 0.5–2 m y
guarda/hoja en rango; una malla con huesos y LOD (`Human Male_LEFT_LEG.mesh`)
que se recorre entera; y el volcado real a `re/kenshi/reference/mesh/`.

Sin Kenshi, el bloque real se salta y sale **0** con "no disponible": no es un
fallo, es que no hay nada que medir. `KENSHI_DIR` apunta a otra instalación.

## 6. Licencia y uso

- Las mallas son de **Kenshi** (y de mods de terceros del Workshop `233860`).
  No se redistribuyen: ni el `.mesh`, ni el OBJ, ni el JSON derivado.
- El volcado vive en `re/kenshi/reference/`, ignorado por git. Comprobado:
  `git check-ignore re/kenshi/reference/mesh/katana04F_bare.obj` →
  `.gitignore:17:re/*/reference/`.
- **Nada de esto entra en el juego.** El parser es una herramienta de medida:
  `game/` no lo importa y el OBJ no se copia a `game/assets`.
- Lo que sí se puede usar es lo de siempre: **números**. Largo, ancho de hoja,
  ancho de guarda y posición de la tsuba, como los de §4.

## 7. Qué falta

1. **Segmentar hoja/mango/guarda.** Hoy el perfil por franjas es una heurística
   (una franja de 1/24 del largo). Un corte de verdad necesita componentes
   conexas o separar por material; con eso la guarda saldría sola y el largo de
   hoja dejaría de depender de la franja.
2. **Pesos y esqueleto.** Se leen las asignaciones vértice→hueso, pero no se
   cruzan con el `.skeleton` (matrices de bind, límites por hueso). Si la
   katana tiene que orientarse en la pose (el `BoneAttachment3D` que
   `docs/anim-retarget.md` §7 deja pendiente), este es el camino: sacar el
   hueso del arma y su transformación de bind del `.mesh`/`.skeleton`.
3. **glTF.** Se escribe OBJ, que abre cualquier cosa. Un `.gltf` con normales y
   tangentes sería mejor para Godot/Blender sin pasar por el importador de OBJ;
   son ~60 líneas de escritor y no hacía falta para medir.
4. **Materiales y texturas.** Sin `.material` no hay color; resolverlo es más
   trabajo (rutas de `.dds`, técnicas, sombreadores de Kenshi) y no aporta a la
   medida.
5. **LODs y morphs.** Se saltan. Si algún día se quiere la malla más barata o
   una cara animada, están en `0xC000`/`0xB5xx`.
6. **Escala.** 1 u = 0.1 m es una decisión del proyecto, no del fichero. La
   malla sola no la demuestra; la sostienen la estatura del `.skeleton` y el
   cruce con `reach` (§4).
