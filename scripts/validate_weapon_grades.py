#!/usr/bin/env python3
"""validate_weapon_grades.py - valida game/data/weapon_grades.json.

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido (rechaza NaN / Infinity) y forma de nivel superior.
  * Campos obligatorios, tipos y campos desconocidos (una errata no pasa).
  * `id` unico en todo el fichero y en formato slug; `name` y `strid` no vacios.
  * Rangos: multiplicadores 0..3, escalas 0..10, especular 0..1, mods de skill
    -20..20, `overall_level` 0..100 (con aviso fuera de 1..100), probabilidad 0..100.
  * Coherencia fabricante <-> modelo: cada `weapon_models[].id` existe, el nivel
    coincide con `overall_level` del modelo y `used_by` cuadra en los dos sentidos.
  * Coherencia de tipo: un modelo no puede traer multiplicadores de fabricante
    (van nulos) y un fabricante no puede traer los campos de modelo.
  * `source` / `patched_by` dentro del orden de merge documentado.
  * `weapon_type_ids` contra `game/data/weapons.json` (si existe).
  * `meta.counts` == lo que hay en las listas.

Uso:

    python scripts/validate_weapon_grades.py
    python scripts/validate_weapon_grades.py --input ruta.json --weapons ruta.json

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path

SOURCES = ("base", "rebirth", "Newwworld", "Dialogue")
SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")

MOD_FIELDS = ("cut_mod", "blunt_mod", "price_mod", "weight_mod")
MOD_RANGE = (0.0, 3.0)
SCALE_FIELDS = ("overall_scale", "scale_length", "scale_thickness", "scale_width")
SCALE_RANGE = (0.0, 10.0)
SPECULAR_RANGE = (0.0, 1.0)
SKILL_MOD_RANGE = (-20, 20)
LEVEL_RANGE = (0, 100)
CHANCE_RANGE = (0, 100)

MANUFACTURER_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "kind": ("str", True),
    "strid": ("str", True),
    "cut_mod": ("number", True),
    "blunt_mod": ("number", True),
    "price_mod": ("number", True),
    "weight_mod": ("number", True),
    "min_cut": ("int", True),
    "weapon_models": ("list", True),
    "weapon_type_ids": ("list", True),
    "source": ("str", True),
    "patched_by": ("list", True),
}
MANUFACTURER_OPTIONAL = {"aliases": "list", "weapon_types_unresolved": "list"}

MATERIAL_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "kind": ("str", True),
    "strid": ("str", True),
    "cut_mod": ("null", True),
    "blunt_mod": ("null", True),
    "price_mod": ("null", True),
    "weight_mod": ("null", True),
    "min_cut": ("null", True),
    "craft_list_fixed": ("bool", True),
    "overall_scale": ("number", True),
    "scale_length": ("number", True),
    "scale_thickness": ("number", True),
    "scale_width": ("number", True),
    "specular_mult": ("number", True),
    "attack_mod": ("int", True),
    "defence_mod": ("int", True),
    "overall_level": ("int|null", True),
    "used_by": ("list", True),
    "source": ("str", True),
    "patched_by": ("list", True),
}
MATERIAL_OPTIONAL = {"aliases": "list", "levels_seen": "list"}

MODEL_FIELDS = {
    "strid": ("str", True),
    "id": ("str", True),
    "name": ("str", True),
    "level": ("int", True),
    "chance": ("int", True),
}

REQUIRED_META = ("version", "generated_by", "source", "merge", "counts",
                 "fields", "derived_fields", "missing_fields", "notes")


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


def type_ok(value, kind: str) -> bool:
    if kind == "str":
        return isinstance(value, str)
    if kind == "int":
        return isinstance(value, int) and not isinstance(value, bool)
    if kind == "number":
        return is_number(value)
    if kind == "bool":
        return isinstance(value, bool)
    if kind == "dict":
        return isinstance(value, dict)
    if kind == "list":
        return isinstance(value, list)
    if kind == "null":
        return value is None
    if kind == "int|null":
        return value is None or (isinstance(value, int) and not isinstance(value, bool))
    raise AssertionError(kind)


def check_fields(v: Validator, entry: dict, spec: dict, optional: dict, where: str) -> None:
    label = f"{where} {entry.get('name', entry.get('id', '?'))!r}"
    for field, (kind, required) in spec.items():
        if field not in entry:
            if required:
                v.err(f"{label}: falta el campo obligatorio {field!r}")
            continue
        if not type_ok(entry[field], kind):
            v.err(f"{label}: {field!r} no es {kind} (es {type(entry[field]).__name__})")
    for field in entry:
        if field in spec:
            continue
        if field in optional:
            if not type_ok(entry[field], optional[field]):
                v.err(f"{label}: campo opcional {field!r} no es {optional[field]}")
            continue
        v.err(f"{label}: campo desconocido {field!r}")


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


def load_weapons(path: Path, v: Validator) -> set[str] | None:
    if not path.exists():
        v.warn(f"no existe {path}: no se cruzan los tipos de arma con weapons.json")
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        v.err(f"weapons.json ilegible: {exc}")
        return None
    return {r.get("id") for r in data.get("weapons", []) if isinstance(r, dict)}


def validate(doc: dict, weapons_ids: set[str] | None, v: Validator) -> None:
    for key in ("meta", "manufacturers", "materials"):
        if key not in doc:
            v.err(f"falta la clave de nivel superior {key!r}")
    if v.errors:
        return
    extra = set(doc) - {"meta", "manufacturers", "materials"}
    if extra:
        v.err(f"claves de nivel superior desconocidas: {sorted(extra)}")

    meta = doc["meta"]
    if not isinstance(meta, dict):
        v.err("meta no es un objeto")
        return
    missing = [k for k in REQUIRED_META if k not in meta]
    if missing:
        v.err(f"meta: faltan campos {missing}")
    if meta.get("generated_by") != "scripts/export_weapon_grades.py":
        v.err("meta.generated_by no apunta al exportador esperado")
    merge = meta.get("merge")
    if isinstance(merge, dict):
        if list(merge.get("order", [])) != list(SOURCES):
            v.err(f"meta.merge.order debe ser {list(SOURCES)}")
        if not merge.get("rule"):
            v.err("meta.merge.rule vacio")
        for key in ("manufacturers", "materials"):
            block = merge.get(key)
            if not isinstance(block, dict):
                v.err(f"meta.merge.{key} falta")
                continue
            for src in SOURCES:
                if src not in block.get("patched_by_source", {}):
                    v.err(f"meta.merge.{key}.patched_by_source sin {src!r}")

    manufacturers = doc["manufacturers"]
    materials = doc["materials"]
    if not isinstance(manufacturers, list) or not isinstance(materials, list):
        v.err("manufacturers y materials deben ser listas")
        return
    if not manufacturers:
        v.err("la lista de fabricantes esta vacia")
    if not materials:
        v.err("la lista de materiales/modelos esta vacia")

    finite_walk(v, doc, "weapon_grades")

    # --- Entradas ---------------------------------------------------------
    all_ids: dict[str, str] = {}
    by_strid: dict[str, dict] = {}
    for kind, entries, spec, optional in (
        ("manufacturer", manufacturers, MANUFACTURER_FIELDS, MANUFACTURER_OPTIONAL),
        ("material", materials, MATERIAL_FIELDS, MATERIAL_OPTIONAL),
    ):
        for entry in entries:
            if not isinstance(entry, dict):
                v.err(f"{kind}: entrada que no es objeto: {entry!r}")
                continue
            where = kind
            check_fields(v, entry, spec, optional, where)
            label = f"{kind} {entry.get('name', '?')!r}"
            entry_id = entry.get("id")
            if isinstance(entry_id, str):
                if entry_id in all_ids:
                    v.err(f"{label}: id {entry_id!r} repetido (tambien en {all_ids[entry_id]})")
                all_ids[entry_id] = label
                if not SLUG_RE.match(entry_id):
                    v.err(f"{label}: id {entry_id!r} no es un slug valido")
            name = entry.get("name")
            if name == "":
                v.err(f"{label}: name vacio")
            strid = entry.get("strid")
            if strid == "":
                v.err(f"{label}: strid vacio")
            elif isinstance(strid, str):
                if strid in by_strid:
                    v.err(f"{label}: strid {strid!r} repetido")
                by_strid[strid] = entry
            if entry.get("kind") != kind:
                v.err(f"{label}: kind={entry.get('kind')!r}, esperado {kind!r}")
            source = entry.get("source")
            if source not in SOURCES:
                v.err(f"{label}: source={source!r} no esta en {SOURCES}")
            patched = entry.get("patched_by")
            if isinstance(patched, list):
                for src in patched:
                    if src not in SOURCES:
                        v.err(f"{label}: patched_by trae {src!r}, fuera de {SOURCES}")
                    if src == source:
                        v.err(f"{label}: patched_by repite la fuente de origen {src!r}")
            aliases = entry.get("aliases")
            if isinstance(aliases, list):
                if len(set(aliases)) != len(aliases):
                    v.err(f"{label}: aliases con repetidos")
                if name in aliases:
                    v.err(f"{label}: el nombre canonico aparece en aliases")

    # Sufijos `_2`, `_3`... que el exportador pone para resolver un id repetido.
    for entry_id, label in sorted(all_ids.items()):
        if SLUG_RE.match(entry_id) and re.search(r"_\d+$", entry_id):
            base = re.sub(r"_\d+$", "", entry_id)
            if base in all_ids:
                v.warn(f"{label}: id {entry_id!r} con sufijo de colision (base {base!r})")

    # --- Rangos -----------------------------------------------------------
    for entry in manufacturers:
        if not isinstance(entry, dict):
            continue
        label = f"fabricante {entry.get('name', '?')!r}"
        for field in MOD_FIELDS:
            check_range(v, entry.get(field), *MOD_RANGE, field, label)
        min_cut = entry.get("min_cut")
        if isinstance(min_cut, int) and min_cut < 0:
            v.err(f"{label}: min_cut negativo ({min_cut})")
        models = entry.get("weapon_models")
        if isinstance(models, list):
            if not models:
                v.warn(f"{label}: sin modelos en weapon_models")
            for model in models:
                if not isinstance(model, dict):
                    v.err(f"{label}: weapon_models trae algo que no es objeto")
                    continue
                check_fields(v, model, MODEL_FIELDS, {}, label + " weapon_models")
                check_range(v, model.get("level"), *LEVEL_RANGE, "level", label)
                check_range(v, model.get("chance"), *CHANCE_RANGE, "chance", label)
                level = model.get("level")
                if isinstance(model.get("id"), str) and not SLUG_RE.match(model["id"]):
                    v.err(f"{label}: weapon_models id {model['id']!r} no es slug")
        types = entry.get("weapon_type_ids")
        if isinstance(types, list):
            for tid in types:
                if not isinstance(tid, str):
                    v.err(f"{label}: weapon_type_ids trae algo que no es str")
                elif not SLUG_RE.match(tid):
                    v.err(f"{label}: weapon_type_ids {tid!r} no es slug")
            if weapons_ids is not None:
                for tid in types:
                    if tid not in weapons_ids:
                        v.err(f"{label}: tipo de arma {tid!r} no existe en weapons.json")
        unresolved = entry.get("weapon_types_unresolved")
        if isinstance(unresolved, list) and weapons_ids is not None:
            v.err(f"{label}: refs de tipo sin resolver con weapons.json presente: {unresolved}")

    for entry in materials:
        if not isinstance(entry, dict):
            continue
        label = f"modelo {entry.get('name', '?')!r}"
        for field in SCALE_FIELDS:
            check_range(v, entry.get(field), *SCALE_RANGE, field, label)
        check_range(v, entry.get("specular_mult"), *SPECULAR_RANGE, "specular_mult", label)
        check_range(v, entry.get("attack_mod"), *SKILL_MOD_RANGE, "attack_mod", label)
        check_range(v, entry.get("defence_mod"), *SKILL_MOD_RANGE, "defence_mod", label)
        level = entry.get("overall_level")
        check_range(v, level, *LEVEL_RANGE, "overall_level", label)
        if isinstance(level, int) and level < 1:
            v.warn(f"{label}: overall_level={level} (el esquema declara 1-100)")
        used_by = entry.get("used_by")
        if isinstance(used_by, list):
            for mid in used_by:
                if not isinstance(mid, str):
                    v.err(f"{label}: used_by trae algo que no es str")
                elif not SLUG_RE.match(mid):
                    v.err(f"{label}: used_by {mid!r} no es slug")
            if len(set(used_by)) != len(used_by):
                v.err(f"{label}: used_by con repetidos")
        levels_seen = entry.get("levels_seen")
        if isinstance(levels_seen, list):
            if level is not None:
                v.err(f"{label}: levels_seen definido pero overall_level no es null")
            if len(levels_seen) < 2:
                v.err(f"{label}: levels_seen con menos de 2 niveles distintos")

    # --- Coherencia fabricante <-> modelo ---------------------------------
    manuf_by_id = {e["id"]: e for e in manufacturers if isinstance(e, dict) and "id" in e}
    material_by_id = {e["id"]: e for e in materials if isinstance(e, dict) and "id" in e}
    for entry in manufacturers:
        if not isinstance(entry, dict):
            continue
        label = f"fabricante {entry.get('name', '?')!r}"
        for model in entry.get("weapon_models") or []:
            if not isinstance(model, dict):
                continue
            mid = model.get("id")
            material = material_by_id.get(mid)
            if material is None:
                v.err(f"{label}: modelo {mid!r} no existe en materials ({model.get('strid')})")
                continue
            if model.get("name") != material.get("name"):
                v.err(f"{label}: modelo {mid!r} tiene name distinto al del material")
            if model.get("strid") != material.get("strid"):
                v.err(f"{label}: modelo {mid!r} con strid distinto al del material")
            level = model.get("level")
            if material.get("overall_level") is not None and level != material.get("overall_level"):
                v.err(f"{label}: nivel {level} de {mid!r} != overall_level "
                     f"{material.get('overall_level')}")
            if entry.get("id") not in (material.get("used_by") or []):
                v.err(f"{label}: {mid!r} no lista al fabricante en used_by")
    for entry in materials:
        if not isinstance(entry, dict):
            continue
        label = f"modelo {entry.get('name', '?')!r}"
        for mid in entry.get("used_by") or []:
            manuf = manuf_by_id.get(mid)
            if manuf is None:
                v.err(f"{label}: used_by apunta a {mid!r}, que no es un fabricante")
                continue
            ids = [m.get("id") for m in manuf.get("weapon_models") or [] if isinstance(m, dict)]
            if entry.get("id") not in ids:
                v.err(f"{label}: dice usarlo {mid!r} pero ese fabricante no lo lista")

    # --- Conteos ----------------------------------------------------------
    counts = meta.get("counts")
    if not isinstance(counts, dict):
        v.err("meta.counts no es un objeto")
    else:
        expected = {
            "manufacturers": len(manufacturers),
            "materials": len(materials),
            "total": len(manufacturers) + len(materials),
            "materials_referenced": sum(1 for e in materials if isinstance(e, dict) and e.get("used_by")),
            "materials_without_level": sum(1 for e in materials
                                          if isinstance(e, dict) and e.get("overall_level") is None),
            "manufacturer_models": sum(len(e.get("weapon_models") or [])
                                       for e in manufacturers if isinstance(e, dict)),
        }
        for key, value in expected.items():
            if counts.get(key) != value:
                v.err(f"meta.counts.{key}={counts.get(key)!r}, esperado {value}")
        by_source = counts.get("by_source")
        if isinstance(by_source, dict):
            seen = Counter()
            for e in manufacturers + materials:
                if isinstance(e, dict):
                    seen[e.get("source")] += 1
            for src in SOURCES:
                if by_source.get(src) != seen.get(src, 0):
                    v.err(f"meta.counts.by_source[{src!r}]={by_source.get(src)!r}, "
                         f"esperado {seen.get(src, 0)}")
            for src in seen:
                if src not in SOURCES:
                    v.err(f"meta.counts.by_source trae {src!r}, fuera de {SOURCES}")
        else:
            v.err("meta.counts.by_source falta")


def main(argv: list[str] | None = None) -> int:
    root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input", type=Path, default=root / "game" / "data" / "weapon_grades.json")
    parser.add_argument("--weapons", type=Path, default=root / "game" / "data" / "weapons.json")
    parser.add_argument("--quiet", action="store_true", help="no imprime el resumen")
    args = parser.parse_args(argv)

    if not args.input.exists():
        print(f"ERROR: no existe {args.input}")
        return 2
    text = args.input.read_text(encoding="utf-8")

    def reject_constant(name: str):
        raise ValueError(f"constante no JSON: {name}")

    try:
        doc = json.loads(text, parse_constant=reject_constant)
    except (ValueError, OSError) as exc:
        print(f"ERROR: {args.input} no es JSON valido: {exc}", file=sys.stderr)
        return 1

    v = Validator()
    weapons_ids = load_weapons(args.weapons, v)
    validate(doc, weapons_ids, v)

    if not args.quiet and isinstance(doc, dict):
        manufacturers = doc.get("manufacturers") or []
        materials = doc.get("materials") or []
        print(f"fabricantes: {len(manufacturers)} | modelos/materiales: {len(materials)}")
        if materials:
            levels = Counter("con nivel" if e.get("overall_level") is not None else "sin nivel"
                             for e in materials if isinstance(e, dict))
            print("  niveles:", ", ".join(f"{k}={n}" for k, n in sorted(levels.items())))
        if manufacturers:
            types = sum(len(e.get("weapon_type_ids") or []) for e in manufacturers)
            models = sum(len(e.get("weapon_models") or []) for e in manufacturers)
            print(f"  refs de modelo: {models} | refs de tipo de arma: {types}")

    for warning in v.warnings:
        print(f"AVISO: {warning}")
    for error in v.errors:
        print(f"ERROR: {error}", file=sys.stderr)

    if v.errors:
        print(f"\n== GRADAS MAL: {len(v.errors)} error(es), {len(v.warnings)} aviso(s) ==",
              file=sys.stderr)
        return 1
    print(f"\n== GRADAS OK == ({len(v.warnings)} aviso(s))")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
