#!/usr/bin/env python3
"""export_economy.py - economia M2 de Kenshi -> game/data/economy.json.

Fusiona **base + mods campo a campo** por `strid` (los `.mod` guardan solo los
campos cambiados: un campo vacio NO sobrescribe), igual que el resto de
exportadores (`scripts/export_weapon_grades.py`).

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    items.csv                    typecode 4  = ITEM                  (valor, peso, flags)
    type_46.csv                  typecode 46 = CONTAINER             (mochilas: valor)
    type_86.csv                  typecode 86 = NEST_ITEM             (huevos, basura de nido)
    type_49.csv                  typecode 49 = VENDOR_LIST           (que vende cada tendero)
    type_52.csv                  typecode 52 = SQUAD_TEMPLATE        (tienda: vendor money,
                                                                      buy mult, refresh)
    type_83.csv                  typecode 83 = ITEM_PLACEMENT_GROUP   (botin de contenedores)
    type_13.csv                  typecode 13 = TOWN                  (ref.trade prices)
    type_27.csv                  typecode 27 = CONSTANTS             (multiplicadores de precio)
    mods/<mod>/<mismo fichero>   idem, solo los campos que el mod cambia

Catalogo de equipo: se **leen** `game/data/weapons.json`,
`game/data/armors.json` y `game/data/weapon_grades.json` (ya fusionados por sus
exportadores) para reutilizar sus ids y su `value`; este script no los reescribe.

Que NO se exporta: `string.description`, rutas de malla/icono/textura, textos de
empresa ni `string.layout*`. El repo es publico.

Ver `docs/m2-economia.md` para el esquema, la formula y que esta medido.
"""
from __future__ import annotations

import csv
import json
import re
import unicodedata
from collections import Counter, OrderedDict, defaultdict
from pathlib import Path

SOURCES = ("base", "rebirth", "Newwworld", "Dialogue")

FILE_OF = {
    "items": "items.csv",           # typecode 4  (ITEM)
    "containers": "type_46.csv",    # typecode 46 (CONTAINER)
    "nest": "type_86.csv",          # typecode 86 (NEST_ITEM)
    "vendors": "type_49.csv",       # typecode 49 (VENDOR_LIST)
    "shops": "type_52.csv",         # typecode 52 (SQUAD_TEMPLATE)
    "loot_groups": "type_83.csv",   # typecode 83 (ITEM_PLACEMENT_GROUP)
    "towns": "type_13.csv",         # typecode 13 (TOWN)
    "constants": "type_27.csv",     # typecode 27 (CONSTANTS)
}

# Multiplicadores de precio de `type_27` que este export usa. Los demas campos
# de CONSTANTS viven en `game/data/constants.json` (carril de dano).
CONSTANT_FIELDS = {
    "float.global price mult": "global_price_mult",
    "float.trade price mult": "trade_price_mult",
    "float.trade profit margins": "trade_profit_margins",
    "float.food price mult": "food_price_mult",
    "float.clothing price mult": "clothing_price_mult",
    "float.armor price mult": "armor_price_mult",
    "float.sword price mult": "sword_price_mult",
    "float.robotics price mult": "robotics_price_mult",
    "float.crossbow price mult": "crossbow_price_mult",
    "float.blueprint price mult": "blueprint_price_mult",
    "float.loot price mult": "loot_price_mult",
    "float.loot price mult GEAR": "loot_price_mult_gear",
    "float.loot price mult player armour": "loot_price_mult_player_armour",
    "float.loot price mult player weapons": "loot_price_mult_player_weapons",
}

# `ItemFunction` del FCS no viene con nombres en el volcado: las etiquetas se
# deducen del contenido de los registros (ver `meta.derived_fields`).
FUNCTION_CATEGORY = {
    0: "material",
    1: "medicine",
    2: "splint",
    3: "food",
    7: "construction",
    8: "contraband",
    9: "tool",
    11: "blueprint",
    12: "robotics",
    13: "document",
    14: "money",
    15: "meat",
    16: "ammo",
    17: "body_part",
}

# `ref.*` de VENDOR_LIST -> kind de producto.
VENDOR_REF_KINDS = {
    "ref.items": "item",
    "ref.weapons": "weapon",
    "ref.clothing": "armour",
    "ref.armour blueprints": "armour_blueprint",
    "ref.containers": "container",
    "ref.blueprints": "research",
    "ref.weapon manufacturers": "manufacturer",
    "ref.maps": "map",
    "ref.crossbows": "crossbow",
    "ref.robotics": "robotics",
}

# Ref de ITEM_PLACEMENT_GROUP -> kind.
GROUP_REF_KINDS = {
    "ref.items": "item",
    "ref.weapons": "weapon",
    "ref.clothing": "armour",
    "ref.weapon manufacturers": "manufacturer",
}

# Rangos de valor para el botin por nivel. Se recalculan desde los datos y se
# escriben en `loot_tiers`; el juego los lee de ahi (no los fija a mano).
LOOT_TIERS = (("low", 250), ("mid", 1000))

ROUND = 3

SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")


# --- Utilidades -------------------------------------------------------------
def slug(text: str) -> str:
    """'Standard first aid kit' -> 'standard_first_aid_kit' (ASCII, estable)."""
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


def flag(row: dict, key: str) -> bool:
    return (row.get(key) or "").strip() in ("1", "True", "true")


def parse_refs(raw: str) -> list[tuple[str, list[int]]]:
    """'475-gamedata.base|100|100|0;...' -> [(strid, [100, 100, 0]), ...]"""
    refs = []
    for chunk in (raw or "").split(";"):
        chunk = chunk.strip()
        if not chunk:
            continue
        parts = chunk.split("|")
        strid = parts[0].strip()
        if not strid:
            continue
        vals = []
        for v in parts[1:]:
            try:
                vals.append(int(float(v)))
            except ValueError:
                vals.append(0)
        while len(vals) < 3:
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
    """Fusiona los CSV de `kind` por `strid`, campo a campo."""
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
    return recs, origin, patched, aliases, dict(rows)


def patched_sources(patched: dict, strid: str, origin: str) -> list[str]:
    out = []
    for src, _ in patched.get(strid, []):
        if src != origin and src not in out:
            out.append(src)
    return out


# --- Catalogo de equipo (JSON ya fusionado, solo lectura) -------------------
def load_catalog(root: Path, warnings: list[str]):
    weapons: list[dict] = []
    armours: list[dict] = []
    grades: dict[str, str] = {}

    wpath = root / "game" / "data" / "weapons.json"
    apath = root / "game" / "data" / "armors.json"
    gpath = root / "game" / "data" / "weapon_grades.json"

    if wpath.exists():
        data = json.loads(wpath.read_text(encoding="utf-8"))
        weapons = data.get("weapons", [])
    else:
        warnings.append("no existe weapons.json: faltan las armas del catalogo")

    if apath.exists():
        data = json.loads(apath.read_text(encoding="utf-8"))
        armours = data.get("armors", [])
    else:
        warnings.append("no existe armors.json: faltan las armaduras del catalogo")

    if gpath.exists():
        data = json.loads(gpath.read_text(encoding="utf-8"))
        for m in data.get("manufacturers", []):
            if "strid" in m and "id" in m:
                grades[m["strid"]] = m["id"]
    else:
        warnings.append("no existe weapon_grades.json: las refs de fabricante quedan sin resolver")

    return weapons, armours, grades


# --- Entradas ---------------------------------------------------------------
def item_entry(row: dict, kind: str, source: str, patched: list[str]) -> dict:
    function_raw = row.get("long.item function", "")
    function = integer(row, "long.item function", -1) if function_raw != "" else -1
    category = FUNCTION_CATEGORY.get(function, "misc")
    if kind == "container" and category == "misc":
        category = "container"
    if kind == "nest" and category == "misc":
        category = "nest"
    return {
        "name": (row.get("name") or "").strip(),
        "strid": (row.get("strid") or "").strip(),
        "kind": kind,
        "category": category,
        "function": function if function >= 0 else None,
        "base_value": integer(row, "long.value"),
        "weight_kg": num(row, "float.weight kg", 0.0),
        "slot": integer(row, "long.slot", -1),
        "stackable": integer(row, "long.stackable", 1),
        "trade_item": flag(row, "bool.trade item"),
        "food_crop": flag(row, "bool.food crop"),
        "artifact": flag(row, "bool.artifact"),
        "profitability": num(row, "float.profitability", 0.0),
        "charges": num(row, "float.charges", 0.0),
        "ingredients": [],
        "source": source,
        "patched_by": patched,
        "_raw_ingredients": parse_refs(row.get("ref.ingredients", "")),
    }


def armour_kind(value) -> str:
    """Normaliza el `kind` de armors.json ('armour' | 'clothing')."""
    text = str(value or "").strip()
    return text if text in ("armour", "clothing") else "armour"


def equipment_entry(entry: dict, kind: str) -> dict:
    category = "weapon" if kind == "weapon" else armour_kind(entry.get("kind", "armour"))
    return {
        "name": entry.get("name", ""),
        "strid": entry.get("strid", ""),
        "kind": kind,
        "category": category,
        "function": None,
        "base_value": integer(entry, "value"),
        "weight_kg": num(entry, "weight_kg", 0.0),
        "slot": None,
        "stackable": 1,
        # El FCS no trae `trade item` en WEAPON/ARMOUR/CONTAINER: se asume que
        # no son bienes de comercio (ver meta.derived_fields).
        "trade_item": False,
        "food_crop": False,
        "artifact": False,
        "profitability": 0.0,
        "charges": 0.0,
        "ingredients": [],
        "source": "weapons.json" if kind == "weapon" else "armors.json",
        "patched_by": [],
        "relative_price_mult": num(entry, "relative_price_mult", 1.0),
        "_raw_ingredients": [],
    }


def assign_ids(entries: list[dict], warnings: list[str]) -> dict[str, str]:
    """strid -> id unico (slug) en `entries`, en el orden recibido."""
    ids: dict[str, str] = {}
    taken: set[str] = set()
    for entry in entries:
        strid = entry["strid"]
        base = slug(entry["name"])
        if not base:
            base = "item"
        candidate = base
        n = 2
        while candidate in taken:
            candidate = f"{base}_{n}"
            n += 1
        if candidate != base:
            warnings.append(f"id repetido: {entry['name']!r} ({strid}) -> {candidate!r}")
        taken.add(candidate)
        ids[strid] = candidate
    return ids


def assign_list_ids(entries: list[dict], prefix: str, warnings: list[str]) -> None:
    """Asigna `id` unico (slug del nombre) dentro de una lista."""
    taken: set[str] = set()
    for i, entry in enumerate(entries):
        base = slug(entry.get("name", "")) or f"{prefix}_{i}"
        candidate = base
        n = 2
        while candidate in taken:
            candidate = f"{base}_{n}"
            n += 1
        if candidate != base:
            warnings.append(f"{prefix} id repetido: {entry.get('name')!r} -> {candidate!r}")
        taken.add(candidate)
        entry["id"] = candidate


def product_list(raw_rows: list[dict], ref_kinds: dict[str, str],
                 id_maps: dict[str, dict[str, str]], unresolved: Counter) -> list[dict]:
    products = []
    seen = set()
    for row in raw_rows:
        for ref, kind in ref_kinds.items():
            for strid, vals in parse_refs(row.get(ref, "")):
                target = id_maps.get(kind, {})
                item_id = target.get(strid)
                if item_id is None:
                    unresolved[kind] += 1
                    continue
                key = (kind, item_id)
                if key in seen:
                    continue
                seen.add(key)
                products.append({
                    "id": item_id,
                    "kind": kind,
                    "chance": vals[0],
                    "val1": vals[1],
                    "val2": vals[2],
                })
    return products


# --- Programa ---------------------------------------------------------------
def main() -> int:
    root = Path(__file__).resolve().parent.parent
    dumps = root / "re" / "kenshi" / "dumps"
    out_dir = root / "game" / "data"
    out_path = out_dir / "economy.json"

    for need in FILE_OF.values():
        if not (dumps / need).exists():
            print(f"ERROR: falta {dumps / need}")
            print("       los volcados no van en git; ver docs/kenshi-datos.md")
            return 2

    warnings: list[str] = []
    rows_by_kind = {}
    merged = {}
    for kind in FILE_OF:
        recs, origin, patched, aliases, rows = merge_sources(dumps, kind, warnings)
        merged[kind] = (recs, origin, patched, aliases)
        rows_by_kind[kind] = rows

    # --- Constantes de precio ---------------------------------------------
    # Los globales se toman del FCS **base**: el mod rebirth reescribe 44 campos
    # de CONSTANTS (precio de comida 2.0 -> 0.5, loot 0.15 -> 0.5...) y usarlos
    # en silencio cambiaria toda la economia. Los valores efectivos con mods se
    # exportan aparte en `constants_merged` para que se vea el desvio.
    base_row = next(iter(read_csv(dumps / FILE_OF["constants"])), {})
    crecs, _, _, _ = merged["constants"]
    if len(crecs) != 1:
        warnings.append(f"type_27 trae {len(crecs)} registros de CONSTANTS (se esperaba 1)")
    crow = next(iter(crecs.values()), {})

    def read_constants(row: dict) -> dict:
        out = {}
        for raw, key in CONSTANT_FIELDS.items():
            if raw not in row:
                warnings.append(f"CONSTANTS: falta {raw!r}; {key} = null")
                out[key] = None
            else:
                out[key] = num(row, raw, None)
        return out

    constants = read_constants(base_row)
    constants_modded = read_constants(crow)
    changed = {
        key: [constants[key], constants_modded[key]]
        for key in constants
        if constants[key] != constants_modded[key]
    }
    constants["categories"] = {
        "weapon": constants["sword_price_mult"],
        "armour": constants["armor_price_mult"],
        "clothing": constants["clothing_price_mult"],
        "blueprint": constants["blueprint_price_mult"],
    }
    constants_modded["categories"] = {
        "weapon": constants_modded["sword_price_mult"],
        "armour": constants_modded["armor_price_mult"],
        "clothing": constants_modded["clothing_price_mult"],
        "blueprint": constants_modded["blueprint_price_mult"],
    }
    constants_merged = {
        "source": "type_27 fusionado base+mods (NO es el que usa economy.gd)",
        "values": constants_modded,
        "changed_by_mods": changed,
    }

    # --- Items ------------------------------------------------------------
    entries: list[dict] = []
    for kind, dump_kind in (("item", "items"), ("container", "containers"), ("nest", "nest")):
        recs, origin, patched, _ = merged[dump_kind]
        for strid in sorted(recs):
            entries.append(item_entry(recs[strid], kind, origin[strid],
                                      patched_sources(patched, strid, origin[strid])))

    weapons, armours, grades = load_catalog(root, warnings)
    if not weapons:
        warnings.append("sin armas: los vendedores de armas quedan sin productos")
    weapon_entries = [equipment_entry(w, "weapon") for w in weapons]
    armour_entries = [equipment_entry(a, "armour") for a in armours]
    entries.extend(weapon_entries)
    entries.extend(armour_entries)

    ids = assign_ids(entries, warnings)
    by_strid = {e["strid"]: e for e in entries}
    items: list[dict] = []
    unresolved_ingredients = 0
    for entry in entries:
        e = dict(entry)
        raw_ing = e.pop("_raw_ingredients")
        for strid, vals in raw_ing:
            amount = vals[0] / 100.0  # val0 = cantidad, 100 = 1:1 (esquema FCS)
            ingredient_id = ids.get(strid)
            if ingredient_id is None:
                unresolved_ingredients += 1
            e["ingredients"].append({"id": ingredient_id, "amount": amount})
        e["id"] = ids[entry["strid"]]
        items.append(e)

    # Valor por ingredientes (hipotesis del esquema, NO reproducida). Se expone
    # calculado para poder compararlo con `base_value` en los tests.
    strid_of_id = {item_id: strid for strid, item_id in ids.items()}
    for e in items:
        total = 0.0
        for ing in e["ingredients"]:
            src = by_strid.get(strid_of_id.get(ing["id"], ""), {})
            if src:
                total += src.get("base_value", 0) * ing["amount"]
        if e["ingredients"]:
            e["ingredient_value"] = round(total * (1.0 + e["profitability"]), ROUND)
        else:
            e["ingredient_value"] = None

    if unresolved_ingredients:
        warnings.append(f"ingredientes sin resolver: {unresolved_ingredients}")

    # --- Vendedores -------------------------------------------------------
    id_maps = {
        "item": {s: ids[s] for s in ids if by_strid[s]["kind"] in ("item", "container", "nest")},
        "weapon": {w["strid"]: ids[w["strid"]] for w in weapons},
        "armour": {a["strid"]: ids[a["strid"]] for a in armours},
        "armour_blueprint": {a["strid"]: ids[a["strid"]] for a in armours},
        "container": {s: ids[s] for s in ids if by_strid[s]["kind"] == "container"},
        "manufacturer": grades,
        "research": {},
        "map": {},
        "crossbow": {},
        "robotics": {},
    }

    vrecs, vorigin, vpatched, _ = merged["vendors"]
    vendors: list[dict] = []
    for strid in sorted(vrecs):
        row = vrecs[strid]
        unresolved: Counter = Counter()
        products = product_list([row], VENDOR_REF_KINDS, id_maps, unresolved)
        # Los mods guardan `money item prob` en % (60, 100); el esquema dice
        # [0-1]. Se normaliza para dejar una sola escala.
        prob = num(row, "float.money item prob", 0.0)
        if prob is not None and prob > 1.0:
            prob = round(prob / 100.0, ROUND)
        vendors.append({
            "name": (row.get("name") or "").strip(),
            "strid": strid,
            "items_count": integer(row, "long.items count"),
            "money_item": {
                "prob": prob,
                "min": integer(row, "long.money item min"),
                "max": integer(row, "long.money item max"),
            },
            "products": products,
            "unresolved": dict(unresolved),
            "source": vorigin[strid],
            "patched_by": patched_sources(vpatched, strid, vorigin[strid]),
        })
    assign_list_ids(vendors, "vendor", warnings)

    # --- Tiendas (SQUAD_TEMPLATE con ref.vendors) -------------------------
    srecs, sorigin, spatched, _ = merged["shops"]
    shops: list[dict] = []
    vendor_by_strid = {v["strid"]: v["id"] for v in vendors}
    for strid in sorted(srecs):
        row = srecs[strid]
        ref_vendors = parse_refs(row.get("ref.vendors", ""))
        if not ref_vendors:
            continue
        resolved = []
        missing = 0
        for ref_strid, _ in ref_vendors:
            if ref_strid in vendor_by_strid:
                resolved.append(vendor_by_strid[ref_strid])
            else:
                missing += 1
        if missing:
            warnings.append(f"shop {row.get('name')}: {missing} vendor list(s) sin resolver")
        shops.append({
            "name": (row.get("name") or "").strip(),
            "strid": strid,
            "vendors": resolved,
            "is_trader": flag(row, "bool.is trader"),
            "buy_mult": num(row, "float.buy mult", 1.0),
            "vendor_money": integer(row, "long.vendor money"),
            "fill_total": integer(row, "long.vendors fill total amount"),
            "refresh_hours": num(row, "float.vendors refresh time", 24.0),
            "buys_stolen": flag(row, "bool.buys stolen"),
            "buys_illegal": flag(row, "bool.buys illegal"),
            "source": sorigin[strid],
            "patched_by": patched_sources(spatched, strid, sorigin[strid]),
        })
    assign_list_ids(shops, "shop", warnings)
    # Un VENDOR_LIST puede estar en varias tiendas: se indexa de vendor -> shops.
    shops_by_vendor = defaultdict(list)
    for s in shops:
        for vid in s["vendors"]:
            shops_by_vendor[vid].append(s["id"])
    for v in vendors:
        v["shop_ids"] = sorted(shops_by_vendor.get(v["id"], []))

    # --- Botin ------------------------------------------------------------
    grecs, gorigin, gpatched, _ = merged["loot_groups"]
    loot_groups: list[dict] = []
    for strid in sorted(grecs):
        row = grecs[strid]
        unresolved: Counter = Counter()
        products = product_list([row], GROUP_REF_KINDS, id_maps, unresolved)
        loot_groups.append({
            "name": (row.get("name") or "").strip(),
            "strid": strid,
            "respawn_min_hours": integer(row, "long.min respawn time"),
            "respawn_max_hours": integer(row, "long.max respawn time"),
            "products": products,
            "unresolved": dict(unresolved),
            "source": gorigin[strid],
            "patched_by": patched_sources(gpatched, strid, gorigin[strid]),
        })
    assign_list_ids(loot_groups, "loot", warnings)

    # --- Precios locales (TOWN.ref.trade prices) --------------------------
    trecs, torigin, tpatched, _ = merged["towns"]
    towns: list[dict] = []
    for strid in sorted(trecs):
        row = trecs[strid]
        prices = []
        for ref_strid, vals in parse_refs(row.get("ref.trade prices", "")):
            item_id = ids.get(ref_strid)
            if item_id is None:
                warnings.append(f"town {row.get('name')}: precio local sin resolver {ref_strid}")
                continue
            prices.append({"item": item_id, "pct": vals[0]})
        if not prices:
            continue
        towns.append({
            "name": (row.get("name") or "").strip(),
            "strid": strid,
            "trade_prices": prices,
            "source": torigin[strid],
            "patched_by": patched_sources(tpatched, strid, torigin[strid]),
        })
    assign_list_ids(towns, "town", warnings)

    # --- Niveles de botin (desde la distribucion de valores) --------------
    tradeable = [e for e in items if e["base_value"] > 0 and
                 (e["trade_item"] or e["kind"] in ("weapon", "armour", "container", "nest"))]
    loot_tiers = []
    prev = 1
    for name, upper in LOOT_TIERS:
        pool = [e for e in tradeable if prev <= e["base_value"] <= upper]
        loot_tiers.append({
            "id": name,
            "min_value": prev,
            "max_value": upper,
            "pool": len(pool),
        })
        prev = upper + 1
    high_pool = [e for e in tradeable if e["base_value"] >= prev]
    loot_tiers.append({
        "id": "high",
        "min_value": prev,
        "max_value": max((e["base_value"] for e in tradeable), default=prev),
        "pool": len(high_pool),
    })

    # --- Meta -------------------------------------------------------------
    by_kind = Counter(e["kind"] for e in items)
    by_category = Counter(e["category"] for e in items)
    with_value = sum(1 for e in items if e["base_value"] > 0)
    refs_unresolved: Counter = Counter()
    for entry in vendors + loot_groups:
        for kind, count in entry["unresolved"].items():
            refs_unresolved[kind] += count

    meta = {
        "version": 1,
        "generated_by": "scripts/export_economy.py",
        "source": (
            "re/kenshi/dumps/{items.csv (ITEM, tc 4), type_46.csv (CONTAINER, tc 46), "
            "type_86.csv (NEST_ITEM, tc 86), type_49.csv (VENDOR_LIST, tc 49), "
            "type_52.csv (SQUAD_TEMPLATE, tc 52), type_83.csv (ITEM_PLACEMENT_GROUP, tc 83), "
            "type_13.csv (TOWN, tc 13), type_27.csv (CONSTANTS, tc 27)} + mods; "
            "equipo leido de weapons.json/armors.json/weapon_grades.json"
        ),
        "merge": {
            "order": list(SOURCES),
            "rule": "por strid, campo a campo; un campo vacio no sobrescribe",
            "rows": {kind: rows for kind, rows in rows_by_kind.items()},
        },
        "counts": {
            "items": len(items),
            "items_by_kind": dict(sorted(by_kind.items())),
            "items_by_category": dict(sorted(by_category.items())),
            "items_with_value": with_value,
            "ingredients_resolved": sum(len(e["ingredients"]) for e in items) - unresolved_ingredients,
            "ingredients_unresolved": unresolved_ingredients,
            "vendors": len(vendors),
            "shops": len(shops),
            "loot_groups": len(loot_groups),
            "towns_with_trade_prices": len(towns),
            "loot_tier_pools": {t["id"]: t["pool"] for t in loot_tiers},
            "refs_unresolved": dict(sorted(refs_unresolved.items())),
        },
        "derived_fields": {
            "id": "slug del nombre; unico en todo el fichero (sufijo _2, _3... si colisiona)",
            "category": "de 'long.item function' con etiquetas inferidas del contenido; el enum ItemFunction no viene con nombres",
            "base_value": "long.value (ITEM/NEST_ITEM/CONTAINER) o value (WEAPON/ARMOUR): MEDIDO",
            "trade_item": "bool.trade item del FCS; en WEAPON/ARMOUR/CONTAINER no existe y se asume false",
            "ingredient_value": "sum(value_ingrediente x amount/100) x (1 + profitability); HIPOTESIS del esquema que NO reproduce base_value (ver docs/m2-economia.md)",
            "loot_tiers": "rangos de valor 1-250 / 251-1000 / >1000 elegidos por el carril, no por el FCS; los pools salen de los datos",
            "shop_ids": "SQUAD_TEMPLATE.ref.vendors resuelto en los dos sentidos",
        },
        "missing_fields": [
            "vendor money: 0 en los 112 SQUAD_TEMPLATE base (solo algunos mods lo llenan)",
            "money item prob/min/max: 0 en los 29 VENDOR_LIST base",
            "money item prob viene en % en los mods (60, 100): se normaliza a 0..1 al exportar",
            "TOWN.ref.trade prices: solo 1 town base (Stone Camp II) + 5 del mod rebirth",
            "ITEMS_CULTURE (trade prices / illegal goods) no viene en los volcados",
            "CROSSBOW, LIMB_REPLACEMENT y MAP_ITEM no se exportan: los vendedores que solo venden eso quedan sin productos",
            "quality/level de la mercancia por tienda: no hay campo medido",
        ],
        "notes": [
            "el repo no guarda descripciones ni rutas de assets; solo nombres, ids y numeros",
            "los .mod guardan solo campos cambiados: el merge es campo a campo, nunca por registro",
            "los precios finales del juego son HIPOTESIS salvo los multiplicadores de type_27 y ref.trade prices",
        ],
    }

    payload = {
        "meta": meta,
        "constants": constants,
        "constants_merged": constants_merged,
        "items": items,
        "vendors": vendors,
        "shops": shops,
        "loot_groups": loot_groups,
        "town_trade_prices": towns,
        "loot_tiers": loot_tiers,
    }

    out_dir.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(payload, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")

    print(f"economy.json: {out_path.relative_to(root)}")
    print(f"  items        {len(items):4d}  ({dict(sorted(by_kind.items()))})")
    print(f"  vendors      {len(vendors):4d}")
    print(f"  shops        {len(shops):4d}")
    print(f"  loot_groups  {len(loot_groups):4d}")
    print(f"  towns        {len(towns):4d}")
    print(f"  tiers        {[(t['id'], t['pool']) for t in loot_tiers]}")
    for w in warnings:
        print(f"  aviso: {w}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
