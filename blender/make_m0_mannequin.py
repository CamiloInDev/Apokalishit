"""Genera el maniqui low-poly M0 v2 (rig + katana) y lo exporta a glTF.

Uso:
    blender -b -P blender/make_m0_mannequin.py
    blender -b -P blender/make_m0_mannequin.py -- --renders   (ademas, 3 vistas)

No usa ningun asset de Kenshi: geometria propia, huesos propios, materiales
planos. Salidas:
    blender/m0.blend
    game/assets/models/m0_mannequin.glb
    blender/renders/m0_*.png            (solo con --renders)

Convenciones:
    - Blender Z-up, el personaje mira hacia +Y  ->  en Godot mira a -Z.
    - Altura ~1.79 m, escala 1.
    - Segmentos rigidos (1 grupo de vertices por pieza): look low-poly barato y
      sin artefactos de peso automatico. El rig es EXACTAMENTE el de la v1
      (mismos nombres, jerarquia y rests): los tests de Godot miden posiciones
      de huesos y el clip de combate (bone_clip.gd) depende de ellos.

v2 (2026-11-29): mismas cajas -> cuerpos de revolucion facetados (8/6 lados
con tapas), manos con pulgar, pies con forma, cabeza con nariz/menton/orejas,
gorra con visera, cuero (cinturon, braceras, botas, faldon de placas) y
armadura de placas (peto, hombreras, rodilleras). Katana con filo, guarda
octogonal y empunadura.
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BLEND_OUT = os.path.join(ROOT, "blender", "m0.blend")
GLB_OUT = os.path.join(ROOT, "game", "assets", "models", "m0_mannequin.glb")
RENDERS = os.path.join(ROOT, "blender", "renders")

PI = math.pi
DEG = math.radians
CABEZA_ESC = 1.07        # el craneo crece sin tocar el rig (~7.8 cabezas)


def limpiar():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.scale_length = 1.0


def material(nombre, color, metalico=0.0, rugosidad=0.7):
    mat = bpy.data.materials.get(nombre)
    if mat is None:
        mat = bpy.data.materials.new(nombre)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rugosidad
    bsdf.inputs["Metallic"].default_value = metalico
    # el visor del editor y el workbench usan el color difuso
    mat.diffuse_color = (*color, 1.0)
    return mat


# paleta unica del modelo: cuerpo y katana comparten materiales (un material
# redefinido en la katana pisaba el color de la armadura del cuerpo)
PALETA = {   # nombre -> (color lineal, metalico, rugosidad)
    "skin": ((0.58, 0.38, 0.26), 0.00, 0.65),
    "cloth": ((0.30, 0.31, 0.21), 0.00, 0.85),
    "dark": ((0.11, 0.10, 0.09), 0.00, 0.60),
    "steel": ((0.26, 0.28, 0.30), 0.70, 0.45),
    "accent": ((0.38, 0.11, 0.09), 0.00, 0.80),
    "edge": ((0.58, 0.60, 0.62), 0.85, 0.30),
    "grip": ((0.07, 0.06, 0.06), 0.00, 0.55),
}


def mats(nombres=None):
    """Materiales planos de la paleta, ya existentes o nuevos."""
    out = {}
    for clave, (color, metalico, rugosidad) in PALETA.items():
        if nombres is None or clave in nombres:
            out[clave] = material("M0_" + clave.capitalize(), color, metalico, rugosidad)
    return out


# --------------------------------------------------------------------------
# geometria: perfiles 2D + loft de anillos (Z-up)


def perfil_eli(n, rx, ry, fase=0.0):
    """Poligono regular inscrito en la elipse (rx, ry), CCW visto desde +Z."""
    return [(rx * math.cos(fase + 2 * PI * k / n),
             ry * math.sin(fase + 2 * PI * k / n)) for k in range(n)]


def perfil_rect(sx, sy, ch=0.0):
    """Rectangulo de semiejes (sx, sy); con `ch` > 0 las esquinas se achanflan."""
    if ch <= 0.0:
        return [(-sx, -sy), (sx, -sy), (sx, sy), (-sx, sy)]
    return [
        (-sx + ch, -sy), (sx - ch, -sy), (sx, -sy + ch), (sx, sy - ch),
        (sx - ch, sy), (-sx + ch, sy), (-sx, sy - ch), (-sx, -sy + ch),
    ]


def anillo(perfil, z, cx=0.0, cy=0.0):
    """Copia el perfil 2D a la altura z, desplazado (cx, cy)."""
    return [(x + cx, y + cy, z) for (x, y) in perfil]


def anillo_tan(perfil, z, ang, cx, cy):
    """Perfil orientado: su X local va tangencial y su Y local, radial.

    Se usa para las placas del faldon, que cuelgan alrededor de la cadera.
    """
    c, s = math.cos(ang), math.sin(ang)
    out = []
    for x, y in perfil:
        out.append((-x * s + y * c + cx, x * c + y * s + cy, z))
    return out


def pieza(nombre, anillos, mat, grupo):
    """Loft cerrado: anillos de igual numero de vertices, con tapas."""
    n = len(anillos[0])
    if any(len(a) != n for a in anillos):
        raise ValueError("anillos de distinto tamano en " + nombre)
    verts = [v for a in anillos for v in a]
    caras = []
    for r in range(len(anillos) - 1):
        for k in range(n):
            a = r * n + k
            b = r * n + (k + 1) % n
            caras.append((a, b, b + n, a + n))
    caras.append(tuple(range(n - 1, -1, -1)))                       # tapa baja
    caras.append(tuple(range((len(anillos) - 1) * n, len(anillos) * n)))

    mesh = bpy.data.meshes.new(nombre)
    mesh.from_pydata(verts, [], caras)
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)               # afuera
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


def escalar(obj, f_xy, f_z, z0):
    """Escala la malla alrededor de z0 (el objeto y sus grupos no se mueven)."""
    obj.data.transform(
        Matrix.Translation((0.0, 0.0, z0))
        @ Matrix.Diagonal((f_xy, f_xy, f_z, 1.0))
        @ Matrix.Translation((0.0, 0.0, -z0)))


HUESOS = [    # nombre,          head,               tail,               padre
    ("root",          (0, 0, 0.00),       (0, 0, 0.10),       None),
    ("hips",          (0, 0, 0.95),       (0, 0, 1.05),       "root"),
    ("spine",         (0, 0, 1.05),       (0, 0, 1.30),       "hips"),
    ("chest",         (0, 0, 1.30),       (0, 0, 1.50),       "spine"),
    ("neck",          (0, 0, 1.50),       (0, 0, 1.58),       "chest"),
    ("head",          (0, 0, 1.58),       (0, 0, 1.78),       "neck"),
    ("shoulder.L",    (0.05, 0, 1.45),    (0.22, 0, 1.45),    "chest"),
    ("upperarm.L",    (0.22, 0, 1.45),    (0.22, 0, 1.18),    "shoulder.L"),
    ("forearm.L",     (0.22, 0, 1.18),    (0.22, 0, 0.95),    "upperarm.L"),
    ("hand.L",        (0.22, 0, 0.95),    (0.22, 0, 0.84),    "forearm.L"),
    ("shoulder.R",    (-0.05, 0, 1.45),   (-0.22, 0, 1.45),   "chest"),
    ("upperarm.R",    (-0.22, 0, 1.45),   (-0.22, 0, 1.18),   "shoulder.R"),
    ("forearm.R",     (-0.22, 0, 1.18),   (-0.22, 0, 0.95),   "upperarm.R"),
    ("hand.R",        (-0.22, 0, 0.95),   (-0.22, 0, 0.84),   "forearm.R"),
    ("thigh.L",       (0.10, 0, 0.95),    (0.10, 0, 0.52),    "hips"),
    ("shin.L",        (0.10, 0, 0.52),    (0.10, 0, 0.10),    "thigh.L"),
    ("foot.L",        (0.10, 0, 0.10),    (0.10, 0.15, 0.04), "shin.L"),
    ("thigh.R",       (-0.10, 0, 0.95),   (-0.10, 0, 0.52),   "hips"),
    ("shin.R",        (-0.10, 0, 0.52),   (-0.10, 0, 0.10),   "thigh.R"),
    ("foot.R",        (-0.10, 0, 0.10),   (-0.10, 0.15, 0.04), "shin.R"),
]


def crear_armature():
    arm_data = bpy.data.armatures.new("M0_Skeleton")
    arm_obj = bpy.data.objects.new("M0_Rig", arm_data)
    bpy.context.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    creados = {}
    for nombre, head, tail, padre in HUESOS:
        b = arm_data.edit_bones.new(nombre)
        b.head = Vector(head)
        b.tail = Vector(tail)
        b.use_deform = nombre != "root"
        creados[nombre] = b
    for nombre, _h, _t, padre in HUESOS:
        if padre:
            creados[nombre].parent = creados[padre]
            # conecta solo si el head coincide con el tail del padre
            if (creados[nombre].head - creados[padre].tail).length < 1e-6:
                creados[nombre].use_connect = True

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm_obj


# --------------------------------------------------------------------------
# cuerpo


def mats_cuerpo():
    p = mats()
    return {"piel": p["skin"], "tela": p["cloth"], "cuero": p["dark"],
            "acero": p["steel"], "acento": p["accent"]}


def torso(m):
    """Pelvis, tunica, pecho, peto, cinturon y faldon de placas."""
    p = []
    # pelvis / cadera (pantalon)
    p.append(pieza("pelvis", [
        anillo(perfil_eli(8, 0.140, 0.094, PI / 8), 0.895),
        anillo(perfil_eli(8, 0.152, 0.100, PI / 8), 0.960),
        anillo(perfil_eli(8, 0.160, 0.104, PI / 8), 1.020),
        anillo(perfil_eli(8, 0.150, 0.099, PI / 8), 1.075),
    ], m["tela"], "hips"))

    # tunica (cintura -> esternon)
    p.append(pieza("tunica", [
        anillo(perfil_eli(8, 0.143, 0.096, PI / 8), 1.015),
        anillo(perfil_eli(8, 0.150, 0.101, PI / 8), 1.140),
        anillo(perfil_eli(8, 0.163, 0.107, PI / 8), 1.255),
        anillo(perfil_eli(8, 0.170, 0.109, PI / 8), 1.320),
    ], m["tela"], "spine"))

    # pecho (hombros y trapecio)
    p.append(pieza("pecho", [
        anillo(perfil_eli(8, 0.168, 0.107, PI / 8), 1.285),
        anillo(perfil_eli(8, 0.180, 0.112, PI / 8), 1.395),
        anillo(perfil_eli(8, 0.178, 0.104, PI / 8), 1.462),
        anillo(perfil_eli(8, 0.142, 0.088, PI / 8), 1.508),
    ], m["tela"], "chest"))

    # peto de placas en dos piezas: abdomen (hueso spine) y pecho (hueso
    # chest), asi la cintura sigue al torso cuando el clip lo inclina
    p.append(pieza("peto_bajo", [
        anillo(perfil_eli(8, 0.170, 0.107, PI / 8), 1.188),
        anillo(perfil_eli(8, 0.175, 0.111, PI / 8), 1.250),
        anillo(perfil_eli(8, 0.179, 0.113, PI / 8), 1.302),
    ], m["acero"], "spine"))
    p.append(pieza("peto", [
        anillo(perfil_eli(8, 0.178, 0.112, PI / 8), 1.298),
        anillo(perfil_eli(8, 0.190, 0.119, PI / 8), 1.375),
        anillo(perfil_eli(8, 0.189, 0.115, PI / 8), 1.436),
        anillo(perfil_eli(8, 0.172, 0.103, PI / 8), 1.462),
    ], m["acero"], "chest"))

    # cinturon + hebilla
    p.append(pieza("cinturon", [
        anillo(perfil_eli(8, 0.165, 0.107, PI / 8), 1.030),
        anillo(perfil_eli(8, 0.163, 0.105, PI / 8), 1.082),
    ], m["cuero"], "hips"))
    p.append(pieza("hebilla", [
        anillo(perfil_rect(0.028, 0.010, 0.006), 1.036, cy=0.106),
        anillo(perfil_rect(0.028, 0.010, 0.006), 1.076, cy=0.106),
    ], m["acero"], "hips"))

    # remate de cuero en el borde superior del peto (rompe el "barril")
    p.append(pieza("remate_peto", [
        anillo(perfil_eli(8, 0.184, 0.112, PI / 8), 1.434),
        anillo(perfil_eli(8, 0.174, 0.106, PI / 8), 1.468),
    ], m["cuero"], "chest"))

    # faldon: 6 placas de cuero colgando del cinturon (hueco a los lados,
    # por donde pasan los muslos al caminar)
    for k, ang in enumerate((PI / 2, PI / 6, 5 * PI / 6, -PI / 2, -PI / 6, -5 * PI / 6)):
        a = ang
        cx, cy = 0.166 * math.cos(a), 0.109 * math.sin(a)
        p.append(pieza("faldon_%d" % k, [
            anillo_tan(perfil_rect(0.044, 0.008), 1.048, a, cx, cy),
            anillo_tan(perfil_rect(0.042, 0.008), 0.992, a, cx * 1.03, cy * 1.03),
            anillo_tan(perfil_rect(0.037, 0.007), 0.942, a, cx * 1.06, cy * 1.06),
        ], m["cuero"], "hips"))
    return p


def cabeza(m):
    p = []
    # cuello
    p.append(pieza("cuello", [
        anillo(perfil_eli(8, 0.047, 0.049, PI / 8), 1.455),
        anillo(perfil_eli(8, 0.045, 0.047, PI / 8), 1.596),
    ], m["piel"], "neck"))
    # cuello de la tunica
    p.append(pieza("cuello_tela", [
        anillo(perfil_eli(8, 0.080, 0.076, PI / 8), 1.462),
        anillo(perfil_eli(8, 0.058, 0.058, PI / 8), 1.530),
    ], m["tela"], "neck"))

    # piezas que crecen con el craneo (proporcion ~7.8 cabezas)
    cab = []
    # craneo: menton -> mejilla -> sien -> coronilla
    cab.append(pieza("craneo", [
        anillo(perfil_eli(8, 0.048, 0.054, PI / 8), 1.578, cy=0.010),
        anillo(perfil_eli(8, 0.068, 0.076, PI / 8), 1.604, cy=0.010),
        anillo(perfil_eli(8, 0.083, 0.088, PI / 8), 1.643, cy=0.006),
        anillo(perfil_eli(8, 0.088, 0.090, PI / 8), 1.688, cy=0.002),
        anillo(perfil_eli(8, 0.086, 0.088, PI / 8), 1.728, cy=-0.002),
        anillo(perfil_eli(8, 0.072, 0.074, PI / 8), 1.760, cy=-0.006),
        anillo(perfil_eli(8, 0.038, 0.038, PI / 8), 1.778, cy=-0.008),
    ], m["piel"], "head"))

    # nariz (cuña sobre la cara) y orejas
    cab.append(pieza("nariz", [
        anillo(perfil_rect(0.012, 0.009, 0.004), 1.650, cy=0.074),
        anillo(perfil_rect(0.014, 0.016, 0.005), 1.672, cy=0.088),
        anillo(perfil_rect(0.010, 0.008, 0.004), 1.696, cy=0.078),
    ], m["piel"], "head"))
    for lado in (1, -1):
        cab.append(pieza("oreja_%s" % ("L" if lado > 0 else "R"), [
            anillo(perfil_rect(0.007, 0.017, 0.005), 1.660, cx=0.089 * lado, cy=0.004),
            anillo(perfil_rect(0.006, 0.015, 0.005), 1.706, cx=0.087 * lado, cy=0.004),
        ], m["piel"], "head"))

    # ojos: dos plaquitas oscuras sobre la cara plana del craneo
    for lado in (1, -1):
        cab.append(pieza("ojo_%s" % ("L" if lado > 0 else "R"), [
            anillo(perfil_rect(0.016, 0.005, 0.004), 1.678, cx=0.034 * lado, cy=0.083),
            anillo(perfil_rect(0.016, 0.005, 0.004), 1.694, cx=0.034 * lado, cy=0.083),
        ], m["cuero"], "head"))

    # gorra con visera
    cab.append(pieza("gorra", [
        anillo(perfil_eli(8, 0.092, 0.096, PI / 8), 1.700, cy=-0.004),
        anillo(perfil_eli(8, 0.091, 0.094, PI / 8), 1.736, cy=-0.006),
        anillo(perfil_eli(8, 0.074, 0.076, PI / 8), 1.774, cy=-0.008),
        anillo(perfil_eli(8, 0.038, 0.038, PI / 8), 1.792, cy=-0.010),
    ], m["acento"], "head"))
    cab.append(pieza("visera", [
        anillo(perfil_rect(0.058, 0.022, 0.010), 1.694, cy=0.094),
        anillo(perfil_rect(0.058, 0.022, 0.010), 1.706, cy=0.094),
    ], m["acento"], "head"))

    for o in cab:
        escalar(o, CABEZA_ESC, 1.03, 1.578)
    p += cab
    return p


def brazo(m, lado):
    """lado +1 = izquierdo (x>0). Hombro, brazo, bracera y mano con pulgar."""
    sfx = "L" if lado > 0 else "R"
    x = 0.22 * lado
    p = []
    # deltoides (sigue al brazo)
    p.append(pieza("deltoides_" + sfx, [
        anillo(perfil_eli(8, 0.052, 0.055, PI / 8), 1.475, cx=0.202 * lado),
        anillo(perfil_eli(8, 0.066, 0.064, PI / 8), 1.437, cx=0.207 * lado),
        anillo(perfil_eli(8, 0.056, 0.056, PI / 8), 1.398, cx=0.213 * lado),
        anillo(perfil_eli(8, 0.049, 0.051, PI / 8), 1.362, cx=0.218 * lado),
    ], m["piel"], "upperarm." + sfx))

    # hombrera de placa (cuelga del hueso shoulder: no acompana al codo)
    p.append(pieza("hombrera_" + sfx, [
        anillo(perfil_eli(8, 0.082, 0.082, PI / 8), 1.452, cx=0.203 * lado),
        anillo(perfil_eli(8, 0.071, 0.073, PI / 8), 1.492, cx=0.200 * lado),
        anillo(perfil_eli(8, 0.040, 0.042, PI / 8), 1.516, cx=0.197 * lado),
    ], m["acero"], "shoulder." + sfx))

    # brazo y antebrazo
    p.append(pieza("brazo_" + sfx, [
        anillo(perfil_eli(6, 0.054, 0.056), 1.450, cx=x),
        anillo(perfil_eli(6, 0.050, 0.052), 1.320, cx=x),
        anillo(perfil_eli(6, 0.045, 0.047), 1.196, cx=x),
    ], m["piel"], "upperarm." + sfx))
    p.append(pieza("antebrazo_" + sfx, [
        anillo(perfil_eli(6, 0.047, 0.049), 1.208, cx=x),
        anillo(perfil_eli(6, 0.046, 0.048), 1.070, cx=x),
        anillo(perfil_eli(6, 0.039, 0.041), 0.972, cx=x),
    ], m["piel"], "forearm." + sfx))

    # bracera de cuero
    p.append(pieza("bracera_" + sfx, [
        anillo(perfil_eli(8, 0.057, 0.059, PI / 8), 1.168, cx=x),
        anillo(perfil_eli(8, 0.053, 0.055, PI / 8), 1.040, cx=x),
    ], m["cuero"], "forearm." + sfx))

    # mano: palma + dedos + pulgar (manopla)
    p.append(pieza("palma_" + sfx, [
        anillo(perfil_eli(6, 0.038, 0.026), 0.968, cx=x),
        anillo(perfil_eli(6, 0.044, 0.030), 0.930, cx=x),
        anillo(perfil_eli(6, 0.040, 0.028), 0.888, cx=x),
    ], m["cuero"], "hand." + sfx))
    p.append(pieza("dedos_" + sfx, [
        anillo(perfil_eli(6, 0.038, 0.026), 0.892, cx=x),
        anillo(perfil_eli(6, 0.034, 0.024), 0.850, cx=x),
        anillo(perfil_eli(6, 0.026, 0.019), 0.828, cx=x),
    ], m["cuero"], "hand." + sfx))
    p.append(pieza("pulgar_" + sfx, [
        anillo(perfil_rect(0.014, 0.014, 0.005), 0.958, cx=x, cy=0.028),
        anillo(perfil_rect(0.012, 0.012, 0.005), 0.912, cx=x - 0.004 * lado, cy=0.040),
    ], m["cuero"], "hand." + sfx))
    return p


def pierna(m, lado):
    sfx = "L" if lado > 0 else "R"
    x = 0.10 * lado
    p = []
    # muslo (pantalon)
    p.append(pieza("muslo_" + sfx, [
        anillo(perfil_eli(6, 0.080, 0.086), 1.000, cx=x),
        anillo(perfil_eli(6, 0.076, 0.082), 0.860, cx=x),
        anillo(perfil_eli(6, 0.068, 0.074), 0.700, cx=x),
        anillo(perfil_eli(6, 0.058, 0.062), 0.522, cx=x),
    ], m["tela"], "thigh." + sfx))

    # bota (pantorrilla) con gemelo
    p.append(pieza("bota_" + sfx, [
        anillo(perfil_eli(6, 0.060, 0.064), 0.548, cx=x),
        anillo(perfil_eli(6, 0.061, 0.070), 0.430, cx=x),
        anillo(perfil_eli(6, 0.051, 0.057), 0.270, cx=x),
        anillo(perfil_eli(6, 0.045, 0.050), 0.115, cx=x),
        anillo(perfil_eli(6, 0.046, 0.052), 0.070, cx=x),
    ], m["cuero"], "shin." + sfx))

    # rodillera de placa
    p.append(pieza("rodillera_" + sfx, [
        anillo(perfil_eli(8, 0.064, 0.070, PI / 8), 0.500, cx=x),
        anillo(perfil_eli(8, 0.062, 0.068, PI / 8), 0.578, cx=x),
    ], m["acero"], "shin." + sfx))

    # pie con forma: talon, empeine y puntera
    p.append(pieza("pie_" + sfx, [
        anillo(perfil_rect(0.055, 0.112, 0.022), 0.004, cx=x, cy=0.032),
        anillo(perfil_rect(0.054, 0.110, 0.022), 0.046, cx=x, cy=0.034),
        anillo(perfil_rect(0.048, 0.076, 0.018), 0.086, cx=x, cy=0.014),
        anillo(perfil_rect(0.044, 0.052, 0.014), 0.118, cx=x, cy=0.000),
    ], m["cuero"], "foot." + sfx))
    return p


def crear_cuerpo(arm_obj):
    m = mats_cuerpo()
    objs = []
    objs += torso(m)
    objs += cabeza(m)
    for lado in (1, -1):
        objs += brazo(m, lado)
        objs += pierna(m, lado)

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    cuerpo = bpy.context.active_object
    cuerpo.name = "M0_Body"
    cuerpo.data.name = "M0_BodyMesh"

    # el join conserva los vertex groups: solo falta el modificador
    mod = cuerpo.modifiers.new("Armature", "ARMATURE")
    mod.object = arm_obj
    cuerpo.parent = arm_obj
    return cuerpo


# --------------------------------------------------------------------------
# katana


def seccion_hoja(w, t, cy):
    """Seccion de la hoja: filo en +Y, lomo en -Y, rombo aplanado."""
    return [
        (0.0, cy + w * 0.5),                    # filo
        (t, cy + w * 0.12),
        (t, cy - w * 0.5),
        (0.0, cy - w * 0.5 - t * 0.7),          # lomo
        (-t, cy - w * 0.5),
        (-t, cy + w * 0.12),
    ]


def crear_katana(arm_obj):
    """Katana propia (hoja con filo + guarda + empunadura) en el hueso hand.R.

    Se modela con la hoja hacia +Z (mango en z~0) y luego se aplica la MISMA
    matriz de mundo de la v1: giro de -140 grados en X y traslacion para que el
    mango caiga DENTRO de la mano (el clip y test_arm.gd dependen de eso).
    """
    m = mats(("steel", "edge", "grip"))
    piezas = []
    # hoja: 4 anillos hexagonales, con curvatura ligera hacia el lomo
    piezas.append(pieza("hoja", [
        [(x, y, 0.196) for x, y in seccion_hoja(0.030, 0.0046, 0.000)],
        [(x, y, 0.520) for x, y in seccion_hoja(0.030, 0.0042, -0.007)],
        [(x, y, 0.840) for x, y in seccion_hoja(0.027, 0.0036, -0.017)],
        [(x, y, 1.098) for x, y in seccion_hoja(0.009, 0.0014, -0.027)],
    ], m["edge"], "katana"))
    # guarda (tsuba) hexagonal
    piezas.append(pieza("tsuba", [
        anillo(perfil_eli(6, 0.050, 0.043), 0.150),
        anillo(perfil_eli(6, 0.050, 0.043), 0.170),
    ], m["steel"], "katana"))
    # empunadura (tsuka) con pomo: baja hasta z=-0.055 para que el AABB cubra
    # con holgura el origen del hueso hand.R (y=0.95) que verifica test_arm.gd
    piezas.append(pieza("tsuka", [
        anillo(perfil_eli(6, 0.019, 0.015), -0.055),
        anillo(perfil_eli(6, 0.021, 0.016), 0.055),
        anillo(perfil_eli(6, 0.019, 0.015), 0.152),
    ], m["grip"], "katana"))

    bpy.ops.object.select_all(action="DESELECT")
    for o in piezas:
        o.select_set(True)
    bpy.context.view_layer.objects.active = piezas[0]
    bpy.ops.object.join()
    katana = bpy.context.active_object
    katana.name = "M0_Katana"
    katana.data.name = "M0_KatanaMesh"
    for vg in list(katana.vertex_groups):
        katana.vertex_groups.remove(vg)

    # centro de la mano y matriz de mundo: IDENTICOS a la v1
    mano = Vector((-0.24, 0.0, 0.88))
    agarre_local = Vector((0.0, 0.0, 0.06))          # centro del mango
    # -140 grados: en reposo la hoja cuelga hacia adelante/abajo y al girar el
    # hombro adelante en el impacto queda horizontal.
    giro = Matrix.Rotation(DEG(-140.0), 4, "X")
    destino = Matrix.Translation(mano - giro.to_3x3() @ agarre_local) @ giro

    katana.parent = arm_obj
    katana.parent_type = "BONE"
    katana.parent_bone = "hand.R"
    katana.matrix_parent_inverse.identity()
    katana.matrix_world = destino
    return katana


# --------------------------------------------------------------------------
# export + renders


def tri_count(*objs):
    total = 0
    for o in objs:
        total += sum(len(p.vertices) - 2 for p in o.data.polygons)
    return total


def _mirar(obj, objetivo):
    direccion = (Vector(objetivo) - obj.location)
    obj.rotation_euler = direccion.to_track_quat("-Z", "Y").to_euler()


def _motor(scene):
    """Elige EEVEE si esta disponible; si no, Workbench (identificadores
    cambian entre versiones: se prueban, no se adivinan)."""
    for nombre in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        try:
            scene.render.engine = nombre
            return nombre
        except TypeError:
            continue
    return scene.render.engine


def _luces():
    for nombre, loc, energia, tam, color in (
        ("key", (2.6, 3.0, 3.2), 260.0, 2.6, (1.0, 0.95, 0.88)),
        ("fill", (-3.4, 2.4, 1.6), 90.0, 3.2, (0.80, 0.87, 1.0)),
        ("rim", (0.4, -3.6, 3.0), 150.0, 2.2, (1.0, 0.90, 0.78)),
    ):
        luz = bpy.data.lights.new(nombre, "AREA")
        luz.energy = energia
        luz.size = tam
        luz.color = color
        obj = bpy.data.objects.new(nombre, luz)
        obj.location = loc
        bpy.context.collection.objects.link(obj)
        _mirar(obj, (0.0, 0.0, 1.0))


def _suelo():
    malla = bpy.data.meshes.new("suelo")
    s = 6.0
    malla.from_pydata([(-s, -s, 0), (s, -s, 0), (s, s, 0), (-s, s, 0)], [],
                      [(0, 1, 2, 3)])
    malla.update()
    obj = bpy.data.objects.new("suelo", malla)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(material("M0_Ground", (0.18, 0.17, 0.16), 0.0, 0.9))
    return obj


def render_vistas(alto=1.79):
    """Tres vistas (frente, perfil y 3/4) a blender/renders/."""
    os.makedirs(RENDERS, exist_ok=True)
    escena = bpy.context.scene
    motor = _motor(escena)
    escena.render.resolution_x = 760
    escena.render.resolution_y = 1040
    escena.render.resolution_percentage = 100
    escena.render.film_transparent = False
    escena.render.image_settings.file_format = "PNG"
    escena.render.image_settings.color_mode = "RGB"
    try:
        escena.view_settings.view_transform = "AgX"
        escena.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass

    mundo = bpy.data.worlds.new("M0_World")
    mundo.use_nodes = True
    fondo = next(n for n in mundo.node_tree.nodes if n.type == "BACKGROUND")
    fondo.inputs[0].default_value = (0.30, 0.32, 0.35, 1.0)
    fondo.inputs[1].default_value = 0.6
    escena.world = mundo

    if motor == "BLENDER_WORKBENCH":
        sombreado = escena.display.shading
        sombreado.light = "STUDIO"
        sombreado.color_type = "MATERIAL"
        sombreado.show_cavity = True
        sombreado.cavity_type = "BOTH"
        sombreado.show_shadows = True
    else:
        try:
            escena.eevee.taa_render_samples = 48
        except AttributeError:
            pass
        _luces()
        _suelo()

    cam_data = bpy.data.cameras.new("cam")
    cam = bpy.data.objects.new("cam", cam_data)
    bpy.context.collection.objects.link(cam)
    escena.camera = cam
    objetivo = (0.0, 0.0, alto * 0.52)

    vistas = (
        ("frente", (0.0, 4.2, alto * 0.52), "ORTHO", 2.05),
        ("perfil", (-4.2, 0.0, alto * 0.52), "ORTHO", 2.05),
        ("tres_cuartos", (-2.9, 2.9, 1.55), "PERSP", 0.0),
    )
    for nombre, loc, tipo, escala in vistas:
        cam.location = loc
        cam_data.type = tipo
        if tipo == "ORTHO":
            cam_data.ortho_scale = escala
        else:
            cam_data.lens = 62.0
        _mirar(cam, objetivo)
        escena.render.filepath = os.path.join(RENDERS, "m0_%s.png" % nombre)
        bpy.ops.render.render(write_still=True)
        print("RENDER %s" % escena.render.filepath)
    return motor


def main():
    limpiar()
    arm_obj = crear_armature()
    cuerpo = crear_cuerpo(arm_obj)
    katana = crear_katana(arm_obj)

    os.makedirs(os.path.dirname(GLB_OUT), exist_ok=True)
    os.makedirs(os.path.dirname(BLEND_OUT), exist_ok=True)

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=GLB_OUT,
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_animations=False,
        use_selection=False,
    )
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)

    tris = tri_count(cuerpo)
    tris_k = tri_count(katana)
    alto = max(v.co.z for v in cuerpo.data.vertices)
    print("M0 v2 OK  cuerpo=%d verts/%d tris  katana=%d verts/%d tris  total=%d"
          % (len(cuerpo.data.vertices), tris, len(katana.data.vertices), tris_k,
             tris + tris_k))
    print("ALTURA   %.3f m   (huesos=%d)" % (alto, len(arm_obj.data.bones)))
    print("BLEND  %s" % BLEND_OUT)
    print("GLB    %s (%d bytes)" % (GLB_OUT, os.path.getsize(GLB_OUT)))

    if "--renders" in sys.argv:
        print("MOTOR  %s" % render_vistas(alto))
        print("RENDERS  %s" % RENDERS)


if __name__ == "__main__":
    main()
