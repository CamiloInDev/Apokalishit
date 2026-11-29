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

Tambien exporta los topes globales de combate y de escuadra del mismo registro
(`long.max num attack slots` = 1, `float.attack chance factor` = 0.05,
`long.max squads` = 10, `long.max squad size` = 10, `long.max faction size` =
30), que consume el arbitro de IA (`game/scripts/ai_director.gd`,
`docs/m2-ia.md`).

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
    # Combate y tamano de escuadra: mismos GLOBAL CONSTANTS (type_27). Los usa
    # el arbitro de IA (game/scripts/ai_director.gd, docs/m2-ia.md).
    "max_num_attack_slots": ("long.max num attack slots", "combat", "rivales que pueden golpear a la vez (base global)"),
    "attack_chance_factor": ("float.attack chance factor", "combat", "factor de probabilidad de ataque (0.05)"),
    "max_squads": ("long.max squads", "faction", "escuadras simultaneas por faccion"),
    "max_squad_size": ("long.max squad size", "faction", "PNJ maximo por escuadra"),
    "max_faction_size": ("long.max faction size", "faction", "PNJ maximo por faccion"),
}

# Topes de resistencia de armadura: son literales del loader de armadura
# (0x140898E90, clamp 0..0.9 corte y 0..0.8 contundente/perforante), no campos
# del FCS. Ver docs/m1-formula-ghidra.md §5.
ARMOUR_CAPS = {
    "armour_cap_cut": (0.9, "clamp literal de 0x140898E90 (+0x114, docs/m1-formula-ghidra.md §5)"),
    "armour_cap_blunt_pierce": (0.8, "clamp literal de 0x140898E90 (+0x118/+0x22C, docs/m1-formula-ghidra.md §5)"),
}

# --- Tabla clase x material y escala de reach (segunda pasada de Ghidra) -----
#
# Los 16 valores son literales del inicializador estatico de los mapas de
# armadura (0x1408A8F90), no campos del FCS: ver docs/m1-formula-ghidra-2.md
# §2.2 (factores de clase) y §2.3 (material A = grado 0, B = grado 100).
# Estado: confirmado. Aqui solo se transportan a JSON; no hay invencion.
ARMOUR_CLASS_FACTORS = {
    "cloth": {"cut": 0.4, "blunt": 0.1},
    "light": {"cut": 0.8, "blunt": 0.7},
    "medium": {"cut": 0.9, "blunt": 0.9},
    "heavy": {"cut": 1.0, "blunt": 1.0},
}

# material -> {eje: [A (grado 0), B (grado 100)]}. Perforante en % (0..90),
# tal cual esta en el binario (§2.4: la escala es porcentaje, confirmado por el
# tooltip "Harpoon resistance", que no multiplica por 100).
ARMOUR_MATERIAL_BASE = {
    "cloth": {"cut": [0.0, 0.10], "blunt": [0.0, 0.30], "pierce": [0.0, 0.0]},
    "leather": {"cut": [0.0, 0.55], "blunt": [0.0, 0.40], "pierce": [0.0, 35.0]},
    "chain": {"cut": [0.05, 0.65], "blunt": [0.0, 0.30], "pierce": [0.0, 60.0]},
    "plate": {"cut": [0.10, 0.85], "blunt": [0.0, 0.60], "pierce": [0.0, 90.0]},
}

# Orden de los enums: coincide con `class_raw` / `material_raw` de armors.json.
ARMOUR_CLASS_ORDER = ["cloth", "light", "medium", "heavy"]
ARMOUR_MATERIAL_ORDER = ["cloth", "leather", "chain", "plate"]

# Slot 8 ("shirt"): correctivo posterior del loader (0x14089A09D); multiplica
# las tres resistencias. El peso tambien cae a la mitad (0x14172381C = 0.5).
ARMOUR_SLOT8_MULT = {"cut": 0.8, "blunt": 0.8, "pierce": 0.5}
ARMOUR_SLOT8_WEIGHT_MULT = 0.5

# t = 0.01 * level bonus + calidad del item (0x141682AD8 = 0.01, Armour+0x220).
ARMOUR_QUALITY_SCALE = 0.01
# Valor por defecto de Armour+0x220: 1.0 (el loader lo escribe asi cuando la
# armadura no tiene part coverage, docs/m1-formula-ghidra-2.md §2.5/§4.6).
ARMOUR_DEFAULT_QUALITY = 1.0

# reach: la conversion `long.length -> unidades de mundo` es x0.5 (constante
# 0x14167E8D8, confirmado). 1 unidad = 0.1 m es probable (§3.2), asi que
# reach_m = 0.05 * length. Se exportan las dos piezas por separado.
REACH_FACTOR = 0.5
REACH_M_PER_UNIT = 0.1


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

    # Tabla clase x material, correctivos de slot, calidad y reach. Todos los
    # numeros salen de docs/m1-formula-ghidra-2.md (medidos en el binario).
    armour = {
        "status": "confirmado",
        "class_factors": ARMOUR_CLASS_FACTORS,
        "material_base": ARMOUR_MATERIAL_BASE,
        "class_order": ARMOUR_CLASS_ORDER,
        "material_order": ARMOUR_MATERIAL_ORDER,
        "caps": {
            "cut": ARMOUR_CAPS["armour_cap_cut"][0],
            "blunt": ARMOUR_CAPS["armour_cap_blunt_pierce"][0],
            "pierce": ARMOUR_CAPS["armour_cap_blunt_pierce"][0],
        },
        "slot8_mult": ARMOUR_SLOT8_MULT,
        "slot8_weight_mult": ARMOUR_SLOT8_WEIGHT_MULT,
        "quality_scale": ARMOUR_QUALITY_SCALE,
        "default_quality": ARMOUR_DEFAULT_QUALITY,
    }
    docs2 = "docs/m1-formula-ghidra-2.md"
    source["armour.class_factors"] = (
        f"literales del inicializador 0x1408A8F90, entradas de clase +0x08/+0x0C "
        f"(confirmado, {docs2} §2.2)"
    )
    source["armour.material_base"] = (
        f"literales del inicializador 0x1408A8F90, mapas 0x142134D60 (grado 0) y "
        f"0x142134DA0 (grado 100); perforante en % (confirmado, {docs2} §2.3/§2.4)"
    )
    source["armour.class_order"] = f"enum ArmourClass 0-3 de armors.json (class_raw); {docs2} §2.2"
    source["armour.material_order"] = f"enum ArmourType 0-3 de armors.json (material_raw); {docs2} §2.3"
    source["armour.caps.cut"] = f"clamp 0..0.9 en 0x1408993BA (const 0x14168A25C); confirmado, {docs2} §2.4"
    source["armour.caps.blunt"] = f"clamp 0..0.8 en 0x140899583 (const 0x14168A178); confirmado, {docs2} §2.4"
    source["armour.caps.pierce"] = (
        f"0.8 por encargo del carril V; el binario NO recorta el perforante "
        f"({docs2} §2.4): el tope se aplica aqui a la fraccion normalizada"
    )
    source["armour.slot8_mult"] = (
        f"correctivo del slot 8 (shirt) en 0x14089A09D: corte/contundente x0.8, "
        f"perforante x0.5 (confirmado, {docs2} §2.7)"
    )
    source["armour.slot8_weight_mult"] = f"slot 8: peso x0.5 (0x14172381C), {docs2} §2.7"
    source["armour.quality_scale"] = (
        f"t = 0.01*level bonus + calidad (const 0x141682AD8); forma confirmada, "
        f"origen de Armour+0x220 probable ({docs2} §2.5)"
    )
    source["armour.default_quality"] = (
        f"Armour+0x220 = 1.0 cuando no hay part coverage (0x14089924A); es el "
        f"extremo grado 100 y el unico que da resistencias no nulas ({docs2} §2.5/§4.6)"
    )

    reach = {
        "status": "confirmado_parcial",
        "factor": REACH_FACTOR,
        "m_per_unit": REACH_M_PER_UNIT,
        "unit_m": round(REACH_FACTOR * REACH_M_PER_UNIT, 6),
    }
    source["reach.factor"] = (
        f"getter de alcance 0x140608320 = long.length * 0.5 (const 0x14167E8D8); "
        f"confirmado, {docs2} §3.1"
    )
    source["reach.m_per_unit"] = (
        f"1 unidad de mundo = 0.1 m: probable (dos vias: alcances y mapa), {docs2} §3.2"
    )
    source["reach.unit_m"] = (
        f"reach_m = 0.05 * reach = factor 0.5 x 0.1 m/unidad (0.5 confirmado, "
        f"0.1 m probable); {docs2} §3.3"
    )

    out = {
        "meta": {
            "version": 4,
            "generated_by": "scripts/export_constants_json.py",
            "source": "re/kenshi/dumps/type_27.csv (typecode 27 = GLOBAL CONSTANTS, 110-gamedata.quack)",
            "status": "medido",
            "notes": [
                "estructura de la formula confirmada en Ghidra: docs/m1-formula-ghidra.md",
                "las claves *_fcs son el valor crudo; las claves sin sufijo, el efectivo en memoria",
                "damage_multiplier (0.75) se aplica al cargar, no al dano final",
                "resistance_min/max (0.5) es dureza/toughness del personaje, NO resistencia de armadura",
                "resistencia de armadura: clamp 0..0.9 corte, 0..0.8 contundente/perforante",
                "tabla clase x material, slot 8 y reach: docs/m1-formula-ghidra-2.md (confirmado)",
                "combat/faction (attack slots, max squads, max squad/faction size, attack chance): docs/m2-ia.md (medido en type_27)",
                "ver docs/m1-dano.md y game/scripts/damage.gd",
            ],
        },
        "source_fields": source,
        **groups,
        "armour": armour,
        "reach": reach,
    }
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"constantes -> {dst}")
    for group, values in groups.items():
        print(f"  {group}: " + ", ".join(f"{k}={v}" for k, v in values.items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
