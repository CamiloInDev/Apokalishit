#!/usr/bin/env python3
"""export_combat_json.py - convierte combat_timings.csv a combat.json (Godot).

Cada tecnica queda con sus fases en segundos, lista para la maquina de estados:

    windup   : [0, hesitate_s]
    swing    : [hesitate_s, impact_s]
    impact   : impact_s
    clash    : blocked_impact_s   (si el rival bloquea)
    recovery : [impact_s, playback_s]
    cancel   : acceptable_end_s
    events   : [{name, time_s, pct}]
    limbs    : [limb 1, limb 2]   (0..4; 4 = sin parte concreta)

`limbs` es el campo `long.limb N` de la variante N de la tecnica
(`COMBAT_TECHNIQUE`, registro de 20 bytes por variante; medido por el carril X,
`docs/m1-formula-ghidra-3.md` §3.2). El motor NO tira dados para elegir parte:
pasa ese `limb` al resolutor del golpeado. Nuestro mapeo `limb -> parte` es
DERIVADO (ver `game/scripts/combat_data.gd`), no medido.

Uso:

    python scripts/export_combat_json.py
    python scripts/export_combat_json.py --dumps "C:/otro/worktree/re/kenshi/dumps"
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from pathlib import Path

EVENT_RE = re.compile(r"(.+?)@([\d.]+)s\(([\d.]+)g?%\)")

# `limb` sin parte concreta: el loader pone 4 por defecto (X §3.2).
NO_LIMB = 4


def parse_events(raw: str) -> list[dict]:
    out = []
    for part in (raw or "").split(";"):
        m = EVENT_RE.match(part.strip())
        if m:
            out.append({"name": m.group(1).strip(),
                        "time_s": round(float(m.group(2)), 3),
                        "pct": float(m.group(3))})
    return out


def limb(raw: str) -> int:
    """`long.limb N` acotado a 0..4; vacio o invalido = 4 (sin parte)."""
    try:
        value = int(float(raw))
    except (TypeError, ValueError):
        return NO_LIMB
    return value if 0 <= value <= NO_LIMB else NO_LIMB


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dumps", type=Path, default=None,
                    help="carpeta con combat_timings.csv (por defecto re/kenshi/dumps)")
    args = ap.parse_args()

    root = Path(__file__).resolve().parent.parent
    dumps = args.dumps if args.dumps else root / "re" / "kenshi" / "dumps"
    src = dumps / "combat_timings.csv"
    dst = root / "game" / "data" / "combat.json"
    if not src.exists():
        print(f"falta {src}", file=sys.stderr)
        return 2

    techs = []
    with src.open(encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            if row.get("anim_found") != "si":
                continue

            def f(k: str) -> float:
                try:
                    return float(row[k])
                except (TypeError, ValueError, KeyError):
                    return 0.0

            tech = {
                "id": row["technique"],
                "kind": row["kind"],
                "animation": row["animation"],
                "playback_s": f("playback_s"),
                "phases": {
                    "hesitate_s": f("hesitate_s"),
                    "impact_s": f("impact_s"),
                    "impact2_s": f("impact2_s"),
                    "clash_s": f("blocked_impact_s"),
                    "cancel_after_s": f("acceptable_end_s"),
                },
                "events": parse_events(row.get("events", "")),
                "combo_hits": int(f("num_techniques") or 1),
                "power": [int(f("power_1") or 100), int(f("power_2") or 100)],
                "directions": [row.get("direction_1", ""), row.get("direction_2", "")],
                "limbs": [limb(row.get("limb_1", "")), limb(row.get("limb_2", ""))],
                "distance": f("attack_distance"),
                "distance_static": f("attack_distance_static"),
                "chance": f("chance"),
                "min_skill": f("min_skill"),
                "max_skill": f("max_skill"),
                "weapons": [w for w in ("katanas", "sabre", "blunt", "hackers", "heavy", "polearm", "unarmed")
                            if row.get(w) in ("1", "True")],
                "flags": {
                    "one_handed": row.get("one_handed") == "1",
                    "gains_ground": row.get("gains_ground") == "1",
                    "low_strike": row.get("low_strike") == "1",
                },
            }
            techs.append(tech)

    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(techs, indent=1, ensure_ascii=False), encoding="utf-8")
    print(f"{len(techs)} tecnicas -> {dst}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
