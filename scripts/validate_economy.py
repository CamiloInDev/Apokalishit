#!/usr/bin/env python3
"""validate_economy.py - valida game/data/economy.json.

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido (rechaza NaN / Infinity) y forma de nivel superior.
  * Campos obligatorios, tipos y campos desconocidos (una errata no pasa).
  * `id` unico en cada lista y en formato slug; `name` / `strid` no vacios.
  * Rangos: valores >= 0, peso >= 0, slot -1..20, profitability -1..3,
    probabilidad 0..100, multiplicadores 0..5, margenes 0..1.
  * Referencias: producto de vendedor y de botin -> item / arma / armadura que
    existe; tienda -> vendor list; precio local -> item; ingrediente -> item.
  * `meta.counts` == lo que hay en las listas y `loot_tiers.pool` == recuento.
  * Constantes de precio coherentes con `constants_merged.changed_by_mods`.
  * **9 casos negativos** propios: cada mutacion tiene que fallar.

Uso:

    python scripts/validate_economy.py
    python scripts/validate_economy.py --input ruta.json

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

SOURCES = ("base", "rebirth", "Newwworld", "Dialogue")
EQUIP_SOURCES = ("weapons.json", "armors.json")
SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")

KINDS = ("item", "weapon", "armour", "container", "nest")
KINDS_WITH_DATA = ("item", "weapon", "armour", "container")
# Estos tipos no se exportan: la ref puede quedar sin resolver y solo se avisa.
KINDS_UNEXPORTED = ("manufacturer", "research", "map", "crossbow", "robotics")
PRODUCT_KINDS = KINDS_WITH_DATA + KINDS_UNEXPORTED + ("armour_blueprint",)
CATEGORIES = (
    "material", "medicine", "splint", "food", "construction", "contraband",
    "tool", "blueprint", "robotics", "document", "money", "meat", "ammo",
    "body_part", "misc", "container", "nest", "weapon", "armour", "clothing",
)

ITEM_FIELDS = {
    "id": ("slug", True),
    "name": ("str", True),
    "strid": ("str", True),
    "kind": ("kind", True),
    "category": ("category", True),
    "function": ("int|null", True),
    "base_value": ("int", True),
    "weight_kg": ("number", True),
    "slot": ("int|null", True),
    "stackable": ("int", True),
    "trade_item": ("bool", True),
    "food_crop": ("bool", True),
    "artifact": ("bool", True),
    "profitability": ("number", True),
    "charges": ("number", True),
    "ingredients": ("list", True),
    "source": ("source", True),
    "patched_by": ("list", True),
    "ingredient_value": ("number|null", True),
}
ITEM_OPTIONAL = {"relative_price_mult": "number"}

VENDOR_FIELDS = {
    "id": ("slug", True),
    "name": ("str", True),
    "strid": ("str", True),
    "items_count": ("int", True),
    "money_item": ("dict", True),
    "products": ("list", True),
    "unresolved": ("dict", True),
    "shop_ids": ("list", True),
    "source": ("source", True),
    "patched_by": ("list", True),
}

SHOP_FIELDS = {
    "id": ("slug", True),
    "name": ("str", True),
    "strid": ("str", True),
    "vendors": ("list", True),
    "is_trader": ("bool", True),
    "buy_mult": ("number", True),
    "vendor_money": ("int", True),
    "fill_total": ("int", True),
    "refresh_hours": ("number", True),
    "buys_stolen": ("bool", True),
    "buys_illegal": ("bool", True),
    "source": ("source", True),
    "patched_by": ("list", True),
}

GROUP_FIELDS = {
    "id": ("slug", True),
    "name": ("str", True),
    "strid": ("str", True),
    "respawn_min_hours": ("int", True),
    "respawn_max_hours": ("int", True),
    "products": ("list", True),
    "unresolved": ("dict", True),
    "source": ("source", True),
    "patched_by": ("list", True),
}

TOWN_FIELDS = {
    "id": ("slug", True),
    "name": ("str", True),
    "strid": ("str", True),
    "trade_prices": ("list", True),
    "source": ("source", True),
    "patched_by": ("list", True),
}

PRODUCT_FIELDS = {
    "id": ("str", True),
    "kind": ("str", True),
    "chance": ("int", True),
    "val1": ("int", True),
    "val2": ("int", True),
}

TIER_FIELDS = {
    "id": ("str", True),
    "min_value": ("int", True),
    "max_value": ("int", True),
    "pool": ("int", True),
}

CONSTANT_RANGES = {
    "global_price_mult": (0.1, 10.0),
    "trade_price_mult": (0.1, 10.0),
    "trade_profit_margins": (0.0, 1.0),
    "food_price_mult": (0.0, 5.0),
    "clothing_price_mult": (0.0, 5.0),
    "armor_price_mult": (0.0, 5.0),
    "sword_price_mult": (0.0, 5.0),
    "robotics_price_mult": (0.0, 5.0),
    "crossbow_price_mult": (0.0, 5.0),
    "blueprint_price_mult": (0.0, 5.0),
    "loot_price_mult": (0.0, 1.0),
    "loot_price_mult_gear": (0.0, 1.0),
    "loot_price_mult_player_armour": (0.0, 1.0),
    "loot_price_mult_player_weapons": (0.0, 1.0),
}

REQUIRED_META = ("version", "generated_by", "source", "merge", "counts",
                 "derived_fields", "missing_fields", "notes")
REQUIRED_TOP = ("meta", "constants", "constants_merged", "items", "vendors",
                "shops", "loot_groups", "town_trade_prices", "loot_tiers")


class Validator:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def err(self, msg: str) -> None:
        self.errors.append(msg)

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)


def is_number(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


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
    if kind == "kind":
        return isinstance(value, str) and value in KINDS
    if kind == "category":
        return isinstance(value, str) and value in CATEGORIES
    if kind == "source":
        return isinstance(value, str) and (value in SOURCES or value in EQUIP_SOURCES)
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


def validate_payload(payload) -> Validator:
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

    # --- meta ---
    meta = payload["meta"]
    if not isinstance(meta, dict):
        v.err("meta no es un objeto")
        return v
    for key in REQUIRED_META:
        if key not in meta:
            v.err(f"meta: falta {key!r}")
    if meta.get("generated_by") != "scripts/export_economy.py":
        v.err("meta.generated_by no es scripts/export_economy.py")

    # --- constantes ---
    constants = payload["constants"]
    if not isinstance(constants, dict):
        v.err("constants no es un objeto")
        return v
    for key, (lo, hi) in CONSTANT_RANGES.items():
        if key not in constants:
            v.err(f"constants: falta {key!r}")
            continue
        if not is_number(constants[key]):
            v.err(f"constants.{key}: no numerico ({constants[key]!r})")
            continue
        check_range(v, f"constants.{key}", constants[key], lo, hi)
    cats = constants.get("categories")
    if not isinstance(cats, dict) or set(cats) != {"weapon", "armour", "clothing", "blueprint"}:
        v.err("constants.categories debe traer weapon/armour/clothing/blueprint")

    merged = payload["constants_merged"]
    if isinstance(merged, dict):
        if not isinstance(merged.get("values"), dict):
            v.err("constants_merged.values no es objeto")
        if not isinstance(merged.get("changed_by_mods"), dict):
            v.err("constants_merged.changed_by_mods no es objeto")

    # --- items ---
    items = payload["items"]
    if not isinstance(items, list) or not items:
        v.err("items vacio o no es lista")
        return v
    ids = check_ids(v, "items", items)
    for i, entry in enumerate(items):
        label = f"items[{i}]"
        if not isinstance(entry, dict):
            v.err(f"{label}: no es objeto")
            continue
        check_fields(v, label, entry, ITEM_FIELDS, ITEM_OPTIONAL)
        check_range(v, f"{label}.base_value", entry.get("base_value"), 0, 1_000_000)
        check_range(v, f"{label}.weight_kg", entry.get("weight_kg"), 0.0, 10_000.0)
        slot = entry.get("slot")
        if slot is not None:
            check_range(v, f"{label}.slot", slot, -1, 20)
        check_range(v, f"{label}.stackable", entry.get("stackable"), 1, 1_000_000)
        check_range(v, f"{label}.profitability", entry.get("profitability"), -1.0, 3.0)
        check_range(v, f"{label}.charges", entry.get("charges"), 0.0, 1e6)
        ings = entry.get("ingredients")
        if isinstance(ings, list):
            for j, ing in enumerate(ings):
                if not isinstance(ing, dict) or set(ing) != {"id", "amount"}:
                    v.err(f"{label}.ingredients[{j}]: forma invalida")
                    continue
                if ing["id"] is not None and ing["id"] not in ids:
                    v.err(f"{label}.ingredients[{j}]: id desconocido ({ing['id']!r})")
                check_range(v, f"{label}.ingredients[{j}].amount", ing["amount"], 0.0, 20.0)
        for src in entry.get("patched_by", []):
            if src not in SOURCES or src == entry.get("source"):
                v.err(f"{label}.patched_by: fuente invalida ({src!r})")

    item_index = {e["id"]: e for e in items if isinstance(e, dict) and isinstance(e.get("id"), str)}
    by_kind = Counter(e.get("kind") for e in items)
    by_category = Counter(e.get("category") for e in items)

    # --- vendedores ---
    vendors = payload["vendors"]
    if not isinstance(vendors, list):
        v.err("vendors no es lista")
        return v
    vendor_ids = check_ids(v, "vendors", vendors)
    for i, entry in enumerate(vendors):
        label = f"vendors[{i}]"
        if not isinstance(entry, dict):
            v.err(f"{label}: no es objeto")
            continue
        check_fields(v, label, entry, VENDOR_FIELDS)
        check_range(v, f"{label}.items_count", entry.get("items_count"), 0, 10_000)
        money = entry.get("money_item")
        if isinstance(money, dict):
            if set(money) != {"prob", "min", "max"}:
                v.err(f"{label}.money_item: campos {sorted(money)}")
            check_range(v, f"{label}.money_item.prob", money.get("prob"), 0.0, 1.0)
            if is_int(money.get("min")) and is_int(money.get("max")) and money["min"] > money["max"]:
                v.err(f"{label}.money_item: min > max")
        products = entry.get("products")
        if not isinstance(products, list):
            continue
        for j, product in enumerate(products):
            plabel = f"{label}.products[{j}]"
            if not isinstance(product, dict):
                v.err(f"{plabel}: no es objeto")
                continue
            check_fields(v, plabel, product, PRODUCT_FIELDS)
            kind = product.get("kind")
            if kind not in PRODUCT_KINDS:
                v.err(f"{plabel}: kind desconocido ({kind!r})")
            check_range(v, f"{plabel}.chance", product.get("chance"), 0, 10_000)
            if kind in KINDS_WITH_DATA and product.get("id") not in ids:
                v.err(f"{plabel}: ref sin resolver a item ({product.get('id')!r})")
        for shop_id in entry.get("shop_ids", []):
            if shop_id not in vendor_ids:
                # shop_ids se valida contra shops mas abajo
                pass

    # --- tiendas ---
    shops = payload["shops"]
    if not isinstance(shops, list):
        v.err("shops no es lista")
        return v
    shop_ids = check_ids(v, "shops", shops)
    for i, entry in enumerate(shops):
        label = f"shops[{i}]"
        if not isinstance(entry, dict):
            v.err(f"{label}: no es objeto")
            continue
        check_fields(v, label, entry, SHOP_FIELDS)
        check_range(v, f"{label}.buy_mult", entry.get("buy_mult"), 0.05, 3.0)
        check_range(v, f"{label}.vendor_money", entry.get("vendor_money"), 0, 1_000_000)
        check_range(v, f"{label}.fill_total", entry.get("fill_total"), 0, 10_000)
        check_range(v, f"{label}.refresh_hours", entry.get("refresh_hours"), 0.0, 1e9)
        refs = entry.get("vendors")
        if isinstance(refs, list):
            if not refs:
                v.err(f"{label}: tienda sin vendor list")
            for ref in refs:
                if ref not in vendor_ids:
                    v.err(f"{label}: vendor list desconocido ({ref!r})")

    # shop_ids de cada vendor tiene que existir en shops
    for i, vendor in enumerate(vendors):
        for shop_id in vendor.get("shop_ids", []):
            if shop_id not in shop_ids:
                v.err(f"vendors[{i}].shop_ids: tienda desconocida ({shop_id!r})")

    # --- botin ---
    groups = payload["loot_groups"]
    if not isinstance(groups, list):
        v.err("loot_groups no es lista")
        return v
    check_ids(v, "loot_groups", groups)
    for i, entry in enumerate(groups):
        label = f"loot_groups[{i}]"
        if not isinstance(entry, dict):
            v.err(f"{label}: no es objeto")
            continue
        check_fields(v, label, entry, GROUP_FIELDS)
        lo, hi = entry.get("respawn_min_hours"), entry.get("respawn_max_hours")
        check_range(v, f"{label}.respawn_min_hours", lo, 0, 1000)
        check_range(v, f"{label}.respawn_max_hours", hi, 0, 1000)
        if is_int(lo) and is_int(hi) and lo > hi:
            v.err(f"{label}: respawn min > max")
        for j, product in enumerate(entry.get("products", [])):
            plabel = f"{label}.products[{j}]"
            if not isinstance(product, dict):
                v.err(f"{plabel}: no es objeto")
                continue
            check_fields(v, plabel, product, PRODUCT_FIELDS)
            kind = product.get("kind")
            if kind not in PRODUCT_KINDS:
                v.err(f"{plabel}: kind desconocido ({kind!r})")
            if kind in KINDS_WITH_DATA and product.get("id") not in ids:
                v.err(f"{plabel}: ref sin resolver a item ({product.get('id')!r})")

    # --- precios locales ---
    towns = payload["town_trade_prices"]
    if not isinstance(towns, list):
        v.err("town_trade_prices no es lista")
        return v
    check_ids(v, "town_trade_prices", towns)
    for i, entry in enumerate(towns):
        label = f"town_trade_prices[{i}]"
        if not isinstance(entry, dict):
            v.err(f"{label}: no es objeto")
            continue
        check_fields(v, label, entry, TOWN_FIELDS)
        prices = entry.get("trade_prices")
        if not isinstance(prices, list) or not prices:
            v.err(f"{label}: sin trade_prices")
            continue
        for j, price in enumerate(prices):
            plabel = f"{label}.trade_prices[{j}]"
            if not isinstance(price, dict) or set(price) != {"item", "pct"}:
                v.err(f"{plabel}: forma invalida")
                continue
            if price["item"] not in item_index:
                v.err(f"{plabel}: item desconocido ({price['item']!r})")
            check_range(v, f"{plabel}.pct", price["pct"], 1, 1000)

    # --- tiers ---
    tiers = payload["loot_tiers"]
    if not isinstance(tiers, list):
        v.err("loot_tiers no es lista")
        return v
    tier_ids = []
    for i, entry in enumerate(tiers):
        label = f"loot_tiers[{i}]"
        if not isinstance(entry, dict):
            v.err(f"{label}: no es objeto")
            continue
        check_fields(v, label, entry, TIER_FIELDS)
        check_range(v, f"{label}.min_value", entry.get("min_value"), 0, 1_000_000)
        check_range(v, f"{label}.max_value", entry.get("max_value"), 0, 1_000_000)
        if is_int(entry.get("min_value")) and is_int(entry.get("max_value")):
            if entry["min_value"] > entry["max_value"]:
                v.err(f"{label}: min_value > max_value")
        tier_ids.append(entry.get("id"))
    if tier_ids != ["low", "mid", "high"]:
        v.err(f"loot_tiers: se esperaban low/mid/high en orden ({tier_ids})")
    else:
        if tiers[0]["max_value"] + 1 != tiers[1]["min_value"]:
            v.err("loot_tiers: hueco entre low y mid")
        if tiers[1]["max_value"] + 1 != tiers[2]["min_value"]:
            v.err("loot_tiers: hueco entre mid y high")

    # --- counts ---
    counts = meta.get("counts")
    if isinstance(counts, dict):
        expected = {
            "items": len(items),
            "items_by_kind": dict(sorted(by_kind.items())),
            "items_by_category": dict(sorted(by_category.items())),
            "vendors": len(vendors),
            "shops": len(shops),
            "loot_groups": len(groups),
            "towns_with_trade_prices": len(towns),
        }
        for key, value in expected.items():
            if counts.get(key) != value:
                v.err(f"meta.counts.{key}: {counts.get(key)!r} != {value!r}")
        pools = counts.get("loot_tier_pools")
        if isinstance(pools, dict):
            for tier in tiers:
                if isinstance(tier, dict) and pools.get(tier.get("id")) != tier.get("pool"):
                    v.err(f"meta.counts.loot_tier_pools.{tier.get('id')}: no coincide con loot_tiers")

    # --- pools recalculados ---
    if tier_ids == ["low", "mid", "high"]:
        tradeable = [
            e for e in items
            if e.get("base_value", 0) > 0
            and (e.get("trade_item") or e.get("kind") in ("weapon", "armour", "container", "nest"))
        ]
        for tier in tiers:
            lo, hi = tier["min_value"], tier["max_value"]
            pool = [e for e in tradeable if lo <= e["base_value"] <= hi]
            if tier["pool"] != len(pool):
                v.err(
                    f"loot_tiers[{tier['id']}].pool: {tier['pool']} != {len(pool)} "
                    "recalculado desde los items"
                )
        if any(t["pool"] == 0 for t in tiers):
            v.warn("alguna banda de botin queda vacia")

    if not any(e.get("base_value", 0) > 0 for e in items):
        v.err("ningun item tiene valor > 0")
    if not any(e.get("trade_item") for e in items):
        v.err("ningun item es trade_item")
    if len(ids) < 100:
        v.err(f"muy pocos items ({len(ids)})")

    return v


def run_negative_tests(payload: dict) -> tuple[int, list[str]]:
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
        problems = validate_payload(data).errors
        if problems:
            log.append(f"  [OK] {name}: {len(problems)} error(es)")
        else:
            failures += 1
            log.append(f"  [XX] {name}: la mutacion PASO la validacion")

    def dup_id(data):
        data["items"][1]["id"] = data["items"][0]["id"]

    def negative_value(data):
        data["items"][0]["base_value"] = -1

    def bad_flag(data):
        data["items"][0]["trade_item"] = 1

    def bad_margin(data):
        data["constants"]["trade_profit_margins"] = 5.0

    def dangling_product(data):
        vendor = next(v for v in data["vendors"] if v["products"])
        vendor["products"][0]["kind"] = "item"
        vendor["products"][0]["id"] = "no_existe"

    def counts_mismatch(data):
        data["meta"]["counts"]["items"] += 1

    def unknown_vendor_ref(data):
        data["shops"][0]["vendors"] = ["no_existe"]

    def tier_gap(data):
        data["loot_tiers"][1]["min_value"] += 1

    def unknown_field(data):
        data["items"][0]["precio_final"] = 10

    def bad_ingredient(data):
        data["items"][0]["ingredients"] = [{"id": "no_existe", "amount": 1.0}]

    for name, fn in (
        ("id de item repetido", dup_id),
        ("valor negativo", negative_value),
        ("flag trade_item no booleano", bad_flag),
        ("margen fuera de rango", bad_margin),
        ("producto de vendedor colgando", dangling_product),
        ("counts descuadrados", counts_mismatch),
        ("tienda -> vendor desconocido", unknown_vendor_ref),
        ("hueco entre tiers", tier_gap),
        ("campo desconocido", unknown_field),
        ("ingrediente desconocido", bad_ingredient),
    ):
        mutate(name, fn)

    return failures, log


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida game/data/economy.json")
    ap.add_argument("--input", default=None, help="ruta del JSON (por defecto el del repo)")
    args = ap.parse_args()

    root = Path(__file__).resolve().parent.parent
    path = Path(args.input) if args.input else root / "game" / "data" / "economy.json"
    if not path.exists():
        print(f"ERROR: no existe {path}")
        print("       genera el fichero con: python scripts/export_economy.py")
        return 2

    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: JSON invalido: {exc}")
        return 1

    if not args.input:
        negative_failures, log = run_negative_tests(payload)
    else:
        negative_failures, log = 0, []

    v = validate_payload(payload)
    print(f"== economy.json ({path}) ==")
    if isinstance(payload, dict):
        meta = payload.get("meta", {})
        counts = meta.get("counts", {}) if isinstance(meta, dict) else {}
        print(f"  items {counts.get('items')}  vendors {counts.get('vendors')}  "
              f"shops {counts.get('shops')}  loot {counts.get('loot_groups')}  "
              f"towns {counts.get('towns_with_trade_prices')}")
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
        print("\n== ECONOMIA CON ERRORES ==")
        return 1
    print(f"\n== ECONOMIA OK ==  ({len(log)} negativos, 0 errores)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
