#!/usr/bin/env python3
"""validate_armor_grades.py - valida game/data/armor_grades.json.

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido (rechaza NaN / Infinity) y forma de nivel superior.
  * Campos obligatorios, tipos y campos desconocidos (una errata no pasa).
  * `id` unico en todo el fichero y en formato slug; `name` / `strid` no vacios.
  * Rangos: nivel 0..100, paint factors 0..1, specular 0..10, shader 0..20,
    densidades y ejes de sigilo 0..1, precios positivos, perforante 0..100.
  * Escalera de calidad: min 0, max 100, step 1, 11 anclas cada 10 niveles,
    `quality = level / 100` y etiqueta "{n} Grade"; sin nombres inventados.
  * Materiales y clases: ids y orden = `constants.json#armour`; los extremos de
    corte/contundente/perforante y los factores de clase coinciden EXACTAMENTE
    con `constants.json` (si divergen, el validador falla).
  * `level_bonus`: histograma, mediana y lista de armaduras recalculados de
    `game/data/armors.json`.
  * `clothing_specs`: ids/strids unicos, `source` / `patched_by` del merge,
    `bool.REMOVED` coherente con los conteos.
  * `meta.counts` == lo que hay en las listas (incluidos los mapas por material,
    clase, shader y fuente).

Uso:

    python scripts/validate_armor_grades.py
    python scripts/validate_armor_grades.py --input ruta.json
    python scripts/validate_armor_grades.py --self-test

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import re
import statistics
import sys
from collections import Counter
from pathlib import Path

SOURCES = ("base", "rebirth", "Newwworld", "Dialogue")
SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")

TOP_KEYS = {"meta", "quality_ladder", "materials", "classes", "level_bonus",
            "clothing_specs"}

REQUIRED_META = ("version", "generated_by", "source", "merge", "counts", "fields",
                 "derived_fields", "missing_fields", "excluded_fields",
                 "cross_check", "notes")

LADDER_KEYS = {"min", "max", "step", "anchor_step", "unit", "label_format",
               "named_tiers", "quality_scale", "default_quality", "formula",
               "source", "anchors"}
ANCHOR_KEYS = {"level", "quality", "label"}
BONUS_KEYS = {"field", "unit", "min", "max", "median", "observed", "nonzero",
              "armors"}
BONUS_ARMOR_KEYS = {"id", "name", "level_bonus"}
MATERIAL_KEYS = {"id", "raw", "cut", "blunt", "pierce", "density", "stealth",
                 "price", "armors", "source"}
CLASS_KEYS = {"id", "raw", "cut_factor", "blunt_factor", "price", "athletics",
              "combat_speed", "stealth", "armors", "source"}
CLOTHING_KEYS = {"id", "name", "strid", "shader_type", "paint_factor_1",
                 "paint_factor_2", "specular_mult", "removed", "source",
                 "patched_by"}
CLOTHING_OPTIONAL = {"aliases"}

LEVEL_RANGE = (0, 100)
SHADER_RANGE = (0, 20)
SPECULAR_RANGE = (0.0, 10.0)
PIERCE_RANGE = (0.0, 100.0)
TOL = 1e-9


class Validator:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def err(self, msg: str) -> None:
        self.errors.append(msg)

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)


def is_number(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def is_int(value) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def is_pair(value) -> bool:
    return isinstance(value, list) and len(value) == 2 and all(is_number(v) for v in value)


def check_keys(v: Validator, entry: dict, spec: set[str], optional: set[str],
               where: str) -> None:
    for field in sorted(spec - set(entry)):
        v.err(f"{where}: falta el campo obligatorio {field!r}")
    for field in sorted(set(entry) - spec - optional):
        v.err(f"{where}: campo desconocido {field!r}")
    for field in sorted(optional & set(entry)):
        if field == "aliases" and not isinstance(entry[field], list):
            v.err(f"{where}: campo opcional {field!r} no es list")


def check_range(v: Validator, value, lo, hi, field: str, label: str) -> None:
    if is_number(value) and not (lo <= value <= hi):
        v.err(f"{label}: {field}={value} fuera de {lo}..{hi}")


def finite_walk(v: Validator, node, path: str) -> None:
    if isinstance(node, float) and not math.isfinite(node):
        v.err(f"{path}: valor no finito {node!r}")
    elif isinstance(node, dict):
        for key, value in node.items():
            finite_walk(v, value, f"{path}.{key}")
    elif isinstance(node, list):
        for i, value in enumerate(node):
            finite_walk(v, value, f"{path}[{i}]")


def load_json(path: Path, v: Validator, label: str) -> dict | None:
    if not path.exists():
        v.err(f"no existe {path} ({label})")
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        v.err(f"{path} ilegible ({label}): {exc}")
        return None


def close(a, b) -> bool:
    return is_number(a) and is_number(b) and abs(float(a) - float(b)) <= TOL


def validate(doc: dict, armors: list[dict], consts: dict, v: Validator) -> None:
    if not isinstance(doc, dict):
        v.err("el JSON de nivel superior no es un objeto")
        return
    missing = TOP_KEYS - set(doc)
    for key in sorted(missing):
        v.err(f"falta la clave de nivel superior {key!r}")
    extra = set(doc) - TOP_KEYS
    if extra:
        v.err(f"claves de nivel superior desconocidas: {sorted(extra)}")
    if missing:
        return

    finite_walk(v, doc, "armor_grades")

    armour_consts = consts.get("armour", {}) if isinstance(consts, dict) else {}
    if not isinstance(armour_consts, dict) or not armour_consts:
        v.err("constants.json no trae el bloque 'armour'")
        return
    mat_order = armour_consts.get("material_order") or []
    class_order = armour_consts.get("class_order") or []
    mat_base = armour_consts.get("material_base") or {}
    class_factors = armour_consts.get("class_factors") or {}
    if not (mat_order and class_order and mat_base and class_factors):
        v.err("constants.json#armour esta incompleto (orden, material_base o class_factors)")
        return

    # --- meta -------------------------------------------------------------
    meta = doc["meta"]
    if not isinstance(meta, dict):
        v.err("meta no es un objeto")
        return
    for key in REQUIRED_META:
        if key not in meta:
            v.err(f"meta: falta el campo {key!r}")
    if meta.get("generated_by") != "scripts/export_armor_grades.py":
        v.err("meta.generated_by no apunta al exportador esperado")
    merge = meta.get("merge")
    if not isinstance(merge, dict):
        v.err("meta.merge falta")
    else:
        if list(merge.get("order", [])) != list(SOURCES):
            v.err(f"meta.merge.order debe ser {list(SOURCES)}")
        if not merge.get("rule"):
            v.err("meta.merge.rule vacio")
        if not isinstance(merge.get("files"), dict) or not merge["files"].get("clothing_specs"):
            v.err("meta.merge.files.clothing_specs falta")
        rows = merge.get("rows")
        if not isinstance(rows, dict) or not isinstance(rows.get("clothing_specs"), dict):
            v.err("meta.merge.rows.clothing_specs falta")
        else:
            for src, count in rows["clothing_specs"].items():
                if src not in SOURCES:
                    v.err(f"meta.merge.rows.clothing_specs trae {src!r}, fuera de {SOURCES}")
                if not is_int(count) or count < 0:
                    v.err(f"meta.merge.rows.clothing_specs[{src!r}] no es entero >= 0")
        block = merge.get("clothing_specs")
        if not isinstance(block, dict):
            v.err("meta.merge.clothing_specs falta")
        else:
            for src in SOURCES:
                if src not in (block.get("patched_by_source") or {}):
                    v.err(f"meta.merge.clothing_specs.patched_by_source sin {src!r}")
            skipped = block.get("skipped")
            if not isinstance(skipped, dict) or set(skipped) != {"no_strid", "no_name"}:
                v.err("meta.merge.clothing_specs.skipped debe traer no_strid y no_name")

    # --- Escalera de calidad ---------------------------------------------
    ladder = doc["quality_ladder"]
    if not isinstance(ladder, dict):
        v.err("quality_ladder no es un objeto")
        return
    check_keys(v, ladder, LADDER_KEYS, set(), "quality_ladder")
    if ladder.get("min") != 0 or ladder.get("max") != 100 or ladder.get("step") != 1:
        v.err("quality_ladder debe ser min=0, max=100, step=1")
    if ladder.get("anchor_step") != 10:
        v.err("quality_ladder.anchor_step debe ser 10")
    if ladder.get("named_tiers") is not False:
        v.err("quality_ladder.named_tiers debe ser false (no hay nombres de grada)")
    if ladder.get("label_format") != "{n} Grade":
        v.err("quality_ladder.label_format debe ser '{n} Grade'")
    if not close(ladder.get("quality_scale"), armour_consts.get("quality_scale", 0.01)):
        v.err("quality_ladder.quality_scale != constants.json#armour.quality_scale")
    if not close(ladder.get("default_quality"), armour_consts.get("default_quality", 1.0)):
        v.err("quality_ladder.default_quality != constants.json#armour.default_quality")
    anchors = ladder.get("anchors")
    if not isinstance(anchors, list) or not anchors:
        v.err("quality_ladder.anchors vacio")
    else:
        expected_levels = list(range(0, 101, 10))
        got_levels = [a.get("level") for a in anchors if isinstance(a, dict)]
        if got_levels != expected_levels:
            v.err(f"quality_ladder.anchors: niveles {got_levels}, esperado {expected_levels}")
        for anchor in anchors:
            if not isinstance(anchor, dict):
                v.err("quality_ladder.anchors trae algo que no es objeto")
                continue
            check_keys(v, anchor, ANCHOR_KEYS, set(), "quality_ladder.anchor")
            level = anchor.get("level")
            if not is_int(level) or not (0 <= level <= 100):
                v.err(f"quality_ladder.anchor: level={level!r} fuera de 0..100")
                continue
            if not close(anchor.get("quality"), level / 100.0):
                v.err(f"quality_ladder.anchor {level}: quality debe ser {level / 100.0}")
            if anchor.get("label") != f"{level} Grade":
                v.err(f"quality_ladder.anchor {level}: label debe ser '{level} Grade'")

    # --- Materiales -------------------------------------------------------
    materials = doc["materials"]
    classes = doc["classes"]
    clothing = doc["clothing_specs"]
    if not isinstance(materials, list) or not materials:
        v.err("materials debe ser una lista no vacia")
        materials = []
    if not isinstance(classes, list) or not classes:
        v.err("classes debe ser una lista no vacia")
        classes = []
    if not isinstance(clothing, list) or not clothing:
        v.err("clothing_specs debe ser una lista no vacia")
        clothing = []

    armors = [a for a in armors if isinstance(a, dict)]
    mat_counts = Counter(a.get("material_type") for a in armors)
    class_counts = Counter(a.get("armour_class") for a in armors)

    mat_ids: dict[str, str] = {}
    class_ids: dict[str, str] = {}
    cloth_ids: dict[str, str] = {}
    for i, entry in enumerate(materials):
        if not isinstance(entry, dict):
            v.err(f"materials[{i}] no es un objeto")
            continue
        where = f"material {entry.get('id', i)!r}"
        check_keys(v, entry, MATERIAL_KEYS, set(), where)
        for field in ("cut", "blunt", "pierce", "stealth", "price"):
            if not is_pair(entry.get(field)):
                v.err(f"{where}: {field} debe ser [A, B] con dos numeros")
            elif entry[field][0] > entry[field][1]:
                v.err(f"{where}: {field} con A > B ({entry[field]})")
        for field in ("cut", "blunt"):
            if is_pair(entry.get(field)):
                check_range(v, entry[field][0], 0.0, 1.0, field + "[0]", where)
                check_range(v, entry[field][1], 0.0, 1.0, field + "[1]", where)
        if is_pair(entry.get("pierce")):
            for j in (0, 1):
                check_range(v, entry["pierce"][j], *PIERCE_RANGE, f"pierce[{j}]", where)
        check_range(v, entry.get("density"), 0.0, 1.0, "density", where)
        for field in ("stealth", "price"):
            if is_pair(entry.get(field)):
                for j in (0, 1):
                    check_range(v, entry[field][j], 0.0, 10.0, f"{field}[{j}]", where)
        if is_int(entry.get("raw")) and entry["raw"] < 0:
            v.err(f"{where}: raw negativo")
        if is_int(entry.get("armors")) and entry["armors"] < 0:
            v.err(f"{where}: armors negativo")
        entry_id = entry.get("id")
        if not isinstance(entry_id, str) or not SLUG_RE.match(entry_id):
            v.err(f"{where}: id {entry_id!r} no es slug")
        elif entry_id in mat_ids:
            v.err(f"{where}: id repetido (tambien en {mat_ids[entry_id]})")
        else:
            mat_ids[entry_id] = where
        if isinstance(entry_id, str) and entry.get("source") in (None, ""):
            v.err(f"{where}: source vacio")

    for i, entry in enumerate(classes):
        if not isinstance(entry, dict):
            v.err(f"classes[{i}] no es un objeto")
            continue
        where = f"clase {entry.get('id', i)!r}"
        check_keys(v, entry, CLASS_KEYS, set(), where)
        for field in ("cut_factor", "blunt_factor"):
            check_range(v, entry.get(field), 0.0, 1.0, field, where)
        for field in ("price", "athletics", "combat_speed", "stealth"):
            if not is_pair(entry.get(field)):
                v.err(f"{where}: {field} debe ser [A, B] con dos numeros")
            elif entry[field][0] > entry[field][1]:
                v.err(f"{where}: {field} con A > B ({entry[field]})")
        if is_pair(entry.get("stealth")):
            for j in (0, 1):
                check_range(v, entry["stealth"][j], 0.0, 1.0, f"stealth[{j}]", where)
        if is_int(entry.get("raw")) and entry["raw"] < 0:
            v.err(f"{where}: raw negativo")
        if is_int(entry.get("armors")) and entry["armors"] < 0:
            v.err(f"{where}: armors negativo")
        entry_id = entry.get("id")
        if not isinstance(entry_id, str) or not SLUG_RE.match(entry_id):
            v.err(f"{where}: id {entry_id!r} no es slug")
        elif entry_id in class_ids:
            v.err(f"{where}: id repetido (tambien en {class_ids[entry_id]})")
        else:
            class_ids[entry_id] = where

    # --- Coherencia con constants.json -----------------------------------
    got_mats = [e.get("id") for e in materials if isinstance(e, dict)]
    if got_mats != list(mat_order):
        v.err(f"materials: ids/orden {got_mats}, esperado {list(mat_order)}")
    got_classes = [e.get("id") for e in classes if isinstance(e, dict)]
    if got_classes != list(class_order):
        v.err(f"classes: ids/orden {got_classes}, esperado {list(class_order)}")
    for i, entry in enumerate(materials):
        if not isinstance(entry, dict) or entry.get("raw") != i:
            v.err(f"materials[{i}]: raw debe ser {i}")
        key = entry.get("id")
        if key not in mat_base:
            continue
        for field in ("cut", "blunt", "pierce"):
            if not is_pair(entry.get(field)) or len(mat_base[key].get(field, [])) != 2:
                v.err(f"material {key!r}: {field} no comparable con constants.json")
                continue
            for j in (0, 1):
                if not close(entry[field][j], mat_base[key][field][j]):
                    v.err(f"material {key!r}: {field}[{j}]={entry[field][j]} != "
                          f"constants.json {mat_base[key][field][j]}")
        if is_int(entry.get("armors")) and entry["armors"] != mat_counts.get(key, 0):
            v.err(f"material {key!r}: armors={entry['armors']} != armors.json "
                  f"{mat_counts.get(key, 0)}")
    for i, entry in enumerate(classes):
        if not isinstance(entry, dict) or entry.get("raw") != i:
            v.err(f"classes[{i}]: raw debe ser {i}")
        key = entry.get("id")
        if key not in class_factors:
            continue
        for field, source in (("cut_factor", "cut"), ("blunt_factor", "blunt")):
            if not close(entry.get(field), class_factors[key].get(source)):
                v.err(f"clase {key!r}: {field}={entry.get(field)} != constants.json "
                      f"{class_factors[key].get(source)}")
        if is_int(entry.get("armors")) and entry["armors"] != class_counts.get(key, 0):
            v.err(f"clase {key!r}: armors={entry['armors']} != armors.json "
                  f"{class_counts.get(key, 0)}")

    # --- level bonus ------------------------------------------------------
    bonus = doc["level_bonus"]
    if not isinstance(bonus, dict):
        v.err("level_bonus no es un objeto")
        bonus = {}
    else:
        check_keys(v, bonus, BONUS_KEYS, set(), "level_bonus")
        levels = [int(a.get("level_bonus", 0)) for a in armors]
        histogram = Counter(levels)
        observed = bonus.get("observed")
        if not isinstance(observed, dict):
            v.err("level_bonus.observed no es un objeto")
        else:
            got = {}
            for key, count in observed.items():
                try:
                    level = int(key)
                except (TypeError, ValueError):
                    v.err(f"level_bonus.observed: clave {key!r} no es entero")
                    continue
                if not is_int(count) or count <= 0:
                    v.err(f"level_bonus.observed[{key!r}] debe ser entero > 0")
                    continue
                got[level] = count
            if got != dict(histogram):
                v.err(f"level_bonus.observed={dict(sorted(got.items()))} != armors.json "
                      f"{dict(sorted(histogram.items()))}")
        if levels:
            if bonus.get("min") != min(levels) or bonus.get("max") != max(levels):
                v.err(f"level_bonus.min/max={bonus.get('min')}/{bonus.get('max')}, "
                      f"esperado {min(levels)}/{max(levels)}")
            median = statistics.median(levels)
            if not close(bonus.get("median"), median):
                v.err(f"level_bonus.median={bonus.get('median')} != {median}")
        nonzero = sorted(
            ({"id": a.get("id"), "name": a.get("name", ""),
              "level_bonus": int(a.get("level_bonus", 0))}
             for a in armors if int(a.get("level_bonus", 0)) != 0),
            key=lambda e: str(e["id"]))
        listed = bonus.get("armors")
        if not isinstance(listed, list):
            v.err("level_bonus.armors no es una lista")
        else:
            for i, entry in enumerate(listed):
                if not isinstance(entry, dict):
                    v.err(f"level_bonus.armors[{i}] no es un objeto")
                    continue
                check_keys(v, entry, BONUS_ARMOR_KEYS, set(), "level_bonus.armors")
                if not is_int(entry.get("level_bonus")):
                    v.err(f"level_bonus.armors[{i}].level_bonus no es entero")
            if listed != nonzero:
                v.err(f"level_bonus.armors ({len(listed)}) no coincide con armors.json "
                      f"({len(nonzero)})")
        if bonus.get("nonzero") != len(nonzero):
            v.err(f"level_bonus.nonzero={bonus.get('nonzero')}, esperado {len(nonzero)}")

    # --- clothing_specs ---------------------------------------------------
    strids: dict[str, str] = {}
    shader_counts = Counter()
    removed = 0
    for i, entry in enumerate(clothing):
        if not isinstance(entry, dict):
            v.err(f"clothing_specs[{i}] no es un objeto")
            continue
        where = f"ropa {entry.get('name', i)!r}"
        check_keys(v, entry, CLOTHING_KEYS, CLOTHING_OPTIONAL, where)
        entry_id = entry.get("id")
        if not isinstance(entry_id, str) or not SLUG_RE.match(entry_id):
            v.err(f"{where}: id {entry_id!r} no es slug")
        elif entry_id in cloth_ids:
            v.err(f"{where}: id repetido (tambien en {cloth_ids[entry_id]})")
        else:
            cloth_ids[entry_id] = where
        strid = entry.get("strid")
        if not isinstance(strid, str) or not strid:
            v.err(f"{where}: strid vacio")
        elif strid in strids:
            v.err(f"{where}: strid {strid!r} repetido (tambien en {strids[strid]})")
        else:
            strids[strid] = where
        if not isinstance(entry.get("name"), str) or not entry.get("name"):
            v.err(f"{where}: name vacio")
        if entry.get("source") not in SOURCES:
            v.err(f"{where}: source={entry.get('source')!r} no esta en {SOURCES}")
        patched = entry.get("patched_by")
        if not isinstance(patched, list):
            v.err(f"{where}: patched_by no es lista")
        else:
            for src in patched:
                if src not in SOURCES:
                    v.err(f"{where}: patched_by trae {src!r}, fuera de {SOURCES}")
                if src == entry.get("source"):
                    v.err(f"{where}: patched_by repite la fuente de origen {src!r}")
        shader = entry.get("shader_type")
        if not is_int(shader):
            v.err(f"{where}: shader_type no es entero")
        else:
            check_range(v, shader, *SHADER_RANGE, "shader_type", where)
            shader_counts[str(shader)] += 1
        check_range(v, entry.get("paint_factor_1"), 0.0, 1.0, "paint_factor_1", where)
        check_range(v, entry.get("paint_factor_2"), 0.0, 1.0, "paint_factor_2", where)
        check_range(v, entry.get("specular_mult"), *SPECULAR_RANGE, "specular_mult", where)
        if not isinstance(entry.get("removed"), bool):
            v.err(f"{where}: removed no es bool")
        elif entry["removed"]:
            removed += 1
        aliases = entry.get("aliases")
        if isinstance(aliases, list):
            if len(set(aliases)) != len(aliases):
                v.err(f"{where}: aliases con repetidos")
            if entry.get("name") in aliases:
                v.err(f"{where}: el nombre canonico aparece en aliases")

    # --- Conteos ----------------------------------------------------------
    for ids in (mat_ids, class_ids, cloth_ids):
        for entry_id, where in sorted(ids.items()):
            if re.search(r"_\d+$", entry_id):
                base = re.sub(r"_\d+$", "", entry_id)
                if base in ids:
                    v.warn(f"{where}: id {entry_id!r} con sufijo de colision (base {base!r})")
    counts = meta.get("counts")
    if not isinstance(counts, dict):
        v.err("meta.counts no es un objeto")
        return
    expected = {
        "clothing_specs": len(clothing),
        "clothing_specs_active": len(clothing) - removed,
        "clothing_specs_removed": removed,
        "armor_materials": len(materials),
        "armor_classes": len(classes),
        "quality_levels": 101,
        "quality_anchors": len(anchors) if isinstance(anchors, list) else 0,
        "level_bonus_values": len(histogram) if bonus else 0,
        "armors_with_level_bonus": len(nonzero) if bonus else 0,
        "armors": len(armors),
        "armor_by_material": {k: v for k, v in mat_counts.items()},
        "armor_by_class": {k: v for k, v in class_counts.items()},
        "clothing_by_shader": dict(shader_counts),
    }
    for key, value in expected.items():
        if counts.get(key) != value:
            v.err(f"meta.counts.{key}={counts.get(key)!r}, esperado {value!r}")
    by_source = counts.get("by_source")
    if not isinstance(by_source, dict):
        v.err("meta.counts.by_source falta")
    else:
        seen = Counter(e.get("source") for e in clothing if isinstance(e, dict))
        for src in SOURCES:
            if by_source.get(src) != seen.get(src, 0):
                v.err(f"meta.counts.by_source[{src!r}]={by_source.get(src)!r}, "
                      f"esperado {seen.get(src, 0)}")
        for src in seen:
            if src not in SOURCES:
                v.err(f"meta.counts.by_source trae {src!r}, fuera de {SOURCES}")


def reject_constant(name: str):
    raise ValueError(f"constante no JSON: {name}")


def load_deps(root: Path, armors_path: Path, constants_path: Path,
              v: Validator) -> tuple[list[dict], dict] | None:
    armors_doc = load_json(armors_path, v, "armors.json")
    consts = load_json(constants_path, v, "constants.json")
    if armors_doc is None or consts is None:
        return None
    armors = armors_doc.get("armors") if isinstance(armors_doc, dict) else None
    if not isinstance(armors, list) or not armors:
        v.err(f"{armors_path} no trae una lista 'armors' no vacia")
        return None
    return armors, consts


def run_self_test(doc: dict, armors: list[dict], consts: dict, root: Path,
                  input_path: Path) -> int:
    """Mutaciones controladas: cada una DEBE producir al menos un error."""
    total = 0
    passed = 0

    def expect_error(name: str, mutate) -> None:
        nonlocal total, passed
        total += 1
        broken = copy.deepcopy(doc)
        mutate(broken)
        v = Validator()
        validate(broken, armors, consts, v)
        ok = bool(v.errors)
        passed += 1 if ok else 0
        first = v.errors[0] if v.errors else "sin errores"
        print(f"  {'OK ' if ok else 'MAL'} {name}: {first}")

    print("== negativos ==")
    expect_error("nivel maximo != 100",
                 lambda d: d["quality_ladder"].__setitem__("max", 120))
    expect_error("ancla con quality incorrecta",
                 lambda d: d["quality_ladder"]["anchors"][3].__setitem__("quality", 0.5))
    expect_error("material fuera de constants.json",
                 lambda d: d["materials"][0]["cut"].__setitem__(1, 0.5))
    expect_error("id de ropa repetido",
                 lambda d: d["clothing_specs"][1].__setitem__(
                     "id", d["clothing_specs"][0]["id"]))
    expect_error("campo desconocido en material",
                 lambda d: d["materials"][0].__setitem__("cut_modd", 1.0))
    expect_error("conteo de ropa desfasado",
                 lambda d: d["meta"]["counts"].__setitem__(
                     "clothing_specs", d["meta"]["counts"]["clothing_specs"] + 1))
    expect_error("histograma de level bonus desfasado",
                 lambda d: d["level_bonus"]["observed"].__setitem__(
                     "0", d["level_bonus"]["observed"]["0"] + 1))
    expect_error("armadura de level bonus alterada",
                 lambda d: d["level_bonus"]["armors"][0].__setitem__(
                     "level_bonus", d["level_bonus"]["armors"][0]["level_bonus"] + 1))
    expect_error("specular fuera de rango",
                 lambda d: d["clothing_specs"][0].__setitem__("specular_mult", 99.0))
    expect_error("NaN en un material",
                 lambda d: d["materials"][0].__setitem__("density", float("nan")))
    expect_error("falta la lista de clases", lambda d: d.pop("classes"))

    total += 1
    missing = root / "game" / "data" / "__no_existe_armor_grades__.json"
    rc = main(["--input", str(missing), "--quiet"])
    ok = rc == 2
    passed += 1 if ok else 0
    print(f"  {'OK ' if ok else 'MAL'} archivo inexistente -> exit {rc} (esperado 2)")

    print(f"\n== NEGATIVOS {'OK' if passed == total else 'MAL'} "
          f"({passed}/{total}) ==  -> {input_path.name}")
    return 0 if passed == total else 1


def main(argv: list[str] | None = None) -> int:
    root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input", type=Path,
                        default=root / "game" / "data" / "armor_grades.json")
    parser.add_argument("--armors", type=Path,
                        default=root / "game" / "data" / "armors.json")
    parser.add_argument("--constants", type=Path,
                        default=root / "game" / "data" / "constants.json")
    parser.add_argument("--self-test", action="store_true",
                        help="prueba 11 mutaciones + archivo inexistente")
    parser.add_argument("--quiet", action="store_true", help="no imprime el resumen")
    args = parser.parse_args(argv)

    if not args.input.exists():
        print(f"ERROR: no existe {args.input}", file=sys.stderr)
        return 2
    text = args.input.read_text(encoding="utf-8")
    try:
        doc = json.loads(text, parse_constant=reject_constant)
    except (ValueError, OSError) as exc:
        print(f"ERROR: {args.input} no es JSON valido: {exc}", file=sys.stderr)
        return 1

    v = Validator()
    deps = load_deps(root, args.armors, args.constants, v)
    if deps is None:
        armors, consts = [], {}
    else:
        armors, consts = deps
        validate(doc, armors, consts, v)

    if args.self_test and not v.errors:
        return run_self_test(doc, armors, consts, root, args.input)

    if not args.quiet and isinstance(doc, dict):
        clothing = doc.get("clothing_specs") or []
        materials = doc.get("materials") or []
        classes = doc.get("classes") or []
        bonus = doc.get("level_bonus") or {}
        print(f"ropa: {len(clothing)} specs | materiales: {len(materials)} | "
              f"clases: {len(classes)}")
        print(f"  level bonus: {bonus.get('observed')} "
              f"({bonus.get('nonzero')} armaduras con bonus != 0)")
        ladder = doc.get("quality_ladder") or {}
        print(f"  escalera: {ladder.get('min')}..{ladder.get('max')} "
              f"({len(ladder.get('anchors') or [])} anclas)")

    for warning in v.warnings:
        print(f"AVISO: {warning}")
    for error in v.errors:
        print(f"ERROR: {error}", file=sys.stderr)

    if v.errors:
        print(f"\n== ARMADURA MAL: {len(v.errors)} error(es), "
              f"{len(v.warnings)} aviso(s) ==", file=sys.stderr)
        return 1
    print(f"\n== ARMADURA OK == ({len(v.warnings)} aviso(s))")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
