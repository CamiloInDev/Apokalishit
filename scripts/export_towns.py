#!/usr/bin/env python3
"""export_towns.py - pueblos (TOWN) -> game/data/towns.json (M3, carril AG).

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    type_13.csv    typecode 13 = TOWN                        (39 en base)
    type_63.csv    typecode 63 = layouts de edificio         (3 en base)
    type_86.csv    typecode 86 = NEST_ITEM (basura de nido)  (13 en base)
    mods/*/  los mismos ficheros (rebirth, Newwworld, Dialogue)

NO se leen de aqui los tipos que ya exportan otros carriles; se reutilizan sus
ids para no duplicarlos:

    game/data/factions.json   strid -> id, nombre y color de faccion
    game/data/squads.json     strid -> id y tamano de la plantilla de escuadra
    game/data/economy.json    strid -> item / vendor list / tienda (SQUAD_TEMPLATE)

Los `.mod` guardan solo los campos cambiados: la fusion es CAMPO A CAMPO por
`strid`, en el orden de `MOD_ORDER`; una celda vacia significa "sin cambio" (no
cero) y gana el ultimo fichero que define el campo.

Las referencias del volcado son `strid|v0|v1|v2` (el exportador de
`records.jsonl` escribe siempre 3 enteros). Se resuelven a ids cuando el destino
esta en algun JSON del repo; el crudo se conserva y lo que no resuelve queda
`null` y se cuenta en `meta.counts.unresolved_*`.

QUE NO HAY EN EL VOLCADO (se documenta, no se inventa):

  * posiciones / coordenadas de pueblo: TOWN no tiene campo de posicion y el
    volcado no trae el mapa. `NEW_GAME_STARTOFF` solo tiene el arranque del
    jugador.
  * `WORLD_EVENT_STATE`: el esquema declara el tipo, ningun fichero lo trae.
    Las condiciones (`ref.world state`) se guardan crudas y no se evaluan.
  * `BUILDING` / `MATERIAL_SPEC` / `ITEMS_CULTURE`: no estan en el volcado, asi
    que `ref.debris building`, `ref.material` y `ref.trade culture` quedan con
    el strid crudo.
  * Poblacion declarada: TOWN no tiene campo de poblacion. Se deriva de
    `ref.residents` (numero x tamano de la plantilla de escuadra).

Sin dependencias: solo la libreria estandar.

Uso:

    python scripts/export_towns.py
"""
from __future__ import annotations

import csv
import json
import unicodedata
from collections import Counter, OrderedDict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DUMPS = ROOT / "re" / "kenshi" / "dumps"
OUT_PATH = ROOT / "game" / "data" / "towns.json"

ROUND = 3

MOD_ORDER = [
    ("rebirth.mod", "rebirth"),
    ("Newwworld.mod", "Newwworld"),
    ("Dialogue.mod", "Dialogue"),
]
BASE_SOURCE = "gamedata.base"

TOWN_FILE = "type_13.csv"
LAYOUT_FILE = "type_63.csv"
NEST_FILE = "type_86.csv"

# typecode real de cada fichero (se comprueba al leer: si no cuadra, se aborta).
TYPECODES = {
    TOWN_FILE: 13,
    LAYOUT_FILE: 63,
    NEST_FILE: 86,
}

META_COLUMNS = ("name", "strid", "typecode")


# --- Utilidades --------------------------------------------------------------
def slug(text: str) -> str:
    """'Kral's Chosen' -> 'kral_s_chosen' (ASCII, estable)."""
    norm = unicodedata.normalize("NFKD", text)
    norm = "".join(c for c in norm if not unicodedata.combining(c))
    out = []
    for c in norm.lower():
        out.append(c if c.isalnum() and c.isascii() else "_")
    return "_".join(p for p in "".join(out).split("_") if p)


def read_csv(path: Path, expected_tc: int | None) -> list[dict]:
    with path.open(encoding="utf-8", errors="replace", newline="") as fh:
        rows = list(csv.DictReader(fh))
    if expected_tc is not None and rows:
        seen = {row.get("typecode") for row in rows}
        if seen != {str(expected_tc)}:
            raise SystemExit(
                f"ERROR: {path} deberia ser typecode {expected_tc}, trae {sorted(seen)}")
    return rows


def source_files(filename: str) -> list[tuple[str, Path]]:
    entries = [(BASE_SOURCE, DUMPS / filename)]
    for label, folder in MOD_ORDER:
        entries.append((label, DUMPS / "mods" / folder / filename))
    return entries


def strid_key(strid: str) -> tuple[int, str]:
    head = strid.split("-", 1)[0]
    try:
        return (int(head), strid)
    except ValueError:
        return (10 ** 9, strid)


def merge_sources(filename: str, warnings: list[str]) -> tuple[OrderedDict, dict]:
    """Fusiona registros por `strid`, campo a campo. Igual que el resto de carriles."""
    merged: OrderedDict = OrderedDict()
    records_by_source: Counter = Counter()
    overwrites = 0
    touched: set[str] = set()
    for source, path in source_files(filename):
        if not path.exists():
            if source == BASE_SOURCE:
                warnings.append(f"falta {path} (se omite)")
            continue
        rows = read_csv(path, TYPECODES.get(filename))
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
        values: list[int | None] = []
        for piece in parts[1:]:
            piece = piece.strip()
            try:
                values.append(int(float(piece)))
            except ValueError:
                values.append(None)
        out.append((strid, values))
    return out


def as_bool(raw: str | None) -> bool:
    return (raw or "0") == "1"


def as_int(raw: str | None, default: int = 0) -> int:
    if raw is None or raw.strip() == "":
        return default
    try:
        return int(float(raw))
    except ValueError:
        return default


def as_float(raw: str | None, default: float = 0.0) -> float:
    if raw is None or raw.strip() == "":
        return default
    try:
        return round(float(raw), ROUND)
    except ValueError:
        return default


def val(values: list[int | None], index: int, default: int = 0) -> int:
    if index < len(values) and values[index] is not None:
        return int(values[index])
    return default


def load_json(path: Path) -> dict:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        return {}


def by_strid(entries, key="strid") -> dict:
    out = {}
    for entry in entries:
        if isinstance(entry, dict) and entry.get(key):
            out[str(entry[key])] = entry
    return out


def assign_ids(entries: list[dict], prefix: str, warnings: list[str]) -> None:
    used: set[str] = set()
    suffixed = []
    for entry in entries:
        base = slug(entry["name"]) or f"{prefix}_{slug(entry['strid'])}"
        candidate = base
        n = 1
        while candidate in used:
            n += 1
            candidate = f"{base}_{n}"
        if n > 1:
            suffixed.append(candidate)
        used.add(candidate)
        entry["id"] = candidate
    if suffixed:
        warnings.append(
            f"{prefix}: {len(suffixed)} nombres repetidos llevan sufijo (_2, _3...): "
            + ", ".join(suffixed[:5]) + ("..." if len(suffixed) > 5 else ""))


def with_id_first(entry: dict) -> dict:
    ordered = {}
    for key in ("id", "name", "strid", "source", "sources", "removed"):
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


# --- Construccion ------------------------------------------------------------
def build_layouts(merged: OrderedDict, buildings: dict[str, str]) -> tuple[list[dict], dict]:
    layouts = []
    unresolved = 0
    for strid, rec in merged.items():
        f = rec["fields"]
        building_raw = f.get("ref.building", "")
        items = parse_refs(building_raw)
        building_strid = items[0][0] if items else None
        layouts.append({
            "id": "",
            "name": rec["name"],
            "strid": strid,
            "source": rec["sources"][0],
            "sources": list(rec["sources"]),
            "layout_exterior": f.get("string.layout exterior") or None,
            "layout_interior": f.get("string.layout interior") or None,
            "building_strid": building_strid,
            "building_id": buildings.get(building_strid) if building_strid else None,
            "building_resolved": bool(building_strid and building_strid in buildings),
        })
        if building_strid and building_strid not in buildings:
            unresolved += 1
    layouts.sort(key=lambda item: (item["name"].lower(), strid_key(item["strid"])))
    assign_ids(layouts, "layout", [])
    return [with_id_first(item) for item in layouts], {"layouts": len(layouts),
                                                       "unresolved_building": unresolved}


def build_towns(merged: OrderedDict, warnings: list[str]) -> tuple[list[dict], dict]:
    counts: Counter = Counter()
    towns: list[dict] = []

    for strid, rec in merged.items():
        f = rec["fields"]
        removed = as_bool(f.get("bool.REMOVED"))
        town = {
            "id": "",
            "name": rec["name"],
            "strid": strid,
            "source": rec["sources"][0],
            "sources": list(rec["sources"]),
            "removed": removed,
            "type": as_int(f.get("long.type")),
            "faction": None,
            "faction_strid": None,
            "faction_name": None,
            "color": None,
            "flags": {
                "distant_mesh": as_bool(f.get("bool.distant mesh")),
                "is_public": as_bool(f.get("bool.is public")),
                "is_secret": as_bool(f.get("bool.is secret")),
                "residents_override": as_bool(f.get("bool.residents override")),
                "spawn_in_town_centre": as_bool(f.get("bool.spawn in town centre")),
            },
            "radius": {
                "size": as_float(f.get("float.size radius")),
                "town_mult": as_float(f.get("float.town radius mult"), 1.0),
                "no_foliage": as_float(f.get("float.no-foliage range")),
            },
            "centrepoints": as_int(f.get("long.num centrepoints")),
            "nest_resident_population": as_int(f.get("long.nest resident population")),
            "artifacts": {
                "gear": {
                    "min": as_int(f.get("long.gear artifacts min value")),
                    "max": as_int(f.get("long.gear artifacts max value")),
                },
                "item": {
                    "min": as_int(f.get("long.item artifacts min value")),
                    "max": as_int(f.get("long.item artifacts max value")),
                },
            },
            "unexplored_name": f.get("string.unexplored name") or None,
            "residents": [],
            "default_resident": None,
            "bar_squads": [],
            "roaming_squads": [],
            "population": None,
            "garrison": [],
            "shops": [],
            "vendors": [],
            "conditions": [],
            "buildings": [],
            "debris": [],
            "loot_spawn": [],
            "trade_prices": [],
            "trade_culture": [],
            "material_strid": None,
            "override_town": None,
        }

        # Ref de faccion (la primera; el volcado no usa mas).
        faction_refs = parse_refs(f.get("ref.faction"))
        if faction_refs:
            town["faction_strid"] = faction_refs[0][0]
        if f.get("ref.world state"):
            for cond_strid, values in parse_refs(f["ref.world state"]):
                town["conditions"].append({
                    "strid": cond_strid,
                    "value": val(values, 0),
                    "raw": values[:3],
                })

        # Residents: val0 = numero, val1 = prioridad (esquema local de TOWN).
        for ref_strid, values in parse_refs(f.get("ref.residents")):
            town["residents"].append({
                "strid": ref_strid,
                "count": val(values, 0),
                "priority": val(values, 1),
                "raw": values[:3],
            })
        default_refs = parse_refs(f.get("ref.default resident"))
        if default_refs:
            ref_strid, values = default_refs[0]
            town["default_resident"] = {
                "strid": ref_strid,
                "count": val(values, 0),
                "raw": values[:3],
            }
        # Bar squads: val0 = numero, val1 = % de probabilidad.
        for ref_strid, values in parse_refs(f.get("ref.bar squads")):
            town["bar_squads"].append({
                "strid": ref_strid,
                "count": val(values, 0),
                "chance_pct": val(values, 1),
                "raw": values[:3],
            })
        # Roaming: val0 = peso/poblacion ligada (esquema: un solo valor).
        for ref_strid, values in parse_refs(f.get("ref.roaming squads")):
            town["roaming_squads"].append({
                "strid": ref_strid,
                "weight": val(values, 0),
                "raw": values[:3],
            })

        # Botin, basura, edificios y cultura (crudos: los tipos no estan).
        for ref_strid, values in parse_refs(f.get("ref.loot spawn")):
            town["loot_spawn"].append({
                "strid": ref_strid,
                "min": val(values, 0),
                "max": val(values, 1),
                "raw": values[:3],
            })
        for ref_strid, values in parse_refs(f.get("ref.debris")):
            town["debris"].append({
                "strid": ref_strid,
                "min": val(values, 0),
                "max": val(values, 1),
                "scale_pct": val(values, 2),
                "raw": values[:3],
            })
        for ref_strid, values in parse_refs(f.get("ref.debris building")):
            town["buildings"].append({
                "strid": ref_strid,
                "count": val(values, 0),
                "cluster_min": val(values, 1),
                "cluster_max": val(values, 2),
                "raw": values[:3],
            })
        material_refs = parse_refs(f.get("ref.material"))
        if material_refs:
            town["material_strid"] = material_refs[0][0]
        for ref_strid, values in parse_refs(f.get("ref.trade culture")):
            town["trade_culture"].append({"strid": ref_strid, "raw": values[:3]})
        # Precios locales ya resueltos por el carril de economia: se copian por
        # strid (misma fila y mismo merge), no se vuelven a interpretar.
        override_refs = parse_refs(f.get("ref.override town"))
        if override_refs:
            town["override_town"] = {"strid": override_refs[0][0], "id": None}

        towns.append(town)
        counts["towns"] += 1
        if removed:
            counts["towns_removed"] += 1
        else:
            counts["towns_active"] += 1
        if town["faction_strid"]:
            counts["with_faction_ref"] += 1
        if town["residents"]:
            counts["with_residents"] += 1
        if town["bar_squads"]:
            counts["with_bar_squads"] += 1
        if town["roaming_squads"]:
            counts["with_roaming_squads"] += 1
        if town["conditions"]:
            counts["with_conditions"] += 1
            counts["condition_refs"] += len(town["conditions"])
        if town["override_town"]:
            counts["with_override_town"] += 1
        if town["buildings"]:
            counts["with_debris_buildings"] += 1
        if town["debris"]:
            counts["with_debris"] += 1
        if town["loot_spawn"]:
            counts["with_loot_spawn"] += 1
        if town["trade_culture"]:
            counts["with_trade_culture"] += 1
        if town["material_strid"]:
            counts["with_material"] += 1

    towns.sort(key=lambda t: (t["name"].lower(), strid_key(t["strid"])))
    assign_ids(towns, "town", warnings)
    return towns, dict(counts)


def enrich(towns: list[dict], factions: dict, squads: dict, economy: dict,
           counts: Counter) -> list[dict]:
    """Resuelve refs contra los JSON de otros carriles. No inventa datos."""
    town_by_strid = {t["strid"]: t for t in towns}
    item_by_strid = by_strid(economy.get("items", []))
    vendor_by_strid = by_strid(economy.get("vendors", []))
    shop_by_strid = by_strid(economy.get("shops", []))
    trade_by_strid = {t["strid"]: t for t in economy.get("town_trade_prices", [])
                      if isinstance(t, dict) and t.get("strid")}

    for town in towns:
        faction_strid = town["faction_strid"]
        faction = factions.get(faction_strid) if faction_strid else None
        if faction:
            town["faction"] = faction["id"]
            town["faction_name"] = faction["name"]
            town["color"] = faction.get("color")
            counts["faction_resolved"] += 1
        elif faction_strid:
            counts["unresolved_faction"] += 1
        else:
            counts["without_faction"] += 1

        # Residentes: id + nombre + tamano declarado.
        for role_list in ("residents", "bar_squads", "roaming_squads"):
            for ref in town[role_list]:
                squad = squads.get(ref["strid"])
                ref["squad"] = squad["id"] if squad else None
                ref["squad_name"] = squad["name"] if squad else None
                if squad:
                    counts[f"{role_list}_resolved"] += 1
                else:
                    counts[f"unresolved_{role_list}"] += 1
        if town["default_resident"]:
            ref = town["default_resident"]
            squad = squads.get(ref["strid"])
            ref["squad"] = squad["id"] if squad else None
            ref["squad_name"] = squad["name"] if squad else None
            if squad:
                counts["default_resident_resolved"] += 1
            else:
                counts["unresolved_default_resident"] += 1

        # Poblacion derivada: residentes x tamano de plantilla. Si el pueblo no
        # declara residentes, el esquema dice que se usan los de la FACCIÓN.
        population, source = _population(town, squads, faction)
        town["population"] = population
        if population:
            counts["with_population"] += 1
            counts[f"population_source_{source}"] += 1
        else:
            counts["without_population"] += 1

        # Guarnicion derivada: residentes con composicion, no tenderos y con
        # cantidad > 0 (el 0 del esquema significa "residente de relleno").
        garrison = _garrison(town, squads, faction, shop_by_strid)
        town["garrison"] = garrison
        counts["garrison_squads"] += len(garrison)
        if garrison:
            counts["with_garrison"] += 1

        # Tiendas y vendedores: residentes/bar que son SQUAD_TEMPLATE de tienda.
        seen_shops = set()
        seen_vendors = set()
        for role_list in ("residents", "bar_squads"):
            for ref in town[role_list]:
                shop = shop_by_strid.get(ref["strid"])
                if not shop or shop["id"] in seen_shops:
                    continue
                seen_shops.add(shop["id"])
                town["shops"].append({
                    "id": shop["id"],
                    "name": shop["name"],
                    "is_trader": bool(shop.get("is_trader", False)),
                    "vendors": list(shop.get("vendors", [])),
                })
                for vendor_id in shop.get("vendors", []):
                    key = (vendor_id, shop["id"])
                    if key in seen_vendors:
                        continue
                    seen_vendors.add(key)
                    vendor = economy.get("vendors", [])
                    vendor_entry = next(
                        (v for v in vendor if v.get("id") == vendor_id), None)
                    town["vendors"].append({
                        "id": vendor_id,
                        "name": vendor_entry["name"] if vendor_entry else None,
                        "shop": shop["id"],
                    })
        counts["shops_linked"] += len(town["shops"])
        counts["vendor_links"] += len(town["vendors"])
        if town["shops"]:
            counts["with_shops"] += 1
        if town["vendors"]:
            counts["with_vendors"] += 1

        # Botin de nido y basura -> ids de economy (kind nest) cuando existen.
        for ref in town["debris"]:
            item = item_by_strid.get(ref["strid"])
            ref["item"] = item["id"] if item else None
            ref["item_name"] = item["name"] if item else None
            if item:
                counts["debris_resolved"] += 1
            else:
                counts["unresolved_debris"] += 1
        for ref in town["loot_spawn"]:
            vendor = vendor_by_strid.get(ref["strid"])
            ref["vendor"] = vendor["id"] if vendor else None
            ref["vendor_name"] = vendor["name"] if vendor else None
            if vendor:
                counts["loot_spawn_resolved"] += 1
            else:
                counts["unresolved_loot_spawn"] += 1
        for ref in town["buildings"]:
            ref["building"] = None  # BUILDING no esta en el volcado
            counts["unresolved_buildings"] += len(town["buildings"])
        for ref in town["trade_culture"]:
            ref["culture"] = None  # ITEMS_CULTURE no esta en el volcado
            counts["unresolved_trade_culture"] += len(town["trade_culture"])

        # Precios locales ya resueltos por economia.
        trade = trade_by_strid.get(town["strid"])
        if trade:
            town["trade_prices"] = [
                {"item": price.get("item"), "pct": price.get("pct")}
                for price in trade.get("trade_prices", [])
                if isinstance(price, dict)
            ]
            counts["with_trade_prices"] += 1
            counts["trade_price_rows"] += len(town["trade_prices"])

        # Override town (se resuelve despues de tener todos los ids).
        override = town["override_town"]
        if override:
            target = town_by_strid.get(override["strid"])
            override["id"] = target["id"] if target else None
            if target:
                counts["override_resolved"] += 1
            else:
                counts["unresolved_override"] += 1

    return towns


def _population(town: dict, squads: dict, faction: dict) -> tuple[dict | None, str]:
    """Rango de poblacion derivado de residentes x tamano de plantilla."""
    refs = town["residents"]
    source = "town"
    if not refs and faction:
        refs = faction.get("squads", {}).get("residents", []) or []
        source = "faction"
    if not refs:
        return None, "none"
    low = 0
    high = 0
    used = 0
    for ref in refs:
        squad = squads.get(str(ref.get("strid") or ""))
        if not squad:
            continue
        count = int(ref.get("count", 0))
        if count <= 0:
            continue
        size = squad.get("size", {})
        low += count * int(size.get("min", 0))
        high += count * int(size.get("max", 0))
        used += 1
    if used == 0:
        return None, "none"
    return {
        "min": low,
        "max": high,
        "source": source,
        "declared": False,
        "note": "derivado: suma de count x size de ref.residents",
    }, source


def _garrison(town: dict, squads: dict, faction: dict,
              shops: dict) -> list[dict]:
    """Residentes con composicion, no tenderos y con cantidad > 0 (derivado)."""
    refs = town["residents"]
    source = "town"
    if not refs and faction:
        refs = faction.get("squads", {}).get("residents", []) or []
        source = "faction"
    out = []
    seen = set()
    for ref in refs:
        strid = str(ref.get("strid") or "")
        squad = squads.get(strid)
        if not squad or strid in shops:
            continue
        if bool(squad.get("composition_empty", False)):
            continue
        if bool(squad.get("flags", {}).get("is_trader", False)):
            continue
        count = int(ref.get("count", 0))
        if count <= 0 or squad["id"] in seen:
            continue
        seen.add(squad["id"])
        out.append({
            "squad": squad["id"],
            "name": squad["name"],
            "count": count,
            "source": source,
        })
    return out


# --- main --------------------------------------------------------------------
def main() -> int:
    warnings: list[str] = []

    factions_doc = load_json(ROOT / "game" / "data" / "factions.json")
    squads_doc = load_json(ROOT / "game" / "data" / "squads.json")
    economy_doc = load_json(ROOT / "game" / "data" / "economy.json")
    if not factions_doc:
        warnings.append("falta game/data/factions.json: faction queda null")
    if not squads_doc:
        warnings.append("falta game/data/squads.json: residents quedan null")
    if not economy_doc:
        warnings.append("falta game/data/economy.json: shops/vendors/items quedan null")
    factions = by_strid(factions_doc.get("factions", []))
    squads = by_strid(squads_doc.get("squads", []))

    town_merged, town_stats = merge_sources(TOWN_FILE, warnings)
    layout_merged, layout_stats = merge_sources(LAYOUT_FILE, warnings)
    nest_merged, nest_stats = merge_sources(NEST_FILE, warnings)
    # `type_86` no se usa para ids: economy ya exporta los items kind=nest.
    # Se lee para comprobar el typecode y contar registros, nada mas.

    towns, town_counts = build_towns(town_merged, warnings)
    counts: Counter = Counter(town_counts)
    enrich(towns, factions, squads, economy_doc, counts)

    # Nombres de layout -> edificio: BUILDING no esta en el volcado.
    buildings: dict[str, str] = {}
    layouts, layout_counts = build_layouts(layout_merged, buildings)

    counts["layouts"] = layout_counts["layouts"]
    counts["towns"] = len(towns)
    counts["towns_with_color"] = sum(1 for t in towns if t["color"])
    counts["towns_with_conditions"] = counts["with_conditions"]
    counts["condition_refs_total"] = counts["condition_refs"]

    unresolved = {
        "faction": counts.get("unresolved_faction", 0),
        "residents": counts.get("unresolved_residents", 0),
        "bar_squads": counts.get("unresolved_bar_squads", 0),
        "roaming_squads": counts.get("unresolved_roaming_squads", 0),
        "default_resident": counts.get("unresolved_default_resident", 0),
        "override_town": counts.get("unresolved_override", 0),
        "debris": counts.get("unresolved_debris", 0),
        "loot_spawn": counts.get("unresolved_loot_spawn", 0),
        "debris_building": counts.get("unresolved_buildings", 0),
        "trade_culture": counts.get("unresolved_trade_culture", 0),
        "world_state": counts.get("condition_refs", 0),
    }

    payload = {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_towns.py",
            "source": "re/kenshi/dumps (fuera de git) + game/data/factions.json, "
                      "squads.json, economy.json",
            "counts": dict(sorted(counts.items())),
            "merge": {
                "order": [BASE_SOURCE] + [label for label, _ in MOD_ORDER],
                "rules": "por strid, campo a campo; celda vacia = sin cambio; "
                         "gana el ultimo que define",
                "towns": town_stats,
                "layouts": layout_stats,
                "nest_items_read": nest_stats["records_read"],
            },
            "unresolved": unresolved,
            "derived_fields": [
                "population: suma de count x size de ref.residents (o de la "
                "faccion si el pueblo no declara residentes); TOWN no tiene "
                "campo de poblacion",
                "garrison: residentes con composicion y flags.is_trader=false",
                "color: ref.color de la FACTION (hipotesis de mapeo entero->hex "
                "del carril de facciones)",
                "shops/vendors: interseccion de residentes y bar squads con "
                "economy.shops (SQUAD_TEMPLATE.is_trader)",
                "faction/faction_name: ref.faction resuelta a factions.json",
                "residents/bar_squads/roaming_squads: refs resueltas a "
                "squads.json por strid",
                "trade_prices: copiados de economy.town_trade_prices por strid",
            ],
            "missing_fields": [
                "posiciones/coordenadas: TOWN no tiene campo y el volcado no "
                "trae el mapa",
                "WORLD_EVENT_STATE: 0 registros; ref.world state queda crudo",
                "BUILDING: ref.debris building sin resolver",
                "MATERIAL_SPEC: ref.material sin resolver",
                "ITEMS_CULTURE: ref.trade culture sin resolver",
                "poblacion declarada: no existe el campo (es derivada)",
                "layout por pueblo: TOWN no referencia type_63; solo hay 3 "
                "layouts globales",
            ],
            "notes": [
                "type_63 (3 filas: bar, police, civilian default) son plantillas "
                "de layout de edificio, no escuadras unicas.",
                "los mods marcan 2 pueblos con bool.REMOVED (Cannibal Village 2, "
                "Port South): se exportan con removed=true para no perder el dato.",
                "roaming squads usa un solo entero (peso/poblacion ligada); el "
                "volcado escribe siempre 3.",
            ],
            "warnings": warnings,
        },
        "layouts": layouts,
        "towns": [with_id_first(town) for town in towns],
    }

    write_json(OUT_PATH, payload)

    print(f"== towns.json ==")
    print(f"  pueblos      {len(towns):4d}  (activos {counts['towns_active']}, "
          f"retirados {counts['towns_removed']})")
    print(f"  con faccion  {counts.get('faction_resolved', 0):4d}")
    print(f"  con residentes {counts.get('with_residents', 0):3d}  "
          f"con poblacion {counts.get('with_population', 0):3d}")
    print(f"  tiendas      {counts.get('shops_linked', 0):4d}  "
          f"vendedores {counts.get('vendor_links', 0):4d}")
    print(f"  condiciones  {counts.get('condition_refs', 0):4d} en "
          f"{counts.get('with_conditions', 0)} pueblos")
    print(f"  layouts      {layout_counts['layouts']:4d}")
    if warnings:
        print(f"  avisos       {len(warnings)}")
        for warning in warnings[:5]:
            print(f"    - {warning}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
