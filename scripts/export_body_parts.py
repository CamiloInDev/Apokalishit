#!/usr/bin/env python3
"""export_body_parts.py - partes del cuerpo (type_16) + constantes de stun (type_27).

`type_16` es `LOCATIONAL_DAMAGE`: por cada parte da banderas y coeficientes
MEDIDOS. Es lo unico que el FCS dice del dano por zona: **no hay pesos de
probabilidad de impacto** (eso vive en el binario; ver `docs/m1-formula-ghidra.md`
§8) ni vida por parte.

    bool.collapses              la parte puede colapsar
    bool.death                  destruirla mata
    bool.severance              se puede amputar
    float.affects move speed    0..1  (medido: solo Stomach = 0.3)
    float.affects skills        0..1  (medido: Head 0.6, Left Arm 0.25, Right Arm 1.0)
    float.KO mult               2.0 cabeza / 1.0 torso / 0.5 extremidades
    long.body part type         0 torso, 1 pierna, 2 brazo, 3 cabeza
    long.collapse part          mascara de la parte que colapsa
    string.bone name 1..3       huesos asociados (para futuras heridas visuales)

De `type_27` se exportan las constantes de aturdimiento/ KO que usa el modelo:

    float.knockout mult 1 / 99     4.0 / 1.0   (escala por toughness)
    float.knockout time base       30.0        (duracion del KO, segundos)
    float.stun recovery rate       1.0         (puntos de stun por segundo)
    long.stumble damage max        40          (tope de dano de tambaleo;
                                                el loader lo escala x0.75 en memoria)
    float.bodypart degeneration rate 1.0

Uso:
    python scripts/export_body_parts.py
    python scripts/export_body_parts.py --dumps "C:/otro/worktree/re/kenshi/dumps"
"""
from __future__ import annotations

import argparse
import csv
import json
import sys
from pathlib import Path

# nombre del FCS -> id del juego (los 7 humanos + las variantes de quadrupedo)
SLUGS = {
    "Head": "head",
    "Chest": "chest",
    "Stomach": "stomach",
    "Left Arm": "left_arm",
    "Right Arm": "right_arm",
    "Left Leg": "left_leg",
    "Right Leg": "right_leg",
    "Left Foreleg": "left_foreleg",
    "Right Foreleg": "right_foreleg",
}

# campo del FCS -> clave del JSON, dentro de cada parte
PART_FIELDS = {
    "bool.collapses": ("collapses", "bool"),
    "bool.death": ("death", "bool"),
    "bool.severance": ("severance", "bool"),
    "float.affects move speed": ("affects_move_speed", "float"),
    "float.affects skills": ("affects_skills", "float"),
    "float.KO mult": ("ko_mult", "float"),
    "long.body part type": ("body_part_type", "int"),
    "long.collapse part": ("collapse_part", "int"),
}

STUN_FIELDS = {
    "float.knockout mult 1": ("knockout_mult_1", "float"),
    "float.knockout mult 99": ("knockout_mult_99", "float"),
    "float.knockout time base": ("knockout_time_base", "float"),
    "float.stun recovery rate": ("stun_recovery_rate", "float"),
    "long.stumble damage max": ("stumble_damage_max", "int"),
    "float.bodypart degeneration rate": ("bodypart_degeneration_rate", "float"),
    "float.damage multiplier": ("damage_multiplier", "float"),
}


def convert(raw: str, kind: str):
    if raw is None or raw == "":
        return None
    try:
        value = float(raw)
    except ValueError:
        return None
    if kind == "bool":
        return bool(int(value))
    if kind == "int":
        return int(value)
    return round(value, 6)


def read_rows(path: Path) -> list[dict]:
    with path.open(encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dumps", default=None,
                    help="carpeta con type_16.csv y type_27.csv (por defecto re/kenshi/dumps)")
    args = ap.parse_args()

    root = Path(__file__).resolve().parent.parent
    dumps = Path(args.dumps) if args.dumps else root / "re" / "kenshi" / "dumps"
    src_parts = dumps / "type_16.csv"
    src_consts = dumps / "type_27.csv"
    dst = root / "game" / "data" / "body_parts.json"
    for path in (src_parts, src_consts):
        if not path.exists():
            print(f"falta {path}", file=sys.stderr)
            return 2

    parts = []
    source: dict[str, str] = {}
    missing = []
    for row in read_rows(src_parts):
        name = (row.get("name") or "").strip()
        slug = SLUGS.get(name)
        if slug is None:
            continue
        part = {"id": slug, "name": name, "strid": row.get("strid", "")}
        for field, (key, kind) in PART_FIELDS.items():
            value = convert(row.get(field, ""), kind)
            if value is None:
                missing.append(f"{name}: {field}")
                continue
            part[key] = value
            source[f"part.{key}"] = field
        part["bones"] = [b.strip() for b in (
            row.get("string.bone name", ""),
            row.get("string.bone name 2", ""),
            row.get("string.bone name 3", ""),
        ) if b.strip()]
        parts.append(part)

    part_ids = {p["id"] for p in parts}
    expected = set(SLUGS.values())
    if part_ids != expected:
        missing.append("partes sin exportar: " + ", ".join(sorted(expected - part_ids)))
    if missing:
        print("faltan campos o partes: " + "; ".join(missing), file=sys.stderr)
        return 1

    consts_rows = read_rows(src_consts)
    if len(consts_rows) != 1:
        print(f"se esperaba 1 fila GLOBAL CONSTANTS, hay {len(consts_rows)}", file=sys.stderr)
        return 2
    consts_row = consts_rows[0]
    stun: dict[str, object] = {}
    for field, (key, kind) in STUN_FIELDS.items():
        value = convert(consts_row.get(field, ""), kind)
        if value is None:
            print(f"falta la constante {field}", file=sys.stderr)
            return 1
        stun[key] = value
        source[f"stun.{key}"] = field

    out = {
        "meta": {
            "version": 1,
            "generated_by": "scripts/export_body_parts.py",
            "source": "re/kenshi/dumps/type_16.csv (LOCATIONAL_DAMAGE) + type_27.csv (GLOBAL CONSTANTS)",
            "status": "medido",
            "notes": [
                "solo se exporta lo medido: ni vida por parte ni pesos de impacto existen en el FCS",
                "affects move speed es 0.0 en las piernas en el volcado (solo Stomach trae 0.3)",
                "left_foreleg/right_foreleg son las variantes de quadrupedo de los brazos (body part type 2)",
                "knockout time base son 30 s de KO; el modelo lo usa tambien como escala del tambaleo",
            ],
        },
        "source_fields": source,
        "parts": parts,
        "stun": stun,
    }
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"partes del cuerpo -> {dst}")
    for p in parts:
        print("  %-12s skills=%.2f move=%.2f ko=%.1f death=%s sev=%s" % (
            p["id"], p["affects_skills"], p["affects_move_speed"], p["ko_mult"],
            p["death"], p["severance"]))
    print("  stun: " + ", ".join(f"{k}={v}" for k, v in stun.items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
