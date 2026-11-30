"""Genera las 7 armas propias low-poly del juego (carril BY) y sus metadatos.

Uso:
    blender -b -P blender/make_weapons.py

No usa ningun asset de Kenshi: la katana reutiliza las MEDIDAS de
`docs/anim-mesh.md` §4 (20 katanas: total 1.18-1.27 m, hoja 4.3-4.7 cm de
ancho, guarda 10-11 cm) y el resto son proporciones de arma real.

Salidas:
    game/assets/models/weapons/weapon_<id>.glb   (7 GLB separados)
    game/data/weapon_meshes.json                 (medidas + empunadura + partes)

Convencion del ARMA (la que acaba en el GLB, es decir, espacio de Godot):
    - origen en la empunadura (base del pomo / culata): el arma empieza en y=0
    - +Y hacia la punta
    - +Z hacia el filo (las armas contundentes: hacia el frente)
    - metros, escala 1

Blender trabaja Z-up con el filo en -Y: `export_scene.gltf(export_yup=True)`
lleva (x, y, z)_blender -> (x, z, -y)_gltf, asi que la hoja queda en +Z
(Blender) -> +Y (Godot) y el filo en -Y (Blender) -> +Z (Godot). Por eso el
filo se modela en -Y: es lo que hace que en Godot caiga en +Z.

La katana es la MISMA pieza del maniqui (`blender/make_m0_mannequin.py`): se
importan sus helpers, su paleta y `KATANA` (medidas), y se copian sus anillos,
asi que mide 1.246 m y 152 tris igual que el arma del rig. Aqui solo cambia el
origen (base del pomo en 0) y el signo del filo.

Las demas armas son geometria propia: loft de anillos con seccion de hoja
(filo, bisel, lomo) o de mango (poligono de 6 u 8 lados), sin texturas y con la
paleta del maniqui (se anaden `wood` para las cachas y `brass` para pasadores).
"""

import json
import math
import os
import sys

import bpy
from mathutils import Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "blender"))
import make_m0_mannequin as maniqui   # helpers, paleta y medidas de la katana

OUT_DIR = os.path.join(ROOT, "game", "assets", "models", "weapons")
JSON_OUT = os.path.join(ROOT, "game", "data", "weapon_meshes.json")
WEAPONS_JSON = os.path.join(ROOT, "game", "data", "weapons.json")

PI = math.pi

# Paleta del maniqui + dos colores que el arma necesita (cachas de madera y
# pasadores de laton). Se crean con el mismo helper para que el look sea el
# mismo: planos, sin texturas.
EXTRA = {
    "wood": ((0.20, 0.12, 0.06), 0.00, 0.82),
    "brass": ((0.46, 0.35, 0.14), 0.80, 0.40),
}


def mats_armas():
    p = maniqui.mats()
    for clave, (color, metalico, rugosidad) in EXTRA.items():
        p[clave] = maniqui.material("M0_" + clave.capitalize(), color,
                                    metalico, rugosidad)
    return p


# --------------------------------------------------------------------------
# geometria


def seccion_filo(w, t, cy=0.0):
    """Seccion de katana (rombo aplanado) espejada: filo en -Y, lomo en +Y.

    Se deriva de la seccion del maniqui (`seccion_hoja`, filo en +Y) negando Y,
    que es justo lo que necesita la convencion del GLB (filo -> +Z en Godot).
    """
    return [(x, -y) for (x, y) in maniqui.seccion_hoja(w, t, cy)]


def seccion_plana(w, t, cy=0.0):
    """Hoja de bisel plano (espada, machete, cuchillo): 8 vertices.

    filo en -Y (arista viva), dos caras planas con bisel y lomo en +Y. El lomo
    es mas grueso que el filo, como una hoja de verdad.
    """
    filo = cy - w * 0.5
    lomo = cy + w * 0.5
    return [
        (0.0, filo),                       # arista del filo
        (t * 0.70, filo + w * 0.22),       # bisel
        (t, cy + w * 0.06),                # cara
        (t * 0.80, lomo - w * 0.10),       # hombro del lomo
        (0.0, lomo),                       # lomo
        (-t * 0.80, lomo - w * 0.10),
        (-t, cy + w * 0.06),
        (-t * 0.70, filo + w * 0.22),
    ]


def hoja(nombre, filas, mat, seccion=seccion_filo):
    """Loft de una hoja: `filas` = [(z, ancho, semigrosor, cy), ...]."""
    anillos = [[(x, y, z) for (x, y) in seccion(w, t, cy)]
               for (z, w, t, cy) in filas]
    return maniqui.pieza(nombre, anillos, mat, "arma")


def mango(nombre, filas, mat, lados=6, fase=0.0):
    """Loft de un mango: `filas` = [(z, rx, ry), ...]."""
    anillos = [maniqui.anillo(maniqui.perfil_eli(lados, rx, ry, fase), z)
               for (z, rx, ry) in filas]
    return maniqui.pieza(nombre, anillos, mat, "arma")


def medidor(nombre, filas, mat, ch=0.0):
    """Pieza de seccion rectangular achaflanada (guardas, virolas, hebillas)."""
    anillos = [maniqui.anillo(maniqui.perfil_rect(rx, ry, ch), z)
               for (z, rx, ry) in filas]
    return maniqui.pieza(nombre, anillos, mat, "arma")


def desplazar(objs, dz):
    """Mueve la malla en Z sin mover el objeto (el origen sigue en 0,0,0)."""
    for o in objs:
        o.data.transform(Matrix.Translation((0.0, 0.0, dz)))


def a_cota_cero(objs):
    """Deja la base de la empunadura en z=0 (origen = culata) y devuelve dz."""
    z0 = min((o.matrix_world @ v.co).z for o in objs for v in o.data.vertices)
    desplazar(objs, -z0)
    return -z0


def unir(objs, nombre):
    """Junta las piezas en una sola malla rigida y limpia los vertex groups."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = nombre
    obj.data.name = nombre + "Mesh"
    for vg in list(obj.vertex_groups):
        obj.vertex_groups.remove(vg)
    return obj


def sin_grupos(obj):
    for vg in list(obj.vertex_groups):
        obj.vertex_groups.remove(vg)


def partes(*rows):
    """Lista de partes con su pivote (en espacio del arma: y = altura)."""
    out = []
    for nombre, rol, y, extra in rows:
        p = {"name": nombre, "role": rol, "pivot": [0.0, round(y, 4), 0.0]}
        p.update(extra or {})
        out.append(p)
    return out


# --------------------------------------------------------------------------
# 1. katana: la pieza del maniqui, mismo largo/ancho/tris


def arma_katana(m):
    palo = maniqui.KATANA
    z0 = palo["hoja_z0"]
    z1 = z0 + palo["hoja_largo"]
    sori = palo["sori"]
    # anillos IDENTICOS a make_m0_mannequin.crear_katana (6 anillos, sori 3 cm)
    filas = [
        (z0, 0.0450, palo["hoja_semigrosor"], 0.0000),
        (0.505, 0.0445, 0.0032, -0.0080),
        (0.790, 0.0430, 0.0029, -0.0180),
        (0.975, 0.0410, 0.0024, -0.0260),
        (1.075, 0.0330, 0.0018, -0.0300),      # yokote
        (z1, 0.0090, 0.0008, -sori),           # punta
    ]
    objs = [hoja("katana_hoja", filas, m["edge"])]
    objs.append(maniqui.pieza("katana_tsuba", [
        maniqui.anillo(maniqui.perfil_rect(palo["guarda_ancho"] * 0.5,
                                           palo["guarda_fondo"] * 0.5, 0.014),
                       palo["guarda_z0"]),
        maniqui.anillo(maniqui.perfil_rect(palo["guarda_ancho"] * 0.5,
                                           palo["guarda_fondo"] * 0.5, 0.014),
                       palo["guarda_z0"] + palo["guarda_espesor"]),
    ], m["steel"], "arma"))
    objs.append(maniqui.pieza("katana_tsuka", [
        maniqui.anillo(maniqui.perfil_eli(6, 0.0215, 0.0170), palo["pomo_z"]),
        maniqui.anillo(maniqui.perfil_eli(6, 0.0235, 0.0185), palo["pomo_z"] + 0.010),
        maniqui.anillo(maniqui.perfil_eli(6, 0.0195, 0.0155), palo["pomo_z"] + 0.028),
        maniqui.anillo(maniqui.perfil_eli(6, 0.0205, 0.0160), 0.055),
        maniqui.anillo(maniqui.perfil_eli(6, 0.0188, 0.0148), palo["mango_z"]),
    ], m["grip"], "arma"))
    a_cota_cero(objs)                       # pomo en z=0 -> total 1.246 m
    guarda_alto = palo["guarda_z0"] + palo["guarda_espesor"] + 0.086
    return {
        "objetos": objs,
        "kind": "sword",
        "blade_length": z1 + 0.086 - guarda_alto,
        "blade_width": palo["hoja_ancho"],
        "grip_offset": 0.06 + 0.086,           # centro del mango
        "grip_rotation": [-140.0, 0.0, 0.0],   # la misma del maniqui (hand.R)
        "partes": partes(
            ("hoja", "blade", z0 + 0.086, None),
            ("guarda", "guard", palo["guarda_z0"] + 0.086, None),
            ("mango", "grip", 0.0, None),
        ),
        "notes": "Misma pieza que el maniqui: medidas de docs/anim-mesh.md §4",
    }


# --------------------------------------------------------------------------
# 2. espada recta: hoja 0.90 m, guarda corta en cruz, pomo


def arma_espada_recta(m):
    man = mango("espada_mango", [
        (0.000, 0.0235, 0.0185),      # pomo
        (0.012, 0.0275, 0.0215),      # pomo (bulbo)
        (0.034, 0.0190, 0.0155),
        (0.130, 0.0182, 0.0148),
        (0.163, 0.0205, 0.0165),      # cuello dentro de la guarda
    ], m["grip"])
    guarda = medidor("espada_guarda", [
        # la cruz va en el ancho de la hoja (Y -> Z en Godot), no en el grosor
        (0.163, 0.018, 0.075),
        (0.181, 0.018, 0.075),
    ], m["steel"], ch=0.006)
    filas = [
        (0.178, 0.048, 0.0032, 0.000),
        (0.400, 0.047, 0.0030, 0.000),
        (0.700, 0.045, 0.0026, 0.000),
        (0.930, 0.041, 0.0022, 0.000),
        (1.010, 0.032, 0.0018, 0.000),   # empieza la punta
        (1.078, 0.005, 0.0007, 0.000),
    ]
    objs = [man, guarda, hoja("espada_hoja", filas, m["edge"], seccion_plana)]
    a_cota_cero(objs)
    return {
        "objetos": objs,
        "kind": "sword",
        "blade_length": 1.078 - 0.181,
        "blade_width": 0.048,
        "grip_offset": 0.085,
        "grip_rotation": [-135.0, 0.0, 0.0],
        "partes": partes(
            ("hoja", "blade", 0.178, None),
            ("guarda", "guard", 0.163, None),
            ("mango", "grip", 0.0, None),
        ),
        "notes": "Hoja recta de 0.90 m, guarda en cruz de 15 cm",
    }


# --------------------------------------------------------------------------
# 3. machete peinilla: la pieza colombiana que faltaba


def arma_peinilla(m):
    cachas = mango("peinilla_cachas", [
        (0.000, 0.0205, 0.0160),
        (0.012, 0.0235, 0.0185),      # culata
        (0.070, 0.0225, 0.0175),
        (0.128, 0.0240, 0.0190),      # entra en la virola
    ], m["wood"])
    virola = medidor("peinilla_virola", [
        (0.126, 0.0262, 0.0208),
        (0.146, 0.0258, 0.0202),
    ], m["steel"], ch=0.006)
    # Hoja de peinilla: lomo casi recto que se curva al final, filo con
    # vientre a 3/4 y punta roma (sin punta de lanza). Cada anillo se define
    # desde el EJE de la hoja (c, en z de Godot) y el ancho w; el lomo queda en
    # c - w/2 y el filo en c + w/2. En Blender la seccion usa cy = -c porque el
    # eje Y se espeja al exportar (el filo tiene que caer en +Z de Godot).
    #   t=0.00  c=0.000  w=0.050   base, en la virola (filo en z=+0.025)
    #   t=0.22  c=0.003  w=0.058
    #   t=0.48  c=0.011  w=0.062
    #   t=0.75  c=0.019  w=0.066   <- VIENTRE: 6.6 cm al 75 % (masa aqui)
    #   t=0.87  c=0.026  w=0.060
    #   t=0.94  c=0.032  w=0.046   el filo sigue casi recto (z=+0.055)
    #   t=0.98  c=0.040  w=0.028   y el LOMO baja a su encuentro
    #   t=1.00  c=0.046  w=0.012   punta roma de 1.2 cm, sobre el filo
    # Lomo casi recto hasta 3/4 y curva al final; eje 4.6 cm, no sable.
    filas = [
        (0.140, 0.050, 0.0028, 0.0000),
        (0.250, 0.058, 0.0026, -0.0030),
        (0.380, 0.062, 0.0024, -0.0110),
        (0.515, 0.066, 0.0022, -0.0190),   # vientre (75 % de la hoja)
        (0.575, 0.060, 0.0020, -0.0260),
        (0.610, 0.046, 0.0016, -0.0320),
        (0.628, 0.028, 0.0010, -0.0400),
        (0.640, 0.012, 0.0006, -0.0460),   # punta roma
    ]
    objs = [cachas, virola, hoja("peinilla_hoja", filas, m["edge"], seccion_plana)]
    a_cota_cero(objs)
    return {
        "objetos": objs,
        "kind": "machete",
        "blade_length": 0.500,
        "blade_width": 0.066,
        "grip_offset": 0.070,
        "grip_rotation": [-135.0, 0.0, 0.0],
        "partes": partes(
            ("hoja", "blade", 0.140, None),
            ("virola", "ferrule", 0.126, None),
            ("cachas", "grip", 0.0, None),
        ),
        "notes": ("Machete colombiano: 50 cm de hoja, vientre de 6.6 cm al "
                  "75 %, lomo casi recto y punta roma"),
    }


# --------------------------------------------------------------------------
# 4. cuchillo de campo: hoja 0.19 m, punta caida


def arma_cuchillo(m):
    mango_c = mango("cuchillo_mango", [
        (0.000, 0.0165, 0.0130),
        (0.010, 0.0180, 0.0145),
        (0.070, 0.0170, 0.0135),
        (0.098, 0.0175, 0.0140),
    ], m["wood"])
    virola = medidor("cuchillo_virola", [
        (0.096, 0.0188, 0.0152),
        (0.110, 0.0184, 0.0148),
    ], m["steel"], ch=0.004)
    filas = [
        (0.108, 0.030, 0.0020, 0.0000),
        (0.210, 0.030, 0.0019, 0.0000),
        (0.260, 0.028, 0.0016, -0.0015),
        (0.298, 0.005, 0.0005, -0.0050),
    ]
    objs = [mango_c, virola, hoja("cuchillo_hoja", filas, m["edge"], seccion_plana)]
    a_cota_cero(objs)
    return {
        "objetos": objs,
        "kind": "knife",
        "blade_length": 0.190,
        "blade_width": 0.030,
        "grip_offset": 0.055,
        "grip_rotation": [-160.0, 0.0, 0.0],
        "partes": partes(
            ("hoja", "blade", 0.108, None),
            ("virola", "ferrule", 0.096, None),
            ("mango", "grip", 0.0, None),
        ),
        "notes": "Cuchillo de campo de 19 cm de hoja con punta caida",
    }


# --------------------------------------------------------------------------
# 5. navaja plegable: dos piezas y la bisagra con pivote


def arma_navaja(m):
    # cachas: mango de madera con la bisagra en el extremo de la hoja
    cachas = mango("navaja_cachas", [
        (0.000, 0.0110, 0.0090),
        (0.010, 0.0125, 0.0102),
        (0.100, 0.0125, 0.0102),
        (0.118, 0.0118, 0.0096),
    ], m["wood"])
    pasador = mango("navaja_pasador", [
        (0.116, 0.0078, 0.0078),
        (0.128, 0.0078, 0.0078),
    ], m["brass"])
    bpy.ops.object.select_all(action="DESELECT")
    cachas.select_set(True)
    pasador.select_set(True)
    bpy.context.view_layer.objects.active = cachas
    bpy.ops.object.join()
    cachas = bpy.context.active_object
    cachas.name = "cachas"
    cachas.data.name = "navaja_cachasMesh"
    sin_grupos(cachas)

    # hoja: objeto aparte y con el ORIGEN EN LA BISAGRA (y=0.118) para poder
    # girarla con una animacion sin tocar las cachas
    bisagra = 0.118
    filas = [
        (bisagra, 0.018, 0.0012, 0.0000),
        (0.170, 0.018, 0.0011, 0.0000),
        (0.200, 0.015, 0.0009, -0.0010),
        (0.220, 0.005, 0.0004, -0.0030),
    ]
    hoja_obj = hoja("hoja", filas, m["edge"], seccion_plana)
    hoja_obj.data.transform(Matrix.Translation((0.0, 0.0, -bisagra)))
    hoja_obj.location = (0.0, 0.0, bisagra)
    sin_grupos(hoja_obj)

    # raiz vacia: asi el GLB lleva "hoja" y "cachas" como nodos hermanos
    raiz = bpy.data.objects.new("navaja", None)
    bpy.context.collection.objects.link(raiz)
    cachas.parent = raiz
    hoja_obj.parent = raiz

    return {
        "objetos": [raiz, hoja_obj, cachas],
        "unir": False,
        "kind": "folding",
        "blade_length": 0.102,
        "blade_width": 0.018,
        "grip_offset": 0.055,
        "grip_rotation": [-160.0, 0.0, 0.0],
        "partes": partes(
            ("hoja", "blade", 0.118, {"node": "hoja", "hinge": True}),
            ("bisagra", "hinge", 0.118, {"node": "cachas"}),
            ("cachas", "grip", 0.0, {"node": "cachas"}),
        ),
        "notes": "Plegable: exportada abierta (0.22 m); 'hoja' gira en la bisagra",
    }


# --------------------------------------------------------------------------
# 6. maza: mango de 0.46 m y cabeza facetada de 8 caras


def arma_maza(m):
    objs = [mango("maza_mango", [
        (0.000, 0.0170, 0.0170),
        (0.012, 0.0184, 0.0184),      # culata
        (0.110, 0.0150, 0.0150),
        (0.330, 0.0142, 0.0142),
        (0.455, 0.0152, 0.0152),
    ], m["wood"])]
    objs.append(mango("maza_virola", [
        (0.440, 0.0235, 0.0235),
        (0.470, 0.0230, 0.0230),
    ], m["steel"]))
    objs.append(mango("maza_cabeza", [
        (0.462, 0.0250, 0.0250),
        (0.492, 0.0380, 0.0380),      # aristas de la maza
        (0.560, 0.0380, 0.0380),
        (0.600, 0.0210, 0.0210),
    ], m["steel"], lados=8, fase=PI / 8))
    a_cota_cero(objs)
    return {
        "objetos": objs,
        "kind": "blunt",
        "blade_length": 0.0,
        "blade_width": 0.076,          # ancho de la cabeza
        "grip_offset": 0.090,
        "grip_rotation": [-110.0, 0.0, 0.0],
        "partes": partes(
            ("cabeza", "head", 0.462, None),
            ("virola", "ferrule", 0.440, None),
            ("mango", "grip", 0.0, None),
        ),
        "notes": "Contundente: 0.60 m, cabeza facetada de 7.6 cm",
    }


# --------------------------------------------------------------------------
# 7. palo: 0.76 m de madera con empunadura de cuero


def arma_palo(m):
    objs = [mango("palo_cuerpo", [
        (0.000, 0.0172, 0.0172),
        (0.012, 0.0178, 0.0178),
        (0.300, 0.0155, 0.0155),
        (0.760, 0.0162, 0.0162),
    ], m["wood"])]
    objs.append(mango("palo_empunadura", [
        (0.000, 0.0198, 0.0198),
        (0.175, 0.0182, 0.0182),
    ], m["grip"]))
    a_cota_cero(objs)
    return {
        "objetos": objs,
        "kind": "staff",
        "blade_length": 0.0,
        "blade_width": 0.031,          # diametro del palo
        "grip_offset": 0.085,
        "grip_rotation": [-90.0, 0.0, 0.0],
        "partes": partes(
            ("cuerpo", "shaft", 0.175, None),
            ("empunadura", "grip", 0.0, None),
        ),
        "notes": "Palo de 0.76 m con empunadura de cuero",
    }


DEFS = [
    ("katana", arma_katana),
    ("espada_recta", arma_espada_recta),
    ("machete_peinilla", arma_peinilla),
    ("cuchillo", arma_cuchillo),
    ("navaja", arma_navaja),
    ("maza", arma_maza),
    ("palo", arma_palo),
]


# --------------------------------------------------------------------------
# export + metadatos


def exportar(path):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_animations=False,
        export_skins=False,
        export_cameras=False,
        export_lights=False,
        export_extras=True,
    )


def aabb(objs):
    xs, ys, zs = [], [], []
    for o in objs:
        if o.type != "MESH":
            continue
        mw = o.matrix_world
        for v in o.data.vertices:
            p = mw @ v.co
            xs.append(p.x)
            ys.append(p.y)
            zs.append(p.z)
    return {
        "min": [min(xs), min(ys), min(zs)],
        "max": [max(xs), max(ys), max(zs)],
    }


def build_weapon(wid, builder):
    maniqui.limpiar()
    bpy.context.scene.unit_settings.scale_length = 1.0
    m = mats_armas()
    info = builder(m)
    objs = info["objetos"]

    if info.get("unir", True):
        mallas = unir(objs, "arma")
        objs = [mallas]
    else:
        for o in objs:
            if o.type == "MESH":
                sin_grupos(o)

    os.makedirs(OUT_DIR, exist_ok=True)
    glb = os.path.join(OUT_DIR, "weapon_%s.glb" % wid)
    exportar(glb)

    mesa = [o for o in objs if o.type == "MESH"]
    caja = aabb(mesa)
    total = caja["max"][2] - caja["min"][2]
    tris = maniqui.tri_count(*mesa)
    mats_usadas = []
    for o in mesa:
        for slot in o.material_slots:
            if slot.material and slot.material.name not in mats_usadas:
                mats_usadas.append(slot.material.name)

    record = {
        "id": wid,
        "kind": info["kind"],
        "file": "weapon_%s.glb" % wid,
        "total_length_m": round(total, 3),
        "blade_length_m": round(info["blade_length"], 3),
        "blade_width_m": round(info["blade_width"], 3),
        "tris": tris,
        "grip_offset": [0.0, round(info["grip_offset"], 3), 0.0],
        "grip_rotation_deg": list(info["grip_rotation"]),
        "parts": info["partes"],
        "materials": mats_usadas,
        "notes": info["notes"],
    }
    print("ARMA %-17s total=%.3f m  hoja=%.3f m  ancho=%.3f m  tris=%3d  "
          "aabb=%.3f..%.3f (y_blender=%.3f..%.3f)"
          % (wid, total, record["blade_length_m"], record["blade_width_m"], tris,
             caja["min"][2], caja["max"][2], caja["min"][1], caja["max"][1]))
    if abs(caja["min"][2]) > 1e-4:
        raise SystemExit("ERROR: %s no arranca en z=0 (z0=%.4f)" % (wid, caja["min"][2]))
    return record, glb


# --------------------------------------------------------------------------
# asignacion tipo de arma -> malla


CATEGORIA_A_MALLA = {
    "katanas": "katana",
    "sabre": "espada_recta",
    "hackers": "machete_peinilla",
    "blunt": "maza",
    "polearm": "palo",
    "heavy": "maza",
}

# excepciones por id (mismo criterio: forma del arma, no del catalogo)
AJUSTES = {
    "iron_stick": "palo",     # es una vara, no una maza
    "staff": "palo",
    "naginata_katana": "katana",
    "heavy_jitte": "maza",
    "jitte": "maza",
}

SIN_MALLA = ("fists", "fists_robo")   # arma desnuda: no lleva malla


def asignaciones(ids_malla):
    with open(WEAPONS_JSON, "r", encoding="utf-8") as f:
        doc = json.load(f)
    asig = {}
    sin_malla = []
    for w in doc["weapons"]:
        wid = w["id"]
        if wid in SIN_MALLA or not w.get("playable"):
            if wid in SIN_MALLA:
                sin_malla.append(wid)
            continue
        malla = AJUSTES.get(wid) or CATEGORIA_A_MALLA.get(w["category"])
        if malla is None:
            continue
        if malla not in ids_malla:
            raise SystemExit("ERROR: la malla %s no existe" % malla)
        asig[wid] = malla
    return asig, sin_malla


def main():
    print("== armas propias (carril BY) ==")
    armas = []
    for wid, builder in DEFS:
        record, glb = build_weapon(wid, builder)
        armas.append(record)
        print("      %s (%d bytes)" % (glb, os.path.getsize(glb)))

    ids = [r["id"] for r in armas]
    asig, sin_malla = asignaciones(ids)
    doc = {
        "meta": {
            "version": 1,
            "generated_by": "blender/make_weapons.py",
            "source": "geometria propia en Blender; medidas de docs/anim-mesh.md §4",
            "convention": (
                "origen en la empunadura (base del mango), +Y hacia la punta, "
                "+Z hacia el filo; metros, escala 1"
            ),
            "units": "metros",
            "default_mesh": "katana",
            "no_mesh": sin_malla,
            "notes": [
                "cada arma es un GLB separado y rigido (sin skin ni animacion)",
                "grip_offset es el punto de agarre en espacio del arma (y = "
                "distancia desde la culata); grip_rotation_deg es la rotacion "
                "Euler XYZ en grados que lleva +Y del arma a la pose de la mano",
                "parts trae el pivote de cada pieza; en la navaja 'hoja' y "
                "'cachas' son nodos distintos y la hoja gira en la bisagra",
                "las armas sin malla propia caen a default_mesh",
            ],
        },
        "weapons": armas,
        "assignments": asig,
    }
    os.makedirs(os.path.dirname(JSON_OUT), exist_ok=True)
    with open(JSON_OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, indent=1, ensure_ascii=False)
        f.write("\n")

    print("\nARMAS OK  %d mallas  %d asignaciones  %d sin malla"
          % (len(armas), len(asig), len(sin_malla)))
    print("JSON  %s" % JSON_OUT)
    print("GLB   %s" % OUT_DIR)


if __name__ == "__main__":
    main()
