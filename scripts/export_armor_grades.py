#!/usr/bin/env python3
"""export_armor_grades.py - calidad y materiales de armadura/ropa -> JSON.

Escribe:

    game/data/armor_grades.json

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    type_47.csv                  typecode 47 = MATERIAL_SPECS_CLOTHING
                                 (specs de TEXTURA de ropa/armadura: paint
                                 factors, specular y el enum de shader; NO trae
                                 material de juego ni calidad)
    mods/<mod>/type_47.csv       idem, solo los campos que el mod cambia
    game/data/armors.json        ARMOUR ya fusionado (carril B): de aqui salen
                                 los `level_bonus` reales y los conteos por
                                 material/clase
    game/data/constants.json     tablas clase x material y `quality_scale`
                                 medidas en Ghidra (docs/m1-formula-ghidra-2.md)

Los nombres de grada de ARMA (`Rusted Junk`...`Edgewalkers`) viven en
`type_50`/`type_51` y son solo de arma: no hay equivalente para armadura. El
binario imprime el grado de armadura como "{n} Grade" (entero 0..100), asi que
la escalera es numerica. Ver `docs/m1-armor-grades.md`.

Orden de merge: base, rebirth, Newwworld, Dialogue (mismo que el resto de
exportadores). Los `.mod` guardan solo los campos cambiados: un campo vacio NO
sobrescribe.

Que se exporta: nombres de registro, `strid`, numeros y referencias. Que no:
rutas de textura (`.dds`), `string.description` ni ningun otro texto del juego.
"""
from __future__ import annotations

import csv
import json
import statistics
import unicodedata
from collections import Counter, OrderedDict, defaultdict
from pathlib import Path

# Orden de carga de los volcados: base primero, luego los mods. Si dos mods
# escriben el mismo campo del mismo registro, gana el ultimo de esta lista.
SOURCES = ("base", "rebirth", "Newwworld", "Dialogue")

FILE_OF = {
    "clothing_specs": "type_47.csv",  # typecode 47 (MATERIAL_SPECS_CLOTHING)
}

# Campo crudo del FCS -> campo del JSON. Todo lo que no este aqui no se exporta.
CLOTHING_FIELDS = {
    "float.paint factor 1": "paint_factor_1",
    "float.paint factor 2": "paint_factor_2",
    "float.specular mult": "specular_mult",
    "long.material type": "shader_type",
    "bool.REMOVED": "removed",
}

IGNORED_FIELDS = {
    "name", "strid", "typecode",
    "filename.color map", "filename.normal map", "filename.texture map",
}

# docs/m1-formula-ghidra-2.md §2.6 (literales de los mapas del binario).
# A = grado 0, B = grado 100. `price` es el factor de precio del eje;
# `density` es el multiplicador de peso por cobertura; `stealth` es el rango
# A->B que luego se multiplica por el eje de clase.
MATERIAL_EXTRA = {
    "cloth": {"density": 0.10, "stealth": [1.0, 1.0], "price": [0.2, 0.8]},
    "leather": {"density": 0.25, "stealth": [1.0, 1.0], "price": [0.5, 1.0]},
    "chain": {"density": 0.90, "stealth": [0.3, 0.7], "price": [1.0, 1.5]},
    "plate": {"density": 1.00, "stealth": [0.1, 0.8], "price": [1.5, 1.5]},
}

CLASS_EXTRA = {
    "cloth": {"price": [100, 5000], "athletics": [1.0, 1.0],
              "combat_speed": [1.0, 1.0], "stealth": [1.0, 1.0]},
    "light": {"price": [400, 30000], "athletics": [1.0, 1.0],
              "combat_speed": [1.0, 1.0], "stealth": [1.0, 1.0]},
    "medium": {"price": [800, 35000], "athletics": [0.85, 1.0],
               "combat_speed": [1.0, 1.0], "stealth": [0.9, 0.9]},
    "heavy": {"price": [400, 40000], "athletics": [0.8, 0.95],
              "combat_speed": [0.9, 1.0], "stealth": [0.0, 0.4]},
}

# Anclas de la escalera: cada 10 niveles (la escala real es entera 0..100).
QUALITY_ANCHOR_STEP = 10

ROUND = 4


def slug(text: str) -> str:
    """'Plate - Medic vIII' -> 'plate_medic_viii' (ASCII, estable)."""
    norm = unicodedata.normalize("NFKD", text)
    norm = "".join(c for c in norm if not unicodedata.combining(c))
    out = []
    for c in norm.lower():
        out.append(c if (c.isalnum() and c.isascii()) else "_")
    return "_".join(p for p in "".join(out).split("_") if p)


def read_csv(path: Path) -> list[dict]:
    with path.open(encoding="utf-8", errors="replace", newline="") as fh:
        return list(csv.DictReader(fh))


def num(row: dict, key: str, default: float | None = 0.0):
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


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


# --- Merge base + mods ------------------------------------------------------
def source_paths(dumps: Path, kind: str) -> list[tuple[str, Path]]:
    out = []
    for src in SOURCES:
        rel = FILE_OF[kind]
        path = dumps / rel if src == "base" else dumps / "mods" / src / rel
        if path.exists():
            out.append((src, path))
    return out


def merge_sources(dumps: Path, kind: str, warnings: list[str]):
    """Fusiona los CSV de `kind` por `strid`, campo a campo."""
    recs: "OrderedDict[str, dict]" = OrderedDict()
    origin: dict[str, str] = {}
    patched: dict[str, list[tuple[str, list[str]]]] = {}
    alias: dict[str, list[str]] = defaultdict(list)
    skipped = {"no_strid": 0, "no_name": 0}
    rows = Counter()

    for src, path in source_paths(dumps, kind):
        for row in read_csv(path):
            rows[src] += 1
            strid = (row.get("strid") or "").strip()
            name = (row.get("name") or "").strip()
            if not strid:
                skipped["no_strid"] += 1
                continue
            if strid not in recs:
                if not name:
                    skipped["no_name"] += 1
                    continue
                recs[strid] = {k: v for k, v in row.items() if k is not None}
                recs[strid]["strid"] = strid
                origin[strid] = src
                alias[strid].append(name)
                continue
            changed = []
            for key, value in row.items():
                if key is None or value is None or value == "":
                    continue
                if key == "name" and name and name not in alias[strid]:
                    alias[strid].append(name)
                if recs[strid].get(key) != value:
                    changed.append(key)
                recs[strid][key] = value
            if changed:
                patched.setdefault(strid, []).append((src, changed))

    if skipped["no_strid"] or skipped["no_name"]:
        warnings.append(
            f"{kind}: descartados {skipped['no_strid']} registros sin strid y "
            f"{skipped['no_name']} sin nombre"
        )
    return recs, origin, patched, alias, skipped, dict(rows)


def check_columns(dumps: Path, kind: str, expected: set[str],
                  warnings: list[str]) -> None:
    """Avisa de columnas no exportadas (una errata no pasa en silencio)."""
    for path in (p for _, p in source_paths(dumps, kind)):
        with path.open(encoding="utf-8", errors="replace", newline="") as fh:
            header = next(csv.reader(fh), [])
        for col in header:
            if col and col not in expected and col not in IGNORED_FIELDS:
                warnings.append(f"{path.name}: columna no exportada {col!r}")


def assign_ids(rows: dict[str, dict], warnings: list[str]) -> dict[str, str]:
    """strid -> id unico (slug del nombre) en todo el fichero."""
    ids: dict[str, str] = {}
    taken: set[str] = set()
    for strid in sorted(rows):
        name = (rows[strid].get("name") or "").strip()
        base = slug(name)
        candidate = base
        n = 2
        while candidate in taken:
            candidate = f"{base}_{n}"
            n += 1
        if candidate != base:
            warnings.append(f"id repetido: {name!r} ({strid}) -> {candidate!r}")
        taken.add(candidate)
        ids[strid] = candidate
    return ids


def aliases_of(names: list[str], canonical: str) -> list[str]:
    out = []
    for name in names:
        if name and name != canonical and name not in out:
            out.append(name)
    return out


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=1, ensure_ascii=False)
    path.write_text(text + "\n", encoding="utf-8")


# --- Bloques ----------------------------------------------------------------
def material_entries(consts: dict, armors: list[dict], warnings: list[str]) -> list:
    armour = consts.get("armour", {})
    order = armour.get("material_order", [])
    base = armour.get("material_base", {})
    counts = Counter(a.get("material_type") for a in armors)
    out = []
    for raw, key in enumerate(order):
        if key not in base:
            warnings.append(f"constants.json: falta material_base[{key!r}]")
            continue
        if key not in MATERIAL_EXTRA:
            warnings.append(f"sin valores de precio/densidad/sigilo para {key!r}")
            continue
        row = base[key]
        extra = MATERIAL_EXTRA[key]
        entry = {
            "id": key,
            "raw": raw,
            "cut": [float(row["cut"][0]), float(row["cut"][1])],
            "blunt": [float(row["blunt"][0]), float(row["blunt"][1])],
            "pierce": [float(row["pierce"][0]), float(row["pierce"][1])],
            "density": extra["density"],
            "stealth": list(extra["stealth"]),
            "price": list(extra["price"]),
            "armors": counts.get(key, 0),
            "source": "docs/m1-formula-ghidra-2.md §2.6 y constants.json (armour.material_base)",
        }
        out.append(entry)
    return out


def class_entries(consts: dict, armors: list[dict], warnings: list[str]) -> list:
    armour = consts.get("armour", {})
    order = armour.get("class_order", [])
    factors = armour.get("class_factors", {})
    counts = Counter(a.get("armour_class") for a in armors)
    out = []
    for raw, key in enumerate(order):
        if key not in factors:
            warnings.append(f"constants.json: falta class_factors[{key!r}]")
            continue
        if key not in CLASS_EXTRA:
            warnings.append(f"sin valores de precio/sigilo para la clase {key!r}")
            continue
        extra = CLASS_EXTRA[key]
        entry = {
            "id": key,
            "raw": raw,
            "cut_factor": float(factors[key]["cut"]),
            "blunt_factor": float(factors[key]["blunt"]),
            "price": list(extra["price"]),
            "athletics": list(extra["athletics"]),
            "combat_speed": list(extra["combat_speed"]),
            "stealth": list(extra["stealth"]),
            "armors": counts.get(key, 0),
            "source": "docs/m1-formula-ghidra-2.md §2.6 y constants.json (armour.class_factors)",
        }
        out.append(entry)
    return out


def quality_ladder(consts: dict) -> dict:
    armour = consts.get("armour", {})
    quality_scale = float(armour.get("quality_scale", 0.01))
    default_quality = float(armour.get("default_quality", 1.0))
    anchors = []
    for level in range(0, 101, QUALITY_ANCHOR_STEP):
        anchors.append({
            "level": level,
            "quality": round(level / 100.0, ROUND),
            "label": f"{level} Grade",
        })
    return {
        "min": 0,
        "max": 100,
        "step": 1,
        "anchor_step": QUALITY_ANCHOR_STEP,
        "unit": "nivel",
        "label_format": "{n} Grade",
        "named_tiers": False,
        "quality_scale": quality_scale,
        "default_quality": default_quality,
        "formula": "quality = level / 100; t = clamp(0.01 * level_bonus + quality, 0, 1)",
        "source": (
            "Armour+0x220 (float 0..1) y Armour+0x224 (entero 0..100; el tooltip "
            "imprime \"{1} Grade\"); docs/m1-formula-ghidra-2.md §2.5"
        ),
        "anchors": anchors,
    }


def level_bonus_block(armors: list[dict]) -> dict:
    values = [int(a.get("level_bonus", 0)) for a in armors]
    observed = Counter(values)
    nonzero = [
        {"id": a["id"], "name": a.get("name", ""), "level_bonus": int(a.get("level_bonus", 0))}
        for a in armors if int(a.get("level_bonus", 0)) != 0
    ]
    nonzero.sort(key=lambda e: e["id"])
    median = statistics.median(values) if values else 0
    if isinstance(median, float) and median.is_integer():
        median = int(median)
    return {
        "field": "long.level bonus de ARMOUR (type_3), ya fusionado en armors.json",
        "unit": "puntos de nivel (1 punto = 0.01 de t)",
        "min": min(values) if values else 0,
        "max": max(values) if values else 0,
        "median": median,
        "observed": {str(k): v for k, v in sorted(observed.items())},
        "nonzero": len(nonzero),
        "armors": nonzero,
    }


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    dumps = root / "re" / "kenshi" / "dumps"
    data = root / "game" / "data"

    if not (dumps / FILE_OF["clothing_specs"]).exists():
        print(f"ERROR: falta {dumps / FILE_OF['clothing_specs']}")
        print("       los volcados no van en git; ver docs/kenshi-datos.md")
        return 2
    for need in ("armors.json", "constants.json"):
        if not (data / need).exists():
            print(f"ERROR: falta {data / need}")
            return 2

    armors_doc = load_json(data / "armors.json")
    consts = load_json(data / "constants.json")
    armors = [a for a in armors_doc.get("armors", []) if isinstance(a, dict)]
    if not armors:
        print("ERROR: armors.json no trae armaduras")
        return 2
    armour_consts = consts.get("armour", {})
    for key in ("material_order", "class_order", "material_base", "class_factors"):
        if key not in armour_consts:
            print(f"ERROR: constants.json no trae armour.{key}")
            return 2

    warnings: list[str] = []
    check_columns(dumps, "clothing_specs", set(CLOTHING_FIELDS), warnings)

    recs, origin, patched, alias, skipped, rows = merge_sources(
        dumps, "clothing_specs", warnings)
    ids = assign_ids(recs, warnings)

    clothing = []
    for strid in sorted(recs):
        row = recs[strid]
        name = (row.get("name") or "").strip()
        entry = {
            "id": ids[strid],
            "name": name,
            "strid": strid,
            "shader_type": integer(row, "long.material type"),
            "paint_factor_1": num(row, "float.paint factor 1"),
            "paint_factor_2": num(row, "float.paint factor 2"),
            "specular_mult": num(row, "float.specular mult", 1.0),
            "removed": (row.get("bool.REMOVED") or "").strip() == "1",
        }
        aliases = aliases_of(alias.get(strid, [name]), name)
        if aliases:
            entry["aliases"] = aliases
        entry["source"] = origin[strid]
        entry["patched_by"] = [src for src, _ in patched.get(strid, [])]
        clothing.append(entry)

    materials = material_entries(consts, armors, warnings)
    classes = class_entries(consts, armors, warnings)
    ladder = quality_ladder(consts)
    bonus = level_bonus_block(armors)

    by_source = Counter(origin.values())
    shader_types = Counter(int(e["shader_type"]) for e in clothing)
    removed = sum(1 for e in clothing if e["removed"])
    counts = {
        "clothing_specs": len(clothing),
        "clothing_specs_active": len(clothing) - removed,
        "clothing_specs_removed": removed,
        "armor_materials": len(materials),
        "armor_classes": len(classes),
        "quality_levels": ladder["max"] - ladder["min"] + 1,
        "quality_anchors": len(ladder["anchors"]),
        "level_bonus_values": len(bonus["observed"]),
        "armors_with_level_bonus": bonus["nonzero"],
        "armors": len(armors),
        "armor_by_material": {m["id"]: m["armors"] for m in materials},
        "armor_by_class": {c["id"]: c["armors"] for c in classes},
        "clothing_by_shader": {str(k): v for k, v in sorted(shader_types.items())},
        "by_source": {s: by_source.get(s, 0) for s in SOURCES},
    }

    merge_meta = {
        "order": list(SOURCES),
        "rule": "por strid, campo a campo; un campo vacio no sobrescribe",
        "files": {
            "clothing_specs": [p.relative_to(root).as_posix()
                               for _, p in source_paths(dumps, "clothing_specs")],
        },
        "rows": {"clothing_specs": rows},
        "clothing_specs": {
            "patched_by_mods": len(patched),
            "patched_by_source": {
                s: sum(1 for v in patched.values() if any(x[0] == s for x in v))
                for s in SOURCES
            },
            "skipped": skipped,
        },
    }

    doc = {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_armor_grades.py",
            "source": (
                "re/kenshi/dumps/type_47.csv (typecode 47, MATERIAL_SPECS_CLOTHING) + mods; "
                "game/data/armors.json (ARMOUR fusionado, carril B) y "
                "game/data/constants.json (tablas medidas en Ghidra)"
            ),
            "merge": merge_meta,
            "counts": counts,
            "fields": {
                "quality_ladder.min/max/step": (
                    "grado de armadura: entero 0..100 (Armour+0x224; el tooltip del "
                    "juego imprime \"{n} Grade\")"
                ),
                "quality_ladder.quality_scale": (
                    "armour.quality_scale de constants.json (0.01): puntos de level bonus -> t"
                ),
                "quality_ladder.default_quality": (
                    "armour.default_quality de constants.json (1.0 = extremo grado 100)"
                ),
                "materials.*.cut/blunt/pierce": (
                    "extremos [grado 0, grado 100] de MATERIAL del binario; el perforante va en % (0..90)"
                ),
                "materials.*.density": "multiplicador de peso por cobertura (material +0x14)",
                "materials.*.stealth": "extremos [A, B] del eje de sigilo del material (+0x1C)",
                "materials.*.price": "extremos [A, B] del factor de precio del material (+0x04)",
                "classes.*.cut_factor/blunt_factor": (
                    "factor de clase para corte y contundente (el perforante no tiene factor de clase)"
                ),
                "classes.*.price": "extremos [A, B] del factor de precio de la clase (+0x04)",
                "classes.*.athletics/combat_speed/stealth": (
                    "extremos [A, B] de los mapas de clase (+0x10, +0x14, +0x18)"
                ),
                "level_bonus.observed": "histograma de long.level bonus en las 144 armaduras",
                "clothing_specs.*.shader_type": (
                    "long.material type de MATERIAL_SPECS_CLOTHING = enum de SHADER de item, "
                    "NO el material de juego (cloth/leather/chain/plate)"
                ),
                "clothing_specs.*.paint_factor_1/2": (
                    "como la mascara de color afecta al diffuse (1.0 reemplaza, 0.0 multiplica)"
                ),
                "clothing_specs.*.specular_mult": "brillo global del material de ropa (0 lo apaga)",
                "clothing_specs.*.removed": (
                    "bool.REMOVED del mod (1 = el registro base se retira); se conserva "
                    "la fila y se cuenta, como en towns.json"
                ),
            },
            "derived_fields": {
                "id": (
                    "slug de name; si dos registros chocan, el primero por strid conserva "
                    "el id y el siguiente recibe _2, _3"
                ),
                "materials[].armors": "cuantas armaduras de armors.json usan ese material_type",
                "classes[].armors": "cuantas armaduras de armors.json usan esa armour_class",
                "quality_ladder.anchors": (
                    "11 anclas cada 10 niveles; la escala real es entera 0..100 y se "
                    "interpola con quality = level / 100"
                ),
                "level_bonus.armors": "las 17 armaduras con level bonus distinto de 0",
                "counts": "todo se recalcula del JSON; el validador lo comprueba",
            },
            "missing_fields": {
                "armors_json": [
                    "quality (Armour+0x220): se genera al fabricar y no esta en el volcado",
                    "grade (Armour+0x224): entero 0..100; no se exporta en armors.json",
                ],
                "armor_grade_names": [
                    "Kenshi no tiene nombres de grada para armadura: el tooltip imprime "
                    "\"{n} Grade\". Rusted Junk..Edgewalkers son modelos de ARMA (type_50/51)",
                ],
                "type_47": [
                    "no trae material de juego, nivel ni resistencias: solo texturas, "
                    "paint factors, specular y el shader",
                ],
                "not_in_any_source": [
                    "level bonus por INSTANCIA: el FCS solo trae el bonus fijo de la plantilla",
                ],
            },
            "excluded_fields": [
                "filename.color map / normal map / texture map: rutas a assets de Kenshi",
                "string.description: texto del juego",
                "type_50/type_51: son gradas de ARMA y ya viven en weapon_grades.json",
            ],
            "cross_check": {
                "constants": (
                    "material_base, class_factors, material_order, class_order, "
                    "quality_scale y default_quality se copian de game/data/constants.json; "
                    "scripts/validate_armor_grades.py falla si divergen"
                ),
                "armors": (
                    "counts.armor_by_material/class, armors y level_bonus se recalculan "
                    "de game/data/armors.json; el validador falla si no cuadran"
                ),
            },
            "notes": [
                "la escalera de armadura es NUMERICA (0..100, \"{n} Grade\"); no se inventan nombres",
                "quality por instancia: level 0..100 -> quality = level/100; Damage.quality_t aplica 0.01*level_bonus",
                "level_bonus es de la PLANTILLA de armadura (-10..+10), no de la instancia; se conserva al instanciar",
                "el perforante de los materiales va en porcentaje (0..90) como en constants.json; Damage lo normaliza",
                "el peso se recalcula con la densidad del material y la cobertura (docs/m1-formula-ghidra-2.md §2.6); el JSON solo expone la densidad",
                "solo se exportan numeros, strid y nombres: ni descripciones ni rutas de textura",
                "1 spec de ropa viene retirada por rebirth (bool.REMOVED = 1): se cuenta aparte y no se borra",
            ],
        },
        "quality_ladder": ladder,
        "materials": materials,
        "classes": classes,
        "level_bonus": bonus,
        "clothing_specs": clothing,
    }

    write_json(data / "armor_grades.json", doc)

    print(f"{len(clothing)} specs de ropa + {len(materials)} materiales + "
          f"{len(classes)} clases -> {data / 'armor_grades.json'}")
    print(f"  por fuente: {counts['by_source']} | parcheados por mods: {len(patched)}")
    print(f"  level bonus: {counts['level_bonus_values']} valores, "
          f"{counts['armors_with_level_bonus']}/{len(armors)} armaduras con bonus != 0")
    print(f"  escalera: {ladder['min']}..{ladder['max']} "
          f"({len(ladder['anchors'])} anclas, sin nombres)")
    if warnings:
        print(f"AVISOS ({len(warnings)}):")
        for w in warnings:
            print("  -", w)
    else:
        print("sin avisos")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
