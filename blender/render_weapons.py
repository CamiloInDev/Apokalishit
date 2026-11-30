"""Renderiza una hoja de contactos por arma (carril BY).

Uso:
    blender -b -P blender/render_weapons.py            (las 7 armas)
    blender -b -P blender/render_weapons.py -- --only katana,maza

    BY_WEAPON_ZOOM=0.80 blender -b -P blender/render_weapons.py -- --only katana
        acerca el panel de perfil (util para revisar una pieza de cerca); la
        hoja que se guarda entonces NO esta a la escala de la familia.

Lee `game/data/weapon_meshes.json`, importa cada GLB (`game/assets/models/
weapons/`), monta una escena de estudio y renderiza TRES vistas por arma:

    perfil   ortografica, escala FIJA (1.45 m de alto): todas las hojas se
             pueden comparar entre si y una regla de 1 m con marcas de 5 cm da
             la escala. El filo mira a la derecha.
    3/4      perspectiva encuadrada al arma: se ve el volumen y el filo.
    punta    macro del ultimo tramo: punta, bisel y lomo.

La navaja plegable lleva un cuarto panel `plegada`: la hoja girada 180 grados
sobre la bisagra (y sacada 1.4 cm en X) para que se apoye en la cara de las
cachas y se vea que el pivote es el correcto.

Las tres vistas se pegan en una sola PNG (numpy, que viene con Blender) con
una nota quemada en cada panel (nombre, largo y tris):

    docs/armas/weapon_<id>_hoja.png

Las vistas sueltas quedan en `blender/renders/weapons/` (ignorado por git).
"""

import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MESH_JSON = os.path.join(ROOT, "game", "data", "weapon_meshes.json")
GLB_DIR = os.path.join(ROOT, "game", "assets", "models", "weapons")
HOJAS = os.path.join(ROOT, "docs", "armas")
CRUDOS = os.path.join(ROOT, "blender", "renders", "weapons")

PI = math.pi
ALTO_PANEL = 840
ANCHO_PANEL = 620
ESCALA_PERFIL = 1.45      # metros de alto de la vista de perfil (fija)
# BY_WEAPON_ZOOM=0.8 renderiza el perfil mas cerca (solo para revisar una pieza)
ESCALA_PERFIL = float(os.environ.get("BY_WEAPON_ZOOM", ESCALA_PERFIL))


# --------------------------------------------------------------------------
# escena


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
    mat.diffuse_color = (*color, 1.0)
    return mat


def importar(glb):
    antes = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=glb)
    return [o for o in bpy.data.objects if o not in antes and o.type == "MESH"]


def caja(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def regla():
    """Regla de 1 m con marcas de 5 cm, al lado del arma en la vista de perfil."""
    for k in range(20):
        color = (0.55, 0.57, 0.60) if k % 2 == 0 else (0.10, 0.10, 0.10)
        mat = material("Regla_%d" % (k % 2), color, 0.1, 0.6)
        z0 = k * 0.05
        malla = bpy.data.meshes.new("regla_%d" % k)
        s, t = 0.006, 0.005      # media anchura en Y, semigrosor en X
        verts = [(-t, -s, z0), (t, -s, z0), (t, s, z0), (-t, s, z0),
                 (-t, -s, z0 + 0.05), (t, -s, z0 + 0.05),
                 (t, s, z0 + 0.05), (-t, s, z0 + 0.05)]
        caras = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
                 (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        malla.from_pydata(verts, [], caras)
        malla.update()
        obj = bpy.data.objects.new("regla_%d" % k, malla)
        bpy.context.collection.objects.link(obj)
        obj.data.materials.append(mat)
        obj.location = (-0.30, 0.125, 0.0)


def luces(centro, radio):
    base = max(radio, 0.12)
    for nombre, desvio, pot, tam in (
        ("key", Vector((1.6, -1.9, 1.6)), 110.0, 2.6),
        ("fill", Vector((-1.9, -1.1, 0.5)), 34.0, 3.2),
        ("rim", Vector((0.2, 2.2, 1.1)), 70.0, 2.4),
        ("top", Vector((0.1, -0.2, 2.4)), 45.0, 1.8),
    ):
        luz = bpy.data.lights.new(nombre, "AREA")
        luz.energy = pot * (base / 0.6) ** 2
        luz.size = tam * max(base, 0.2)
        luz.color = (1.0, 0.96, 0.90) if nombre == "key" else (
            (0.82, 0.88, 1.0) if nombre == "fill" else (1.0, 0.92, 0.80))
        obj = bpy.data.objects.new(nombre, luz)
        obj.location = centro + desvio.normalized() * (2.6 * base)
        bpy.context.collection.objects.link(obj)
        mirar_a(obj, centro, Vector((0, 0, 1)))


def mirar_a(obj, objetivo, arriba=Vector((0, 0, 1))):
    """Orienta el objeto (luz o camara) de modo que su -Z mire al objetivo."""
    f = (objetivo - obj.location)
    if f.length < 1e-6:
        return
    f.normalize()
    if abs(f.dot(arriba)) > 0.995:
        arriba = Vector((0, 1, 0))
    derecha = f.cross(arriba).normalized()
    arriba2 = derecha.cross(f).normalized()
    atras = -f
    obj.matrix_world = Matrix((
        (derecha.x, arriba2.x, atras.x, obj.location.x),
        (derecha.y, arriba2.y, atras.y, obj.location.y),
        (derecha.z, arriba2.z, atras.z, obj.location.z),
        (0.0, 0.0, 0.0, 1.0),
    ))


def motor(escena):
    for nombre in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        try:
            escena.render.engine = nombre
            return nombre
        except TypeError:
            continue
    return escena.render.engine


def preparar_escena(nota, con_regla):
    escena = bpy.context.scene
    usado = motor(escena)
    escena.render.resolution_x = ANCHO_PANEL
    escena.render.resolution_y = ALTO_PANEL
    escena.render.resolution_percentage = 100
    escena.render.film_transparent = False
    escena.render.image_settings.file_format = "PNG"
    escena.render.image_settings.color_mode = "RGB"
    escena.render.image_settings.compression = 100
    escena.render.dither_intensity = 0.0
    try:
        escena.view_settings.view_transform = "AgX"
        escena.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass

    mundo = bpy.data.worlds.new("hoja_mundo")
    mundo.use_nodes = True
    fondo = next(n for n in mundo.node_tree.nodes if n.type == "BACKGROUND")
    fondo.inputs[0].default_value = (0.13, 0.14, 0.16, 1.0)
    fondo.inputs[1].default_value = 0.45
    escena.world = mundo

    if usado == "BLENDER_WORKBENCH":
        sombreado = escena.display.shading
        sombreado.light = "STUDIO"
        sombreado.color_type = "MATERIAL"
        sombreado.show_cavity = True
        sombreado.cavity_type = "BOTH"
        sombreado.show_shadows = True
    else:
        try:
            escena.eevee.taa_render_samples = 32
        except AttributeError:
            pass

    # nota quemada en el panel (nombre, largo y tris)
    try:
        r = escena.render
        r.use_stamp = True
        for bandera in ("use_stamp_date", "use_stamp_time", "use_stamp_render_time",
                        "use_stamp_frame", "use_stamp_scene", "use_stamp_camera",
                        "use_stamp_filename", "use_stamp_lens", "use_stamp_marker",
                        "use_stamp_memory", "use_stamp_hostname", "use_stamp_frame_range"):
            if hasattr(r, bandera):
                setattr(r, bandera, False)
        r.use_stamp_note = True
        r.stamp_note_text = "  " + nota
        r.stamp_font_size = 14
        r.stamp_foreground = (1.0, 1.0, 1.0, 1.0)
        r.stamp_background = (0.0, 0.0, 0.0, 0.55)
    except AttributeError as exc:
        print("AVISO: sin nota en la imagen (%s)" % exc)

    if con_regla:
        regla()
    return usado


# --------------------------------------------------------------------------
# vistas


def vista(escena, cam, nombre, archivo):
    escena.camera = cam
    escena.render.filepath = archivo
    bpy.ops.render.render(write_still=True)
    print("RENDER %s" % archivo)


def camara(escena, nombre):
    datos = bpy.data.cameras.new(nombre)
    cam = bpy.data.objects.new(nombre, datos)
    bpy.context.collection.objects.link(cam)
    escena.camera = cam
    return cam


def hoja_contacto(paneles, salida):
    """Pega las tres vistas en una fila (numpy) y guarda la PNG."""
    trozos = []
    ancho, alto = 0, 0
    for p in paneles:
        img = bpy.data.images.load(p)
        img.colorspace_settings.name = "Non-Color"   # bytes tal cual
        w, h = img.size
        arr = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        trozos.append(arr)
        ancho += w
        alto = max(alto, h)
        bpy.data.images.remove(img)
    hoja = np.concatenate(trozos, axis=1)
    salida_img = bpy.data.images.new("hoja", width=hoja.shape[1],
                                     height=hoja.shape[0], alpha=False)
    salida_img.colorspace_settings.name = "Non-Color"
    salida_img.pixels = hoja.ravel()
    salida_img.file_format = "PNG"
    salida_img.filepath_raw = salida
    salida_img.save()
    bpy.data.images.remove(salida_img)
    print("HOJA %s (%dx%d)" % (salida, ancho, alto))


def panel_tres_cuartos(glb, nota, archivo, plegar=False):
    """Vista 3/4 en perspectiva, encuadrada al arma (o plegada, en la navaja)."""
    limpiar()
    objs = importar(glb)
    if plegar:
        for o in bpy.data.objects:
            if o.name.split(".")[0] == "hoja":
                o.rotation_mode = "XYZ"
                # 180 grados sobre el eje de la bisagra: la hoja queda paralela
                # a las cachas. Se separa 1.4 cm en X (el grueso de la cacha)
                # para que se apoye en su cara y se vea plegada, no atravesada.
                o.rotation_euler = (math.radians(180.0), 0.0, 0.0)
                o.location.x = 0.014
        bpy.context.view_layer.update()
    lo, hi = caja(objs)
    centro = (lo + hi) * 0.5
    radio = max((hi - lo).length * 0.5, 0.08)
    preparar_escena(nota, con_regla=False)
    luces(centro, radio)
    cam = camara(bpy.context.scene, "cam_tres")
    cam.data.type = "PERSP"
    cam.data.lens = 55.0
    fov = 2.0 * math.atan(18.0 / cam.data.lens)
    dist = radio / math.tan(fov * 0.5) * 1.42
    cam.location = centro + Vector((0.85, -1.0, 0.55)).normalized() * dist
    mirar_a(cam, centro)
    vista(bpy.context.scene, cam, "tres_cuartos", archivo)
    return archivo


def render_arma(arma):
    wid = arma["id"]
    glb = os.path.join(GLB_DIR, arma["file"])
    nota = "%s  |  %.3f m  |  %d tris" % (wid, arma["total_length_m"], arma["tris"])
    os.makedirs(CRUDOS, exist_ok=True)
    os.makedirs(HOJAS, exist_ok=True)
    paneles = []

    # --- perfil: escala fija para comparar la familia -------------------
    limpiar()
    objs = importar(glb)
    lo, hi = caja(objs)
    centro = (lo + hi) * 0.5
    alto = max(hi.z - lo.z, 0.05)
    usado = preparar_escena("perfil  |  " + nota, con_regla=True)
    luces(centro, alto * 0.5)
    cam = camara(bpy.context.scene, "cam_perfil")
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = ESCALA_PERFIL
    objetivo = Vector((centro.x, 0.0, ESCALA_PERFIL * 0.47))
    cam.location = Vector((centro.x - 3.0, 0.0, objetivo.z))
    mirar_a(cam, objetivo)
    panel = os.path.join(CRUDOS, "%s_perfil.png" % wid)
    vista(bpy.context.scene, cam, "perfil", panel)
    paneles.append(panel)
    print("MOTOR %s" % usado)

    # --- 3/4: perspectiva encuadrada ------------------------------------
    paneles.append(panel_tres_cuartos(
        glb, "3/4  |  " + nota, os.path.join(CRUDOS, "%s_tres_cuartos.png" % wid)))

    # --- punta: macro del ultimo tramo ----------------------------------
    limpiar()
    objs = importar(glb)
    lo, hi = caja(objs)
    largo = max(hi.z - lo.z, 0.05)
    alto_macro = min(0.20, largo * 0.35)
    z_centro = hi.z - alto_macro * 0.34
    puntos = [o.matrix_world @ v.co for o in objs for v in o.data.vertices
              if abs((o.matrix_world @ v.co).z - z_centro) < alto_macro * 0.35]
    if not puntos:
        puntos = [Vector((0.0, 0.0, z_centro))]
    objetivo = sum(puntos, Vector()) / len(puntos)
    objetivo.z = z_centro
    preparar_escena("punta  |  " + nota, con_regla=False)
    luces(objetivo, largo * 0.5)
    cam = camara(bpy.context.scene, "cam_punta")
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = alto_macro
    cam.location = objetivo + Vector((-1.0, -0.30, 0.10)).normalized() * 0.6
    mirar_a(cam, objetivo)
    panel = os.path.join(CRUDOS, "%s_punta.png" % wid)
    vista(bpy.context.scene, cam, "punta", panel)
    paneles.append(panel)

    # --- la navaja se demuestra plegada: la hoja gira en la bisagra ------
    if arma["kind"] == "folding":
        paneles.append(panel_tres_cuartos(
            glb, "plegada  |  " + nota,
            os.path.join(CRUDOS, "%s_plegada.png" % wid), plegar=True))

    hoja_contacto(paneles, os.path.join(HOJAS, "weapon_%s_hoja.png" % wid))


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    solo = None
    for i, a in enumerate(args):
        if a == "--only" and i + 1 < len(args):
            solo = [s.strip() for s in args[i + 1].split(",")]

    with open(MESH_JSON, "r", encoding="utf-8") as f:
        doc = json.load(f)
    armas = doc["weapons"]
    if solo:
        armas = [a for a in armas if a["id"] in solo]

    for arma in armas:
        print("\n== %s ==" % arma["id"])
        render_arma(arma)
    print("\nHOJAS OK  %d armas -> %s" % (len(armas), HOJAS))


if __name__ == "__main__":
    main()
