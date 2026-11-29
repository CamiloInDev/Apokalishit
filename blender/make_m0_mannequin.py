"""Genera el maniqui low-poly M0 (rig + katana) y lo exporta a glTF.

Uso:
    blender -b -P blender/make_m0_mannequin.py

No usa ningun asset de Kenshi: cajas propias, huesos propios, materiales planos.
Salidas:
    blender/m0.blend
    game/assets/models/m0_mannequin.glb

Convenciones:
    - Blender Z-up, el personaje mira hacia +Y  ->  en Godot mira a -Z.
    - Altura ~1.78 m, escala 1.
    - Segmentos rigidos (1 grupo de vertices por caja): look low-poly barato y
      sin artefactos de peso automatico.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BLEND_OUT = os.path.join(ROOT, "blender", "m0.blend")
GLB_OUT = os.path.join(ROOT, "game", "assets", "models", "m0_mannequin.glb")


def limpiar():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.scale_length = 1.0


def material(nombre, color):
    mat = bpy.data.materials.get(nombre)
    if mat is None:
        mat = bpy.data.materials.new(nombre)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.7
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat


def caja(nombre, centro, tam, mat, grupo):
    """Caja centrada en `centro`; todos sus vertices al grupo `grupo`."""
    cx, cy, cz = centro
    sx, sy, sz = (t / 2.0 for t in tam)
    verts = [
        (cx - sx, cy - sy, cz - sz), (cx + sx, cy - sy, cz - sz),
        (cx + sx, cy + sy, cz - sz), (cx - sx, cy + sy, cz - sz),
        (cx - sx, cy - sy, cz + sz), (cx + sx, cy - sy, cz + sz),
        (cx + sx, cy + sy, cz + sz), (cx - sx, cy + sy, cz + sz),
    ]
    caras = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1),
             (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
    mesh = bpy.data.meshes.new(nombre)
    mesh.from_pydata(verts, [], caras)
    mesh.update()
    obj = bpy.data.objects.new(nombre, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    vg = obj.vertex_groups.new(name=grupo)
    vg.add(list(range(len(verts))), 1.0, "REPLACE")
    for poly in mesh.polygons:
        poly.use_smooth = False
    return obj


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


PARTES = [
    # nombre,      centro,             tamano,               material,   hueso
    ("hips",       (0, 0, 1.00),       (0.30, 0.19, 0.16),   "cloth",    "hips"),
    ("torso",      (0, 0, 1.27),       (0.34, 0.20, 0.44),   "cloth",    "spine"),
    ("chest",      (0, 0, 1.44),       (0.36, 0.21, 0.12),   "cloth",    "chest"),
    ("neck",       (0, 0, 1.54),       (0.10, 0.10, 0.10),   "skin",     "neck"),
    ("head",       (0, 0.01, 1.67),    (0.19, 0.20, 0.20),   "skin",     "head"),
    ("brazo.L",    (0.24, 0, 1.31),    (0.09, 0.09, 0.28),   "skin",     "upperarm.L"),
    ("ante.L",     (0.24, 0, 1.06),    (0.08, 0.08, 0.26),   "dark",     "forearm.L"),
    ("mano.L",     (0.24, 0, 0.88),    (0.08, 0.08, 0.12),   "skin",     "hand.L"),
    ("brazo.R",    (-0.24, 0, 1.31),   (0.09, 0.09, 0.28),   "skin",     "upperarm.R"),
    ("ante.R",     (-0.24, 0, 1.06),   (0.08, 0.08, 0.26),   "dark",     "forearm.R"),
    ("mano.R",     (-0.24, 0, 0.88),   (0.08, 0.08, 0.12),   "skin",     "hand.R"),
    ("muslo.L",    (0.10, 0, 0.735),   (0.12, 0.12, 0.43),   "dark",     "thigh.L"),
    ("pierna.L",   (0.10, 0, 0.31),    (0.10, 0.10, 0.42),   "cloth",    "shin.L"),
    ("pie.L",      (0.10, 0.05, 0.04), (0.11, 0.22, 0.08),   "dark",     "foot.L"),
    ("muslo.R",    (-0.10, 0, 0.735),  (0.12, 0.12, 0.43),   "dark",     "thigh.R"),
    ("pierna.R",   (-0.10, 0, 0.31),   (0.10, 0.10, 0.42),   "cloth",    "shin.R"),
    ("pie.R",      (-0.10, 0.05, 0.04), (0.11, 0.22, 0.08),  "dark",     "foot.R"),
]


def crear_cuerpo(arm_obj):
    mats = {
        "skin": material("M0_Skin", (0.72, 0.55, 0.40)),
        "cloth": material("M0_Cloth", (0.30, 0.32, 0.28)),
        "dark": material("M0_Dark", (0.16, 0.16, 0.17)),
    }
    objs = []
    for nombre, centro, tam, mat, hueso in PARTES:
        objs.append(caja(nombre, centro, tam, mats[mat], hueso))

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


def crear_katana(arm_obj):
    """Katana propia (caja + guarda + mango) emparentada al hueso hand.R.

    La geometria se modela con la hoja hacia +Z; luego se aplica una matriz de
    mundo explicita (giro de -80 grados en X -> hoja casi horizontal al frente,
    y traslacion para que el mango caiga DENTRO de la mano). Se fija
    matrix_world DESPUES de emparentar al hueso: Blender resuelve la base local
    a partir de la matriz de mundo, que es lo unico verificable a ojo.
    """
    mats = {
        "steel": material("M0_Steel", (0.78, 0.80, 0.84)),
        "grip": material("M0_Grip", (0.10, 0.09, 0.08)),
    }
    hoja = caja("hoja", (0, 0, 0.62), (0.045, 0.02, 0.95), mats["steel"], "katana")
    guarda = caja("guarda", (0, 0, 0.145), (0.11, 0.05, 0.02), mats["grip"], "katana")
    mango = caja("mango", (0, 0, 0.06), (0.04, 0.04, 0.17), mats["grip"], "katana")
    bpy.ops.object.select_all(action="DESELECT")
    for o in (hoja, guarda, mango):
        o.select_set(True)
    bpy.context.view_layer.objects.active = hoja
    bpy.ops.object.join()
    katana = bpy.context.active_object
    katana.name = "M0_Katana"
    katana.data.name = "M0_KatanaMesh"
    for vg in list(katana.vertex_groups):
        katana.vertex_groups.remove(vg)

    # centro de la mano (misma coordenada que la caja "mano.R" de PARTES)
    mano = Vector((-0.24, 0.0, 0.88))
    agarre_local = Vector((0.0, 0.0, 0.06))          # centro del mango
    # -140 grados: en reposo la hoja cuelga hacia adelante/abajo (punta a ~11 cm
    # del suelo) y al girar el hombro adelante en el impacto queda horizontal.
    # Con -80 (hoja al frente) el golpe terminaba apuntando al cielo.
    giro = Matrix.Rotation(math.radians(-140.0), 4, "X")
    destino = Matrix.Translation(mano - giro.to_3x3() @ agarre_local) @ giro

    katana.parent = arm_obj
    katana.parent_type = "BONE"
    katana.parent_bone = "hand.R"
    katana.matrix_parent_inverse.identity()
    katana.matrix_world = destino
    return katana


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

    tris = sum(len(p.vertices) - 2 for p in cuerpo.data.polygons)
    print("M0 OK  cuerpo=%d verts/%d tris  katana=%d verts"
          % (len(cuerpo.data.vertices), tris, len(katana.data.vertices)))
    print("BLEND  %s" % BLEND_OUT)
    print("GLB    %s (%d bytes)" % (GLB_OUT, os.path.getsize(GLB_OUT)))


if __name__ == "__main__":
    main()
