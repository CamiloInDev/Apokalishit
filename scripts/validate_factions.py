#!/usr/bin/env python3
"""validate_factions.py - valida factions.json, squads.json y ai_packages.json (M2).

Comprueba, ademas de la forma:

  * `id` unico y slug ASCII, `name` no vacio, `strid` sin separadores de refs.
  * campos obligatorios, tipos y rangos (relaciones -100..100, probabilidades
    0..100, ratios 0..1, edades 0..100, `min <= max`).
  * referencias: faccion -> faccion, faccion -> escuadra, escuadra -> faccion,
    escuadra -> PNJ (`race_stats.json`), escuadra -> ANIMAL_CHARACTER por nombre,
    paquete -> tarea, paquete -> paquete.
  * `allies`/`enemies` recalculados desde `relations` y `enemy_threshold`.
  * `meta.counts` completo y cuadrando con los datos (incluidos `meta.merge`).
  * coherencia entre JSON: ids de faccion y de escuadra que cruzan.
  * `color.hex1/2` = `#RRGGBB` de `color1/2`.

Uso:

    python scripts/validate_factions.py
    python scripts/validate_factions.py --factions ruta.json --squads ruta.json --ai ruta.json
    python scripts/validate_factions.py --selftest

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo. Con
`--selftest` prueba 15 casos negativos sobre copias en memoria y sale 0 solo si
los detecta todos.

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
RANK_CODE_RE = re.compile(r"^(negative )?rank[0-9]$")
HEX_RE = re.compile(r"^#[0-9A-F]{6}$")

MERGE_ORDER = ["gamedata.base", "rebirth.mod", "Newwworld.mod", "Dialogue.mod"]
ALLY_MIN = 50
DEFAULT_ENEMY_THRESHOLD = -10
DEFAULT_RELATION = 0
MEMBER_ROLES = ("squad", "squad2", "leader", "random", "animal", "animal2")
GOAL_CHANNELS = ("leader", "squad", "squad2", "slave")
SQUAD_REF_KEYS = ("default", "bar", "roaming", "special", "residents")

FACTION_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("str", True),
    "sources": ("list", True),
    "flags": ("dict", True),
    "default_relation": ("int|null", True),
    "enemy_threshold": ("int|null", True),
    "business_relation_min": ("int|null", True),
    "fundamental_type": ("int|null", True),
    "squad_formation": ("int|null", True),
    "trustworthy": ("number|null", True),
    "road_preference": ("number|null", True),
    "run_away_ratio_of_squad_size": ("number|null", True),
    "run_away_ratio_relative_to_enemy": ("number|null", True),
    "max_prosperity": ("int|null", True),
    "roaming_population": ("int|null", True),
    "num_ranks": ("int|null", True),
    "num_negative_ranks": ("int|null", True),
    "ranks": ("list", True),
    "color": ("dict|null", True),
    "races": ("list", True),
    "relations": ("list", True),
    "allies": ("list", True),
    "enemies": ("list", True),
    "squads": ("dict", True),
    "ai": ("dict", True),
    "legal_system_id": ("str|null", True),
    "legal_system_raw": ("str", True),
    "towns": ("list", True),
}

FACTION_FLAGS = ("anti_slavery", "heals_strangers", "not_real", "offers_bounties",
                 "allow_slaves_weapons")

SQUAD_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("str", True),
    "sources": ("list", True),
    "kind": ("str", True),
    "faction": ("str|null", True),
    "faction_strid": ("str", True),
    "members": ("list", True),
    "size": ("dict", True),
    "num_random_chars": ("int|null", True),
    "num_random_chars_max": ("int|null", True),
    "composition_empty": ("bool", True),
    "flags": ("dict", True),
    "links": ("dict", True),
    "ai_packages": ("list", True),
    "spawn_state_raw": ("list", True),
}

TASK_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("str", True),
    "sources": ("list", True),
    "classification": ("int", True),
    "ending": ("int", True),
    "targeting": ("int", True),
    "task": ("int", True),
}

PACKAGE_FIELDS = {
    "id": ("str", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("str", True),
    "sources": ("list", True),
    "clears_existing_jobs": ("bool", True),
    "signal_func": ("int|null", True),
    "unloaded_func": ("int|null", True),
    "goals": ("dict", True),
    "contract_end": ("dict", True),
    "inherits_from": ("list", True),
    "leads_to": ("list", True),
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
        for key, item in value.items():
            finite_values(item, f"{path}.{key}", report, where)
    elif isinstance(value, list):
        for i, item in enumerate(value):
            finite_values(item, f"{path}[{i}]", report, where)


def check_type(value, kind: str) -> bool:
    if kind == "str":
        return isinstance(value, str)
    if kind == "str|null":
        return value is None or isinstance(value, str)
    if kind == "int":
        return isinstance(value, int) and not isinstance(value, bool)
    if kind == "int|null":
        return value is None or (isinstance(value, int) and not isinstance(value, bool))
    if kind == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if kind == "number|null":
        return value is None or (
            isinstance(value, (int, float)) and not isinstance(value, bool))
    if kind == "bool":
        return isinstance(value, bool)
    if kind == "dict":
        return isinstance(value, dict)
    if kind == "dict|null":
        return value is None or isinstance(value, dict)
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
    return ok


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


def check_strids(entries: list[dict], label: str, report: Report) -> None:
    seen: dict[str, int] = {}
    for entry in entries:
        strid = entry.get("strid")
        if not isinstance(strid, str) or not strid.strip():
            report.error(label, f"strid vacio en {entry.get('id')!r}")
            continue
        if any(ch in strid for ch in "|;"):
            report.error(label, f"strid con separador de referencia: {strid!r}")
        seen[strid] = seen.get(strid, 0) + 1
    dupes = sorted(k for k, v in seen.items() if v > 1)
    if dupes:
        report.error(label, f"strid duplicado(s): {dupes}")


def check_sources(entry: dict, where: str, report: Report) -> None:
    sources = entry.get("sources")
    source = entry.get("source")
    if not isinstance(sources, list) or not sources:
        report.error(where, "sources vacio")
        return
    for item in sources:
        if item not in MERGE_ORDER:
            report.error(where, f"fuente desconocida en sources: {item!r}")
    if source != sources[0]:
        report.error(where, f"source={source!r} no es sources[0]={sources[0]!r}")
    if len(set(sources)) != len(sources):
        report.error(where, "sources tiene repetidos")


def check_meta(doc: dict, key: str, label: str, report: Report) -> list | None:
    if not isinstance(doc, dict):
        report.error(label, "el JSON de nivel superior deberia ser un objeto")
        return None
    meta = doc.get("meta")
    if not isinstance(meta, dict):
        report.error(label, "falta el objeto 'meta'")
        return None
    for field in ("version", "generated_by", "source", "counts", "merge", "notes"):
        if field not in meta:
            report.error(label, f"meta sin '{field}'")
    merge = meta.get("merge")
    if isinstance(merge, dict) and merge.get("order") != MERGE_ORDER:
        report.error(label, f"meta.merge.order deberia ser {MERGE_ORDER}")
    if "limitations" not in meta:
        report.warn(label, "meta sin 'limitations'")
    entries = doc.get(key)
    if not isinstance(entries, list):
        report.error(label, f"falta la lista '{key}'")
        return None
    return entries


def check_counts(meta: dict, expected: dict, label: str, report: Report) -> None:
    counts = meta.get("counts")
    if not isinstance(counts, dict):
        report.error(label, "falta meta.counts")
        return
    for key, value in expected.items():
        if key not in counts:
            report.error(label, f"meta.counts sin '{key}'")
        elif counts[key] != value:
            report.error(label, f"meta.counts['{key}'] no cuadra "
                                f"({counts[key]!r} != {value!r})")


def in_range(value, low, high, where: str, field: str, report: Report) -> None:
    if value is None:
        return
    if not (low <= value <= high):
        report.error(where, f"{field}={value} fuera de {low}..{high}")


# --- factions.json -----------------------------------------------------------
def validate_factions(doc: dict, report: Report,
                      race_ids: set[str] | None = None) -> dict[str, dict]:
    factions = check_meta(doc, "factions", "factions.json", report)
    if factions is None:
        return {}
    by_id: dict[str, dict] = {}
    strids = set()
    with_relations = 0
    race_refs = 0
    squad_refs = 0
    relation_edges = 0
    ally_links = 0
    enemy_links = 0
    neutral_edges = 0

    for i, faction in enumerate(factions):
        where = f"factions[{i}]"
        if not isinstance(faction, dict):
            report.error(where, f"no es un objeto: {type(faction).__name__}")
            continue
        where = f"factions[{i}] {faction.get('id', '?')!r}"
        if not check_fields(faction, FACTION_FIELDS, where, report):
            continue
        finite_values(faction, "faction", report, where)
        if not faction["name"].strip():
            report.error(where, "name vacio")
        check_sources(faction, where, report)
        if faction["strid"] in strids:
            report.error(where, f"strid repetido: {faction['strid']!r}")
        strids.add(faction["strid"])
        by_id[faction["id"]] = faction

        flags = faction["flags"]
        for flag in FACTION_FLAGS:
            if flag in flags and not isinstance(flags[flag], bool):
                report.error(where, f"flags.{flag} no es bool")
        in_range(faction["default_relation"], -100, 100, where, "default_relation",
                 report)
        in_range(faction["enemy_threshold"], -100, 100, where, "enemy_threshold",
                 report)
        in_range(faction["business_relation_min"], -100, 100, where,
                 "business_relation_min", report)
        in_range(faction["trustworthy"], -100, 100, where, "trustworthy", report)
        in_range(faction["road_preference"], 0, 1, where, "road_preference", report)
        in_range(faction["run_away_ratio_of_squad_size"], 0, 1, where,
                 "run_away_ratio_of_squad_size", report)
        in_range(faction["max_prosperity"], 0, 10 ** 9, where, "max_prosperity",
                 report)
        in_range(faction["roaming_population"], 0, 10 ** 6, where,
                 "roaming_population", report)
        in_range(faction["num_ranks"], 0, 8, where, "num_ranks", report)
        in_range(faction["num_negative_ranks"], 0, 6, where, "num_negative_ranks",
                 report)

        codes = set()
        for rank in faction["ranks"]:
            if not isinstance(rank, dict) or not isinstance(rank.get("code"), str):
                report.error(where, f"rank mal formado: {rank!r}")
                continue
            code = rank["code"]
            if not RANK_CODE_RE.match(code):
                report.error(where, f"rank con code raro: {code!r}")
            if code in codes:
                report.error(where, f"rank repetido: {code!r}")
            codes.add(code)
            if not isinstance(rank.get("name"), str) or not rank["name"].strip():
                report.error(where, f"rank {code!r} sin nombre")

        color = faction["color"]
        if color is not None:
            for key in ("strid", "name", "color1", "color2", "hex1", "hex2"):
                if key not in color:
                    report.error(where, f"color sin '{key}'")
            for index in (1, 2):
                raw = color.get(f"color{index}")
                hexa = color.get(f"hex{index}")
                in_range(raw, 0, 0xFFFFFF, where, f"color{index}", report)
                if raw is None:
                    if hexa is not None:
                        report.error(where, f"color{index} es null pero hex{index} no")
                else:
                    if not isinstance(hexa, str) or not HEX_RE.match(hexa):
                        report.error(where, f"hex{index} no es #RRGGBB: {hexa!r}")
                    elif hexa != "#%06X" % raw:
                        report.error(where, f"hex{index}={hexa} no es #RRGGBB de "
                                            f"color{index}={raw}")

        for race in faction["races"]:
            if not isinstance(race, dict) or "race_id" not in race:
                report.error(where, f"race mal formada: {race!r}")
                continue
            race_refs += 1
            in_range(race["percent"], 0, 10000, where, "races[].percent", report)
            if race["race_id"] is None:
                report.warn(where, f"raza sin resolver: {race.get('strid')!r}")
            elif race_ids is not None and race["race_id"] not in race_ids:
                report.error(where, f"race_id desconocido: {race['race_id']!r}")

        squads = faction["squads"]
        for key in SQUAD_REF_KEYS + ("default_resident",):
            if key not in squads:
                report.error(where, f"squads sin '{key}'")
        for key in SQUAD_REF_KEYS:
            for ref in squads.get(key, []):
                squad_refs += 1
                if not isinstance(ref, dict):
                    report.error(where, f"squads.{key} con entrada mal formada")
                    continue
                in_range(ref.get("count"), 0, 10 ** 6, where,
                         f"squads.{key}.count", report)
                in_range(ref.get("priority"), 0, 10 ** 6, where,
                         f"squads.{key}.priority", report)
        resident = squads.get("default_resident")
        if resident is not None:
            squad_refs += 1
            if not isinstance(resident, dict):
                report.error(where, "squads.default_resident mal formado")

        ai = faction["ai"]
        if not isinstance(ai.get("goals"), list):
            report.error(where, "ai.goals deberia ser lista")
        for goal in ai.get("goals", []):
            if not isinstance(goal, dict):
                report.error(where, "ai.goals con entrada mal formada")
                continue
            in_range(goal.get("start_hour"), 0, 24, where, "ai.goals[].start_hour",
                     report)
            in_range(goal.get("end_hour"), 0, 1000, where, "ai.goals[].end_hour",
                     report)
            in_range(goal.get("weight"), 0, 10 ** 6, where, "ai.goals[].weight",
                     report)

        if not isinstance(faction["towns"], list):
            report.error(where, "towns deberia ser lista")
        elif len(set(faction["towns"])) != len(faction["towns"]):
            report.error(where, "towns con repetidos")

    # Segunda pasada: las relaciones necesitan TODAS las facciones registradas.
    for faction in by_id.values():
        where = f"facciones {faction['id']!r}"
        expected_allies = set()
        expected_enemies = set()
        threshold = faction["enemy_threshold"]
        if threshold is None:
            threshold = DEFAULT_ENEMY_THRESHOLD
        seen_targets = set()
        for relation in faction["relations"]:
            if not isinstance(relation, dict):
                report.error(where, f"relacion mal formada: {relation!r}")
                continue
            relation_edges += 1
            value = relation.get("value")
            in_range(value, -100, 100, where, "relations[].value", report)
            target = relation.get("faction_id")
            if target is None:
                report.warn(where, f"relacion sin resolver: {relation.get('strid')!r}")
                continue
            if target not in by_id:
                report.error(where, f"relacion con faccion desconocida: {target!r}")
                continue
            if target == faction["id"]:
                report.error(where, "relacion consigo misma")
            if target in seen_targets:
                report.error(where, f"relacion repetida con {target!r}")
            seen_targets.add(target)
            raw = relation.get("raw")
            if not isinstance(raw, list) or len(raw) != 3:
                report.error(where, "relations[].raw deberia tener 3 enteros")
            if value is not None:
                if value >= ALLY_MIN:
                    expected_allies.add(target)
                elif value <= threshold:
                    expected_enemies.add(target)
                else:
                    neutral_edges += 1
        if faction["relations"]:
            with_relations += 1
        if sorted(expected_allies) != faction["allies"]:
            report.error(where, f"allies no cuadra (esperado {sorted(expected_allies)}, "
                                f"hay {faction['allies']})")
        if sorted(expected_enemies) != faction["enemies"]:
            report.error(where, f"enemies no cuadra (esperado {sorted(expected_enemies)}, "
                                f"hay {faction['enemies']})")
        for other in faction["allies"] + faction["enemies"]:
            if other not in by_id:
                report.error(where, f"aliado/enemigo desconocido: {other!r}")
        ally_links += len(faction["allies"])
        enemy_links += len(faction["enemies"])

    meta = doc["meta"]
    expected = {
        "factions": len(factions),
        "with_relations": with_relations,
        "relation_edges": relation_edges,
        "allies": ally_links,
        "enemies": enemy_links,
        "neutral_edges": neutral_edges,
        "race_refs": race_refs,
        "squad_refs": squad_refs,
        "with_color": sum(1 for f in by_id.values() if f["color"] is not None),
        "with_color_hex": sum(
            1 for f in by_id.values() if f["color"] and f["color"].get("hex1")),
        "with_races": sum(1 for f in by_id.values() if f["races"]),
        "with_towns": sum(1 for f in by_id.values() if f["towns"]),
        "town_links": sum(len(f["towns"]) for f in by_id.values()),
        "with_ai_goals": sum(1 for f in by_id.values() if f["ai"].get("goals")),
        "with_ai_fallback": sum(
            1 for f in by_id.values() if f["ai"].get("fallback_id")),
        "by_fundamental_type": {
            str(k): v for k, v in sorted(Counter(
                f["fundamental_type"] for f in by_id.values()
                if f["fundamental_type"] is not None).items())},
    }
    check_counts(meta, expected, "factions.json", report)
    counts = meta.get("counts", {})
    if counts.get("towns_with_faction") != counts.get("town_links"):
        report.error("factions.json",
                     "towns_with_faction deberia igualar town_links (un pueblo, una faccion)")
    if counts.get("records_read", 0) < counts.get("factions", 0):
        report.error("factions.json", "records_read < factions")
    ids = check_ids(factions, "factions.json", report)
    if len(set(ids)) != len(ids):
        report.error("factions.json", "ids repetidos")
    return by_id


# --- squads.json -------------------------------------------------------------
def validate_squads(doc: dict, report: Report, faction_ids: set[str] | None = None,
                    character_ids: set[str] | None = None) -> dict[str, dict]:
    squads = check_meta(doc, "squads", "squads.json", report)
    if squads is None:
        return {}
    by_id: dict[str, dict] = {}
    roles = Counter()
    kinds = Counter()
    unresolved = Counter()
    animal_refs = 0
    empty = 0
    with_faction = 0
    with_ai = 0
    sizes = []
    spawn_state_refs = 0

    for i, squad in enumerate(squads):
        where = f"squads[{i}]"
        if not isinstance(squad, dict):
            report.error(where, f"no es un objeto: {type(squad).__name__}")
            continue
        where = f"squads[{i}] {squad.get('id', '?')!r}"
        if not check_fields(squad, SQUAD_FIELDS, where, report):
            continue
        finite_values(squad, "squad", report, where)
        if not squad["name"].strip():
            report.error(where, "name vacio")
        check_sources(squad, where, report)
        by_id[squad["id"]] = squad
        kinds[squad["kind"]] += 1
        if squad["kind"] not in ("squad", "unique"):
            report.error(where, f"kind desconocido: {squad['kind']!r}")
        if squad["kind"] == "unique" and "unique" not in squad:
            report.error(where, "kind=unique sin bloque 'unique'")
        if squad["kind"] != "unique" and "unique" in squad:
            report.error(where, "bloque 'unique' en una escuadra normal")

        if squad["faction"] is not None:
            with_faction += 1
            if faction_ids is not None and squad["faction"] not in faction_ids:
                report.error(where, f"faccion desconocida: {squad['faction']!r}")
        elif squad["faction_strid"]:
            report.warn(where, f"faccion sin resolver: {squad['faction_strid']!r}")

        for member in squad["members"]:
            if not isinstance(member, dict) or member.get("role") not in MEMBER_ROLES:
                report.error(where, f"miembro con rol desconocido: {member!r}")
                continue
            role = member["role"]
            roles[role] += 1
            is_animal = role in ("animal", "animal2")
            in_range(member.get("min"), 0, 10 ** 6, where, f"{role}.min", report)
            in_range(member.get("max"), 0, 10 ** 6, where, f"{role}.max", report)
            in_range(member.get("age"), -100, 1000, where, f"{role}.age", report)
            in_range(member.get("chance"), 0, 100, where, f"{role}.chance", report)
            if member.get("min") is not None and member.get("max") is not None:
                if member["min"] > member["max"]:
                    report.error(where, f"{role}: min {member['min']} > max "
                                        f"{member['max']}")
            if not isinstance(member.get("strid"), str) or not member["strid"]:
                report.error(where, f"{role}: strid vacio")
            if is_animal:
                animal_refs += 1
                if not isinstance(member.get("animal_name"), str) or \
                        not member["animal_name"].strip():
                    unresolved[role] += 1
                    report.error(where, f"{role}: animal_name sin resolver")
                if member.get("character_id") is not None:
                    report.error(where, f"{role}: un animal no es un PNJ "
                                        "(character_id deberia ser null)")
            else:
                if member.get("animal_name") is not None:
                    report.error(where, f"{role}: animal_name solo vale para animales")
                if member.get("character_id") is None:
                    unresolved[role] += 1
                    report.warn(where, f"{role}: PNJ sin resolver "
                                       f"({member.get('strid')!r})")
                elif character_ids is not None and \
                        member["character_id"] not in character_ids:
                    report.error(where, f"{role}: character_id desconocido: "
                                        f"{member['character_id']!r}")
            if role == "random" and member.get("min") is not None:
                report.error(where, "random no lleva min/max (lo pone num_random_chars)")

        rmin = rmax = 0
        for member in squad["members"]:
            if member.get("role") in ("squad", "squad2", "leader"):
                rmin += member.get("min") or 0
                rmax += member.get("max") or 0
        rand_min = squad["num_random_chars"] or 0
        rand_max = squad["num_random_chars_max"] or 0
        rmin += rand_min
        # max 0 = fijo en min (misma regla que los miembros)
        rmax += rand_max if rand_max > 0 else rand_min
        size = squad["size"]
        if not isinstance(size, dict) or set(size) != {"min", "max"}:
            report.error(where, "size deberia ser {min, max}")
        else:
            if size["min"] != rmin or size["max"] != rmax:
                report.error(where, f"size={size} no cuadra con los miembros "
                                    f"({rmin}..{rmax})")
            if size["min"] > size["max"]:
                report.error(where, "size.min > size.max")
        sizes.append(rmax)
        spawn_state_refs += len(squad["spawn_state_raw"])
        if squad["composition_empty"] != (not squad["members"]):
            report.error(where, "composition_empty no cuadra con members")
        if not squad["members"]:
            empty += 1
        if squad["num_random_chars"] is not None and \
                squad["num_random_chars_max"]:
            if squad["num_random_chars"] > squad["num_random_chars_max"]:
                report.error(where, "num_random_chars > num_random_chars_max")

        links = squad["links"]
        for key in ("housemates", "prisoners", "slaves"):
            if not isinstance(links.get(key), list):
                report.error(where, f"links.{key} deberia ser lista")
        if not isinstance(links.get("nest_raw"), str):
            report.error(where, "links.nest_raw deberia ser str")
        for entry in squad["ai_packages"]:
            if not isinstance(entry, str):
                report.error(where, "ai_packages con id no str")
        for condition in squad["spawn_state_raw"]:
            if not isinstance(condition, dict) or \
                    not isinstance(condition.get("strid"), str):
                report.error(where, "spawn_state_raw con entrada mal formada")
                continue
            in_range(condition.get("value"), 0, 1, where,
                     "spawn_state_raw[].value", report)
        if squad["ai_packages"]:
            with_ai += 1

    for squad in by_id.values():
        for key in ("housemates", "prisoners", "slaves"):
            for ref in squad["links"].get(key, []):
                if ref not in by_id:
                    report.error(f"squads.json {squad['id']!r}",
                                 f"links.{key} con id desconocido: {ref!r}")

    meta = doc["meta"]
    expected = {
        "squads": len(squads),
        "squads_kind": dict(sorted(kinds.items())),
        "with_members": len(squads) - empty,
        "composition_empty": empty,
        "members": sum(roles.values()),
        "members_by_role": dict(sorted(roles.items())),
        "animal_refs": animal_refs,
        "unresolved_character_refs": dict(sorted(unresolved.items())),
        "with_faction": with_faction,
        "with_ai_packages": with_ai,
        "size_max": max(sizes) if sizes else 0,
        "spawn_state_refs": spawn_state_refs,
    }
    check_counts(meta, expected, "squads.json", report)
    counts = meta.get("counts", {})
    if counts.get("character_ids_available") != len(character_ids or []):
        if character_ids is not None:
            report.error("squads.json", "character_ids_available no cuadra con "
                                        "race_stats.json")
    if counts.get("records_read", 0) < counts.get("squads", 0):
        report.error("squads.json", "records_read < squads")
    by_source = counts.get("records_by_source")
    unique_by_source = counts.get("unique_records_by_source")
    if isinstance(by_source, dict) and isinstance(unique_by_source, dict):
        total = sum(by_source.values()) + sum(unique_by_source.values())
        if total != counts.get("records_read"):
            report.error("squads.json",
                         "records_by_source + unique_records_by_source no suma records_read")
    check_ids(squads, "squads.json", report)
    check_strids(squads, "squads.json", report)
    return by_id


# --- ai_packages.json --------------------------------------------------------
def validate_ai(doc: dict, report: Report) -> tuple[set[str], set[str]]:
    if not isinstance(doc, dict):
        report.error("ai_packages.json", "el JSON de nivel superior deberia ser un objeto")
        return set(), set()
    meta = doc.get("meta")
    if not isinstance(meta, dict):
        report.error("ai_packages.json", "falta el objeto 'meta'")
        return set(), set()
    for field in ("version", "generated_by", "source", "counts", "merge", "notes"):
        if field not in meta:
            report.error("ai_packages.json", f"meta sin '{field}'")
    merge = meta.get("merge")
    if isinstance(merge, dict) and merge.get("order") != MERGE_ORDER:
        report.error("ai_packages.json", f"meta.merge.order deberia ser {MERGE_ORDER}")
    tasks = doc.get("tasks")
    packages = doc.get("packages")
    if not isinstance(tasks, list) or not isinstance(packages, list):
        report.error("ai_packages.json", "faltan las listas 'tasks' y 'packages'")
        return set(), set()

    task_ids: set[str] = set()
    classification = Counter()
    task_enum = []
    for i, task in enumerate(tasks):
        where = f"tasks[{i}] {task.get('id', '?')!r}" if isinstance(task, dict) \
            else f"tasks[{i}]"
        if not isinstance(task, dict):
            report.error(where, "no es un objeto")
            continue
        if not check_fields(task, TASK_FIELDS, where, report):
            continue
        finite_values(task, "task", report, where)
        if not task["name"].strip():
            report.error(where, "name vacio")
        check_sources(task, where, report)
        task_ids.add(task["id"])
        classification[task["classification"]] += 1
        task_enum.append(task["task"])
        for field in ("classification", "ending", "targeting", "task"):
            if task[field] < 0:
                report.error(where, f"{field} negativo: {task[field]}")
    check_ids(tasks, "ai_packages.json (tasks)", report)
    check_strids(tasks, "ai_packages.json (tasks)", report)

    package_ids: set[str] = set()
    channels = Counter()
    goals_total = 0
    with_goals = 0
    inheritance = 0
    with_inheritance = 0
    leads_to = 0
    clears = 0
    signals = Counter()
    for i, package in enumerate(packages):
        where = f"packages[{i}] {package.get('id', '?')!r}" \
            if isinstance(package, dict) else f"packages[{i}]"
        if not isinstance(package, dict):
            report.error(where, "no es un objeto")
            continue
        if not check_fields(package, PACKAGE_FIELDS, where, report):
            continue
        finite_values(package, "package", report, where)
        if not package["name"].strip():
            report.error(where, "name vacio")
        check_sources(package, where, report)
        package_ids.add(package["id"])
        if package["clears_existing_jobs"]:
            clears += 1
        in_range(package["signal_func"], 0, 10 ** 6, where, "signal_func", report)
        in_range(package["unloaded_func"], 0, 10 ** 6, where, "unloaded_func", report)
        signals[package["signal_func"]] += 1

        goals = package["goals"]
        if not isinstance(goals, dict) or set(goals) != set(GOAL_CHANNELS):
            report.error(where, f"goals deberia tener los canales {GOAL_CHANNELS}")
        else:
            if any(goals[c] for c in GOAL_CHANNELS):
                with_goals += 1
            for channel in GOAL_CHANNELS:
                for goal in goals[channel]:
                    if not isinstance(goal, dict):
                        report.error(where, f"goal mal formado en {channel}")
                        continue
                    goals_total += 1
                    channels[channel] += 1
                    if goal.get("task") is None:
                        report.warn(where, f"tarea sin resolver en {channel}: "
                                           f"{goal.get('strid')!r}")
                    elif goal["task"] not in task_ids:
                        report.error(where, f"tarea desconocida en {channel}: "
                                            f"{goal['task']!r}")
                    in_range(goal.get("start_hour"), 0, 24, where,
                             f"{channel}.start_hour", report)
                    in_range(goal.get("end_hour"), 0, 1000, where,
                             f"{channel}.end_hour", report)
                    in_range(goal.get("weight"), 0, 10 ** 6, where,
                             f"{channel}.weight", report)

        for ref in package["inherits_from"]:
            inheritance += 1
            if ref not in package_ids and ref not in {
                    p.get("id") for p in packages if isinstance(p, dict)}:
                report.error(where, f"hereda de un paquete desconocido: {ref!r}")
        if package["inherits_from"]:
            with_inheritance += 1
        for ref in package["leads_to"]:
            leads_to += 1
            if ref not in {p.get("id") for p in packages if isinstance(p, dict)}:
                report.error(where, f"lleva a un paquete desconocido: {ref!r}")
        contract = package["contract_end"]
        if not isinstance(contract, dict) or set(contract) != {"delivery_raw",
                                                               "passive_raw"}:
            report.error(where, "contract_end deberia tener delivery_raw y passive_raw")
        else:
            for key in ("delivery_raw", "passive_raw"):
                if not isinstance(contract[key], str):
                    report.error(where, f"contract_end.{key} deberia ser str")
    check_ids(packages, "ai_packages.json (packages)", report)
    check_strids(packages, "ai_packages.json (packages)", report)

    counts = meta.get("counts")
    if not isinstance(counts, dict):
        report.error("ai_packages.json", "falta meta.counts")
        return task_ids, package_ids
    expected = {
        "tasks": len(tasks),
        "packages": len(packages),
        "packages_with_goals": with_goals,
        "goal_refs": goals_total,
        "goal_refs_by_channel": dict(sorted(channels.items())),
        "inheritance_refs": inheritance,
        "packages_with_inheritance": with_inheritance,
        "leads_to_refs": leads_to,
        "clears_existing_jobs": clears,
        "task_classification_raw": {
            str(k): v for k, v in sorted(classification.items())},
        "task_enum_values": {
            "distinct": len(set(task_enum)),
            "min": min(task_enum) if task_enum else None,
            "max": max(task_enum) if task_enum else None,
        },
        "signal_func_raw": {
            str(k): v for k, v in sorted(signals.items()) if k is not None},
    }
    check_counts(meta, expected, "ai_packages.json", report)
    if counts.get("tasks", 0) > counts.get("task_records_read", 0):
        report.error("ai_packages.json", "tasks > task_records_read")
    if counts.get("packages", 0) > counts.get("package_records_read", 0):
        report.error("ai_packages.json", "packages > package_records_read")
    by_source = counts.get("task_records_by_source")
    if not isinstance(by_source, dict) or \
            sum(by_source.values()) != counts.get("task_records_read"):
        report.error("ai_packages.json",
                     "task_records_by_source no suma task_records_read")
    by_source = counts.get("package_records_by_source")
    if not isinstance(by_source, dict) or \
            sum(by_source.values()) != counts.get("package_records_read"):
        report.error("ai_packages.json",
                     "package_records_by_source no suma package_records_read")
    return task_ids, package_ids


# --- cruces ------------------------------------------------------------------
def cross_check(factions: dict[str, dict], squads: dict[str, dict],
                task_ids: set[str], package_ids: set[str], report: Report) -> None:
    squad_ids = set(squads)
    for faction in factions.values():
        squads_ref = faction["squads"]
        for key in SQUAD_REF_KEYS:
            for ref in squads_ref.get(key, []):
                if isinstance(ref, dict) and ref.get("id") is not None and \
                        ref["id"] not in squad_ids:
                    report.error(f"factions.json {faction['id']!r}",
                                 f"squads.{key} apunta a una escuadra desconocida: "
                                 f"{ref['id']!r}")
        resident = squads_ref.get("default_resident")
        if resident and resident.get("id") is not None and \
                resident["id"] not in squad_ids:
            report.error(f"factions.json {faction['id']!r}",
                         f"default_resident desconocido: {resident['id']!r}")
        for goal in faction["ai"].get("goals", []):
            if goal.get("task_id") is not None and goal["task_id"] not in task_ids:
                report.error(f"factions.json {faction['id']!r}",
                             f"ai.goals con tarea desconocida: {goal['task_id']!r}")
        fallback = faction["ai"].get("fallback_id")
        if fallback is not None and fallback not in package_ids:
            report.error(f"factions.json {faction['id']!r}",
                         f"ai.fallback desconocido: {fallback!r}")
        legal = faction.get("legal_system_id")
        if legal is not None and legal not in factions:
            report.error(f"factions.json {faction['id']!r}",
                         f"legal_system desconocido: {legal!r}")
        if faction.get("legal_system_raw") and legal is None:
            report.warn(f"factions.json {faction['id']!r}",
                        f"legal_system sin resolver: {faction['legal_system_raw']!r}")

    for squad in squads.values():
        for package in squad["ai_packages"]:
            if package not in package_ids:
                report.error(f"squads.json {squad['id']!r}",
                             f"ai_packages con paquete desconocido: {package!r}")

    # Relaciones declaradas en un solo sentido: aviso, no error (asi es el dato).
    asymmetric = 0
    for faction in factions.values():
        for relation in faction["relations"]:
            other = factions.get(relation["faction_id"])
            if not other:
                continue
            back = next((r for r in other["relations"]
                         if r["faction_id"] == faction["id"]), None)
            if back is None:
                asymmetric += 1
            elif back["value"] != relation["value"]:
                report.warn("factions.json",
                            f"{faction['id']} y {other['id']} declaran relaciones "
                            f"distintas ({relation['value']} vs {back['value']})")
    if asymmetric:
        report.warn("factions.json",
                    f"{asymmetric} relaciones declaradas solo en un sentido "
                    "(faction.gd usa el valor declarado o default_relation)")


def validate_docs(factions_doc, squads_doc, ai_doc, report: Report,
                  race_ids: set[str] | None = None,
                  character_ids: set[str] | None = None) -> None:
    task_ids: set[str] = set()
    package_ids: set[str] = set()
    if ai_doc is not None:
        task_ids, package_ids = validate_ai(ai_doc, report)
    factions: dict[str, dict] = {}
    if factions_doc is not None:
        factions = validate_factions(factions_doc, report, race_ids)
    squads: dict[str, dict] = {}
    if squads_doc is not None:
        squads = validate_squads(squads_doc, report, set(factions), character_ids)
    if factions and squads:
        cross_check(factions, squads, task_ids, package_ids, report)


def load_race_ids(root: Path, report: Report) -> tuple[set[str] | None, set[str] | None]:
    path = root / "game" / "data" / "race_stats.json"
    if not path.exists():
        report.warn("race_stats.json", "no esta: no se validan razas ni PNJ")
        return None, None
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except ValueError as exc:
        report.warn("race_stats.json", f"ilegible: {exc}")
        return None, None
    return ({r["id"] for r in doc.get("races", [])},
            {c["id"] for c in doc.get("characters", [])})


def summarise(factions_doc, squads_doc, ai_doc) -> None:
    if isinstance(factions_doc, dict):
        factions = factions_doc.get("factions", [])
        counts = factions_doc.get("meta", {}).get("counts", {})
        print(f"facciones: {len(factions)}  ({counts.get('records_read')} registros)")
        print(f"   relaciones: {counts.get('relation_edges')} "
              f"({counts.get('allies')} aliadas / {counts.get('enemies')} enemigas)")
        print(f"   con color: {counts.get('with_color_hex')}  "
              f"con razas: {counts.get('with_races')}  "
              f"con pueblos: {counts.get('with_towns')}")
        for fundamental, total in counts.get("by_fundamental_type", {}).items():
            print(f"   fundamental_type {fundamental}: {total}")
    if isinstance(squads_doc, dict):
        squads = squads_doc.get("squads", [])
        counts = squads_doc.get("meta", {}).get("counts", {})
        print(f"escuadras: {len(squads)}  ({counts.get('records_read')} registros, "
              f"{counts.get('composition_empty')} sin composicion)")
        print(f"   miembros: {counts.get('members')}  "
              f"con faccion: {counts.get('with_faction')}  "
              f"con IA: {counts.get('with_ai_packages')}")
        for role, total in counts.get("members_by_role", {}).items():
            print(f"   {role:<7} {total}")
    if isinstance(ai_doc, dict):
        counts = ai_doc.get("meta", {}).get("counts", {})
        print(f"IA: {counts.get('tasks')} tareas y {counts.get('packages')} paquetes  "
              f"({counts.get('goal_refs')} goals)")
        for channel, total in counts.get("goal_refs_by_channel", {}).items():
            print(f"   {channel:<7} {total}")


# --- selftest ----------------------------------------------------------------
def selftest(factions_doc: dict, squads_doc: dict, ai_doc: dict,
             race_ids: set[str] | None, character_ids: set[str] | None) -> int:
    """15 negativos + 1 positivo. Sale 0 solo si el validador los detecta todos."""
    failures = 0

    def defend(name: str, fn) -> None:
        nonlocal failures
        report = Report()
        fn(copy.deepcopy(factions_doc), copy.deepcopy(squads_doc),
           copy.deepcopy(ai_doc), report)
        if not report.errors:
            print(f"FALLA el caso negativo '{name}': el validador no vio nada")
            failures += 1
        else:
            print(f"ok negativo: {name} ({len(report.errors)} errores)")

    report = Report()
    validate_docs(copy.deepcopy(factions_doc), copy.deepcopy(squads_doc),
                  copy.deepcopy(ai_doc), report, race_ids, character_ids)
    if report.errors:
        print(f"FALLA el caso positivo: {report.errors[:3]}")
        failures += 1
    else:
        print("ok positivo: los tres JSON validos pasan")

    def with_relation(f, s, a, rep):
        faction = next(x for x in f["factions"] if x["relations"])
        faction["relations"][0]["value"] = 101
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def enemy_lie(f, s, a, rep):
        faction = next(x for x in f["factions"] if x["enemies"])
        faction["enemies"] = faction["enemies"][1:]
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def counts_lie(f, s, a, rep):
        f["meta"]["counts"]["factions"] += 1
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def merge_order(f, s, a, rep):
        f["meta"]["merge"]["order"] = ["rebirth.mod", "gamedata.base"]
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def color_hex(f, s, a, rep):
        faction = next(x for x in f["factions"] if x["color"] and x["color"]["hex1"])
        faction["color"]["hex1"] = "#123456"
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def relation_unknown(f, s, a, rep):
        faction = next(x for x in f["factions"] if x["relations"])
        faction["relations"][0]["faction_id"] = "faccion_inventada"
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def squad_min_max(f, s, a, rep):
        squad = next(x for x in s["squads"] if x["members"])
        squad["members"][0]["min"] = 99
        squad["members"][0]["max"] = 1
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def squad_empty_lie(f, s, a, rep):
        squad = next(x for x in s["squads"] if not x["members"])
        squad["composition_empty"] = False
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def squad_unknown_character(f, s, a, rep):
        squad = next(x for x in s["squads"]
                     if any(m["character_id"] for m in x["members"]))
        next(m for m in squad["members"] if m["character_id"])["character_id"] = "pnj_x"
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def squad_size_lie(f, s, a, rep):
        squad = next(x for x in s["squads"] if x["members"])
        squad["size"]["max"] += 5
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def task_unknown_goal(f, s, a, rep):
        package = next(x for x in a["packages"]
                       if any(x["goals"][c] for c in GOAL_CHANNELS))
        channel = next(c for c in GOAL_CHANNELS if package["goals"][c])
        package["goals"][channel][0]["task"] = "tarea_falsa"
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def package_unknown_inherit(f, s, a, rep):
        package = next(x for x in a["packages"] if x["inherits_from"])
        package["inherits_from"][0] = "paquete_falso"
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def faction_squad_unknown(f, s, a, rep):
        faction = next(x for x in f["factions"] if x["squads"]["default"])
        faction["squads"]["default"][0]["id"] = "escuadra_falsa"
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def duplicate_id(f, s, a, rep):
        s["squads"][1]["id"] = s["squads"][0]["id"]
        validate_docs(f, s, a, rep, race_ids, character_ids)

    def bad_spawn_state(f, s, a, rep):
        squad = next(x for x in s["squads"] if x["spawn_state_raw"])
        squad["spawn_state_raw"][0]["value"] = 2
        validate_docs(f, s, a, rep, race_ids, character_ids)

    for name, fn in (
        ("relacion fuera de rango", with_relation),
        ("enemigos no cuadran con las relaciones", enemy_lie),
        ("meta.counts.factions mentiroso", counts_lie),
        ("meta.merge.order cambiado", merge_order),
        ("hex de color incoherente", color_hex),
        ("relacion con faccion inexistente", relation_unknown),
        ("escuadra con min > max", squad_min_max),
        ("composition_empty mentiroso", squad_empty_lie),
        ("PNJ de escuadra inexistente", squad_unknown_character),
        ("size de escuadra mentiroso", squad_size_lie),
        ("goal con tarea inexistente", task_unknown_goal),
        ("paquete hereda de uno inexistente", package_unknown_inherit),
        ("faccion con escuadra inexistente", faction_squad_unknown),
        ("id de escuadra duplicado", duplicate_id),
        ("condicion de aparicion con valor 2", bad_spawn_state),
    ):
        defend(name, fn)

    # JSON con NaN: el cargador debe rechazarlo.
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "nan.json"
        path.write_text('{"meta": {"version": 1}, "facciones": [{"id": NaN}]}',
                        encoding="utf-8")
        report = Report()
        if load_json(path, report, "nan.json") is None and report.errors:
            print("ok negativo: JSON con NaN (ilegible)")
        else:
            print("FALLA el caso negativo 'JSON con NaN': se acepto")
            failures += 1

    print(f"== SELFTEST {'OK' if not failures else 'FALLA'} ({failures} fallos) ==")
    return 0 if not failures else 1


def main(argv: list[str] | None = None) -> int:
    root = Path(__file__).resolve().parent.parent
    data = root / "game" / "data"
    ap = argparse.ArgumentParser(
        description="Valida factions.json, squads.json y ai_packages.json.")
    ap.add_argument("--factions", default=str(data / "factions.json"))
    ap.add_argument("--squads", default=str(data / "squads.json"))
    ap.add_argument("--ai", default=str(data / "ai_packages.json"))
    ap.add_argument("--selftest", action="store_true",
                    help="prueba los casos negativos sobre los JSON actuales")
    args = ap.parse_args(argv)

    report = Report()
    factions_doc = load_json(Path(args.factions), report, "factions.json")
    squads_doc = load_json(Path(args.squads), report, "squads.json")
    ai_doc = load_json(Path(args.ai), report, "ai_packages.json")
    if factions_doc is None or squads_doc is None or ai_doc is None:
        for error in report.errors:
            print("ERROR", error)
        print("== FACIONES FALLA ==")
        return 2

    race_ids, character_ids = load_race_ids(root, report)

    if args.selftest:
        return selftest(factions_doc, squads_doc, ai_doc, race_ids, character_ids)

    validate_docs(factions_doc, squads_doc, ai_doc, report, race_ids, character_ids)
    summarise(factions_doc, squads_doc, ai_doc)
    for warning in report.warnings:
        print("AVISO", warning)
    for error in report.errors:
        print("ERROR", error)
    if report.errors:
        print(f"== FACIONES FALLA ({len(report.errors)} errores) ==")
        return 1
    print("== FACIONES OK ==")
    return 0


if __name__ == "__main__":
    sys.exit(main())
