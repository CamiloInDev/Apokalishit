#!/usr/bin/env python3
"""export_constants_json.py - constantes de combate medidas (type_27) a JSON.

`type_27` es el registro unico ``GLOBAL CONSTANTS`` de gamedata.base. De ahi
salen los numeros que usa el modelo de dano de `game/scripts/damage.gd`.

El motor **no aplica** `damage multiplier` (0.75) al dano final: lo aplica
**al cargar** el registro, sobre los cuatro topes cut/blunt 1 y 99, sobre el
multiplicador de perforante y sobre `stumble damage max`
(ver `docs/m1-formula-ghidra.md` §3). Por eso el JSON exporta las dos caras:

    *_fcs       valor tal cual esta en el CSV (20 / 100 / 1.0)
    efectivo    valor en memoria tras multiplicar por 0.75 (15 / 75 / 0.75)

y ademas los topes de resistencia de armadura (0.9 corte, 0.8
contundente/perforante) y los coeficientes de bloqueo **por nivel** que el
loader guarda ya divididos por 10.

Uso:
    python scripts/export_constants_json.py
"""
from __future__ import annotations

import csv
import json
import sys
from pathlib import Path

# clave en el JSON -> (campo del FCS, grupo, descripcion)
# Los nombres con sufijo `_fcs` son el valor crudo del registro; el motor los
# escala al arrancar. Las claves sin sufijo son los valores efectivos en memoria.
RAW_FIELDS = {
    "cut_damage_1_fcs": ("float.cut damage 1", "damage", "dano de corte a skill 1 (crudo)"),
    "cut_damage_99_fcs": ("float.cut damage 99", "damage", "dano de corte a skill 99 (crudo)"),
    "blunt_damage_1_fcs": ("float.blunt damage 1", "damage", "dano contundente a skill 1 (crudo)"),
    "blunt_damage_99_fcs": ("float.blunt damage 99", "damage", "dano contundente a skill 99 (crudo)"),
    "damage_multiplier": ("float.damage multiplier", "damage", "escala que el loader aplica a los topes"),
    "resistance_min": ("float.damage resistance min", "damage", "resistencia por dureza/toughness (NO armadura)"),
    "resistance_max": ("float.damage resistance max", "damage", "resistencia por dureza/toughness (NO armadura)"),
    "pierce_multiplier_fcs": ("float.pierce damage multiplier", "damage", "multiplicador global de perforante (crudo)"),
    "unarmed_multiplier": ("float.unarmed damage mult", "damage", "multiplicador sin arma"),
    "base_block_chance": ("float.base block chance", "block", "probabilidad base de bloqueo"),
    "block_per_10_up": ("float.block chance increase per 10levels", "block", "bloqueo por 10 niveles a favor (crudo)"),
    "block_per_10_down": ("float.block chance reduction per 10levels", "block", "bloqueo por 10 niveles en contra (crudo)"),
    "weight_strength_1x": ("long.weight strength diff 1x", "encumbrance", "peso por punto de fuerza"),
    "weight_strength_max": ("float.weight strength diff max", "encumbrance", "tope del penalizador de peso"),
    "encumbrance_base": ("float.encumbrance base", "encumbrance", "carga base"),
}

# Topes de resistencia de armadura: son literales del loader de armadura
# (0x140898E90, clamp 0..0.9 corte y 0..0.8 contundente/perforante), no campos
# del FCS. Ver docs/m1-formula-ghidra.md §5.
ARMOUR_CAPS = {
    "armour_cap_cut": (0.9, "clamp literal de 0x140898E90 (+0x114, docs/m1-formula-ghidra.md §5)"),
    "armour_cap_blunt_pierce": (0.8, "clamp literal de 0x140898E90 (+0x118/+0x22C, docs/m1-formula-ghidra.md §5)"),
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
    for key, (field, group, _desc) in RAW_FIELDS.items():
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

    damage = groups["damage"]
    block = groups["block"]
    mult = float(damage["damage_multiplier"])

    # Efectivos: el loader multiplica por `damage multiplier` al arrancar.
    effective = {
        "cut_damage_1": damage["cut_damage_1_fcs"] * mult,
        "cut_damage_99": damage["cut_damage_99_fcs"] * mult,
        "blunt_damage_1": damage["blunt_damage_1_fcs"] * mult,
        "blunt_damage_99": damage["blunt_damage_99_fcs"] * mult,
        "pierce_multiplier": damage["pierce_multiplier_fcs"] * mult,
    }
    for key, value in effective.items():
        damage[key] = round(value, 6)
        raw_key = key + "_fcs"
        source[key] = (
            f"{source[raw_key]} x float.damage multiplier "
            f"({damage[raw_key]} x {mult} = {damage[key]}; aplicado al cargar, "
            "docs/m1-formula-ghidra.md §3)"
        )

    for key, (value, origin) in ARMOUR_CAPS.items():
        damage[key] = value
        source[key] = origin

    for key in ("block_per_10_up", "block_per_10_down"):
        level_key = key.replace("_per_10_", "_per_level_")
        block[level_key] = round(block[key] / 10.0, 6)
        source[level_key] = (
            f"{source[key]} / 10 (el loader 0x14086B2B0 lo guarda ya dividido: "
            "docs/m1-formula-ghidra.md §3)"
        )

    out = {
        "meta": {
            "version": 2,
            "generated_by": "scripts/export_constants_json.py",
            "source": "re/kenshi/dumps/type_27.csv (typecode 27 = GLOBAL CONSTANTS, 110-gamedata.quack)",
            "status": "medido",
            "notes": [
                "estructura de la formula confirmada en Ghidra: docs/m1-formula-ghidra.md",
                "las claves *_fcs son el valor crudo; las claves sin sufijo, el efectivo en memoria",
                "damage_multiplier (0.75) se aplica al cargar, no al dano final",
                "resistance_min/max (0.5) es dureza/toughness del personaje, NO resistencia de armadura",
                "resistencia de armadura: clamp 0..0.9 corte, 0..0.8 contundente/perforante",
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
