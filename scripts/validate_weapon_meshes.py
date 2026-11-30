#!/usr/bin/env python3
"""validate_weapon_meshes.py - valida las 7 mallas de arma propias (carril BY).

Sin dependencias: solo la libreria estandar. Lee `game/data/weapon_meshes.json`
y, para cada arma, abre el GLB y lo mide. Comprueba

  * JSON valido (rechaza NaN / Infinity) y claves de nivel superior exactas.
  * `meta` completo: version, generador, convencion, malla por defecto y armas
    sin malla.
  * Las 7 armas esperadas, sin duplicados y con sus campos completos.
  * Medidas del diseno dentro de rango por arma (largo total, largo de hoja,
    ancho de hoja y presupuesto de triangulos).
  * **El GLB**: existe, cabecera `glTF` v2 y longitud correcta, sin texturas
    (materiales planos) y con el AABB en Y igual al largo declarado (+-2 cm),
    el origen en la empunadura (min Y = 0) y el filo hacia +Z.
  * Los triangulos del GLB coinciden con los declarados y no pasan de 300.
  * La navaja lleva los nodos `hoja` y `cachas` y la hoja con su pivote en la
    bisagra.
  * **Cruce con `weapons.json`**: cada arma jugable con malla tiene asignacion a
    una malla existente; las de `no_mesh` son las de cuerpo a cuerpo; la malla
    por defecto existe.
  * Sin nombres de marcas (ni de terceros ni del juego de origen) en ids,
    ficheros ni piezas.

Uso:

    python scripts/validate_weapon_meshes.py
    python scripts/validate_weapon_meshes.py --input game/data/weapon_meshes.json
    python scripts/validate_weapon_meshes.py --quiet

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_JSON = ROOT / "game" / "data" / "weapon_meshes.json"
MESH_DIR = ROOT / "game" / "assets" / "models" / "weapons"
WEAPONS_JSON = ROOT / "game" / "data" / "weapons.json"

TOP_KEYS = {"meta", "weapons", "assignments"}
META_KEYS = {"version", "generated_by", "source", "convention", "units",
             "default_mesh", "no_mesh", "notes"}
ENTRY_KEYS = {"id", "kind", "file", "total_length_m", "blade_length_m",
              "blade_width_m", "tris", "grip_offset", "grip_rotation_deg",
              "parts", "materials", "notes"}
PART_KEYS = {"name", "role", "pivot"}

# Rangos de diseno por arma. Una errata de modelado no pasa de aqui.
SPECS = {
    "katana": dict(kind="sword", total=(1.20, 1.30), blade=(0.94, 1.00),
                   width=(0.043, 0.048), tris=(140, 170)),
    "espada_recta": dict(kind="sword", total=(0.98, 1.15), blade=(0.85, 0.95),
                         width=(0.042, 0.060), tris=(120, 200)),
    "machete_peinilla": dict(kind="machete", total=(0.58, 0.70),
                              blade=(0.45, 0.55), width=(0.050, 0.070),
                              tris=(120, 200), belly=(0.68, 0.82),
                              curve=(0.030, 0.050)),
    "cuchillo": dict(kind="knife", total=(0.22, 0.32), blade=(0.15, 0.22),
                     width=(0.025, 0.040), tris=(80, 160)),
    "navaja": dict(kind="folding", total=(0.18, 0.26), blade=(0.09, 0.11),
                   width=(0.015, 0.030), tris=(80, 160)),
    "maza": dict(kind="blunt", total=(0.55, 0.65), blade=(0.0, 0.0),
                 width=(0.060, 0.090), tris=(100, 200)),
    "palo": dict(kind="staff", total=(0.70, 0.80), blade=(0.0, 0.0),
                 width=(0.025, 0.040), tris=(40, 120)),
}

MAX_TRIS = 300
TOL_M = 0.02          # +-2 cm entre el AABB del GLB y lo declarado
SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")

# Marcas y nombres del juego de origen: el mundo es propio.
BANNED = (
    "kenshi", "edgewalker", "catun", "meitou", "scrapmaster", "okran", "shek",
    "hive", "holy nation", "traders guild", "shinobi", "narko", "united cities",
    "nike", "adidas", "puma", "reebok", "bosch", "makita", "dewalt",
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


def is_vec3(v) -> bool:
    return isinstance(v, list) and len(v) == 3 and all(is_num(x) for x in v)


# --------------------------------------------------------------------------
# GLB


def load_glb(path: Path):
    """Devuelve (json, bytes_bin, errores). Lector minimo de glTF 2.0 binario."""
    errores = []
    data = path.read_bytes()
    if len(data) < 20:
        return None, None, ["fichero demasiado corto"]
    magic, version, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67:
        errores.append("cabecera que no es 'glTF'")
    if version != 2:
        errores.append("version %d (se esperaba 2)" % version)
    if length != len(data):
        errores.append("longitud de cabecera %d != fichero %d" % (length, len(data)))
    off = 12
    js = None
    binc = None
    while off + 8 <= len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        chunk = data[off + 8:off + 8 + clen]
        if len(chunk) != clen:
            errores.append("chunk truncado")
            break
        if ctype == 0x4E4F534A:          # JSON
            js = json.loads(chunk.decode("utf-8"))
        elif ctype == 0x004E4942:        # BIN
            binc = chunk
        off += 8 + clen
    if js is None:
        errores.append("sin chunk JSON")
    return js, binc, errores


def _mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)]
            for i in range(4)]


def _ident():
    return [[1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]


def _node_matrix(node: dict):
    if "matrix" in node:
        m = node["matrix"]                     # column-major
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
    """Lista [(matriz_mundo, primitiva)] recorriendo la escena."""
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
    """AABB en el espacio de la escena, recorriendo nodos y primitivas."""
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


def read_vec3(js: dict, binc: bytes | None, idx: int, matriz=None):
    """Lee un accessor VEC3 float y lo pasa al espacio de la escena."""
    if binc is None:
        return []
    acc = js["accessors"][idx]
    if acc.get("componentType") != 5126 or acc.get("type") != "VEC3":
        return []
    if "bufferView" not in acc:
        return []
    bv = js["bufferViews"][acc["bufferView"]]
    base = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = bv.get("byteStride") or 12
    out = []
    for i in range(acc["count"]):
        p = list(struct.unpack_from("<3f", binc, base + i * stride))
        if matriz is not None:
            p = _apply(matriz, p)
        out.append(p)
    return out


def _anillos(puntos, tol=0.0015):
    """Agrupa los vertices de la hoja en anillos por su altura Y."""
    orden = sorted(puntos, key=lambda p: p[1])
    grupos = [[orden[0]]]
    for p in orden[1:]:
        if abs(p[1] - grupos[-1][-1][1]) <= tol:
            grupos[-1].append(p)
        else:
            grupos.append([p])
    out = []
    for pts in grupos:
        zs = [q[2] for q in pts]
        out.append({"y": sum(q[1] for q in pts) / len(pts),
                    "w": max(zs) - min(zs),
                    "zc": (max(zs) + min(zs)) / 2.0,
                    "zmin": min(zs), "zmax": max(zs), "pts": pts})
    return out


def check_filo(js, binc, v: "Validator", etiqueta: str, ancho: float,
               largo_hoja: float, spec: dict) -> None:
    """Forma de la hoja medida sobre los vertices del filo (material M0_Edge):

      * el filo va hacia +Z (bisel largo frente a la cara corta del lomo);
      * el ancho maximo de los anillos es el declarado;
      * si el arma lo pide (`belly`), el vientre cae en esa banda;
      * si el arma lo pide (`curve`), el eje se desvia esa cantidad del recto.
    """
    if largo_hoja <= 0.0:
        return
    nombres = [m.get("name", "") for m in js.get("materials", [])]
    puntos = []
    for m, prim in primitivas(js):
        mi = prim.get("material")
        if mi is None or mi >= len(nombres) or nombres[mi] != "M0_Edge":
            continue
        puntos += read_vec3(js, binc, prim["attributes"]["POSITION"], m)
    if not v.ok(bool(puntos), "%s sin primitiva de filo (M0_Edge)" % etiqueta):
        return

    # vertices unicos (el GLB los duplica por cara al ser plano)
    unicos = {}
    for p in puntos:
        unicos[(round(p[0], 6), round(p[1], 6), round(p[2], 6))] = p
    anillos = _anillos(list(unicos.values()))
    if not v.ok(len(anillos) >= 4, "%s anillos de hoja insuficientes" % etiqueta):
        return
    base = anillos[0]
    if not v.ok(base["w"] > 0.004, "%s anillo de la base degenerado" % etiqueta):
        return

    # el filo es un bisel largo y el lomo una cara corta: se compara la
    # distancia de cada vertice extremo a sus vecinos del mismo anillo
    filo_p = max(base["pts"], key=lambda p: p[2])
    lomo_p = min(base["pts"], key=lambda p: p[2])
    d_filo = min(math.dist(filo_p, q) for q in base["pts"] if q is not filo_p)
    d_lomo = min(math.dist(lomo_p, q) for q in base["pts"] if q is not lomo_p)
    v.ok(filo_p[2] > 0.40 * base["w"],
         "%s el filo no llega a +Z (max z del anillo=%.4f)"
         % (etiqueta, filo_p[2]))
    v.ok(d_filo > 0.20 * base["w"] and d_filo > 1.6 * d_lomo,
         "%s el filo no mira a +Z (bisel del filo %.1f mm vs lomo %.1f mm)"
         % (etiqueta, d_filo * 1000.0, d_lomo * 1000.0))

    # --- ancho maximo y vientre ---
    gordo = max(anillos, key=lambda r: r["w"])
    v.ok(abs(gordo["w"] - ancho) <= 0.006,
         "%s ancho maximo %.3f m != declarado %.3f" % (etiqueta, gordo["w"], ancho))
    if "belly" in spec:
        frac = (gordo["y"] - base["y"]) / largo_hoja
        v.ok(spec["belly"][0] <= frac <= spec["belly"][1],
             "%s el vientre cae al %.0f %% de la hoja (se pide %.0f-%.0f %%)"
             % (etiqueta, frac * 100.0, spec["belly"][0] * 100.0,
                spec["belly"][1] * 100.0))

    # --- curvatura del eje (centro de cada anillo) ---
    if "curve" in spec:
        desvio = max(abs(r["zc"] - base["zc"]) for r in anillos)
        v.ok(spec["curve"][0] <= desvio <= spec["curve"][1],
             "%s el eje de la hoja se desvia %.3f m (se pide %.2f-%.2f)"
             % (etiqueta, desvio, spec["curve"][0], spec["curve"][1]))


def triangles_gltf(js: dict) -> int:
    total = 0
    for malla in js.get("meshes", []):
        for prim in malla.get("primitives", []):
            if "indices" in prim:
                total += js["accessors"][prim["indices"]]["count"] // 3
            else:
                total += js["accessors"][prim["attributes"]["POSITION"]]["count"] // 3
    return total


def node_names(js: dict):
    return {n.get("name", ""): n for n in js.get("nodes", [])}


# --------------------------------------------------------------------------
# validacion


def validate(doc, weapons_doc, v: Validator, mesh_dir: Path) -> None:
    v.ok(isinstance(doc, dict), "el JSON no es un objeto")
    if not isinstance(doc, dict):
        return
    v.ok(set(doc) == TOP_KEYS, "claves de nivel superior %s != %s"
         % (sorted(doc), sorted(TOP_KEYS)))

    meta = doc.get("meta")
    v.ok(isinstance(meta, dict), "falta meta")
    if isinstance(meta, dict):
        v.ok(set(meta) == META_KEYS, "meta con claves %s" % sorted(meta))
        v.ok(meta.get("version") == 1, "meta.version != 1")
        v.ok(meta.get("generated_by") == "blender/make_weapons.py",
             "meta.generated_by inesperado")
        v.ok(isinstance(meta.get("notes"), list) and meta["notes"],
             "meta.notes vacio")
        v.ok("origen" in str(meta.get("convention", "")).lower()
             and "+Y" in str(meta.get("convention", ""))
             and "+Z" in str(meta.get("convention", "")),
             "meta.convention no declara origen, +Y y +Z")
        v.ok(meta.get("units") == "metros", "meta.units != metros")

    armas = doc.get("weapons")
    v.ok(isinstance(armas, list), "falta la lista weapons")
    if not isinstance(armas, list):
        return
    v.ok(len(armas) == len(SPECS), "hay %d armas (se esperan %d)"
         % (len(armas), len(SPECS)))
    ids = [a.get("id") for a in armas if isinstance(a, dict)]
    v.ok(len(set(ids)) == len(ids), "ids repetidos: %s" % ids)
    v.ok(set(ids) == set(SPECS), "ids %s != %s" % (sorted(ids), sorted(SPECS)))

    aabbs = {}
    for arma in armas:
        if not isinstance(arma, dict):
            v.ok(False, "arma que no es un objeto")
            continue
        wid = arma.get("id", "?")
        spec = SPECS.get(wid)
        if spec is None:
            continue
        etiqueta = "[%s]" % wid
        v.ok(set(arma) == ENTRY_KEYS, "%s claves %s" % (etiqueta, sorted(arma)))
        v.ok(SLUG_RE.match(str(wid)) is not None, "%s id no es slug" % etiqueta)
        v.ok(arma.get("kind") == spec["kind"],
             "%s kind %r != %r" % (etiqueta, arma.get("kind"), spec["kind"]))
        v.ok(arma.get("file") == "weapon_%s.glb" % wid,
             "%s file inesperado: %r" % (etiqueta, arma.get("file")))
        v.ok(isinstance(arma.get("notes"), str) and arma["notes"].strip(),
             "%s sin notes" % etiqueta)

        for clave, rango, et in (("total_length_m", spec["total"], "largo total"),
                                 ("blade_length_m", spec["blade"], "largo de hoja"),
                                 ("blade_width_m", spec["width"], "ancho de hoja")):
            val = arma.get(clave)
            if v.ok(is_num(val), "%s %s no es numero" % (etiqueta, clave)):
                v.ok(rango[0] - 1e-6 <= val <= rango[1] + 1e-6,
                     "%s %s %.3f fuera de %.3f..%.3f"
                     % (etiqueta, et, val, rango[0], rango[1]))

        tris = arma.get("tris")
        if v.ok(isinstance(tris, int) and not isinstance(tris, bool),
                "%s tris no es entero" % etiqueta):
            v.ok(spec["tris"][0] <= tris <= spec["tris"][1],
                 "%s tris %d fuera de %d..%d"
                 % (etiqueta, tris, spec["tris"][0], spec["tris"][1]))
            v.ok(tris <= MAX_TRIS, "%s tris %d > %d" % (etiqueta, tris, MAX_TRIS))

        go = arma.get("grip_offset")
        v.ok(is_vec3(go), "%s grip_offset no es [x,y,z]" % etiqueta)
        if is_vec3(go) and is_num(arma.get("total_length_m")):
            v.ok(0.0 < go[1] <= arma["total_length_m"],
                 "%s grip_offset.y %.3f fuera del arma" % (etiqueta, go[1]))
        gr = arma.get("grip_rotation_deg")
        v.ok(is_vec3(gr), "%s grip_rotation_deg no es [x,y,z]" % etiqueta)

        partes = arma.get("parts")
        v.ok(isinstance(partes, list) and len(partes) >= 2,
             "%s parts con menos de 2 piezas" % etiqueta)
        if isinstance(partes, list):
            for parte in partes:
                v.ok(isinstance(parte, dict) and set(parte) >= PART_KEYS,
                     "%s parte incompleta: %r" % (etiqueta, parte))
                if isinstance(parte, dict):
                    v.ok(is_vec3(parte.get("pivot")),
                         "%s pivote de %r no es [x,y,z]"
                         % (etiqueta, parte.get("name")))
                    if is_vec3(parte.get("pivot")) and is_num(arma.get("total_length_m")):
                        v.ok(-0.01 <= parte["pivot"][1] <= arma["total_length_m"] + 0.01,
                             "%s pivote %s fuera del arma"
                             % (etiqueta, parte.get("name")))

        mats = arma.get("materials")
        v.ok(isinstance(mats, list) and mats
             and all(isinstance(m, str) and m.startswith("M0_") for m in mats),
             "%s materials no son de la paleta M0_*" % etiqueta)

        # --- el GLB ---
        ruta = mesh_dir / str(arma.get("file"))
        if not v.ok(ruta.exists(), "%s falta %s" % (etiqueta, ruta.name)):
            continue
        # cache: se mide una vez y luego se compara
        js, binc, errores = load_glb(ruta)
        v.ok(not errores, "%s GLB: %s" % (etiqueta, "; ".join(errores)))
        if js is None:
            continue
        v.ok(binc is not None, "%s GLB sin chunk binario" % etiqueta)
        v.ok(not js.get("images") and not js.get("textures"),
             "%s GLB con texturas (deben ser materiales planos)" % etiqueta)

        tris_glb = triangles_gltf(js)
        v.ok(tris_glb == arma.get("tris"),
             "%s tris del GLB %d != declarados %r"
             % (etiqueta, tris_glb, arma.get("tris")))
        v.ok(tris_glb <= MAX_TRIS, "%s tris del GLB %d > %d"
             % (etiqueta, tris_glb, MAX_TRIS))

        lo, hi = aabb_gltf(js)
        if not v.ok(lo is not None, "%s GLB sin POSITION" % etiqueta):
            continue
        aabbs[wid] = (lo, hi)
        total = arma.get("total_length_m")
        alto = hi[1] - lo[1]
        v.ok(abs(alto - total) <= TOL_M,
             "%s AABB Y %.3f m != declarado %.3f m (tolerancia %.2f)"
             % (etiqueta, alto, total, TOL_M))
        v.ok(abs(lo[1]) <= TOL_M,
             "%s el origen no esta en la empunadura (min Y=%.3f)"
             % (etiqueta, lo[1]))
        v.ok(abs(hi[1] - total) <= TOL_M,
             "%s la punta no cae en +Y=%.3f (max Y=%.3f)"
             % (etiqueta, total, hi[1]))
        v.ok(hi[2] > 0.004,
             "%s el AABB no tiene ancho en Z (z %.3f..%.3f)" % (etiqueta, lo[2], hi[2]))
        check_filo(js, binc, v, etiqueta, arma["blade_width_m"],
                   arma["blade_length_m"], spec)

        # --- navaja: nodos y pivote ---
        if wid == "navaja":
            nombres = node_names(js)
            v.ok("hoja" in nombres and "cachas" in nombres,
                 "navaja sin nodos hoja/cachas (%s)" % sorted(nombres))
            hoja = nombres.get("hoja")
            if hoja is not None:
                piv = hoja.get("translation", [0.0, 0.0, 0.0])
                parte_hoja = next((p for p in arma.get("parts", [])
                                   if isinstance(p, dict) and p.get("name") == "hoja"),
                                  None)
                v.ok(parte_hoja is not None, "navaja sin parte 'hoja'")
                if parte_hoja is not None:
                    v.ok(abs(piv[1] - parte_hoja["pivot"][1]) <= 0.002,
                         "navaja: pivote del nodo %.3f != declarado %.3f"
                         % (piv[1], parte_hoja["pivot"][1]))
                    bisagra = arma["total_length_m"] - arma["blade_length_m"]
                    v.ok(abs(piv[1] - bisagra) <= 0.006,
                         "navaja: bisagra en %.3f, se esperaba %.3f"
                         % (piv[1], bisagra))

    # --- asignaciones contra weapons.json ---
    asig = doc.get("assignments")
    v.ok(isinstance(asig, dict) and asig, "falta assignments")
    if not isinstance(asig, dict) or not isinstance(weapons_doc, dict):
        return
    mallas = set(ids)
    ids_armas = {w["id"]: w for w in weapons_doc.get("weapons", [])
                 if isinstance(w, dict) and "id" in w}
    sin_malla = meta.get("no_mesh", []) if isinstance(meta, dict) else []
    v.ok(isinstance(sin_malla, list), "meta.no_mesh no es lista")
    default = meta.get("default_mesh") if isinstance(meta, dict) else None
    v.ok(default in mallas, "meta.default_mesh %r no es una malla" % default)

    for wid_malla in asig.values():
        v.ok(wid_malla in mallas, "assignment a malla inexistente: %r" % wid_malla)
    for wid in asig:
        v.ok(wid in ids_armas, "assignment de un arma inexistente: %r" % wid)

    for wid in sin_malla:
        v.ok(wid in ids_armas, "no_mesh con id inexistente: %r" % wid)
        if wid in ids_armas:
            v.ok(ids_armas[wid].get("category") == "unarmed",
                 "no_mesh %r no es unarmed (es %r)"
                 % (wid, ids_armas[wid].get("category")))

    for wid, w in ids_armas.items():
        if wid in sin_malla:
            v.ok(wid not in asig, "%r tiene malla y esta en no_mesh" % wid)
            continue
        if not w.get("playable"):
            continue
        v.ok(wid in asig, "arma jugable sin malla: %r (%s)"
             % (wid, w.get("category")))

    # --- nombres: ni marcas ni el juego de origen ---
    texto = " ".join(list(ids) + [str(a.get("file")) for a in armas]
                     + [p.get("name", "") for a in armas
                        for p in a.get("parts", []) if isinstance(p, dict)])
    bajo = texto.lower()
    for marca in BANNED:
        v.ok(marca not in bajo, "nombre de marca/%s en las mallas" % marca)


def load_deps(v: Validator):
    if not WEAPONS_JSON.exists():
        v.errors.append("falta %s" % WEAPONS_JSON)
        return None
    try:
        return json.loads(WEAPONS_JSON.read_text(encoding="utf-8"))
    except (ValueError, OSError) as exc:
        v.errors.append("weapons.json invalido: %s" % exc)
        return None


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input", type=Path, default=DEFAULT_JSON)
    parser.add_argument("--quiet", action="store_true")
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

    v = Validator()
    weapons_doc = load_deps(v)
    if weapons_doc is None:
        for error in v.errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 2
    validate(doc, weapons_doc, v, MESH_DIR)

    if not args.quiet and isinstance(doc, dict):
        armas = doc.get("weapons") or []
        print("armas: %d | asignaciones: %d | sin malla: %d"
              % (len(armas), len(doc.get("assignments") or {}),
                 len((doc.get("meta") or {}).get("no_mesh") or [])))
        for a in armas:
            if not isinstance(a, dict):
                continue
            print("  %-18s %-8s %.3f m  hoja %.3f m  ancho %.3f m  %3d tris"
                  % (a.get("id"), a.get("kind"), a.get("total_length_m", 0),
                     a.get("blade_length_m", 0), a.get("blade_width_m", 0),
                     a.get("tris", 0)))

    for warning in v.warnings:
        print(f"AVISO: {warning}")
    for error in v.errors:
        print(f"ERROR: {error}", file=sys.stderr)

    if v.errors:
        print(f"\n== ARMAS MAL: {len(v.errors)} error(es) ==", file=sys.stderr)
        return 1
    print(f"\n== ARMAS OK == ({v.checks} checks)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
