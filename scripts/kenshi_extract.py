#!/usr/bin/env python3
"""kenshi_extract.py - vuelca los datos de Kenshi a formatos legibles.

Lee gamedata.base (y opcionalmente .mod) con kenshi-modkit y produce:
    records.jsonl        -> TODOS los registros, una linea por registro
    combat_techniques.csv
    animations.csv       (registros ANIMATION)
    animation_events.csv
    weapons.csv
    items.csv
    stats.csv
    constants.csv
    races.csv

Uso:
    python scripts/kenshi_extract.py <Kenshi>/data/gamedata.base <salida>
    python scripts/kenshi_extract.py <base> <salida> --typecodes 17,24

kenshi-modkit: https://github.com/LucasSKrewer/kenshi-modkit (MIT)
"""
from __future__ import annotations

import csv
import json
import os
import sys
from pathlib import Path

MODKIT = Path(os.environ.get("USERPROFILE", "")) / "rea-tools" / "kenshi-modkit"
if MODKIT.is_dir():
    sys.path.insert(0, str(MODKIT))

import kenshimod as km  # noqa: E402

SECTIONS = ("bool", "float", "long", "vec3", "vec4", "string", "filename")

# typecode -> nombre de archivo (mapa de TYPECODES.md)
EXPORTS = {
    17: "combat_techniques",
    24: "animations",
    105: "animation_events",
    112: "animation_files",
    2: "weapons",
    25: "stats",
    55: "constants",
    0: "characters",
    1: "squads",
    4: "items",
    10: "factions",
    62: "armour",
}


def text(v):
    if isinstance(v, bytes):
        return km.t(v)
    if isinstance(v, (tuple, list)):
        return ";".join(str(x) for x in v)
    return v


def flatten(rec: dict) -> dict:
    row = {"name": text(rec["name"]), "strid": text(rec["strid"]), "typecode": rec["typecode"]}
    for sec in SECTIONS:
        sec_val = rec.get(sec) or {}
        items = sec_val.items() if isinstance(sec_val, dict) else sec_val
        for k, v in items:
            row[f"{sec}.{text(k)}"] = text(v)
    for cat, items in rec.get("extra") or []:
        parts = [f"{text(n)}|{a}|{b_}|{c}" for n, a, b_, c in items]
        if parts:
            row[f"ref.{text(cat)}"] = ";".join(parts)
    return row


def write_csv(rows: list[dict], out: Path) -> None:
    cols: list[str] = []
    for r in rows:
        for k in r:
            if k not in cols:
                cols.append(k)
    with out.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=cols)
        w.writeheader()
        w.writerows(rows)


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    src = Path(sys.argv[1])
    out = Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)

    only = None
    if "--typecodes" in sys.argv:
        only = {int(x) for x in sys.argv[sys.argv.index("--typecodes") + 1].split(",")}

    mod = km.ler(str(src))
    records = mod["records"]
    print(f"{src.name}: {len(records)} registros, filetype {mod.get('type')}")

    # 1) todo
    jsonl = out / "records.jsonl"
    with jsonl.open("w", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(flatten(rec), ensure_ascii=False) + "\n")
    print(f"-> {jsonl}")

    # 2) por tipo
    by_type: dict[int, list[dict]] = {}
    for rec in records:
        if only and rec["typecode"] not in only:
            continue
        by_type.setdefault(rec["typecode"], []).append(flatten(rec))

    for tc, rows in sorted(by_type.items()):
        name = EXPORTS.get(tc, f"type_{tc}")
        write_csv(rows, out / f"{name}.csv")
        print(f"   {name}.csv  ({len(rows)} registros, typecode {tc})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
