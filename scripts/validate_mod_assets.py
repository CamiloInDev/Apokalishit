#!/usr/bin/env python3
"""validate_mod_assets.py - valida el indice de assets de los mods (carril CC).

Lee `game/data/mod_assets_index.json` y comprueba, sin dependencias (solo la
libreria estandar):

  * JSON valido (rechaza NaN / Infinity) y claves de nivel superior exactas.
  * `meta` completo: version, generador, unidades, categorias, confianzas y
    una regla por categoria.
  * **75 mods** (los del Workshop `233860`), ids unicos y de 7-10 digitos.
  * Por malla: campos obligatorios, clasificacion en una categoria y una
    confianza conocidas, motivo no vacio, triangulos y AABB en rango,
    `size_m == size / 10` y, si es legible, version y vertices > 0.
  * Mallas ilegibles: llevan `error` y no llevan medidas inventadas.
  * Sin rutas duplicadas (ni de malla ni de esqueleto) y rutas relativas.
  * Si el Workshop esta instalado: cada `path` existe, el tamano declarado
    coincide con el del fichero y la malla/esqueleto esta donde dice el mod.
  * Por esqueleto: huesos 1..256, clips con duracion > 0, tracks y keyframes
    coherentes, un keyframe por lo menos por track y nombres de clip unicos.
  * Los totales de `summary` cuadran con lo que hay dentro de cada mod.

Sin el Workshop (CI, otra maquina) se valida todo menos las rutas: el
validador lo dice y sale 0, porque no hay nada que abrir.

Uso:

    python scripts/validate_mod_assets.py
    python scripts/validate_mod_assets.py --input game/data/mod_assets_index.json
    python scripts/validate_mod_assets.py --workshop "D:\\Steam\\...\\233860"

Sale con 0 si el indice es valido, 1 si hay errores y 2 si falta el fichero.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_JSON = ROOT / "game" / "data" / "mod_assets_index.json"

TOP_KEYS = {"meta", "summary", "mods"}
META_KEYS = {"generated_by", "source", "note", "version", "workshop", "units",
             "categories", "confidences", "classification_rules", "anim_kinds"}
SUMMARY_KEYS = {"mods", "meshes", "meshes_readable", "meshes_failed",
                "triangles", "skeletons", "animations", "keyframes", "dds",
                "xml", "by_category", "by_confidence",
                "by_category_confidence", "anim_by_kind",
                "top_meshes_by_tris"}
MOD_KEYS = {"id", "title", "mod", "tags", "info_files", "last_update",
            "counts", "bytes", "meshes", "skeletons"}
MESH_KEYS = {"path", "file", "mod", "bytes", "readable"}
MESH_KEYS_OK = MESH_KEYS | {"version", "vertices", "triangles", "skinned",
                            "materials", "skeleton_link", "aabb", "scale",
                            "warnings", "classification"}
SKEL_KEYS = {"path", "file", "mod", "bytes", "readable"}
SKEL_KEYS_OK = SKEL_KEYS | {"version", "version_raw", "bones", "family", "sex",
                            "links", "animations", "keyframes",
                            "duration_total_s", "warnings", "clips"}
CLIP_KEYS = {"name", "duration_s", "tracks", "keyframes", "kind"}
AABB_KEYS = {"min", "max", "size", "size_m"}
CLASS_KEYS = {"category", "confidence", "reason"}

EXPECTED_MODS = 75
EXPECTED_CATEGORIES = ("armadura", "prenda", "arma", "criatura", "prop",
                       "cabeza/pelo", "cuerpo", "desconocido")
EXPECTED_CONFIDENCES = ("alta", "media", "baja")
EXPECTED_KINDS = ("ataque", "bloqueo", "esquiva", "guardia", "idle",
                  "locomocion", "trabajo", "otro")
FAMILIES = ("humano", "arco", "otro")

MAX_TRIS = 200_000        # la malla mas pesada del set son ~147k (capa)
MAX_SIZE_M = 40.0         # cuevas de 16 m y torres de 28 m
MAX_DURATION_S = 60.0     # hay clips raros: 0,0 s y 31,7 s (se avisan)
LONG_CLIP_S = 10.0        # por encima de esto el clip es una pose larga
MAX_BONES = 256
MAX_TRACKS = 64           # el rig humano anima 30 como maximo
UNIT_TOL = 0.001          # el AABB va redondeado a 1e-4 en el JSON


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


def is_int(v) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def is_vec3(v) -> bool:
    return isinstance(v, list) and len(v) == 3 and all(is_num(x) for x in v)


def fits(lo: list[float], hi: list[float], size: list[float]) -> bool:
    return all(abs((hi[i] - lo[i]) - size[i]) <= UNIT_TOL for i in range(3))


# --------------------------------------------------------------------------- #
# validacion
# --------------------------------------------------------------------------- #
def validate_meta(doc: dict, v: Validator) -> None:
    meta = doc.get("meta")
    if not v.ok(isinstance(meta, dict), "falta meta"):
        return
    v.ok(set(meta) == META_KEYS, "meta con claves %s" % sorted(meta))
    v.ok(meta.get("version") == 1, "meta.version != 1")
    v.ok(meta.get("generated_by") == "scripts/mod_assets_index.py",
         "meta.generated_by inesperado: %r" % meta.get("generated_by"))
    v.ok(isinstance(meta.get("source"), str) and meta["source"].strip(),
         "meta.source vacio")
    v.ok("no se copia" in str(meta.get("note", "")).lower()
         or "no se copia" in str(meta.get("note", "")),
         "meta.note no declara que no se copia nada")
    v.ok("0.1 m" in str(meta.get("units", "")),
         "meta.units no declara 1 u = 0.1 m")
    v.ok(tuple(meta.get("categories") or ()) == EXPECTED_CATEGORIES,
         "meta.categories != %s" % (EXPECTED_CATEGORIES,))
    v.ok(tuple(meta.get("confidences") or ()) == EXPECTED_CONFIDENCES,
         "meta.confidences != %s" % (EXPECTED_CONFIDENCES,))
    rules = meta.get("classification_rules") or {}
    v.ok(isinstance(rules, dict), "meta.classification_rules no es objeto")
    for cat in EXPECTED_CATEGORIES:
        v.ok(isinstance(rules.get(cat), str) and rules[cat].strip(),
             "sin regla de clasificacion para %r" % cat)
    kinds = meta.get("anim_kinds") or {}
    v.ok(tuple(sorted(kinds)) == tuple(sorted(EXPECTED_KINDS)),
         "meta.anim_kinds != %s" % (EXPECTED_KINDS,))


def validate_mesh(rec: dict, mod_id: str, v: Validator) -> tuple[int, int]:
    """Devuelve (triangulos, tamaño) de una malla legible para los totales."""
    et = "[%s] %s" % (mod_id, rec.get("path"))
    if not v.ok(isinstance(rec, dict), "%s no es un objeto" % et):
        return 0, 0
    readable = rec.get("readable") is True
    keys = MESH_KEYS_OK if readable else MESH_KEYS | {"error", "classification"}
    v.ok(set(rec) == keys, "%s claves %s != %s"
         % (et, sorted(rec), sorted(keys)))
    path = rec.get("path")
    v.ok(isinstance(path, str) and path and not Path(path).is_absolute()
         and ".." not in path, "%s ruta no relativa" % et)
    v.ok(rec.get("file") == Path(str(path)).name, "%s file != nombre de path" % et)
    v.ok(rec.get("mod") == mod_id, "%s mod %r != %r"
         % (et, rec.get("mod"), mod_id))
    v.ok(is_int(rec.get("bytes")) and rec["bytes"] > 0,
         "%s bytes invalidos" % et)

    cl = rec.get("classification")
    if v.ok(isinstance(cl, dict) and set(cl) == CLASS_KEYS,
           "%s clasificacion incompleta" % et):
        v.ok(cl.get("category") in EXPECTED_CATEGORIES,
             "%s categoria desconocida: %r" % (et, cl.get("category")))
        v.ok(cl.get("confidence") in EXPECTED_CONFIDENCES,
             "%s confianza desconocida: %r" % (et, cl.get("confidence")))
        v.ok(isinstance(cl.get("reason"), str) and cl["reason"].strip(),
             "%s sin motivo de clasificacion" % et)
    if not readable:
        v.ok(isinstance(rec.get("error"), str) and rec["error"].strip(),
             "%s ilegible sin error" % et)
        return 0, 0

    v.ok(re.match(r"^\d+(\.\d+)?$", str(rec.get("version"))) is not None,
         "%s version no numerica: %r" % (et, rec.get("version")))
    verts = rec.get("vertices")
    tris = rec.get("triangles")
    if not v.ok(is_int(verts) and verts > 0, "%s vertices invalidos" % et):
        return 0, 0
    if not v.ok(is_int(tris) and 0 <= tris <= MAX_TRIS,
                "%s triangulos fuera de 0..%d: %r" % (et, MAX_TRIS, tris)):
        return 0, 0
    v.ok(tris <= 3 * verts, "%s mas triangulos que 3x vertices" % et)
    v.ok(isinstance(rec.get("skinned"), bool), "%s skinned no es bool" % et)
    mats = rec.get("materials")
    v.ok(isinstance(mats, list) and all(isinstance(m, str) for m in mats),
         "%s materials invalidas" % et)
    v.ok(isinstance(rec.get("skeleton_link"), str),
         "%s skeleton_link no es string" % et)
    v.ok(is_int(rec.get("warnings")) and rec["warnings"] >= 0,
         "%s warnings invalido" % et)
    scale = rec.get("scale") or {}
    v.ok(is_num(scale.get("units_per_m")) and scale["units_per_m"] > 0,
         "%s scale.units_per_m invalido" % et)
    v.ok(abs(float(scale.get("units_per_m", 0)) - 10.0) < 1e-9,
         "%s units_per_m != 10 (convencion del proyecto)" % et)

    aabb = rec.get("aabb") or {}
    if not v.ok(isinstance(aabb, dict) and set(aabb) == AABB_KEYS,
                "%s aabb incompleto" % et):
        return tris, 0
    if not v.ok(is_vec3(aabb.get("min")) and is_vec3(aabb.get("max"))
                and is_vec3(aabb.get("size")) and is_vec3(aabb.get("size_m")),
                "%s aabb no son vec3" % et):
        return tris, 0
    size = aabb["size"]
    v.ok(all(-MAX_SIZE_M * 10 <= c <= MAX_SIZE_M * 10 for c in size),
         "%s AABB en unidades fuera de rango" % et)
    v.ok(all(0.0 <= c <= MAX_SIZE_M for c in aabb["size_m"]),
         "%s AABB en metros fuera de 0..%.0f" % (et, MAX_SIZE_M))
    v.ok(all(abs(size[i] - aabb["size_m"][i] * 10.0) <= 0.01 for i in range(3)),
         "%s size_m != size/10" % et)
    v.ok(all(aabb["min"][i] <= aabb["max"][i] for i in range(3)),
         "%s AABB invertido" % et)
    v.ok(fits(aabb["min"], aabb["max"], size), "%s max-min != size" % et)
    return tris, max(aabb["size_m"])


def validate_skeleton(rec: dict, mod_id: str, v: Validator) -> tuple[int, int]:
    """Devuelve (clips, keyframes) de un esqueleto legible."""
    et = "[%s] %s" % (mod_id, rec.get("path"))
    if not v.ok(isinstance(rec, dict), "%s no es un objeto" % et):
        return 0, 0
    readable = rec.get("readable") is True
    keys = SKEL_KEYS_OK if readable else SKEL_KEYS | {"error"}
    v.ok(set(rec) == keys, "%s claves %s != %s"
         % (et, sorted(rec), sorted(keys)))
    v.ok(isinstance(rec.get("path"), str) and not Path(rec["path"]).is_absolute(),
         "%s ruta no relativa" % et)
    v.ok(rec.get("file") == Path(str(rec.get("path"))).name,
         "%s file != nombre de path" % et)
    v.ok(rec.get("mod") == mod_id, "%s mod %r != %r"
         % (et, rec.get("mod"), mod_id))
    v.ok(is_int(rec.get("bytes")) and rec["bytes"] > 0,
         "%s bytes invalidos" % et)
    if not readable:
        v.ok(isinstance(rec.get("error"), str) and rec["error"].strip(),
             "%s ilegible sin error" % et)
        return 0, 0

    v.ok(isinstance(rec.get("version_raw"), str)
         and rec["version_raw"].startswith("[Serializer_v"),
         "%s version_raw inesperada" % et)
    v.ok(re.match(r"^\d+(\.\d+)?$", str(rec.get("version"))) is not None,
         "%s version no numerica" % et)
    bones = rec.get("bones")
    if not v.ok(is_int(bones) and 1 <= bones <= MAX_BONES,
                "%s huesos fuera de 1..%d: %r" % (et, MAX_BONES, bones)):
        return 0, 0
    v.ok(rec.get("family") in FAMILIES, "%s familia desconocida" % et)
    v.ok(rec.get("sex") in ("male", "female", ""), "%s sexo inesperado" % et)
    v.ok(is_int(rec.get("links")) and rec["links"] >= 0, "%s links invalido" % et)
    v.ok(is_int(rec.get("warnings")) and rec["warnings"] >= 0,
         "%s warnings invalido" % et)

    clips = rec.get("clips")
    if not v.ok(isinstance(clips, list), "%s clips no es lista" % et):
        return 0, 0
    v.ok(rec.get("animations") == len(clips),
         "%s animations %r != %d clips" % (et, rec.get("animations"), len(clips)))
    names = set()
    total_kf = 0
    total_dur = 0.0
    n_zero = 0
    long_clips: list[str] = []
    for c in clips:
        if not v.ok(isinstance(c, dict) and set(c) == CLIP_KEYS,
                    "%s clip incompleto: %r" % (et, c)):
            continue
        name = c.get("name")
        v.ok(isinstance(name, str) and name, "%s clip sin nombre" % et)
        v.ok(name not in names, "%s clip repetido: %r" % (et, name))
        names.add(name)
        dur = c.get("duration_s")
        v.ok(is_num(dur) and 0.0 <= dur <= MAX_DURATION_S,
             "%s clip %r duracion fuera de rango: %r" % (et, name, dur))
        if is_num(dur) and dur == 0.0:
            n_zero += 1
        elif is_num(dur) and dur > LONG_CLIP_S:
            long_clips.append("%s (%.2f s)" % (name, dur))
        tracks = c.get("tracks")
        v.ok(is_int(tracks) and 0 <= tracks <= MAX_TRACKS,
             "%s clip %r tracks fuera de rango: %r" % (et, name, tracks))
        kf = c.get("keyframes")
        v.ok(is_int(kf) and kf >= 0, "%s clip %r keyframes invalido" % (et, name))
        v.ok(not tracks or kf >= tracks,
             "%s clip %r con menos keyframes que tracks" % (et, name))
        v.ok(c.get("kind") in EXPECTED_KINDS,
             "%s clip %r tipo desconocido: %r" % (et, name, c.get("kind")))
        if is_num(dur):
            total_dur += dur
        if is_int(kf):
            total_kf += kf
    v.ok(abs(rec.get("duration_total_s", -1) - round(total_dur, 4)) <= 0.01,
         "%s duration_total_s no cuadra" % et)
    v.ok(rec.get("keyframes") == total_kf, "%s keyframes no cuadra" % et)
    if n_zero:
        v.warn("%s: %d clips con duracion 0 (hueco, no animacion)"
               % (et, n_zero))
    if long_clips:
        v.warn("%s: %d pose(s) de mas de %.0f s: %s"
               % (et, len(long_clips), LONG_CLIP_S, ", ".join(long_clips)))
    return len(clips), total_kf


def validate(doc: dict, v: Validator, workshop: Path | None) -> tuple[int, int, int]:
    """Valida el indice. Devuelve (mallas, esqueletos, clips)."""
    v.ok(isinstance(doc, dict), "el JSON no es un objeto")
    if not isinstance(doc, dict):
        return 0, 0, 0
    v.ok(set(doc) == TOP_KEYS, "claves de nivel superior %s != %s"
         % (sorted(doc), sorted(TOP_KEYS)))
    validate_meta(doc, v)

    mods = doc.get("mods")
    if not v.ok(isinstance(mods, list), "falta la lista mods"):
        return 0, 0, 0
    v.ok(len(mods) == EXPECTED_MODS,
         "hay %d mods (se esperan %d)" % (len(mods), EXPECTED_MODS))

    ids = [m.get("id") for m in mods if isinstance(m, dict)]
    v.ok(len(set(ids)) == len(ids), "ids de mod repetidos")
    for mid in ids:
        v.ok(isinstance(mid, str) and re.match(r"^\d{7,10}$", mid) is not None,
             "id de mod raro: %r" % (mid,))

    mesh_paths: set[str] = set()
    skel_paths: set[str] = set()
    n_mesh = n_mesh_ok = n_tris = 0
    n_skel = n_clips = n_kf = 0
    by_cat: dict[str, int] = {c: 0 for c in EXPECTED_CATEGORIES}
    by_conf: dict[str, int] = {c: 0 for c in EXPECTED_CONFIDENCES}
    by_pair: dict[str, int] = {}
    by_kind: dict[str, int] = {}
    n_dds = n_xml = 0

    for entry in mods:
        if not v.ok(isinstance(entry, dict), "mod que no es objeto"):
            continue
        mid = entry.get("id")
        et = "[%s]" % mid
        v.ok(set(entry) == MOD_KEYS, "%s claves %s" % (et, sorted(entry)))
        v.ok(isinstance(entry.get("title"), str), "%s title no es string" % et)
        v.ok(isinstance(entry.get("mod"), str), "%s mod no es string" % et)
        v.ok(isinstance(entry.get("tags"), list)
             and all(isinstance(t, str) for t in entry["tags"]),
             "%s tags invalidas" % et)
        v.ok(isinstance(entry.get("info_files"), list), "%s info_files" % et)
        counts = entry.get("counts") or {}
        v.ok(isinstance(counts, dict) and is_int(counts.get("total")),
             "%s counts invalido" % et)
        n_dds += int(counts.get("dds", 0))
        n_xml += int(counts.get("xml", 0))
        v.ok(len(entry.get("meshes") or []) == counts.get("mesh"),
             "%s counts.mesh no cuadra" % et)
        v.ok(len(entry.get("skeletons") or []) == counts.get("skeleton"),
             "%s counts.skeleton no cuadra" % et)
        for rec in entry.get("meshes") or []:
            n_mesh += 1
            tris, _ = validate_mesh(rec, mid, v)
            n_tris += tris
            if rec.get("readable"):
                n_mesh_ok += 1
            key = "%s/%s" % (mid, rec.get("path"))
            v.ok(key not in mesh_paths, "malla duplicada: %s" % key)
            mesh_paths.add(key)
            cl = rec.get("classification") or {}
            if cl.get("category") in by_cat:
                by_cat[cl["category"]] += 1
            if cl.get("confidence") in by_conf:
                by_conf[cl["confidence"]] += 1
            pair = "%s/%s" % (cl.get("category"), cl.get("confidence"))
            by_pair[pair] = by_pair.get(pair, 0) + 1
            # el tamano del fichero y el path, si hay workshop
            if workshop is not None and workshop.is_dir():
                path = workshop / str(mid) / str(rec.get("path")).replace("/", "\\")
                exists = v.ok(path.is_file(), "no existe %s" % path)
                if exists:
                    v.ok(path.stat().st_size == rec.get("bytes"),
                         "%s bytes %r != %d en disco"
                         % (path.name, rec.get("bytes"), path.stat().st_size))
        for rec in entry.get("skeletons") or []:
            n_skel += 1
            clips, kf = validate_skeleton(rec, mid, v)
            n_clips += clips
            n_kf += kf
            key = "%s/%s" % (mid, rec.get("path"))
            v.ok(key not in skel_paths, "esqueleto duplicado: %s" % key)
            skel_paths.add(key)
            for c in rec.get("clips") or []:
                if c.get("kind") in EXPECTED_KINDS:
                    by_kind[c["kind"]] = by_kind.get(c["kind"], 0) + 1
            if workshop is not None and workshop.is_dir():
                path = workshop / str(mid) / str(rec.get("path")).replace("/", "\\")
                exists = v.ok(path.is_file(), "no existe %s" % path)
                if exists:
                    v.ok(path.stat().st_size == rec.get("bytes"),
                         "%s bytes %r != %d en disco"
                         % (path.name, rec.get("bytes"), path.stat().st_size))

    # --- totales declarados vs medidos ---
    summ = doc.get("summary")
    if not v.ok(isinstance(summ, dict), "falta summary"):
        return n_mesh, n_skel, n_clips
    v.ok(set(summ) == SUMMARY_KEYS, "summary con claves %s" % sorted(summ))
    expected = {
        "mods": len(mods), "meshes": n_mesh, "meshes_readable": n_mesh_ok,
        "meshes_failed": n_mesh - n_mesh_ok, "triangles": n_tris,
        "skeletons": n_skel, "animations": n_clips, "keyframes": n_kf,
        "dds": n_dds, "xml": n_xml,
    }
    for key, val in expected.items():
        v.ok(summ.get(key) == val, "summary.%s %r != %r (medido)"
             % (key, summ.get(key), val))
    v.ok(summ.get("by_category") == by_cat, "summary.by_category no cuadra")
    v.ok(summ.get("by_confidence") == by_conf, "summary.by_confidence no cuadra")
    v.ok(summ.get("by_category_confidence") == dict(sorted(by_pair.items())),
         "summary.by_category_confidence no cuadra")
    v.ok(summ.get("anim_by_kind") == dict(sorted(by_kind.items())),
         "summary.anim_by_kind no cuadra")

    top = summ.get("top_meshes_by_tris") or []
    v.ok(isinstance(top, list) and len(top) == 20, "top_meshes_by_tris != 20")
    tris_list = [t.get("triangles") for t in top if isinstance(t, dict)]
    v.ok(tris_list == sorted(tris_list, reverse=True),
         "top_meshes_by_tris no esta ordenado")
    for t in top:
        if isinstance(t, dict):
            v.ok(set(t) == {"path", "triangles", "size_m"},
                 "top_meshes_by_tris con campos %s" % sorted(t))
    return n_mesh, n_skel, n_clips


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input", type=Path, default=DEFAULT_JSON)
    parser.add_argument("--workshop", type=Path, default=None,
                        help="carpeta content/233860 (por defecto, la del meta)")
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

    workshop = args.workshop
    if workshop is None and isinstance(doc, dict):
        raw = (doc.get("meta") or {}).get("workshop")
        workshop = Path(raw) if isinstance(raw, str) and raw else None

    v = Validator()
    n_mesh, n_skel, n_clips = validate(doc, v, workshop)

    hay_workshop = workshop is not None and workshop.is_dir()
    if not args.quiet:
        print("mods: %d | mallas: %d | esqueletos: %d | clips: %d"
              % (len((doc.get("mods") if isinstance(doc, dict) else []) or []),
                 n_mesh, n_skel, n_clips))
        if hay_workshop:
            print("rutas comprobadas contra %s" % workshop)
        else:
            print("AVISO: sin Workshop instalado; se validan datos y no rutas")

    for warning in v.warnings:
        print(f"AVISO: {warning}")
    for error in v.errors:
        print(f"ERROR: {error}", file=sys.stderr)

    if v.errors:
        print(f"\n== MOD ASSETS MAL: {len(v.errors)} error(es) ==",
              file=sys.stderr)
        return 1
    print(f"\n== MOD ASSETS OK == ({v.checks} checks)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
