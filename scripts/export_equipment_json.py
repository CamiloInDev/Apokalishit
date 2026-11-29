#!/usr/bin/env python3
"""export_equipment_json.py - armas y armaduras de Kenshi -> JSON para Godot.

Fusiona **base + mods campo a campo** (los `.mod` guardan solo los campos
cambiados: un campo vacio NO sobrescribe) y escribe:

    game/data/weapons.json
    game/data/armors.json

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    weapons.csv                  typecode 2  = WEAPON                  (base)
    type_3.csv                   typecode 3  = ARMOUR/CLOTHING         (base)
    type_16.csv                  typecode 16 = LOCATIONAL_DAMAGE       (partes del cuerpo)
    type_7.csv                   typecode 7  = RACE
    mods/<mod>/<mismo fichero>   idem, solo los campos que el mod cambia

Ojo: `armour.csv` NO es ropa: es typecode 62 (BUILDING). El equipo de cuerpo
vive en `type_3.csv`. Ver `docs/m1-equipo.md`.

Orden de merge: base, rebirth, Newwworld, Dialogue (ver docs/m1-equipo.md §3;
`mods.cfg` del juego no lista estos tres mods, asi que no sirve de orden).

Los JSON son objetos con `meta` (procedencia, merge, conteos) y la lista
(`weapons` / `armors`). Los flotantes se redondean a 3 decimales para limpiar el
ruido de float32 (1.100000023841858 -> 1.1).
"""
from __future__ import annotations

import csv
import json
import unicodedata
from collections import Counter, OrderedDict
from pathlib import Path

# Orden de carga de los volcados: base primero, luego los mods. Si dos mods
# tocan el mismo campo del mismo registro, gana el ultimo de esta lista (hoy
# solo pasa en 7 armaduras, ver `meta.merge`).
SOURCES = ("base", "rebirth", "Newwworld", "Dialogue")

# Que fichero de cada fuente se usa para cada cosa.
FILE_OF = {
    "weapons": "weapons.csv",       # typecode 2
    "armour": "type_3.csv",         # typecode 3
    "parts": "type_16.csv",         # typecode 16 (LOCATIONAL_DAMAGE)
    "races": "type_7.csv",          # typecode 7 (RACE)
}

# --- Enums del FCS (nombre inferido; ver docs/m1-equipo.md) -----------------
# `long.skill category` = WeaponCategory. 0-5 y 8 confirmados por los registros
# y porque encajan 1:1 con las categorias que consume combat.json; 9+ son los
# juegos de ataque de animales/robots (se emiten como `attack_<n>`).
WEAPON_CATEGORY = {
    0: "katanas",
    1: "sabre",
    2: "blunt",
    3: "heavy",
    4: "hackers",
    5: "unarmed",
    8: "polearm",
}
PLAYABLE_CATEGORIES = {"katanas", "sabre", "blunt", "heavy", "hackers", "unarmed", "polearm"}

# `long.slot` de ARMOUR = AttachSlot (capa/sitio donde se lleva).
ARMOUR_SLOT = {3: "head", 5: "body", 6: "legs", 8: "shirt", 9: "feet"}

# `long.class` = ArmourClass (clase de peso; genera las stats junto al material).
ARMOUR_CLASS = {0: "cloth", 1: "light", 2: "medium", 3: "heavy"}

# `long.material type` = MaterialType.
MATERIAL_TYPE = {0: "cloth", 1: "leather", 2: "chain", 3: "plate"}

# Nombre del registro LOCATIONAL_DAMAGE -> clave de `coverage`.
BODY_PART = {
    "Head": "head",
    "Chest": "chest",
    "Stomach": "stomach",
    "Left Arm": "left_arm",
    "Right Arm": "right_arm",
    "Left Leg": "left_leg",
    "Right Leg": "right_leg",
    "Left Foreleg": "left_foreleg",
    "Right Foreleg": "right_foreleg",
}

# Peso -> requisito de fuerza. NO es un campo del volcado: lo deriva el motor.
# 2 kg de fuerza por kg de arma es la regla comunitaria y encaja con las
# constantes `long.weight strength diff 1x` = 20 y `float.weight strength diff max`
# = 1.0 de `type_27.csv`, pero NO esta verificada en el binario (ver docs).
STRENGTH_PER_KG = 2.0

ROUND = 3


def slug(text: str) -> str:
    """'Halfpants [sneaky chain]' -> 'halfpants_sneaky_chain' (ASCI, estable)."""
    norm = unicodedata.normalize("NFKD", text)
    norm = "".join(c for c in norm if not unicodedata.combining(c))
    out = []
    for c in norm.lower():
        out.append(c if c.isalnum() and c.isascii() else "_")
    return "_".join(p for p in "".join(out).split("_") if p)


def read_csv(path: Path) -> list[dict]:
    with path.open(encoding="utf-8", errors="replace", newline="") as fh:
        return list(csv.DictReader(fh))


def num(row: dict, key: str, default: float = 0.0) -> float:
    raw = row.get(key, "")
    if raw is None or raw == "":
        return default
    try:
        return round(float(raw), ROUND)
    except ValueError:
        return default


def integer(row: dict, key: str, default: int = 0) -> int:
    raw = row.get(key, "")
    if raw is None or raw == "":
        return default
    try:
        return int(float(raw))
    except ValueError:
        return default


def parse_refs(raw: str) -> list[tuple[str, list[int]]]:
    """'32-gamedata.quack|70|100|0;28-gamedata.quack|100|100|0' -> [(id, [70,100,0]), ...]"""
    refs = []
    for chunk in (raw or "").split(";"):
        chunk = chunk.strip()
        if not chunk:
            continue
        parts = chunk.split("|")
        strid = parts[0].strip()
        vals = []
        for v in parts[1:]:
            try:
                vals.append(int(float(v)))
            except ValueError:
                vals.append(0)
        refs.append((strid, vals))
    return refs


# --- Merge base + mods ------------------------------------------------------
def source_paths(dumps: Path, kind: str) -> list[tuple[str, Path]]:
    """[(fuente, ruta)] de las que existan, en orden de carga."""
    out = []
    for src in SOURCES:
        rel = FILE_OF[kind]
        path = dumps / rel if src == "base" else dumps / "mods" / src / rel
        if path.exists():
            out.append((src, path))
    return out


def merge_sources(dumps: Path, kind: str, warnings: list[str]):
    """Fusiona los CSV de `kind` por `strid`, campo a campo.

    Devuelve (registros, origen, parcheados, descartados). `origen[strid]` es la
    primera fuente que introdujo el registro; `parcheados[strid]` las fuentes
    posteriores que cambiaron algun campo. Un campo vacio no sobrescribe.
    """
    recs: "OrderedDict[str, dict]" = OrderedDict()
    origin: dict[str, str] = {}
    patched: dict[str, list[str]] = {}
    skipped = {"no_strid": 0, "no_name": 0}

    for src, path in source_paths(dumps, kind):
        for row in read_csv(path):
            strid = (row.get("strid") or "").strip()
            if not strid:
                skipped["no_strid"] += 1
                continue
            if strid not in recs:
                if not (row.get("name") or "").strip():
                    skipped["no_name"] += 1
                    continue
                recs[strid] = {k: v for k, v in row.items() if k is not None}
                recs[strid]["strid"] = strid
                origin[strid] = src
                continue
            changed = False
            for key, value in row.items():
                if key is None or value is None or value == "":
                    continue
                recs[strid][key] = value
                changed = True
            if changed:
                patched.setdefault(strid, []).append(src)

    if skipped["no_strid"] or skipped["no_name"]:
        warnings.append(
            f"{kind}: descartados {skipped['no_strid']} registros sin strid y "
            f"{skipped['no_name']} sin nombre (no se pueden fusionar ni nombrar)"
        )
    return recs, origin, patched, skipped


def merged_lookup(dumps: Path, kind: str, key: str, warnings: list[str]) -> dict[str, str]:
    """strid -> valor de `key` usando los registros fusionados de `kind`."""
    recs, _, _, _ = merge_sources(dumps, kind, warnings)
    return {strid: (row.get(key) or "").strip() for strid, row in recs.items()}


def build_body_parts(dumps: Path, warnings: list[str]) -> dict[str, str]:
    """strid de LOCATIONAL_DAMAGE -> clave de cobertura."""
    names = merged_lookup(dumps, "parts", "name", warnings)
    table = {}
    for strid, name in names.items():
        key = BODY_PART.get(name)
        if key:
            table[strid] = key
        else:
            warnings.append(f"parte del cuerpo sin mapear: {name!r} ({strid})")
    return table


def build_races(dumps: Path, warnings: list[str]) -> dict[str, str]:
    """strid de RACE -> nombre ('17-gamedata.quack' -> 'Human')."""
    return merged_lookup(dumps, "races", "name", warnings)


# --- Registros -> entradas del JSON ----------------------------------------
def coverage_of(raw: str, parts: dict[str, str], name: str,
                warnings: list[str]) -> dict[str, int]:
    cov = {}
    for strid, vals in parse_refs(raw):
        key = parts.get(strid)
        if key is None:
            warnings.append(f"{name}: cobertura apunta a {strid} (no es una parte conocida)")
            continue
        cov[key] = vals[0] if vals else 0
    return dict(sorted(cov.items()))


def coverage_groups(cov: dict[str, int]) -> dict[str, int]:
    """Resumen por zona: brazos y piernas toman el maximo de cada lado."""
    return {
        "head": cov.get("head", 0),
        "chest": cov.get("chest", 0),
        "stomach": cov.get("stomach", 0),
        "arms": max(cov.get("left_arm", 0), cov.get("right_arm", 0)),
        "legs": max(cov.get("left_leg", 0), cov.get("right_leg", 0)),
        "forelegs": max(cov.get("left_foreleg", 0), cov.get("right_foreleg", 0)),
    }


def weapon_category(skill: int, name: str, warnings: list[str]) -> str:
    cat = WEAPON_CATEGORY.get(skill)
    if cat:
        return cat
    # 9+ = juegos de ataque de animales/robots: no hay enum documentado, se
    # emite el numero crudo en vez de inventar un nombre.
    if skill >= 9:
        return f"attack_{skill}"
    warnings.append(f"arma {name!r}: long.skill category={skill} sin mapear")
    return f"unknown_{skill}"


def weapon_entry(row: dict, warnings: list[str]) -> dict:
    name = (row.get("name") or "").strip()
    skill = integer(row, "long.skill category")
    category = weapon_category(skill, name, warnings)
    weight = num(row, "float.weight kg")
    return {
        "id": slug(name),
        "name": name,
        "strid": row["strid"],
        "category": category,
        "skill_category": skill,
        "playable": category in PLAYABLE_CATEGORIES,
        "damage": {
            "cut": num(row, "float.cut damage multiplier"),
            "blunt": num(row, "float.blunt damage multiplier"),
            "pierce": num(row, "float.pierce damage multiplier"),
        },
        "reach": integer(row, "long.length"),
        "weight_kg": weight,
        # Derivado, no viene en el volcado (ver docstring y docs/m1-equipo.md).
        "strength_required": round(weight * STRENGTH_PER_KG, ROUND),
        "value": integer(row, "long.value"),
        "attack_mod": integer(row, "long.attack mod"),
        "defence_mod": integer(row, "long.defence mod"),
        "indoors_mod": integer(row, "long.indoors mod"),
        "armour_penetration": num(row, "float.armour penetration"),
        "bleed_mult": num(row, "float.bleed mult", 1.0),
        "min_cut_mult": num(row, "float.min cut damage mult", 1.0),
        "can_block": row.get("bool.can block") == "1",
        "material": integer(row, "long.material"),
        "material_cost": integer(row, "long.material cost"),
    }


def armour_entry(row: dict, parts: dict[str, str], races_by_id: dict[str, str],
                 warnings: list[str]) -> dict:
    name = (row.get("name") or "").strip()
    cov = coverage_of(row.get("ref.part coverage", ""), parts, name, warnings)
    slot_raw = integer(row, "long.slot")
    slot = ARMOUR_SLOT.get(slot_raw)
    if slot is None:
        slot = f"slot_{slot_raw}"
        warnings.append(f"armadura {name!r}: long.slot={slot_raw} sin mapear")
    cls = integer(row, "long.class")
    mat = integer(row, "long.material type")
    races = []
    for strid, _ in parse_refs(row.get("ref.races", "")):
        race = races_by_id.get(strid)
        if race is None:
            warnings.append(f"armadura {name!r}: raza {strid} sin resolver")
            race = strid
        races.append(race)
    return {
        "id": slug(name),
        "name": name,
        "strid": row["strid"],
        "kind": "armour" if cov else "clothing",
        "slot": slot,
        "slot_raw": slot_raw,
        "coverage": cov,
        "coverage_groups": coverage_groups(cov),
        # Solo el bonus declarado: la resistencia real la genera el motor
        # a partir de clase x material (ver docs/m1-equipo.md).
        "cut_def_bonus": num(row, "float.cut def bonus"),
        "blunt_def_bonus": num(row, "float.blunt def bonus"),
        "pierce_def_mult": num(row, "float.pierce def mult", 1.0),
        "hardness": num(row, "float.hardness"),
        "armour_class": ARMOUR_CLASS.get(cls, f"unknown_{cls}"),
        "class_raw": cls,
        "class_label": (row.get("string.class name") or "").strip(),
        "material_type": MATERIAL_TYPE.get(mat, f"unknown_{mat}"),
        "material_raw": mat,
        "level_bonus": integer(row, "long.level bonus"),
        "weight_kg": num(row, "float.weight kg"),
        "value": integer(row, "long.value"),
        "relative_price_mult": num(row, "float.relative price mult", 1.0),
        "cut_into_stun": num(row, "float.cut into stun"),
        "athletics_mult": num(row, "float.athletics mult", 1.0),
        "combat_speed_mult": num(row, "float.combat speed mult", 1.0),
        "stealth_mult": num(row, "float.stealth mult", 1.0),
        "combat_skill_bonus": integer(row, "long.combat skill bonus"),
        "is_locked": row.get("bool.is locked") == "1",
        "lock_level": integer(row, "long.lock level"),
        "races": races,
        "stigma": integer(row, "long.stigma"),
    }


def patched_by_source(patched: dict[str, list[str]]) -> dict[str, int]:
    """Cuantos registros parcheo cada mod (un registro puede contar en dos)."""
    counter: Counter = Counter()
    for sources in patched.values():
        for src in sources:
            counter[src] += 1
    return {src: counter.get(src, 0) for src in SOURCES}


def unique_ids(entries: list[dict], warnings: list[str], label: str) -> None:
    """Resuelve ids repetidos de forma determinista (por strid) en el sitio."""
    by_slug: dict[str, list[dict]] = {}
    for e in entries:
        by_slug.setdefault(e["id"], []).append(e)
    taken = set(by_slug)
    for base_slug, group in by_slug.items():
        if len(group) == 1:
            continue
        group.sort(key=lambda e: e["strid"])
        for i, e in enumerate(group[1:], start=2):
            new = f"{base_slug}_{i}"
            while new in taken:
                i += 1
                new = f"{base_slug}_{i}"
            taken.add(new)
            warnings.append(
                f"{label}: nombre repetido {e['name']!r} ({e['strid']}) -> id {new!r}"
            )
            e["id"] = new


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=1, ensure_ascii=False)
    path.write_text(text + "\n", encoding="utf-8")


def build_block(dumps: Path, kind: str, warnings: list[str]):
    """Merge + entradas de las dos listas; devuelve todo lo que va a `meta`."""
    recs, origin, patched, skipped = merge_sources(dumps, kind, warnings)
    return recs, origin, patched, skipped


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    dumps = root / "re" / "kenshi" / "dumps"
    out = root / "game" / "data"

    for need in ("weapons.csv", "type_3.csv", "type_16.csv", "type_7.csv"):
        if not (dumps / need).exists():
            print(f"ERROR: falta {dumps / need}")
            print("       los volcados no van en git; ver docs/kenshi-datos.md")
            return 2

    warnings: list[str] = []
    parts = build_body_parts(dumps, warnings)
    races_by_id = build_races(dumps, warnings)

    wrecs, worigin, wpatched, wskipped = merge_sources(dumps, "weapons", warnings)
    arecs, aorigin, apatched, askipped = merge_sources(dumps, "armour", warnings)

    weapons = [weapon_entry(r, warnings) for r in wrecs.values()]
    armors = [armour_entry(r, parts, races_by_id, warnings) for r in arecs.values()]

    unique_ids(weapons, warnings, "weapons.json")
    unique_ids(armors, warnings, "armors.json")

    weapons.sort(key=lambda r: r["id"])
    armors.sort(key=lambda r: r["id"])

    by_cat = Counter(r["category"] for r in weapons)
    by_slot = Counter(r["slot"] for r in armors)
    by_kind = Counter(r["kind"] for r in armors)
    by_class = Counter(r["armour_class"] for r in armors)

    merge_meta = {
        "order": list(SOURCES),
        "rule": "por strid, campo a campo; un campo vacio no sobrescribe",
        "files": {
            "weapons": [p.relative_to(root).as_posix() for _, p in source_paths(dumps, "weapons")],
            "armors": [p.relative_to(root).as_posix() for _, p in source_paths(dumps, "armour")],
            "parts": (dumps / FILE_OF["parts"]).relative_to(root).as_posix(),
            "races": (dumps / FILE_OF["races"]).relative_to(root).as_posix(),
        },
        "weapons": {
            "patched_by_mods": len(wpatched),
            "patched_by_source": patched_by_source(wpatched),
            "skipped": wskipped,
        },
        "armors": {
            "patched_by_mods": len(apatched),
            "patched_by_two_mods": sum(1 for v in apatched.values() if len(v) > 1),
            "patched_by_source": patched_by_source(apatched),
            "skipped": askipped,
        },
    }

    weapons_doc = {
        "meta": {
            "version": 2,
            "generated_by": "scripts/export_equipment_json.py",
            "source": "re/kenshi/dumps/weapons.csv (typecode 2) + mods; fusionado por strid",
            "merge": merge_meta,
            "counts": {
                "total": len(weapons),
                "playable": sum(1 for r in weapons if r["playable"]),
                "by_category": dict(sorted(by_cat.items())),
                "by_source": {s: sum(1 for v in worigin.values() if v == s) for s in SOURCES},
            },
            "derived_fields": {
                "strength_required": (
                    "2 x weight_kg; no existe en el volcado, es derivado y NO esta "
                    "verificado en el binario (ver docs/m1-equipo.md)"
                ),
            },
            "notes": [
                "damage.cut/blunt/pierce son multiplicadores de tipo de arma (0-2), no dano absoluto",
                "reach = long.length del FCS ('maximum reach'), en unidades del juego sin escala verificada",
                "el volcado no trae empunadura (1 o 2 manos): depende de la tecnica (combat.json flags.one_handed)",
                "la calidad (Rusted Junk..Edgewalkers) vive en type_51.csv y no esta aplicada aqui",
                "category attack_<n> = juego de ataque de animales/robots (skill_category crudo)",
                "no se copian las descripciones de Kenshi: son texto del juego y el repo es publico",
            ],
        },
        "weapons": weapons,
    }

    armors_doc = {
        "meta": {
            "version": 2,
            "generated_by": "scripts/export_equipment_json.py",
            "source": "re/kenshi/dumps/type_3.csv (typecode 3) + mods; fusionado por strid",
            "merge": merge_meta,
            "counts": {
                "total": len(armors),
                "by_kind": dict(sorted(by_kind.items())),
                "by_slot": dict(sorted(by_slot.items())),
                "by_class": dict(sorted(by_class.items())),
                "by_source": {s: sum(1 for v in aorigin.values() if v == s) for s in SOURCES},
            },
            "derived_fields": {
                "coverage_groups": "maximo por zona de coverage (brazos y piernas toman el lado mayor)",
                "kind": "'armour' si cubre alguna parte, 'clothing' si no cubre ninguna",
            },
            "notes": [
                "cut_def_bonus y blunt_def_bonus son BONUS (0-1); la resistencia real la genera el motor desde armour_class x material_type",
                "coverage viene de ref.part coverage (LOCATIONAL_DAMAGE); el primer entero es el % y el resto queda sin interpretar",
                "no hay stats por calidad: la calidad se genera al fabricar (nivel 0-100) y no esta en el volcado",
                "no se copian las descripciones de Kenshi: son texto del juego y el repo es publico",
            ],
        },
        "armors": armors,
    }

    write_json(out / "weapons.json", weapons_doc)
    write_json(out / "armors.json", armors_doc)

    print(f"{len(weapons)} armas -> {out / 'weapons.json'}")
    print("  por categoria:", ", ".join(f"{k}={v}" for k, v in sorted(by_cat.items())))
    print("  jugables:", weapons_doc["meta"]["counts"]["playable"],
          "| por fuente:", weapons_doc["meta"]["counts"]["by_source"],
          f"| parcheadas por mods: {len(wpatched)}")
    print(f"{len(armors)} armaduras -> {out / 'armors.json'}")
    print("  por tipo:", ", ".join(f"{k}={v}" for k, v in sorted(by_kind.items())))
    print("  por slot:", ", ".join(f"{k}={v}" for k, v in sorted(by_slot.items())))
    print("  por clase:", ", ".join(f"{k}={v}" for k, v in sorted(by_class.items())),
          "| por fuente:", armors_doc["meta"]["counts"]["by_source"],
          f"| parcheadas por mods: {len(apatched)}")
    if warnings:
        print(f"AVISOS ({len(warnings)}):")
        for w in warnings:
            print("  -", w)
    else:
        print("sin avisos")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
