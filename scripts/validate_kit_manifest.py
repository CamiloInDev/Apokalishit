#!/usr/bin/env python3
"""validate_kit_manifest.py - valida los `manifest.json` de kit_normalize.py.

Sin Blender y solo stdlib. Comprueba:

  * estructura y campos del manifest (schema, unidades, ejes, assets),
  * rangos: altura 0,2-12 m, <= 20.000 tris, pivote a +-1 cm del suelo/centro,
  * coherencia: escala aplicada vs AABB antes/despues, objetivo alcanzado,
    triangulos antes == despues, rotacion en multiplos de 90 grados,
  * hashes SHA-256: del fuente y del GLB exportado (si el fichero existe).

Los GLB fuente de packs externos suelen vivir fuera de git (`re/` ignorado).
Si el fichero no esta, el hash no se puede verificar: se cuenta como "ausente"
y no es fallo; con `--require-files` si lo es.

    python scripts/validate_kit_manifest.py
    python scripts/validate_kit_manifest.py blender/kits/manifest.json --require-files
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCHEMA = "kit-manifest/1"
GENERATOR = "blender/kit_normalize.py"
FORMATS = {"glb", "gltf", "obj", "fbx"}
TEXT_SOURCES = {".obj", ".gltf"}  # mismo hash canonico que kit_normalize.py
HEX64 = re.compile(r"^[0-9a-f]{64}$")
MIN_HEIGHT_M = 0.2
MAX_HEIGHT_M = 12.0
MAX_TRIS = 20000
PIVOT_TOL_M = 0.01
TARGET_TOL_M = 0.001
SCALE_TOL_M = 1e-3


class Report:
    def __init__(self):
        self.checks = 0
        self.failures = []

    def check(self, cond, where, msg):
        self.checks += 1
        if not cond:
            self.failures.append("%s: %s" % (where, msg))
        return bool(cond)


def is_num(value) -> bool:
    return (
        isinstance(value, (int, float))
        and not isinstance(value, bool)
        and math.isfinite(float(value))
    )


def is_hex64(value) -> bool:
    return isinstance(value, str) and bool(HEX64.match(value))


def resolve(path_text: str) -> Path:
    p = Path(path_text)
    return p if p.is_absolute() else ROOT / p


def file_sha256(path: Path) -> str:
    data = path.read_bytes()
    if path.suffix.lower() in TEXT_SOURCES:
        # mismo criterio que el generador: CRLF -> LF
        data = data.replace(b"\r\n", b"\n")
    return hashlib.sha256(data).hexdigest()


def check_aabb(rep: Report, where: str, aabb, label: str):
    if not rep.check(isinstance(aabb, dict), where, "%s no es un objeto" % label):
        return None
    rep.check(aabb.get("frame") == "gltf", where, "%s.frame != 'gltf'" % label)
    mins = aabb.get("min")
    maxs = aabb.get("max")
    size = aabb.get("size")
    ok = True
    for key, arr in (("min", mins), ("max", maxs), ("size", size)):
        ok &= rep.check(
            isinstance(arr, list) and len(arr) == 3 and all(is_num(v) for v in arr),
            where,
            "%s.%s no son 3 numeros finitos" % (label, key),
        )
    if not ok:
        return None
    for i in range(3):
        rep.check(
            abs((maxs[i] - mins[i]) - size[i]) <= 1e-4,
            where,
            "%s.size[%d] no cuadra con max-min" % (label, i),
        )
        rep.check(size[i] >= 0, where, "%s.size[%d] negativo" % (label, i))
    return mins, maxs, size


def validate_asset(rep: Report, where: str, asset) -> tuple[int, int]:
    """Devuelve (hashes verificados, hashes ausentes)."""
    verified = 0
    missing = 0
    if not rep.check(isinstance(asset, dict), where, "asset no es un objeto"):
        return verified, missing

    name = asset.get("name")
    rep.check(isinstance(name, str) and name != "", where, "name vacio")

    if asset.get("error") is not None:
        rep.check(False, where, "asset con error: %s" % asset.get("error"))
        return verified, missing

    source = asset.get("source")
    rep.check(isinstance(source, str) and source != "", where, "source vacio")
    rep.check(asset.get("source_format") in FORMATS, where, "source_format invalido")
    rep.check(is_hex64(asset.get("source_sha256")), where, "source_sha256 no es sha256 hex")

    out = asset.get("output")
    rep.check(
        isinstance(out, str) and out.endswith("_norm.glb"), where,
        "output debe terminar en _norm.glb",
    )
    rep.check(is_hex64(asset.get("output_sha256")), where, "output_sha256 no es sha256 hex")

    target = asset.get("target")
    if rep.check(isinstance(target, dict), where, "target no es un objeto"):
        has_h = "target_height_m" in target
        has_w = "target_width_m" in target
        rep.check(has_h != has_w, where, "target debe declarar altura XOR ancho")
        for key in ("target_height_m", "target_width_m"):
            if key in target:
                rep.check(
                    is_num(target[key]) and target[key] > 0,
                    where, "%s debe ser > 0" % key,
                )

    scale = asset.get("applied_scale")
    rep.check(is_num(scale) and scale > 0, where, "applied_scale invalido")
    rot = asset.get("rotation_deg_z")
    if rep.check(is_num(rot), where, "rotation_deg_z invalido"):
        rep.check(
            -270 <= rot <= 270 and abs(rot / 90.0 - round(rot / 90.0)) < 1e-9,
            where, "rotacion %r no es multiplo de 90" % rot,
        )

    tris_before = asset.get("triangles_before")
    tris_after = asset.get("triangles_after")
    rep.check(isinstance(tris_before, int) and tris_before >= 1, where,
              "triangles_before invalido")
    rep.check(isinstance(tris_after, int) and 1 <= tris_after <= MAX_TRIS, where,
              "triangles_after fuera de [1, %d]" % MAX_TRIS)
    rep.check(tris_before == tris_after, where, "triangulos antes != despues")

    before = check_aabb(rep, where, asset.get("aabb_before"), "aabb_before")
    after = check_aabb(rep, where, asset.get("aabb_after"), "aabb_after")
    if before and after and is_num(scale):
        # giro sobre el eje vertical: a 90/270 grados los ejes horizontales
        # (x y z de glTF) se intercambian.
        swap = is_num(rot) and abs(int(round(rot)) % 180) == 90
        order = (2, 1, 0) if swap else (0, 1, 2)
        for i in range(3):
            expected = before[2][order[i]] * scale
            rep.check(
                abs(after[2][i] - expected) <= SCALE_TOL_M,
                where,
                "size_after[%d] no es size_before*escala (%.4f vs %.4f)"
                % (i, after[2][i], expected),
            )

    if after and isinstance(target, dict):
        mins, maxs, size = after
        height = size[1]
        rep.check(MIN_HEIGHT_M <= height <= MAX_HEIGHT_M, where,
                  "altura %.4f m fuera de [%.1f, %.1f]" % (height, MIN_HEIGHT_M, MAX_HEIGHT_M))
        rep.check(abs(mins[1]) <= PIVOT_TOL_M, where,
                  "base a %.4f m del suelo" % mins[1])
        cx = (mins[0] + maxs[0]) * 0.5
        cz = (mins[2] + maxs[2]) * 0.5
        rep.check(abs(cx) <= PIVOT_TOL_M, where, "centro X a %.4f m" % cx)
        rep.check(abs(cz) <= PIVOT_TOL_M, where, "centro Z a %.4f m" % cz)
        if "target_height_m" in target and is_num(target["target_height_m"]):
            want = float(target["target_height_m"])
            rep.check(abs(height - want) <= TARGET_TOL_M, where,
                      "altura %.4f != objetivo %.4f" % (height, want))
        if "target_width_m" in target and is_num(target["target_width_m"]):
            want = float(target["target_width_m"])
            rep.check(abs(size[0] - want) <= TARGET_TOL_M, where,
                      "ancho %.4f != objetivo %.4f" % (size[0], want))

    warnings = asset.get("warnings")
    rep.check(isinstance(warnings, list), where, "warnings no es una lista")

    pivot = asset.get("pivot_max_offset_m")
    rep.check(is_num(pivot) and 0 <= pivot <= PIVOT_TOL_M, where,
              "pivot_max_offset_m invalido")
    error = asset.get("target_error_m")
    rep.check(is_num(error) and abs(error) <= TARGET_TOL_M, where,
              "target_error_m invalido")

    for label, path_text, expected in (
        ("fuente", source, asset.get("source_sha256")),
        ("salida", out, asset.get("output_sha256")),
    ):
        if not isinstance(path_text, str) or not path_text:
            continue
        path = resolve(path_text)
        if not path.is_file():
            missing += 1
            continue
        if not is_hex64(expected):
            continue
        actual = file_sha256(path)
        rep.check(actual == expected, where, "hash de %s no coincide" % label)
        if actual == expected:
            verified += 1
    return verified, missing


def validate_manifest(path: Path, rep: Report, require_files: bool):
    try:
        with path.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, json.JSONDecodeError) as exc:
        rep.check(False, path.name, "no se puede leer: %s" % exc)
        return 0, 0, 0

    where = path.relative_to(ROOT).as_posix() if path.is_relative_to(ROOT) else str(path)
    rep.check(isinstance(data, dict), where, "la raiz no es un objeto")
    if not isinstance(data, dict):
        return 0, 0, 0
    rep.check(data.get("schema") == SCHEMA, where, "schema != %s" % SCHEMA)
    rep.check(data.get("generator") == GENERATOR, where, "generator inesperado")
    rep.check(data.get("units") == "m", where, "units != 'm'")
    rep.check(isinstance(data.get("aabb_frame"), str) and data["aabb_frame"], where,
              "aabb_frame vacio")
    axes = data.get("game_axes")
    if rep.check(isinstance(axes, dict), where, "game_axes ausente"):
        rep.check(axes.get("up") == "+Y", where, "game_axes.up != +Y")
        rep.check(axes.get("forward") == "-Z", where, "game_axes.forward != -Z")
        rep.check(axes.get("right") == "+X", where, "game_axes.right != +X")
    rep.check(isinstance(data.get("targets"), dict) and data["targets"], where,
              "targets vacio")

    assets = data.get("assets")
    if not rep.check(isinstance(assets, list) and assets, where, "assets vacio"):
        return 0, 0, 0

    names = set()
    verified = missing = 0
    for i, asset in enumerate(assets):
        aw = "%s[%d]" % (where, i)
        if isinstance(asset, dict):
            nm = asset.get("name")
            if isinstance(nm, str):
                rep.check(nm not in names, aw, "name duplicado: %s" % nm)
                names.add(nm)
        v, m = validate_asset(rep, aw, asset)
        verified += v
        missing += m

    if require_files:
        rep.check(missing == 0, where,
                  "%d fichero(s) fuente/salida ausentes (--require-files)" % missing)

    return len(assets), verified, missing


def discover(explicit):
    if explicit:
        return [Path(p) for p in explicit]
    found = sorted(ROOT.glob("blender/kits*/manifest.json"))
    found += sorted(ROOT.glob("blender/*/kits/manifest.json"))
    uniq, seen = [], set()
    for p in found:
        rp = p.resolve()
        if rp not in seen:
            seen.add(rp)
            uniq.append(p)
    return uniq


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida manifests de kits normalizados.")
    ap.add_argument("paths", nargs="*", help="manifest(s); por defecto blender/kits*/manifest.json")
    ap.add_argument("--require-files", action="store_true",
                    help="falla si falta algun fuente o GLB referenciado")
    args = ap.parse_args()

    print("== validacion de manifests de kits ==")
    manifests = discover(args.paths)
    if not manifests:
        print("  [--] sin manifests (blender/kits/manifest.json)")
        print("== KIT MANIFEST OK == (0 checks)")
        return 0

    rep = Report()
    total_assets = total_verified = total_missing = 0
    for path in manifests:
        if not path.is_file():
            print("  [XX] %s (no existe)" % path)
            rep.check(False, str(path), "manifest no existe")
            continue
        assets, verified, missing = validate_manifest(path, rep, args.require_files)
        total_assets += assets
        total_verified += verified
        total_missing += missing
        label = path.relative_to(ROOT).as_posix() if path.is_relative_to(ROOT) else str(path)
        print("  %s: %d asset(s), %d hash(es) verificado(s), %d ausente(s)"
              % (label, assets, verified, missing))

    print("\n%d manifest(s), %d asset(s), %d checks, %d hashes verificados, %d ausentes"
          % (len(manifests), total_assets, rep.checks, total_verified, total_missing))
    if rep.failures:
        print("\nfallos (%d):" % len(rep.failures))
        for failure in rep.failures[:40]:
            print("  - %s" % failure)
        if len(rep.failures) > 40:
            print("  ... y %d mas" % (len(rep.failures) - 40))
        print("== KIT MANIFEST FAIL ==")
        return 1
    print("== KIT MANIFEST OK == (%d checks)" % rep.checks)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
