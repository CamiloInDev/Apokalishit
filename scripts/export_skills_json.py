#!/usr/bin/env python3
"""export_skills_json.py - skills de PNJ, plantillas de stats y stats de raza -> JSON.

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    stats.csv               typecode 25 = STATS     (24 registros en base)
    mods/*/stats.csv        typecode 25             (16 + 2 + 20 en los mods)
    type_7.csv              typecode 7  = RACE      (20 en base)
    mods/*/type_7.csv       typecode 7              (1 + 26 + 52 en los mods)
    squads.csv              typecode 1  = CHARACTER (134 en base)
    mods/*/squads.csv       typecode 1              (290 + 13 + 551 en los mods)

Ojo con los nombres: `squads.csv` NO son escuadras, es CHARACTER (el nombre
miente; ver `docs/m1-skills.md` y la nota del catalogo de mecanicas). Y
`mods/Dialogue/stats.csv` viene de una version vieja del editor: trae 17 campos
de mas que ya no existen en el esquema actual; se leen para contarlos y se
ignoran para los skills.

Salidas:

    game/data/skills.json       catalogo de las 33 skills (id, familia, tipo)
    game/data/stat_presets.json una plantilla por `strid` fusionado (base + mods)
    game/data/race_stats.json   multiplicadores de RACE + niveles de stat de CHARACTER

Los `.mod` guardan solo los campos cambiados: la fusion es CAMPO A CAMPO por
`strid`, en el orden de `MOD_ORDER`; una celda vacia significa "sin cambio" (no
cero) y gana el ultimo fichero que define el campo. Ver `docs/m1-skills.md`.

Sin dependencias: solo la libreria estandar.
"""
from __future__ import annotations

import csv
import json
import unicodedata
from collections import Counter, OrderedDict
from pathlib import Path

# --- Constantes del volcado --------------------------------------------------
ROUND = 3

# Valor por defecto del FCS para una skill sin asignar. No es un cero: 1.0 es
# el suelo que usa el editor, y por eso una plantilla "vacia" es la que tiene
# las 33 skills a 1.0 (se marca `template_empty`).
DEFAULT_VALUE = 1.0

# El esquema del FCS declara [0-100] para las 33 skills, pero hay mods de
# trampa con valores fuera de rango. No se recortan: se conservan y se marcan.
DECLARED_MAX = 100.0

# Orden de carga de los mods para la fusion: (etiqueta, carpeta del volcado).
# El `mods.cfg` del juego es del perfil del usuario y no lista estos tres mods,
# asi que se usa el orden del volcado (que es el de `docs/kenshi-datos.md`).
# Cambiar aqui y regenerar si la partida carga en otro orden.
MOD_ORDER = [
    ("rebirth.mod", "rebirth"),
    ("Newwworld.mod", "Newwworld"),
    ("Dialogue.mod", "Dialogue"),
]

MOD_LABELS = [label for label, _ in MOD_ORDER]

BASE_SOURCE = "gamedata.base"

STATS_FILE = "stats.csv"
RACE_FILE = "type_7.csv"
CHARACTER_FILE = "squads.csv"

# Campos que no son datos: identificacion del registro.
META_COLUMNS = ("name", "strid", "typecode")

# --- Clasificacion de las 33 skills -----------------------------------------
# `familia` agrupa por tema y solo se usa cuando el NOMBRE del campo lo dice
# (p. ej. `katana` es un arma, `farming` es produccion). `tipo` separa combate
# de no-combate sin ambiguedad. Lo que el nombre no dice queda sin_clasificar:
# hoy solo pasa con `ff` (el esquema local lo describe como punteria, pero el
# nombre no lo dice y no se transcriben descripciones de Kenshi).
#
# Evidencia por familia (ver docs/m1-skills.md §4):
#   armas_cuerpo    nombres de categoria de arma cuerpo a cuerpo
#   armas_rango     `bow` (arco/ballesta) y `turrets` (arma de emplazamiento)
#   combate_base    `attack`, `defence`, `dodge`: sin tipo de arma
#   artes_marciales `unarmed`
#   atributos       rasgos de personaje, no habilidades entrenables
#   movimiento      `athletics`, `swimming`
#   sigilo          `stealth`, `assassin`
#   robo            `thievery`, `lockpicking`
#   artesania       los tres `* smith`
#   produccion      `cooking`, `farming`, `labouring`
#   tecnica         `engineer`, `robotics`, `science`
#   medicina        `medic`
#   sin_clasificar  nombre opaco
SKILL_CLASS = {
    "attack": ("combate_base", "combate"),
    "defence": ("combate_base", "combate"),
    "dodge": ("combate_base", "combate"),
    "unarmed": ("artes_marciales", "combate"),
    "katana": ("armas_cuerpo", "combate"),
    "sabres": ("armas_cuerpo", "combate"),
    "blunt": ("armas_cuerpo", "combate"),
    "hackers": ("armas_cuerpo", "combate"),
    "heavy weapons": ("armas_cuerpo", "combate"),
    "poles": ("armas_cuerpo", "combate"),
    "bow": ("armas_rango", "combate"),
    "turrets": ("armas_rango", "combate"),
    "dexterity": ("atributos", "atributo"),
    "strength": ("atributos", "atributo"),
    "toughness2": ("atributos", "atributo"),
    "perception": ("atributos", "atributo"),
    "athletics": ("movimiento", "no_combate"),
    "swimming": ("movimiento", "no_combate"),
    "stealth": ("sigilo", "no_combate"),
    "assassin": ("sigilo", "no_combate"),
    "thievery": ("robo", "no_combate"),
    "lockpicking": ("robo", "no_combate"),
    "armour smith": ("artesania", "no_combate"),
    "bow smith": ("artesania", "no_combate"),
    "weapon smith": ("artesania", "no_combate"),
    "cooking": ("produccion", "no_combate"),
    "farming": ("produccion", "no_combate"),
    "labouring": ("produccion", "no_combate"),
    "engineer": ("tecnica", "no_combate"),
    "robotics": ("tecnica", "no_combate"),
    "science": ("tecnica", "no_combate"),
    "medic": ("medicina", "no_combate"),
    "ff": ("sin_clasificar", "sin_clasificar"),
}

FAMILIA_TIPO = {
    "armas_cuerpo": "combate",
    "armas_rango": "combate",
    "combate_base": "combate",
    "artes_marciales": "combate",
    "atributos": "atributo",
    "movimiento": "no_combate",
    "sigilo": "no_combate",
    "robo": "no_combate",
    "artesania": "no_combate",
    "produccion": "no_combate",
    "tecnica": "no_combate",
    "medicina": "no_combate",
    "sin_clasificar": "sin_clasificar",
}

# --- Campos que se exportan de RACE y CHARACTER ------------------------------
# (nombre en el JSON, columna del volcado, tipo)
RACE_FIELDS = [
    ("is_robot", "bool.is robot", "bool"),
    ("self_healing", "bool.self healing", "bool"),
    ("playable", "bool.playable", "bool"),
    ("combat_move_speed_mult", "float.combat move speed mult", "float"),
    ("dexterity_mult", "float.dexterity", "float"),
    ("strength_mult", "float.strength", "float"),
    ("extra_attack_slots", "long.extra attack slots", "int"),
    ("speed_min_skill", "long.speed min skill", "int"),
    ("speed_max_skill", "long.speed max skill", "int"),
    ("heal_stat_raw", "long.heal stat", "int"),
    ("max_blood", "float.max blood", "float"),
    ("min_blood", "float.min blood", "float"),
    ("bleed_rate", "float.bleed rate", "float"),
    ("hunger_rate", "float.hunger rate", "float"),
]

CHARACTER_FIELDS = [
    ("combat_stats", "long.combat stats", "int"),
    ("ranged_stats", "long.ranged stats", "int"),
    ("stealth_stats", "long.stealth stats", "int"),
    ("unarmed_stats", "long.unarmed stats", "int"),
    ("strength", "long.strength", "int"),
    ("stats_randomise", "long.stats randomise", "int"),
    ("armour_grade_raw", "long.armour grade", "int"),
    ("armour_upgrade_chance", "long.armour upgrade chance", "int"),
]


# --- Utilidades --------------------------------------------------------------
def slug(text: str) -> str:
    """'Heavy Weapons' -> 'heavy_weapons' (ASCII, estable)."""
    norm = unicodedata.normalize("NFKD", text)
    norm = "".join(c for c in norm if not unicodedata.combining(c))
    out = []
    for c in norm.lower():
        out.append(c if c.isalnum() and c.isascii() else "_")
    return "_".join(p for p in "".join(out).split("_") if p)


def read_csv(path: Path) -> list[dict]:
    with path.open(encoding="utf-8", errors="replace", newline="") as fh:
        return list(csv.DictReader(fh))


def source_files(dumps: Path, filename: str) -> list[tuple[str, Path]]:
    """[(fuente, ruta)] en orden de fusion: base primero, luego MOD_ORDER."""
    entries = [(BASE_SOURCE, dumps / filename)]
    for label, folder in MOD_ORDER:
        entries.append((label, dumps / "mods" / folder / filename))
    return entries


def strid_key(strid: str) -> tuple[int, str]:
    head = strid.split("-", 1)[0]
    try:
        return (int(head), strid)
    except ValueError:
        return (10 ** 9, strid)


def merge_sources(sources: list[tuple[str, Path]],
                  warnings: list[str]) -> OrderedDict:
    """Fusiona registros por `strid`, campo a campo.

    Devuelve strid -> {name, sources, fields: {columna: (valor, fuente)},
    diffs: [{column, before, after, source}]}.
    """
    merged: OrderedDict = OrderedDict()
    for source, path in sources:
        if not path.exists():
            warnings.append(f"falta {path} (se omite)")
            continue
        for row in read_csv(path):
            strid = (row.get("strid") or "").strip()
            if not strid:
                warnings.append(f"{source}: fila sin strid ({row.get('name')!r})")
                continue
            rec = merged.setdefault(strid, {
                "name": "", "sources": [], "fields": {}, "diffs": [],
            })
            if source not in rec["sources"]:
                rec["sources"].append(source)
            name = (row.get("name") or "").strip()
            if name and not rec["name"]:
                rec["name"] = name
            for column, raw in row.items():
                if column in META_COLUMNS:
                    continue
                value = (raw or "").strip()
                if value == "":
                    continue
                previous = rec["fields"].get(column)
                if previous is not None and previous[0] != value:
                    rec["diffs"].append({
                        "column": column,
                        "before": previous[0],
                        "after": value,
                        "source": source,
                    })
                rec["fields"][column] = (value, source)
    return merged


def assign_ids(items: list[dict], prefix: str, warnings: list[str]) -> None:
    """Asigna `id` unico en el sitio; ordena por (name, strid) antes de llamar."""
    used: set[str] = set()
    suffixed = []
    for item in items:
        base = slug(item["name"]) or f"{prefix}_{slug(item['strid'])}"
        candidate = base
        n = 1
        while candidate in used:
            n += 1
            candidate = f"{base}_{n}"
        if n > 1:
            suffixed.append(candidate)
        used.add(candidate)
        item["id"] = candidate
    if suffixed:
        warnings.append(
            f"{prefix}: {len(suffixed)} nombres repetidos llevan sufijo (_2, _3...): "
            + ", ".join(suffixed[:5]) + ("..." if len(suffixed) > 5 else ""))


def number(raw: str, kind: str, warnings: list[str], where: str):
    try:
        if kind == "bool":
            return raw == "1"
        if kind == "int":
            return int(float(raw))
        return round(float(raw), ROUND)
    except ValueError:
        warnings.append(f"{where}: valor no numerico {raw!r}")
        return None


def parse_refs(raw: str) -> list[str]:
    """'a|1|2|3;b|4|5|6' -> ['a', 'b'] (solo el strid de cada trozo)."""
    out = []
    for chunk in (raw or "").split(";"):
        chunk = chunk.strip()
        if chunk:
            out.append(chunk.split("|")[0].strip())
    return out


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=1, ensure_ascii=False)
    path.write_text(text + "\n", encoding="utf-8")


def with_id_first(entry: dict) -> dict:
    """Reordena la entrada para que `id` y la procedencia vayan delante."""
    ordered = {}
    for key in ("id", "name", "strid", "source", "sources"):
        if key in entry:
            ordered[key] = entry[key]
    for key, value in entry.items():
        if key not in ordered:
            ordered[key] = value
    return ordered


# --- skills.json -------------------------------------------------------------
def skill_fields(dumps: Path, warnings: list[str]) -> tuple[list[str], list[str]]:
    """Devuelve (campos del esquema actual, campos legacy de otros builds).

    El esquema actual es el de `stats.csv` de base. Los ficheros de mods pueden
    traer columnas de mas (Dialogue.mod: build viejo, 17 campos): se apartan.
    """
    base_header = list(read_csv(dumps / STATS_FILE)[0].keys())
    base_floats = [c[len("float."):] for c in base_header if c.startswith("float.")]
    extra = OrderedDict()
    for source, path in source_files(dumps, STATS_FILE):
        if not path.exists():
            continue
        for column in read_csv(path)[0].keys():
            if column.startswith(("float.", "long.")) and \
                    column not in {f"float.{f}" for f in base_floats}:
                extra.setdefault(column, source)
    if extra:
        warnings.append(
            f"{len(extra)} columnas de un build viejo del editor ignoradas "
            f"(ver meta.legacy_fields): " + ", ".join(list(extra)[:4]) + ", ...")
    return base_floats, list(extra)


def build_skills(fields: list[str]) -> list[dict]:
    missing = [f for f in fields if f not in SKILL_CLASS]
    unknown = [f for f in SKILL_CLASS if f not in fields]
    if missing or unknown:
        raise SystemExit(
            f"ERROR: SKILL_CLASS no cubre el volcado (faltan={missing}, sobran={unknown})")
    skills = []
    for field in fields:
        familia, tipo = SKILL_CLASS[field]
        if FAMILIA_TIPO[familia] != tipo:
            raise SystemExit(f"ERROR: familia {familia} no es de tipo {tipo}")
        skills.append({
            "id": slug(field),
            "name": field,
            "familia": familia,
            "raw_field": f"float.{field}",
            "tipo": tipo,
        })
    return skills


def skills_doc(skills: list[dict], legacy: list[str]) -> dict:
    by_tipo = Counter(s["tipo"] for s in skills)
    by_familia = Counter(s["familia"] for s in skills)
    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_skills_json.py",
            "source": (
                "re/kenshi/dumps/stats.csv (typecode 25 = STATS) + "
                "mods/{rebirth,Newwworld,Dialogue}/stats.csv"
            ),
            "counts": {
                "skills": len(skills),
                "by_tipo": dict(sorted(by_tipo.items())),
                "by_familia": dict(sorted(by_familia.items())),
            },
            "familia_tipo": dict(sorted(FAMILIA_TIPO.items())),
            "field_types": {
                "raw_prefix": "float.",
                "value_type": "float",
                "declared_range": [0.0, DECLARED_MAX],
                "default_value": DEFAULT_VALUE,
            },
            "legacy_fields": legacy,
            "notes": [
                "una skill = una columna float.* de STATS; `raw_field` conserva el nombre exacto",
                "`familia` agrupa por tema y solo cuando el nombre del campo lo dice; si no, sin_clasificar",
                "`tipo` separa combate / atributo / no_combate / sin_clasificar",
                "no existe una skill de bloqueo: block_chance sale de `defence` (ver docs/m1-skills.md)",
                "`toughness2` es la columna real de toughness (el 2 viene del esquema del FCS)",
                "los campos de `legacy_fields` son de un build viejo del editor y NO se exportan",
                "no se copian descripciones de Kenshi: solo nombres de campo y numeros",
            ],
        },
        "skills": skills,
    }


# --- stat_presets.json -------------------------------------------------------
def build_presets(merged: OrderedDict, fields: list[str], skills: list[dict],
                  warnings: list[str]) -> tuple[list[dict], dict]:
    """Una entrada por strid fusionado, con las 33 skills (None si no hay dato)."""
    used_by = Counter(load_character_stats_refs(warnings))
    skill_ids = [s["id"] for s in skills]
    by_field = {s["raw_field"][len("float."):]: s["id"] for s in skills}

    presets = []
    for strid, rec in merged.items():
        values = {}
        missing = []
        out_of_range = []
        for field in fields:
            entry = rec["fields"].get(f"float.{field}")
            if entry is None:
                missing.append(field)
                continue
            value = number(entry[0], "float", warnings, f"{rec['name']} ({strid}) {field}")
            if value is None:
                missing.append(field)
                continue
            if value > DECLARED_MAX:
                out_of_range.append(field)
            values[by_field[field]] = value
        if missing:
            warnings.append(
                f"plantilla {rec['name']!r} ({strid}) sin {len(missing)} skills: "
                + ", ".join(missing[:5]) + ("..." if len(missing) > 5 else ""))
        presets.append({
            "name": rec["name"],
            "strid": strid,
            "source": rec["sources"][0],
            "sources": list(rec["sources"]),
            "values": dict(sorted(values.items())),
            "template_empty": bool(values) and all(
                v == DEFAULT_VALUE for v in values.values()),
            "out_of_range": sorted(by_field[f] for f in out_of_range),
        })

    presets.sort(key=lambda p: (p["name"].lower(), strid_key(p["strid"])))
    assign_ids(presets, "preset", warnings)
    for preset in presets:
        preset["used_by_characters"] = used_by.get(preset["strid"], 0)

    conflicts = []
    for strid, rec in merged.items():
        if len(rec["sources"]) < 2:
            continue
        diffs = [
            {"skill": by_field[d["column"][len("float."):]],
             "from": number(d["before"], "float", warnings, strid),
             "to": number(d["after"], "float", warnings, strid),
             "source": d["source"]}
            for d in rec["diffs"] if d["column"].startswith("float.")
        ]
        conflicts.append({
            "strid": strid,
            "name": rec["name"],
            "sources": list(rec["sources"]),
            "diffs": diffs,
        })
    conflicts.sort(key=lambda c: strid_key(c["strid"]))

    by_source = Counter()
    for rec in merged.values():
        by_source[rec["sources"][0]] += 1

    records_by_source = Counter()
    for source, path in source_files(ROOT / "re" / "kenshi" / "dumps", STATS_FILE):
        if path.exists():
            records_by_source[source] = len(read_csv(path))

    all_values = [v for p in presets for v in p["values"].values()]
    by_skill = {}
    for skill_id in skill_ids:
        vals = [p["values"][skill_id] for p in presets if skill_id in p["values"]]
        if vals:
            by_skill[skill_id] = {"min": min(vals), "max": max(vals)}

    stats = {
        "conflicts": conflicts,
        "by_source": dict(sorted(by_source.items())),
        "records_by_source": dict(sorted(records_by_source.items())),
        "by_skill": dict(sorted(by_skill.items())),
        "records_read": sum(records_by_source.values()),
        "range": (min(all_values), max(all_values)) if all_values else (None, None),
        "linked_characters": sum(used_by.values()),
    }
    return [with_id_first(p) for p in presets], stats


def load_character_stats_refs(warnings: list[str]) -> list[str]:
    """strids de STATS referenciados por `ref.stats` de CHARACTER (fusionado)."""
    sources = source_files(ROOT / "re" / "kenshi" / "dumps", CHARACTER_FILE)
    merged = merge_sources(sources, warnings)
    out = []
    for rec in merged.values():
        entry = rec["fields"].get("ref.stats")
        if entry is None:
            continue
        refs = parse_refs(entry[0])
        if refs:
            out.append(refs[0])
    return out


def presets_doc(presets: list[dict], stats: dict, skills: list[dict]) -> dict:
    outliers = [
        {"preset": p["id"], "skills": p["out_of_range"]}
        for p in presets if p["out_of_range"]
    ]
    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_skills_json.py",
            "source": (
                "re/kenshi/dumps/stats.csv + mods/*/stats.csv (typecode 25 = STATS)"
            ),
            "counts": {
                "records_read": stats["records_read"],
                "after_merge": len(presets),
                "by_source": stats["by_source"],
                "records_by_source": stats["records_by_source"],
                "merged_from_several": sum(1 for p in presets if len(p["sources"]) > 1),
                "templates_empty": sum(1 for p in presets if p["template_empty"]),
                "presets_with_out_of_range": len(outliers),
                "values_out_of_range": sum(len(p["out_of_range"]) for p in presets),
                "linked_characters": stats["linked_characters"],
            },
            "merge": {
                "order": [BASE_SOURCE] + MOD_LABELS,
                "rule": (
                    "por strid, campo a campo; celda vacia = sin cambio (no cero); "
                    "gana el ultimo fichero que define el campo"
                ),
                "conflicts": stats["conflicts"],
            },
            "skills": [s["id"] for s in skills],
            "value_range": {
                "min": stats["range"][0],
                "max": stats["range"][1],
                "declared": [0.0, DECLARED_MAX],
                "default": DEFAULT_VALUE,
                "by_skill": stats["by_skill"],
            },
            "outliers": outliers,
            "notes": [
                "una entrada por strid: base y mods se fusionan, no se duplican",
                "`template_empty` = las 33 skills en el valor por defecto (1.0); es una plantilla sin asignar",
                "`out_of_range` lista las skills > 100 (mods de trampa); el valor se conserva sin recortar",
                "`used_by_characters` = plantillas CHARACTER cuyo ref.stats apunta a esta (0 = nadie la usa)",
                "`source` es el primer fichero que trae el registro; `sources` todos los que lo tocan",
                "`values` usa los ids de skills.json; una skill ausente significa dato no presente",
            ],
        },
        "presets": presets,
    }


# --- race_stats.json ---------------------------------------------------------
def build_races(dumps: Path, warnings: list[str]) -> tuple[list[dict], dict]:
    sources = source_files(dumps, RACE_FILE)
    merged = merge_sources(sources, warnings)
    records_by_source = {
        source: len(read_csv(path)) for source, path in sources if path.exists()
    }
    races = []
    for strid, rec in merged.items():
        where = f"{rec['name']} ({strid})"
        entry = {"name": rec["name"], "strid": strid,
                 "source": rec["sources"][0], "sources": list(rec["sources"])}
        for key, column, kind in RACE_FIELDS:
            raw = rec["fields"].get(column)
            entry[key] = None if raw is None else number(raw[0], kind, warnings, where)
        good = []
        for i in range(7):
            raw = rec["fields"].get(f"long.stats good{i}")
            if raw is not None:
                good.append(number(raw[0], "int", warnings, where))
        bad = []
        for i in range(10):
            raw = rec["fields"].get(f"long.stats bad{i}")
            if raw is not None:
                bad.append(number(raw[0], "int", warnings, where))
        entry["stats_good_raw"] = good
        entry["stats_bad_raw"] = bad
        races.append(entry)
    races.sort(key=lambda r: (r["name"].lower(), strid_key(r["strid"])))
    assign_ids(races, "race", warnings)
    return [with_id_first(r) for r in races], dict(sorted(records_by_source.items()))


def build_characters(dumps: Path, races: list[dict], presets: list[dict],
                     warnings: list[str]) -> tuple[list[dict], dict, int]:
    sources = source_files(dumps, CHARACTER_FILE)
    merged = merge_sources(sources, warnings)
    records_by_source = {
        source: len(read_csv(path)) for source, path in sources if path.exists()
    }
    race_id = {r["strid"]: r["id"] for r in races}
    preset_id = {p["strid"]: p["id"] for p in presets}
    characters = []
    linked = 0
    for strid, rec in merged.items():
        where = f"{rec['name']} ({strid})"
        entry = {"name": rec["name"], "strid": strid,
                 "source": rec["sources"][0], "sources": list(rec["sources"])}
        for key, column, kind in CHARACTER_FIELDS:
            raw = rec["fields"].get(column)
            entry[key] = None if raw is None else number(raw[0], kind, warnings, where)

        stats_ref = rec["fields"].get("ref.stats")
        entry["stats_ref_raw"] = stats_ref[0] if stats_ref else ""
        preset = None
        if stats_ref:
            refs = parse_refs(stats_ref[0])
            if refs:
                preset = preset_id.get(refs[0])
                if preset is None:
                    warnings.append(f"{where}: ref.stats {refs[0]} no resuelve a una plantilla")
            if len(refs) > 1:
                warnings.append(f"{where}: ref.stats con {len(refs)} referencias (se usa la primera)")
        entry["stats_preset"] = preset
        if preset:
            linked += 1

        race_ref = rec["fields"].get("ref.race")
        entry["race_ref_raw"] = race_ref[0] if race_ref else ""
        race_ids = []
        for ref in parse_refs(entry["race_ref_raw"]):
            rid = race_id.get(ref)
            if rid is None:
                warnings.append(f"{where}: ref.race {ref} no resuelve a una raza")
            else:
                race_ids.append(rid)
        entry["race_ids"] = race_ids
        characters.append(entry)

    characters.sort(key=lambda c: (c["name"].lower(), strid_key(c["strid"])))
    assign_ids(characters, "character", warnings)
    return ([with_id_first(c) for c in characters],
            dict(sorted(records_by_source.items())), linked)


def race_stats_doc(races: list[dict], characters: list[dict],
                   race_records: dict, char_records: dict, linked: int) -> dict:
    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_skills_json.py",
            "source": (
                "re/kenshi/dumps/type_7.csv (typecode 7 = RACE) y "
                "re/kenshi/dumps/squads.csv (typecode 1 = CHARACTER; el nombre del "
                "fichero miente) + los mismos en mods/*/"
            ),
            "counts": {
                "races": len(races),
                "race_records_read": sum(race_records.values()),
                "race_records_by_source": race_records,
                "characters": len(characters),
                "character_records_read": sum(char_records.values()),
                "character_records_by_source": char_records,
                "characters_with_stats_ref": sum(
                    1 for c in characters if c["stats_preset"]),
                "characters_with_race_ref": sum(
                    1 for c in characters if c["race_ids"]),
            },
            "merge": {"order": [BASE_SOURCE] + MOD_LABELS,
                      "rule": "por strid, campo a campo; celda vacia = sin cambio"},
            "character_fields": {
                "combat_stats": "nivel base de las skills de combate cuando la plantilla no tiene stats_preset",
                "ranged_stats": "idem para las skills de rango",
                "stealth_stats": "idem para sigilo",
                "unarmed_stats": "idem para desarmado y esquiva",
                "strength": "idem para fuerza",
                "stats_randomise": "margen +/- que se sortea sobre ese nivel (0 = sin sorteo)",
                "stats_preset": "id de stat_presets.json resuelto desde ref.stats (null si no hay)",
                "armour_grade_raw": "enum ArmourRarity sin tabla; solo el entero",
                "armour_upgrade_chance": "0-100, probabilidad de subir un grado la armadura",
            },
            "enums": {
                "heal_stat_raw": "StatsEnumerated sin tabla: no se traduce a nombre",
                "stats_good_raw": "lista de StatsEnumerated (mejor); valores crudos 0-16",
                "stats_bad_raw": "lista de StatsEnumerated (peor); valores crudos 0-10",
                "armour_grade_raw": "ArmourRarity crudo 0-5, orden no verificado",
            },
            "notes": [
                "RACE y CHARACTER se fusionan por strid igual que STATS",
                "los multiplicadores de RACE son los del catalogo (`race_multipliers`)",
                "`extra_attack_slots` se suma al maximo global de atacantes simultaneos",
                "`combat_move_speed_mult` es la velocidad de combate (1.0 = humano)",
                "`speed_min_skill`/`speed_max_skill` son la velocidad de carrera a athletics minimo y maximo",
                "CHARACTER no trae stats completas: trae niveles y la referencia a una plantilla STATS",
                "las referencias (ref.stats, ref.race) se resuelven a ids; el crudo se conserva",
                "no se copian descripciones de Kenshi: solo numeros y enums crudos",
            ],
        },
        "races": races,
        "characters": characters,
    }


# --- main --------------------------------------------------------------------
ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    dumps = ROOT / "re" / "kenshi" / "dumps"
    out = ROOT / "game" / "data"

    for need in (STATS_FILE, RACE_FILE, CHARACTER_FILE):
        if not (dumps / need).exists():
            print(f"ERROR: falta {dumps / need}")
            print("       los volcados no van en git; ver docs/kenshi-datos.md")
            return 2

    warnings: list[str] = []

    fields, legacy = skill_fields(dumps, warnings)
    skills = build_skills(fields)
    skills_document = skills_doc(skills, legacy)

    stats_merged = merge_sources(source_files(dumps, STATS_FILE), warnings)
    presets, stats = build_presets(stats_merged, fields, skills, warnings)

    races, race_records = build_races(dumps, warnings)
    characters, char_records, linked = build_characters(dumps, races, presets, warnings)

    write_json(out / "skills.json", skills_document)
    write_json(out / "stat_presets.json", presets_doc(presets, stats, skills))
    write_json(out / "race_stats.json",
               race_stats_doc(races, characters, race_records, char_records, linked))

    print(f"{len(skills)} skills -> {out / 'skills.json'}")
    print("  por familia:", ", ".join(
        f"{k}={v}" for k, v in sorted(Counter(s['familia'] for s in skills).items())))
    print("  por tipo:", ", ".join(
        f"{k}={v}" for k, v in sorted(Counter(s['tipo'] for s in skills).items())))
    print(f"{len(presets)} plantillas -> {out / 'stat_presets.json'} "
          f"({stats['records_read']} registros leidos, "
          f"{len(stats['conflicts'])} colisiones base/mod resueltas)")
    print(f"  rango de valores: {stats['range'][0]} .. {stats['range'][1]}")
    print(f"  con valores > {DECLARED_MAX:g}: "
          + (", ".join(f"{p['id']}={p['out_of_range']}" for p in presets if p["out_of_range"])
             or "ninguna"))
    print(f"  plantillas vacias (todo {DEFAULT_VALUE:g}): "
          + (", ".join(p["id"] for p in presets if p["template_empty"]) or "ninguna"))
    print(f"{len(races)} razas y {len(characters)} plantillas de PNJ -> "
          f"{out / 'race_stats.json'}")
    print(f"  plantillas de PNJ con stats_preset: {sum(1 for c in characters if c['stats_preset'])}"
          f" ({linked} referencias)")
    if warnings:
        print(f"AVISOS ({len(warnings)}):")
        for w in warnings:
            print("  -", w)
    else:
        print("sin avisos")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
