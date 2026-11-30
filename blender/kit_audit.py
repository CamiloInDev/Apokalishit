"""kit_audit.py - audita un lote de kits ya normalizados (GLB).

Para cada `*_norm.glb` (o el patron que se pida) importa el fichero en Blender,
mide el AABB en el mundo, cuenta triangulos, comprueba que no haya NaN y que el
pivote este en el centro de la base, y saca una tabla. Si algo queda fuera de
rango **falla** (exit 1):

    altura           0.2 .. 12 m
    triangulos       1 .. 20.000
    pivote           base a +-1 cm del suelo y centro X/Z a +-1 cm
    coordenadas      todas finitas (sin NaN/inf)

Si en la carpeta hay un `manifest.json` (o se pasa `--manifest`), cruza cada
fichero con su entrada: hash SHA-256, numero de triangulos y altura objetivo.

Uso:

    blender -b -P blender/kit_audit.py -- re/kits/reference/normalized
    blender -b -P blender/kit_audit.py -- <carpeta> --manifest <ruta> --json out.json
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import struct
import sys
from pathlib import Path

import bpy

MIN_HEIGHT_M = 0.2
MAX_HEIGHT_M = 12.0
MAX_TRIS = 20000
PIVOT_TOL_M = 0.01
TARGET_TOL_M = 0.005


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for block in iter(lambda: fh.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_glb(path: Path):
    bpy.ops.import_scene.gltf(filepath=str(path), disable_bone_shape=True)


def glb_nan_positions(path: Path) -> int:
    """Cuenta coordenadas POSITION no finitas leyendo el GLB a pelo.

    Blender sanea los NaN al importar (los convierte en 0), asi que medir solo
    la malla importada no basta: hay que mirar los bits del fichero.
    """
    data = path.read_bytes()
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError("no es un GLB")
    json_len, json_type = struct.unpack_from("<II", data, 12)
    if json_type != 0x4E4F534A:
        raise ValueError("primer chunk no es JSON")
    doc = json.loads(data[20:20 + json_len])
    offset = 20 + json_len
    bin_blob = b""
    if offset + 8 <= len(data):
        bin_len, bin_type = struct.unpack_from("<II", data, offset)
        if bin_type == 0x004E4942:
            bin_blob = data[offset + 8:offset + 8 + bin_len]

    views = doc.get("bufferViews", [])
    bad = 0
    for mesh in doc.get("meshes", []):
        for prim in mesh.get("primitives", []):
            pos = prim.get("attributes", {}).get("POSITION")
            if pos is None or pos >= len(doc.get("accessors", [])):
                continue
            acc = doc["accessors"][pos]
            if acc.get("componentType") != 5126:  # solo floats
                continue
            n_comp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}.get(acc.get("type"))
            if n_comp is None:
                continue
            view = views[acc["bufferView"]]
            count = int(acc.get("count", 0))
            stride = int(view.get("byteStride") or (4 * n_comp))
            start = (int(view.get("byteOffset", 0)) +
                     int(acc.get("byteOffset", 0)))
            for i in range(count):
                base = start + i * stride
                if base + 4 * n_comp > len(bin_blob):
                    bad += 1
                    continue
                for j in range(n_comp):
                    (value,) = struct.unpack_from("<f", bin_blob, base + 4 * j)
                    if not math.isfinite(value):
                        bad += 1
    return bad


def measure():
    """Devuelve (lo, hi, tris, nan) en espacio Blender (Z-up)."""
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    lo = [math.inf, math.inf, math.inf]
    hi = [-math.inf, -math.inf, -math.inf]
    tris = 0
    nan = 0
    for ob in meshes:
        me = ob.data
        me.calc_loop_triangles()
        tris += len(me.loop_triangles)
        mw = ob.matrix_world
        for v in me.vertices:
            co = mw @ v.co
            for i in range(3):
                x = float(co[i])
                if not math.isfinite(x):
                    nan += 1
                    continue
                lo[i] = min(lo[i], x)
                hi[i] = max(hi[i], x)
    if not meshes:
        raise ValueError("sin mallas")
    if not all(math.isfinite(v) for v in lo + hi):
        nan += 1
    return lo, hi, tris, nan


def to_gltf(lo, hi):
    xs = (lo[0], hi[0])
    ys = (lo[2], hi[2])
    zs = (-lo[1], -hi[1])
    return [min(xs), min(ys), min(zs)], [max(xs), max(ys), max(zs)]


def load_manifest(path: Path):
    if not path.exists():
        return None
    with path.open("r", encoding="utf-8") as fh:
        data = json.load(fh)
    entries = {}
    for entry in data.get("assets", []):
        out = entry.get("output")
        if out:
            entries[os.path.basename(out).lower()] = entry
    return data, entries


def audit_file(path: Path, entry):
    row = {
        "file": path.name,
        "status": "OK",
        "reasons": [],
        "checks": 0,
        "height_m": None,
        "width_m": None,
        "depth_m": None,
        "triangles": None,
        "base_offset_m": None,
        "center_offset_m": None,
        "nan_positions": None,
        "manifest": None,
    }

    def check(cond, reason):
        row["checks"] += 1
        if not cond:
            row["reasons"].append(reason)
        return cond

    try:
        reset_scene()
        import_glb(path)
        lo, hi, tris, nan = measure()
        file_nan = glb_nan_positions(path)
        glo, ghi = to_gltf(lo, hi)
    except Exception as exc:  # noqa: BLE001
        row["status"] = "FAIL"
        row["reasons"].append("import/medida: %s" % exc)
        return row

    size = [ghi[i] - glo[i] for i in range(3)]
    height = size[1]
    base = glo[1]
    cx = (glo[0] + ghi[0]) * 0.5
    cz = (glo[2] + ghi[2]) * 0.5
    row.update(
        height_m=round(height, 4),
        width_m=round(size[0], 4),
        depth_m=round(size[2], 4),
        triangles=tris,
        base_offset_m=round(base, 5),
        center_offset_m=round(max(abs(cx), abs(cz)), 5),
        nan_positions=nan + file_nan,
    )

    check(nan == 0 and file_nan == 0,
          "coordenadas NaN/inf: importadas=%d, en fichero=%d" % (nan, file_nan))
    check(MIN_HEIGHT_M <= height <= MAX_HEIGHT_M,
          "altura %.4f m fuera de [%.1f, %.1f]" % (height, MIN_HEIGHT_M, MAX_HEIGHT_M))
    check(1 <= tris <= MAX_TRIS, "tris %d fuera de [1, %d]" % (tris, MAX_TRIS))
    check(abs(base) <= PIVOT_TOL_M, "base a %.4f m del suelo" % base)
    check(abs(cx) <= PIVOT_TOL_M, "centro X a %.4f m" % cx)
    check(abs(cz) <= PIVOT_TOL_M, "centro Z a %.4f m" % cz)

    if entry is not None:
        row["manifest"] = "si"
        expected_hash = entry.get("output_sha256")
        if expected_hash:
            check(sha256(path) == expected_hash, "hash del GLB no coincide con el manifest")
        if isinstance(entry.get("triangles_after"), int):
            check(entry["triangles_after"] == tris,
                  "tris %d != manifest %d" % (tris, entry["triangles_after"]))
        target = entry.get("target") or {}
        if "target_height_m" in target:
            want = float(target["target_height_m"])
            check(abs(height - want) <= TARGET_TOL_M,
                  "altura %.4f != objetivo %.4f" % (height, want))
        elif "target_width_m" in target:
            want = float(target["target_width_m"])
            check(abs(size[0] - want) <= TARGET_TOL_M,
                  "ancho %.4f != objetivo %.4f" % (size[0], want))

    if row["reasons"]:
        row["status"] = "FAIL"
    return row


def collect_files(inputs, pattern, recursive):
    files = []
    for raw in inputs:
        p = Path(raw)
        if p.is_file():
            files.append(p)
            continue
        if not p.is_dir():
            raise SystemExit("no existe: %s" % p)
        it = p.rglob(pattern) if recursive else p.glob(pattern)
        files.extend(sorted((f for f in it if f.is_file()), key=lambda x: str(x).lower()))
    uniq, seen = [], set()
    for f in files:
        rp = f.resolve()
        if rp not in seen:
            seen.add(rp)
            uniq.append(f)
    return uniq


def main() -> int:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Audita GLB normalizados (altura, tris, pivote, NaN).")
    ap.add_argument("paths", nargs="+", help="carpeta(s) o fichero(s) GLB")
    ap.add_argument("--pattern", default="*_norm.glb",
                    help="patron de busqueda en carpetas (por defecto *_norm.glb)")
    ap.add_argument("--all", action="store_true", help="atajo de --pattern '*.glb'")
    ap.add_argument("--recursive", action="store_true")
    ap.add_argument("--manifest", default=None, help="manifest a cruzar (si no, <carpeta>/manifest.json)")
    ap.add_argument("--json", default=None, help="escribe las filas a este JSON")
    args = ap.parse_args(argv)
    if args.all:
        args.pattern = "*.glb"

    files = collect_files(args.paths, args.pattern, args.recursive)
    if not files:
        print("sin ficheros '%s' en %s" % (args.pattern, ", ".join(args.paths)))
        print("== KIT AUDIT FAIL: 0 ficheros ==")
        return 1

    manifest = None
    entries = {}
    if args.manifest:
        manifest = load_manifest(Path(args.manifest))
    else:
        for raw in args.paths:
            p = Path(raw)
            if p.is_dir():
                manifest = load_manifest(p / "manifest.json")
                if manifest:
                    break
    if manifest:
        manifest, entries = manifest

    rows = []
    total_checks = 0
    failures = 0
    print("%-44s %8s %8s %8s %7s %8s %8s %5s  %s" %
          ("fichero", "alto(m)", "ancho", "fondo", "tris", "base(m)", "centro", "nan", "estado"))
    for f in files:
        row = audit_file(f, entries.get(f.name.lower()))
        rows.append(row)
        total_checks += row["checks"]
        if row["status"] != "OK":
            failures += 1
        print("%-44s %8s %8s %8s %7s %8s %8s %5s  %s" % (
            row["file"][:44],
            "%.3f" % row["height_m"] if row["height_m"] is not None else "-",
            "%.3f" % row["width_m"] if row["width_m"] is not None else "-",
            "%.3f" % row["depth_m"] if row["depth_m"] is not None else "-",
            row["triangles"] if row["triangles"] is not None else "-",
            "%.4f" % row["base_offset_m"] if row["base_offset_m"] is not None else "-",
            "%.4f" % row["center_offset_m"] if row["center_offset_m"] is not None else "-",
            row["nan_positions"] if row["nan_positions"] is not None else "-",
            row["status"],
        ))
        for reason in row["reasons"]:
            print("    - %s" % reason)

    if args.json:
        out = Path(args.json)
        out.parent.mkdir(parents=True, exist_ok=True)
        with out.open("w", encoding="utf-8") as fh:
            json.dump(rows, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
        print("json -> %s" % args.json)

    print("\n%d fichero(s), %d fallo(s), %d checks, manifest: %s" % (
        len(files), failures, total_checks, "si" if manifest else "no"))
    if failures:
        print("== KIT AUDIT FAIL ==")
        return 1
    print("== KIT AUDIT OK ==")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
