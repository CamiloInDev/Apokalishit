#!/usr/bin/env python3
"""validate_armor_meshes.py - valida la fabrica de cuerpos, ropa y armaduras.

Sin dependencias: solo la libreria estandar. Lee `game/data/armor_meshes.json`,
abre cada GLB y lo mide. Comprueba

  * JSON valido (rechaza NaN / Infinity) y claves de nivel superior exactas.
  * `meta` completo: version, generador, unidades, convencion, los 5 slots,
    bandas verticales por slot, AABB del cuerpo, tolerancia 10 %, tope 500 tris
    y paletas.
  * 3 cuerpos (delgado, medio, robusto) con 20 huesos, skin, 1.75-1.81 m de
    alto y AABB igual al declarado.
  * Cada pieza: id unico y slug, slot/tier/kind validos, `covers` coherente con
    el slot, `bones_used` dentro de los 20 huesos, `faction_palette` valida
    contra `world_theme.json`, material de la paleta correcta.
  * **El GLB**: existe, glTF 2, sin texturas, skin con los huesos usados y
    atributos JOINTS_0/WEIGHTS_0; triangulos del GLB = declarados y <= 500.
  * **AABB**: el del GLB coincide con el declarado (+-1 cm), cae dentro del
    cuerpo +-10 % y dentro de la banda vertical de su slot.
  * Ningun slot con menos de 3 piezas; head/body/legs/feet con tiers 0, 1 y 2.
  * Separacion vertical **body vs legs** > 0 en las 9 parejas de armadura.
  * Los conjuntos completos (`sets`) tienen los 5 slots y piezas existentes.
  * Sin nombres del juego de origen ni marcas.

Uso:

    python scripts/validate_armor_meshes.py
    python scripts/validate_armor_meshes.py --input game/data/armor_meshes.json
    python scripts/validate_armor_meshes.py --self-test

Sale 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_JSON = ROOT / "game" / "data" / "armor_meshes.json"
MESH_DIR = ROOT / "game" / "assets" / "models" / "armor"
THEME_JSON = ROOT / "game" / "data" / "world_theme.json"

TOP_KEYS = {"meta", "bodies", "pieces", "sets"}
META_KEYS = {"version", "generated_by", "source", "units", "convention",
             "slots", "slot_bands", "body_aabb", "tolerance", "max_tris",
             "palettes", "sets", "notes"}
BODY_KEYS = {"id", "complexion", "file", "tris", "height_m", "girth_factor",
             "aabb", "regions", "bones_used", "materials", "notes"}
PIECE_KEYS = {"id", "name", "slot", "tier", "kind", "faction_palette", "file",
              "tris", "bones_used", "covers", "aabb", "materials", "notes"}
SET_KEYS = {"id", "name", "faction", "tier", "pieces"}

SLOTS = ("head", "body", "legs", "feet", "shirt")
GROUPS = {"head", "chest", "stomach", "arms", "legs", "forelegs"}
SLOT_GROUP = {"head": {"head"}, "body": {"chest", "stomach"},
              "legs": {"legs"}, "feet": {"forelegs"},
              "shirt": {"chest", "stomach"}}
HUESOS = [
    "root", "hips", "spine", "chest", "neck", "head",
    "shoulder.L", "upperarm.L", "forearm.L", "hand.L",
    "shoulder.R", "upperarm.R", "forearm.R", "hand.R",
    "thigh.L", "shin.L", "foot.L",
    "thigh.R", "shin.R", "foot.R",
]
MAX_TRIS = 500
TOL_M = 0.01          # +-1 cm entre el AABB del GLB y el declarado
TOL_BAND = 0.01       # +-1 cm en los bordes de la banda del slot
SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")
HEX_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")

BANNED = (
    "kenshi", "edgewalker", "catun", "meitou", "scrapmaster", "okran", "shek",
    "hive", "holy nation", "traders guild", "shinobi", "narko", "united cities",
    "nike", "adidas", "puma", "reebok",
)


class Validator:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []
        self.checks = 0

    def ok(self, cond: bool, msg: str) -> bool:
        self.checks += 1
        if not cond:
            self.errors.append(msg)
        return bool(cond)

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)


def reject_constant(value: str):
    raise ValueError(f"constante no permitida: {value}")


def is_num(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)


def is_box(v) -> bool:
    return (isinstance(v, dict) and isinstance(v.get("min"), list)
            and isinstance(v.get("max"), list)
            and len(v["min"]) == 3 and len(v["max"]) == 3
            and all(is_num(x) for x in v["min"] + v["max"]))


# --------------------------------------------------------------------------
# GLB


def load_glb(path: Path):
    """Devuelve (json, errores). Lector minimo de glTF 2.0 binario."""
    errores = []
    data = path.read_bytes()
    if len(data) < 20:
        return None, ["fichero demasiado corto"]
    magic, version, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67:
        errores.append("cabecera que no es 'glTF'")
    if version != 2:
        errores.append("version %d (se esperaba 2)" % version)
    if length != len(data):
        errores.append("longitud de cabecera %d != fichero %d"
                       % (length, len(data)))
    off = 12
    js = None
    while off + 8 <= len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        chunk = data[off + 8:off + 8 + clen]
        if len(chunk) != clen:
            errores.append("chunk truncado")
            break
        if ctype == 0x4E4F534A:
            js = json.loads(chunk.decode("utf-8"))
        off += 8 + clen
    if js is None:
        errores.append("sin chunk JSON")
    return js, errores


def _ident():
    return [[1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]


def _mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)]
            for i in range(4)]


def _node_matrix(node: dict):
    if "matrix" in node:
        m = node["matrix"]
        return [[m[c * 4 + r] for c in range(4)] for r in range(4)]
    t = node.get("translation", [0.0, 0.0, 0.0])
    q = node.get("rotation", [0.0, 0.0, 0.0, 1.0])
    s = node.get("scale", [1.0, 1.0, 1.0])
    x, y, z, w = q
    rot = [
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ]
    m = _ident()
    for i in range(3):
        for j in range(3):
            m[i][j] = rot[i][j] * s[j]
        m[i][3] = t[i]
    return m


def _apply(m, p):
    return [sum(m[i][k] * p[k] for k in range(3)) + m[i][3] for i in range(3)]


def primitivas(js: dict):
    out = []
    nodos = js.get("nodes", [])
    mallas = js.get("meshes", [])
    escenas = js.get("scenes", [])
    raices = escenas[js.get("scene", 0)]["nodes"] if escenas else range(len(nodos))

    def visit(ni, parent):
        m = _mat_mul(parent, _node_matrix(nodos[ni]))
        if "mesh" in nodos[ni]:
            for prim in mallas[nodos[ni]["mesh"]].get("primitives", []):
                out.append((m, prim))
        for hijo in nodos[ni].get("children", []):
            visit(hijo, m)

    for r in raices:
        visit(r, _ident())
    return out


def aabb_gltf(js: dict):
    lo = [math.inf] * 3
    hi = [-math.inf] * 3
    for m, prim in primitivas(js):
        acc = js["accessors"][prim["attributes"]["POSITION"]]
        amin = acc.get("min")
        amax = acc.get("max")
        if not amin or not amax:
            continue
        for cx in (amin[0], amax[0]):
            for cy in (amin[1], amax[1]):
                for cz in (amin[2], amax[2]):
                    p = _apply(m, [cx, cy, cz])
                    for k in range(3):
                        lo[k] = min(lo[k], p[k])
                        hi[k] = max(hi[k], p[k])
    if lo[0] == math.inf:
        return None, None
    return lo, hi


def triangles_gltf(js: dict) -> int:
    total = 0
    for malla in js.get("meshes", []):
        for prim in malla.get("primitives", []):
            if "indices" in prim:
                total += js["accessors"][prim["indices"]]["count"] // 3
            else:
                total += js["accessors"][prim["attributes"]["POSITION"]]["count"] // 3
    return total


def joint_names(js: dict):
    nodos = js.get("nodes", [])
    out = []
    for skin in js.get("skins", []):
        nombres = [nodos[j].get("name", "") for j in skin.get("joints", [])]
        out.append(nombres)
    return out


def primitivas_skin(js: dict) -> list:
    """Primitivas que llevan pesos: las que de verdad se deforman."""
    return [prim for _m, prim in primitivas(js)
            if "JOINTS_0" in prim.get("attributes", {})
            and "WEIGHTS_0" in prim.get("attributes", {})]


def box_dentro(inner, outer, tol_frac: float) -> bool:
    """inner dentro de outer inflado un `tol_frac` de cada dimension."""
    for k in range(3):
        margen = (outer["max"][k] - outer["min"][k]) * tol_frac
        if inner["min"][k] < outer["min"][k] - margen - 1e-9:
            return False
        if inner["max"][k] > outer["max"][k] + margen + 1e-9:
            return False
    return True


# --------------------------------------------------------------------------
# validacion


def validate(doc, theme, v: Validator, mesh_dir: Path) -> None:
    v.ok(isinstance(doc, dict), "el JSON no es un objeto")
    if not isinstance(doc, dict):
        return
    v.ok(set(doc) == TOP_KEYS, "claves de nivel superior %s != %s"
         % (sorted(doc), sorted(TOP_KEYS)))

    meta = doc.get("meta")
    v.ok(isinstance(meta, dict), "falta meta")
    if not isinstance(meta, dict):
        return
    v.ok(set(meta) == META_KEYS, "meta con claves %s" % sorted(meta))
    v.ok(meta.get("version") == 1, "meta.version != 1")
    v.ok(meta.get("generated_by") == "blender/make_armor_factory.py",
         "meta.generated_by inesperado")
    v.ok(meta.get("units") == "metros", "meta.units != metros")
    conv = str(meta.get("convention", ""))
    v.ok("1 u = 1 m" in conv or "1 m" in conv, "meta.convention sin escala")
    v.ok("-Z" in conv, "meta.convention no declara la mirada a -Z")
    v.ok(isinstance(meta.get("notes"), list) and meta["notes"],
         "meta.notes vacio")
    v.ok(meta.get("slots") == list(SLOTS),
         "meta.slots %r != %r" % (meta.get("slots"), list(SLOTS)))
    v.ok(meta.get("tolerance") == 0.10, "meta.tolerance != 0.10")
    v.ok(meta.get("max_tris") == MAX_TRIS,
         "meta.max_tris != %d" % MAX_TRIS)
    bands = meta.get("slot_bands")
    v.ok(isinstance(bands, dict) and set(bands) == set(SLOTS),
         "meta.slot_bands no cubre los 5 slots")
    if isinstance(bands, dict):
        for slot, banda in bands.items():
            v.ok(isinstance(banda, list) and len(banda) == 2
                 and all(is_num(x) for x in banda) and banda[0] < banda[1],
                 "banda de %s mal formada: %r" % (slot, banda))
    body_aabb = meta.get("body_aabb")
    v.ok(is_box(body_aabb), "meta.body_aabb mal formado")

    # --- paletas contra world_theme.json ---
    paletas = meta.get("palettes")
    v.ok(isinstance(paletas, dict) and "neutral" in paletas,
         "meta.palettes sin 'neutral'")
    if isinstance(paletas, dict) and isinstance(theme, dict):
        facciones = {f["id"]: f for f in theme.get("factions", [])
                     if isinstance(f, dict) and "id" in f}
        for pid, pal in paletas.items():
            v.ok(isinstance(pal, dict) and isinstance(pal.get("colors"), list),
                 "paleta %s sin colors" % pid)
            if not isinstance(pal, dict):
                continue
            if pid == "neutral":
                v.ok(pal.get("colors") == [],
                     "la paleta neutral no debe tener colores de faccion")
                v.ok(all(str(m).startswith("M0_") for m in pal.get("materials", [])),
                     "materiales neutrales fuera de M0_*")
                continue
            fac = facciones.get(pid)
            v.ok(fac is not None, "paleta %s no es una faccion del tema" % pid)
            if fac is None:
                continue
            esperado = list(fac.get("colors", []))[:3]
            v.ok(pal.get("colors") == esperado,
                 "colores de %s %r != tema %r" % (pid, pal.get("colors"), esperado))
            v.ok(len(esperado) == 3, "la faccion %s no tiene 3 colores" % pid)
            for c in pal.get("colors", []):
                v.ok(isinstance(c, str) and HEX_RE.match(c) is not None,
                     "color %r de %s no es #RRGGBB" % (c, pid))
            v.ok(pal.get("materials") == ["Fac_%s_%d" % (pid, i + 1)
                                          for i in range(3)],
                 "materiales de %s inesperados" % pid)
    v.ok(set(paletas or {}) >= {"neutral", "procesion_del_clavo",
                                "cortocircuito", "arco_quemado",
                                "guardia_del_llano", "los_salineros",
                                "la_contaduria"},
         "faltan paletas de las 6 facciones")

    # --- cuerpos ---
    cuerpos = doc.get("bodies")
    v.ok(isinstance(cuerpos, list) and len(cuerpos) == 3,
         "se esperan 3 cuerpos (hay %r)"
         % (len(cuerpos) if isinstance(cuerpos, list) else cuerpos))
    cuerpos = cuerpos if isinstance(cuerpos, list) else []
    v.ok([c.get("complexion") for c in cuerpos if isinstance(c, dict)]
         == ["delgado", "medio", "robusto"],
         "complexiones %r" % [c.get("complexion") for c in cuerpos])
    for body in cuerpos:
        if not isinstance(body, dict):
            v.ok(False, "cuerpo que no es un objeto")
            continue
        bid = body.get("id", "?")
        et = "[%s]" % bid
        v.ok(set(body) == BODY_KEYS, "%s claves %s" % (et, sorted(body)))
        v.ok(SLUG_RE.match(str(bid)) is not None, "%s id no es slug" % et)
        v.ok(body.get("file") == "body_%s.glb" % body.get("complexion"),
             "%s file inesperado" % et)
        bytes_ = body.get("bones_used")
        v.ok(isinstance(bytes_, list) and bytes_ == HUESOS,
             "%s bones_used != los 20 huesos del maniqui" % et)
        v.ok(is_box(body.get("aabb")), "%s aabb mal formado" % et)
        alto = body.get("height_m")
        if v.ok(is_num(alto), "%s height_m no es numero" % et):
            v.ok(1.74 <= alto <= 1.82,
                 "%s altura %.3f m fuera de 1.74..1.82" % (et, alto))
        regiones = body.get("regions")
        v.ok(isinstance(regiones, dict) and
             set(regiones) >= {"head", "chest", "arms", "legs", "feet"},
             "%s regions incompletas: %r" % (et, regiones))
        if isinstance(regiones, dict):
            for nombre, caja in regiones.items():
                v.ok(is_box(caja), "%s region %s mal formada" % (et, nombre))
                if is_box(caja) and is_box(body.get("aabb")):
                    v.ok(box_dentro(caja, body["aabb"], 0.001),
                         "%s region %s se sale del cuerpo" % (et, nombre))
        _check_glb(body, v, mesh_dir, et, es_cuerpo=True)

    # --- piezas ---
    piezas = doc.get("pieces")
    v.ok(isinstance(piezas, list), "falta la lista pieces")
    piezas = piezas if isinstance(piezas, list) else []
    ids = [p.get("id") for p in piezas if isinstance(p, dict)]
    v.ok(len(set(ids)) == len(ids), "ids repetidos")
    v.ok(len(ids) >= 30, "solo %d piezas (se esperan >= 30)" % len(ids))
    por_slot = {}
    for p in piezas:
        if isinstance(p, dict):
            por_slot.setdefault(p.get("slot"), []).append(p)
    for slot in SLOTS:
        lista = por_slot.get(slot, [])
        v.ok(len(lista) >= 3,
             "slot %s con %d piezas (minimo 3)" % (slot, len(lista)))
        armaduras = [p for p in lista if p.get("kind") == "armor"]
        v.ok(bool(armaduras), "slot %s sin ninguna pieza de armadura" % slot)
        tiers = {p.get("tier") for p in armaduras}
        if slot != "shirt":
            v.ok(tiers == {0, 1, 2},
                 "slot %s: tiers de armadura %r (se piden 0, 1 y 2)"
                 % (slot, sorted(t for t in tiers if isinstance(t, int))))

    for p in piezas:
        if not isinstance(p, dict):
            v.ok(False, "pieza que no es un objeto")
            continue
        _check_pieza(p, v, mesh_dir, meta)

    # --- body vs legs: separacion vertical > 0 en las 9 parejas ---
    cuerpos_slot = por_slot.get("body", [])
    piernas_slot = por_slot.get("legs", [])
    peor = None
    for b in cuerpos_slot:
        for l in piernas_slot:
            if not (is_box(b.get("aabb")) and is_box(l.get("aabb"))):
                continue
            hueco = b["aabb"]["min"][1] - l["aabb"]["max"][1]
            if peor is None or hueco < peor[2]:
                peor = (b.get("id"), l.get("id"), hueco)
    if peor is not None:
        v.ok(peor[2] > 0.0,
             "body %s choca con legs %s: hueco %.3f m"
             % (peor[0], peor[1], peor[2]))
        v.ok(peor[2] >= 0.01,
             "hueco body/legs minimo %.3f m < 1 cm" % peor[2])

    # --- conjuntos ---
    sets = doc.get("sets")
    v.ok(isinstance(sets, list) and len(sets) >= 3,
         "se esperan >= 3 conjuntos (hay %r)"
         % (len(sets) if isinstance(sets, list) else sets))
    idx = {p.get("id"): p for p in piezas if isinstance(p, dict)}
    for st in sets if isinstance(sets, list) else []:
        if not isinstance(st, dict):
            v.ok(False, "conjunto que no es un objeto")
            continue
        sid = st.get("id", "?")
        v.ok(set(st) == SET_KEYS, "set %s claves %s" % (sid, sorted(st)))
        v.ok(SLUG_RE.match(str(sid)) is not None, "set %s id no es slug" % sid)
        v.ok(st.get("faction") in (paletas or {}),
             "set %s: faccion %r sin paleta" % (sid, st.get("faction")))
        v.ok(st.get("tier") in (0, 1, 2), "set %s: tier invalido" % sid)
        piezas_set = st.get("pieces")
        v.ok(isinstance(piezas_set, dict) and set(piezas_set) == set(SLOTS),
             "set %s no tiene los 5 slots: %r" % (sid, piezas_set))
        if not isinstance(piezas_set, dict):
            continue
        for slot, pid in piezas_set.items():
            v.ok(pid in idx, "set %s: %s -> pieza inexistente %r"
                 % (sid, slot, pid))
            if pid in idx:
                v.ok(idx[pid].get("slot") == slot,
                     "set %s: %s usa %r que es slot %r"
                     % (sid, slot, pid, idx[pid].get("slot")))

    # --- nombres: ni el juego de origen ni marcas ---
    texto = " ".join([str(x) for x in ids]
                     + [str(b.get("file")) for b in cuerpos]
                     + [str(s.get("name")) for s in sets if isinstance(s, dict)])
    bajo = texto.lower()
    for marca in BANNED:
        v.ok(marca not in bajo, "nombre prohibido en el catalogo: %s" % marca)


def _check_pieza(p: dict, v: Validator, mesh_dir: Path, meta: dict) -> None:
    pid = p.get("id", "?")
    et = "[%s]" % pid
    v.ok(set(p) == PIECE_KEYS, "%s claves %s" % (et, sorted(p)))
    v.ok(SLUG_RE.match(str(pid)) is not None, "%s id no es slug" % et)
    v.ok(p.get("slot") in SLOTS, "%s slot %r invalido" % (et, p.get("slot")))
    v.ok(p.get("tier") in (0, 1, 2), "%s tier %r invalido" % (et, p.get("tier")))
    v.ok(p.get("kind") in ("armor", "cloth"),
         "%s kind %r invalido" % (et, p.get("kind")))
    v.ok(p.get("file") == "armor_%s.glb" % pid, "%s file inesperado" % et)
    v.ok(isinstance(p.get("name"), str) and p["name"].strip(),
         "%s sin nombre visible" % et)
    v.ok(isinstance(p.get("notes"), str) and p["notes"].strip(),
         "%s sin notes" % et)

    cubre = p.get("covers")
    v.ok(isinstance(cubre, list) and cubre, "%s covers vacio" % et)
    if isinstance(cubre, list):
        v.ok(set(cubre) <= GROUPS, "%s covers con grupos raros: %r" % (et, cubre))
        req = SLOT_GROUP.get(p.get("slot"), set())
        v.ok(bool(set(cubre) & req),
             "%s no cubre su slot (%s): %r" % (et, p.get("slot"), cubre))

    huesos = p.get("bones_used")
    v.ok(isinstance(huesos, list) and huesos, "%s bones_used vacio" % et)
    if isinstance(huesos, list):
        v.ok(set(huesos) <= set(HUESOS),
             "%s huesos desconocidos: %r" % (et, set(huesos) - set(HUESOS)))

    paletas = meta.get("palettes") or {}
    pal = p.get("faction_palette")
    v.ok(pal in paletas, "%s faction_palette %r sin paleta" % (et, pal))
    mats = p.get("materials")
    v.ok(isinstance(mats, list) and mats, "%s sin materiales" % et)
    if isinstance(mats, list):
        for nombre in mats:
            n = str(nombre)
            if pal == "neutral":
                v.ok(n.startswith("M0_"),
                     "%s material %s no es de la paleta neutra" % (et, n))
            else:
                v.ok(n.startswith("M0_") or n.startswith("Fac_%s_" % pal),
                     "%s material %s no es de %s" % (et, n, pal))

    if not is_box(p.get("aabb")):
        v.ok(False, "%s aabb mal formado" % et)
        return
    aabb = p["aabb"]
    v.ok(aabb["max"][0] > aabb["min"][0] and aabb["max"][1] > aabb["min"][1]
         and aabb["max"][2] > aabb["min"][2],
         "%s AABB degenerado" % et)

    body_aabb = meta.get("body_aabb")
    if is_box(body_aabb):
        v.ok(box_dentro(aabb, body_aabb, float(meta.get("tolerance", 0.10))),
             "%s AABB fuera del cuerpo +-10 %%: %r..%r"
             % (et, aabb["min"], aabb["max"]))

    banda = (meta.get("slot_bands") or {}).get(p.get("slot"))
    if isinstance(banda, list) and len(banda) == 2:
        v.ok(aabb["min"][1] >= banda[0] - TOL_BAND,
             "%s baja a y=%.3f (banda %s desde %.3f)"
             % (et, aabb["min"][1], p.get("slot"), banda[0]))
        v.ok(aabb["max"][1] <= banda[1] + TOL_BAND,
             "%s sube a y=%.3f (banda %s hasta %.3f)"
             % (et, aabb["max"][1], p.get("slot"), banda[1]))

    _check_glb(p, v, mesh_dir, et, es_cuerpo=False, pieza=p)


def _check_glb(entrada: dict, v: Validator, mesh_dir: Path, et: str,
               es_cuerpo: bool, pieza: dict | None = None) -> None:
    ruta = mesh_dir / str(entrada.get("file"))
    if not v.ok(ruta.exists(), "%s falta %s" % (et, ruta.name)):
        return
    js, errores = load_glb(ruta)
    v.ok(not errores, "%s GLB: %s" % (et, "; ".join(errores)))
    if js is None:
        return
    v.ok(not js.get("images") and not js.get("textures"),
         "%s GLB con texturas (deben ser materiales planos)" % et)
    v.ok(isinstance(js.get("skins"), list) and len(js["skins"]) == 1,
         "%s GLB sin un unico skin" % et)
    joins = joint_names(js)
    nombres = joins[0] if joins else []
    v.ok(set(nombres) == set(HUESOS),
         "%s skin con %d huesos (%s)"
         % (et, len(nombres), sorted(set(nombres) ^ set(HUESOS))))
    v.ok(bool(primitivas_skin(js)),
         "%s GLB sin JOINTS_0/WEIGHTS_0 (no se deforma)" % et)
    skins_bones = set(nombres)
    for hueso in entrada.get("bones_used", []):
        v.ok(hueso in skins_bones, "%s hueso %s no esta en el skin" % (et, hueso))

    tris = triangles_gltf(js)
    v.ok(tris == entrada.get("tris"),
         "%s tris del GLB %d != declarados %r"
         % (et, tris, entrada.get("tris")))
    if not es_cuerpo:
        v.ok(0 < tris <= MAX_TRIS,
             "%s tris %d fuera de 1..%d" % (et, tris, MAX_TRIS))

    lo, hi = aabb_gltf(js)
    if not v.ok(lo is not None, "%s GLB sin POSITION" % et):
        return
    caja = {"min": lo, "max": hi}
    decl = entrada.get("aabb")
    if is_box(decl):
        for k, eje in enumerate("xyz"):
            v.ok(abs(caja["min"][k] - decl["min"][k]) <= TOL_M,
                 "%s AABB %s min %.4f != declarado %.4f"
                 % (et, eje, caja["min"][k], decl["min"][k]))
            v.ok(abs(caja["max"][k] - decl["max"][k]) <= TOL_M,
                 "%s AABB %s max %.4f != declarado %.4f"
                 % (et, eje, caja["max"][k], decl["max"][k]))
    if es_cuerpo:
        alto = hi[1] - lo[1]
        v.ok(abs(alto - float(entrada.get("height_m", 0.0))) <= 2 * TOL_M,
             "%s alto del GLB %.3f != declarado %r"
             % (et, alto, entrada.get("height_m")))
        v.ok(abs(lo[1]) <= 2 * TOL_M,
             "%s no apoya en el suelo (min y=%.4f)" % (et, lo[1]))


def load_deps():
    for ruta in (THEME_JSON,):
        if not ruta.exists():
            return None, "falta %s" % ruta
    try:
        theme = json.loads(THEME_JSON.read_text(encoding="utf-8"))
    except (ValueError, OSError) as exc:
        return None, "world_theme.json invalido: %s" % exc
    return theme, None


def selftest(doc, theme, v: Validator, mesh_dir: Path) -> int:
    """Muta el JSON en memoria y comprueba que cada mutacion falla."""
    casos = []

    def caso(nombre, fn):
        casos.append((nombre, fn))

    def dup(d):
        d["pieces"].append(copy.deepcopy(d["pieces"][0]))

    def tris(d):
        d["pieces"][0]["tris"] = 501

    def caja(d):
        d["pieces"][0]["aabb"]["min"][1] = -0.50

    def slot(d):
        d["pieces"][0]["slot"] = "cabeza"

    def paleta(d):
        d["pieces"][0]["faction_palette"] = "faccion_inventada"

    def cuerpo(d):
        d["bodies"].pop()

    def cubre(d):
        d["pieces"][0]["covers"] = []

    def conjunto(d):
        d["sets"][0]["pieces"].pop("feet")

    def choque(d):
        for p in d["pieces"]:
            if p["slot"] == "legs":
                p["aabb"]["max"][1] = 1.30

    def banda(d):
        d["meta"]["slot_bands"]["head"] = [1.70, 1.95]

    caso("id duplicado", dup)
    caso("tris 501", tris)
    caso("AABB fuera del cuerpo", caja)
    caso("slot invalido", slot)
    caso("paleta inventada", paleta)
    caso("falta un cuerpo", cuerpo)
    caso("pieza sin cobertura", cubre)
    caso("conjunto sin un slot", conjunto)
    caso("body choca con legs", choque)
    caso("banda de slot movida", banda)

    fallos = 0
    for nombre, fn in casos:
        d = copy.deepcopy(doc)
        fn(d)
        vv = Validator()
        validate(d, theme, vv, mesh_dir)
        if vv.errors:
            print("  [OK] %s (%d errores)" % (nombre, len(vv.errors)))
        else:
            print("  [XX] %s NO falla" % nombre)
            fallos += 1
    print("\nselftest: %d casos, %d fallos" % (len(casos), fallos))
    return 0 if fallos == 0 else 1


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input", type=Path, default=DEFAULT_JSON)
    parser.add_argument("--quiet", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    if not args.input.exists():
        print(f"ERROR: no existe {args.input}", file=sys.stderr)
        return 2
    try:
        doc = json.loads(args.input.read_text(encoding="utf-8"),
                         parse_constant=reject_constant)
    except (ValueError, OSError) as exc:
        print(f"ERROR: {args.input} no es JSON valido: {exc}", file=sys.stderr)
        return 1

    theme, err = load_deps()
    if err:
        print(f"ERROR: {err}", file=sys.stderr)
        return 2
    if not MESH_DIR.exists():
        print(f"ERROR: no existe {MESH_DIR}", file=sys.stderr)
        return 2

    v = Validator()
    validate(doc, theme, v, MESH_DIR)

    if not args.quiet and isinstance(doc, dict):
        piezas = doc.get("pieces") or []
        cuerpos = doc.get("bodies") or []
        print("cuerpos: %d | piezas: %d | conjuntos: %d"
              % (len(cuerpos), len(piezas), len(doc.get("sets") or [])))
        for slot in SLOTS:
            lista = [p for p in piezas if isinstance(p, dict)
                     and p.get("slot") == slot]
            tris = [p.get("tris", 0) for p in lista]
            arm = sum(1 for p in lista if p.get("kind") == "armor")
            print("  %-6s %2d piezas (%d armadura)  tris %s..%s"
                  % (slot, len(lista), arm, min(tris) if tris else "-",
                     max(tris) if tris else "-"))

    if args.self_test:
        print("\n== selftest ==")
        return selftest(doc, theme, v, MESH_DIR)

    for warning in v.warnings:
        print(f"AVISO: {warning}")
    for error in v.errors:
        print(f"ERROR: {error}", file=sys.stderr)

    if v.errors:
        print(f"\n== ARMADURAS MAL: {len(v.errors)} error(es) ==",
              file=sys.stderr)
        return 1
    print(f"\n== ARMADURAS OK == ({v.checks} checks)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
