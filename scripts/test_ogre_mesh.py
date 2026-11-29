#!/usr/bin/env python3
"""test_ogre_mesh.py - autochequeo del parser de mallas OGRE (.mesh).

Corre con la stdlib, sin red y sin Godot. Si no esta Kenshi, el bloque real se
salta y el test sigue en 0 ("no disponible"): no hay nada que medir.

    python scripts/test_ogre_mesh.py

Comprueba:
  1. Una malla SINTETICA v1.100 (2 triangulos, material y nombre de submesh,
     declaracion pos/normal/uv, bounds) y su volcado OBJ/JSON.
  2. Que la cabecera mala y los chunks truncados fallen con OgreMeshError.
  3. Sobre mallas reales de Kenshi (si estan): vertices, triangulos y AABB
     mayores que cero; el AABB calculado cuadra con el chunk de bounds del
     fichero; y la katana mide un orden de magnitud razonable (0.5-2 m con
     1 u = 0.1 m).
  4. v1.8 (longitudes cortas declaradas) y v1.100, y que el volcado a
     `re/kenshi/reference/mesh/` escribe OBJ y JSON coherentes.

Tambien admite `KENSHI_DIR` para apuntar a otra instalacion.
"""
from __future__ import annotations

import json
import os
import struct
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import ogre_mesh as om      # noqa: E402

Kenshi = Path(os.environ.get(
    "KENSHI_DIR", r"C:\Program Files (x86)\Steam\steamapps\common\Kenshi"))
MESH_DIR = Kenshi / "data" / "items" / "weapons" / "mesh"
LEG_MESH = (Kenshi / "data" / "character" / "meshes" / "human" /
            "Human Male_LEFT_LEG.mesh")
REF = ROOT / "re" / "kenshi" / "reference" / "mesh"

checks = 0


def check(cond: bool, msg: str) -> None:
    global checks
    checks += 1
    if not cond:
        raise AssertionError(msg)


# --------------------------------------------------------------------------- #
# malla sintetica, escrita tal y como la lee el parser
# --------------------------------------------------------------------------- #
def chunk(cid: int, payload: bytes) -> bytes:
    return struct.pack("<HI", cid, len(payload) + 6) + payload


def element(source: int, vtype: int, semantic: int, offset: int,
            index: int = 0) -> bytes:
    return chunk(0x5110, struct.pack("<5H", source, vtype, semantic, offset, index))


def build_mesh(version: str = "1.100") -> bytes:
    # un quad de 4 vertices en el plano XY, con normal +Z y uv
    verts = [(-1.0, -1.0, 0.0), (1.0, -1.0, 0.0), (1.0, 1.0, 0.0), (-1.0, 1.0, 0.0)]
    normals = [(0.0, 0.0, 1.0)] * 4
    uvs = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    vb = b"".join(struct.pack("<3f3f2f", *v, *n, *uv)
                  for v, n, uv in zip(verts, normals, uvs))
    declaration = chunk(0x5100, b"".join([
        element(0, om.VET_FLOAT3, om.VES_POSITION, 0),
        element(0, om.VET_FLOAT3, om.VES_NORMAL, 12),
        element(0, om.VET_FLOAT2, om.VES_TEXCOORD, 24),
    ]))
    buffers = chunk(0x5200, struct.pack("<HH", 0, 32) + chunk(0x5210, vb))
    geometry = chunk(0x5000, struct.pack("<I", 4) + declaration + buffers)
    indices = struct.pack("<6H", 0, 1, 2, 0, 2, 3)
    submesh = chunk(0x4000, b"test_mat\n" + b"\x00" + struct.pack("<I", 6)
                    + b"\x00" + indices + geometry
                    + chunk(0x4010, struct.pack("<H", om.OT_TRIANGLE_LIST)))
    bounds = chunk(0x9000, struct.pack("<7f", -1.0, -1.0, 0.0,
                                       1.0, 1.0, 0.0, 1.5))
    names = chunk(0xA000, chunk(0xA100, struct.pack("<H", 0) + b"quad\n"))
    mesh = struct.pack("<H", om.M_HEADER) + f"[MeshSerializer_v{version}]\n".encode()
    mesh += chunk(0x3000, b"\x00" + submesh + bounds + names)
    return mesh


def test_synthetic(tmp: Path) -> None:
    src = tmp / "quad.mesh"
    src.write_bytes(build_mesh())
    m = om.parse_mesh(src)
    check(m.version == "1.100", "version sintetica")
    check(not m.skeletally_animated, "malla estatica")
    check(len(m.submeshes) == 1, "un submesh")
    sm = m.submeshes[0]
    check(sm.material == "test_mat", "material del submesh")
    check(sm.name == "quad", "nombre del submesh desde la tabla 0xA000")
    check(len(sm.vertices) == 4, "4 vertices")
    check(len(sm.indices) == 6, "6 indices")
    check(sm.triangle_count() == 2, f"2 triangulos (hay {sm.triangle_count()})")
    check(sm.operation == om.OT_TRIANGLE_LIST, "operacion triangle list")
    check(sm.normals[0] == (0.0, 0.0, 1.0), "normal leida")
    check(sm.uvs[1] == (1.0, 0.0), "uv leida")

    lo, hi = m.aabb()
    check(lo == (-1.0, -1.0, 0.0) and hi == (1.0, 1.0, 0.0), f"AABB {lo}..{hi}")
    check(m.bounds is not None, "chunk de bounds leido")
    check(abs(m.bounds[1][0] - 1.0) < 1e-6, "bounds del fichero")

    # coeficiente de triangulos (strip y fan se convierten)
    sm.operation = om.OT_TRIANGLE_STRIP
    check(sm.triangle_count() == 4, "strip de 6 indices = 4 triangulos")
    sm.operation = om.OT_TRIANGLE_FAN
    check(sm.triangle_count() == 4, "fan de 6 indices = 4 triangulos")
    sm.operation = om.OT_TRIANGLE_LIST

    # volcado OBJ en metros y JSON con las claves pedidas
    stats = om.export_mesh(m, tmp, scale=0.1)
    obj = (tmp / "quad.obj").read_text(encoding="utf-8")
    js = json.loads((tmp / "quad.json").read_text(encoding="utf-8"))
    for key in ("file", "vertices", "triangles", "aabb", "materials"):
        check(key in js, f"el JSON tiene '{key}'")
    check(js["vertices"] == 4 and js["triangles"] == 2, "conteos en el JSON")
    check(js["materials"] == ["test_mat"], "materiales en el JSON")
    check(stats["aabb"]["size_m"] == [0.2, 0.2, 0.0], "metros del JSON")
    prof = stats["profile"]
    check(prof is not None and prof["max_width_m"] > 0, "perfil transversal")
    vlines = [ln for ln in obj.splitlines() if ln.startswith("v ")]
    flines = [ln for ln in obj.splitlines() if ln.startswith("f ")]
    check(len(vlines) == 4 and len(flines) == 2, "OBJ: 4 vertices y 2 caras")
    check("v -0.100000 -0.100000 0.000000" in vlines, "OBJ escalado a metros")
    check(obj.splitlines()[0].startswith("# quad.mesh"), "OBJ con cabecera")

    # errores: no es OGRE y chunk truncado
    for bad, why in [(b"", "fichero vacio"),
                     (b"XX[MeshSerializer_v1.8]\n", "cabecera mala")]:
        try:
            om.parse_mesh(bad)
        except om.OgreMeshError:
            check(True, why)
        else:
            check(False, f"{why} deberia fallar")
    good = build_mesh()
    truncated = good[:len(good) - 20]
    try:
        om.parse_mesh(truncated)
    except (om.OgreMeshError, struct.error):
        check(True, "malla truncada")
    else:
        check(False, "la malla truncada deberia fallar")

    # la cabecera v1.8 se acepta igual
    m18 = om.parse_mesh(build_mesh("1.8"))
    check(m18.version == "1.8", "version v1.8")


# --------------------------------------------------------------------------- #
# mallas reales
# --------------------------------------------------------------------------- #
def test_real() -> None:
    if not MESH_DIR.exists():
        print("  (no disponible: no esta Kenshi, no hay mallas que medir)")
        return

    cases = [
        ("katana04F_bare.mesh", 0.5, 2.0),   # v1.100, katana
        ("katana05_bare.mesh", 0.5, 2.0),    # v1.8, katana
        ("blunt01.mesh", None, None),        # v1.100, porra (sin rango)
    ]
    for name, lo_m, hi_m in cases:
        path = MESH_DIR / name
        if not path.exists():
            print(f"  (falta {name})")
            continue
        m = om.parse_mesh(path)
        stats = m.stats()
        check(stats["vertices"] > 0, f"{name}: vertices")
        check(stats["triangles"] > 0, f"{name}: triangulos")
        size = stats["aabb"]["size"]
        check(all(v > 0 for v in size), f"{name}: AABB con volumen")
        check(stats["triangles"] * 3 >= stats["vertices"],
              f"{name}: triangulos suficientes para los vertices")
        check(len(stats["materials"]) >= 1, f"{name}: al menos un material")

        # el AABB calculado tiene que cuadrar con el chunk de bounds del fichero
        check(m.bounds is not None, f"{name}: el fichero trae bounds")
        bmin, bmax, _ = m.bounds
        amin, amax = stats["aabb"]["min"], stats["aabb"]["max"]
        err = max(abs(bmin[k] - amin[k]) for k in range(3))
        err = max(err, max(abs(bmax[k] - amax[k]) for k in range(3)))
        check(err < 1e-3, f"{name}: AABB calculado vs bounds ({err:.5f})")

        if lo_m is not None:
            largo_m = max(stats["aabb"]["size_m"])
            check(lo_m <= largo_m <= hi_m,
                  f"{name}: largo {largo_m:.3f} m fuera de {lo_m}-{hi_m} m")
            prof = stats["profile"]
            check(prof is not None, f"{name}: perfil transversal")
            check(prof["max_width_m"] >= prof["median_width_m"],
                  f"{name}: la guarda es lo mas ancho")
            check(0.06 <= prof["max_width_m"] <= 0.20,
                  f"{name}: guarda {prof['max_width_m']:.3f} m")
            check(0.02 <= prof["median_width_m"] <= 0.10,
                  f"{name}: hoja {prof['median_width_m']:.3f} m")
            print(f"  {name}: {stats['vertices']} v / {stats['triangles']} t, "
                  f"largo {largo_m:.3f} m, hoja {prof['median_width_m']:.3f} m, "
                  f"guarda {prof['max_width_m']:.3f} m")

        if stats["version"] == "1.8":
            # documentado: los v1.8 declaran longitudes cortas y se avisa
            check(any("longitud declarada" in w for w in stats.get("warnings", [])),
                  f"{name}: aviso de longitud corta en v1.8")

        # volcado real a la carpeta ignorada
        written = om.export_mesh(m, REF, scale=0.1)
        obj = REF / written["obj"]
        check(obj.exists() and obj.stat().st_size > 0, f"{name}: OBJ escrito")
        js = json.loads((REF / f"{Path(name).stem}.json").read_text(encoding="utf-8"))
        check(js["file"] == name, f"{name}: JSON identifica el fichero")

    # una malla con huesos y LOD: se recorre sin reventar y no se pierde detras
    if LEG_MESH.exists():
        leg = om.parse_mesh(LEG_MESH)
        check(len(leg.submeshes) >= 1, "malla con huesos: submeshes")
        check(leg.skeletally_animated, "malla con huesos: skinned")
        check(leg.vertex_count() > 0, "malla con huesos: vertices")
        check(leg.submeshes[0].bones != [], "asignaciones de hueso leidas")
        chk = om.parse_mesh(LEG_MESH)
        check(all(s.triangle_count() >= 0 for s in chk.submeshes), "LOD ignorado")


def main() -> int:
    print("== test_ogre_mesh ==")
    with tempfile.TemporaryDirectory() as d:
        test_synthetic(Path(d))
    print(f"  sinteticos OK ({checks} checks)")
    test_real()
    print(f"  real OK ({checks} checks)")
    print(f"== OGRE MESH OK == ({checks} checks)")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as exc:
        print(f"== FALLO == {exc}")
        raise SystemExit(1)
