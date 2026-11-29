#!/usr/bin/env python3
"""validate_skills.py - valida los JSON de skills y stats (M1).

Comprueba `game/data/skills.json`, `game/data/stat_presets.json` y
`game/data/race_stats.json`:

  * JSON legible, sin NaN/Infinity, y forma de nivel superior (`meta` + lista).
  * Campos obligatorios, tipos y rangos.
  * `id` unico y en formato slug, `name` no vacio.
  * Coherencia con `skills.json`: `raw_field` -> `id`, ids de `values`, orden de
    `meta.skills`, minimos y maximos por skill.
  * Rangos 0-100 salvo valores declarados en `meta.outliers` (mods de trampa).
  * `template_empty` = todas las skills en 1.0.
  * Cruce con `race_stats.json`: `stats_preset` y `race_ids` resuelven, y
    `used_by_characters` cuadra con las plantillas que las referencian.

Uso:

    python scripts/validate_skills.py
    python scripts/validate_skills.py --skills ruta.json --presets ruta.json --races ruta.json
    python scripts/validate_skills.py --selftest

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo. Con
`--selftest` prueba 15 casos negativos sobre copias en memoria (y un JSON con
NaN) y sale 0 solo si el validador los detecta todos.

Sin dependencias: solo la libreria estandar.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import re
import sys
import tempfile
from collections import Counter
from pathlib import Path

SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")
RAW_FIELD_RE = re.compile(r"^float\.[a-z0-9 ]+$")

# Copia independiente del mapa del exportador: si uno de los dos cambia sin el
# otro, el validador lo delata (meta.familia_tipo y cada skill).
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
TIPOS = set(FAMILIA_TIPO.values())

DEFAULT_VALUE = 1.0
DECLARED_MAX = 100.0

MERGE_ORDER = ["gamedata.base", "rebirth.mod", "Newwworld.mod", "Dialogue.mod"]

SKILL_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "familia": ("str", True),
    "raw_field": ("str", True),
    "tipo": ("str", True),
}

PRESET_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("str", True),
    "sources": ("list", True),
    "values": ("dict", True),
    "template_empty": ("bool", True),
    "out_of_range": ("list", True),
    "used_by_characters": ("int", True),
}

RACE_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("str", True),
    "sources": ("list", True),
    "is_robot": ("bool", True),
    "self_healing": ("bool", True),
    "playable": ("bool", True),
    "combat_move_speed_mult": ("number", True),
    "dexterity_mult": ("number", True),
    "strength_mult": ("number", True),
    "extra_attack_slots": ("int", True),
    "speed_min_skill": ("int", True),
    "speed_max_skill": ("int", True),
    "heal_stat_raw": ("int", True),
    "max_blood": ("number", True),
    "min_blood": ("number", True),
    "bleed_rate": ("number", True),
    "hunger_rate": ("number", True),
    "stats_good_raw": ("list", True),
    "stats_bad_raw": ("list", True),
}

CHARACTER_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("str", True),
    "sources": ("list", True),
    "combat_stats": ("int", True),
    "ranged_stats": ("int", True),
    "stealth_stats": ("int", True),
    "unarmed_stats": ("int", True),
    "strength": ("int", True),
    "stats_randomise": ("int", True),
    "armour_grade_raw": ("int", True),
    "armour_upgrade_chance": ("int", True),
    "stats_ref_raw": ("str", True),
    "stats_preset": ("str|null", True),
    "race_ref_raw": ("str", True),
    "race_ids": ("list", True),
}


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
    if kind == "str|null":
        return value is None or isinstance(value, str)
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
    ok = True
    for field, (kind, required) in schema.items():
        if field not in entry:
            if required:
                report.error(where, f"falta el campo obligatorio '{field}'")
                ok = False
            continue
        if not check_type(entry[field], kind):
            report.error(where, f"'{field}' deberia ser {kind}, "
                                f"es {type(entry[field]).__name__}")
            ok = False
    unknown = sorted(set(entry) - set(schema))
    if unknown:
        report.warn(where, f"campos no declarados en el esquema: {unknown}")
    return ok


def check_list_meta(doc: dict, key: str, label: str, report: Report) -> list | None:
    if not isinstance(doc, dict):
        report.error(label, "el JSON de nivel superior deberia ser un objeto")
        return None
    meta = doc.get("meta")
    if not isinstance(meta, dict):
        report.error(label, "falta el objeto 'meta'")
        return None
    for field in ("version", "generated_by", "source"):
        if field not in meta:
            report.error(label, f"meta sin '{field}'")
    entries = doc.get(key)
    if not isinstance(entries, list):
        report.error(label, f"falta la lista '{key}'")
        return None
    return entries


def check_ids(entries: list[dict], label: str, report: Report) -> list[str]:
    seen: dict[str, int] = {}
    order = []
    for entry in entries:
        ident = entry.get("id")
        if not isinstance(ident, str):
            continue
        if not SLUG_RE.match(ident):
            report.error(label, f"id no es slug ASCII: {ident!r}")
        seen[ident] = seen.get(ident, 0) + 1
        order.append(ident)
    dupes = sorted(k for k, v in seen.items() if v > 1)
    if dupes:
        report.error(label, f"id duplicado(s): {dupes}")
    return order


def check_sources(entry: dict, where: str, report: Report) -> None:
    sources = entry.get("sources")
    source = entry.get("source")
    if not isinstance(sources, list) or not sources:
        report.error(where, "sources vacio")
        return
    for s in sources:
        if s not in MERGE_ORDER:
            report.error(where, f"fuente desconocida en sources: {s!r}")
    if source != sources[0]:
        report.error(where, f"source={source!r} no es sources[0]={sources[0]!r}")
    if len(set(sources)) != len(sources):
        report.error(where, "sources tiene repetidos")


# --- skills.json -------------------------------------------------------------
def validate_skills(doc: dict, report: Report) -> list[str]:
    skills = check_list_meta(doc, "skills", "skills.json", report)
    if skills is None:
        return []
    meta = doc["meta"]
    if meta.get("counts", {}).get("skills") != len(skills):
        report.error("skills.json", f"meta.counts.skills no cuadra con {len(skills)}")
    familia_tipo = meta.get("familia_tipo")
    if familia_tipo != FAMILIA_TIPO:
        report.error("skills.json", "meta.familia_tipo no coincide con el mapa esperado")

    names: dict[str, int] = {}
    raw_fields: dict[str, int] = {}
    used_ids = []
    for i, skill in enumerate(skills):
        where = f"skills[{i}]"
        if not isinstance(skill, dict):
            report.error(where, f"no es un objeto: {type(skill).__name__}")
            continue
        where = f"skills[{i}] '{skill.get('id', '?')}'"
        structural = check_fields(skill, SKILL_FIELDS, where, report)
        finite_values(skill, "skill", report, where)
        if not structural:
            continue
        ident = skill["id"]
        name = skill["name"]
        familia = skill["familia"]
        tipo = skill["tipo"]
        raw = skill["raw_field"]
        used_ids.append(ident)
        names[name] = names.get(name, 0) + 1
        raw_fields[raw] = raw_fields.get(raw, 0) + 1
        if not name.strip():
            report.error(where, "name vacio")
        if not RAW_FIELD_RE.match(raw):
            report.error(where, f"raw_field no es 'float.<campo>': {raw!r}")
        elif SLUG_RE.match(ident) and ident != slug(raw[len("float."):]):
            report.error(where, f"id={ident!r} no es el slug de raw_field={raw!r}")
        if familia not in FAMILIA_TIPO:
            report.error(where, f"familia desconocida: {familia!r}")
        elif tipo not in TIPOS:
            report.error(where, f"tipo desconocido: {tipo!r}")
        elif FAMILIA_TIPO[familia] != tipo:
            report.error(where, f"familia {familia!r} deberia ser tipo "
                                f"{FAMILIA_TIPO[familia]!r}, no {tipo!r}")

    for column, seen in (("id", Counter(used_ids)), ("name", Counter(names)),
                         ("raw_field", Counter(raw_fields))):
        dupes = sorted(k for k, v in seen.items() if v > 1)
        if dupes:
            report.error("skills.json", f"{column} duplicado(s): {dupes}")

    by_tipo = Counter(s.get("tipo") for s in skills if isinstance(s, dict))
    if meta.get("counts", {}).get("by_tipo") != dict(sorted(by_tipo.items())):
        report.error("skills.json", "meta.counts.by_tipo no cuadra")
    return used_ids


def slug(text: str) -> str:
    out = []
    for c in text.lower():
        out.append(c if c.isalnum() and c.isascii() else "_")
    return "_".join(p for p in "".join(out).split("_") if p)


def strid_ok(strid: str) -> bool:
    """Los strid del volcado son heterogeneos ('107-gamedata.base',
    'GENERATION_TEMPLATE_CHARACTER', '10526-Dialogue (10).mod'): solo se
    rechazan los vacios y los que traerian separadores de referencias."""
    return bool(strid.strip()) and not any(ch in strid for ch in "|;")


# --- stat_presets.json -------------------------------------------------------
def validate_presets(doc: dict, skill_ids: list[str], report: Report) -> list[dict]:
    presets = check_list_meta(doc, "presets", "stat_presets.json", report)
    if presets is None:
        return []
    meta = doc["meta"]
    counts = meta.get("counts")
    if not isinstance(counts, dict):
        report.error("stat_presets.json", "falta meta.counts")
        counts = {}
    if counts.get("after_merge") != len(presets):
        report.error("stat_presets.json",
                     f"meta.counts.after_merge no cuadra con {len(presets)}")
    if meta.get("skills") != skill_ids:
        report.error("stat_presets.json", "meta.skills no coincide con skills.json (ids u orden)")

    merge = meta.get("merge")
    if not isinstance(merge, dict) or merge.get("order") != MERGE_ORDER:
        report.error("stat_presets.json", f"meta.merge.order deberia ser {MERGE_ORDER}")
    conflicts = merge.get("conflicts", []) if isinstance(merge, dict) else []
    if not isinstance(conflicts, list):
        report.error("stat_presets.json", "meta.merge.conflicts no es una lista")
        conflicts = []

    outliers = meta.get("outliers")
    if not isinstance(outliers, list):
        report.error("stat_presets.json", "falta meta.outliers")
        outliers = []
    declared = {}
    for item in outliers:
        if not isinstance(item, dict) or not isinstance(item.get("skills"), list):
            report.error("stat_presets.json", f"outlier mal formado: {item!r}")
            continue
        declared[item.get("preset")] = set(item["skills"])

    ids = check_ids(presets, "stat_presets.json", report)
    strids = {}
    per_skill: dict[str, list[float]] = {s: [] for s in skill_ids}
    total_out_of_range = 0
    templates_empty = 0
    used_by_sum = 0
    names = {}

    for i, preset in enumerate(presets):
        where = f"presets[{i}]"
        if not isinstance(preset, dict):
            report.error(where, f"no es un objeto: {type(preset).__name__}")
            continue
        where = f"presets[{i}] '{preset.get('id', '?')}'"
        structural = check_fields(preset, PRESET_FIELDS, where, report)
        finite_values(preset, "preset", report, where)
        if not structural:
            continue
        names[preset["name"]] = names.get(preset["name"], 0) + 1
        if not preset["name"].strip():
            report.error(where, "name vacio")
        if not strid_ok(preset["strid"]):
            report.error(where, f"strid con formato raro: {preset['strid']!r}")
        if preset["strid"] in strids:
            report.error(where, f"strid repetido: {preset['strid']!r}")
        strids[preset["strid"]] = preset["id"]
        check_sources(preset, where, report)

        values = preset["values"]
        bad_keys = sorted(set(values) - set(skill_ids))
        if bad_keys:
            report.error(where, f"values con skills que no existen: {bad_keys}")
        missing = [s for s in skill_ids if s not in values]
        if missing:
            report.error(where, f"values sin {len(missing)} skills: {missing[:5]}")
        for key, value in values.items():
            if not check_type(value, "number"):
                report.error(where, f"values['{key}'] no es numerico: {value!r}")
                continue
            if value < 0:
                report.error(where, f"values['{key}']={value} es negativo")
            if value > DECLARED_MAX:
                total_out_of_range += 1
                if key not in preset["out_of_range"]:
                    report.error(where, f"values['{key}']={value} > {DECLARED_MAX:g} "
                                        "y no esta en out_of_range")
            if key in per_skill:
                per_skill[key].append(value)

        for key in preset["out_of_range"]:
            if key not in values:
                report.error(where, f"out_of_range menciona '{key}', que no esta en values")
            elif values[key] <= DECLARED_MAX:
                report.error(where, f"out_of_range incluye '{key}'={values[key]} (<= {DECLARED_MAX:g})")
        if preset["out_of_range"] and preset["id"] not in declared:
            report.error(where, "tiene out_of_range pero no aparece en meta.outliers")
        elif preset["id"] in declared and not set(preset["out_of_range"]).issubset(declared[preset["id"]]):
            report.error(where, "out_of_range no coincide con meta.outliers")
        elif not preset["out_of_range"] and preset["id"] in declared:
            report.error(where, "aparece en meta.outliers pero no tiene out_of_range")

        expected_empty = bool(values) and all(v == DEFAULT_VALUE for v in values.values())
        if preset["template_empty"] != expected_empty:
            report.error(where, f"template_empty={preset['template_empty']} pero "
                                f"las skills {'son' if expected_empty else 'no son'} todo {DEFAULT_VALUE:g}")
        templates_empty += bool(preset["template_empty"])

        if preset["used_by_characters"] < 0:
            report.error(where, "used_by_characters negativo")
        used_by_sum += preset["used_by_characters"]

    if counts.get("values_out_of_range") != total_out_of_range:
        report.error("stat_presets.json", "meta.counts.values_out_of_range no cuadra")
    if counts.get("presets_with_out_of_range") != len(declared):
        report.error("stat_presets.json", "meta.counts.presets_with_out_of_range no cuadra")
    if counts.get("templates_empty") != templates_empty:
        report.error("stat_presets.json", "meta.counts.templates_empty no cuadra")

    by_source = counts.get("by_source")
    if isinstance(by_source, dict):
        if sum(by_source.values()) != counts.get("after_merge"):
            report.error("stat_presets.json",
                         "meta.counts.by_source no suma after_merge (fuente primaria por registro)")
        real = Counter(p["source"] for p in presets if isinstance(p, dict))
        if dict(sorted(by_source.items())) != dict(sorted(real.items())):
            report.error("stat_presets.json", "meta.counts.by_source no cuadra con los registros")
        if counts.get("after_merge", 0) > counts.get("records_read", 0):
            report.error("stat_presets.json", "after_merge > records_read")
        merged_many = sum(1 for p in presets if len(p.get("sources", [])) > 1)
        if counts.get("merged_from_several") != merged_many:
            report.error("stat_presets.json", "meta.counts.merged_from_several no cuadra")
    else:
        report.error("stat_presets.json", "falta meta.counts.by_source")

    records_by_source = counts.get("records_by_source")
    if isinstance(records_by_source, dict):
        if sum(records_by_source.values()) != counts.get("records_read"):
            report.error("stat_presets.json",
                         "meta.counts.records_by_source no suma records_read")
        for source in records_by_source:
            if source not in MERGE_ORDER:
                report.error("stat_presets.json",
                             f"records_by_source con fuente desconocida: {source!r}")
    else:
        report.error("stat_presets.json", "falta meta.counts.records_by_source")

    # Conflictos: strid conocido, con varias fuentes y diferencias reales.
    for conflict in conflicts:
        if not isinstance(conflict, dict):
            report.error("stat_presets.json", f"conflicto mal formado: {conflict!r}")
            continue
        strid = conflict.get("strid")
        if strid not in strids:
            report.error("stat_presets.json", f"conflicto sobre strid desconocido: {strid!r}")
        if len(conflict.get("sources", [])) < 2:
            report.error("stat_presets.json", f"conflicto {strid!r} con menos de 2 fuentes")
        diffs = conflict.get("diffs")
        if not isinstance(diffs, list) or not diffs:
            report.error("stat_presets.json", f"conflicto {strid!r} sin diferencias")
            continue
        for diff in diffs:
            if diff.get("skill") not in skill_ids:
                report.error("stat_presets.json",
                             f"conflicto {strid!r}: skill desconocida {diff.get('skill')!r}")
            if diff.get("from") == diff.get("to"):
                report.error("stat_presets.json",
                             f"conflicto {strid!r}: 'from' y 'to' son iguales")

    # value_range: extremos y min/max por skill calculados de los datos.
    value_range = meta.get("value_range")
    if not isinstance(value_range, dict):
        report.error("stat_presets.json", "falta meta.value_range")
    else:
        all_values = [v for p in presets if isinstance(p, dict)
                      for v in p.get("values", {}).values()
                      if isinstance(v, (int, float))]
        if not all_values:
            report.error("stat_presets.json", "sin valores numericos")
        else:
            if value_range.get("min") != min(all_values):
                report.error("stat_presets.json", "meta.value_range.min no cuadra")
            if value_range.get("max") != max(all_values):
                report.error("stat_presets.json", "meta.value_range.max no cuadra")
        by_skill = value_range.get("by_skill")
        if not isinstance(by_skill, dict):
            report.error("stat_presets.json", "meta.value_range.by_skill no es un objeto")
        else:
            if sorted(by_skill) != sorted(skill_ids):
                report.error("stat_presets.json", "by_skill no cubre todas las skills")
            for key, vals in per_skill.items():
                entry = by_skill.get(key)
                if not vals or not isinstance(entry, dict):
                    continue
                if entry.get("min") != min(vals) or entry.get("max") != max(vals):
                    report.error("stat_presets.json",
                                 f"by_skill['{key}'] no cuadra con los datos ({min(vals)}..{max(vals)})")

    if counts.get("linked_characters") != used_by_sum:
        report.error("stat_presets.json",
                     "meta.counts.linked_characters no cuadra con used_by_characters")
    return [p for p in presets if isinstance(p, dict)]


# --- race_stats.json ---------------------------------------------------------
def validate_race_stats(doc: dict, skill_ids: list[str], presets: list[dict],
                        report: Report) -> None:
    if not isinstance(doc, dict):
        report.error("race_stats.json", "el JSON de nivel superior deberia ser un objeto")
        return
    meta = doc.get("meta")
    if not isinstance(meta, dict):
        report.error("race_stats.json", "falta el objeto 'meta'")
        meta = {}
    for field in ("version", "generated_by", "source"):
        if field not in meta:
            report.error("race_stats.json", f"meta sin '{field}'")
    races = doc.get("races")
    characters = doc.get("characters")
    if not isinstance(races, list) or not isinstance(characters, list):
        report.error("race_stats.json", "faltan las listas 'races' y 'characters'")
        return
    counts = meta.get("counts", {})
    if not isinstance(counts, dict):
        counts = {}
        report.error("race_stats.json", "falta meta.counts")
    if counts.get("races") != len(races):
        report.error("race_stats.json", f"meta.counts.races no cuadra con {len(races)}")
    if counts.get("characters") != len(characters):
        report.error("race_stats.json", f"meta.counts.characters no cuadra con {len(characters)}")
    for prefix, entries in (("race", races), ("character", characters)):
        by_source = counts.get(f"{prefix}_records_by_source")
        total = counts.get(f"{prefix}_records_read")
        if isinstance(by_source, dict):
            if sum(by_source.values()) != total:
                report.error("race_stats.json",
                             f"meta.counts.{prefix}_records_by_source no suma {prefix}_records_read")
        else:
            report.error("race_stats.json",
                         f"falta meta.counts.{prefix}_records_by_source")
        if isinstance(total, int) and total < len(entries):
            report.error("race_stats.json",
                         f"meta.counts.{prefix}_records_read < registros fusionados")
    merge = meta.get("merge")
    if not isinstance(merge, dict) or merge.get("order") != MERGE_ORDER:
        report.error("race_stats.json", f"meta.merge.order deberia ser {MERGE_ORDER}")

    race_ids = set(check_ids(races, "races", report))
    for i, race in enumerate(races):
        where = f"races[{i}]"
        if not isinstance(race, dict):
            report.error(where, "no es un objeto")
            continue
        where = f"races[{i}] '{race.get('id', '?')}'"
        structural = check_fields(race, RACE_FIELDS, where, report)
        finite_values(race, "race", report, where)
        if not structural:
            continue
        if not race["name"].strip():
            report.error(where, "name vacio")
        if not strid_ok(race["strid"]):
            report.error(where, f"strid con formato raro: {race['strid']!r}")
        check_sources(race, where, report)
        for key in ("combat_move_speed_mult", "dexterity_mult", "strength_mult"):
            if race[key] <= 0:
                report.error(where, f"{key}={race[key]} deberia ser > 0")
        if race["extra_attack_slots"] < 0:
            report.error(where, "extra_attack_slots negativo")
        if race["speed_min_skill"] > race["speed_max_skill"]:
            report.error(where, "speed_min_skill > speed_max_skill")
        if race["max_blood"] < race["min_blood"]:
            report.error(where, "max_blood < min_blood")
        for key in ("stats_good_raw", "stats_bad_raw"):
            for value in race[key]:
                if not check_type(value, "int") or value < 0:
                    report.error(where, f"{key} con valor no valido: {value!r}")

    preset_ids = {p["id"] for p in presets}
    used = Counter()
    char_ids = set(check_ids(characters, "characters", report))
    for i, char in enumerate(characters):
        where = f"characters[{i}]"
        if not isinstance(char, dict):
            report.error(where, "no es un objeto")
            continue
        where = f"characters[{i}] '{char.get('id', '?')}'"
        structural = check_fields(char, CHARACTER_FIELDS, where, report)
        finite_values(char, "character", report, where)
        if not structural:
            continue
        if not char["name"].strip():
            report.error(where, "name vacio")
        if not strid_ok(char["strid"]):
            report.error(where, f"strid con formato raro: {char['strid']!r}")
        check_sources(char, where, report)
        for key in ("combat_stats", "ranged_stats", "stealth_stats", "unarmed_stats",
                    "strength", "stats_randomise", "armour_grade_raw"):
            if char[key] < 0:
                report.error(where, f"{key} negativo: {char[key]}")
        if not 0 <= char["armour_upgrade_chance"] <= 100:
            report.error(where, "armour_upgrade_chance fuera de 0..100")
        preset = char["stats_preset"]
        if preset is not None:
            if preset not in preset_ids:
                report.error(where, f"stats_preset desconocido: {preset!r}")
            else:
                used[preset] += 1
        for rid in char["race_ids"]:
            if rid not in race_ids:
                report.error(where, f"race_ids con raza desconocida: {rid!r}")
        if char["stats_ref_raw"] and not preset:
            report.error(where, "tiene stats_ref_raw pero stats_preset es null")
        if char["race_ref_raw"] and not char["race_ids"]:
            report.warn(where, "tiene race_ref_raw pero no resolvio ninguna raza")

    linked = sum(1 for c in characters if isinstance(c, dict) and c.get("stats_preset"))
    if counts.get("characters_with_stats_ref") != linked:
        report.error("race_stats.json", "meta.counts.characters_with_stats_ref no cuadra")
    if counts.get("characters_with_race_ref") != sum(
            1 for c in characters if isinstance(c, dict) and c.get("race_ids")):
        report.error("race_stats.json", "meta.counts.characters_with_race_ref no cuadra")

    # Cruce con stat_presets.json: used_by_characters debe cuadrar.
    for preset in presets:
        if preset.get("used_by_characters") != used.get(preset.get("id"), 0):
            report.error("stat_presets.json",
                         f"used_by_characters de '{preset.get('id')}' no cuadra con "
                         f"race_stats.json ({used.get(preset.get('id'), 0)})")
    if char_ids & race_ids:
        report.warn("race_stats.json",
                    f"ids compartidos entre razas y PNJ (espacios distintos): "
                    f"{sorted(char_ids & race_ids)}")


def validate_docs(skills_doc, presets_doc, races_doc, report: Report) -> None:
    skill_ids = validate_skills(skills_doc, report) if skills_doc is not None else []
    presets = validate_presets(presets_doc, skill_ids, report) \
        if presets_doc is not None else []
    if races_doc is not None:
        validate_race_stats(races_doc, skill_ids, presets, report)


# --- resumen -----------------------------------------------------------------
def summarise(skills_doc, presets_doc, races_doc) -> None:
    if isinstance(skills_doc, dict):
        skills = skills_doc.get("skills", [])
        print(f"skills: {len(skills)}")
        for familia, n in sorted(Counter(s.get('familia') for s in skills).items()):
            print(f"   {familia:<16} {n}")
        for tipo, n in sorted(Counter(s.get('tipo') for s in skills).items()):
            print(f"   tipo {tipo:<11} {n}")
    if isinstance(presets_doc, dict):
        presets = presets_doc.get("presets", [])
        counts = presets_doc.get("meta", {}).get("counts", {})
        rng = presets_doc.get("meta", {}).get("value_range", {})
        print(f"plantillas: {len(presets)}  (de {counts.get('records_read')} registros, "
              f"{counts.get('merged_from_several')} fusionadas de varias fuentes)")
        print(f"   rango: {rng.get('min')} .. {rng.get('max')}  "
              f"(declarado {rng.get('declared')})")
        print(f"   vacias: {counts.get('templates_empty')}  "
              f"fuera de rango: {counts.get('values_out_of_range')} valores "
              f"en {counts.get('presets_with_out_of_range')} plantillas")
        print(f"   usadas por PNJ: {counts.get('linked_characters')}")
    if isinstance(races_doc, dict):
        races = races_doc.get("races", [])
        characters = races_doc.get("characters", [])
        print(f"razas: {len(races)}  plantillas de PNJ: {len(characters)}")


# --- selftest ----------------------------------------------------------------
def selftest(skills_doc: dict, presets_doc: dict, races_doc: dict) -> int:
    """15 negativos + 1 positivo. Sale 0 solo si el validador los detecta todos."""
    failures = 0

    def defend(name: str, fn) -> None:
        nonlocal failures
        report = Report()
        fn(copy.deepcopy(skills_doc), copy.deepcopy(presets_doc),
           copy.deepcopy(races_doc), report)
        if not report.errors:
            print(f"FALLA el caso negativo '{name}': el validador no vio nada")
            failures += 1
        else:
            print(f"ok negativo: {name} ({len(report.errors)} errores)")

    report = Report()
    validate_docs(copy.deepcopy(skills_doc), copy.deepcopy(presets_doc),
                  copy.deepcopy(races_doc), report)
    if report.errors:
        print(f"FALLA el caso positivo: {report.errors[:3]}")
        failures += 1
    else:
        print("ok positivo: los tres JSON validos pasan")

    def case_duplicate_skill_id(s, p, r, rep):
        s["skills"][1]["id"] = s["skills"][0]["id"]
        validate_docs(s, p, r, rep)

    def case_unknown_familia(s, p, r, rep):
        s["skills"][0]["familia"] = "inventada"
        validate_docs(s, p, r, rep)

    def case_bad_tipo(s, p, r, rep):
        s["skills"][0]["tipo"] = "no_combate" if s["skills"][0]["tipo"] != "no_combate" else "combate"
        validate_docs(s, p, r, rep)

    def case_raw_field_mismatch(s, p, r, rep):
        s["skills"][0]["raw_field"] = "float.otra_cosa"
        validate_docs(s, p, r, rep)

    def case_skill_count(s, p, r, rep):
        s["meta"]["counts"]["skills"] += 1
        validate_docs(s, p, r, rep)

    def case_preset_out_of_range(s, p, r, rep):
        preset = p["presets"][0]
        preset["values"][next(iter(preset["values"]))] = 999.0
        validate_docs(s, p, r, rep)

    def case_preset_unknown_skill(s, p, r, rep):
        p["presets"][0]["values"]["skill_inventada"] = 5.0
        validate_docs(s, p, r, rep)

    def case_preset_missing_skill(s, p, r, rep):
        p["presets"][0]["values"].pop(next(iter(p["presets"][0]["values"])))
        validate_docs(s, p, r, rep)

    def case_template_empty_lie(s, p, r, rep):
        preset = p["presets"][0]
        preset["template_empty"] = not preset["template_empty"]
        validate_docs(s, p, r, rep)

    def case_skill_order(s, p, r, rep):
        p["meta"]["skills"] = list(reversed(p["meta"]["skills"]))
        validate_docs(s, p, r, rep)

    def case_conflict_unknown_strid(s, p, r, rep):
        p["meta"]["merge"]["conflicts"].append(
            {"strid": "1-noexiste.mod", "name": "x", "sources": ["gamedata.base", "rebirth.mod"],
             "diffs": [{"skill": s["skills"][0]["id"], "from": 1.0, "to": 2.0,
                        "source": "rebirth.mod"}]})
        validate_docs(s, p, r, rep)

    def case_duplicate_race_id(s, p, r, rep):
        r["races"][1]["id"] = r["races"][0]["id"]
        validate_docs(s, p, r, rep)

    def case_unknown_stats_preset(s, p, r, rep):
        next(c for c in r["characters"] if c["stats_preset"])["stats_preset"] = "no_existe"
        validate_docs(s, p, r, rep)

    def case_speed_range(s, p, r, rep):
        race = r["races"][0]
        race["speed_min_skill"], race["speed_max_skill"] = race["speed_max_skill"] + 10, race["speed_min_skill"]
        validate_docs(s, p, r, rep)

    def case_unknown_race_ref(s, p, r, rep):
        next(c for c in r["characters"] if c["race_ids"])["race_ids"].append("raza_falsa")
        validate_docs(s, p, r, rep)

    for name, fn in (
        ("id de skill duplicado", case_duplicate_skill_id),
        ("familia desconocida", case_unknown_familia),
        ("tipo incoherente con familia", case_bad_tipo),
        ("raw_field no cuadra con id", case_raw_field_mismatch),
        ("conteo de skills mal", case_skill_count),
        ("valor > 100 sin declarar", case_preset_out_of_range),
        ("values con skill inexistente", case_preset_unknown_skill),
        ("values sin una skill", case_preset_missing_skill),
        ("template_empty mentiroso", case_template_empty_lie),
        ("meta.skills desordenado", case_skill_order),
        ("conflicto con strid desconocido", case_conflict_unknown_strid),
        ("id de raza duplicado", case_duplicate_race_id),
        ("stats_preset inexistente", case_unknown_stats_preset),
        ("speed_min > speed_max", case_speed_range),
        ("race_ids con raza falsa", case_unknown_race_ref),
    ):
        defend(name, fn)

    # JSON con NaN: el cargador debe rechazarlo.
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "nan.json"
        path.write_text('{"meta": {"version": 1}, "skills": [{"id": NaN}]}', encoding="utf-8")
        rep = Report()
        if load_json(path, rep, "nan.json") is None and rep.errors:
            print("ok negativo: JSON con NaN (ilegible)")
        else:
            print("FALLA el caso negativo 'JSON con NaN': se acepto")
            failures += 1

    print(f"== SELFTEST {'OK' if not failures else 'FALLA'} ({failures} fallos) ==")
    return 0 if not failures else 1


def main(argv: list[str] | None = None) -> int:
    root = Path(__file__).resolve().parent.parent
    data = root / "game" / "data"
    ap = argparse.ArgumentParser(description="Valida skills.json, stat_presets.json y race_stats.json.")
    ap.add_argument("--skills", default=str(data / "skills.json"))
    ap.add_argument("--presets", default=str(data / "stat_presets.json"))
    ap.add_argument("--races", default=str(data / "race_stats.json"))
    ap.add_argument("--selftest", action="store_true",
                    help="prueba los casos negativos sobre los JSON actuales")
    args = ap.parse_args(argv)

    report = Report()
    skills_doc = load_json(Path(args.skills), report, "skills.json")
    presets_doc = load_json(Path(args.presets), report, "stat_presets.json")
    races_doc = load_json(Path(args.races), report, "race_stats.json")
    if skills_doc is None or presets_doc is None or races_doc is None:
        for e in report.errors:
            print("ERROR", e)
        print("== SKILLS FALLA ==")
        return 2

    if args.selftest:
        return selftest(skills_doc, presets_doc, races_doc)

    validate_docs(skills_doc, presets_doc, races_doc, report)
    summarise(skills_doc, presets_doc, races_doc)
    for w in report.warnings:
        print("AVISO", w)
    for e in report.errors:
        print("ERROR", e)
    if report.errors:
        print(f"== SKILLS FALLA ({len(report.errors)} errores) ==")
        return 1
    print("== SKILLS OK ==")
    return 0


if __name__ == "__main__":
    sys.exit(main())
