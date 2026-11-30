#!/usr/bin/env python3
"""validate_prosthetics.py - valida game/data/prosthetics.json (carril BP).

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido (rechaza NaN / Infinity) y claves de nivel superior exactas.
  * `meta` completo: estado `supuesto` (el volcado no trae protesis), listas de
    medido/supuesto no vacias y ancla de precio.
  * **Cruce con `economy.json`**:
      - el ancla (`skeleton_repair_kit`) existe, es de la categoria declarada y
        su `base_value` coincide con `meta.anchor.base_value`;
      - cada `price` = round(ancla x `price_mult`) y cae dentro del rango real
        de `base_value` del catalogo (`meta.price_range` recalculado);
      - cada `weight_kg` cae dentro del rango real de pesos del catalogo.
  * **Cruce con `body_parts.json`**: las 4 partes son partes REALES del volcado,
    con `severance = true` y `death = false`; no se inventan partes.
  * **Cruce con `skills.json`**: `meta.skill_id` existe (ingenieria) y todas las
    entradas lo usan.
  * Ids unicos y con forma `tier_parte`; exactamente 4 partes x 3 tiers; stats en
    rango; `hp_bonus`, `price` y `skill_penalty` monotonos por parte (mejor tier =
    mas vida y precio, menos penalizacion); izquierda y derecha identicas.
  * Sin marcas reales ni nombres de Kenshi en ids/nombres (el juego es propio).

Uso:

    python scripts/validate_prosthetics.py
    python scripts/validate_prosthetics.py --input ruta.json
    python scripts/validate_prosthetics.py --self-test
    python scripts/validate_prosthetics.py --quiet

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import re
import sys
from pathlib import Path

TOP_KEYS = {"meta", "parts", "tiers", "entries"}
META_KEYS = {"version", "generated_by", "source", "status", "measured",
             "assumed", "anchor", "skill_id", "price_range", "notes"}
ANCHOR_KEYS = {"item", "base_value", "category", "note"}
PRICE_RANGE_KEYS = {"min", "max", "source"}
ENTRY_KEYS = {"id", "name", "part", "tier", "hp_bonus", "strength_factor",
              "move_factor", "skill_penalty", "requires_skill", "price",
              "price_anchor", "price_mult", "weight_kg"}
TIER_KEYS = {"id", "name", "rank"}

PARTS = ["left_arm", "right_arm", "left_leg", "right_leg"]
TIERS = ["scrap", "industrial", "military"]
MIRROR = [("left_arm", "right_arm"), ("left_leg", "right_leg")]

SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")

# Rangos de diseno (el validador los vigila para que una errata no pase).
HP_BONUS_RANGE = (0.0, 3.0)
FACTOR_RANGE = (0.5, 1.5)
PENALTY_RANGE = (0.0, 0.5)
WEIGHT_RANGE = (0.1, 50.0)
PRICE_MULT_RANGE = (0.1, 50.0)
SKILL_LEVEL_RANGE = (0, 100)

# Marcas reales: el mundo es propio, no se usan marcas de terceros.
REAL_BRANDS = (
    "nike", "adidas", "puma", "reebok", "bosch", "makita", "dewalt", "dyson",
    "caterpillar", "toyota", "honda", "yamaha", "suzuki", "ford", "tesla",
    "samsung", "sony", "apple", "huawei", "xiaomi", "microsoft", "google",
    "coca cola", "cocacola", "pepsi", "bayer", "pfizer", "3m",
)
# Nombres propios de Kenshi: la referencia se mide, no se copia al juego.
KENSHI_NAMES = (
    "kenshi", "skeleton", "shek", "hive", "beak thing", "leviathan",
    "holy nation", "united cities", "uc ", "cannibal", "ninja", "samurai",
)

TOL = 1e-9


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


def check_keys(v: Validator, entry: dict, spec: set[str], where: str) -> None:
    for field in sorted(spec - set(entry)):
        v.err(f"{where}: falta el campo obligatorio {field!r}")
    for field in sorted(set(entry) - spec):
        v.err(f"{where}: campo desconocido {field!r}")


def check_range(v: Validator, value, lo, hi, field: str, where: str) -> None:
    if is_number(value) and not (lo <= value <= hi):
        v.err(f"{where}: {field}={value} fuera de {lo}..{hi}")


def close(a, b, tol=TOL) -> bool:
    return is_number(a) and is_number(b) and abs(float(a) - float(b)) <= tol


def finite_walk(v: Validator, node, path: str) -> None:
    if isinstance(node, float) and not math.isfinite(node):
        v.err(f"{path}: valor no finito {node!r}")
    elif isinstance(node, dict):
        for key, value in node.items():
            finite_walk(v, value, f"{path}.{key}")
    elif isinstance(node, list):
        for i, value in enumerate(node):
            finite_walk(v, value, f"{path}[{i}]")


def load_json(path: Path, v: Validator, label: str):
    if not path.exists():
        v.err(f"no existe {path} ({label})")
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        v.err(f"{path} ilegible ({label}): {exc}")
        return None


def text_has(text: str, needles) -> str | None:
    low = text.lower()
    for needle in needles:
        if needle in low:
            return needle
    return None


def validate(doc: dict, economy: list[dict], body_parts: list[dict],
             skills: list[dict], v: Validator) -> None:
    if not isinstance(doc, dict):
        v.err("el JSON de nivel superior no es un objeto")
        return
    missing = TOP_KEYS - set(doc)
    for key in sorted(missing):
        v.err(f"falta la clave de nivel superior {key!r}")
    extra = set(doc) - TOP_KEYS
    if extra:
        v.err(f"claves de nivel superior desconocidas: {sorted(extra)}")
    if missing:
        return

    # --- economia (ancla, precios y pesos) --------------------------------
    items = {}
    for item in economy:
        if isinstance(item, dict) and isinstance(item.get("id"), str):
            items[item["id"]] = item
    if not items:
        v.err("economy.json no trae items")
        return
    values = [float(i["base_value"]) for i in items.values()
              if is_number(i.get("base_value")) and float(i["base_value"]) > 0]
    weights = [float(i["weight_kg"]) for i in items.values()
               if is_number(i.get("weight_kg")) and float(i["weight_kg"]) > 0]
    if not values or not weights:
        v.err("economy.json sin base_value/weight_kg utilizables")
        return
    value_min, value_max = min(values), max(values)
    weight_min, weight_max = min(weights), max(weights)

    # --- body_parts / skills ---------------------------------------------
    parts_index = {}
    for part in body_parts:
        if isinstance(part, dict) and isinstance(part.get("id"), str):
            parts_index[part["id"]] = part
    skill_ids = {str(s.get("id")) for s in skills if isinstance(s, dict)}

    # --- meta -------------------------------------------------------------
    meta = doc["meta"]
    if not isinstance(meta, dict):
        v.err("meta no es un objeto")
        return
    check_keys(v, meta, META_KEYS, "meta")
    if meta.get("status") != "supuesto":
        v.err("meta.status debe ser 'supuesto' (el volcado no trae protesis)")
    for field in ("measured", "assumed", "notes"):
        block = meta.get(field)
        if not isinstance(block, list) or not block:
            v.err(f"meta.{field} debe ser una lista no vacia")
            continue
        for i, line in enumerate(block):
            if not isinstance(line, str) or not line.strip():
                v.err(f"meta.{field}[{i}] debe ser texto no vacio")
    if not isinstance(meta.get("version"), int) or meta["version"] < 1:
        v.err("meta.version debe ser un entero >= 1")
    if not isinstance(meta.get("generated_by"), str) or not meta["generated_by"].strip():
        v.err("meta.generated_by vacio")
    if not isinstance(meta.get("source"), str) or not meta["source"].strip():
        v.err("meta.source vacio")
    for text in [str(meta.get("generated_by", "")), str(meta.get("source", ""))] \
            + [str(x) for x in (meta.get("notes") or [])]:
        brand = text_has(text, REAL_BRANDS)
        if brand:
            v.err(f"meta: marca real {brand!r} en {text!r}")

    anchor = meta.get("anchor")
    if not isinstance(anchor, dict):
        v.err("meta.anchor no es un objeto")
        return
    check_keys(v, anchor, ANCHOR_KEYS, "meta.anchor")
    anchor_id = anchor.get("item")
    anchor_item = items.get(anchor_id) if isinstance(anchor_id, str) else None
    if anchor_item is None:
        v.err(f"meta.anchor.item {anchor_id!r} no existe en economy.json")
        return
    if not close(anchor.get("base_value"), anchor_item.get("base_value")):
        v.err(f"meta.anchor.base_value={anchor.get('base_value')} != economy.json "
              f"{anchor_item.get('base_value')}")
    if anchor.get("category") != anchor_item.get("category"):
        v.err(f"meta.anchor.category={anchor.get('category')!r} != economy.json "
              f"{anchor_item.get('category')!r}")
    if not isinstance(anchor.get("note"), str) or not anchor["note"].strip():
        v.err("meta.anchor.note vacio")
    anchor_value = float(anchor_item.get("base_value"))

    skill_id = meta.get("skill_id")
    if not isinstance(skill_id, str) or skill_id not in skill_ids:
        v.err(f"meta.skill_id {skill_id!r} no existe en skills.json")

    price_range = meta.get("price_range")
    if not isinstance(price_range, dict):
        v.err("meta.price_range no es un objeto")
    else:
        check_keys(v, price_range, PRICE_RANGE_KEYS, "meta.price_range")
        if not close(price_range.get("min"), value_min):
            v.err(f"meta.price_range.min={price_range.get('min')} != economy.json "
                  f"{value_min}")
        if not close(price_range.get("max"), value_max):
            v.err(f"meta.price_range.max={price_range.get('max')} != economy.json "
                  f"{value_max}")
        if price_range.get("source") != "economy.json items[].base_value":
            v.err("meta.price_range.source debe citar economy.json items[].base_value")

    # --- partes -----------------------------------------------------------
    parts = doc["parts"]
    if not isinstance(parts, list):
        v.err("parts no es una lista")
        return
    if parts != PARTS:
        v.err(f"parts debe ser {PARTS} (en ese orden), es {parts}")
    for part in parts:
        if part not in parts_index:
            v.err(f"parts: {part!r} no existe en body_parts.json")
            continue
        data = parts_index[part]
        if data.get("severance") is not True:
            v.err(f"parts: {part!r} no tiene severance en body_parts.json")
        if data.get("death") is True:
            v.err(f"parts: {part!r} es una parte mortal (death); no admite protesis")

    # --- tiers ------------------------------------------------------------
    tiers = doc["tiers"]
    if not isinstance(tiers, list) or not tiers:
        v.err("tiers debe ser una lista no vacia")
        return
    tier_rank: dict[str, int] = {}
    for i, tier in enumerate(tiers):
        if not isinstance(tier, dict):
            v.err(f"tiers[{i}] no es un objeto")
            continue
        where = f"tier {tier.get('id', i)!r}"
        check_keys(v, tier, TIER_KEYS, where)
        tid = tier.get("id")
        if not isinstance(tid, str) or not SLUG_RE.match(tid):
            v.err(f"{where}: id {tid!r} no es slug")
            continue
        if tid in tier_rank:
            v.err(f"{where}: id repetido")
        rank = tier.get("rank")
        if not is_int(rank) or rank < 1:
            v.err(f"{where}: rank debe ser entero >= 1")
        else:
            tier_rank[tid] = rank
        if not isinstance(tier.get("name"), str) or not tier["name"].strip():
            v.err(f"{where}: name vacio")
    if [t.get("id") for t in tiers if isinstance(t, dict)] != TIERS:
        v.err(f"tiers: ids/orden {[t.get('id') for t in tiers if isinstance(t, dict)]}, "
              f"esperado {TIERS}")
    if sorted(tier_rank.values()) != list(range(1, len(TIERS) + 1)):
        v.err(f"tiers: rank deben ser 1..{len(TIERS)} sin repetir ({tier_rank})")

    # --- entradas ---------------------------------------------------------
    entries = doc["entries"]
    if not isinstance(entries, list) or not entries:
        v.err("entries debe ser una lista no vacia")
        return
    ids: dict[str, str] = {}
    by_key: dict[tuple[str, str], dict] = {}
    for i, entry in enumerate(entries):
        if not isinstance(entry, dict):
            v.err(f"entries[{i}] no es un objeto")
            continue
        where = f"protesis {entry.get('id', i)!r}"
        check_keys(v, entry, ENTRY_KEYS, where)
        eid = entry.get("id")
        if not isinstance(eid, str) or not SLUG_RE.match(eid):
            v.err(f"{where}: id {eid!r} no es slug")
            continue
        if eid in ids:
            v.err(f"{where}: id repetido (tambien en {ids[eid]})")
        else:
            ids[eid] = where
        part = entry.get("part")
        tier = entry.get("tier")
        if part not in PARTS:
            v.err(f"{where}: part {part!r} no es una parte amputable {PARTS}")
        if tier not in TIERS:
            v.err(f"{where}: tier {tier!r} no esta en {TIERS}")
        if isinstance(part, str) and isinstance(tier, str) and eid != f"{tier}_{part}":
            v.err(f"{where}: el id debe ser '{{tier}}_{{part}}' ({tier}_{part})")
        if isinstance(part, str) and isinstance(tier, str):
            key = (part, tier)
            if key in by_key:
                v.err(f"{where}: ya hay otra protesis para {part}/{tier}")
            else:
                by_key[key] = entry

        name = entry.get("name")
        if not isinstance(name, str) or not name.strip():
            v.err(f"{where}: name vacio")
        else:
            brand = text_has(name, REAL_BRANDS)
            if brand:
                v.err(f"{where}: marca real {brand!r} en el nombre")
            game_name = text_has(name, KENSHI_NAMES)
            if game_name:
                v.err(f"{where}: nombre de Kenshi {game_name!r} en el nombre")

        for field in ("hp_bonus", "strength_factor", "move_factor",
                      "skill_penalty", "price_mult", "weight_kg"):
            if not is_number(entry.get(field)):
                v.err(f"{where}: {field} no es un numero")
        check_range(v, entry.get("hp_bonus"), *HP_BONUS_RANGE, "hp_bonus", where)
        for field in ("strength_factor", "move_factor"):
            check_range(v, entry.get(field), *FACTOR_RANGE, field, where)
        check_range(v, entry.get("skill_penalty"), *PENALTY_RANGE, "skill_penalty", where)
        check_range(v, entry.get("weight_kg"), *WEIGHT_RANGE, "weight_kg", where)
        check_range(v, entry.get("price_mult"), *PRICE_MULT_RANGE, "price_mult", where)
        check_range(v, entry.get("weight_kg"), weight_min, weight_max,
                    "weight_kg", f"{where} (rango economy.json)")

        price = entry.get("price")
        if not is_int(price) or price <= 0:
            v.err(f"{where}: price debe ser entero > 0")
        else:
            if not (value_min <= price <= value_max):
                v.err(f"{where}: price={price} fuera del rango economy.json "
                      f"{value_min}..{value_max}")
            if entry.get("price_anchor") != anchor_id:
                v.err(f"{where}: price_anchor debe ser {anchor_id!r}")
            mult = entry.get("price_mult")
            if is_number(mult) and not close(price, anchor_value * float(mult), tol=0.5):
                v.err(f"{where}: price={price} != ancla {anchor_value} x "
                      f"price_mult {mult} = {anchor_value * float(mult)}")

        req = entry.get("requires_skill")
        if not isinstance(req, dict):
            v.err(f"{where}: requires_skill no es un objeto")
        else:
            for field in sorted({"id", "level"} - set(req)):
                v.err(f"{where}: requires_skill sin {field!r}")
            for field in sorted(set(req) - {"id", "level"}):
                v.err(f"{where}: requires_skill campo desconocido {field!r}")
            if req.get("id") != skill_id:
                v.err(f"{where}: requires_skill.id {req.get('id')!r} != meta.skill_id "
                      f"{skill_id!r}")
            if not is_int(req.get("level")):
                v.err(f"{where}: requires_skill.level no es entero")
            else:
                check_range(v, req["level"], *SKILL_LEVEL_RANGE,
                            "requires_skill.level", where)

    expected = {(part, tier) for part in PARTS for tier in TIERS}
    for part, tier in sorted(expected - set(by_key)):
        v.err(f"falta la protesis {tier}_{part}")
    for part, tier in sorted(set(by_key) - expected):
        v.err(f"sobra la protesis {tier}_{part}")

    # --- monotonia por parte (mejor tier = mejor protesis) ----------------
    for part in PARTS:
        rows = [by_key[(part, tier)] for tier in TIERS if (part, tier) in by_key]
        rows.sort(key=lambda e: tier_rank.get(str(e.get("tier")), 0))
        if len(rows) != len(TIERS):
            continue
        for lower, upper in zip(rows, rows[1:]):
            label = f"{part}: {lower.get('id')} -> {upper.get('id')}"
            if float(upper.get("hp_bonus", 0)) <= float(lower.get("hp_bonus", 0)):
                v.err(f"{label}: hp_bonus debe subir con el tier")
            if int(upper.get("price", 0)) <= int(lower.get("price", 0)):
                v.err(f"{label}: price debe subir con el tier")
            if float(upper.get("skill_penalty", 0)) > float(lower.get("skill_penalty", 0)):
                v.err(f"{label}: skill_penalty no debe subir con el tier")
            if float(upper.get("strength_factor", 1)) < float(lower.get("strength_factor", 1)):
                v.err(f"{label}: strength_factor no debe bajar con el tier")
            if float(upper.get("move_factor", 1)) < float(lower.get("move_factor", 1)):
                v.err(f"{label}: move_factor no debe bajar con el tier")

    # --- simetria izquierda/derecha ---------------------------------------
    for left, right in MIRROR:
        for tier in TIERS:
            a = by_key.get((left, tier))
            b = by_key.get((right, tier))
            if not a or not b:
                continue
            for field in ("hp_bonus", "strength_factor", "move_factor",
                          "skill_penalty", "price", "price_mult", "weight_kg"):
                if a.get(field) != b.get(field):
                    v.err(f"{tier}: {left} y {right} difieren en {field} "
                          f"({a.get(field)} != {b.get(field)})")


def reject_constant(name: str):
    raise ValueError(f"constante no JSON: {name}")


def load_deps(root: Path, v: Validator):
    economy_doc = load_json(root / "game" / "data" / "economy.json", v, "economy")
    body_doc = load_json(root / "game" / "data" / "body_parts.json", v, "body_parts")
    skills_doc = load_json(root / "game" / "data" / "skills.json", v, "skills")
    if economy_doc is None or body_doc is None or skills_doc is None:
        return None
    economy = economy_doc.get("items") if isinstance(economy_doc, dict) else None
    body_parts = body_doc.get("parts") if isinstance(body_doc, dict) else None
    skills = skills_doc.get("skills") if isinstance(skills_doc, dict) else None
    if not isinstance(economy, list) or not economy:
        v.err("economy.json no trae una lista 'items' no vacia")
        return None
    if not isinstance(body_parts, list) or not body_parts:
        v.err("body_parts.json no trae una lista 'parts' no vacia")
        return None
    if not isinstance(skills, list) or not skills:
        v.err("skills.json no trae una lista 'skills' no vacia")
        return None
    return economy, body_parts, skills


def run_self_test(doc: dict, deps, root: Path, input_path: Path) -> int:
    """Mutaciones controladas: cada una DEBE producir al menos un error."""
    total = 0
    passed = 0

    def expect_error(name: str, mutate) -> None:
        nonlocal total, passed
        total += 1
        broken = copy.deepcopy(doc)
        mutate(broken)
        v = Validator()
        validate(broken, *deps, v)
        ok = bool(v.errors)
        passed += 1 if ok else 0
        first = v.errors[0] if v.errors else "sin errores"
        print(f"  {'OK ' if ok else 'MAL'} {name}: {first}")

    def entry(doc_mut: dict, eid: str) -> dict:
        for e in doc_mut["entries"]:
            if e.get("id") == eid:
                return e
        raise KeyError(eid)

    print("== negativos ==")
    expect_error("hp_bonus fuera de rango",
                 lambda d: entry(d, "scrap_left_arm").__setitem__("hp_bonus", 9.0))
    expect_error("id repetido",
                 lambda d: entry(d, "industrial_left_arm").__setitem__(
                     "id", "scrap_left_arm"))
    expect_error("protesis de brazo en la pierna",
                 lambda d: entry(d, "scrap_left_arm").__setitem__("part", "left_leg"))
    expect_error("precio que no cuadra con el ancla",
                 lambda d: entry(d, "military_left_leg").__setitem__("price", 999))
    expect_error("skill de ingenieria inexistente",
                 lambda d: d["meta"].__setitem__("skill_id", "no_existe"))
    expect_error("parte no amputable (chest)",
                 lambda d: d["parts"].append("chest"))
    expect_error("penalizacion fuera de rango",
                 lambda d: entry(d, "scrap_right_leg").__setitem__("skill_penalty", 0.9))
    expect_error("tier sin rango unico",
                 lambda d: d["tiers"][2].__setitem__("rank", 2))
    expect_error("marca real en el nombre",
                 lambda d: entry(d, "scrap_right_arm").__setitem__(
                     "name", "Brazo Bosch (derecho)"))
    expect_error("monotonia rota (militar mas barata)",
                 lambda d: (entry(d, "military_right_arm").__setitem__("price", 600),
                            entry(d, "military_right_arm").__setitem__("price_mult", 1.2)))
    expect_error("parte inventada en body_parts",
                 lambda d: d["parts"].__setitem__(0, "left_fin"))
    expect_error("NaN en hp_bonus",
                 lambda d: entry(d, "industrial_right_leg").__setitem__(
                     "hp_bonus", float("nan")))
    expect_error("falta la lista de tiers", lambda d: d.pop("tiers"))

    total += 1
    missing = root / "game" / "data" / "__no_existe_prosthetics__.json"
    rc = main(["--input", str(missing), "--quiet"])
    ok = rc == 2
    passed += 1 if ok else 0
    print(f"  {'OK ' if ok else 'MAL'} archivo inexistente -> exit {rc} (esperado 2)")

    print(f"\n== NEGATIVOS {'OK' if passed == total else 'MAL'} "
          f"({passed}/{total}) ==  -> {input_path.name}")
    return 0 if passed == total else 1


def main(argv: list[str] | None = None) -> int:
    root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input", type=Path,
                        default=root / "game" / "data" / "prosthetics.json")
    parser.add_argument("--self-test", action="store_true",
                        help="prueba 13 mutaciones + archivo inexistente")
    parser.add_argument("--quiet", action="store_true", help="no imprime el resumen")
    args = parser.parse_args(argv)

    if not args.input.exists():
        print(f"ERROR: no existe {args.input}", file=sys.stderr)
        return 2
    text = args.input.read_text(encoding="utf-8")
    try:
        doc = json.loads(text, parse_constant=reject_constant)
    except (ValueError, OSError) as exc:
        print(f"ERROR: {args.input} no es JSON valido: {exc}", file=sys.stderr)
        return 1

    v = Validator()
    deps = load_deps(root, v)
    if deps is None:
        for error in v.errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1
    validate(doc, *deps, v)

    if args.self_test and not v.errors:
        return run_self_test(doc, deps, root, args.input)

    if not args.quiet and isinstance(doc, dict):
        entries = doc.get("entries") or []
        parts = doc.get("parts") or []
        tiers = doc.get("tiers") or []
        prices = sorted({e.get("price") for e in entries
                         if isinstance(e, dict) and is_int(e.get("price"))})
        print(f"protesis: {len(entries)} | partes: {len(parts)} | tiers: {len(tiers)}")
        print(f"  precios: {prices} "
              f"(ancla {doc.get('meta', {}).get('anchor', {}).get('item')} "
              f"{doc.get('meta', {}).get('anchor', {}).get('base_value')})")
        for part in parts:
            rows = [e for e in entries if isinstance(e, dict) and e.get("part") == part]
            rows.sort(key=lambda e: e.get("price", 0))
            print(f"  {part}: " + ", ".join(
                f"{e.get('id')} hp+{e.get('hp_bonus')} {e.get('price')}" for e in rows))

    for warning in v.warnings:
        print(f"AVISO: {warning}")
    for error in v.errors:
        print(f"ERROR: {error}", file=sys.stderr)

    if v.errors:
        print(f"\n== PROTESIS MAL: {len(v.errors)} error(es), "
              f"{len(v.warnings)} aviso(s) ==", file=sys.stderr)
        return 1
    print(f"\n== PROTESIS OK == ({len(v.warnings)} aviso(s))")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
