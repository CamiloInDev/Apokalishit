#!/usr/bin/env python3
"""export_constants_json.py - constantes de combate medidas (type_27) a JSON.

`type_27` es el registro unico ``GLOBAL CONSTANTS`` de gamedata.base. De ahi
salen los numeros que usa el modelo de dano de `game/scripts/damage.gd`:

    cut damage 1 / 99          20 / 100   (dano base por skill)
    blunt damage 1 / 99        20 / 100
    damage multiplier          0.75       (escala global)
    damage resistance min/max  -0.5 / 0.5 (limites de resistencia)
    pierce damage multiplier   1.0
    unarmed damage mult        1.5
    base block chance          70
    block +/- por 10 niveles   12 / 15
    weight strength diff 1x    20
    weight strength diff max   1.0
    encumbrance base           15

Solo se exportan estos campos, no la tabla entera: cada numero que consume el
juego tiene que poder rastrearse hasta su campo del FCS.

Uso:
    python scripts/export_constants_json.py
"""
from __future__ import annotations

import csv
import json
import sys
from pathlib import Path

# clave en el JSON -> (campo del FCS, grupo, descripcion)
FIELDS = {
    "cut_damage_1": ("float.cut damage 1", "damage", "dano de corte a skill 1"),
    "cut_damage_99": ("float.cut damage 99", "damage", "dano de corte a skill 99"),
    "blunt_damage_1": ("float.blunt damage 1", "damage", "dano contundente a skill 1"),
    "blunt_damage_99": ("float.blunt damage 99", "damage", "dano contundente a skill 99"),
    "damage_multiplier": ("float.damage multiplier", "damage", "escala global del dano"),
    "resistance_min": ("float.damage resistance min", "damage", "resistencia minima"),
    "resistance_max": ("float.damage resistance max", "damage", "resistencia maxima"),
    "pierce_multiplier": ("float.pierce damage multiplier", "damage", "multiplicador de penetracion"),
    "unarmed_multiplier": ("float.unarmed damage mult", "damage", "multiplicador sin arma"),
    "base_block_chance": ("float.base block chance", "block", "probabilidad base de bloqueo"),
    "block_per_10_up": ("float.block chance increase per 10levels", "block", "bloqueo por 10 niveles a favor"),
    "block_per_10_down": ("float.block chance reduction per 10levels", "block", "bloqueo por 10 niveles en contra"),
    "weight_strength_1x": ("long.weight strength diff 1x", "encumbrance", "peso por punto de fuerza"),
    "weight_strength_max": ("float.weight strength diff max", "encumbrance", "tope del penalizador de peso"),
    "encumbrance_base": ("float.encumbrance base", "encumbrance", "carga base"),
}


def to_number(raw: str):
    try:
        value = float(raw)
    except (TypeError, ValueError):
        return None
    return int(value) if value.is_integer() and abs(value) < 1e9 else round(value, 6)


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    src = root / "re" / "kenshi" / "dumps" / "type_27.csv"
    dst = root / "game" / "data" / "constants.json"
    if not src.exists():
        print(f"falta {src}", file=sys.stderr)
        return 2

    with src.open(encoding="utf-8", newline="") as fh:
        rows = list(csv.DictReader(fh))
    if len(rows) != 1:
        print(f"se esperaba 1 fila GLOBAL CONSTANTS, hay {len(rows)}", file=sys.stderr)
        return 2
    row = rows[0]

    groups: dict[str, dict] = {}
    source: dict[str, str] = {}
    missing = []
    for key, (field, group, _desc) in FIELDS.items():
        if field not in row:
            missing.append(field)
            continue
        value = to_number(row[field])
        if value is None:
            missing.append(field)
            continue
        groups.setdefault(group, {})[key] = value
        source[key] = field
    if missing:
        print("faltan campos: " + ", ".join(missing), file=sys.stderr)
        return 1

    out = {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_constants_json.py",
            "source": "re/kenshi/dumps/type_27.csv (typecode 27 = GLOBAL CONSTANTS, 110-gamedata.quack)",
            "status": "medido",
            "notes": [
                "solo constantes globales; la formula que las combina es una hipotesis",
                "ver docs/m1-dano.md y game/scripts/damage.gd",
            ],
        },
        "source_fields": source,
        **groups,
    }
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"constantes -> {dst}")
    for group, values in groups.items():
        print(f"  {group}: " + ", ".join(f"{k}={v}" for k, v in values.items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
