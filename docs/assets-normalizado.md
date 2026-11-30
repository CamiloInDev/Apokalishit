# Normalización de kits externos (escala, pivote y orientación)

> **Carril BZ.** Herramienta reproducible para meter packs de terceros en el
> juego sin retoques a mano. No importa nada de Kenshi: las mallas de referencia
> solo se **miden** (0,1 m por unidad de Kenshi), nunca se copian. Última
> pasada: 2026-11-29, Blender 5.2.5.

## 1. Por qué normalizar

Los packs gratuitos (kkyqr, Kenney, Avramania, KayKit, Poly Haven…) no comparten
convenciones. En el mismo lote puedes encontrar:

| Problema | Ejemplo real de esta prueba |
|---|---|
| escala en cm | la puerta sintética mide 210 unidades de alto → ×0,01 |
| escala mayor que 1 | la caja de Poly Haven estaba a 0,35 m y se pidió 0,55 → ×1,573 |
| pivote en el centro | el barril venía centrado en Y: la base quedaba a −0,0066 m |
| origen lejos del objeto | el prisma sintético tenía el pivote a 1 m en X y 3 m en Z |
| frente distinto | el prisma miraba a −X; el barril y la caja, a −Y |
| ejes distintos | glTF es Y-up; Blender, Z-up; Godot, Y-up con frente −Z |
| basura del importador | el glTF del maniquí crea un `Icosphere` como *forma de hueso* |

El juego trabaja en **1 unidad = 1 metro** y mira a **−Z**. El original de
Kenshi usa **0,1 m por unidad**, pero eso es solo para medir la referencia
(`docs/anim-mesh.md` §3); aquí no hay ningún factor fijo: la escala sale de la
altura o el ancho **declarado** para cada pieza.

## 2. Qué hace `blender/kit_normalize.py`

Para cada fuente (GLB, GLTF, OBJ o FBX; fichero o carpeta):

1. **Importa** con Blender. GLTF/GLB con `disable_bone_shape=True` para que el
   `Icosphere` de forma de hueso no contamine el AABB.
2. **Mide** el AABB en el mundo sumando todas las mallas.
3. Calcula una **escala uniforme**: `objetivo / extensión` en el eje pedido
   (alto = Z de Blender; ancho = X). Nunca escala por ejes.
4. **Orienta**: gira sobre el eje vertical para que el frente declarado quede en
   **+Y de Blender**, que al exportar con `export_yup` cae en **−Z de glTF**.
   `-y` (frente de Blender) → 180°, `-x` → −90°, `+x` → 90°, `+y` → 0°.
5. **Apoya y centra**: traslada para que el centro de la base del AABB quede en
   el origen. El nodo raíz `<nombre>_pivot` se crea en (0, 0, 0).
6. **Hornea** la transformación en las mallas estáticas. En mallas con armature
   no se hornea (rompería el skinning): se transforma el nodo raíz y se anota el
   aviso en el manifest.
7. **Exporta** GLB con el mismo nombre + `_norm` (`puerta_norm.glb`). Materiales
   y texturas se exportan embebidos; no se tocan UV ni topología.
8. **Verifica de verdad**: vuelve a importar el GLB exportado y mide otra vez.
   El AABB "después" del manifest es el del **roundtrip**, no una cuenta a mano.
9. **Escribe `manifest.json`** con fuente, hash SHA-256, AABB antes/después,
   escala, giro, triángulos y avisos.

### Convención de ejes

```
Blender (autoría, Z-up)      glTF / Godot (Y-up)
      +Z arriba          →          +Y arriba
      +Y "frente"        →          -Z frente   (lo que usa el juego)
      +X derecha         →          +X derecha
```

El maniquí propio (`game/assets/models/m0_mannequin.glb`) ya mira a +Y en
Blender: su `facing` es `+y` y el giro aplicado es 0°. Los packs externos suelen
mirar a −Y (frente de Blender), así que por defecto se les aplica 180°.

## 3. Uso

```bat
:: normalizar un lote
<blender> -b -P blender\kit_normalize.py -- ^
  --input re\kits\reference\sources ^
  --recursive ^
  --targets blender\kits\targets.json ^
  --out re\kits\reference\normalized ^
  --manifest blender\kits\manifest.json

:: auditar el lote (falla si se sale de rango)
<blender> -b -P blender\kit_audit.py -- re\kits\reference\normalized --manifest blender\kits\manifest.json

:: validar el manifest sin Blender
python scripts\validate_kit_manifest.py
```

`--input` admite varias rutas y carpetas. `--recursive` recorre subcarpetas;
`--default-height 1.0` cubre stems sin objetivo. Si dos fuentes comparten stem,
el lote se aborta (colisionarían los `_norm.glb`).

### JSON de objetivos

La clave es el **stem** del fichero (sin extensión); `*` es el comodín:

```json
{
  "m0_mannequin":       {"target_height_m": 1.79, "facing": "+y"},
  "wooden_crate_01_1k": {"target_height_m": 0.55, "facing": "-y"},
  "synthetic_door_prism": {"target_height_m": 2.1, "facing": "-x"},
  "*":                  {"target_height_m": 1.0}
}
```

- `target_height_m` **o** `target_width_m` (uno de los dos; la escala es
  uniforme, no se estira).
- `facing`: hacia dónde mira la fuente **ya importada en Blender** (`-y`, `+y`,
  `-x`, `+x`). No se detecta solo: es una declaración. Si un pack mira a otra
  dirección, se corrige aquí.
- La orientación se **aplica**, pero el audit no puede adivinar el frente
  semántico de una malla (una puerta y una silla no tienen la misma "cara").

## 4. Prueba real

Se normalizaron **4 fuentes de 3 orígenes distintos**: material propio, dos
modelos CC0 de Poly Haven y un fixture sintético. Orden: antes (ancho × alto ×
fondo en metros, ya en marco glTF) → después.

| fuente | formato | AABB antes (m; el prisma va en cm) | escala | giro | AABB después (m) | tris |
|---|---|---|---|---|---|---|
| `m0_mannequin` (nuestro) | GLB | 0,574 × 1,794 × 0,858 | ×0,997537 | 0° | 0,572 × **1,790** × 0,856 | 2.000 |
| `wooden_crate_01_1k` (Poly Haven, CC0) | GLTF+bin | 0,825 × 0,350 × 0,409 | ×1,573144 | 180° | 1,298 × **0,550** × 0,643 | 6.576 |
| `Barrel_01_1k` (Poly Haven, CC0) | FBX | 0,563 × 0,880 × 0,563 | ×1,079545 | 180° | 0,608 × **0,950** × 0,608 | 2.682 |
| `synthetic_door_prism` (fixture, **no es un pack**) | OBJ | 24,0 × 210,0 × 90,0 (cm) | ×0,010000 | −90° | 0,900 × **2,100** × 0,240 | 12 |

Notas de la prueba:

- **Maniquí**: mide 1,794 m de alto real (los pies están a 4 mm del suelo en la
  malla), se pidió 1,79 y quedó en 1,790000. Las dos mallas van con armature
  (`M0_Body`, `M0_Katana`): se gira/escala el nodo del armature, no se hornea;
  el manifest lo avisa.
- **Caja**: el `.gltf` referencia un `.bin` y tres texturas JPG; el hash del
  manifest es solo del `.gltf` (ver límites).
- **Barril**: se descargó el FBX sin las texturas (geometría y materiales sí,
  imágenes no). El exportador avisa de imágenes sin tamaño; la medida no se ve
  afectada. Es la prueba de que un FBX con escala rara se corrige igual.
- **Prisma**: fixture propio en cm y con el pivote descentrado a propósito
  (centro en X=100, Z=300) y frente a −X. Es una prueba del algoritmo, **no**
  vale como validación de ningún pack.

En este worktree no hay un GLB de arma suelto: la katana va como malla
`M0_KatanaMesh` dentro del GLB del maniquí, así que la prueba de arma es el
maniquí completo (2 mallas, 20 huesos). No se inventó una fuente ni se sacó
ninguna malla de Kenshi.

Fuentes locales en `re/kits/reference/sources/` (ignorado por git). Poly Haven
publica estos modelos como **CC0**; no se redistribuyen en el repo. La puerta
sintética vive en `blender/kits/sources/synthetic_door_prism.obj` y es propia.

### Resultado del audit

```
fichero                                       alto(m)    ancho    fondo    tris  base(m)   centro   nan  estado
Barrel_01_1k_norm.glb                           0.950    0.608    0.608    2682   0.0000   0.0000     0  OK
m0_mannequin_norm.glb                           1.790    0.572    0.856    2000   0.0000   0.0000     0  OK
synthetic_door_prism_norm.glb                   2.100    0.900    0.240      12  -0.0000   0.0000     0  OK
wooden_crate_01_1k_norm.glb                     0.550    1.298    0.643    6576   0.0000   0.0000     0  OK
4 fichero(s), 0 fallo(s), 36 checks, manifest: si
== KIT AUDIT OK ==
```

`base` y `centro` son el desplazamiento del pivote respecto al centro de la base
en metros; el redondeo deja `-0.0000` cuando el valor es 0. El audit verifica
**6 checks por fichero** (NaN importados + NaN del fichero, altura, triángulos,
base, centro X, centro Z) y **3 más por fichero** cuando hay manifest (hash,
triángulos, objetivo). 4 × 9 = 36.

### Validación del manifest (stdlib)

```
1 manifest(s), 4 asset(s), 219 checks, 8 hashes verificados, 0 ausentes
== KIT MANIFEST OK == (219 checks)
```

Los 8 hashes son fuente + salida de las 4 piezas. El hash de `.obj`/`.gltf` es
canónico (CRLF→LF) para que `core.autocrlf` no lo cambie según el checkout; el
de los GLB es de los bytes tal cual. En un clon sin `re/` (packs externos no
versionados) esos hashes se cuentan como ausentes y no son fallo; con
`--require-files` sí lo son.

### Pruebas negativas (el gate falla de verdad)

| caso | resultado |
|---|---|
| cubo de 50 m con el pivote a 5 m | audit FAIL: altura fuera de [0,2; 12] y centro X a 5 m |
| GLB con un `NaN` inyectado en POSITION | audit FAIL: `NaN en fichero=1` (Blender lo sanea al importar; se lee el binario) |
| manifest con objetivo 99 m | validator FAIL: `altura 2.1 != objetivo 99` |
| manifest con hash cambiado | validator FAIL: `hash de salida no coincide` |
| manifest con base a 0,5 m | validator FAIL: `base a 0.5000 m del suelo` |
| manifest con 25.000 tris | validator FAIL: `triangles_after fuera de [1, 20000]` |

También se probó el objetivo por **ancho** (no está en el lote del manifest):
el prisma con `target_width_m: 1.2` y giro −90° queda en 1,200 × 2,800 × 0,320 m
y su manifest pasa 63 checks. Es el caso en que el eje del ancho (X de glTF) es
el Y de Blender antes de girar.

## 5. Manifest

```json
{
  "schema": "kit-manifest/1",
  "generator": "blender/kit_normalize.py",
  "blender_version": "5.2.5 LTS",
  "units": "m",
  "aabb_frame": "gltf_y_up (x derecha, y arriba, z hacia atras; forward = -Z)",
  "game_axes": {"up": "+Y", "forward": "-Z", "right": "+X"},
  "targets": { "...": "copia del JSON de entrada" },
  "default_facing": "-y",
  "assets": [
    {
      "name": "wooden_crate_01_1k",
      "source": "re/kits/reference/sources/wooden_crate/wooden_crate_01_1k.gltf",
      "source_format": "gltf",
      "source_sha256": "…",
      "source_bytes": 5612,
      "target": {"target_height_m": 0.55, "facing": "-y"},
      "facing": "-y",
      "rotation_deg_z": 180.0,
      "applied_scale": 1.573144,
      "aabb_before": {"frame": "gltf", "min": [], "max": [], "size": []},
      "aabb_after":  {"frame": "gltf", "min": [], "max": [], "size": []},
      "triangles_before": 6576,
      "triangles_after": 6576,
      "pivot_max_offset_m": 0.0,
      "target_error_m": 0.0,
      "output": "re/kits/reference/normalized/wooden_crate_01_1k_norm.glb",
      "output_sha256": "…",
      "output_bytes": 2276552,
      "warnings": [],
      "error": null
    }
  ]
}
```

`scripts/validate_kit_manifest.py` comprueba: schema, generador, unidades, ejes,
campos y tipos; alturas 0,2–12 m; ≤ 20.000 tris; pivote a ±1 cm; `size =
max − min`; `size_after = size_before × escala` (intercambiando X/Z si el giro
es de 90°); objetivo a ±1 mm; rotación múltiplo de 90°; hashes SHA-256 de fuente
y salida cuando los ficheros existen. Está enganchado a `scripts/validate_all.py`
como «kits normalizados».

## 6. Qué **no** cubre

Esta herramienta normaliza **transformación y trazabilidad**, nada más. Sigue
haciendo falta trabajo manual o de otro carril para:

1. **Retopología / presupuesto de malla.** No decima ni simplifica: si un pack
   trae 80.000 tris, el audit lo rechaza y hay que reducir la malla aparte. El
   tope de 20.000 es un gate, no una optimización.
2. **UV, lightmaps, atlas y tamaño de texturas.** Se exportan tal cual; un pack
   con texturas de 8K pasará el audit de geometría y seguirá siendo caro en
   memoria. El manifest no mide VRAM.
3. **Colisiones.** No genera `-col`, convex hull, ni mallas de física. El pivote
   y el AABB ayudan a colocarlas, pero se hacen en Godot.
4. **LODs y variantes.** Un fichero = una malla normalizada. No construye LODs.
5. **Rigs y animaciones.** Se detecta el armature para no hornear, pero no se
   valida el esqueleto, ni pesos, ni clips. El audit mide la pose de reposo.
6. **Detección semántica del frente.** `facing` se declara. Si un pack tiene
   piezas mirando a lados distintos, hay que separarlas o declarar por pieza.
7. **Pivotes por pieza.** El pivote es el centro de la base del **conjunto**,
   no de cada subobjeto. Un pack con varias sillas en un solo GLB queda con un
   pivote común; para colocarlas por separado hay que partirlo. Y algo que
   sobresale mucho desplaza el centro: al maniquí de prueba, la katana en la
   mano le hace que el cuerpo quede 0,31 m detrás del origen (el AABB del
   conjunto manda). Para personajes con arma hay que excluir el arma del lote o
   resolver el pivote por otra vía.
8. **Unidades automáticas.** No adivina si el pack está en cm, pulgadas o pies:
   se pide un objetivo en metros y se calcula la escala. Un objetivo mal puesto
   produce un asset mal escalado aunque el audit pase.
9. **Normales, winding y sombreado.** Se conservan, no se corrigen. Un pack con
   caras invertidas sigue invertido.
10. **`gltf` con dependencias externas.** El hash es del `.gltf`; `.bin` y
    texturas no se hashean. Para trazabilidad completa, empaquetar antes a GLB.
11. **Colisiones de nombres.** Se detectan stems repetidos, no nombres de nodos
    internos ni materiales.
12. **Validación visual.** El audit es numérico. Que la puerta quede mirando a
    −Z no garantiza que el pomo esté donde debe: eso se mira en Godot/Blender.
13. **Mallas de Kenshi.** Regla 1 del proyecto: no se importan al juego. Si se
    apunta a una referencia local es solo para medir, y el GLB resultante no se
    commitea.
