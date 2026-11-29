#!/usr/bin/env python3
"""validate_equipment.py - valida game/data/weapons.json y game/data/armors.json.

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido y forma de nivel superior (`meta` + lista).
  * Campos obligatorios, tipos y rangos.
  * `id` unico y en formato slug, `name` unico.
  * Ningun valor no finito (NaN, Infinity, 1e400...).
  * Coherencia interna: `coverage_groups` vs `coverage`, `kind` vs cobertura,
    `playable` vs `category`, `strength_required` = 2 x `weight_kg`.
  * Si existe `game/data/combat.json`, que cada categoria jugable tenga tecnicas.

Uso:

    python scripts/validate_equipment.py
    python scripts/validate_equipment.py --weapons ruta.json --armors ruta.json

Sale con 0 si todo esta bien y con 1 si hay errores (2 si falta un archivo o no
se puede leer).
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path

SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")
ATTACK_RE = re.compile(r"^attack_[0-9]+$")

PLAYABLE_CATEGORIES = {"katanas", "sabre", "blunt", "heavy", "hackers", "unarmed", "polearm"}
ARMOUR_SLOTS = {"head", "body", "legs", "shirt", "feet"}
ARMOUR_CLASSES = {"cloth", "light", "medium", "heavy"}
MATERIAL_TYPES = {"cloth", "leather", "chain", "plate"}
# Parte del cuerpo -> grupo del resumen
GROUP_OF = {
    "head": "head",
    "chest": "chest",
    "stomach": "stomach",
    "left_arm": "arms",
    "right_arm": "arms",
    "left_leg": "legs",
    "right_leg": "legs",
    "left_foreleg": "forelegs",
    "right_foreleg": "forelegs",
}
GROUPS = ("head", "chest", "stomach", "arms", "legs", "forelegs")

STRENGTH_PER_KG = 2.0

# campo -> (tipo, requerido)
WEAPON_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "category": ("str", True),
    "skill_category": ("int", True),
    "playable": ("bool", True),
    "damage": ("dict", True),
    "reach": ("int", True),
    "weight_kg": ("number", True),
    "strength_required": ("number", True),
    "value": ("int", True),
    "attack_mod": ("int", True),
    "defence_mod": ("int", True),
    "indoors_mod": ("int", True),
    "armour_penetration": ("number", True),
    "bleed_mult": ("number", True),
    "min_cut_mult": ("number", True),
    "can_block": ("bool", True),
    "material": ("int", True),
    "material_cost": ("int", True),
}

ARMOR_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "kind": ("str", True),
    "slot": ("str", True),
    "slot_raw": ("int", True),
    "coverage": ("dict", True),
    "coverage_groups": ("dict", True),
    "cut_def_bonus": ("number", True),
    "blunt_def_bonus": ("number", True),
    "pierce_def_mult": ("number", True),
    "hardness": ("number", True),
    "armour_class": ("str", True),
    "class_raw": ("int", True),
    "class_label": ("str", True),
    "material_type": ("str", True),
    "material_raw": ("int", True),
    "level_bonus": ("int", True),
    "weight_kg": ("number", True),
    "value": ("int", True),
    "relative_price_mult": ("number", True),
    "cut_into_stun": ("number", True),
    "athletics_mult": ("number", True),
    "combat_speed_mult": ("number", True),
    "stealth_mult": ("number", True),
    "combat_skill_bonus": ("int", True),
    "is_locked": ("bool", True),
    "lock_level": ("int", True),
    "races": ("list", True),
    "stigma": ("int", True),
}

DAMAGE_FIELDS = ("cut", "blunt", "pierce")


class Report:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def error(self, where: str, msg: str) -> None:
        self.errors.append(f"{where}: {msg}")

    def warn(self, where: str, msg: str) -> None:
        self.warnings.append(f"{where}: {msg}")


def reject_constant(token: str):
    raise ValueError(f"constante no valida en JSON: {token}")


def load_json(path: Path, report: Report, label: str) -> dict | None:
    if not path.exists():
        report.error(label, f"no existe el archivo {path}")
        return None
    try:
        with path.open(encoding="utf-8") as fh:
            return json.load(fh, parse_constant=reject_constant)
    except (OSError, ValueError) as exc:
        report.error(label, f"JSON ilegible ({path}): {exc}")
        return None


def finite_values(value, path: str, report: Report, where: str) -> None:
    """Recorre el arbol y delata NaN/Infinity (json acepta 1e400 como inf)."""
    if isinstance(value, float) and not math.isfinite(value):
        report.error(where, f"{path} no es finito: {value!r}")
    elif isinstance(value, dict):
        for k, v in value.items():
            finite_values(v, f"{path}.{k}", report, where)
    elif isinstance(value, list):
        for i, v in enumerate(value):
            finite_values(v, f"{path}[{i}]", report, where)


def check_type(value, kind: str) -> bool:
    if kind == "str":
        return isinstance(value, str)
    if kind == "int":
        return isinstance(value, int) and not isinstance(value, bool)
    if kind == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if kind == "bool":
        return isinstance(value, bool)
    if kind == "dict":
        return isinstance(value, dict)
    if kind == "list":
        return isinstance(value, list)
    raise AssertionError(f"tipo de esquema desconocido: {kind}")


def check_fields(entry: dict, schema: dict, where: str, report: Report) -> bool:
    """Comprueba presencia y tipo; devuelve False si algo estructural falla."""
    ok = True
    for field, (kind, required) in schema.items():
        if field not in entry:
            if required:
                report.error(where, f"falta el campo obligatorio '{field}'")
                ok = False
            continue
        if not check_type(entry[field], kind):
            report.error(where, f"'{field}' deberia ser {kind}, es {type(entry[field]).__name__}")
            ok = False
    return ok


def check_armour_coverage(entry: dict, where: str, report: Report) -> None:
    cov = entry["coverage"]
    groups = entry["coverage_groups"]
    expected = dict.fromkeys(GROUPS, 0)
    for part, pct in cov.items():
        if part not in GROUP_OF:
            report.error(where, f"parte del cuerpo desconocida en coverage: '{part}'")
            continue
        if not isinstance(pct, int) or isinstance(pct, bool):
            report.error(where, f"coverage['{part}'] deberia ser entero, es {pct!r}")
            continue
        if not 0 <= pct <= 100:
            report.error(where, f"coverage['{part}']={pct} fuera de 0..100")
        g = GROUP_OF[part]
        expected[g] = max(expected[g], pct)

    missing = [g for g in GROUPS if g not in groups]
    if missing:
        report.error(where, f"coverage_groups sin las claves {missing}")
    for g in GROUPS:
        if g in groups and groups[g] != expected[g]:
            report.error(where, f"coverage_groups['{g}']={groups[g]!r} no coincide con coverage ({expected[g]})")

    kind = entry["kind"]
    if kind not in ("armour", "clothing"):
        report.error(where, f"kind invalido: {kind!r}")
    elif kind == "clothing" and cov:
        report.error(where, "kind='clothing' pero coverage no esta vacio")
    elif kind == "armour" and not cov:
        report.error(where, "kind='armour' pero coverage esta vacio")

    if entry["slot"] not in ARMOUR_SLOTS:
        report.error(where, f"slot desconocido: {entry['slot']!r}")
    if entry["armour_class"] not in ARMOUR_CLASSES:
        report.error(where, f"armour_class desconocida: {entry['armour_class']!r}")
    if entry["material_type"] not in MATERIAL_TYPES:
        report.error(where, f"material_type desconocido: {entry['material_type']!r}")
    if entry["weight_kg"] < 0:
        report.error(where, f"weight_kg negativo: {entry['weight_kg']}")
    if entry["value"] < 0:
        report.error(where, f"value negativo: {entry['value']}")
    for f in ("cut_def_bonus", "blunt_def_bonus"):
        # El FCS lo declara 0-1 ("additional"), pero los mods meten negativos
        # como penalizacion (p. ej. -0.1 en 'Blackened Chainmail Tagelmust').
        if not -1.0 <= entry[f] <= 1.0:
            report.error(where, f"{f}={entry[f]} fuera de -1..1")
    if not 0.0 <= entry["cut_into_stun"] <= 1.0:
        report.error(where, f"cut_into_stun={entry['cut_into_stun']} fuera de 0..1")


def check_weapon(entry: dict, where: str, report: Report) -> None:
    dmg = entry["damage"]
    # Las armas de verdad rondan 0.5-1.5; los ataques de animales llegan a 4.0
    # (p. ej. 'dog type weapon', cut=4), por eso el techo depende de playable.
    ceiling = 3.0 if entry.get("playable") else 10.0
    for key in DAMAGE_FIELDS:
        if key not in dmg:
            report.error(where, f"damage sin la clave '{key}'")
            continue
        if not check_type(dmg[key], "number"):
            report.error(where, f"damage['{key}'] no es numerico")
        elif not -1.0 <= dmg[key] <= ceiling:
            report.error(where, f"damage['{key}']={dmg[key]} fuera de -1..{ceiling}")

    cat = entry["category"]
    known = (cat in PLAYABLE_CATEGORIES or ATTACK_RE.match(cat) is not None
             or cat.startswith("unknown_"))
    if not known:
        report.error(where, f"category desconocida: {cat!r}")
    if not isinstance(entry["playable"], bool):
        report.error(where, "playable deberia ser booleano")
    elif entry["playable"] != (cat in PLAYABLE_CATEGORIES):
        report.error(where, f"playable={entry['playable']} no cuadra con category={cat!r}")
    if entry["reach"] <= 0:
        report.error(where, f"reach debe ser > 0, es {entry['reach']}")
    if entry["weight_kg"] < 0:
        report.error(where, f"weight_kg negativo: {entry['weight_kg']}")
    if entry["value"] < 0:
        report.error(where, f"value negativo: {entry['value']}")
    if entry["can_block"] and not entry["playable"]:
        report.warn(where, "record no jugable marcado can_block=True")
    if entry["playable"] and not entry["can_block"]:
        report.warn(where, "record jugable marcado can_block=False")
    expected = round(entry["weight_kg"] * STRENGTH_PER_KG, 3)
    if abs(entry["strength_required"] - expected) > 1e-6:
        report.error(where,
                     f"strength_required={entry['strength_required']} no es {STRENGTH_PER_KG} "
                     f"x weight_kg={expected}")


def check_entries(entries, schema: dict, label: str, report: Report,
                  extra=None) -> list[dict]:
    if not isinstance(entries, list):
        report.error(label, "la lista de registros no es una lista")
        return []
    seen_ids: dict[str, int] = {}
    seen_names: dict[str, int] = {}
    for i, entry in enumerate(entries):
        where = f"{label}[{i}]"
        if not isinstance(entry, dict):
            report.error(where, f"no es un objeto: {type(entry).__name__}")
            continue
        where = f"{label}[{i}] '{entry.get('name', '?')}'"
        structural_ok = check_fields(entry, schema, where, report)
        if isinstance(entry.get("id"), str):
            if not SLUG_RE.match(entry["id"]):
                report.error(where, f"id no es slug ASCII: {entry['id']!r}")
            seen_ids[entry["id"]] = seen_ids.get(entry["id"], 0) + 1
        if isinstance(entry.get("name"), str):
            if not entry["name"].strip():
                report.error(where, "name vacio")
            seen_names[entry["name"]] = seen_names.get(entry["name"], 0) + 1
        finite_values(entry, "registro", report, where)
        if extra and structural_ok:
            extra(entry, where, report)

    for col, seen, fatal in (("id", seen_ids, True), ("name", seen_names, False)):
        dupes = sorted(k for k, v in seen.items() if v > 1)
        if dupes:
            # `id` duplicado es un fallo; `name` repetido solo avisa: los mods
            # traen registros distintos con el mismo nombre visible.
            (report.error if fatal else report.warn)(label, f"{col} duplicado(s): {dupes}")
    return entries


def check_combat_link(weapons: list[dict], combat_path: Path, report: Report) -> int:
    """Cada categoria jugable debe tener tecnicas en combat.json."""
    if not combat_path.exists():
        report.warn("combat.json", f"no existe {combat_path}; se omite el cruce de categorias")
        return 0
    doc = load_json(combat_path, report, "combat.json")
    if doc is None:
        return 0
    techs = doc if isinstance(doc, list) else doc.get("techniques", [])
    if not isinstance(techs, list):
        report.error("combat.json", "no contiene una lista de tecnicas")
        return 0
    known = set()
    for t in techs:
        if isinstance(t, dict):
            known.update(w for w in t.get("weapons", []) if isinstance(w, str))
    used = sorted({w["category"] for w in weapons
                   if w.get("playable") and isinstance(w.get("category"), str)})
    for cat in used:
        if cat not in known:
            report.error("weapons.json", f"la categoria '{cat}' no tiene tecnicas en combat.json")
    return len(techs)


def summarise(weapons: list[dict], armors: list[dict]) -> None:
    wcat = Counter(w.get("category") for w in weapons)
    print(f"armas: {len(weapons)}  (jugables: {sum(1 for w in weapons if w.get('playable'))})")
    for cat, n in sorted(wcat.items()):
        print(f"   {cat:<16} {n}")
    kinds = Counter(a.get("kind") for a in armors)
    slots = Counter(a.get("slot") for a in armors)
    print(f"armaduras: {len(armors)}  ("
          + ", ".join(f"{k}={v}" for k, v in sorted(kinds.items())) + ")")
    for slot, n in sorted(slots.items()):
        print(f"   {slot:<16} {n}")
    classes = Counter(a.get("armour_class") for a in armors)
    print("   clase:", ", ".join(f"{k}={v}" for k, v in sorted(classes.items())))


def main(argv: list[str] | None = None) -> int:
    root = Path(__file__).resolve().parent.parent
    ap = argparse.ArgumentParser(description="Valida los JSON de equipo (M1).")
    ap.add_argument("--weapons", default=str(root / "game" / "data" / "weapons.json"))
    ap.add_argument("--armors", default=str(root / "game" / "data" / "armors.json"))
    ap.add_argument("--combat", default=str(root / "game" / "data" / "combat.json"))
    args = ap.parse_args(argv)

    report = Report()
    weapons_doc = load_json(Path(args.weapons), report, "weapons.json")
    armors_doc = load_json(Path(args.armors), report, "armors.json")
    if weapons_doc is None or armors_doc is None:
        for e in report.errors:
            print("ERROR", e)
        print("== EQUIPO FALLA ==")
        return 2

    weapons: list[dict] = []
    armors: list[dict] = []

    for doc, key, label in ((weapons_doc, "weapons", "weapons.json"),
                            (armors_doc, "armors", "armors.json")):
        if not isinstance(doc, dict):
            report.error(label, "el JSON de nivel superior deberia ser un objeto")
            continue
        meta = doc.get("meta")
        if not isinstance(meta, dict):
            report.error(label, "falta el objeto 'meta'")
        entries = doc.get(key)
        if not isinstance(entries, list):
            report.error(label, f"falta la lista '{key}'")
            continue
        if isinstance(meta, dict):
            counts = meta.get("counts")
            if not isinstance(counts, dict) or counts.get("total") != len(entries):
                report.error(label, f"meta.counts.total no cuadra con {len(entries)} registros")
            for field in ("version", "generated_by", "source"):
                if field not in meta:
                    report.error(label, f"meta sin '{field}'")
        if key == "weapons":
            weapons = check_entries(entries, WEAPON_FIELDS, label, report, check_weapon)
        else:
            armors = check_entries(entries, ARMOR_FIELDS, label, report, check_armour_coverage)

    techs = check_combat_link(weapons, Path(args.combat), report)

    summarise(weapons, armors)
    if techs:
        print(f"   cruce con combat.json OK ({techs} tecnicas)")

    for w in report.warnings:
        print("AVISO", w)
    for e in report.errors:
        print("ERROR", e)

    if report.errors:
        print(f"== EQUIPO FALLA ({len(report.errors)} errores) ==")
        return 1
    print("== EQUIPO OK ==")
    return 0


if __name__ == "__main__":
    sys.exit(main())
