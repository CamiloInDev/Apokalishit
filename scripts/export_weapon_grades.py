#!/usr/bin/env python3
"""export_weapon_grades.py - gradas y fabricantes de armas de Kenshi -> JSON.

Fusiona **base + mods campo a campo** por `strid` (los `.mod` guardan solo los
campos cambiados: un campo vacio NO sobrescribe) y escribe:

    game/data/weapon_grades.json

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    type_51.csv                  typecode 51 = WEAPON_MANUFACTURER
                                 (fabricante: multiplicadores de dano/precio/peso)
    type_50.csv                  typecode 50 = MATERIAL_SPECS_WEAPON
                                 (modelo/grada: nivel, escalas y mods de skill)
    mods/<mod>/<mismo fichero>   idem, solo los campos que el mod cambia

Orden de merge: base, rebirth, Newwworld, Dialogue (mismo orden que
`scripts/export_equipment_json.py`, ver `docs/m1-equipo.md` §3).

Que se exporta y que no:

  * si: nombres de registro, `strid`, numeros y referencias (nivel, probabilidad).
  * no: `string.company description` / `string.description` (texto del juego) ni
    las rutas de textura (assets de Kenshi). El repo es publico.

Ver `docs/m1-grades.md` para el esquema, el merge y las limitaciones.
"""
from __future__ import annotations

import csv
import json
import unicodedata
from collections import Counter, OrderedDict, defaultdict
from pathlib import Path

# Orden de carga de los volcados: base primero, luego los mods. Si dos mods
# escriben el mismo campo del mismo registro, gana el ultimo de esta lista.
SOURCES = ("base", "rebirth", "Newwworld", "Dialogue")

FILE_OF = {
    "manufacturers": "type_51.csv",  # typecode 51 (WEAPON_MANUFACTURER)
    "materials": "type_50.csv",      # typecode 50 (MATERIAL_SPECS_WEAPON)
}

# Campo crudo del FCS -> campo del JSON. Todo lo que no este aqui no se exporta.
MANUFACTURER_FIELDS = {
    "float.cut damage mod": "cut_mod",
    "float.blunt damage mod": "blunt_mod",
    "float.price mod": "price_mod",
    "float.weight mod": "weight_mod",
    "long.min cut damage": "min_cut",
}

MATERIAL_FIELDS = {
    "bool.craft list fixed": "craft_list_fixed",
    "float.overall scale": "overall_scale",
    "float.scale length": "scale_length",
    "float.scale thickness": "scale_thickness",
    "float.scale width": "scale_width",
    "float.specular mult": "specular_mult",
    "long.attack mod": "attack_mod",
    "long.defence mod": "defence_mod",
}

# Columnas del volcado que se leen pero no se emiten (texto del juego o assets).
IGNORED_FIELDS = {
    "name", "strid", "typecode",
    "string.company description", "string.description",
    "filename.metalness map", "filename.normal map", "filename.texture map",
    "ref.weapon models", "ref.weapon types",
}

# Campos del esquema del FCS (`fcs_schema.json`) que el volcado no trae. Se
# listan en `meta.missing_fields` para que nadie los de por exportados.
SCHEMA_ONLY_FIELDS = {
    "manufacturers": ["faction owner"],
    "materials": [],
}

ROUND = 3


def slug(text: str) -> str:
    """'Catun No.1' -> 'catun_no_1' (ASCII, estable)."""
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


def parse_refs(raw: str) -> list[tuple[str, list[int]]]:
    """'1063-gamedata.base|60|100|0;...' -> [(strid, [60, 100, 0]), ...]"""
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
    out = []
    for src in SOURCES:
        rel = FILE_OF[kind]
        path = dumps / rel if src == "base" else dumps / "mods" / src / rel
        if path.exists():
            out.append((src, path))
    return out


def merge_sources(dumps: Path, kind: str, warnings: list[str]):
    """Fusiona los CSV de `kind` por `strid`, campo a campo.

    Devuelve (registros, origen, parcheados, alias, saltados, filas). `origen`
    es la primera fuente que introdujo el registro; `parcheados[strid]` son las
    fuentes posteriores que cambiaron algun campo; `alias[strid]` todos los
    nombres vistos (el ultimo es el canonico); `filas` es cuantos registros trae
    cada fichero (para `meta.merge`).
    """
    recs: "OrderedDict[str, dict]" = OrderedDict()
    origin: dict[str, str] = {}
    patched: dict[str, list[tuple[str, list[str]]]] = {}
    aliases: dict[str, list[str]] = defaultdict(list)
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
                aliases[strid].append(name)
                continue
            changed = []
            for key, value in row.items():
                if key is None or value is None or value == "":
                    continue
                if key == "name" and name and name not in aliases[strid]:
                    aliases[strid].append(name)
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
    return recs, origin, patched, aliases, skipped, dict(rows)


def check_columns(dumps: Path, kind: str, expected: set[str], missing: list[str],
                  warnings: list[str]) -> None:
    """Avisa si un volcado trae columnas que no se exportan o le faltan campos."""
    paths = source_paths(dumps, kind)
    for i, (_, path) in enumerate(paths):
        with path.open(encoding="utf-8", errors="replace", newline="") as fh:
            header = next(csv.reader(fh), [])
        for col in header:
            if col and col not in expected and col not in IGNORED_FIELDS:
                warnings.append(f"{path.name}: columna no exportada {col!r}")
        # Solo se avisa con el volcado base: los .mod guardan unicamente los
        # campos cambiados, asi que es normal que les falten columnas.
        if i == 0:
            for field in missing:
                if field not in header:
                    warnings.append(
                        f"{path.relative_to(dumps).as_posix()}: falta la columna {field!r} "
                        "del esquema (el volcado solo trae campos con valor)"
                    )


# --- Ids -------------------------------------------------------------------
def assign_ids(rows: dict[str, dict], kinds: dict[str, str], warnings: list[str]) -> dict[str, str]:
    """strid -> id unico (slug del nombre) en todo el fichero.

    Un `strid` por entrada; si dos nombres dejan el mismo slug, el primero por
    `strid` conserva el id y el siguiente recibe `_2`, `_3`... (determinista).
    """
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
            warnings.append(
                f"id repetido: {name!r} ({kinds[strid]}, {strid}) -> {candidate!r}"
            )
        taken.add(candidate)
        ids[strid] = candidate
    return ids


# --- Entradas --------------------------------------------------------------
def material_fields(row: dict) -> dict:
    entry = {
        "craft_list_fixed": row.get("bool.craft list fixed") == "1",
        "overall_scale": num(row, "float.overall scale", 1.0),
        "scale_length": num(row, "float.scale length", 1.0),
        "scale_thickness": num(row, "float.scale thickness", 1.0),
        "scale_width": num(row, "float.scale width", 1.0),
        "specular_mult": num(row, "float.specular mult", 1.0),
        "attack_mod": integer(row, "long.attack mod"),
        "defence_mod": integer(row, "long.defence mod"),
    }
    return entry


def manufacturer_fields(row: dict) -> dict:
    return {
        "cut_mod": num(row, "float.cut damage mod", 1.0),
        "blunt_mod": num(row, "float.blunt damage mod", 1.0),
        "price_mod": num(row, "float.price mod", 1.0),
        "weight_mod": num(row, "float.weight mod", 1.0),
        "min_cut": integer(row, "long.min cut damage"),
    }


def aliases_of(names: list[str], canonical: str) -> list[str]:
    """Todos los nombres vistos menos el canonico, en orden de aparicion."""
    out = []
    for name in names:
        if name and name != canonical and name not in out:
            out.append(name)
    return out


def load_weapon_ids(path: Path, warnings: list[str]) -> dict[str, str]:
    """strid -> id de weapons.json (solo para resolver `ref.weapon types`)."""
    if not path.exists():
        warnings.append(f"no existe {path.name}: las refs de tipo de arma quedan sin resolver")
        return {}
    data = json.loads(path.read_text(encoding="utf-8"))
    return {r["strid"]: r["id"] for r in data.get("weapons", []) if "strid" in r and "id" in r}


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=1, ensure_ascii=False)
    path.write_text(text + "\n", encoding="utf-8")


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    dumps = root / "re" / "kenshi" / "dumps"
    out = root / "game" / "data"

    for need in FILE_OF.values():
        if not (dumps / need).exists():
            print(f"ERROR: falta {dumps / need}")
            print("       los volcados no van en git; ver docs/kenshi-datos.md")
            return 2

    warnings: list[str] = []
    check_columns(dumps, "manufacturers", set(MANUFACTURER_FIELDS) | IGNORED_FIELDS,
                  SCHEMA_ONLY_FIELDS["manufacturers"], warnings)
    check_columns(dumps, "materials", set(MATERIAL_FIELDS) | IGNORED_FIELDS,
                  SCHEMA_ONLY_FIELDS["materials"], warnings)

    mrecs, morigin, mpatched, malign, mskip, mrows = merge_sources(dumps, "manufacturers", warnings)
    grecs, gorigin, gpatched, galias, gskip, grows = merge_sources(dumps, "materials", warnings)

    all_rows = dict(mrecs)
    all_rows.update(grecs)
    kinds = {s: "manufacturer" for s in mrecs}
    kinds.update({s: "material" for s in grecs})
    ids = assign_ids(all_rows, kinds, warnings)

    # Nombres reverditos: un mod renombra y otro repite el nombre de base.
    for strid, names in malign.items():
        canonical = (mrecs[strid].get("name") or "").strip()
        if len(names) > 1 and canonical == names[0]:
            warnings.append(
                f"fabricante {canonical!r} ({strid}): un mod lo renombro a {names[1:]!r} "
                "y una fuente posterior repite el nombre de base; se conserva el de base"
            )

    # Nivel de cada modelo segun los fabricantes que lo usan.
    levels: dict[str, list[tuple[str, int, int]]] = defaultdict(list)
    for strid, row in mrecs.items():
        for ref_strid, vals in parse_refs(row.get("ref.weapon models", "")):
            level = vals[0] if vals else 0
            chance = vals[1] if len(vals) > 1 else 0
            levels[ref_strid].append((strid, level, chance))

    weapon_ids = load_weapon_ids(out / "weapons.json", warnings)

    manufacturers = []
    for strid in sorted(mrecs):
        row = mrecs[strid]
        name = (row.get("name") or "").strip()
        models = []
        for ref_strid, vals in parse_refs(row.get("ref.weapon models", "")):
            level = vals[0] if vals else 0
            chance = vals[1] if len(vals) > 1 else 0
            if ref_strid not in grecs:
                warnings.append(f"fabricante {name!r}: modelo {ref_strid} sin resolver")
                models.append({"strid": ref_strid, "id": None, "name": None,
                               "level": level, "chance": chance})
                continue
            models.append({
                "strid": ref_strid,
                "id": ids[ref_strid],
                "name": (grecs[ref_strid].get("name") or "").strip(),
                "level": level,
                "chance": chance,
            })
        type_ids, unresolved = [], []
        for ref_strid, _ in parse_refs(row.get("ref.weapon types", "")):
            wid = weapon_ids.get(ref_strid)
            if wid is None:
                unresolved.append(ref_strid)
                if weapon_ids:
                    warnings.append(f"fabricante {name!r}: tipo de arma {ref_strid} sin resolver")
            else:
                type_ids.append(wid)
        entry = {
            "id": ids[strid],
            "name": name,
            "kind": "manufacturer",
            "strid": strid,
            **manufacturer_fields(row),
            "weapon_models": models,
            "weapon_type_ids": type_ids,
        }
        if unresolved:
            entry["weapon_types_unresolved"] = unresolved
        aliases = aliases_of(malign.get(strid, [name]), name)
        if aliases:
            entry["aliases"] = aliases
        entry["source"] = morigin[strid]
        entry["patched_by"] = [src for src, _ in mpatched.get(strid, [])]
        manufacturers.append(entry)

    materials = []
    for strid in sorted(grecs):
        row = grecs[strid]
        name = (row.get("name") or "").strip()
        users = levels.get(strid, [])
        distinct = sorted({lv for _, lv, _ in users})
        overall_level = distinct[0] if len(distinct) == 1 else None
        if len(distinct) > 1:
            warnings.append(
                f"modelo {name!r}: los fabricantes le dan niveles distintos {distinct}"
            )
        entry = {
            "id": ids[strid],
            "name": name,
            "kind": "material",
            "strid": strid,
            # type_50 no tiene estos campos: se declaran nulos, no se inventan.
            "cut_mod": None,
            "blunt_mod": None,
            "price_mod": None,
            "weight_mod": None,
            "min_cut": None,
            **material_fields(row),
            "overall_level": overall_level,
            "used_by": sorted({ids[m] for m, _, _ in users}),
        }
        if len(distinct) > 1:
            entry["levels_seen"] = distinct
        aliases = aliases_of(galias.get(strid, [name]), name)
        if aliases:
            entry["aliases"] = aliases
        entry["source"] = gorigin[strid]
        entry["patched_by"] = [src for src, _ in gpatched.get(strid, [])]
        materials.append(entry)

    manufacturers.sort(key=lambda r: r["id"])
    materials.sort(key=lambda r: r["id"])

    types_total = sum(len(e["weapon_type_ids"]) + len(e.get("weapon_types_unresolved", []))
                      for e in manufacturers)
    types_unresolved = sum(len(e.get("weapon_types_unresolved", [])) for e in manufacturers)
    referenced = sum(1 for e in materials if e["used_by"])

    merge_meta = {
        "order": list(SOURCES),
        "rule": "por strid, campo a campo; un campo vacio no sobrescribe",
        "files": {
            kind: [p.relative_to(root).as_posix() for _, p in source_paths(dumps, kind)]
            for kind in ("manufacturers", "materials")
        },
        "rows": {"manufacturers": mrows, "materials": grows},
        "manufacturers": {
            "patched_by_mods": len(mpatched),
            "patched_by_source": {s: sum(1 for v in mpatched.values() if any(x[0] == s for x in v))
                                  for s in SOURCES},
            "skipped": mskip,
        },
        "materials": {
            "patched_by_mods": len(gpatched),
            "patched_by_source": {s: sum(1 for v in gpatched.values() if any(x[0] == s for x in v))
                                  for s in SOURCES},
            "skipped": gskip,
        },
    }

    doc = {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_weapon_grades.py",
            "source": (
                "re/kenshi/dumps/type_51.csv (typecode 51, WEAPON_MANUFACTURER) + "
                "type_50.csv (typecode 50, MATERIAL_SPECS_WEAPON) + mods; fusionado por strid"
            ),
            "merge": merge_meta,
            "counts": {
                "manufacturers": len(manufacturers),
                "materials": len(materials),
                "total": len(manufacturers) + len(materials),
                "materials_referenced": referenced,
                "materials_without_level": len(materials) - referenced,
                "manufacturer_models": sum(len(e["weapon_models"]) for e in manufacturers),
                "manufacturer_weapon_types": types_total,
                "manufacturer_weapon_types_resolved": types_total - types_unresolved,
                "by_source": {
                    s: sum(1 for v in morigin.values() if v == s)
                    + sum(1 for v in gorigin.values() if v == s)
                    for s in SOURCES
                },
            },
            "fields": {
                "cut_mod": "float.cut damage mod del fabricante (multiplicador, 1.0 = sin cambio)",
                "blunt_mod": "float.blunt damage mod del fabricante (multiplicador)",
                "price_mod": "float.price mod del fabricante (1.0 = precio medio)",
                "weight_mod": "float.weight mod del fabricante (multiplicador del peso)",
                "min_cut": "long.min cut damage del fabricante (suelo de dano de corte, absoluto)",
                "overall_level": (
                    "val0 de ref.weapon models del fabricante (nivel global 1-100 del modelo); "
                    "no es un campo de MATERIAL_SPECS_WEAPON"
                ),
                "craft_list_fixed": "bool.craft list fixed (los modelos viejos siguen fabricables)",
                "overall_scale": "float.overall scale (escala de la malla del modelo)",
                "scale_length": "float.scale length",
                "scale_thickness": "float.scale thickness",
                "scale_width": "float.scale width",
                "specular_mult": "float.specular mult (0 = sin brillo)",
                "attack_mod": "long.attack mod (bonus/penalizacion a la skill de ataque)",
                "defence_mod": "long.defence mod (bonus/penalizacion a la skill de defensa)",
            },
            "derived_fields": {
                "id": "slug de name; si dos registros chocan, el primero por strid conserva el id y el siguiente recibe _2, _3",
                "weapon_models": "refs de type_51 resueltas contra los materiales fusionados (nivel y probabilidad)",
                "weapon_type_ids": "refs de type_51 resueltas contra game/data/weapons.json (solo entrada, sin tocar el fichero)",
                "used_by": "fabricantes que listan este modelo en ref.weapon models",
                "aliases": "nombres que el registro tuvo en otras fuentes (renombrados por mods)",
                "min_cut": "se emite tal cual (entero); su efecto exacto en el dano no esta verificado",
            },
            "missing_fields": {
                "manufacturers": SCHEMA_ONLY_FIELDS["manufacturers"],
                "materials": SCHEMA_ONLY_FIELDS["materials"],
                "not_in_any_source": [
                    "value_mult (no existe: el multiplicador de precio es price_mod)",
                    "cut_mod/blunt_mod/price_mod/weight_mod/min_cut en un modelo (solo los tiene el fabricante)",
                    "overall_level en MATERIAL_SPECS_WEAPON (vive en ref.weapon models del fabricante)",
                ],
            },
            "excluded_fields": [
                "string.company description y string.description: texto del juego",
                "filename.metalness map / normal map / texture map: rutas a assets de Kenshi",
            ],
            "notes": [
                "cut_mod/blunt_mod/weight_mod/price_mod son MULTIPLICADORES relativos al arma base (weapons.json), no dano absoluto",
                "min_cut es un entero absoluto (1 en todos los registros del volcado); no se suma al dano final sin verificar",
                "el nivel 1-100 de un modelo lo pone el fabricante en ref.weapon models; un modelo puede no estar referenciado (overall_level null)",
                "el merge puede revertir un renombrado: si un mod posterior repite el nombre de base, gana ese; el otro queda en aliases",
                "solo se exportan numeros, strid y nombres: ni descripciones ni rutas de textura",
            ],
        },
        "manufacturers": manufacturers,
        "materials": materials,
    }

    write_json(out / "weapon_grades.json", doc)

    print(f"{len(manufacturers)} fabricantes + {len(materials)} modelos -> {out / 'weapon_grades.json'}")
    print("  por fuente:", doc["meta"]["counts"]["by_source"],
          f"| parcheados por mods: {len(mpatched)}+{len(gpatched)}")
    print(f"  modelos referenciados con nivel: {referenced}/{len(materials)}",
          f"| refs de tipo de arma: {types_total - types_unresolved}/{types_total} resueltas")
    if warnings:
        print(f"AVISOS ({len(warnings)}):")
        for w in warnings:
            print("  -", w)
    else:
        print("sin avisos")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
