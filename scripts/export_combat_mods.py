#!/usr/bin/env python3
"""export_combat_mods.py - tecnicas de mods que ya usan animaciones MEDIDAS.

Genera `game/data/combat_mods.json` con el MISMO esquema que `combat.json` (lo
que consumen `combat_data.gd` y `attack_timeline.gd`) mas dos campos:

    source_mod : id del .mod del workshop de donde sale la tecnica
    derived    : campo -> razon, para lo que NO es un dato medido

Regla de entrada: solo pasan las tecnicas cuyo `string.anim name` es una
animacion de la BASE ya medida (su duracion esta en `anim_all.csv`). Las
animaciones propias de cada mod necesitan medirse antes (carril H) y sin
duracion no hay `playback_s` con el que calcular nada.

Nitoryu (`3812165089`) cae entero dentro de esa regla: sus 38 tecnicas usan
8 animaciones de la base (`chop left`, `chop down`, `chop down static`,
`downward combo`, `bigchopv2`, `flyknee`, `ma chudan`, `ma 2strike`).

Formula, identica a `export_combat_json.py`:

    playback_s = duracion_animacion / anim_speed_mult
    fraccion   = valor                si num_frames <= 1
               = valor / num_frames   si num_frames  > 1
    tiempo_s   = fraccion * playback_s

    hesitate_s     <- float.anim hesitate point     (amago / compromiso)
    impact_s       <- float.anim stop frame 1       (primer impacto)
    impact2_s      <- float.anim stop frame 2       (segundo impacto del combo)
    clash_s        <- float.anim blocked frame 1    (golpe contra bloqueo)
    cancel_after_s <- float.acceptable end time     (ventana de cancelacion)

Uso:

    python scripts/export_combat_mods.py
    python scripts/export_combat_mods.py --out otra/ruta.json

Sin dependencias: solo la libreria estandar. Los `.mod` y sus volcados viven en
`re/kenshi/dumps` (ignorado por git); si falta el volcado de un mod se avisa y
se sigue con el resto, no se aborta la tanda.
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "game" / "data" / "combat_mods.json"
DUMPS = ROOT / "re" / "kenshi" / "dumps"
MODS_DIR = DUMPS / "mods_workshop"
ANIM_ALL = DUMPS / "anim_all.csv"

# (id del workshop, prefijo de los ids generados). El nombre del mod no se
# exporta: el JSON solo lleva ids, tiempos y pesos.
MODS = (
    ("3812165089", "nitoryu"),
    ("1975098793", "mca"),
)

# Duraciones medidas de la base (male_skeleton en anim_all.csv). Se usan como
# respaldo si el volcado no esta, y como control si esta: si discrepan mas de
# 0.01 s se avisa, porque cambiaria todos los tiempos del mod.
BASE_DURATIONS = {
    "chop left": 1.0667,
    "chop down": 0.9667,
    "chop down static": 1.3,
    "downward combo": 1.7333,
    "bigchopv2": 2.8333,
    "flyknee": 2.6667,
    "ma chudan": 1.6,
    "ma 2strike": 1.9,
}

# Campo -> como se llama en el FCS. Los `bool.*` a 1 marcan categoria de arma.
WEAPON_FLAGS = (
    ("katanas", "bool.katanas"),
    ("sabre", "bool.sabre"),
    ("blunt", "bool.blunt"),
    ("hackers", "bool.hackers"),
    ("heavy", "bool.heavy weapons"),
    ("polearm", "bool.polearm"),
    ("unarmed", "bool.unarmed"),
)

# arma que se asume cuando el mod no marca ninguna (M0 empuna katana).
FALLBACK_WEAPON = "katanas"

# `limb` de la variante: 0..3 = parte, 4 = sin parte concreta (default del loader).
NO_LIMB = 4

ROUND = 3
TOL_DURATION = 0.01


def fnum(value) -> float:
    """float() tolerante: 0.0 si el campo falta o no es numero."""
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def inum(value, default: int = 0) -> int:
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return default


def flag(value) -> bool:
    return str(value).strip() in ("1", "True", "true")


def limb(value):
    """`long.limb N` acotado a 0..4; ausente o invalido = 4 (sin parte)."""
    try:
        number = int(float(value))
    except (TypeError, ValueError):
        return NO_LIMB
    return number if 0 <= number <= NO_LIMB else NO_LIMB


def fraction(frame_value: float, num_frames: float) -> float:
    """Fraccion del playback: el FCS guarda frames o fraccion segun num_frames."""
    if num_frames <= 1.0:
        return frame_value
    return frame_value / num_frames


def slug(text: str) -> str:
    s = re.sub(r"[^0-9A-Za-z]+", "_", text).strip("_").lower()
    return s or "tech"


def load_durations() -> dict[str, float]:
    """Duracion medida por animacion de la base (male_skeleton manda)."""
    if not ANIM_ALL.exists():
        print(f"AVISO sin {ANIM_ALL}; uso las duraciones medidas embebidas")
        return dict(BASE_DURATIONS)

    male: dict[str, float] = {}
    anysex: dict[str, float] = {}
    with ANIM_ALL.open(encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            name = (row.get("animation") or "").strip()
            if not name:
                continue
            dur = fnum(row.get("duration_s"))
            # ojo: "female_skeleton" tambien contiene "male"
            skeleton = row.get("skeleton") or ""
            if "male" in skeleton and "female" not in skeleton:
                male.setdefault(name, dur)
            anysex.setdefault(name, dur)

    durations = dict(anysex)
    durations.update(male)

    for name, want in BASE_DURATIONS.items():
        got = durations.get(name)
        if got is None:
            print(f"AVISO animacion medida ausente en anim_all.csv: {name}")
        elif abs(got - want) > TOL_DURATION:
            print(f"AVISO {name}: anim_all={got:.4f} s, embebida={want:.4f} s")
    return durations


def parse_events(raw: str, playback: float) -> tuple[list[dict], bool]:
    """`ref.events` del FCS: '95378-sfx.mod|80|0|0[;...]' -> eventos.

    El mod solo da la referencia del sonido y un porcentaje; el tiempo se
    calcula sobre `playback_s` como en la base (`Attack@0.551s(80%)`). Es una
    inferencia, no un dato verificado: el exportador la marca en `derived`.
    """
    out: list[dict] = []
    for part in (raw or "").split(";"):
        part = part.strip()
        if not part:
            continue
        bits = part.split("|")
        pct = fnum(bits[1]) if len(bits) > 1 else 0.0
        out.append({
            "name": bits[0].strip(),
            "time_s": round(pct / 100.0 * playback, ROUND),
            "pct": round(pct, ROUND),
        })
    return out, bool(out)


def build_tech(row: dict, mod_id: str, tag: str, durations: dict[str, float]) -> dict | None:
    anim = (row.get("string.anim name") or "").strip()
    duration = durations.get(anim)
    if not anim or duration is None:
        return None

    speed = fnum(row.get("float.anim speed mult")) or 1.0
    num_frames = fnum(row.get("float.num frames"))
    playback = duration / speed if speed > 0.0 else duration

    def phase(field: str) -> float:
        return round(fraction(fnum(row.get(field)), num_frames) * playback, ROUND)

    phases = {
        "hesitate_s": phase("float.anim hesitate point"),
        "impact_s": phase("float.anim stop frame 1"),
        "impact2_s": phase("float.anim stop frame 2"),
        "clash_s": phase("float.anim blocked frame 1"),
        "cancel_after_s": phase("float.acceptable end time"),
    }
    events, has_events = parse_events(row.get("ref.events", ""), playback)

    weapons = [name for name, field in WEAPON_FLAGS if flag(row.get(field))]

    name = (row.get("name") or "").strip()
    tech_id = slug(name)
    if not tech_id.startswith(tag + "_"):
        tech_id = f"{tag}_{tech_id}"

    derived: dict[str, str] = {}
    if not weapons:
        weapons = [FALLBACK_WEAPON]
        derived["weapons"] = (
            f"asumido {FALLBACK_WEAPON}: el mod no marca categoria de arma "
            "(todos los bool.* a 0) y M0 empuna katana"
        )
    if has_events:
        derived["events"] = (
            "el % de ref.events se aplica a playback_s como en la base; "
            "la base del porcentaje no esta verificada para el mod"
        )
    if "long.limb 1" not in row:
        derived["limbs"] = (
            "el volcado no trae 'long.limb N': se aplica el default 4 del loader "
            "(sin parte concreta); regenerar con el volcado del mod"
        )

    return {
        "id": tech_id,
        "name": name,
        "kind": "block" if flag(row.get("bool.is block")) else "attack",
        "source_mod": mod_id,
        "animation": anim,
        "playback_s": round(playback, ROUND),
        "phases": phases,
        "events": events,
        "combo_hits": inum(row.get("long.num techniques"), 1) or 1,
        "power": [inum(row.get("long.power 1"), 100), inum(row.get("long.power 2"), 100)],
        "directions": [str(inum(row.get("long.attack direction 1"))),
                       str(inum(row.get("long.attack direction 2")))],
        "limbs": [limb(row.get("long.limb 1")), limb(row.get("long.limb 2"))],
        "distance": round(fnum(row.get("float.attack distance")), ROUND),
        "distance_static": round(fnum(row.get("float.attack distance min vs static")), ROUND),
        "chance": round(fnum(row.get("float.chance")), ROUND),
        "min_skill": round(fnum(row.get("float.min skill")), ROUND),
        "max_skill": round(fnum(row.get("float.max skill")), ROUND),
        "weapons": weapons,
        "flags": {
            "one_handed": flag(row.get("bool.1 handed")),
            "gains_ground": flag(row.get("bool.gains ground")),
            "low_strike": flag(row.get("bool.low strike")),
        },
        "derived": derived,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--mods", type=Path, default=MODS_DIR)
    args = ap.parse_args()

    durations = load_durations()
    techs: list[dict] = []
    seen: dict[str, int] = {}

    for mod_id, tag in MODS:
        csv_path = args.mods / mod_id / "combat_techniques.csv"
        if not csv_path.exists():
            print(f"AVISO sin volcado de {mod_id} ({csv_path.name}); se omite")
            continue
        n_mod = 0
        skipped = 0
        with csv_path.open(encoding="utf-8") as fh:
            for row in csv.DictReader(fh):
                tech = build_tech(row, mod_id, tag, durations)
                if tech is None:
                    skipped += 1
                    continue
                if tech["id"] in seen:
                    print(f"ERROR id repetido: {tech['id']}")
                    return 1
                seen[tech["id"]] = 1
                techs.append(tech)
                n_mod += 1
        print(f"{mod_id} ({tag}): {n_mod} tecnicas usables, "
              f"{skipped} sin animacion medida (se mediran aparte)")

    if not techs:
        print("ERROR no hay tecnicas que exportar (faltan volcados en re/kenshi/dumps)")
        return 2

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(techs, indent=1, ensure_ascii=False), encoding="utf-8")
    print(f"{len(techs)} tecnicas -> {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
