"""kit_normalize.py - normaliza kits externos (GLB/GLTF/OBJ/FBX) para el juego.

El juego trabaja en **metros** (1 u = 1 m) y mira a **-Z**. Los packs gratuitos
(kkyqr, Kenney, Avramania, KayKit...) llegan con escalas incompatibles entre si
(y a veces en cm o en pulgadas) y con el pivote en el centro geometrico. Este
script hace siempre lo mismo, sin tocar nada a mano:

  1. importa cada fuente (GLB, GLTF, OBJ o FBX; tambien una carpeta entera),
  2. mide su AABB en el mundo,
  3. aplica **escala uniforme** para una altura (o un ancho) objetivo declarado
     en un JSON de objetivos,
  4. gira sobre el eje vertical para que el frente quede en **+Y de Blender**
     (= **-Z** del glTF/Godot),
  5. apoya la **base en el suelo** y pone el pivote en el **centro de la base**
     (origen del nodo raiz),
  6. exporta un GLB `<nombre>_norm.glb`,
  7. escribe un `manifest.json` por lote con la trazabilidad completa.

Uso (headless, solo Blender; sin dependencias externas):

    blender -b -P blender/kit_normalize.py -- ^
        --input re/kits/reference/sources ^
        --targets blender/kits/targets.json ^
        --out re/kits/reference/normalized ^
        --manifest blender/kits/manifest.json

Formato de `--targets` (la clave es el *stem* del fichero; "*" es el comodin):

    {
      "m0_mannequin":      {"target_height_m": 1.79, "facing": "+y"},
      "wooden_crate_01_1k":{"target_height_m": 0.55, "facing": "-y"},
      "*":                 {"target_height_m": 1.0}
    }

`facing` es hacia donde mira la fuente **ya importada en Blender** (Z-up):
`-y` (frente de Blender, por defecto), `+y`, `-x`, `+x`. El objetivo del juego
es `+y` en Blender porque, al exportar con `export_yup`, Blender `+Y` cae en
glTF `-Z`.

Reglas del proyecto: aqui no se importa nada de Kenshi al juego. Si se apunta a
una malla de referencia es solo para medir; el GLB de salida se genera desde la
fuente que se le pase.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

# --------------------------------------------------------------------------
# constantes

ROOT = Path(__file__).resolve().parents[1]
SUPPORTED = {".glb": "glb", ".gltf": "gltf", ".obj": "obj", ".fbx": "fbx"}
TEXT_SOURCES = {".obj", ".gltf"}  # hash canonico: CRLF -> LF (core.autocrlf)
SCHEMA = "kit-manifest/1"

# El frente del juego (-Z en glTF/Godot) es +Y en Blender cuando se exporta con
# export_yup=True. Ver docs/assets-normalizado.md. Lo aplica FACING_TO_YAW.

# grados (CCW visto desde +Z) para llevar cada frente declarado a +Y.
FACING_TO_YAW = {
    "+y": 0.0,
    "-y": 180.0,
    "-x": -90.0,
    "+x": 90.0,
}

AABB_TOL = 0.001  # m; holgura de la comprobacion tras el roundtrip


# --------------------------------------------------------------------------
# utilidades de fichero / json


def relative(path: Path) -> str:
    """Ruta relativa a la raiz del repo si cuelga de ella; si no, absoluta."""
    p = path.resolve()
    try:
        return p.relative_to(ROOT).as_posix()
    except ValueError:
        return p.as_posix()


def sha256(path: Path) -> str:
    data = path.read_bytes()
    if path.suffix.lower() in TEXT_SOURCES:
        # el checkout (core.autocrlf) no debe cambiar el hash de un .obj/.gltf
        data = data.replace(b"\r\n", b"\n")
    h = hashlib.sha256()
    h.update(data)
    return h.hexdigest()


def r6(x: float) -> float:
    return round(float(x), 6)


def aabb_dict(lo, hi, frame: str) -> dict:
    return {
        "frame": frame,
        "min": [r6(v) for v in lo],
        "max": [r6(v) for v in hi],
        "size": [r6(hi[i] - lo[i]) for i in range(3)],
    }


def blender_to_gltf(lo, hi):
    """AABB de Blender (X der, Y fondo, Z arriba) a glTF (X der, Y arriba, -Z del)."""
    xs = (lo[0], hi[0])
    ys = (lo[2], hi[2])
    zs = (-lo[1], -hi[1])
    return (
        [min(xs), min(ys), min(zs)],
        [max(xs), max(ys), max(zs)],
    )


# --------------------------------------------------------------------------
# escena / import


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_asset(path: Path):
    ext = path.suffix.lower()
    if ext in (".glb", ".gltf"):
        # disable_bone_shape: el importador crea un Icosphere como forma de hueso
        # que no es geometria del asset y falsearia el AABB.
        bpy.ops.import_scene.gltf(filepath=str(path), disable_bone_shape=True)
    elif ext == ".obj":
        # OBJ se asume Y-up estandar (el importador lo pasa a Z-up de Blender).
        bpy.ops.wm.obj_import(filepath=str(path))
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=str(path))
    else:  # pragma: no cover - filtrado antes
        raise ValueError("formato no soportado: %s" % ext)


def mesh_objects():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def drop_non_geometry():
    """Quita camaras y luces que traigan algunos packs."""
    doomed = [o for o in bpy.context.scene.objects if o.type in {"CAMERA", "LIGHT"}]
    for o in doomed:
        bpy.data.objects.remove(o, do_unlink=True)


def world_aabb(meshes):
    lo = [math.inf, math.inf, math.inf]
    hi = [-math.inf, -math.inf, -math.inf]
    bad = 0
    for ob in meshes:
        mw = ob.matrix_world
        for v in ob.data.vertices:
            co = mw @ v.co
            for i in range(3):
                x = float(co[i])
                if not math.isfinite(x):
                    bad += 1
                    continue
                if x < lo[i]:
                    lo[i] = x
                if x > hi[i]:
                    hi[i] = x
    if bad or not all(math.isfinite(v) for v in lo + hi):
        raise ValueError("AABB no finito (%d coordenadas NaN/inf)" % bad)
    return lo, hi


def triangle_count(meshes) -> int:
    total = 0
    for ob in meshes:
        me = ob.data
        me.calc_loop_triangles()
        total += len(me.loop_triangles)
    return total


def is_rigged(ob) -> bool:
    if any(m.type == "ARMATURE" for m in ob.modifiers):
        return True
    parent = ob.parent
    while parent is not None:
        if parent.type == "ARMATURE":
            return True
        parent = parent.parent
    return False


def dedupe_mesh_data(ob):
    if ob.data.users > 1:
        ob.data = ob.data.copy()


def flatten_static(meshes):
    """Hornea la matriz de mundo en la malla (assets estaticos).

    Se salta mallas con armature: hornear ahi rompe el skinning. Devuelve el
    numero de mallas horneadas.
    """
    baked = 0
    # capturar todas las matrices antes de tocar padres: una malla puede colgar
    # de otra malla y, si se hornea la madre primero, la hija se moveria.
    pending = [
        (ob, ob.matrix_world.copy())
        for ob in meshes
        if not is_rigged(ob)
    ]
    for ob, mw in pending:
        dedupe_mesh_data(ob)
        ob.parent = None
        ob.matrix_world = mw
        ob.data.transform(mw)
        ob.data.update()
        ob.matrix_world = Matrix.Identity(4)
        baked += 1
    return baked


def drop_empty_orphans():
    for ob in list(bpy.context.scene.objects):
        if ob.type == "EMPTY" and len(ob.children) == 0:
            bpy.data.objects.remove(ob, do_unlink=True)


def add_pivot_root(name: str):
    pivot = bpy.data.objects.new("%s_pivot" % name, None)
    pivot.empty_display_type = "PLAIN_AXES"
    bpy.context.scene.collection.objects.link(pivot)
    pivot.location = (0.0, 0.0, 0.0)
    for ob in list(bpy.context.scene.objects):
        if ob is pivot or ob.parent is not None:
            continue
        ob.parent = pivot
    return pivot


def export_glb(out_path: Path):
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        use_selection=False,
        export_yup=True,
        export_apply=False,
        export_animations=False,
        export_cameras=False,
        export_lights=False,
        export_rest_position_armature=True,
        export_materials="EXPORT",
    )


# --------------------------------------------------------------------------
# objetivos


def load_targets(path: Path) -> dict:
    with path.open("r", encoding="utf-8") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise SystemExit("--targets debe ser un objeto JSON {stem: {...}}")
    return data


def pick_target(targets: dict, stem: str, cli_facing: str, default_height):
    spec = targets.get(stem)
    if spec is None:
        spec = targets.get("*")
    if spec is None:
        if default_height is None:
            raise KeyError(
                "sin objetivo para '%s' (anade una clave o usa --default-height)" % stem
            )
        spec = {"target_height_m": float(default_height)}
    if not isinstance(spec, dict):
        raise ValueError("el objetivo de '%s' no es un objeto" % stem)

    height = spec.get("target_height_m")
    width = spec.get("target_width_m")
    if height is None and width is None:
        raise ValueError("'%s' necesita target_height_m o target_width_m" % stem)
    if height is not None and width is not None:
        raise ValueError("'%s' declara altura y ancho: la escala es uniforme" % stem)

    facing = str(spec.get("facing", cli_facing)).lower()
    if facing not in FACING_TO_YAW:
        raise ValueError("facing '%s' invalido (usa %s)" % (facing, sorted(FACING_TO_YAW)))

    if height is not None:
        target = float(height)  # se aplica a la altura final (glTF +Y)
        kind = "height"
    else:
        target = float(width)  # se aplica al ancho final (glTF +X)
        kind = "width"

    if target <= 0:
        raise ValueError("'%s' tiene un objetivo <= 0" % stem)
    return {
        "kind": kind,
        "target_m": target,
        "facing": facing,
        "spec": spec,
    }


# --------------------------------------------------------------------------
# normalizacion de un asset


def normalize_one(source: Path, target: dict, out_dir: Path, name: str):
    entry = {
        "name": name,
        "source": relative(source),
        "source_format": SUPPORTED[source.suffix.lower()],
        "source_sha256": sha256(source),
        "source_bytes": source.stat().st_size,
        "target": target["spec"],
        "facing": target["facing"],
        "rotation_deg_z": FACING_TO_YAW[target["facing"]],
        "output": None,
        "output_sha256": None,
        "output_bytes": None,
        "applied_scale": None,
        "triangles_before": None,
        "triangles_after": None,
        "aabb_before": None,
        "aabb_after": None,
        "pivot_max_offset_m": None,
        "target_error_m": None,
        "warnings": [],
        "error": None,
    }

    reset_scene()
    import_asset(source)
    drop_non_geometry()

    meshes = mesh_objects()
    if not meshes:
        raise ValueError("la fuente no tiene mallas")

    tris_before = triangle_count(meshes)
    lo, hi = world_aabb(meshes)
    before = aabb_dict(*blender_to_gltf(lo, hi), frame="gltf")
    entry["triangles_before"] = tris_before
    entry["aabb_before"] = before

    yaw_deg = FACING_TO_YAW[target["facing"]]
    yaw = math.radians(yaw_deg)
    if target["kind"] == "height":
        src_axis = 2  # Z de Blender = altura en glTF (+Y); el giro no la toca
    else:
        # el ancho se mide en el eje que acaba siendo X de glTF tras el giro:
        # con +-90 grados es Y de Blender, si no es X.
        src_axis = 1 if abs(round(math.sin(yaw))) == 1 else 0
    extent = hi[src_axis] - lo[src_axis]
    if extent <= 1e-9:
        raise ValueError("la dimension a escalar es 0 (%.6f)" % extent)
    scale = target["target_m"] / extent
    if not math.isfinite(scale) or scale <= 0:
        raise ValueError("escala invalida: %r" % scale)
    entry["applied_scale"] = r6(scale)

    S = Matrix.Scale(scale, 4)
    R = Matrix.Rotation(yaw, 4, "Z")
    base_center = Vector(
        ((lo[0] + hi[0]) * 0.5, (lo[1] + hi[1]) * 0.5, lo[2])
    )
    T = Matrix.Translation(-(R @ S @ base_center))
    M = T @ R @ S

    roots = [o for o in bpy.context.scene.objects if o.parent is None]
    for ob in roots:
        ob.matrix_world = M @ ob.matrix_world
    bpy.context.view_layer.update()

    baked = flatten_static(mesh_objects())
    if baked < len(meshes):
        entry["warnings"].append(
            "%d malla(s) con armature: se gira/escala el nodo, no se hornea"
            % (len(meshes) - baked)
        )
    drop_empty_orphans()
    add_pivot_root(name)
    bpy.context.view_layer.update()

    out_path = out_dir / ("%s_norm.glb" % name)
    export_glb(out_path)

    # verificacion real: reimportar el GLB exportado y medirlo otra vez.
    reset_scene()
    import_asset(out_path)
    out_meshes = mesh_objects()
    out_lo, out_hi = world_aabb(out_meshes)
    tris_after = triangle_count(out_meshes)
    after = aabb_dict(*blender_to_gltf(out_lo, out_hi), frame="gltf")

    entry["output"] = relative(out_path)
    entry["output_sha256"] = sha256(out_path)
    entry["output_bytes"] = out_path.stat().st_size
    entry["triangles_after"] = tris_after
    entry["aabb_after"] = after
    entry["pivot_max_offset_m"] = r6(
        max(
            abs(after["min"][1]),
            abs((after["min"][0] + after["max"][0]) * 0.5),
            abs((after["min"][2] + after["max"][2]) * 0.5),
        )
    )

    measured = after["size"][1] if target["kind"] == "height" else after["size"][0]
    entry["target_error_m"] = r6(measured - target["target_m"])
    if abs(entry["target_error_m"]) > AABB_TOL:
        entry["warnings"].append(
            "objetivo desviado %.4f m (pedido %.4f, medido %.4f)"
            % (entry["target_error_m"], target["target_m"], measured)
        )
    if tris_after != tris_before:
        entry["warnings"].append(
            "triangulos cambiaron: %d -> %d" % (tris_before, tris_after)
        )
    if after["min"][1] < -AABB_TOL:
        entry["warnings"].append("la base queda bajo el suelo (%.4f m)" % after["min"][1])
    if entry["pivot_max_offset_m"] > 0.01:
        entry["warnings"].append(
            "pivote descentrado %.4f m" % entry["pivot_max_offset_m"]
        )
    return entry


# --------------------------------------------------------------------------
# lote


def collect_sources(inputs, recursive: bool, out_dir: Path):
    found = []
    for raw in inputs:
        p = Path(raw)
        if not p.exists():
            raise SystemExit("no existe: %s" % p)
        if p.is_dir():
            it = p.rglob("*") if recursive else p.glob("*")
            found.extend(f for f in it if f.suffix.lower() in SUPPORTED)
        elif p.suffix.lower() in SUPPORTED:
            found.append(p)
        else:
            raise SystemExit("formato no soportado: %s" % p)
    out_resolved = out_dir.resolve()
    unique = []
    seen = set()
    for f in sorted(found, key=lambda x: str(x).lower()):
        rp = f.resolve()
        if rp in seen:
            continue
        if out_resolved in rp.parents:
            continue  # no renormalizar nuestras propias salidas
        if f.stem.endswith("_norm"):
            continue
        seen.add(rp)
        unique.append(f)
    return unique


def main() -> int:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Normaliza kits externos a metros, -Z y base en el suelo.")
    ap.add_argument("--input", nargs="+", required=True,
                    help="ficheros o carpetas con GLB/GLTF/OBJ/FBX")
    ap.add_argument("--targets", required=True, help="JSON de objetivos por stem")
    ap.add_argument("--out", required=True, help="carpeta de salida (*_norm.glb)")
    ap.add_argument("--manifest", default=None,
                    help="ruta del manifest (por defecto <out>/manifest.json)")
    ap.add_argument("--default-height", type=float, default=None,
                    help="altura en m para stems sin objetivo (comodin)")
    ap.add_argument("--facing", default="-y", choices=sorted(FACING_TO_YAW),
                    help="frente por defecto de las fuentes importadas (=-y)")
    ap.add_argument("--recursive", action="store_true",
                    help="recorre subcarpetas de las entradas")
    args = ap.parse_args(argv)

    targets = load_targets(Path(args.targets))
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    sources = collect_sources(args.input, args.recursive, out_dir)
    if not sources:
        raise SystemExit("no hay fuentes GLB/GLTF/OBJ/FBX en --input")

    stems = {}
    for s in sources:
        if s.stem in stems:
            raise SystemExit(
                "dos fuentes con el mismo stem '%s': %s y %s"
                % (s.stem, stems[s.stem], s)
            )
        stems[s.stem] = s

    print("== kit_normalize: %d fuente(s) -> %s" % (len(sources), relative(out_dir)))
    entries = []
    failures = 0
    for i, src in enumerate(sources, 1):
        name = src.stem
        print("[%d/%d] %s (%s)" % (i, len(sources), name, src.suffix.lower().lstrip(".")))
        try:
            target = pick_target(targets, name, args.facing, args.default_height)
            entry = normalize_one(src, target, out_dir, name)
            if entry["error"]:
                failures += 1
            else:
                after = entry["aabb_after"]["size"]
                print(
                    "      %.3f x %.3f x %.3f m  escala x%.6g  yaw %.0f deg  %d tris  -> %s"
                    % (
                        after[0], after[1], after[2],
                        entry["applied_scale"],
                        entry["rotation_deg_z"],
                        entry["triangles_after"],
                        Path(entry["output"]).name,
                    )
                )
                for w in entry["warnings"]:
                    print("      aviso: %s" % w)
        except Exception as exc:  # noqa: BLE001 - queremos seguir con el lote
            failures += 1
            entry = {
                "name": name,
                "source": relative(src),
                "source_format": SUPPORTED.get(src.suffix.lower()),
                "source_sha256": sha256(src) if src.exists() else None,
                "error": "%s: %s" % (type(exc).__name__, exc),
                "warnings": [],
            }
            print("      ERROR: %s" % entry["error"])
        entries.append(entry)

    manifest = {
        "schema": SCHEMA,
        "generator": "blender/kit_normalize.py",
        "blender_version": bpy.app.version_string,
        "units": "m",
        "aabb_frame": "gltf_y_up (x derecha, y arriba, z hacia atras; forward = -Z)",
        "game_axes": {"up": "+Y", "forward": "-Z", "right": "+X"},
        "targets": targets,
        "default_facing": args.facing,
        "assets": entries,
    }
    manifest_path = Path(args.manifest) if args.manifest else (out_dir / "manifest.json")
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    with manifest_path.open("w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2, ensure_ascii=False, sort_keys=True)
        fh.write("\n")

    ok = len(sources) - failures
    print("\n%d/%d normalizados; manifest -> %s" % (ok, len(sources), relative(manifest_path)))
    if failures:
        print("== KIT NORMALIZE FALLOS: %d ==" % failures)
        return 1
    print("== KIT NORMALIZE OK ==")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
