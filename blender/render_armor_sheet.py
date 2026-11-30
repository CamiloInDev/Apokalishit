"""Renderiza las hojas de contactos de la fabrica de armaduras (carril CD).

Uso:
    blender -b -P blender/render_armor_sheet.py
    blender -b -P blender/render_armor_sheet.py -- --only head,conjunto
    CD_ARMOR_PX=700 blender -b -P blender/render_armor_sheet.py

Lee `game/data/armor_meshes.json`, importa los GLB de
`game/assets/models/armor/`, monta cada variante sobre el cuerpo medio (o sobre
el que pida la hoja) y renderiza UNA PNG por hoja en `docs/armaduras/`:

    hoja_head.png       los 3 cascos/capuchas
    hoja_body.png       los 3 petos + ponchos y ruanas de las 6 facciones
    hoja_legs.png       quijotes/grebas/placas + pantalones de las 6 facciones
    hoja_feet.png       sandalias, botas y botas con placa
    hoja_shirt.png      jubon acolchado + camisas de las 6 facciones
    hoja_ropa_base.png  las 4 prendas x 6 facciones (una fila por prenda)
    hoja_cuerpos.png    las 3 complexiones del maniqui
    hoja_conjunto.png   los 4 conjuntos completos + el pesado girado

Cada celda lleva rotulo quemado (nombre, slot/tier, tris) y las figuras se
colocan en fila; las hojas con muchas variantes se montan por filas y se pegan
con numpy (viene con Blender). Los paneles crudos quedan en
`blender/renders/armor/` (ignorado por git).

Las figuras se giran 180 grados para mirar a la camara (que esta en -Y): asi
se ve la CARA de un personaje que en el GLB mira a -Z de Godot.
"""

import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MESH_JSON = os.path.join(ROOT, "game", "data", "armor_meshes.json")
GLB_DIR = os.path.join(ROOT, "game", "assets", "models", "armor")
HOJAS = os.path.join(ROOT, "docs", "armaduras")
CRUDOS = os.path.join(ROOT, "blender", "renders", "armor")

PI = math.pi
ESPACIO = 0.78              # metros entre figuras
ALTO_PX = int(os.environ.get("CD_ARMOR_PX", "560"))
ALTO_ESCENA = 2.15          # metros de alto del encuadre por defecto
CENTRO_ESCENA = 1.03        # altura del centro del encuadre por defecto
FACCIONES = [("velados", "procesion_del_clavo"),
             ("toxicos", "cortocircuito"),
             ("tandasur", "arco_quemado"),
             ("llano", "guardia_del_llano"),
             ("salineros", "los_salineros"),
             ("contaduria", "la_contaduria")]


# --------------------------------------------------------------------------
# escena


def limpiar():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.scale_length = 1.0


def material(nombre, color, metalico=0.0, rugosidad=0.7, emision=0.0):
    mat = bpy.data.materials.get(nombre)
    if mat is None:
        mat = bpy.data.materials.new(nombre)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rugosidad
    bsdf.inputs["Metallic"].default_value = metalico
    if emision > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*color, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emision
    mat.diffuse_color = (*color, 1.0)
    return mat


def importar(glb):
    antes = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=glb)
    nuevos = [o for o in bpy.data.objects if o not in antes]
    # el addon BlenderMCP deja un Icosphere suelto en cada import: fuera
    basura = [o for o in nuevos if o.type == "MESH" and o.parent is None]
    for o in basura:
        bpy.data.objects.remove(o, do_unlink=True)
        nuevos.remove(o)
    return nuevos


def mover(objs, dx, rot_deg):
    """Coloca el grupo importado en su celda y lo gira sobre el suelo.

    Solo se mueve/giro el ARMATURE (raiz del GLB): las mallas cuelgan de el y
    le siguen. Ojo: el importador glTF deja los objetos en modo cuaternion, asi
    que hay que fijar `rotation_mode` antes de tocar `rotation_euler`.
    """
    rot = math.radians(rot_deg)
    for o in objs:
        if o.type == "ARMATURE" and o.parent is None:
            o.location.x += dx
            o.rotation_mode = "XYZ"
            o.rotation_euler.z += rot
    bpy.context.view_layer.update()


def caja(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs if o.type == "MESH"
           for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts),
                 min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts),
                 max(p.z for p in pts)))
    return lo, hi


def mirar_a(obj, objetivo, arriba=Vector((0, 0, 1))):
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


def luces(centro, radio):
    base = max(radio, 0.4)
    for nombre, desvio, pot, tam in (
        ("key", Vector((1.5, -1.9, 1.8)), 200.0, 3.0),
        ("fill", Vector((-1.9, -1.4, 0.9)), 90.0, 3.6),
        ("rim", Vector((0.2, 2.0, 1.6)), 150.0, 2.6),
        ("top", Vector((0.0, -0.3, 2.6)), 45.0, 2.0),
    ):
        luz = bpy.data.lights.new(nombre, "AREA")
        luz.energy = pot * (base / 1.2) ** 2
        luz.size = tam * max(base / 1.2, 0.8)
        luz.color = (1.0, 0.96, 0.90) if nombre == "key" else (
            (0.82, 0.88, 1.0) if nombre == "fill" else (1.0, 0.92, 0.80))
        obj = bpy.data.objects.new(nombre, luz)
        obj.location = centro + desvio.normalized() * (3.6 * base)
        bpy.context.collection.objects.link(obj)
        mirar_a(obj, centro)


def suelo():
    malla = bpy.data.meshes.new("suelo")
    s = 14.0
    malla.from_pydata([(-s, -s, -0.002), (s, -s, -0.002), (s, s, -0.002),
                       (-s, s, -0.002)], [], [(0, 1, 2, 3)])
    malla.update()
    obj = bpy.data.objects.new("suelo", malla)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(material("Hoja_Suelo", (0.17, 0.16, 0.15), 0.0, 0.92))
    return obj


def rotulo(texto, x, y, z, tam=0.045, mat=None):
    curva = bpy.data.curves.new("rotulo", "FONT")
    curva.body = texto
    curva.align_x = "CENTER"
    curva.align_y = "CENTER"
    curva.size = tam
    curva.space_line = 0.85
    obj = bpy.data.objects.new("rotulo", curva)
    bpy.context.collection.objects.link(obj)
    obj.location = (x, y, z)
    # el texto nace en XY mirando a +Z: 90 en X lo deja de pie y 180 en Z lo
    # gira hacia la camara (+Y) sin espejarlo
    obj.rotation_euler = (PI / 2.0, 0.0, PI)
    obj.data.materials.append(mat or material(
        "Hoja_Tinta", (0.92, 0.90, 0.84), 0.0, 0.6, emision=0.35))
    return obj


# --------------------------------------------------------------------------
# hojas


def preparar_escena(ancho_m, cols, filas, alto_m):
    escena = bpy.context.scene
    usado = motor(escena)
    alto = ALTO_PX * filas
    ancho = max(320, int(round(ALTO_PX * filas * ancho_m / alto_m)))
    escena.render.resolution_x = min(ancho, 4000)
    escena.render.resolution_y = alto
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
    fondo.inputs[0].default_value = (0.20, 0.21, 0.24, 1.0)
    fondo.inputs[1].default_value = 0.55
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
            escena.eevee.taa_render_samples = 24
        except AttributeError:
            pass
        luces(Vector((0.0, 0.0, 1.0)), max(cols * ESPACIO, 1.6) * 0.35)
    suelo()
    return usado, ancho, alto


def camara(cols, alto_m, centro):
    datos = bpy.data.cameras.new("cam")
    datos.type = "ORTHO"
    ancho_m = cols * ESPACIO + 0.30
    datos.ortho_scale = max(ancho_m, alto_m)
    cam = bpy.data.objects.new("cam", datos)
    bpy.context.collection.objects.link(cam)
    cam.location = (0.0, 6.0, centro)
    mirar_a(cam, Vector((0.0, 0.0, centro)))
    bpy.context.scene.camera = cam
    return cam


def fila(celdas, cols, archivo, alto_m, centro):
    """Renderiza una fila de celdas (una figura por celda) a `archivo`."""
    limpiar()                       # cada fila es una escena nueva
    usado, ancho, alto = preparar_escena(cols * ESPACIO + 0.30, cols, 1, alto_m)
    camara(cols, alto_m, centro)
    x0 = (len(celdas) - 1) * ESPACIO * 0.5
    z_rotulo = centro + alto_m * 0.5 - 0.085
    for i, celda in enumerate(celdas):
        # la camara mira desde +Y, asi que su derecha es -X: la primera celda
        # va al +X para salir a la izquierda de la imagen
        dx = x0 - i * ESPACIO
        objs = []
        cuerpo = celda.get("cuerpo")
        if cuerpo:
            objs += importar(os.path.join(GLB_DIR, "body_%s.glb" % cuerpo))
        for pid in celda.get("piezas", []):
            entrada = PIEZAS[pid]
            objs += importar(os.path.join(GLB_DIR, entrada["file"]))
        mover(objs, dx, celda.get("rot", 0.0))
        if celda.get("titulo"):
            rotulo(celda["titulo"], dx, 0.55, z_rotulo)
        print("  celda %-28s x=%+.2f  %d objetos"
              % (celda.get("titulo", "").splitlines()[0], dx, len(objs)))
    bpy.context.scene.render.filepath = archivo
    bpy.ops.render.render(write_still=True)
    print("RENDER %s  (%s)" % (archivo, usado))
    return archivo


def pegar(paneles, salida):
    trozos = []
    for p in paneles:
        img = bpy.data.images.load(p)
        img.colorspace_settings.name = "Non-Color"
        w, h = img.size
        trozos.append(np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4))
        bpy.data.images.remove(img)
    hoja = np.concatenate(list(reversed(trozos)), axis=0)
    salida_img = bpy.data.images.new("hoja", width=hoja.shape[1],
                                     height=hoja.shape[0], alpha=False)
    salida_img.colorspace_settings.name = "Non-Color"
    salida_img.pixels = hoja.ravel()
    salida_img.file_format = "PNG"
    salida_img.filepath_raw = salida
    salida_img.save()
    bpy.data.images.remove(salida_img)
    print("HOJA %s (%dx%d)" % (salida, hoja.shape[1], hoja.shape[0]))


def hoja(nombre, celdas, cols, alto_m=None, centro=None):
    os.makedirs(CRUDOS, exist_ok=True)
    os.makedirs(HOJAS, exist_ok=True)
    alto_m = alto_m or ALTO_ESCENA
    centro = centro if centro is not None else CENTRO_ESCENA
    paneles = []
    for r in range(0, len(celdas), cols):
        grupo = celdas[r:r + cols]
        limpio = nombre.replace("/", "_")
        panel = os.path.join(CRUDOS, "%s_fila%d.png" % (limpio, r // cols))
        paneles.append(fila(grupo, cols, panel, alto_m, centro))
    pegar(paneles, os.path.join(HOJAS, "hoja_%s.png" % nombre))


# --------------------------------------------------------------------------
# catalogo -> celdas


def titulo_pieza(p):
    return "%s\n%s t%d, %d tris" % (p["id"], p["slot"], p["tier"], p["tris"])


def celda_pieza(pid, cuerpo="medio", rot=0.0):
    return {"cuerpo": cuerpo, "piezas": [pid], "rot": rot,
            "titulo": titulo_pieza(PIEZAS[pid])}


def por_slot(slot, kind=None):
    out = [p for p in PIEZAS.values() if p["slot"] == slot
           and (kind is None or p["kind"] == kind)]
    return sorted(out, key=lambda p: (p["tier"], p["id"]))


PIEZAS = {}


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    solo = None
    for i, a in enumerate(args):
        if a == "--only" and i + 1 < len(args):
            solo = {s.strip() for s in args[i + 1].split(",")}
    print("== hojas de armaduras (carril CD) ==")
    hojas_deseadas = ["head", "body", "legs", "feet", "shirt", "ropa_base",
                      "cuerpos", "conjunto"]
    if solo:
        hojas_deseadas = [h for h in hojas_deseadas if h in solo]
    with open(MESH_JSON, "r", encoding="utf-8") as f:
        doc = json.load(f)
    global PIEZAS
    PIEZAS = {p["id"]: p for p in doc["pieces"]}
    for nombre in hojas_deseadas:
        limpiar()
        _una_hoja(nombre, doc)
    print("\nHOJAS OK  %d -> %s" % (len(hojas_deseadas), HOJAS))


def _una_hoja(nombre, doc):
    if nombre == "head":
        hoja("head", [celda_pieza(p["id"]) for p in por_slot("head")], 3,
             alto_m=1.45, centro=1.42)
    elif nombre == "body":
        cuerpo = por_slot("body", "armor") + por_slot("body", "cloth")
        hoja("body", [celda_pieza(p["id"]) for p in cuerpo], 5)
    elif nombre == "legs":
        piernas = por_slot("legs", "armor") + por_slot("legs", "cloth")
        hoja("legs", [celda_pieza(p["id"]) for p in piernas], 5)
    elif nombre == "feet":
        hoja("feet", [celda_pieza(p["id"]) for p in por_slot("feet")], 3,
             alto_m=0.62, centro=0.26)
    elif nombre == "shirt":
        camisas = por_slot("shirt", "armor") + por_slot("shirt", "cloth")
        hoja("shirt", [celda_pieza(p["id"]) for p in camisas], 4)
    elif nombre == "ropa_base":
        celdas = []
        for prenda in ("camisa", "pantalon", "poncho", "ruana"):
            for corto, real in FACCIONES:
                pid = "%s_%s" % (prenda, corto)
                if pid in PIEZAS:
                    celda = celda_pieza(pid)
                    celda["titulo"] = "%s\n%s" % (pid, real)
                    celdas.append(celda)
        hoja("ropa_base", celdas, 6)
    elif nombre == "cuerpos":
        celdas = [{"cuerpo": c["complexion"], "piezas": [], "rot": 0.0,
                   "titulo": "%s\n%+.0f %% grosor"
                   % (c["complexion"], (c["girth_factor"] - 1) * 100)}
                  for c in doc["bodies"]]
        hoja("cuerpos", celdas, 3)
    elif nombre == "conjunto":
        celdas = []
        for st in doc["sets"]:
            celdas.append({
                "cuerpo": "medio",
                "piezas": [st["pieces"][s] for s in ("head", "body", "shirt",
                                                     "legs", "feet")],
                "rot": 0.0,
                "titulo": "%s\n%s" % (st["id"], st["name"]),
            })
        pesado = doc["sets"][2]["pieces"]
        for rot in (45.0, 90.0, 180.0):
            celdas.append({
                "cuerpo": "medio",
                "piezas": [pesado[s] for s in ("head", "body", "shirt",
                                               "legs", "feet")],
                "rot": rot,
                "titulo": "penitente\ngiro %.0f" % rot,
            })
        hoja("conjunto", celdas, 4)


if __name__ == "__main__":
    main()
