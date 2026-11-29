#!/usr/bin/env python3
"""validate_theme.py - valida game/data/world_theme.json (biblia del mundo propio, M3).

Comprueba, sin dependencias externas:

    * forma del documento y de `meta` (version, fuente, legal, vocabularios).
    * regiones: ids unicos, color y acento #RRGGBB, clima, terreno, recursos,
      peligros y tags; al menos 6 regiones.
    * facciones: 8..32, ids unicos y slug ASCII, nombre unico, region existente,
      2..4 colores, ethos/taboo/silhouette/simbolo, economia y tags.
    * `gear`: armas y armadura, 1..5 por lista, sin repetidos.
    * `doctrine`: aggression/block/feint/morale/retreat enteros 0..100 y `group`
      dentro de la tabla de tacticas.
    * `skill_preset`: existe en game/data/stat_presets.json.
    * relaciones reciprocas, sin auto-relacion y dentro del vocabulario.
    * colores unicos en todo el tema (regiones + facciones).
    * cada region tiene al menos una faccion.
    * tipos de asentamiento: ids unicos, nombre y tags.
    * 18 casos negativos sobre copias en memoria.

Salida: resumen y exit 0 si todo esta bien, 1 si hay errores, 2 si falta un
archivo o el JSON no parsea. Los mensajes son ASCII (solo ids), aunque el JSON
use UTF-8 con acentos.

Uso:
    python scripts/validate_theme.py
    python scripts/validate_theme.py ruta\\world_theme.json
    python scripts/validate_theme.py --no-selftest
"""
from __future__ import annotations

import argparse
import copy
import json
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_THEME = ROOT / "game" / "data" / "world_theme.json"
PRESETS = ROOT / "game" / "data" / "stat_presets.json"

ID_RE = re.compile(r"^[a-z][a-z0-9_]*$")
HEX_RE = re.compile(r"^#[0-9A-F]{6}$")

RELATIONS = ("ally", "trade", "neutral", "rival", "enemy")
GROUP_TACTICS = ("solo", "pair", "squad", "line", "wall", "swarm", "charge", "siege", "ambush")
DOCTRINE_KEYS = ("aggression", "block", "feint", "morale", "retreat", "group")

REGION_KEYS = {"id", "name", "color", "accent", "climate", "terrain", "resources", "dangers", "tags"}
FACTION_KEYS = {"id", "name", "region", "colors", "ethos", "taboo", "economy", "gear",
                "doctrine", "skill_preset", "relations", "tags", "silhouette", "symbol"}
GEAR_KEYS = {"weapons", "armor"}
SETTLEMENT_KEYS = {"id", "name", "tags"}
META_KEYS = {"version", "id", "name", "fecha", "generated_by", "fuente", "legal",
             "rules", "relations", "group_tactics", "doctrine_range",
             "faction_ceiling", "counts", "notes"}

MIN_REGIONS = 6
MIN_FACTIONS = 8
MAX_FACTIONS = 32
MIN_SETTLEMENTS = 4
MIN_COLORS = 2
MAX_COLORS = 4

MIN_LEN = {"ethos": 20, "taboo": 20, "silhouette": 25, "symbol": 10, "climate": 15}


class Checker:
    def __init__(self) -> None:
        self.errors: list[str] = []

    def fail(self, where: str, msg: str) -> None:
        self.errors.append(f"{where}: {msg}")

    # -- helpers -----------------------------------------------------------
    @staticmethod
    def _str_list(value: object) -> bool:
        return (isinstance(value, list)
                and all(isinstance(v, str) and v.strip() for v in value))

    def list_field(self, where: str, key: str, value: object,
                   lo: int, hi: int) -> list[str]:
        if not self._str_list(value):
            self.fail(where, f"{key} debe ser una lista de cadenas no vacias")
            return []
        items = list(value)
        dups = sorted({v for v in items if items.count(v) > 1})
        if dups:
            self.fail(where, f"{key} tiene repetidos: {dups}")
        if not (lo <= len(items) <= hi):
            self.fail(where, f"{key} debe tener {lo}..{hi} elementos (tiene {len(items)})")
        return items

    # -- top level ---------------------------------------------------------
    def check_top(self, data: object) -> dict:
        if not isinstance(data, dict):
            self.fail("raiz", "el JSON debe ser un objeto")
            return {}
        for key in ("meta", "regions", "factions", "settlement_types"):
            if key not in data:
                self.fail("raiz", f"falta la clave obligatoria '{key}'")
        meta = data.get("meta")
        if not isinstance(meta, dict):
            self.fail("meta", "debe ser un objeto")
        if not isinstance(data.get("regions"), list) or not data.get("regions"):
            self.fail("regions", "debe ser una lista no vacia")
        if not isinstance(data.get("factions"), list) or not data.get("factions"):
            self.fail("factions", "debe ser una lista no vacia")
        if not isinstance(data.get("settlement_types"), list) or not data.get("settlement_types"):
            self.fail("settlement_types", "debe ser una lista no vacia")
        return data

    def check_meta(self, meta: object, counts: dict) -> None:
        if not isinstance(meta, dict):
            return
        missing = META_KEYS - set(meta)
        extra = set(meta) - META_KEYS
        if missing:
            self.fail("meta", f"faltan claves: {sorted(missing)}")
        if extra:
            self.fail("meta", f"claves no declaradas: {sorted(extra)}")
        version = meta.get("version")
        if isinstance(version, bool) or not isinstance(version, int) or version < 1:
            self.fail("meta.version", "debe ser un entero >= 1")
        for key in ("id", "name", "fecha", "generated_by", "fuente", "legal"):
            if not isinstance(meta.get(key), str) or not meta.get(key, "").strip():
                self.fail(f"meta.{key}", "debe ser una cadena no vacia")
        if meta.get("relations") != list(RELATIONS):
            self.fail("meta.relations", f"debe declarar exactamente {list(RELATIONS)}")
        if meta.get("group_tactics") != list(GROUP_TACTICS):
            self.fail("meta.group_tactics", f"debe declarar exactamente {list(GROUP_TACTICS)}")
        rng = meta.get("doctrine_range")
        if rng != [0, 100]:
            self.fail("meta.doctrine_range", "debe ser [0, 100]")
        ceiling = meta.get("faction_ceiling")
        if isinstance(ceiling, bool) or not isinstance(ceiling, int) or ceiling < 20:
            self.fail("meta.faction_ceiling", "debe ser un entero >= 20 (esquema para 20+)")
        elif ceiling < counts.get("factions", 0):
            self.fail("meta.faction_ceiling", "no puede ser menor que las facciones actuales")
        rules = meta.get("rules")
        if not self._str_list(rules) or not rules:
            self.fail("meta.rules", "debe ser una lista de reglas no vacia")
        notes = meta.get("notes")
        if not self._str_list(notes):
            self.fail("meta.notes", "debe ser una lista de cadenas (puede estar vacia)")
        declared = meta.get("counts")
        if not isinstance(declared, dict):
            self.fail("meta.counts", "debe ser un objeto")
        else:
            for key in ("regions", "factions", "settlement_types"):
                if declared.get(key) != counts.get(key):
                    self.fail("meta.counts", f"{key}={declared.get(key)!r} no cuadra con {counts.get(key)!r}")

    # -- regions -----------------------------------------------------------
    def check_region(self, idx: int, region: object) -> str | None:
        where = f"regions[{idx}]"
        if not isinstance(region, dict):
            self.fail(where, "debe ser un objeto")
            return None
        rid = region.get("id")
        if isinstance(rid, str) and rid:
            where = f"regions[{idx}] '{rid}'"
        missing = REGION_KEYS - set(region)
        extra = set(region) - REGION_KEYS
        if missing:
            self.fail(where, f"faltan campos: {sorted(missing)}")
        if extra:
            self.fail(where, f"campos no declarados: {sorted(extra)}")
        if not isinstance(rid, str) or not ID_RE.match(rid or ""):
            self.fail(where, "id debe ser snake_case ASCII (a-z, 0-9, _)")
        if not isinstance(region.get("name"), str) or len(region.get("name", "").strip()) < 3:
            self.fail(where, "name debe ser una cadena de >= 3 caracteres")
        for key in ("color", "accent"):
            val = region.get(key)
            if not isinstance(val, str) or not HEX_RE.match(val):
                self.fail(where, f"{key} debe ser #RRGGBB en mayusculas")
        if region.get("color") == region.get("accent"):
            self.fail(where, "color y accent no pueden ser iguales")
        climate = region.get("climate")
        if not isinstance(climate, str) or len(climate.strip()) < MIN_LEN["climate"]:
            self.fail(where, "climate debe describir el clima (>= 15 chars)")
        self.list_field(where, "terrain", region.get("terrain"), 1, 6)
        self.list_field(where, "resources", region.get("resources"), 2, 8)
        self.list_field(where, "dangers", region.get("dangers"), 2, 8)
        self.list_field(where, "tags", region.get("tags"), 2, 6)
        return rid if isinstance(rid, str) else None

    # -- factions ----------------------------------------------------------
    def check_faction(self, idx: int, faction: object,
                      region_ids: set[str], preset_ids: set[str]) -> str | None:
        where = f"factions[{idx}]"
        if not isinstance(faction, dict):
            self.fail(where, "debe ser un objeto")
            return None
        fid = faction.get("id")
        if isinstance(fid, str) and fid:
            where = f"factions[{idx}] '{fid}'"
        missing = FACTION_KEYS - set(faction)
        extra = set(faction) - FACTION_KEYS
        if missing:
            self.fail(where, f"faltan campos: {sorted(missing)}")
        if extra:
            self.fail(where, f"campos no declarados: {sorted(extra)}")
        if not isinstance(fid, str) or not ID_RE.match(fid or ""):
            self.fail(where, "id debe ser snake_case ASCII (a-z, 0-9, _)")
        if not isinstance(faction.get("name"), str) or len(faction.get("name", "").strip()) < 4:
            self.fail(where, "name debe ser una cadena de >= 4 caracteres")
        region = faction.get("region")
        if region not in region_ids:
            self.fail(where, f"region '{region}' no existe en regions[]")

        colors = faction.get("colors")
        if not isinstance(colors, list):
            self.fail(where, "colors debe ser una lista")
        else:
            if not (MIN_COLORS <= len(colors) <= MAX_COLORS):
                self.fail(where, f"colors debe tener {MIN_COLORS}..{MAX_COLORS} colores")
            if len(set(colors)) != len(colors):
                self.fail(where, "colors tiene colores repetidos")
            for c in colors:
                if not isinstance(c, str) or not HEX_RE.match(c):
                    self.fail(where, f"color invalido {c!r} (usa #RRGGBB)")

        for key in ("ethos", "taboo", "silhouette", "symbol"):
            val = faction.get(key)
            if not isinstance(val, str) or len(val.strip()) < MIN_LEN[key]:
                self.fail(where, f"{key} debe ser texto de >= {MIN_LEN[key]} caracteres")
        self.list_field(where, "economy", faction.get("economy"), 1, 5)
        self.list_field(where, "tags", faction.get("tags"), 2, 6)

        gear = faction.get("gear")
        if not isinstance(gear, dict):
            self.fail(where, "gear debe ser un objeto")
        else:
            if set(gear) != GEAR_KEYS:
                self.fail(where, "gear debe tener exactamente weapons y armor")
            self.list_field(where, "gear.weapons", gear.get("weapons"), 1, 5)
            self.list_field(where, "gear.armor", gear.get("armor"), 1, 5)

        doctrine = faction.get("doctrine")
        if not isinstance(doctrine, dict):
            self.fail(where, "doctrine debe ser un objeto")
        elif set(doctrine) != set(DOCTRINE_KEYS):
            self.fail(where, f"doctrine debe tener exactamente {list(DOCTRINE_KEYS)}")
        else:
            for key in ("aggression", "block", "feint", "morale", "retreat"):
                val = doctrine.get(key)
                if isinstance(val, bool) or not isinstance(val, int):
                    self.fail(where, f"doctrine.{key} debe ser un entero")
                elif not (0 <= val <= 100):
                    self.fail(where, f"doctrine.{key}={val} fuera de 0..100")
            group = doctrine.get("group")
            if group not in GROUP_TACTICS:
                self.fail(where, f"doctrine.group '{group}' no esta en {list(GROUP_TACTICS)}")

        preset = faction.get("skill_preset")
        if not isinstance(preset, str) or preset not in preset_ids:
            self.fail(where, f"skill_preset '{preset}' no existe en stat_presets.json")

        rel = faction.get("relations")
        if not isinstance(rel, dict):
            self.fail(where, "relations debe ser un objeto")
        else:
            if len(rel) < 2:
                self.fail(where, "relations debe declarar al menos 2 facciones")
            for other, kind in rel.items():
                if other == fid:
                    self.fail(where, "se relaciona consigo misma")
                if kind not in RELATIONS:
                    self.fail(where, f"relacion '{kind}' no esta en {list(RELATIONS)}")
        return fid if isinstance(fid, str) else None

    def check_relations(self, factions: dict[str, dict]) -> int:
        pairs = 0
        for a, fa in factions.items():
            rel = fa.get("relations")
            if not isinstance(rel, dict):
                continue
            for b, kind in rel.items():
                if b not in factions:
                    self.fail(f"facciones '{a}'", f"relacion con '{b}', que no existe")
                    continue
                other = factions[b].get("relations")
                if not isinstance(other, dict):
                    self.fail(f"facciones '{b}'", "relations no es un objeto")
                    continue
                if other.get(a) != kind:
                    self.fail(f"relaciones '{a}'<->'{b}'",
                              f"asimetrica: '{a}' dice '{kind}' y '{b}' dice {other.get(a)!r}")
                if a < b:
                    pairs += 1
        return pairs

    def check_colors(self, regions: list, factions: list) -> list[str]:
        hexes: list[tuple[str, str]] = []
        for r in regions:
            if isinstance(r, dict):
                for key in ("color", "accent"):
                    if isinstance(r.get(key), str):
                        hexes.append((r[key], f"region '{r.get('id')}'.{key}"))
        for f in factions:
            if isinstance(f, dict) and isinstance(f.get("colors"), list):
                for i, c in enumerate(f["colors"]):
                    if isinstance(c, str):
                        hexes.append((c, f"faccion '{f.get('id')}'.colors[{i}]"))
        counter = Counter(h for h, _ in hexes)
        for h, n in counter.items():
            if n > 1:
                owners = sorted(o for hh, o in hexes if hh == h)
                self.fail("colores", f"{h} repetido en {owners}")
        return [h for h, _ in hexes]

    # -- settlement types --------------------------------------------------
    def check_settlement(self, idx: int, item: object) -> str | None:
        where = f"settlement_types[{idx}]"
        if not isinstance(item, dict):
            self.fail(where, "debe ser un objeto")
            return None
        sid = item.get("id")
        if isinstance(sid, str) and sid:
            where = f"settlement_types[{idx}] '{sid}'"
        missing = SETTLEMENT_KEYS - set(item)
        extra = set(item) - SETTLEMENT_KEYS
        if missing:
            self.fail(where, f"faltan campos: {sorted(missing)}")
        if extra:
            self.fail(where, f"campos no declarados: {sorted(extra)}")
        if not isinstance(sid, str) or not ID_RE.match(sid or ""):
            self.fail(where, "id debe ser snake_case ASCII")
        if not isinstance(item.get("name"), str) or len(item.get("name", "").strip()) < 3:
            self.fail(where, "name debe ser una cadena de >= 3 caracteres")
        self.list_field(where, "tags", item.get("tags"), 2, 6)
        return sid if isinstance(sid, str) else None


def run_checks(data: dict, preset_ids: set[str]) -> tuple[Checker, dict]:
    ck = Checker()
    data = ck.check_top(data)
    regions = data.get("regions") if isinstance(data.get("regions"), list) else []
    factions = data.get("factions") if isinstance(data.get("factions"), list) else []
    settlements = data.get("settlement_types") if isinstance(data.get("settlement_types"), list) else []

    counts = {"regions": len(regions), "factions": len(factions),
              "settlement_types": len(settlements)}
    ck.check_meta(data.get("meta"), counts)

    if len(regions) < MIN_REGIONS:
        ck.fail("regions", f"debe haber al menos {MIN_REGIONS} regiones (hay {len(regions)})")
    if len(factions) < MIN_FACTIONS:
        ck.fail("factions", f"debe haber al menos {MIN_FACTIONS} facciones (hay {len(factions)})")
    if len(factions) > MAX_FACTIONS:
        ck.fail("factions", f"el esquema admite como maximo {MAX_FACTIONS} facciones (hay {len(factions)})")
    if len(settlements) < MIN_SETTLEMENTS:
        ck.fail("settlement_types", f"debe haber al menos {MIN_SETTLEMENTS} tipos (hay {len(settlements)})")

    region_ids: set[str] = set()
    region_names: set[str] = set()
    for i, r in enumerate(regions):
        rid = ck.check_region(i, r)
        if rid is None:
            continue
        if rid in region_ids:
            ck.fail(f"regions[{i}]", f"id duplicado: '{rid}'")
            continue
        region_ids.add(rid)
        name = r.get("name")
        if isinstance(name, str):
            key = name.casefold()
            if key in region_names:
                ck.fail(f"regions[{i}]", f"name duplicado: '{name}'")
            region_names.add(key)

    faction_ids: set[str] = set()
    faction_names: set[str] = set()
    faction_by_id: dict[str, dict] = {}
    for i, f in enumerate(factions):
        fid = ck.check_faction(i, f, region_ids, preset_ids)
        if fid is None:
            continue
        if fid in faction_ids:
            ck.fail(f"factions[{i}]", f"id duplicado: '{fid}'")
            continue
        faction_ids.add(fid)
        faction_by_id[fid] = f
        name = f.get("name")
        if isinstance(name, str):
            key = name.casefold()
            if key in faction_names:
                ck.fail(f"factions[{i}]", f"name duplicado: '{name}'")
            faction_names.add(key)

    pairs = ck.check_relations(faction_by_id)
    ck.check_colors(regions, factions)

    covered = {f.get("region") for f in factions if isinstance(f, dict) and f.get("region") in region_ids}
    for rid in sorted(region_ids - covered):
        ck.fail("regions", f"la region '{rid}' no tiene ninguna faccion")

    settlement_ids: set[str] = set()
    for i, s in enumerate(settlements):
        sid = ck.check_settlement(i, s)
        if sid is None:
            continue
        if sid in settlement_ids:
            ck.fail(f"settlement_types[{i}]", f"id duplicado: '{sid}'")
            continue
        settlement_ids.add(sid)

    return ck, {"pairs": pairs}


def load_presets() -> set[str] | None:
    if not PRESETS.is_file():
        print(f"ERROR: no existe {PRESETS}", file=sys.stderr)
        return None
    try:
        data = json.loads(PRESETS.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: stat_presets.json invalido: {exc}", file=sys.stderr)
        return None
    presets = data.get("presets") if isinstance(data, dict) else None
    if not isinstance(presets, list):
        print("ERROR: stat_presets.json sin lista 'presets'", file=sys.stderr)
        return None
    return {p.get("id") for p in presets if isinstance(p, dict) and isinstance(p.get("id"), str)}


# -- casos negativos -------------------------------------------------------

def mut_duplicate_region_id(d: dict) -> None:
    d["regions"][1]["id"] = d["regions"][0]["id"]


def mut_duplicate_faction_id(d: dict) -> None:
    d["factions"][1]["id"] = d["factions"][0]["id"]


def mut_bad_hex(d: dict) -> None:
    d["factions"][0]["colors"][0] = "#GGGGGG"


def mut_too_few_colors(d: dict) -> None:
    d["factions"][0]["colors"] = [d["factions"][0]["colors"][0]]


def mut_duplicate_color(d: dict) -> None:
    d["factions"][1]["colors"][0] = d["factions"][0]["colors"][0]


def mut_unknown_region(d: dict) -> None:
    d["factions"][0]["region"] = "atlantida"


def mut_unknown_skill_preset(d: dict) -> None:
    d["factions"][0]["skill_preset"] = "preset_que_no_existe"


def mut_doctrine_range(d: dict) -> None:
    d["factions"][0]["doctrine"]["aggression"] = 101


def mut_doctrine_missing(d: dict) -> None:
    d["factions"][0]["doctrine"].pop("block")


def mut_group_tactic(d: dict) -> None:
    d["factions"][0]["doctrine"]["group"] = "phalanx"


def mut_asymmetric(d: dict) -> None:
    a = d["factions"][0]
    other = next(iter(a["relations"]))
    peer = next(f for f in d["factions"] if f["id"] == other)
    peer["relations"].pop(a["id"])


def mut_self_relation(d: dict) -> None:
    f = d["factions"][0]
    f["relations"][f["id"]] = "ally"


def mut_unknown_relation(d: dict) -> None:
    d["factions"][0]["relations"]["fantasma"] = "ally"


def mut_uncovered_region(d: dict) -> None:
    for f in d["factions"]:
        if f.get("region") == "pacifico":
            f["region"] = "andina"


def mut_too_few_factions(d: dict) -> None:
    keep = d["factions"][:7]
    ids = {f["id"] for f in keep}
    for f in keep:
        f["relations"] = {k: v for k, v in f["relations"].items() if k in ids}
    d["factions"] = keep


def mut_duplicate_settlement(d: dict) -> None:
    d["settlement_types"][1]["id"] = d["settlement_types"][0]["id"]


def mut_empty_gear(d: dict) -> None:
    d["factions"][0]["gear"]["weapons"] = []


def mut_bad_meta_relations(d: dict) -> None:
    d["meta"]["relations"] = ["amigo"]


NEGATIVES = [
    ("region_id_duplicado", mut_duplicate_region_id),
    ("faccion_id_duplicado", mut_duplicate_faction_id),
    ("color_hex_invalido", mut_bad_hex),
    ("menos_de_dos_colores", mut_too_few_colors),
    ("color_repetido", mut_duplicate_color),
    ("region_inexistente", mut_unknown_region),
    ("skill_preset_inexistente", mut_unknown_skill_preset),
    ("doctrine_fuera_de_rango", mut_doctrine_range),
    ("doctrine_sin_clave", mut_doctrine_missing),
    ("tactica_invalida", mut_group_tactic),
    ("relacion_asimetrica", mut_asymmetric),
    ("auto_relacion", mut_self_relation),
    ("relacion_a_inexistente", mut_unknown_relation),
    ("region_sin_faccion", mut_uncovered_region),
    ("menos_de_ocho_facciones", mut_too_few_factions),
    ("tipo_asentamiento_duplicado", mut_duplicate_settlement),
    ("gear_vacio", mut_empty_gear),
    ("meta_relations_invalido", mut_bad_meta_relations),
]


def selftest(data: dict, preset_ids: set[str]) -> int:
    failed = 0
    for name, mutate in NEGATIVES:
        probe = copy.deepcopy(data)
        mutate(probe)
        ck, _ = run_checks(probe, preset_ids)
        if not ck.errors:
            print(f"  FALLO selftest: '{name}' no se detecto", file=sys.stderr)
            failed += 1
    return failed


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida game/data/world_theme.json")
    ap.add_argument("path", nargs="?", default=str(DEFAULT_THEME))
    ap.add_argument("--no-selftest", action="store_true", help="omite los casos negativos")
    args = ap.parse_args()

    path = Path(args.path)
    if not path.is_file():
        print(f"ERROR: no existe {path}", file=sys.stderr)
        return 2
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: JSON invalido en {path}: {exc}", file=sys.stderr)
        return 2

    preset_ids = load_presets()
    if preset_ids is None:
        return 2

    ck, _ = run_checks(data, preset_ids)
    regions = data.get("regions") if isinstance(data.get("regions"), list) else []
    factions = data.get("factions") if isinstance(data.get("factions"), list) else []
    settlements = data.get("settlement_types") if isinstance(data.get("settlement_types"), list) else []

    print(f"archivo: {path}")
    print(f"regiones: {len(regions)}   facciones: {len(factions)}   tipos de asentamiento: {len(settlements)}")

    colors = []
    for r in regions:
        if isinstance(r, dict):
            colors += [c for c in (r.get("color"), r.get("accent")) if isinstance(c, str)]
    for f in factions:
        if isinstance(f, dict):
            colors += [c for c in (f.get("colors") or []) if isinstance(c, str)]
    print(f"colores: {len(colors)} ({len(set(colors))} unicos)")

    by_region = Counter(f.get("region") for f in factions if isinstance(f, dict))
    print("facciones por region: " + ", ".join(f"{k}={v}" for k, v in sorted(by_region.items())))

    kinds = Counter()
    pairs = 0
    for f in factions:
        if not isinstance(f, dict):
            continue
        rel = f.get("relations")
        if not isinstance(rel, dict):
            continue
        for other, kind in rel.items():
            kinds[kind] += 1
            if isinstance(f.get("id"), str) and isinstance(other, str) and f["id"] < other:
                pairs += 1
    print(f"relaciones: {pairs} pares  " + ", ".join(f"{k}={kinds[k]}" for k in RELATIONS))

    doctrines = [f.get("doctrine", {}) for f in factions if isinstance(f, dict)]
    if doctrines:
        for key in ("aggression", "block", "feint", "morale", "retreat"):
            vals = [d.get(key) for d in doctrines if isinstance(d.get(key), int) and not isinstance(d.get(key), bool)]
            if vals:
                print(f"  {key:11s} min {min(vals):3d}  media {sum(vals)/len(vals):5.1f}  max {max(vals):3d}")

    negatives = 0 if args.no_selftest else selftest(data, preset_ids)

    if ck.errors:
        print(f"\n== FALLOS: {len(ck.errors)} ==")
        for e in ck.errors:
            print("  - " + e)
        return 1
    if negatives:
        print(f"\n== FALLOS: {negatives} caso(s) negativo(s) sin detectar ==", file=sys.stderr)
        return 1
    if not args.no_selftest:
        print(f"\nselftest: {len(NEGATIVES)} negativos, 0 fallos")
    print("== TEMA OK == world_theme.json valido")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
