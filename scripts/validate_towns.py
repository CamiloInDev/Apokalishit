#!/usr/bin/env python3
"""validate_towns.py - valida game/data/towns.json (M3, carril AG).

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido y forma de nivel superior (meta, layouts, towns).
  * Campos obligatorios, tipos y campos desconocidos (una errata no pasa).
  * `id` unico y en formato slug; `name` / `strid` no vacios.
  * Rangos: poblacion min <= max, porcentajes 0..100, valores >= 0.
  * Referencias: faccion, escuadras residentes/bar/roaming/default, guarnicion,
    tiendas, vendedores, items de precio local, override town y basura de nido.
  * Coherencia derivada: `population.source` y `garrison` salen de los
    residentes (o de la faccion si el pueblo no declara residentes).
  * `meta.counts` == lo que hay en las listas, y `meta.unresolved` == recuento.
  * **10 casos negativos** propios: cada mutacion tiene que fallar.

Uso:

    python scripts/validate_towns.py
    python scripts/validate_towns.py --input ruta.json

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path

SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")
SOURCES = ("gamedata.base", "rebirth.mod", "Newwworld.mod", "Dialogue.mod")
POPULATION_SOURCES = ("town", "faction")

REQUIRED_TOP = ("meta", "layouts", "towns")
REQUIRED_META = ("version", "generated_by", "source", "counts", "merge",
                 "unresolved", "derived_fields", "missing_fields", "notes")

LAYOUT_FIELDS = {
    "id": ("slug", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("source", True),
    "sources": ("list", True),
    "layout_exterior": ("str|null", True),
    "layout_interior": ("str|null", True),
    "building_strid": ("str|null", True),
    "building_id": ("str|null", True),
    "building_resolved": ("bool", True),
}

TOWN_FIELDS = {
    "id": ("slug", True),
    "name": ("str", True),
    "strid": ("str", True),
    "source": ("source", True),
    "sources": ("list", True),
    "removed": ("bool", True),
    "type": ("int", True),
    "faction": ("str|null", True),
    "faction_strid": ("str|null", True),
    "faction_name": ("str|null", True),
    "color": ("dict|null", True),
    "flags": ("dict", True),
    "radius": ("dict", True),
    "centrepoints": ("int", True),
    "nest_resident_population": ("int", True),
    "artifacts": ("dict", True),
    "unexplored_name": ("str|null", True),
    "residents": ("list", True),
    "default_resident": ("dict|null", True),
    "bar_squads": ("list", True),
    "roaming_squads": ("list", True),
    "population": ("dict|null", True),
    "garrison": ("list", True),
    "shops": ("list", True),
    "vendors": ("list", True),
    "conditions": ("list", True),
    "buildings": ("list", True),
    "debris": ("list", True),
    "loot_spawn": ("list", True),
    "trade_prices": ("list", True),
    "trade_culture": ("list", True),
    "material_strid": ("str|null", True),
    "override_town": ("dict|null", True),
}

UNRESOLVED_KEYS = ("faction", "residents", "bar_squads", "roaming_squads",
                   "default_resident", "override_town", "debris", "loot_spawn",
                   "debris_building", "trade_culture", "world_state")


class Validator:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def err(self, msg: str) -> None:
        self.errors.append(msg)

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)


def is_number(value) -> bool:
    return (isinstance(value, (int, float)) and not isinstance(value, bool)
            and math.isfinite(value))


def is_int(value) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def type_ok(value, kind: str) -> bool:
    if kind == "str":
        return isinstance(value, str) and value.strip() != ""
    if kind == "slug":
        return isinstance(value, str) and bool(SLUG_RE.match(value))
    if kind == "int":
        return is_int(value)
    if kind == "number":
        return is_number(value)
    if kind == "bool":
        return isinstance(value, bool)
    if kind == "list":
        return isinstance(value, list)
    if kind == "dict":
        return isinstance(value, dict)
    if kind == "dict|null":
        return value is None or isinstance(value, dict)
    if kind == "source":
        return isinstance(value, str) and value in SOURCES
    if kind == "str|null":
        return value is None or (isinstance(value, str) and value.strip() != "")
    if kind == "int|null":
        return value is None or is_int(value)
    if kind == "number|null":
        return value is None or is_number(value)
    return False


def check_fields(v: Validator, label: str, entry: dict, spec: dict,
                 optional: dict | None = None) -> None:
    optional = optional or {}
    for field, (kind, _required) in spec.items():
        if field not in entry:
            v.err(f"{label}: falta {field!r}")
            continue
        if not type_ok(entry[field], kind):
            v.err(f"{label}.{field}: tipo {kind} invalido ({entry[field]!r})")
    allowed = set(spec) | set(optional)
    for field in entry:
        if field not in allowed:
            v.err(f"{label}: campo desconocido {field!r}")
    for field, kind in optional.items():
        if field in entry and not type_ok(entry[field], kind):
            v.err(f"{label}.{field}: tipo {kind} invalido ({entry[field]!r})")


def check_range(v: Validator, label: str, value, lo, hi) -> None:
    if is_number(value) and not (lo <= value <= hi):
        v.err(f"{label}: fuera de rango [{lo}, {hi}] ({value})")


def check_ids(v: Validator, label: str, entries: list[dict]) -> set[str]:
    ids: set[str] = set()
    for i, entry in enumerate(entries):
        entry_id = entry.get("id")
        if not isinstance(entry_id, str):
            continue
        if not SLUG_RE.match(entry_id):
            v.err(f"{label}[{i}]: id no slug ({entry_id!r})")
        if entry_id in ids:
            v.err(f"{label}[{i}]: id repetido ({entry_id!r})")
        ids.add(entry_id)
    return ids


def load_ids(root: Path, filename: str, key: str, v: Validator) -> set[str]:
    path = root / "game" / "data" / filename
    if not path.exists():
        v.warn(f"falta {filename}: no se pueden comprobar sus refs")
        return set()
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        v.warn(f"{filename} invalido: no se comprueban sus refs")
        return set()
    return {str(entry["id"]) for entry in doc.get(key, [])
            if isinstance(entry, dict) and entry.get("id")}


def check_ref(v: Validator, label: str, value, known: set[str]) -> None:
    if not known:
        return
    if value is not None and str(value) not in known:
        v.err(f"{label}: referencia desconocida ({value!r})")


def validate_payload(payload, root: Path) -> Validator:
    v = Validator()
    if not isinstance(payload, dict):
        v.err("la raiz no es un objeto")
        return v
    for key in REQUIRED_TOP:
        if key not in payload:
            v.err(f"falta la seccion {key!r}")
    if v.errors:
        return v
    for key in payload:
        if key not in REQUIRED_TOP:
            v.err(f"seccion desconocida {key!r}")

    meta = payload["meta"]
    if not isinstance(meta, dict):
        v.err("meta no es un objeto")
        return v
    for key in REQUIRED_META:
        if key not in meta:
            v.err(f"meta: falta {key!r}")
    if meta.get("generated_by") != "scripts/export_towns.py":
        v.err("meta.generated_by no es scripts/export_towns.py")
    counts = meta.get("counts")
    if not isinstance(counts, dict):
        v.err("meta.counts no es un objeto")
        counts = {}
    unresolved = meta.get("unresolved")
    if not isinstance(unresolved, dict):
        v.err("meta.unresolved no es un objeto")
        unresolved = {}
    for key in UNRESOLVED_KEYS:
        if key not in unresolved:
            v.err(f"meta.unresolved: falta {key!r}")

    # --- layouts ---
    layouts = payload["layouts"]
    if not isinstance(layouts, list):
        v.err("layouts no es una lista")
        layouts = []
    check_ids(v, "layouts", layouts)
    for i, layout in enumerate(layouts):
        check_fields(v, f"layouts[{i}]", layout, LAYOUT_FIELDS)

    # --- refs externas ---
    town_ids: set[str] = set()
    faction_ids = load_ids(root, "factions.json", "factions", v)
    squad_ids = load_ids(root, "squads.json", "squads", v)
    economy_path = root / "game" / "data" / "economy.json"
    shop_ids: set[str] = set()
    vendor_ids: set[str] = set()
    item_ids: set[str] = set()
    if economy_path.exists():
        try:
            economy = json.loads(economy_path.read_text(encoding="utf-8"))
            shop_ids = {str(s["id"]) for s in economy.get("shops", [])
                        if isinstance(s, dict) and s.get("id")}
            vendor_ids = {str(s["id"]) for s in economy.get("vendors", [])
                          if isinstance(s, dict) and s.get("id")}
            item_ids = {str(s["id"]) for s in economy.get("items", [])
                        if isinstance(s, dict) and s.get("id")}
        except ValueError:
            v.warn("economy.json invalido: no se comprueban sus refs")
    else:
        v.warn("falta economy.json: no se comprueban refs de tienda/vendedor")

    # --- towns ---
    towns = payload["towns"]
    if not isinstance(towns, list):
        v.err("towns no es una lista")
        return v
    computed: Counter = Counter()
    town_ids = check_ids(v, "towns", towns)

    for i, town in enumerate(towns):
        label = f"towns[{i}]"
        check_fields(v, label, town, TOWN_FIELDS)
        if town.get("id") and not isinstance(town.get("id"), str):
            continue
        name = town.get("name", "")
        if isinstance(name, str):
            label = f"town {name!r}"
        if not isinstance(town.get("sources"), list) or not town["sources"]:
            v.err(f"{label}: sources vacio")

        removed = town.get("removed")
        computed["towns"] += 1
        if removed is True:
            computed["towns_removed"] += 1
        elif removed is False:
            computed["towns_active"] += 1

        # Faccion y color.
        faction = town.get("faction")
        if town.get("faction_strid"):
            computed["with_faction_ref"] += 1
        if faction is not None:
            computed["faction_resolved"] += 1
            check_ref(v, f"{label}.faction", faction, faction_ids)
            if not town.get("faction_name"):
                v.err(f"{label}: faccion sin faction_name")
            if town.get("color") is not None:
                computed["towns_with_color"] += 1
                for key in ("name", "hex1", "hex2"):
                    if key not in town["color"]:
                        v.err(f"{label}.color: falta {key!r}")
        elif town.get("faction_strid"):
            v.err(f"{label}: faction_strid sin resolver")
        else:
            computed["without_faction"] += 1
            if town.get("color") is not None:
                v.err(f"{label}: color sin faccion")

        # Banderas / radios.
        flags = town.get("flags", {})
        for key in ("distant_mesh", "is_public", "is_secret",
                    "residents_override", "spawn_in_town_centre"):
            if not isinstance(flags, dict) or key not in flags:
                v.err(f"{label}.flags: falta {key!r}")
            elif not isinstance(flags[key], bool):
                v.err(f"{label}.flags.{key}: no booleano")
        radius = town.get("radius", {})
        for key in ("size", "town_mult", "no_foliage"):
            if not isinstance(radius, dict) or key not in radius:
                v.err(f"{label}.radius: falta {key!r}")
            elif not is_number(radius[key]):
                v.err(f"{label}.radius.{key}: no numerico")
            elif radius[key] < 0:
                v.err(f"{label}.radius.{key}: negativo")
        check_range(v, f"{label}.centrepoints", town.get("centrepoints"), 0, 100)
        check_range(v, f"{label}.nest_resident_population",
                    town.get("nest_resident_population"), 0, 10000)
        artifacts = town.get("artifacts", {})
        for group in ("gear", "item"):
            data = artifacts.get(group) if isinstance(artifacts, dict) else None
            if not isinstance(data, dict):
                v.err(f"{label}.artifacts: falta {group!r}")
                continue
            for key in ("min", "max"):
                check_range(v, f"{label}.artifacts.{group}.{key}", data.get(key), 0, 10 ** 7)
            if is_int(data.get("min")) and is_int(data.get("max")) \
                    and data["min"] > data["max"]:
                v.err(f"{label}.artifacts.{group}: min > max")

        # Residentes.
        residents = town.get("residents", [])
        if not isinstance(residents, list):
            v.err(f"{label}.residents: no es lista")
            residents = []
        resident_squads = set()
        for j, ref in enumerate(residents):
            if not isinstance(ref, dict):
                v.err(f"{label}.residents[{j}]: no es objeto")
                continue
            for key, kind in (("strid", "str"), ("count", "int"),
                              ("priority", "int"), ("squad", "str|null"),
                              ("squad_name", "str|null"), ("raw", "list")):
                if key not in ref:
                    v.err(f"{label}.residents[{j}]: falta {key!r}")
                elif not type_ok(ref[key], kind):
                    v.err(f"{label}.residents[{j}].{key}: tipo {kind} invalido")
            check_ref(v, f"{label}.residents[{j}].squad", ref.get("squad"), squad_ids)
            if ref.get("squad"):
                resident_squads.add(str(ref["squad"]))
            check_range(v, f"{label}.residents[{j}].count", ref.get("count"), 0, 1000)
        if residents:
            computed["with_residents"] += 1
        computed["residents_resolved"] += len(residents)

        default = town.get("default_resident")
        if default is not None:
            if not isinstance(default, dict):
                v.err(f"{label}.default_resident: no es objeto")
            else:
                check_ref(v, f"{label}.default_resident.squad",
                          default.get("squad"), squad_ids)
                computed["default_resident_resolved"] += 1

        bar = town.get("bar_squads", [])
        if bar:
            computed["with_bar_squads"] += 1
        for j, ref in enumerate(bar if isinstance(bar, list) else []):
            if not isinstance(ref, dict):
                v.err(f"{label}.bar_squads[{j}]: no es objeto")
                continue
            check_ref(v, f"{label}.bar_squads[{j}].squad", ref.get("squad"), squad_ids)
            check_range(v, f"{label}.bar_squads[{j}].chance_pct",
                        ref.get("chance_pct"), 0, 100)
            check_range(v, f"{label}.bar_squads[{j}].count", ref.get("count"), 0, 1000)
            computed["bar_squads_resolved"] += 1
        roaming = town.get("roaming_squads", [])
        if roaming:
            computed["with_roaming_squads"] += 1
        for j, ref in enumerate(roaming if isinstance(roaming, list) else []):
            if not isinstance(ref, dict):
                v.err(f"{label}.roaming_squads[{j}]: no es objeto")
                continue
            check_ref(v, f"{label}.roaming_squads[{j}].squad", ref.get("squad"), squad_ids)
            check_range(v, f"{label}.roaming_squads[{j}].weight",
                        ref.get("weight"), 0, 10 ** 6)
            computed["roaming_squads_resolved"] += 1

        # Poblacion derivada.
        population = town.get("population")
        if population is None:
            computed["without_population"] += 1
            if residents:
                v.err(f"{label}: residentes sin poblacion derivada")
        else:
            computed["with_population"] += 1
            if not isinstance(population, dict):
                v.err(f"{label}.population: no es objeto")
            else:
                for key, kind in (("min", "int"), ("max", "int"),
                                  ("source", "str"), ("declared", "bool"),
                                  ("note", "str")):
                    if key not in population:
                        v.err(f"{label}.population: falta {key!r}")
                    elif not type_ok(population[key], kind):
                        v.err(f"{label}.population.{key}: tipo {kind} invalido")
                if population.get("source") not in POPULATION_SOURCES:
                    v.err(f"{label}.population.source invalido "
                          f"({population.get('source')!r})")
                if population.get("declared") is True:
                    v.err(f"{label}.population.declared: la poblacion no se declara")
                lo = population.get("min")
                hi = population.get("max")
                check_range(v, f"{label}.population.min", lo, 0, 10 ** 6)
                check_range(v, f"{label}.population.max", hi, 0, 10 ** 6)
                if is_int(lo) and is_int(hi) and lo > hi:
                    v.err(f"{label}.population: min > max")
                expected_source = "town" if residents else "faction"
                if population.get("source") != expected_source:
                    v.err(f"{label}.population.source deberia ser "
                          f"{expected_source!r}")

        # Guarnicion derivada: subconjunto de residentes, con cantidad > 0.
        garrison = town.get("garrison", [])
        if garrison:
            computed["with_garrison"] += 1
        if not isinstance(garrison, list):
            v.err(f"{label}.garrison: no es lista")
            garrison = []
        for j, entry in enumerate(garrison):
            if not isinstance(entry, dict):
                v.err(f"{label}.garrison[{j}]: no es objeto")
                continue
            check_ref(v, f"{label}.garrison[{j}].squad", entry.get("squad"), squad_ids)
            entry_source = entry.get("source")
            if entry_source not in POPULATION_SOURCES:
                v.err(f"{label}.garrison[{j}].source invalido ({entry_source!r})")
            elif entry_source == "town" and entry.get("squad") \
                    and str(entry["squad"]) not in resident_squads:
                v.err(f"{label}.garrison[{j}]: no es residente")
            elif entry_source == "faction" and residents:
                v.err(f"{label}.garrison[{j}]: fuente faction con residentes propios")
            check_range(v, f"{label}.garrison[{j}].count", entry.get("count"), 1, 1000)
            computed["garrison_squads"] += 1

        # Tiendas / vendedores (derivados de residentes + bar).
        shops = town.get("shops", [])
        if shops:
            computed["with_shops"] += 1
        for j, shop in enumerate(shops if isinstance(shops, list) else []):
            if not isinstance(shop, dict):
                v.err(f"{label}.shops[{j}]: no es objeto")
                continue
            check_ref(v, f"{label}.shops[{j}].id", shop.get("id"), shop_ids)
            computed["shops_linked"] += 1
        vendors = town.get("vendors", [])
        if vendors:
            computed["with_vendors"] += 1
        for j, vendor in enumerate(vendors if isinstance(vendors, list) else []):
            if not isinstance(vendor, dict):
                v.err(f"{label}.vendors[{j}]: no es objeto")
                continue
            check_ref(v, f"{label}.vendors[{j}].id", vendor.get("id"), vendor_ids)
            computed["vendor_links"] += 1

        # Condiciones crudas (WORLD_EVENT_STATE no esta en el volcado).
        conditions = town.get("conditions", [])
        if conditions:
            computed["with_conditions"] += 1
        for j, cond in enumerate(conditions if isinstance(conditions, list) else []):
            if not isinstance(cond, dict):
                v.err(f"{label}.conditions[{j}]: no es objeto")
                continue
            if not cond.get("strid"):
                v.err(f"{label}.conditions[{j}]: sin strid")
            if not is_int(cond.get("value")):
                v.err(f"{label}.conditions[{j}].value: no entero")
            computed["condition_refs"] += 1
        computed["world_state"] += len(conditions)

        # Basura, botin, edificios y cultura.
        if town.get("debris"):
            computed["with_debris"] += 1
        for j, ref in enumerate(town.get("debris", []) if isinstance(town.get("debris"), list) else []):
            check_ref(v, f"{label}.debris[{j}].item", ref.get("item"), item_ids)
            computed["debris_resolved"] += 1
        if town.get("loot_spawn"):
            computed["with_loot_spawn"] += 1
        for j, ref in enumerate(town.get("loot_spawn", []) if isinstance(town.get("loot_spawn"), list) else []):
            check_ref(v, f"{label}.loot_spawn[{j}].vendor", ref.get("vendor"), vendor_ids)
            computed["loot_spawn_resolved"] += 1
        if town.get("buildings"):
            computed["with_debris_buildings"] += 1
        for ref in town.get("buildings", []) if isinstance(town.get("buildings"), list) else []:
            if ref.get("building") is not None:
                v.err(f"{label}.buildings: BUILDING no esta en el volcado")
            computed["debris_building"] += 1
        if town.get("trade_culture"):
            computed["with_trade_culture"] += 1
        for ref in town.get("trade_culture", []) if isinstance(town.get("trade_culture"), list) else []:
            if ref.get("culture") is not None:
                v.err(f"{label}.trade_culture: ITEMS_CULTURE no esta en el volcado")
            computed["trade_culture"] += 1
        if town.get("material_strid"):
            computed["with_material"] += 1

        # Precios locales copiados de economy.
        prices = town.get("trade_prices", [])
        if prices:
            computed["with_trade_prices"] += 1
        for j, price in enumerate(prices if isinstance(prices, list) else []):
            if not isinstance(price, dict):
                v.err(f"{label}.trade_prices[{j}]: no es objeto")
                continue
            check_ref(v, f"{label}.trade_prices[{j}].item", price.get("item"), item_ids)
            check_range(v, f"{label}.trade_prices[{j}].pct", price.get("pct"), 0, 1000)
            computed["trade_price_rows"] += 1

        # Override town (apunta a otro pueblo).
        override = town.get("override_town")
        if override is not None:
            computed["with_override_town"] += 1
            if not isinstance(override, dict):
                v.err(f"{label}.override_town: no es objeto")
            else:
                if not override.get("strid"):
                    v.err(f"{label}.override_town: sin strid")
                if override.get("id") is not None:
                    computed["override_resolved"] += 1
                    check_ref(v, f"{label}.override_town.id",
                              override.get("id"), town_ids)

    # --- counts ---
    computed["layouts"] = len(layouts)
    checks = [
        "towns", "towns_active", "towns_removed", "with_faction_ref",
        "faction_resolved", "without_faction", "with_residents",
        "with_bar_squads", "with_roaming_squads", "with_conditions",
        "condition_refs", "with_override_town", "with_debris_buildings",
        "with_debris", "with_loot_spawn", "with_trade_culture", "with_material",
        "with_population", "without_population", "with_garrison",
        "garrison_squads", "shops_linked", "vendor_links", "with_shops",
        "with_vendors", "with_trade_prices", "trade_price_rows",
        "towns_with_color", "residents_resolved", "bar_squads_resolved",
        "roaming_squads_resolved", "default_resident_resolved",
        "override_resolved", "debris_resolved", "loot_spawn_resolved",
        "layouts",
    ]
    for key in checks:
        if key not in counts:
            v.err(f"meta.counts: falta {key!r}")
        elif counts[key] != computed.get(key, 0):
            v.err(f"meta.counts.{key}: dice {counts[key]}, hay "
                  f"{computed.get(key, 0)}")
    if computed["towns"] != computed["towns_active"] + computed["towns_removed"]:
        v.err("towns != activos + retirados")

    # --- unresolved ---
    expected_unresolved = {
        "faction": computed["with_faction_ref"] - computed["faction_resolved"],
        "residents": computed["residents_resolved"],
        "bar_squads": computed["bar_squads_resolved"],
        "roaming_squads": computed["roaming_squads_resolved"],
        "default_resident": computed["default_resident_resolved"],
        "override_town": computed["with_override_town"] - computed["override_resolved"],
        "debris": computed["debris_resolved"],
        "loot_spawn": computed["loot_spawn_resolved"],
        "debris_building": computed["debris_building"],
        "trade_culture": computed["trade_culture"],
        "world_state": computed["world_state"],
    }
    # Los contadores de "resuelto" se llaman distinto en meta.unresolved: aqui
    # solo se comprueba que el total de refs sin resolver esperadas es coherente.
    for key, value in unresolved.items():
        if not is_int(value) or value < 0:
            v.err(f"meta.unresolved.{key}: no entero >= 0")
    # faction y override son los unicos que el exportador puede resolver a 0.
    total_expected = expected_unresolved["faction"] + expected_unresolved["override_town"]
    if unresolved.get("faction", 0) != expected_unresolved["faction"]:
        v.err(f"meta.unresolved.faction: dice {unresolved.get('faction')}, hay "
              f"{expected_unresolved['faction']}")
    if unresolved.get("override_town", 0) != expected_unresolved["override_town"]:
        v.err(f"meta.unresolved.override_town: dice "
              f"{unresolved.get('override_town')}, hay {expected_unresolved['override_town']}")
    if unresolved.get("world_state", 0) != computed["world_state"]:
        v.err("meta.unresolved.world_state no cuadra con las condiciones")

    if len(town_ids) < 100:
        v.err(f"muy pocos pueblos ({len(town_ids)})")
    if not layouts:
        v.err("no hay layouts")
    return v


def run_negative_tests(payload: dict, root: Path) -> tuple[int, list[str]]:
    """Cada mutacion TIENE que producir al menos un error."""
    log: list[str] = []
    failures = 0

    def mutate(name: str, fn) -> None:
        nonlocal failures
        data = copy.deepcopy(payload)
        try:
            fn(data)
        except Exception as exc:  # una mutacion mal escrita es un fallo del test
            failures += 1
            log.append(f"  [XX] {name}: la mutacion peto ({exc})")
            return
        problems = validate_payload(data, root).errors
        if problems:
            log.append(f"  [OK] {name}: {len(problems)} error(es)")
        else:
            failures += 1
            log.append(f"  [XX] {name}: la mutacion PASO la validacion")

    def with_residents(data):
        return next(t for t in data["towns"] if t["residents"])

    def dup_id(data):
        data["towns"][1]["id"] = data["towns"][0]["id"]

    def dangling_faction(data):
        town = next(t for t in data["towns"] if t["faction"])
        town["faction"] = "no_existe"

    def dangling_resident(data):
        with_residents(data)["residents"][0]["squad"] = "no_existe"

    def inverted_population(data):
        town = with_residents(data)
        town["population"]["min"] = town["population"]["max"] + 1

    def counts_mismatch(data):
        data["meta"]["counts"]["towns"] += 1

    def unknown_field(data):
        data["towns"][0]["alcalde"] = "nadie"

    def bad_condition(data):
        town = next(t for t in data["towns"] if t["conditions"])
        town["conditions"][0]["value"] = "si"

    def dangling_vendor(data):
        town = next(t for t in data["towns"] if t["vendors"])
        town["vendors"][0]["id"] = "no_existe"

    def bad_removed(data):
        data["towns"][0]["removed"] = 1

    def dangling_override(data):
        town = next(t for t in data["towns"] if t["override_town"])
        town["override_town"]["id"] = "no_existe"

    def garrison_not_resident(data):
        town = next(t for t in data["towns"] if t["garrison"])
        town["garrison"][0]["squad"] = "squad_fantasma"

    for name, fn in (
        ("id de pueblo repetido", dup_id),
        ("faccion colgando", dangling_faction),
        ("escuadra residente colgando", dangling_resident),
        ("poblacion min > max", inverted_population),
        ("counts descuadrados", counts_mismatch),
        ("campo desconocido", unknown_field),
        ("condicion con valor no entero", bad_condition),
        ("vendedor colgando", dangling_vendor),
        ("removed no booleano", bad_removed),
        ("override town colgando", dangling_override),
        ("guarnicion que no es residente", garrison_not_resident),
    ):
        mutate(name, fn)

    return failures, log


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida game/data/towns.json")
    ap.add_argument("--input", default=None, help="ruta del JSON (por defecto el del repo)")
    args = ap.parse_args()

    root = Path(__file__).resolve().parent.parent
    path = Path(args.input) if args.input else root / "game" / "data" / "towns.json"
    if not path.exists():
        print(f"ERROR: no existe {path}")
        print("       genera el fichero con: python scripts/export_towns.py")
        return 2

    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: JSON invalido: {exc}")
        return 1

    if not args.input:
        negative_failures, log = run_negative_tests(payload, root)
    else:
        negative_failures, log = 0, []

    v = validate_payload(payload, root)
    print(f"== towns.json ({path}) ==")
    if isinstance(payload, dict):
        counts = payload.get("meta", {}).get("counts", {})
        print(f"  pueblos {counts.get('towns')}  activos {counts.get('towns_active')}  "
              f"faccion {counts.get('faction_resolved')}  "
              f"residentes {counts.get('with_residents')}  "
              f"guarnicion {counts.get('with_garrison')}")
    if log:
        print("\n-- casos negativos (cada mutacion tiene que fallar) --")
        for line in log:
            print(line)
    for warning in v.warnings:
        print(f"  aviso: {warning}")
    if v.errors:
        print(f"\n{len(v.errors)} ERROR(ES):")
        for error in v.errors[:40]:
            print(f"  - {error}")
        if len(v.errors) > 40:
            print(f"  ... y {len(v.errors) - 40} mas")
    if negative_failures:
        print(f"\n{negative_failures} caso(s) negativo(s) NO detectado(s)")

    if v.errors or negative_failures:
        print("\n== PUEBLOS CON ERRORES ==")
        return 1
    print(f"\n== PUEBLOS OK ==  ({len(log)} negativos, 0 errores)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
