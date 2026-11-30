"""Fabrica propia de cuerpos, ropa y armaduras low-poly (carril CD).

Uso:
    blender -b -P blender/make_armor_factory.py
    blender -b -P blender/make_armor_factory.py -- --only casco_chatarra,camisa_velados
    blender -b -P blender/make_armor_factory.py -- --sin-ropa      (solo cuerpos y armadura)

No usa ningun asset de Kenshi ni de mods: la geometria es propia, reconstruida a
partir de las MEDIDAS del maniqui M0 (`blender/make_m0_mannequin.py`: 1.79 m de
alto, 20 huesos, hombros a +-0.22 m, cintura 1.05, pecho 1.30-1.50, craneo
1.58-1.79) y del vocabulario de `game/data/armors.json` (5 slots medidos:
head/body/legs/feet/shirt). Las paletas de faccion salen de
`game/data/world_theme.json` (3 colores por faccion).

Salidas:
    game/assets/models/armor/body_<complexion>.glb     (3 cuerpos con skin)
    game/assets/models/armor/armor_<id>.glb            (una pieza por GLB)
    game/data/armor_meshes.json                        (catalogo + AABB + sets)

Convenciones (identicas al maniqui y a las armas):
    - Blender Z-up; el personaje mira hacia +Y  ->  en Godot mira a -Z.
    - 1 unidad = 1 metro; origen en el suelo, entre los pies.
    - 20 huesos con los MISMOS nombres y jerarquia que el maniqui: los clips de
      combate (`clip_*.gd`), el IK de `walk_cycle.gd` y `WeaponVisual` siguen
      valiendo sin tocar nada.
    - Cada pieza lleva skin (vertex groups de 1 hueso por trozo) y se exporta con
      su armature: en Godot se monta sobre el Skeleton3D del cuerpo y sigue la
      animacion. Las piezas de tela/armadura son cascaras con grosor (no solidos
      rellenos) para que se puedan superponer sin interpenetrarse.
    - Materiales planos, sin texturas ni UVs. La paleta neutra usa `M0_*` (la
      misma del maniqui + cuero, oxido, chatarra, laton, hueso y cuerda) y las
      facciones usan `Fac_<faccion>_<n>` con los colores del tema.

Presupuesto: cada pieza <= 500 triangulos (lo vigila
`scripts/validate_armor_meshes.py` y `game/scripts/test_armor_meshes.gd`).
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "blender"))
import make_m0_mannequin as maniqui

OUT_DIR = os.path.join(ROOT, "game", "assets", "models", "armor")
JSON_OUT = os.path.join(ROOT, "game", "data", "armor_meshes.json")
THEME_JSON = os.path.join(ROOT, "game", "data", "world_theme.json")

PI = math.pi
CABEZA_ESC = 1.07          # la misma del maniqui (proporcion ~7.8 cabezas)

# 20 huesos: se toman del maniqui (fuente unica de verdad)
HUESOS = [h[0] for h in maniqui.HUESOS]

# complexiones: factor de grosor (X/Y) del cuerpo. La altura NO cambia: los
# clips y el IK miden alturas de hueso.
COMPLEXIONES = [
    ("delgado", 0.92, "silueta estrecha: hombros y cintura -8 %"),
    ("medio", 1.00, "la complexion del maniqui M0"),
    ("robusto", 1.08, "silueta ancha: hombros y cintura +8 %"),
]

# Las seis facciones pedidas. `corto` solo se usa para el id de la prenda; la
# paleta valida se declara con el id real de `world_theme.json`.
FACCIONES = [
    ("velados", "procesion_del_clavo"),
    ("toxicos", "cortocircuito"),
    ("tandasur", "arco_quemado"),
    ("llano", "guardia_del_llano"),
    ("salineros", "los_salineros"),
    ("contaduria", "la_contaduria"),
]

# ---------------------------------------------------------------------------
# paleta


PALETA_NEUTRA = {
    # nombre        color lineal        metalico  rugosidad
    "skin":      ((0.58, 0.38, 0.26), 0.00, 0.65),
    "cloth":     ((0.30, 0.31, 0.21), 0.00, 0.85),
    "dark":      ((0.11, 0.10, 0.09), 0.00, 0.60),
    "leather":   ((0.20, 0.13, 0.07), 0.00, 0.72),
    "leather_d": ((0.13, 0.09, 0.06), 0.00, 0.70),
    "rust":      ((0.33, 0.16, 0.08), 0.35, 0.68),
    "scrap":     ((0.30, 0.29, 0.26), 0.55, 0.55),
    "steel":     ((0.27, 0.29, 0.31), 0.72, 0.42),
    "steel_d":   ((0.17, 0.18, 0.20), 0.70, 0.48),
    "brass":     ((0.46, 0.35, 0.14), 0.80, 0.38),
    "bone":      ((0.62, 0.58, 0.46), 0.00, 0.62),
    "rope":      ((0.36, 0.29, 0.17), 0.00, 0.85),
    "accent":    ((0.38, 0.11, 0.09), 0.00, 0.80),
}

MAT_NEUTRA = {}


def material(nombre, color, metalico=0.0, rugosidad=0.7):
    return maniqui.material(nombre, color, metalico, rugosidad)


def srgb_a_lineal(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_a_lineal(h):
    h = h.lstrip("#")
    return tuple(srgb_a_lineal(int(h[i:i + 2], 16) / 255.0) for i in (0, 2, 4))


def mats():
    """Paleta neutra completa (una vez por escena)."""
    global MAT_NEUTRA
    MAT_NEUTRA = {}
    for clave, (color, metalico, rugosidad) in PALETA_NEUTRA.items():
        MAT_NEUTRA[clave] = material("M0_" + clave.capitalize(), color,
                                     metalico, rugosidad)
    return MAT_NEUTRA


def mats_faccion(colores):
    """Tres materiales de faccion (principal, secundario y acento) + neutra."""
    m = mats()
    hexs = [c for c in colores if isinstance(c, str) and c.startswith("#")][:3]
    while len(hexs) < 3:
        hexs.append(hexs[-1] if hexs else "#808080")
    for i, h in enumerate(hexs):
        m["fac%d" % (i + 1)] = material("Fac_%s_%d" % (FACCION_COLOR_ID, i + 1),
                                        hex_a_lineal(h), 0.0, 0.82)
    return m


FACCION_COLOR_ID = "neutral"


# ---------------------------------------------------------------------------
# geometria basica


def malla_obj(nombre, verts, caras, mat, grupo):
    """Malla plana con un solo grupo de vertices (1 hueso, sin pesos suaves)."""
    mesh = bpy.data.meshes.new(nombre)
    mesh.from_pydata(verts, [], caras)
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(nombre, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    vg = obj.vertex_groups.new(name=grupo)
    vg.add(list(range(len(verts))), 1.0, "REPLACE")
    for poly in mesh.polygons:
        poly.use_smooth = False
    return obj


def _centro(anillo):
    n = len(anillo)
    return (sum(p[0] for p in anillo) / n,
            sum(p[1] for p in anillo) / n,
            sum(p[2] for p in anillo) / n)


def _encoger(anillo, grosor):
    """Copia el anillo hacia su centro: la cara interior de la cascara."""
    cx, cy, cz = _centro(anillo)
    out = []
    for (x, y, z) in anillo:
        vx, vy = x - cx, y - cy
        d = math.hypot(vx, vy)
        if d < 1e-6:
            out.append((x, y, z))
            continue
        k = max(0.18, (d - grosor) / d)
        out.append((cx + vx * k, cy + vy * k, z))
    return out


def cascara(nombre, anillos, mat, grupo, grosor=0.008, cerrada=True):
    """Cascara con pared: superficie exterior + interior + bordes.

    `anillos` son anillos de igual numero de puntos. Con `cerrada=True` el
    anillo da la vuelta (tubos: torso, casco, grebas); con False es un arco
    (placas: hombreras, petos, caretas, tassets). Nunca tiene tapas: los bordes
    cierran la pared, asi que la pieza es hueca y se puede superponer.
    """
    n = len(anillos[0])
    if any(len(a) != n for a in anillos):
        raise ValueError("anillos de distinto tamano en " + nombre)
    ext = [tuple(p) for a in anillos for p in a]
    inte = [tuple(p) for a in anillos for p in _encoger(a, grosor)]
    R = len(anillos)
    base_int = len(ext)

    def E(r, k):
        return r * n + (k % n)

    def I(r, k):
        return base_int + r * n + (k % n)

    caras = []
    cols = n if cerrada else n - 1
    for r in range(R - 1):
        for k in range(cols):
            caras.append((E(r, k), E(r, k + 1), E(r + 1, k + 1), E(r + 1, k)))
            caras.append((I(r, k), I(r + 1, k), I(r + 1, k + 1), I(r, k + 1)))
    for k in range(cols):
        caras.append((E(0, k), E(0, k + 1), I(0, k + 1), I(0, k)))
        caras.append((E(R - 1, k), I(R - 1, k), I(R - 1, k + 1),
                      E(R - 1, k + 1)))
    if not cerrada:
        for r in range(R - 1):
            caras.append((E(r, 0), E(r + 1, 0), I(r + 1, 0), I(r, 0)))
            caras.append((E(r, n - 1), I(r, n - 1), I(r + 1, n - 1),
                          E(r + 1, n - 1)))
    return malla_obj(nombre, ext + inte, caras, mat, grupo)


def tubo(nombre, filas, mat, grupo, grosor=0.008, lados=8, fase=PI / 8):
    """Tubo/casco facetado. `filas` = [(z, rx, ry, cx, cy), ...]."""
    anillos = []
    for fila in filas:
        z, rx, ry = fila[0], fila[1], fila[2]
        cx = fila[3] if len(fila) > 3 else 0.0
        cy = fila[4] if len(fila) > 4 else 0.0
        anillos.append([(cx + rx * math.cos(fase + 2 * PI * k / lados),
                         cy + ry * math.sin(fase + 2 * PI * k / lados), z)
                        for k in range(lados)])
    return cascara(nombre, anillos, mat, grupo, grosor, cerrada=True)


def arco(cols, rx, ry, a0, a1, z, cx=0.0, cy=0.0):
    """Anillo abierto (arco de elipse) a la altura z, CCW."""
    out = []
    for k in range(cols):
        a = a0 + (a1 - a0) * k / (cols - 1)
        out.append((cx + rx * math.cos(a), cy + ry * math.sin(a), z))
    return out


def placa(nombre, anillos, mat, grupo, grosor=0.007):
    """Placa curva (arco abierto) con grosor: hombreras, petos, tassets."""
    return cascara(nombre, anillos, mat, grupo, grosor, cerrada=False)


def caja(nombre, centro, tam, mat, grupo):
    """Caja axis-aligned: remaches, correas, suelas, hebillas."""
    cx, cy, cz = centro
    sx, sy, sz = (t * 0.5 for t in tam)
    verts = [(cx - sx, cy - sy, cz - sz), (cx + sx, cy - sy, cz - sz),
             (cx + sx, cy + sy, cz - sz), (cx - sx, cy + sy, cz - sz),
             (cx - sx, cy - sy, cz + sz), (cx + sx, cy - sy, cz + sz),
             (cx + sx, cy + sy, cz + sz), (cx - sx, cy + sy, cz + sz)]
    caras = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
             (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    return malla_obj(nombre, verts, caras, mat, grupo)


def remaches(prefijo, m, grupo, radio, z, angulos, tam=0.014, mat=None):
    """Remaches alrededor de un anillo (posicion, no rotacion)."""
    out = []
    for i, a in enumerate(angulos):
        out.append(caja("%s_%d" % (prefijo, i),
                        (radio[0] * math.cos(a), radio[1] * math.sin(a), z),
                        (tam, tam, tam * 0.8), mat or m["brass"], grupo))
    return out


# ---------------------------------------------------------------------------
# cuerpos: 3 complexiones con el rig del maniqui


def _cabeza(m, f):
    """Craneo, nariz, orejas y ojos (sin gorra: el cuerpo va desnudo)."""
    p = []
    p.append((maniqui.pieza("cuello", [
        maniqui.anillo(maniqui.perfil_eli(8, 0.047 * f, 0.049 * f, PI / 8), 1.455),
        maniqui.anillo(maniqui.perfil_eli(8, 0.045, 0.047, PI / 8), 1.596),
    ], m["skin"], "neck"), "head"))

    cab = []
    cab.append(maniqui.pieza("craneo", [
        maniqui.anillo(maniqui.perfil_eli(8, 0.048, 0.054, PI / 8), 1.578, cy=0.010),
        maniqui.anillo(maniqui.perfil_eli(8, 0.068, 0.076, PI / 8), 1.604, cy=0.010),
        maniqui.anillo(maniqui.perfil_eli(8, 0.083, 0.088, PI / 8), 1.643, cy=0.006),
        maniqui.anillo(maniqui.perfil_eli(8, 0.088, 0.090, PI / 8), 1.688, cy=0.002),
        maniqui.anillo(maniqui.perfil_eli(8, 0.086, 0.088, PI / 8), 1.728, cy=-0.002),
        maniqui.anillo(maniqui.perfil_eli(8, 0.072, 0.074, PI / 8), 1.760, cy=-0.006),
        maniqui.anillo(maniqui.perfil_eli(8, 0.038, 0.038, PI / 8), 1.778, cy=-0.008),
    ], m["skin"], "head"))
    cab.append(maniqui.pieza("nariz", [
        maniqui.anillo(maniqui.perfil_rect(0.012, 0.009, 0.004), 1.650, cy=0.074),
        maniqui.anillo(maniqui.perfil_rect(0.014, 0.016, 0.005), 1.672, cy=0.088),
        maniqui.anillo(maniqui.perfil_rect(0.010, 0.008, 0.004), 1.696, cy=0.078),
    ], m["skin"], "head"))
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cab.append(maniqui.pieza("oreja_" + sfx, [
            maniqui.anillo(maniqui.perfil_rect(0.007, 0.017, 0.005), 1.660,
                           cx=0.089 * lado, cy=0.004),
            maniqui.anillo(maniqui.perfil_rect(0.006, 0.015, 0.005), 1.706,
                           cx=0.087 * lado, cy=0.004),
        ], m["skin"], "head"))
        cab.append(maniqui.pieza("ojo_" + sfx, [
            maniqui.anillo(maniqui.perfil_rect(0.016, 0.005, 0.004), 1.678,
                           cx=0.034 * lado, cy=0.083),
            maniqui.anillo(maniqui.perfil_rect(0.016, 0.005, 0.004), 1.694,
                           cx=0.034 * lado, cy=0.083),
        ], m["dark"], "head"))
    for o in cab:
        maniqui.escalar(o, CABEZA_ESC, 1.03, 1.578)
    p += [(o, "head") for o in cab]
    return p


def construir_cuerpo(f):
    """Cuerpo desnudo con la jerarquia del maniqui. `f` = factor de grosor."""
    m = mats()
    p = []
    # ropa interior (cintura): da un punto de referencia y evita el desnudo
    p.append((maniqui.pieza("calzon", [
        maniqui.anillo(maniqui.perfil_eli(8, 0.140 * f, 0.094 * f, PI / 8), 0.888),
        maniqui.anillo(maniqui.perfil_eli(8, 0.152 * f, 0.100 * f, PI / 8), 0.950),
        maniqui.anillo(maniqui.perfil_eli(8, 0.160 * f, 0.104 * f, PI / 8), 1.010),
        maniqui.anillo(maniqui.perfil_eli(8, 0.149 * f, 0.098 * f, PI / 8), 1.062),
    ], m["dark"], "hips"), "hips"))
    # torso y pecho
    p.append((maniqui.pieza("torso", [
        maniqui.anillo(maniqui.perfil_eli(8, 0.143 * f, 0.096 * f, PI / 8), 1.012),
        maniqui.anillo(maniqui.perfil_eli(8, 0.150 * f, 0.101 * f, PI / 8), 1.140),
        maniqui.anillo(maniqui.perfil_eli(8, 0.163 * f, 0.107 * f, PI / 8), 1.255),
        maniqui.anillo(maniqui.perfil_eli(8, 0.170 * f, 0.109 * f, PI / 8), 1.320),
    ], m["skin"], "spine"), "chest"))
    p.append((maniqui.pieza("pecho", [
        maniqui.anillo(maniqui.perfil_eli(8, 0.168 * f, 0.107 * f, PI / 8), 1.285),
        maniqui.anillo(maniqui.perfil_eli(8, 0.180 * f, 0.112 * f, PI / 8), 1.395),
        maniqui.anillo(maniqui.perfil_eli(8, 0.178 * f, 0.104 * f, PI / 8), 1.462),
        maniqui.anillo(maniqui.perfil_eli(8, 0.142 * f, 0.088 * f, PI / 8), 1.508),
    ], m["skin"], "chest"), "chest"))
    p += _cabeza(m, f)

    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        x = 0.22 * lado
        p.append((maniqui.pieza("deltoides_" + sfx, [
            maniqui.anillo(maniqui.perfil_eli(8, 0.052 * f, 0.055 * f, PI / 8),
                           1.475, cx=0.202 * lado),
            maniqui.anillo(maniqui.perfil_eli(8, 0.066 * f, 0.064 * f, PI / 8),
                           1.437, cx=0.207 * lado),
            maniqui.anillo(maniqui.perfil_eli(8, 0.056 * f, 0.056 * f, PI / 8),
                           1.398, cx=0.213 * lado),
            maniqui.anillo(maniqui.perfil_eli(8, 0.049 * f, 0.051 * f, PI / 8),
                           1.362, cx=0.218 * lado),
        ], m["skin"], "upperarm." + sfx), "arms"))
        p.append((maniqui.pieza("brazo_" + sfx, [
            maniqui.anillo(maniqui.perfil_eli(6, 0.054 * f, 0.056 * f), 1.450, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.050 * f, 0.052 * f), 1.320, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.045 * f, 0.047 * f), 1.196, cx=x),
        ], m["skin"], "upperarm." + sfx), "arms"))
        p.append((maniqui.pieza("antebrazo_" + sfx, [
            maniqui.anillo(maniqui.perfil_eli(6, 0.047 * f, 0.049 * f), 1.208, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.046 * f, 0.048 * f), 1.070, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.039 * f, 0.041 * f), 0.972, cx=x),
        ], m["skin"], "forearm." + sfx), "arms"))
        p.append((maniqui.pieza("palma_" + sfx, [
            maniqui.anillo(maniqui.perfil_eli(6, 0.038 * f, 0.026 * f), 0.968, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.044 * f, 0.030 * f), 0.930, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.040 * f, 0.028 * f), 0.888, cx=x),
        ], m["skin"], "hand." + sfx), "arms"))
        p.append((maniqui.pieza("dedos_" + sfx, [
            maniqui.anillo(maniqui.perfil_eli(6, 0.038 * f, 0.026 * f), 0.892, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.034 * f, 0.024 * f), 0.850, cx=x),
            maniqui.anillo(maniqui.perfil_eli(6, 0.026 * f, 0.019 * f), 0.828, cx=x),
        ], m["skin"], "hand." + sfx), "arms"))
        p.append((maniqui.pieza("pulgar_" + sfx, [
            maniqui.anillo(maniqui.perfil_rect(0.014 * f, 0.014 * f, 0.005),
                           0.958, cx=x, cy=0.028),
            maniqui.anillo(maniqui.perfil_rect(0.012 * f, 0.012 * f, 0.005),
                           0.912, cx=x - 0.004 * lado, cy=0.040),
        ], m["skin"], "hand." + sfx), "arms"))

        # pierna desnuda (muslo y pantorrilla), pie
        p.append((maniqui.pieza("muslo_" + sfx, [
            maniqui.anillo(maniqui.perfil_eli(6, 0.080 * f, 0.086 * f), 1.000, cx=0.10 * lado),
            maniqui.anillo(maniqui.perfil_eli(6, 0.076 * f, 0.082 * f), 0.860, cx=0.10 * lado),
            maniqui.anillo(maniqui.perfil_eli(6, 0.068 * f, 0.074 * f), 0.700, cx=0.10 * lado),
            maniqui.anillo(maniqui.perfil_eli(6, 0.058 * f, 0.062 * f), 0.522, cx=0.10 * lado),
        ], m["skin"], "thigh." + sfx), "legs"))
        p.append((maniqui.pieza("pantorrilla_" + sfx, [
            maniqui.anillo(maniqui.perfil_eli(6, 0.058 * f, 0.062 * f), 0.548, cx=0.10 * lado),
            maniqui.anillo(maniqui.perfil_eli(6, 0.060 * f, 0.069 * f), 0.430, cx=0.10 * lado),
            maniqui.anillo(maniqui.perfil_eli(6, 0.050 * f, 0.056 * f), 0.270, cx=0.10 * lado),
            maniqui.anillo(maniqui.perfil_eli(6, 0.043 * f, 0.048 * f), 0.110, cx=0.10 * lado),
        ], m["skin"], "shin." + sfx), "legs"))
        p.append((maniqui.pieza("pie_" + sfx, [
            maniqui.anillo(maniqui.perfil_rect(0.052, 0.108, 0.022), 0.000,
                           cx=0.10 * lado, cy=0.030),
            maniqui.anillo(maniqui.perfil_rect(0.052, 0.106, 0.022), 0.046,
                           cx=0.10 * lado, cy=0.032),
            maniqui.anillo(maniqui.perfil_rect(0.046, 0.072, 0.018), 0.086,
                           cx=0.10 * lado, cy=0.012),
            maniqui.anillo(maniqui.perfil_rect(0.042, 0.050, 0.014), 0.118,
                           cx=0.10 * lado, cy=0.000),
        ], m["skin"], "foot." + sfx), "feet"))
    return p


# ---------------------------------------------------------------------------
# cabeza


def casco_chatarra(m):
    # el casco se apoya en el craneo POR ENCIMA DE LOS OJOS (1.694): la cara
    # queda libre; por detras baja hasta la nuca.
    p = [tubo("domo", [
        (1.694, 0.102, 0.106, 0.0, 0.002),
        (1.740, 0.101, 0.105, 0.0, 0.000),
        (1.790, 0.088, 0.092, 0.0, -0.004),
        (1.828, 0.052, 0.055, 0.0, -0.008),
        (1.850, 0.018, 0.019, 0.0, -0.010),
    ], m["scrap"], "head", grosor=0.009)]
    # fleje remachado en la frente (por encima de la ceja)
    p.append(tubo("fleje", [
        (1.698, 0.105, 0.109, 0.0, 0.002),
        (1.732, 0.107, 0.111, 0.0, 0.002),
    ], m["rust"], "head", grosor=0.006))
    # faldon de nuca y sienes: arco abierto por delante
    p.append(placa("nuca", [
        arco(7, 0.104, 0.108, -2.70, -0.44, 1.698, 0.0, 0.0),
        arco(7, 0.110, 0.114, -2.70, -0.44, 1.610, 0.0, 0.0),
        arco(7, 0.112, 0.116, -2.55, -0.59, 1.556, 0.0, 0.0),
    ], m["rust"], "head", grosor=0.007))
    # remaches del fleje: 4 delante
    p += remaches("rem", m, "head", (0.108, 0.112),
                  1.716, [PI / 2 - 0.66, PI / 2 - 0.22, PI / 2 + 0.22,
                          PI / 2 + 0.66])
    p += remaches("remn", m, "head", (0.113, 0.117),
                  1.580, [-2.35, -0.95], tam=0.012)
    # cresta de chapa soldada
    p.append(caja("cresta", (0.0, -0.012, 1.812), (0.016, 0.150, 0.050),
                  m["steel_d"], "head"))
    return p


def casco_placas(m):
    p = [tubo("domo", [
        (1.700, 0.104, 0.108, 0.0, 0.002),
        (1.748, 0.103, 0.107, 0.0, 0.000),
        (1.792, 0.090, 0.094, 0.0, -0.004),
        (1.828, 0.054, 0.057, 0.0, -0.008),
        (1.850, 0.018, 0.019, 0.0, -0.010),
    ], m["steel"], "head", grosor=0.009)]
    # banda de cejas
    p.append(tubo("cejas", [
        (1.700, 0.107, 0.111, 0.0, 0.002),
        (1.734, 0.109, 0.113, 0.0, 0.002),
    ], m["steel_d"], "head", grosor=0.006))
    # nasal: tira estrecha sobre la nariz, sin tapar los ojos
    p.append(placa("nasal", [
        arco(3, 0.103, 0.107, PI / 2 - 0.12, PI / 2 + 0.12, 1.702, 0.0, 0.002),
        arco(3, 0.101, 0.105, PI / 2 - 0.10, PI / 2 + 0.10, 1.616, 0.0, 0.004),
    ], m["steel"], "head", grosor=0.006))
    # carrilleras a los lados (sobre las orejas, fuera de la cara)
    for lado in (1, -1):
        a = 0.0 if lado > 0 else PI
        p.append(placa("carrillera_%s" % ("L" if lado > 0 else "R"), [
            arco(4, 0.101, 0.105, a - 0.58, a + 0.58, 1.700, 0.0, 0.002),
            arco(4, 0.099, 0.103, a - 0.54, a + 0.54, 1.602, 0.0, 0.002),
        ], m["steel_d"], "head", grosor=0.006))
    # guardanuca
    p.append(placa("guardanuca", [
        arco(5, 0.104, 0.109, -2.36, -0.78, 1.700, 0.0, 0.0),
        arco(5, 0.110, 0.115, -2.36, -0.78, 1.596, 0.0, 0.0),
    ], m["steel"], "head", grosor=0.006))
    p += remaches("rem", m, "head", (0.110, 0.114), 1.714,
                  [PI / 2 - 0.72, PI / 2 + 0.72], tam=0.013)
    return p


def capucha_mascara(m):
    p = [tubo("capucha", [
        (1.552, 0.104, 0.109, 0.0, 0.000),
        (1.610, 0.110, 0.115, 0.0, -0.004),
        (1.684, 0.108, 0.113, 0.0, -0.010),
        (1.752, 0.092, 0.097, 0.0, -0.016),
        (1.806, 0.060, 0.064, 0.0, -0.020),
        (1.842, 0.024, 0.026, 0.0, -0.024),
    ], m["fac1"], "head", grosor=0.008)]
    # esclavina sobre los hombros (sigue al pecho)
    p.append(tubo("esclavina", [
        (1.500, 0.160, 0.122, 0.0, -0.010),
        (1.546, 0.124, 0.110, 0.0, -0.006),
    ], m["fac2"], "chest", grosor=0.008))
    # careta de acero con ranuras
    p.append(placa("careta", [
        arco(6, 0.103, 0.108, PI / 2 - 0.86, PI / 2 + 0.86, 1.706, 0.0, 0.002),
        arco(6, 0.106, 0.111, PI / 2 - 0.90, PI / 2 + 0.90, 1.648, 0.0, 0.002),
        arco(6, 0.101, 0.106, PI / 2 - 0.80, PI / 2 + 0.80, 1.588, 0.0, 0.002),
    ], m["steel"], "head", grosor=0.006))
    for lado in (1, -1):
        x = 0.034 * lado
        p.append(caja("ranura_%s" % ("L" if lado > 0 else "R"),
                      (x, 0.106, 1.668), (0.040, 0.012, 0.014),
                      m["dark"], "head"))
    # correas de la careta
    p.append(caja("correa", (0.0, 0.108, 1.602), (0.150, 0.010, 0.016),
                  m["leather_d"], "head"))
    p += remaches("rem", m, "head", (0.104, 0.109), 1.626,
                  [PI / 2 - 0.74, PI / 2 + 0.74], tam=0.012)
    return p


# ---------------------------------------------------------------------------
# torso


def chaleco_cuero(m):
    p = [tubo("bajo", [
        (1.088, 0.156, 0.107, 0.0, 0.0),
        (1.190, 0.166, 0.111, 0.0, 0.0),
        (1.292, 0.174, 0.114, 0.0, 0.0),
    ], m["leather"], "spine", grosor=0.008)]
    p.append(tubo("alto", [
        (1.282, 0.174, 0.114, 0.0, 0.0),
        (1.372, 0.185, 0.119, 0.0, 0.0),
        (1.464, 0.170, 0.104, 0.0, 0.0),
    ], m["leather"], "chest", grosor=0.008))
    p.append(tubo("cuello", [
        (1.458, 0.098, 0.088, 0.0, 0.0),
        (1.502, 0.086, 0.079, 0.0, 0.0),
    ], m["leather_d"], "chest", grosor=0.007))
    # cordones delanteros
    for i in range(4):
        p.append(caja("cord_%d" % i, (0.0, 0.118, 1.130 + i * 0.075),
                      (0.090, 0.008, 0.010), m["rope"], "spine"))
    # remaches de los hombros y del borde
    p += remaches("remh", m, "chest", (0.178, 0.112), 1.452,
                  [0.45, 2.69], tam=0.014)
    p += remaches("remb", m, "spine", (0.170, 0.110), 1.100,
                  [PI / 2 - 0.5, PI / 2 + 0.5, -PI / 2 - 0.5, -PI / 2 + 0.5],
                  tam=0.012)
    return p


def peto_placas(m):
    p = [tubo("bajo", [
        (1.062, 0.155, 0.106, 0.0, 0.0),
        (1.170, 0.166, 0.111, 0.0, 0.0),
        (1.278, 0.174, 0.114, 0.0, 0.0),
    ], m["steel"], "spine", grosor=0.010)]
    p.append(tubo("alto", [
        (1.268, 0.174, 0.114, 0.0, 0.0),
        (1.372, 0.187, 0.120, 0.0, 0.0),
        (1.466, 0.172, 0.105, 0.0, 0.0),
    ], m["steel"], "chest", grosor=0.010))
    # plackart (refuerzo del vientre)
    p.append(placa("plackart", [
        arco(5, 0.172, 0.114, PI / 2 - 0.95, PI / 2 + 0.95, 1.222, 0.0, 0.0),
        arco(5, 0.168, 0.112, PI / 2 - 0.80, PI / 2 + 0.80, 1.088, 0.0, 0.0),
    ], m["steel_d"], "spine", grosor=0.007))
    # gorjal
    p.append(tubo("gorjal", [
        (1.460, 0.100, 0.090, 0.0, 0.0),
        (1.512, 0.088, 0.081, 0.0, 0.0),
    ], m["steel_d"], "chest", grosor=0.007))
    # hombreras (una lama por hombro, colgadas del hueso shoulder)
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.204 * lado
        p.append(tubo("hombrera_" + sfx, [
            (1.424, 0.100, 0.102, cx, 0.0),
            (1.492, 0.052, 0.054, cx, 0.0),
        ], m["scrap"], "shoulder." + sfx, grosor=0.009))
    p += remaches("remp", m, "spine", (0.176, 0.115), 1.148,
                  [PI / 2 - 0.42, PI / 2 + 0.42], tam=0.013)
    p += remaches("remc", m, "chest", (0.190, 0.121), 1.396,
                  [PI / 2 - 0.55, PI / 2 + 0.55], tam=0.013)
    return p


def placas_soldadas(m):
    p = [tubo("bajo", [
        (1.060, 0.158, 0.108, 0.0, 0.0),
        (1.170, 0.168, 0.112, 0.0, 0.0),
        (1.280, 0.177, 0.116, 0.0, 0.0),
    ], m["steel"], "spine", grosor=0.012)]
    p.append(tubo("alto", [
        (1.270, 0.178, 0.116, 0.0, 0.0),
        (1.372, 0.190, 0.122, 0.0, 0.0),
        (1.468, 0.174, 0.107, 0.0, 0.0),
    ], m["steel"], "chest", grosor=0.012))
    # sobrepecho soldado
    p.append(placa("sobrepecho", [
        arco(6, 0.194, 0.125, PI / 2 - 1.05, PI / 2 + 1.05, 1.390, 0.0, 0.0),
        arco(6, 0.186, 0.120, PI / 2 - 0.90, PI / 2 + 0.90, 1.286, 0.0, 0.0),
    ], m["rust"], "chest", grosor=0.008))
    # gorjal + guardanuca
    p.append(tubo("gorjal", [
        (1.462, 0.102, 0.092, 0.0, 0.0),
        (1.516, 0.090, 0.083, 0.0, 0.0),
    ], m["steel_d"], "chest", grosor=0.008))
    # hombreras de dos lamas
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.204 * lado
        p.append(tubo("hombrera_" + sfx, [
            (1.420, 0.104, 0.106, cx, 0.0),
            (1.496, 0.054, 0.056, cx, 0.0),
        ], m["scrap"], "shoulder." + sfx, grosor=0.010))
        p.append(placa("lama_" + sfx, [
            arco(3, 0.094, 0.096, PI / 2 - 0.85, PI / 2 + 0.85, 1.404, cx, 0.0),
            arco(3, 0.100, 0.102, PI / 2 - 0.85, PI / 2 + 0.85, 1.350, cx, 0.0),
        ], m["scrap"], "shoulder." + sfx, grosor=0.007))
    # cordon de soldadura del pecho
    p.append(caja("costura_1", (0.0, 0.122, 1.180), (0.014, 0.010, 0.150),
                  m["rust"], "spine"))
    p += remaches("rem", m, "chest", (0.194, 0.124), 1.406,
                  [PI / 2], tam=0.013)
    return p


# ---------------------------------------------------------------------------
# piernas


def quijotes_cuero(m):
    p = []
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.10 * lado
        p.append(tubo("muslo_" + sfx, [
            (0.596, 0.090, 0.094, cx, 0.0),
            (0.812, 0.096, 0.100, cx, 0.0),
            (0.996, 0.092, 0.096, cx, 0.0),
        ], m["leather"], "thigh." + sfx, grosor=0.008))
        # correa de la rodilla (en la espinilla)
        p.append(tubo("rodilla_" + sfx, [
            (0.556, 0.068, 0.072, cx, 0.0),
            (0.600, 0.070, 0.074, cx, 0.0),
        ], m["leather_d"], "shin." + sfx, grosor=0.006))
        p += remaches("heb_" + sfx, m, "thigh." + sfx, (0.090, 0.094), 0.966,
                      [PI / 2], tam=0.020, mat=m["brass"])
        p += remaches("heb2_" + sfx, m, "thigh." + sfx, (0.086, 0.090), 0.700,
                      [PI / 2 - 0.4], tam=0.016, mat=m["brass"])
    return p


def grebas_chatarra(m):
    p = []
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.10 * lado
        p.append(tubo("canilla_" + sfx, [
            (0.272, 0.062, 0.068, cx, 0.0),
            (0.408, 0.062, 0.071, cx, 0.0),
            (0.528, 0.070, 0.076, cx, 0.0),
        ], m["leather_d"], "shin." + sfx, grosor=0.007))
        # placa delantera de chatarra
        p.append(placa("placa_" + sfx, [
            arco(4, 0.078, 0.084, PI / 2 - 0.75, PI / 2 + 0.75, 0.500, cx, 0.0),
            arco(4, 0.074, 0.080, PI / 2 - 0.70, PI / 2 + 0.70, 0.340, cx, 0.0),
            arco(4, 0.068, 0.074, PI / 2 - 0.62, PI / 2 + 0.62, 0.262, cx, 0.0),
        ], m["scrap"], "shin." + sfx, grosor=0.008))
        # rodillera
        p.append(tubo("rodillera_" + sfx, [
            (0.516, 0.073, 0.079, cx, 0.0),
            (0.566, 0.071, 0.077, cx, 0.0),
        ], m["rust"], "shin." + sfx, grosor=0.008))
        # correas
        for k, z in enumerate((0.300, 0.444)):
            p.append(caja("correa_%s_%d" % (sfx, k), (cx, 0.0, z),
                          (0.132, 0.142, 0.012), m["leather"], "shin." + sfx))
    return p


def placas_pierna(m):
    p = []
    # tassets (falda de placas): dos, frontales, colgando de la cadera
    for lado in (1, -1):
        cx = 0.095 * lado
        p.append(placa("tasset_%s" % ("L" if lado > 0 else "R"), [
            arco(3, 0.086, 0.092, PI / 2 - 0.55 * lado, PI / 2 + 0.55 * lado,
                 1.020, cx, 0.0),
            arco(3, 0.090, 0.096, PI / 2 - 0.55 * lado, PI / 2 + 0.55 * lado,
                 0.958, cx, 0.0),
        ], m["steel"], "hips", grosor=0.008))
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.10 * lado
        p.append(tubo("muslo_" + sfx, [
            (0.588, 0.090, 0.094, cx, 0.0),
            (0.988, 0.092, 0.096, cx, 0.0),
        ], m["steel"], "thigh." + sfx, grosor=0.010))
        p.append(tubo("rodillera_" + sfx, [
            (0.498, 0.074, 0.080, cx, 0.0),
            (0.600, 0.072, 0.078, cx, 0.0),
        ], m["rust"], "shin." + sfx, grosor=0.009))
        p.append(tubo("canilla_" + sfx, [
            (0.276, 0.064, 0.070, cx, 0.0),
            (0.420, 0.064, 0.073, cx, 0.0),
            (0.520, 0.071, 0.077, cx, 0.0),
        ], m["steel"], "shin." + sfx, grosor=0.009))
    return p


# ---------------------------------------------------------------------------
# pies


def sandalias(m):
    p = []
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.10 * lado
        # suela
        p.append(caja("suela_" + sfx, (cx, 0.022, 0.012), (0.104, 0.220, 0.020),
                      m["leather_d"], "foot." + sfx))
        # tres tiras cruzas y una de tobillo
        for k, y in enumerate((-0.024, 0.024, 0.072)):
            p.append(caja("tira_%s_%d" % (sfx, k), (cx, y, 0.040),
                          (0.108, 0.024, 0.048), m["leather"], "foot." + sfx))
        p.append(caja("tobillo_" + sfx, (cx, 0.004, 0.082), (0.096, 0.070, 0.030),
                      m["leather"], "foot." + sfx))
    return p


def botas(m):
    p = []
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.10 * lado
        p.append(maniqui.pieza("bota_" + sfx, [
            maniqui.anillo(maniqui.perfil_rect(0.058, 0.118, 0.024), 0.020,
                           cx=cx, cy=0.032),
            maniqui.anillo(maniqui.perfil_rect(0.056, 0.114, 0.024), 0.058,
                           cx=cx, cy=0.034),
            maniqui.anillo(maniqui.perfil_rect(0.050, 0.080, 0.018), 0.098,
                           cx=cx, cy=0.014),
            maniqui.anillo(maniqui.perfil_rect(0.046, 0.054, 0.014), 0.128,
                           cx=cx, cy=0.000),
        ], m["leather"], "foot." + sfx))
        p.append(tubo("canoa_" + sfx, [
            (0.070, 0.062, 0.066, cx, 0.0),
            (0.150, 0.062, 0.066, cx, 0.0),
            (0.238, 0.058, 0.061, cx, 0.0),
        ], m["leather_d"], "shin." + sfx, grosor=0.008))
        p.append(caja("suela_" + sfx, (cx, 0.020, 0.008), (0.116, 0.244, 0.016),
                      m["dark"], "foot." + sfx))
    return p


def botas_placa(m):
    p = botas(m)
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.10 * lado
        # puntera de acero
        p.append(caja("puntera_" + sfx, (cx, 0.108, 0.044), (0.092, 0.070, 0.052),
                      m["steel"], "foot." + sfx))
        # placa del empeine
        p.append(placa("empeine_" + sfx, [
            arco(3, 0.070, 0.090, PI / 2 - 0.85, PI / 2 + 0.85, 0.086, cx, 0.020),
            arco(3, 0.076, 0.096, PI / 2 - 0.85, PI / 2 + 0.85, 0.024, cx, 0.020),
        ], m["steel_d"], "foot." + sfx, grosor=0.007))
        p.append(caja("canilla_" + sfx, (cx, 0.050, 0.196), (0.084, 0.036, 0.108),
                      m["steel"], "shin." + sfx))
        p.append(placa("canillera_" + sfx, [
            arco(4, 0.072, 0.078, PI / 2 - 0.95, PI / 2 + 0.95, 0.252, cx, 0.0),
            arco(4, 0.068, 0.074, PI / 2 - 0.80, PI / 2 + 0.80, 0.148, cx, 0.0),
        ], m["steel_d"], "shin." + sfx, grosor=0.008))
    return p


# ---------------------------------------------------------------------------
# camisas


def camisa_base(m, colores, acolchada=False):
    """Camisa de manga: torso, mangas y cuello con los 3 colores de faccion.

    Dos cascaras (vientre en `spine` y pecho en `chest`) para que la cintura
    siga al torso cuando el clip lo inclina, mangas de 2 anillos y cuello.
    Presupuesto: 384 tris la camisa, 468 el jubon acolchado.
    """
    p = []
    grosor = 0.014 if acolchada else 0.006
    if acolchada:
        bajo = [(1.070, 0.156, 0.106), (1.196, 0.166, 0.111),
                (1.298, 0.176, 0.114)]
        alto = [(1.288, 0.178, 0.115), (1.396, 0.192, 0.122),
                (1.470, 0.180, 0.112)]
        manga = (0.058, 0.060)
    else:
        bajo = [(1.070, 0.150, 0.102), (1.196, 0.158, 0.106),
                (1.298, 0.174, 0.112)]
        alto = [(1.288, 0.176, 0.113), (1.396, 0.186, 0.118),
                (1.472, 0.172, 0.106)]
        manga = (0.052, 0.054)
    p.append(tubo("bajo", [(z, rx, ry, 0.0, 0.0) for (z, rx, ry) in bajo],
                  colores["main"], "spine", grosor=grosor))
    p.append(tubo("alto", [(z, rx, ry, 0.0, 0.0) for (z, rx, ry) in alto],
                  colores["main"], "chest", grosor=grosor))
    # mangas (siguen al brazo); el anillo alto tapa la copa del hombro
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        x = 0.22 * lado
        p.append(tubo("manga_" + sfx, [
            (1.214, manga[0] - 0.004, manga[1] - 0.002, x, 0.0),
            (1.482, manga[0] + 0.006, manga[1] + 0.006, x, 0.0),
        ], colores["main"], "upperarm." + sfx, grosor=grosor))
    # cuello
    p.append(tubo("cuello", [
        (1.462, 0.098, 0.086, 0.0, 0.0),
        (1.508, 0.086, 0.078, 0.0, 0.0),
    ], colores["trim"], "chest", grosor=0.007))
    # bajo con el color de acento (la camisa; el jubon ya lleva botones)
    if not acolchada:
        p.append(tubo("bajo_acento", [
            (1.066, 0.152, 0.104, 0.0, 0.0),
            (1.094, 0.151, 0.103, 0.0, 0.0),
        ], colores["accent"], "spine", grosor=0.006))
    if acolchada:
        # botones y costura del jubon
        for i in range(3):
            p.append(caja("boton_%d" % i, (0.0, 0.122, 1.156 + i * 0.100),
                          (0.026, 0.014, 0.026), colores["accent"], "spine"))
        p.append(caja("costura", (0.0, -0.118, 1.330), (0.012, 0.010, 0.240),
                      colores["trim"], "chest"))
    return p


def camisa_faccion(m):
    return camisa_base(m, {"main": m["fac1"], "trim": m["fac2"],
                           "accent": m["fac3"]})


def jubon_acolchado(m):
    p = camisa_base(m, {"main": m["bone"], "trim": m["leather"],
                        "accent": m["brass"]}, acolchada=True)
    # refuerzo de pecho y hombros (cuero)
    p.append(placa("refuerzo", [
        arco(5, 0.198, 0.130, PI / 2 - 1.0, PI / 2 + 1.0, 1.404, 0.0, 0.0),
        arco(5, 0.194, 0.128, PI / 2 - 0.85, PI / 2 + 0.85, 1.316, 0.0, 0.0),
    ], m["leather"], "chest", grosor=0.007))
    return p


# ---------------------------------------------------------------------------
# ropa base


def pantalon_faccion(m):
    p = [tubo("cintura", [
        (0.980, 0.164, 0.108, 0.0, 0.0),
        (1.038, 0.158, 0.104, 0.0, 0.0),
    ], m["fac2"], "hips", grosor=0.008)]
    for lado in (1, -1):
        sfx = "L" if lado > 0 else "R"
        cx = 0.10 * lado
        p.append(tubo("muslo_" + sfx, [
            (0.548, 0.070, 0.076, cx, 0.0),
            (0.760, 0.078, 0.084, cx, 0.0),
            (1.000, 0.088, 0.094, cx, 0.0),
        ], m["fac1"], "thigh." + sfx, grosor=0.006))
        p.append(tubo("canilla_" + sfx, [
            (0.326, 0.054, 0.060, cx, 0.0),
            (0.548, 0.064, 0.070, cx, 0.0),
        ], m["fac1"], "shin." + sfx, grosor=0.006))
        p.append(tubo("bajo_" + sfx, [
            (0.290, 0.060, 0.066, cx, 0.0),
            (0.330, 0.060, 0.066, cx, 0.0),
        ], m["fac3"], "shin." + sfx, grosor=0.005, lados=6))
    return p


def poncho_faccion(m):
    p = [tubo("cuerpo", [
        (1.070, 0.238, 0.122, 0.0, 0.0),
        (1.190, 0.228, 0.121, 0.0, 0.0),
        (1.320, 0.214, 0.122, 0.0, 0.0),
        (1.420, 0.196, 0.117, 0.0, 0.0),
        (1.478, 0.166, 0.110, 0.0, 0.0),
        (1.512, 0.100, 0.092, 0.0, 0.0),
    ], m["fac1"], "chest", grosor=0.007)]
    p.append(tubo("bajo", [
        (1.066, 0.240, 0.124, 0.0, 0.0),
        (1.094, 0.236, 0.122, 0.0, 0.0),
    ], m["fac2"], "chest", grosor=0.006))
    p.append(tubo("cuello", [
        (1.506, 0.086, 0.082, 0.0, 0.0),
        (1.536, 0.078, 0.074, 0.0, 0.0),
    ], m["fac3"], "chest", grosor=0.006))
    return p


def ruana_faccion(m):
    """Ruana abierta: tres paneles (espalda y dos delanteros) con flecos."""
    p = []
    radios = [
        (1.070, 0.234, 0.122),
        (1.220, 0.220, 0.121),
        (1.360, 0.204, 0.120),
        (1.480, 0.150, 0.108),
        (1.512, 0.110, 0.096),
    ]
    for nombre, a0, a1 in (("espalda", -2.55, -0.59),
                           ("frenteL", 0.34, 1.22),
                           ("frenteR", 1.92, 2.80)):
        p.append(placa(nombre, [
            arco(5, rx, ry, a0, a1, z) for (z, rx, ry) in radios
        ], m["fac1"], "chest", grosor=0.007))
    p.append(tubo("cuello", [
        (1.504, 0.094, 0.090, 0.0, 0.0),
        (1.536, 0.084, 0.080, 0.0, 0.0),
    ], m["fac2"], "chest", grosor=0.006))
    # flecos: cuatro tiras en el borde inferior (dos a cada lado del frente)
    for i in range(4):
        a = 0.45 + i * 0.62 if i < 2 else 2.07 + (i - 2) * 0.62
        p.append(caja("fleco_%d" % i,
                      (0.238 * math.cos(a), 0.120 * math.sin(a), 1.080),
                      (0.030, 0.020, 0.048), m["fac3"], "chest"))
    return p


# ---------------------------------------------------------------------------
# catalogo


def _specs():
    """Catalogo de piezas (id, slot, tier, tipo, constructor, cubre, paleta)."""
    s = [
        # --- cabeza ---
        dict(id="casco_chatarra", slot="head", tier=0, kind="armor",
             nombre="Casco de chatarra", build=casco_chatarra,
             covers=["head"], palette="neutral",
             notes="domo de chapa remendada, fleje de oxido, faldon de nuca"),
        dict(id="casco_placas", slot="head", tier=1, kind="armor",
             nombre="Casco de placas", build=casco_placas,
             covers=["head"], palette="neutral",
             notes="domo liso, banda de cejas, nasal, carrilleras y guardanuca"),
        dict(id="capucha_mascara", slot="head", tier=2, kind="armor",
             nombre="Capucha con mascara", build=capucha_mascara,
             covers=["head"], palette="procesion_del_clavo",
             notes="capucha de tela morada, esclavina y careta de acero con ranuras"),
        # --- torso ---
        dict(id="chaleco_cuero", slot="body", tier=0, kind="armor",
             nombre="Chaleco de cuero con remaches", build=chaleco_cuero,
             covers=["chest", "stomach"], palette="neutral",
             notes="dos cascaras (vientre y pecho) y cordones delanteros"),
        dict(id="peto_placas", slot="body", tier=1, kind="armor",
             nombre="Peto de placas", build=peto_placas,
             covers=["chest", "stomach", "arms"], palette="neutral",
             notes="peto, plackart, gorjal y una hombrera por hombro"),
        dict(id="placas_soldadas", slot="body", tier=2, kind="armor",
             nombre="Armadura de placas soldadas", build=placas_soldadas,
             covers=["chest", "stomach", "arms"], palette="neutral",
             notes="sobrepecho de chatarra, guardanuca y hombreras de dos lamas"),
        # --- piernas ---
        dict(id="quijotes_cuero", slot="legs", tier=0, kind="armor",
             nombre="Quijotes de cuero", build=quijotes_cuero,
             covers=["legs"], palette="neutral",
             notes="musleras de cuero y correa de rodilla"),
        dict(id="grebas_chatarra", slot="legs", tier=1, kind="armor",
             nombre="Grebas de chatarra", build=grebas_chatarra,
             covers=["legs"], palette="neutral",
             notes="canillera de cuero, placa delantera y rodillera"),
        dict(id="placas_pierna", slot="legs", tier=2, kind="armor",
             nombre="Placas de pierna", build=placas_pierna,
             covers=["legs"], palette="neutral",
             notes="muslera, rodillera, canilla y dos tassets de la cadera"),
        # --- pies ---
        dict(id="sandalias", slot="feet", tier=0, kind="armor",
             nombre="Sandalias", build=sandalias,
             covers=["forelegs"], palette="neutral",
             notes="suela de cuero y cuatro tiras"),
        dict(id="botas", slot="feet", tier=1, kind="armor",
             nombre="Botas", build=botas,
             covers=["forelegs"], palette="neutral",
             notes="pie y cana de cuero, suela oscura"),
        dict(id="botas_placa", slot="feet", tier=2, kind="armor",
             nombre="Botas con placa", build=botas_placa,
             covers=["forelegs"], palette="neutral",
             notes="bota, puntera de acero, empeine y canilla remachada"),
        # --- camisa de armadura ---
        dict(id="jubon_acolchado", slot="shirt", tier=1, kind="armor",
             nombre="Jubon acolchado", build=jubon_acolchado,
             covers=["chest", "stomach", "arms"], palette="neutral",
             notes="acolchado de hueso con refuerzo de cuero, botones y costura"),
    ]
    # ropa base: 4 prendas x 6 facciones
    for corto, real in FACCIONES:
        s.append(dict(id="camisa_" + corto, slot="shirt", tier=0, kind="cloth",
                      nombre="Camisa " + corto, build=camisa_faccion,
                      covers=["chest", "stomach", "arms"], palette=real,
                      notes="camisa de manga con cuello y bajos de faccion"))
        s.append(dict(id="pantalon_" + corto, slot="legs", tier=0, kind="cloth",
                      nombre="Pantalon " + corto, build=pantalon_faccion,
                      covers=["legs"], palette=real,
                      notes="pantalon de dos piezas con cintura y bajos"))
        s.append(dict(id="poncho_" + corto, slot="body", tier=0, kind="cloth",
                      nombre="Poncho " + corto, build=poncho_faccion,
                      covers=["chest", "stomach"], palette=real,
                      notes="poncho cerrado con cuello y ruedo"))
        s.append(dict(id="ruana_" + corto, slot="body", tier=0, kind="cloth",
                      nombre="Ruana " + corto, build=ruana_faccion,
                      covers=["chest", "stomach"], palette=real,
                      notes="ruana abierta de tres paneles con flecos"))
    return s


SETS = [
    dict(id="harapiento", nombre="Conjunto harapiento",
         faction="arco_quemado", tier=0,
         pieces={"head": "casco_chatarra", "body": "chaleco_cuero",
                 "shirt": "camisa_tandasur", "legs": "quijotes_cuero",
                 "feet": "sandalias"}),
    dict(id="aduanero", nombre="Conjunto de aduana",
         faction="la_contaduria", tier=1,
         pieces={"head": "casco_placas", "body": "peto_placas",
                 "shirt": "camisa_contaduria", "legs": "grebas_chatarra",
                 "feet": "botas"}),
    dict(id="penitente", nombre="Conjunto de penitente",
         faction="procesion_del_clavo", tier=2,
         pieces={"head": "capucha_mascara", "body": "placas_soldadas",
                 "shirt": "camisa_velados", "legs": "placas_pierna",
                 "feet": "botas_placa"}),
    dict(id="llanero", nombre="Conjunto llanero",
         faction="guardia_del_llano", tier=1,
         pieces={"head": "casco_placas", "body": "poncho_llano",
                 "shirt": "camisa_llano", "legs": "grebas_chatarra",
                 "feet": "botas"}),
]


# ---------------------------------------------------------------------------
# construccion y export


def exportar(path):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_animations=False,
        export_skins=True,
        export_cameras=False,
        export_lights=False,
        export_extras=True,
    )


def aabb_godot(objs):
    """AABB en el espacio de Godot: (x, z, -y)_blender."""
    pts = []
    for o in objs:
        mw = o.matrix_world
        for v in o.data.vertices:
            p = mw @ v.co
            pts.append((p.x, p.z, -p.y))
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    return ([round(v, 4) for v in lo], [round(v, 4) for v in hi])


def _unir(objs, nombre, arm):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = nombre
    obj.data.name = nombre + "Mesh"
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    obj.parent = arm
    return obj


def _orden_bones(grupos):
    return [b for b in HUESOS if b in grupos]


def construir_body(cx):
    ident, f, nota = cx
    maniqui.limpiar()
    arm = maniqui.crear_armature()
    partes = construir_cuerpo(f)
    regiones = {}
    for obj, region in partes:
        regiones.setdefault(region, []).append(obj)
    box_regiones = {}
    for region, objs in regiones.items():
        rlo, rhi = aabb_godot(objs)
        box_regiones[region] = {"min": rlo, "max": rhi}
    obj = _unir([o for o, _ in partes], "Cuerpo_" + ident, arm)

    os.makedirs(OUT_DIR, exist_ok=True)
    glb = os.path.join(OUT_DIR, "body_%s.glb" % ident)
    exportar(glb)

    lo, hi = aabb_godot([obj])
    tris = maniqui.tri_count(obj)
    record = {
        "id": "body_" + ident,
        "complexion": ident,
        "file": "body_%s.glb" % ident,
        "tris": tris,
        "height_m": round(hi[1] - lo[1], 3),
        "girth_factor": f,
        "aabb": {"min": lo, "max": hi},
        "regions": box_regiones,
        "bones_used": list(HUESOS),
        "materials": [s.material.name for s in obj.material_slots if s.material],
        "notes": nota,
    }
    print("CUERPO %-8s %4d tris  alto=%.3f m  aabb x %.3f..%.3f  z %.3f..%.3f"
          % (ident, tris, record["height_m"], lo[0], hi[0], lo[2], hi[2]))
    return record, glb


def construir_pieza(spec):
    global FACCION_COLOR_ID
    maniqui.limpiar()
    arm = maniqui.crear_armature()

    real = spec["palette"]
    FACCION_COLOR_ID = real if real != "neutral" else "neutral"
    m = mats_faccion(PALETAS[real]["colors"]) if real != "neutral" else mats()
    objs = spec["build"](m)
    obj = _unir(objs, "Armor_" + spec["id"], arm)

    os.makedirs(OUT_DIR, exist_ok=True)
    glb = os.path.join(OUT_DIR, "armor_%s.glb" % spec["id"])
    exportar(glb)

    grupos = {vg.name for vg in obj.vertex_groups}
    lo, hi = aabb_godot([obj])
    tris = maniqui.tri_count(obj)
    record = {
        "id": spec["id"],
        "name": spec["nombre"],
        "slot": spec["slot"],
        "tier": spec["tier"],
        "kind": spec["kind"],
        "faction_palette": real,
        "file": "armor_%s.glb" % spec["id"],
        "tris": tris,
        "bones_used": _orden_bones(grupos),
        "covers": list(spec["covers"]),
        "aabb": {"min": lo, "max": hi},
        "materials": [s.material.name for s in obj.material_slots if s.material],
        "notes": spec["notes"],
    }
    print("PIEZA  %-20s %-6s t%d %-5s %4d tris  y %.3f..%.3f  x %.3f..%.3f  %s"
          % (spec["id"], spec["slot"], spec["tier"], spec["kind"], tris,
             lo[1], hi[1], lo[0], hi[0], ",".join(record["bones_used"])))
    if tris > 500:
        raise SystemExit("ERROR: %s tiene %d tris (tope 500)"
                         % (spec["id"], tris))
    return record, glb


# ---------------------------------------------------------------------------


def cargar_tema():
    """Colores de las 6 facciones desde `world_theme.json` (solo lectura)."""
    with open(THEME_JSON, "r", encoding="utf-8") as f:
        doc = json.load(f)
    por_id = {f["id"]: f for f in doc["factions"]}
    out = {}
    for corto, real in FACCIONES:
        fac = por_id.get(real)
        if fac is None:
            raise SystemExit("ERROR: %s no esta en world_theme.json" % real)
        out[real] = {"name": fac["name"], "colors": list(fac["colors"])[:3]}
    return out


PALETAS = {}


def main():
    global PALETAS
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    solo = None
    sin_ropa = "--sin-ropa" in args
    for i, a in enumerate(args):
        if a == "--only" and i + 1 < len(args):
            solo = {s.strip() for s in args[i + 1].split(",")}

    PALETAS = cargar_tema()
    PALETAS["neutral"] = {
        "name": "Neutra",
        "colors": [],
        "materials": [("M0_" + k) for k in PALETA_NEUTRA],
    }
    for real, datos in PALETAS.items():
        if real != "neutral":
            datos["materials"] = ["Fac_%s_%d" % (real, i + 1) for i in range(3)]

    print("== fabrica de cuerpos, ropa y armaduras (carril CD) ==")
    cuerpos = []
    for cx in COMPLEXIONES:
        record, glb = construir_body(cx)
        cuerpos.append(record)
        print("      %s (%d bytes)" % (glb, os.path.getsize(glb)))

    specs = _specs()
    if sin_ropa:
        specs = [s for s in specs if s["kind"] != "cloth"]
    if solo:
        specs = [s for s in specs if s["id"] in solo]
    piezas = []
    for spec in specs:
        record, glb = construir_pieza(spec)
        piezas.append(record)
        print("      %s (%d bytes)" % (glb, os.path.getsize(glb)))

    # tabla de referencia: el cuerpo medio
    medio = next(c for c in cuerpos if c["complexion"] == "medio")
    body_aabb = medio["aabb"]
    banda_slots = {
        "head": [1.50, 1.95],
        "body": [1.05, 1.57],
        "shirt": [1.05, 1.57],
        "legs": [0.24, 1.055],
        "feet": [-0.01, 0.25],
    }
    ids = {p["id"] for p in piezas}
    sets = []
    for st in SETS:
        if solo and any(pid not in ids for pid in st["pieces"].values()):
            continue
        sets.append({
            "id": st["id"],
            "name": st["nombre"],
            "faction": st["faction"],
            "tier": st["tier"],
            "pieces": dict(st["pieces"]),
        })

    doc = {
        "meta": {
            "version": 1,
            "generated_by": "blender/make_armor_factory.py",
            "source": ("geometria propia en Blender; medidas del maniqui M0 "
                       "(1.79 m, 20 huesos) y vocabulario de armors.json; "
                       "paletas de world_theme.json"),
            "units": "metros",
            "convention": ("1 u = 1 m; origen en el suelo entre los pies; el "
                           "personaje mira a -Z en Godot (Blender +Y); los 20 "
                           "huesos y su jerarquia son los del maniqui M0"),
            "slots": ["head", "body", "legs", "feet", "shirt"],
            "slot_bands": banda_slots,
            "body_aabb": body_aabb,
            "tolerance": 0.10,
            "max_tris": 500,
            "palettes": PALETAS,
            "sets": sets,
            "notes": [
                "un GLB por pieza; cada pieza trae su armature de 20 huesos y "
                "skin, se monta sobre el Skeleton3D del cuerpo",
                "las piezas son cascaras con grosor: son huecas y se superponen "
                "sin interpenetrarse",
                "los cuerpos comparten huesos y rests con el maniqui: sirven "
                "los clips, el IK y WeaponVisual",
                "la ropa base usa la paleta de faccion (3 colores de "
                "world_theme.json); la armadura es neutra salvo la capucha",
                "slot_bands es la banda vertical que ocupa cada slot en Godot "
                "(y = altura); se usa para validar y separar body/legs",
            ],
        },
        "bodies": cuerpos,
        "pieces": piezas,
        "sets": sets,
    }
    with open(JSON_OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, indent=1, ensure_ascii=False)
        f.write("\n")

    por_slot = {}
    for p in piezas:
        por_slot.setdefault(p["slot"], []).append(p["id"])
    print("\nCATALOGO  %d piezas + %d cuerpos" % (len(piezas), len(cuerpos)))
    for slot in doc["meta"]["slots"]:
        lista = por_slot.get(slot, [])
        print("  %-6s %2d: %s" % (slot, len(lista), ", ".join(lista)))
    print("JSON  %s" % JSON_OUT)
    print("GLB   %s" % OUT_DIR)


if __name__ == "__main__":
    main()
