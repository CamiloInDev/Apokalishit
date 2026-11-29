#!/usr/bin/env python3
"""export_factions_json.py - facciones, escuadras y paquetes de IA -> JSON (M2).

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    factions.csv            typecode 10 = FACTION                (30 en base)
    type_52.csv             typecode 52 = SQUAD_TEMPLATE         (112 en base)
    type_77.csv             typecode 77 = UNIQUE_SQUAD_TEMPLATE  (2 en base)
    type_72.csv             typecode 72 = AI_PACKAGE             (69 en base)
    type_22.csv             typecode 22 = AI_TASK                (84 en base)
    type_13.csv             typecode 13 = TOWN                   (39 en base)
    constants.csv           typecode 55 = COLOR_DATA             (24 en base)
    type_76.csv             typecode 76 = ANIMAL_CHARACTER       (10 en base)
    mods/*/  los mismos ficheros (rebirth, Newwworld, Dialogue)

Ojo con los nombres: `squads.csv` NO son escuadras, es CHARACTER (el nombre
miente; ver `docs/mecanicas-catalogo.md` §0.3). Las escuadras de verdad estan en
`type_52.csv`. Y `constants.csv` del volcado raiz es COLOR_DATA, no CONSTANTS.

Salidas:

    game/data/factions.json     facciones, banderas, relaciones, color, razas
    game/data/squads.json       plantillas de escuadra y su composicion
    game/data/ai_packages.json  paquetes de IA + tareas (enums crudos)

Los `.mod` guardan solo los campos cambiados: la fusion es CAMPO A CAMPO por
`strid`, en el orden de `MOD_ORDER`; una celda vacia significa "sin cambio" (no
cero) y gana el ultimo fichero que define el campo.

Las referencias (`strid|v0|v1|v2`) se resuelven a ids contra los otros JSON
cuando el destino esta en el volcado; el crudo se conserva siempre y lo que no
resuelve queda `null` y se cuenta en `meta.counts.unresolved_*`.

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

MOD_ORDER = [
    ("rebirth.mod", "rebirth"),
    ("Newwworld.mod", "Newwworld"),
    ("Dialogue.mod", "Dialogue"),
]
MOD_LABELS = [label for label, _ in MOD_ORDER]
BASE_SOURCE = "gamedata.base"

FACTION_FILE = "factions.csv"
SQUAD_FILE = "type_52.csv"
UNIQUE_FILE = "type_77.csv"
PACKAGE_FILE = "type_72.csv"
TASK_FILE = "type_22.csv"
TOWN_FILE = "type_13.csv"
COLOR_FILE = "constants.csv"
ANIMAL_FILE = "type_76.csv"

# typecode real de cada fichero (se comprueba al leer: si no cuadra, se aborta).
TYPECODES = {
    FACTION_FILE: 10,
    SQUAD_FILE: 52,
    UNIQUE_FILE: 77,
    PACKAGE_FILE: 72,
    TASK_FILE: 22,
    TOWN_FILE: 13,
    COLOR_FILE: 55,
    ANIMAL_FILE: 76,
}

# Umbral de "aliado". Kenshi no lo declara en ninguna tabla: el dato medido es
# `enemy classification` (max relacion para ser enemigo, -10 por defecto).
# 50 es HIPOTESIS: solo marca quien esta claramente arriba.
ALLY_MIN = 50
DEFAULT_ENEMY_THRESHOLD = -10
DEFAULT_RELATION = 0

META_COLUMNS = ("name", "strid", "typecode")

# Roles de una escuadra, en el orden en que se exportan. El campo del FCS y la
# forma declarada en `fcs_schema.json` van en el comentario.
MEMBER_FIELDS = [
    ("squad", "ref.squad"),               # (min, max)
    ("squad2", "ref.squad2"),             # (min, max)
    ("leader", "ref.leader"),             # (count, ?)
    ("random", "ref.choosefrom list"),    # (chance)
    ("animal", "ref.animals"),            # (min, max, age%)
    ("animal2", "ref.animals2"),          # (min, max, age%)
]

SQUAD_FLAGS = [
    ("regenerates", "bool.regenerates"),
    ("roaming_military", "bool.roaming military"),
    ("dont_multiply", "bool.dont multiply"),
    ("patrol_approaches_towns", "bool.patrol approaches towns"),
    ("is_trader", "bool.is trader"),
    ("sells_home", "bool.sell home"),
    ("malnourished", "bool.malnourished"),
    ("persistent", "bool.persistent"),
]

# Enums sin tabla de nombres en `fcs.def`. Solo se conoce el valor por defecto
# que declara el esquema local; no se traduce ningun entero.
TASK_ENUM_DEFAULTS = {
    "classification": "taskPriority.TP_NON_URGENT",
    "ending": "TaskEndEvent.TEE_NOTHING",
    "targeting": "TaskTargetType.TARGET_SPECIFIC",
    "task": "taskType.IDLE",
}


# --- Utilidades --------------------------------------------------------------
def slug(text: str) -> str:
    """'Kral's Chosen' -> 'kral_s_chosen' (ASCII, estable)."""
    norm = unicodedata.normalize("NFKD", text)
    norm = "".join(c for c in norm if not unicodedata.combining(c))
    out = []
    for c in norm.lower():
        out.append(c if c.isalnum() and c.isascii() else "_")
    return "_".join(p for p in "".join(out).split("_") if p)


def read_csv(path: Path, expected_tc: int | None = None,
             warnings: list[str] | None = None) -> list[dict]:
    with path.open(encoding="utf-8", errors="replace", newline="") as fh:
        rows = list(csv.DictReader(fh))
    if expected_tc is not None and rows:
        seen = {row.get("typecode") for row in rows}
        if seen != {str(expected_tc)}:
            raise SystemExit(
                f"ERROR: {path} deberia ser typecode {expected_tc}, trae {sorted(seen)}")
    return rows


def source_files(filename: str) -> list[tuple[str, Path]]:
    """[(fuente, ruta)] en orden de fusion: base primero, luego MOD_ORDER."""
    dumps = ROOT / "re" / "kenshi" / "dumps"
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


def merge_sources(filename: str, warnings: list[str]) -> tuple[OrderedDict, dict]:
    """Fusiona registros por `strid`, campo a campo.

    Devuelve (strid -> {name, sources, fields}, stats). `stats` cuenta registros
    leidos por fuente, campos sobrescritos con OTRO valor y registros tocados.
    """
    merged: OrderedDict = OrderedDict()
    records_by_source: Counter = Counter()
    overwrites = 0
    touched: set[str] = set()
    for source, path in source_files(filename):
        if not path.exists():
            # Los mods no traen todos los tipos: que falte uno no es un error.
            if source == BASE_SOURCE:
                warnings.append(f"falta {path} (se omite)")
            continue
        rows = read_csv(path, TYPECODES.get(filename), warnings)
        records_by_source[source] += len(rows)
        for row in rows:
            strid = (row.get("strid") or "").strip()
            if not strid:
                warnings.append(f"{source}: fila sin strid ({row.get('name')!r})")
                continue
            rec = merged.setdefault(strid, {"name": "", "sources": [], "fields": {}})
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
                if previous is not None and previous != value:
                    overwrites += 1
                    touched.add(strid)
                rec["fields"][column] = value
    stats = {
        "records_by_source": dict(sorted(records_by_source.items())),
        "records_read": sum(records_by_source.values()),
        "after_merge": len(merged),
        "merged_from_several": sum(1 for r in merged.values() if len(r["sources"]) > 1),
        "overwrites": overwrites,
        "records_with_overwrite": len(touched),
    }
    return merged, stats


def as_number(raw: str | None, kind: str, warnings: list[str], where: str):
    if raw is None:
        return None
    try:
        if kind == "bool":
            return raw == "1"
        if kind == "int":
            return int(float(raw))
        return round(float(raw), ROUND)
    except ValueError:
        warnings.append(f"{where}: valor no numerico {raw!r}")
        return None


def parse_refs(raw: str) -> list[tuple[str, list[int]]]:
    """'a|1|2|3;b|4|5|6' -> [('a',[1,2,3]), ('b',[4,5,6])] (numeros tolerantes)."""
    out = []
    for chunk in (raw or "").split(";"):
        chunk = chunk.strip()
        if not chunk:
            continue
        parts = chunk.split("|")
        strid = parts[0].strip()
        if not strid:
            continue
        values = []
        for piece in parts[1:]:
            piece = piece.strip()
            try:
                values.append(int(piece))
            except ValueError:
                values.append(None)
        out.append((strid, values))
    return out


def values_at(values: list[int], index: int):
    return values[index] if index < len(values) else None


def assign_ids(items: list[dict], prefix: str, warnings: list[str]) -> None:
    """Asigna `id` unico (slug del nombre); el orden ya viene fijado por quien llama."""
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


def with_id_first(entry: dict) -> dict:
    ordered = {}
    for key in ("id", "name", "strid", "source", "sources"):
        if key in entry:
            ordered[key] = entry[key]
    for key, value in entry.items():
        if key not in ordered:
            ordered[key] = value
    return ordered


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, indent=1, ensure_ascii=False)
    path.write_text(text + "\n", encoding="utf-8")


def hex_color(value) -> str | None:
    if not isinstance(value, int) or value < 0 or value > 0xFFFFFF:
        return None
    return "#%06X" % value


def load_strid_ids(filename: str, key: str) -> dict[str, str]:
    """strid -> id de un JSON ya exportado (race_stats.json). Vacio si no esta."""
    path = ROOT / "game" / "data" / filename
    if not path.exists():
        return {}
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        return {}
    return {
        entry["strid"]: entry["id"]
        for entry in doc.get(key, [])
        if isinstance(entry, dict) and entry.get("strid") and entry.get("id")
    }


def base_entry(rec: dict, strid: str) -> dict:
    return {
        "name": rec["name"],
        "strid": strid,
        "source": rec["sources"][0],
        "sources": list(rec["sources"]),
    }


# --- ai_packages.json --------------------------------------------------------
def build_tasks(merged: OrderedDict, warnings: list[str]) -> list[dict]:
    tasks = []
    for strid, rec in merged.items():
        f = rec["fields"]
        where = f"{rec['name']} ({strid})"
        tasks.append({
            **base_entry(rec, strid),
            "classification": as_number(f.get("long.classification"), "int", warnings, where),
            "ending": as_number(f.get("long.ending"), "int", warnings, where),
            "targeting": as_number(f.get("long.targeting"), "int", warnings, where),
            "task": as_number(f.get("long.enum"), "int", warnings, where),
        })
    tasks.sort(key=lambda t: (t["name"].lower(), strid_key(t["strid"])))
    assign_ids(tasks, "task", warnings)
    return [with_id_first(t) for t in tasks]


def build_packages(merged: OrderedDict, warnings: list[str]) -> list[dict]:
    packages = []
    for strid, rec in merged.items():
        f = rec["fields"]
        where = f"{rec['name']} ({strid})"
        entry = {
            **base_entry(rec, strid),
            "clears_existing_jobs": as_number(
                f.get("bool.clears existing jobs"), "bool", warnings, where),
            "signal_func": as_number(f.get("long.signal func"), "int", warnings, where),
            "unloaded_func": as_number(f.get("long.unloaded func"), "int", warnings, where),
            "goals": {},
            "inherits_from_raw": [],
            "leads_to_raw": [],
            "contract_end": {
                "delivery_raw": f.get("ref.contract end dialog delivery", ""),
                "passive_raw": f.get("ref.contract end talk passive", ""),
            },
        }
        for channel, column in (
            ("leader", "ref.Leader AI Goals"),
            ("squad", "ref.Squad AI Goals"),
            ("squad2", "ref.Squad2 AI Goals"),
            ("slave", "ref.Slave AI Goals"),
        ):
            entry["goals"][channel] = [
                {
                    "task": None,
                    "strid": ref_strid,
                    "start_hour": values_at(values, 0),
                    "end_hour": values_at(values, 1),
                    "weight": values_at(values, 2),
                    "raw": list(values),
                }
                for ref_strid, values in parse_refs(f.get(column, ""))
            ]
        entry["inherits_from_raw"] = [r for r, _ in parse_refs(f.get("ref.inherits from", ""))]
        entry["leads_to_raw"] = [r for r, _ in parse_refs(f.get("ref.Leads to", ""))]
        packages.append(entry)
    packages.sort(key=lambda p: (p["name"].lower(), strid_key(p["strid"])))
    assign_ids(packages, "package", warnings)
    return [with_id_first(p) for p in packages]


def resolve_packages(packages: list[dict], tasks: list[dict],
                     warnings: list[str]) -> dict:
    task_id = {t["strid"]: t["id"] for t in tasks}
    package_id = {p["strid"]: p["id"] for p in packages}
    unresolved_goals = Counter()
    goals = 0
    for package in packages:
        for channel, items in package["goals"].items():
            for goal in items:
                goals += 1
                goal["task"] = task_id.get(goal["strid"])
                if goal["task"] is None:
                    unresolved_goals[channel] += 1
                    warnings.append(
                        f"paquete {package['name']!r}: tarea {goal['strid']} no existe")
        package["inherits_from"] = []
        for ref in package.pop("inherits_from_raw"):
            ident = package_id.get(ref)
            if ident is None:
                warnings.append(
                    f"paquete {package['name']!r}: hereda de {ref}, que no existe")
            else:
                package["inherits_from"].append(ident)
        package["leads_to"] = []
        for ref in package.pop("leads_to_raw"):
            ident = package_id.get(ref)
            if ident is None:
                warnings.append(
                    f"paquete {package['name']!r}: lleva a {ref}, que no existe")
            else:
                package["leads_to"].append(ident)
    return {
        "task_id": task_id,
        "package_id": package_id,
        "goals": goals,
        "unresolved_goals": dict(sorted(unresolved_goals.items())),
    }


def packages_doc(tasks: list[dict], packages: list[dict], merged_stats: dict,
                 resolution: dict, task_stats: dict) -> dict:
    channels = Counter()
    packages_with_goals = 0
    for package in packages:
        if any(package["goals"][c] for c in package["goals"]):
            packages_with_goals += 1
        for channel, items in package["goals"].items():
            channels[channel] += len(items)
    by_class = Counter(t["classification"] for t in tasks)
    by_task = Counter(t["task"] for t in tasks)
    by_signal = Counter(p["signal_func"] for p in packages)
    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_factions_json.py",
            "source": (
                "re/kenshi/dumps/type_72.csv (AI_PACKAGE) y type_22.csv (AI_TASK) + "
                "mods/{rebirth,Newwworld,Dialogue}/"
            ),
            "counts": {
                "tasks": len(tasks),
                "task_records_read": task_stats["records_read"],
                "task_records_by_source": task_stats["records_by_source"],
                "packages": len(packages),
                "package_records_read": merged_stats["records_read"],
                "package_records_by_source": merged_stats["records_by_source"],
                "packages_merged_from_several": merged_stats["merged_from_several"],
                "packages_with_goals": packages_with_goals,
                "goal_refs": resolution["goals"],
                "goal_refs_by_channel": dict(sorted(channels.items())),
                "unresolved_goal_refs": resolution["unresolved_goals"],
                "inheritance_refs": sum(len(p["inherits_from"]) for p in packages),
                "packages_with_inheritance": sum(
                    1 for p in packages if p["inherits_from"]),
                "leads_to_refs": sum(len(p["leads_to"]) for p in packages),
                "clears_existing_jobs": sum(
                    1 for p in packages if p["clears_existing_jobs"]),
                "task_classification_raw": {
                    str(k): v for k, v in sorted(by_class.items()) if k is not None},
                "task_enum_values": {
                    "distinct": len({k for k in by_task if k is not None}),
                    "min": min((k for k in by_task if k is not None), default=None),
                    "max": max((k for k in by_task if k is not None), default=None),
                },
                "signal_func_raw": {
                    str(k): v for k, v in sorted(by_signal.items()) if k is not None},
            },
            "merge": {
                "order": [BASE_SOURCE] + MOD_LABELS,
                "rule": ("por strid, campo a campo; celda vacia = sin cambio (no cero); "
                         "gana el ultimo fichero que define el campo"),
                "package_overwrites": merged_stats["overwrites"],
                "packages_with_overwrite": merged_stats["records_with_overwrite"],
            },
            "enums": {
                "classification": "taskPriority sin tabla; solo el defecto "
                                  f"{TASK_ENUM_DEFAULTS['classification']} tiene nombre",
                "ending": "TaskEndEvent sin tabla; defecto "
                          f"{TASK_ENUM_DEFAULTS['ending']}",
                "targeting": "TaskTargetType sin tabla; defecto "
                             f"{TASK_ENUM_DEFAULTS['targeting']}",
                "task": "taskType sin tabla; defecto " + TASK_ENUM_DEFAULTS["task"],
                "signal_func": "BlackboardSignalFunctions crudo, sin tabla",
                "unloaded_func": "UnloadedPlatoonJob crudo, sin tabla",
                "goal_time": "start_hour/end_hour/weight en el orden que documenta el "
                             "esquema local; end_hour vale 0, 24 o 100 (100 no cabe en "
                             "0..23): HIPOTESIS, se conserva crudo en `raw`",
            },
            "limitations": [
                "AI_TASK son 4 enteros sin tabla de enums: hay clave, no comportamiento",
                "goal_time: el orden de los 3 enteros sale del esquema, no del binario",
                "contract_end guarda strids de DIALOGUE sin resolver (no estan en game/data)",
                "no se exportan DIALOGUE_PACKAGE ni los paquetes de dialogo",
            ],
            "notes": [
                "un paquete hereda de otro (`inherits_from`); la cadena se exporta plana",
                "los goals de cada canal (leader, squad, squad2, slave) van con su tarea resuelta",
                "una tarea sin id resuelto quedaria con task=null y contada en unresolved_goal_refs",
                "no se copian descripciones de Kenshi: solo nombres, ids y enteros crudos",
            ],
        },
        "tasks": tasks,
        "packages": packages,
    }


# --- squads.json -------------------------------------------------------------
def build_members(rec: dict, strid: str, character_id: dict[str, str],
                  animal_name: dict[str, str],
                  warnings: list[str]) -> tuple[list[dict], Counter]:
    f = rec["fields"]
    where = f"{rec['name']} ({strid})"
    members = []
    unresolved = Counter()
    for role, column in MEMBER_FIELDS:
        for ref_strid, values in parse_refs(f.get(column, "")):
            v0, v1, v2 = (values_at(values, 0), values_at(values, 1),
                          values_at(values, 2))
            is_animal = role in ("animal", "animal2")
            member = {
                "role": role,
                "character_id": None if is_animal else character_id.get(ref_strid),
                "animal_name": animal_name.get(ref_strid) if is_animal else None,
                "strid": ref_strid,
                "min": None,
                "max": None,
                "age": None,
                "chance": None,
            }
            if role in ("squad", "squad2") or is_animal:
                member["min"] = v0
                member["max"] = v1 if (v1 or 0) > 0 else v0
                if is_animal:
                    member["age"] = v2
            elif role == "leader":
                # Solo vale val0 (numero). val1 es 0/100 y 0 NO significa "no
                # sale": 532 escuadras con lider lo llevan a 0.
                member["min"] = v0
                member["max"] = v0
            else:  # random: el numero lo pone num random chars
                member["chance"] = v0
            if is_animal:
                if member["animal_name"] is None:
                    unresolved[role] += 1
                    warnings.append(
                        f"{where}: {role} {ref_strid} no resuelve a ANIMAL_CHARACTER")
            elif member["character_id"] is None:
                unresolved[role] += 1
                warnings.append(f"{where}: {role} {ref_strid} no resuelve a un PNJ")
            members.append(member)
    return members, unresolved


def build_squads(merged: OrderedDict, merged_unique: OrderedDict,
                 character_id: dict[str, str], animal_name: dict[str, str],
                 faction_strids: set[str], warnings: list[str]) -> list[dict]:
    blocks = [(merged, "squad"), (merged_unique, "unique")]
    squads = []
    for block, kind in blocks:
        for strid, rec in block.items():
            f = rec["fields"]
            where = f"{rec['name']} ({strid})"
            members, _ = build_members(rec, strid, character_id, animal_name, warnings)
            faction_ref = parse_refs(f.get("ref.faction", ""))
            faction_strid = faction_ref[0][0] if faction_ref else ""
            if faction_strid and faction_strid not in faction_strids:
                warnings.append(f"{where}: ref.faction {faction_strid} no existe")
            entry = {
                **base_entry(rec, strid),
                "kind": kind,
                "faction": None,
                "faction_strid": faction_strid,
                "members": members,
                "size": {"min": 0, "max": 0},
                "num_random_chars": as_number(
                    f.get("long.num random chars"), "int", warnings, where),
                "num_random_chars_max": as_number(
                    f.get("long.num random chars max"), "int", warnings, where),
                "composition_empty": not members,
                "flags": {
                    key: as_number(f.get(column), "bool", warnings, where)
                    for key, column in SQUAD_FLAGS if column in f
                },
                "links": {
                    "housemates_raw": [r for r, _ in parse_refs(f.get("ref.housemates", ""))],
                    "prisoners_raw": [r for r, _ in parse_refs(f.get("ref.prisoners", ""))],
                    "slaves_raw": [r for r, _ in parse_refs(f.get("ref.slaves", ""))],
                    "nest_raw": next(
                        (r for r, _ in parse_refs(f.get("ref.nest", ""))), ""),
                },
                "ai_packages": [],
                "ai_packages_raw": [r for r, _ in parse_refs(f.get("ref.AI packages", ""))],
                "spawn_state_raw": [
                    {"strid": ref_strid, "value": values_at(values, 0)}
                    for ref_strid, values in parse_refs(f.get("ref.world state", ""))
                ],
            }
            if kind == "unique":
                entry["unique"] = {
                    "missions_raw": [r for r, _ in parse_refs(f.get("ref.missions", ""))],
                    "replacement_time": as_number(
                        f.get("long.replacement time"), "int", warnings, where),
                }
            rmin, rmax = count_size(entry)
            entry["size"] = {"min": rmin, "max": rmax}
            squads.append(entry)
    squads.sort(key=lambda s: (s["name"].lower(), s["kind"], strid_key(s["strid"])))
    assign_ids(squads, "squad", warnings)
    return [with_id_first(s) for s in squads]


def count_size(entry: dict) -> tuple[int, int]:
    """Personas por escuadra: squad + squad2 + lideres + random min/max.

    Los animales van aparte (no cuentan como PNJ) y `random` no aporta cantidad
    por miembro: la pone `num random chars`.
    """
    rmin = rmax = 0
    for member in entry["members"]:
        if member["role"] in ("squad", "squad2", "leader"):
            rmin += member["min"] or 0
            rmax += member["max"] or 0
    rand_min = entry.get("num_random_chars") or 0
    rand_max = entry.get("num_random_chars_max") or 0
    rmin += rand_min
    # max 0 = fijo en min (misma regla que los miembros: val1 0 = no aleatorio)
    rmax += rand_max if rand_max > 0 else rand_min
    return rmin, rmax


# --- factions.json -----------------------------------------------------------
FACTION_SCALARS = [
    ("default_relation", "long.default relation", "int"),
    ("enemy_threshold", "long.enemy classification", "int"),
    ("business_relation_min", "long.business relations", "int"),
    ("fundamental_type", "long.fundamental type", "int"),
    ("squad_formation", "long.squad formation", "int"),
    ("trustworthy", "float.trustworthy", "float"),
    ("road_preference", "float.road preference", "float"),
    ("run_away_ratio_of_squad_size", "float.run away ratio of squad size", "float"),
    ("run_away_ratio_relative_to_enemy", "float.run away ratio relative to enemy",
     "float"),
    ("max_prosperity", "long.max prosperity", "int"),
    ("roaming_population", "long.roaming population", "int"),
    ("num_ranks", "long.num ranks", "int"),
    ("num_negative_ranks", "long.num negative ranks", "int"),
]

FACTION_FLAGS = [
    ("anti_slavery", "bool.anti slavery"),
    ("heals_strangers", "bool.heals strangers"),
    ("not_real", "bool.not real"),
    ("offers_bounties", "bool.offers bounties"),
    ("allow_slaves_weapons", "bool.allow slaves weapons"),
]

# ref.squads / ref.bar squads / ... -> nombre en el JSON
FACTION_SQUAD_REFS = [
    ("default", "ref.squads"),
    ("bar", "ref.bar squads"),
    ("roaming", "ref.roaming squads"),
    ("special", "ref.special squads"),
    ("residents", "ref.residents"),
]


def build_factions(merged: OrderedDict, color_merged: OrderedDict,
                   race_id: dict[str, str], warnings: list[str]) -> list[dict]:
    colors = {}
    for strid, rec in color_merged.items():
        f = rec["fields"]
        c1 = as_number(f.get("long.color 1"), "int", warnings, f"color {strid}")
        c2 = as_number(f.get("long.color 2"), "int", warnings, f"color {strid}")
        colors[strid] = {
            "strid": strid,
            "name": rec["name"],
            "color1": c1,
            "color2": c2,
            "hex1": hex_color(c1),
            "hex2": hex_color(c2),
        }

    factions = []
    for strid, rec in merged.items():
        f = rec["fields"]
        where = f"{rec['name']} ({strid})"
        entry = {
            **base_entry(rec, strid),
            "flags": {
                key: as_number(f.get(column), "bool", warnings, where)
                for key, column in FACTION_FLAGS if column in f
            },
        }
        for key, column, kind in FACTION_SCALARS:
            entry[key] = as_number(f.get(column), kind, warnings, where)
        entry["ranks"] = []
        for i in range(8):
            name = f.get(f"string.rank{i}")
            if name:
                entry["ranks"].append({"code": f"rank{i}", "name": name})
        for i in range(6):
            name = f.get(f"string.negative rank{i}")
            if name:
                entry["ranks"].append({"code": f"negative rank{i}", "name": name})
        color_ref = parse_refs(f.get("ref.color", ""))
        entry["color"] = None
        if color_ref:
            color_strid = color_ref[0][0]
            if color_strid in colors:
                entry["color"] = dict(colors[color_strid])
            else:
                entry["color"] = {"strid": color_strid, "name": None, "color1": None,
                                  "color2": None, "hex1": None, "hex2": None}
                warnings.append(f"{where}: ref.color {color_strid} no existe")
        entry["races"] = []
        for ref_strid, values in parse_refs(f.get("ref.races", "")):
            rid = race_id.get(ref_strid)
            if rid is None:
                warnings.append(f"{where}: ref.races {ref_strid} no resuelve a una raza")
            entry["races"].append({
                "race_id": rid,
                "strid": ref_strid,
                "percent": values_at(values, 0),
            })
        entry["relations_raw"] = [
            {"faction_id": None, "strid": ref_strid,
             "value": values_at(values, 0), "raw": list(values)}
            for ref_strid, values in parse_refs(f.get("ref.relations", ""))
        ]
        entry["squads"] = {}
        for key, column in FACTION_SQUAD_REFS:
            entry["squads"][key] = [
                {"id": None, "strid": ref_strid,
                 "count": values_at(values, 0), "priority": values_at(values, 1),
                 "raw": list(values)}
                for ref_strid, values in parse_refs(f.get(column, ""))
            ]
        resident_ref = parse_refs(f.get("ref.default resident", ""))
        entry["squads"]["default_resident"] = None
        if resident_ref:
            ref_strid, values = resident_ref[0]
            entry["squads"]["default_resident"] = {
                "id": None, "strid": ref_strid,
                "count": values_at(values, 0), "priority": values_at(values, 1),
                "raw": list(values),
            }
        entry["ai"] = {
            "goals": [
                {"task_id": None, "strid": ref_strid,
                 "start_hour": values_at(values, 0),
                 "end_hour": values_at(values, 1),
                 "weight": values_at(values, 2), "raw": list(values)}
                for ref_strid, values in parse_refs(f.get("ref.AI Goals", ""))
            ],
            "fallback_id": None,
            "fallback_raw": "",
        }
        fallback = parse_refs(f.get("ref.AI fallback", ""))
        if fallback:
            entry["ai"]["fallback_raw"] = fallback[0][0]
        legal = parse_refs(f.get("ref.legal system", ""))
        entry["legal_system_id"] = None
        entry["legal_system_raw"] = legal[0][0] if legal else ""
        entry["allies"] = []
        entry["enemies"] = []
        entry["towns"] = []
        factions.append(entry)
    factions.sort(key=lambda f: (f["name"].lower(), strid_key(f["strid"])))
    assign_ids(factions, "faction", warnings)
    return [with_id_first(f) for f in factions]


def resolve_factions(factions: list[dict], squads: list[dict], towns: list[dict],
                     task_id: dict[str, str], package_id: dict[str, str],
                     warnings: list[str]) -> dict:
    faction_id = {f["strid"]: f["id"] for f in factions}
    squad_id = {s["strid"]: s["id"] for s in squads}
    stats = Counter()
    unresolved = Counter()

    for faction in factions:
        resolved = []
        for relation in faction.pop("relations_raw"):
            target = faction_id.get(relation["strid"])
            if target is None:
                unresolved["relations"] += 1
                warnings.append(
                    f"faccion {faction['name']!r}: relacion con {relation['strid']} "
                    "que no existe")
            relation["faction_id"] = target
            if target and relation["value"] is not None:
                resolved.append(relation)
            stats["relation_edges"] += 1
        faction["relations"] = resolved
        threshold = faction["enemy_threshold"]
        if threshold is None:
            threshold = DEFAULT_ENEMY_THRESHOLD
        faction["allies"] = sorted({
            r["faction_id"] for r in resolved
            if r["value"] >= ALLY_MIN and r["faction_id"] != faction["id"]})
        faction["enemies"] = sorted({
            r["faction_id"] for r in resolved
            if r["value"] <= threshold and r["faction_id"] != faction["id"]})
        stats["allies"] += len(faction["allies"])
        stats["enemies"] += len(faction["enemies"])
        stats["neutral_edges"] += sum(
            1 for r in resolved
            if threshold < r["value"] < ALLY_MIN)

        for key in ("default", "bar", "roaming", "special", "residents"):
            for ref in faction["squads"][key]:
                ident = squad_id.get(ref["strid"])
                if ident is None:
                    unresolved["squads"] += 1
                    warnings.append(
                        f"faccion {faction['name']!r}: escuadra {ref['strid']} no existe")
                ref["id"] = ident
                stats["squad_refs"] += 1
        resident = faction["squads"]["default_resident"]
        if resident:
            resident["id"] = squad_id.get(resident["strid"])
            if resident["id"] is None:
                unresolved["squads"] += 1
                warnings.append(
                    f"faccion {faction['name']!r}: residente {resident['strid']} no existe")
            stats["squad_refs"] += 1

        for goal in faction["ai"]["goals"]:
            goal["task_id"] = task_id.get(goal["strid"])
            if goal["task_id"] is None:
                unresolved["ai_goals"] += 1
                warnings.append(
                    f"faccion {faction['name']!r}: AI goal {goal['strid']} no existe")
        if faction["ai"]["fallback_raw"]:
            faction["ai"]["fallback_id"] = package_id.get(faction["ai"]["fallback_raw"])
            if faction["ai"]["fallback_id"] is None:
                unresolved["ai_fallback"] += 1
                warnings.append(
                    f"faccion {faction['name']!r}: AI fallback "
                    f"{faction['ai']['fallback_raw']} no existe")
        if faction["legal_system_raw"]:
            faction["legal_system_id"] = faction_id.get(faction["legal_system_raw"])
            if faction["legal_system_id"] is None:
                unresolved["legal_system"] += 1
                warnings.append(
                    f"faccion {faction['name']!r}: legal system "
                    f"{faction['legal_system_raw']} no existe")

    per_faction_towns: dict[str, list[str]] = {}
    for town in towns:
        if town["faction_id"]:
            per_faction_towns.setdefault(town["faction_id"], []).append(town["id"])
    for faction in factions:
        faction["towns"] = sorted(per_faction_towns.get(faction["id"], []))
    stats["towns_with_faction"] = sum(
        1 for t in towns if t["faction_id"])
    stats["town_links"] = sum(len(v) for v in per_faction_towns.values())

    for squad in squads:
        squad["faction"] = faction_id.get(squad["faction_strid"])
        if squad["faction"] is None and squad["faction_strid"]:
            unresolved["squad_faction"] += 1
        squad["ai_packages"] = []
        for ref in squad.pop("ai_packages_raw"):
            ident = package_id.get(ref)
            if ident is None:
                unresolved["squad_ai_package"] += 1
                warnings.append(
                    f"escuadra {squad['name']!r}: AI package {ref} no existe")
            else:
                squad["ai_packages"].append(ident)
        links = squad["links"]
        for key in ("housemates", "prisoners", "slaves"):
            raw = links.pop(key + "_raw")
            links[key] = []
            for ref in raw:
                ident = squad_id.get(ref)
                if ident is None:
                    unresolved["squad_links"] += 1
                else:
                    links[key].append(ident)
    stats["unresolved"] = dict(sorted(unresolved.items()))
    return stats


# --- TOWN --------------------------------------------------------------------
def build_towns(merged: OrderedDict, warnings: list[str]) -> list[dict]:
    towns = []
    for strid, rec in merged.items():
        f = rec["fields"]
        where = f"{rec['name']} ({strid})"
        faction = parse_refs(f.get("ref.faction", ""))
        entry = {
            **base_entry(rec, strid),
            "faction_id": None,
            "faction_strid": faction[0][0] if faction else "",
            "public": as_number(f.get("bool.is public"), "bool", warnings, where),
            "secret": as_number(f.get("bool.is secret"), "bool", warnings, where),
            "type": as_number(f.get("long.type"), "int", warnings, where),
            "roaming_squads_raw": [
                r for r, _ in parse_refs(f.get("ref.roaming squads", ""))],
        }
        towns.append(entry)
    towns.sort(key=lambda t: (t["name"].lower(), strid_key(t["strid"])))
    assign_ids(towns, "town", warnings)
    return [with_id_first(t) for t in towns]


def factions_doc(factions: list[dict], resolution: dict,
                 merged_stats: dict) -> dict:
    flags_false_missing = 0
    for faction in factions:
        flags_false_missing += 5 - len(faction["flags"])
    by_fundamental = Counter(
        f["fundamental_type"] for f in factions if f["fundamental_type"] is not None)
    with_relations = sum(1 for f in factions if f["relations"])
    colors_ok = sum(1 for f in factions if f["color"] and f["color"]["hex1"])
    with_races = sum(1 for f in factions if f["races"])
    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_factions_json.py",
            "source": (
                "re/kenshi/dumps/factions.csv (FACTION, typecode 10) y constants.csv "
                "(COLOR_DATA, 55) + mods/{rebirth,Newwworld,Dialogue}/; "
                "refs de raza resueltas contra game/data/race_stats.json"
            ),
            "counts": {
                "factions": len(factions),
                "records_read": merged_stats["records_read"],
                "records_by_source": merged_stats["records_by_source"],
                "factions_merged_from_several": merged_stats["merged_from_several"],
                "with_relations": with_relations,
                "relation_edges": resolution["relation_edges"],
                "allies": resolution["allies"],
                "enemies": resolution["enemies"],
                "neutral_edges": resolution["neutral_edges"],
                "with_color": sum(1 for f in factions if f["color"]),
                "with_color_hex": colors_ok,
                "with_races": with_races,
                "race_refs": sum(len(f["races"]) for f in factions),
                "squad_refs": resolution["squad_refs"],
                "town_links": resolution["town_links"],
                "towns_with_faction": resolution["towns_with_faction"],
                "with_towns": sum(1 for f in factions if f["towns"]),
                "with_ai_goals": sum(1 for f in factions if f["ai"]["goals"]),
                "with_ai_fallback": sum(
                    1 for f in factions if f["ai"]["fallback_id"]),
                "by_fundamental_type": {
                    str(k): v for k, v in sorted(by_fundamental.items())},
                "flags_missing": flags_false_missing,
                "unresolved_refs": resolution["unresolved"],
            },
            "merge": {
                "order": [BASE_SOURCE] + MOD_LABELS,
                "rule": ("por strid, campo a campo; celda vacia = sin cambio (no cero); "
                         "gana el ultimo fichero que define el campo"),
                "overwrites": merged_stats["overwrites"],
                "factions_with_overwrite": merged_stats["records_with_overwrite"],
            },
            "rules": {
                "relation": ("value de `ref.relations` (val0, -100..+100). Solo ~12 % de "
                             "las parejas estan declaradas; si no, default_relation"),
                "ally_min": ALLY_MIN,
                "enemy_rule": ("enemigo si value <= enemy_threshold de la faccion que "
                               "declara (long.enemy classification, -10 por defecto)"),
                "squad_ref": ("count=val0, priority=val1; count 0 = relleno por defecto "
                              "(solo documentado para residents)"),
                "color": "hex = #RRGGBB de long.color 1/2 (paquete entero)",
            },
            "enums": {
                "fundamental_type": "CharacterTypeEnum sin tabla; solo el entero crudo",
                "squad_formation": "SquadFormation sin tabla; solo el entero crudo",
                "relation_val1": ("segundo entero de cada relacion: solo 0/100 observados, "
                                  "sin significado documentado; se conserva en raw"),
            },
            "limitations": [
                "solo ~12 % de las parejas de facciones tienen relacion declarada",
                "`ref.races` es porcentaje por raza; no se normaliza ni se valida que sume 100",
                "color: solo 31 de 103 facciones declaran `ref.color`; el entero->RGB es hipotesis",
                "los enums de faccion (fundamental_type, squad_formation) no tienen tabla",
                "ref.campaigns / ref.trade culture / ref.biomes no se exportan",
                "WORLD_EVENT_STATE: en el esquema, 0 registros en el volcado",
            ],
            "notes": [
                "una entrada por strid: base y mods se fusionan, no se duplican",
                "`relations` es la vista de esa faccion; las parejas no declaradas usan default_relation",
                "`towns` y `squads` salen de cruzar TOWN y SQUAD_TEMPLATE; son referencia, no contenido",
                "no se copian descripciones de Kenshi: solo nombres, ids y numeros",
            ],
        },
        "factions": factions,
    }


def squads_doc(squads: list[dict], merged_stats: dict, unique_stats: dict,
               character_id: dict[str, str], resolution: dict) -> dict:
    roles = Counter()
    unresolved_members = Counter()
    animal_refs = 0
    for squad in squads:
        for member in squad["members"]:
            roles[member["role"]] += 1
            if member["role"] in ("animal", "animal2"):
                animal_refs += 1
                if member["animal_name"] is None:
                    unresolved_members[member["role"]] += 1
            elif member["character_id"] is None:
                unresolved_members[member["role"]] += 1
    empty = [s for s in squads if s["composition_empty"]]
    sizes = [s["size"]["max"] for s in squads if s["size"]["max"]]
    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_factions_json.py",
            "source": (
                "re/kenshi/dumps/type_52.csv (SQUAD_TEMPLATE) y type_77.csv "
                "(UNIQUE_SQUAD_TEMPLATE) + mods/{rebirth,Newwworld,Dialogue}/; "
                "refs de PNJ resueltas contra game/data/race_stats.json y las de "
                "animales contra type_76.csv (ANIMAL_CHARACTER)"
            ),
            "counts": {
                "squads": len(squads),
                "squads_kind": dict(sorted(Counter(s["kind"] for s in squads).items())),
                "records_read": merged_stats["records_read"] + unique_stats["records_read"],
                "records_by_source": merged_stats["records_by_source"],
                "unique_records_by_source": unique_stats["records_by_source"],
                "squads_merged_from_several": merged_stats["merged_from_several"],
                "with_members": len(squads) - len(empty),
                "composition_empty": len(empty),
                "members_by_role": dict(sorted(roles.items())),
                "members": sum(roles.values()),
                "with_faction": sum(1 for s in squads if s["faction"]),
                "with_ai_packages": sum(1 for s in squads if s["ai_packages"]),
                "size_max": max(sizes) if sizes else 0,
                "spawn_state_refs": sum(len(s["spawn_state_raw"]) for s in squads),
                "animal_refs": animal_refs,
                "unresolved_character_refs": dict(sorted(unresolved_members.items())),
                "unresolved_squad_refs": {
                    key: value for key, value in resolution["unresolved"].items()
                    if key.startswith("squad")},
                "character_ids_available": len(character_id),
            },
            "merge": {
                "order": [BASE_SOURCE] + MOD_LABELS,
                "rule": ("por strid, campo a campo; celda vacia = sin cambio (no cero); "
                         "gana el ultimo fichero que define el campo"),
                "overwrites": merged_stats["overwrites"],
                "squads_with_overwrite": merged_stats["records_with_overwrite"],
            },
            "members": {
                "roles": ["squad", "squad2", "leader", "random", "animal", "animal2"],
                "fields": {
                    "squad": "min=val0, max=val1 (max 0 = fijo en min)",
                    "squad2": "igual que squad (segunda mitad)",
                    "leader": "min=max=val0; val1 se ignora (0 no significa 'no sale')",
                    "random": "chance=val0; cuantos salen lo dice num_random_chars",
                    "animal": "min=val0, max=val1, age=val2 (% de adulto, 100=adulto)",
                    "animal2": "igual que animal",
                },
                "size_rule": ("min/max = suma de squad + squad2 + lideres + num random "
                              "chars; los animales no cuentan como PNJ"),
            },
            "limitations": [
                "68 plantillas no tienen composicion (marcadas `composition_empty`): son "
                "plantillas base, tiendas que usan otro mecanismo o restos de mods",
                "`random` no da cantidad por miembro: solo la lista de candidatos y la tirada",
                "VENDOR_LIST y DIALOGUE_PACKAGE no se resuelven (fuera de este carril)",
                "los enums de calidad de equipo (crossbow/robotics levels) quedan crudos",
                "los PNJ se resuelven contra race_stats.json: 4 refs de otros mods no existen",
                "`spawn_state_raw` son condiciones de aparicion (WORLD_EVENT_STATE) sin tabla "
                "en el volcado: se guardan como strid crudo, no se evaluan",
            ],
            "notes": [
                "`squads.csv` NO es esta tabla: es CHARACTER (ver docs/mecanicas-catalogo.md)",
                "las escuadras unicas (kind=unique) llevan `unique.missions_raw` y no suelen tener faccion",
                "`links` son otras escuadras (housemates/prisoners/slaves) ya resueltas a ids",
                "no se copian descripciones de Kenshi: solo nombres, ids y numeros",
            ],
        },
        "squads": squads,
    }


# --- main --------------------------------------------------------------------
ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    dumps = ROOT / "re" / "kenshi" / "dumps"
    out = ROOT / "game" / "data"

    for need in (FACTION_FILE, SQUAD_FILE, UNIQUE_FILE, PACKAGE_FILE, TASK_FILE,
                 TOWN_FILE, COLOR_FILE):
        if not (dumps / need).exists():
            print(f"ERROR: falta {dumps / need}")
            print("       los volcados no van en git; ver docs/kenshi-datos.md")
            return 2

    warnings: list[str] = []

    faction_merged, faction_stats = merge_sources(FACTION_FILE, warnings)
    squad_merged, squad_stats = merge_sources(SQUAD_FILE, warnings)
    unique_merged, unique_stats = merge_sources(UNIQUE_FILE, warnings)
    package_merged, package_stats = merge_sources(PACKAGE_FILE, warnings)
    task_merged, task_stats = merge_sources(TASK_FILE, warnings)
    town_merged, _ = merge_sources(TOWN_FILE, warnings)
    color_merged, _ = merge_sources(COLOR_FILE, warnings)
    animal_merged, _ = merge_sources(ANIMAL_FILE, warnings)
    animal_name = {strid: rec["name"] for strid, rec in animal_merged.items()}

    race_id = load_strid_ids("race_stats.json", "races")
    character_id = load_strid_ids("race_stats.json", "characters")
    if not race_id or not character_id:
        warnings.append("race_stats.json no esta: razas y PNJ quedan sin resolver")

    tasks = build_tasks(task_merged, warnings)
    packages = build_packages(package_merged, warnings)
    ai_resolution = resolve_packages(packages, tasks, warnings)
    ai_doc = packages_doc(tasks, packages, package_stats, ai_resolution, task_stats)

    towns = build_towns(town_merged, warnings)

    factions = build_factions(faction_merged, color_merged, race_id, warnings)
    faction_id = {f["strid"]: f["id"] for f in factions}
    for town in towns:
        town["faction_id"] = faction_id.get(town["faction_strid"])
        if town["faction_strid"] and town["faction_id"] is None:
            warnings.append(
                f"pueblo {town['name']!r}: ref.faction {town['faction_strid']} no existe")
    squads = build_squads(squad_merged, unique_merged, character_id, animal_name,
                          set(faction_merged), warnings)
    resolution = resolve_factions(
        factions, squads, towns,
        ai_resolution["task_id"], ai_resolution["package_id"], warnings)

    write_json(out / "factions.json",
               factions_doc(factions, resolution, faction_stats))
    write_json(out / "squads.json",
               squads_doc(squads, squad_stats, unique_stats, character_id, resolution))
    write_json(out / "ai_packages.json", ai_doc)

    print(f"{len(factions)} facciones -> {out / 'factions.json'} "
          f"({faction_stats['records_read']} registros, "
          f"{len(factions)} tras merge)")
    print(f"  relaciones: {resolution['relation_edges']} "
          f"({sum(len(f['allies']) for f in factions)} aliadas / "
          f"{sum(len(f['enemies']) for f in factions)} enemigas)")
    print(f"  con color: {sum(1 for f in factions if f['color'] and f['color']['hex1'])}, "
          f"con razas: {sum(1 for f in factions if f['races'])}, "
          f"con pueblos: {sum(1 for f in factions if f['towns'])}")
    print(f"{len(squads)} escuadras -> {out / 'squads.json'} "
          f"({squad_stats['records_read'] + unique_stats['records_read']} registros, "
          f"{sum(1 for s in squads if s['composition_empty'])} sin composicion)")
    print(f"{len(tasks)} tareas y {len(packages)} paquetes -> "
          f"{out / 'ai_packages.json'} ({ai_resolution['goals']} goals)")
    if warnings:
        print(f"AVISOS ({len(warnings)}):")
        for warning in warnings[:20]:
            print("  -", warning)
        if len(warnings) > 20:
            print(f"  ... y {len(warnings) - 20} mas")
    else:
        print("sin avisos")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
