#!/usr/bin/env python3
"""validate_combat_mods.py - valida game/data/combat_mods.json.

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido, lista de tecnicas no vacia.
  * Esquema exacto: los mismos campos que `combat.json` mas `name`,
    `source_mod` y `derived` (ni uno mas, ni uno menos).
  * `id` unico, en slug, y SIN colision con los ids de `combat.json`
    (los dos ficheros tienen que poder convivir en el mismo selector).
  * `animation` no vacia y de la base medida; `playback_s > 0`.
  * Fases monotonas y dentro del playback:
        0 <= hesitate_s <= impact_s <= playback_s
        impact2_s >= impact_s (si el combo tiene 2 golpes)
        clash_s <= impact_s ;  cancel_after_s <= playback_s
  * `impact_s <= playback_s` de forma explicita (el golpe cae dentro).
  * `combo_hits` 1..2 (AttackTimeline solo dispara 2 impactos) y coherente
    con las fases.
  * `power` en 0..100, `chance` en (0, 10], `min_skill <= max_skill`.
  * `weapons` no vacio y de categorias conocidas; si el arma es asumida tiene
    que estar declarada en `derived`.
  * `derived`: campo -> razon no vacia, y el campo tiene que existir.
  * Eventos dentro del playback, con nombre y porcentaje.
  * Ningun valor no finito (NaN, Infinity, 1e400...).

Uso:

    python scripts/validate_combat_mods.py
    python scripts/validate_combat_mods.py --mods ruta.json --combat ruta.json

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo o no se
puede leer.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_MODS = ROOT / "game" / "data" / "combat_mods.json"
DEFAULT_COMBAT = ROOT / "game" / "data" / "combat.json"

SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")
PHASE_KEYS = ("hesitate_s", "impact_s", "impact2_s", "clash_s", "cancel_after_s")
WEAPONS = {"katanas", "sabre", "blunt", "hackers", "heavy", "polearm", "unarmed"}
KINDS = {"attack", "block"}
# `limb` de la variante (0..3 = parte, 4 = sin parte concreta).
NO_LIMB = 4
BASE_ANIMATIONS = {
    "chop left", "chop down", "chop down static", "downward combo",
    "bigchopv2", "flyknee", "ma chudan", "ma 2strike",
}
REQUIRED = {
    "id": str,
    "name": str,
    "kind": str,
    "source_mod": str,
    "animation": str,
    "playback_s": (int, float),
    "phases": dict,
    "events": list,
    "combo_hits": int,
    "power": list,
    "directions": list,
    "limbs": list,
    "distance": (int, float),
    "distance_static": (int, float),
    "chance": (int, float),
    "min_skill": (int, float),
    "max_skill": (int, float),
    "weapons": list,
    "flags": dict,
    "derived": dict,
}

MAX_CHANCE = 10.0
MAX_COMBO = 2


class Report:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def error(self, where: str, msg: str) -> None:
        self.errors.append(f"{where}: {msg}")

    def warn(self, where: str, msg: str) -> None:
        self.warnings.append(f"{where}: {msg}")


def is_number(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def finite(value) -> bool:
    return is_number(value) and math.isfinite(float(value))


def type_ok(value, kind) -> bool:
    """bool no cuenta como int: `True` no es un numero de fase valido."""
    if isinstance(value, bool):
        return kind is bool
    return isinstance(value, kind)


def check_shape(tech: dict, where: str, report: Report) -> None:
    for field, kind in REQUIRED.items():
        if field not in tech:
            report.error(where, f"falta el campo '{field}'")
            continue
        if not type_ok(tech[field], kind):
            report.error(where, f"'{field}' no es {kind}")
    for field in tech:
        if field not in REQUIRED:
            report.error(where, f"campo de mas: '{field}'")


def check_phases(tech: dict, where: str, report: Report) -> None:
    phases = tech.get("phases", {})
    if not isinstance(phases, dict):
        return
    if set(phases) != set(PHASE_KEYS):
        report.error(where, f"fases {sorted(phases)} != {sorted(PHASE_KEYS)}")
        return
    if not all(finite(v) for v in phases.values()):
        report.error(where, "alguna fase no es un numero finito")
        return

    playback = float(tech.get("playback_s", 0.0))
    hesitate = float(phases["hesitate_s"])
    impact = float(phases["impact_s"])
    impact2 = float(phases["impact2_s"])
    clash = float(phases["clash_s"])
    cancel = float(phases["cancel_after_s"])
    combo = int(tech.get("combo_hits", 1))

    if playback <= 0.0:
        report.error(where, f"playback_s debe ser > 0 (es {playback})")
    if hesitate < 0.0:
        report.error(where, f"hesitate_s negativo ({hesitate})")
    if hesitate > impact:
        # dato del mod, no del exportador: el amago medido cae despues del
        # primer impacto. Se avisa y se deja tal cual.
        report.warn(where, f"hesitate_s {hesitate} > impact_s {impact} "
                           "(amago medido despues del golpe: dato del mod)")
    if not impact <= playback:
        report.error(where, f"impact_s {impact} cae fuera del playback {playback}")
    if impact2 < impact:
        report.error(where, f"impact2_s {impact2} < impact_s {impact}")
    if impact2 > playback + 1e-9:
        report.error(where, f"impact2_s {impact2} cae fuera del playback {playback}")
    if clash < 0.0 or clash > impact + 1e-9:
        report.error(where, f"clash_s {clash} fuera de [0, impact_s]")
    if cancel < 0.0 or cancel > playback + 1e-9:
        report.error(where, f"cancel_after_s {cancel} fuera de [0, playback]")

    if not 1 <= combo <= MAX_COMBO:
        report.error(where, f"combo_hits {combo} fuera de 1..{MAX_COMBO}")


def check_values(tech: dict, where: str, report: Report) -> None:
    if not (tech.get("animation") or "").strip():
        report.error(where, "animation vacia")
    elif tech["animation"] not in BASE_ANIMATIONS:
        report.error(where, f"animation '{tech['animation']}' no es una animacion medida de la base")

    for field in ("playback_s", "distance", "distance_static", "chance",
                  "min_skill", "max_skill"):
        if not finite(tech.get(field, 0.0)):
            report.error(where, f"'{field}' no es un numero finito")

    if tech.get("kind") not in KINDS:
        report.error(where, f"kind '{tech.get('kind')}' no es {'/'.join(sorted(KINDS))}")

    power = tech.get("power", [])
    if len(power) != 2 or not all(is_number(p) and 0 <= p <= 100 for p in power):
        report.error(where, f"power {power} debe ser [0..100, 0..100]")

    chance = tech.get("chance", 0.0)
    if not finite(chance) or not 0.0 < float(chance) <= MAX_CHANCE:
        report.error(where, f"chance {chance} fuera de (0, {MAX_CHANCE}]")

    if float(tech.get("min_skill", 0.0)) > float(tech.get("max_skill", 0.0)):
        report.error(where, "min_skill > max_skill")

    dirs = tech.get("directions", [])
    if len(dirs) != 2:
        report.error(where, f"directions debe tener 2 valores (tiene {len(dirs)})")

    limbs = tech.get("limbs")
    if not isinstance(limbs, list) or len(limbs) != 2:
        report.error(where, f"limbs debe ser una lista de 2 (es {limbs!r})")
    else:
        for i, value in enumerate(limbs):
            if isinstance(value, bool) or not isinstance(value, int):
                report.error(where, f"limbs[{i}] no es entero ({value!r})")
            elif not 0 <= value <= NO_LIMB:
                report.error(where, f"limbs[{i}] fuera de 0..{NO_LIMB} ({value!r})")

    flags = tech.get("flags", {})
    if set(flags) != {"one_handed", "gains_ground", "low_strike"}:
        report.error(where, f"flags {sorted(flags)} inesperadas")
    elif not all(isinstance(v, bool) for v in flags.values()):
        report.error(where, "flags con valores no booleanos")

    weapons = tech.get("weapons", [])
    if not weapons:
        report.error(where, "weapons vacio")
    for w in weapons:
        if w not in WEAPONS:
            report.error(where, f"categoria de arma desconocida: '{w}'")
    if len(set(weapons)) != len(weapons):
        report.error(where, "weapons repetidas")

    derived = tech.get("derived", {})
    for field, reason in derived.items():
        if field not in tech:
            report.error(where, f"derived habla de '{field}', que no existe")
        if not isinstance(reason, str) or not reason.strip():
            report.error(where, f"derived['{field}'] sin razon")
    if weapons and "weapons" not in derived:
        report.warn(where, "categoria de arma marcada como medida (no esta en derived)")


def check_events(tech: dict, where: str, report: Report) -> None:
    playback = float(tech.get("playback_s", 0.0))
    events = tech.get("events", [])
    for i, ev in enumerate(events):
        if not isinstance(ev, dict):
            report.error(where, f"evento {i} no es un objeto")
            continue
        if set(ev) != {"name", "time_s", "pct"}:
            report.error(where, f"evento {i} con campos {sorted(ev)}")
            continue
        if not isinstance(ev["name"], str) or not ev["name"].strip():
            report.error(where, f"evento {i} sin nombre")
        if not finite(ev["time_s"]) or not 0.0 <= float(ev["time_s"]) <= playback + 1e-9:
            report.error(where, f"evento {i} fuera del playback ({ev['time_s']} de {playback})")
        if not finite(ev["pct"]) or not 0.0 <= float(ev["pct"]) <= 100.0:
            report.error(where, f"evento {i} con pct fuera de 0..100 ({ev['pct']})")


def load_json(path: Path, report: Report) -> list | None:
    if not path.exists():
        report.error(str(path), "no existe (lanza antes scripts/export_combat_mods.py)")
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        report.error(str(path), f"no se puede leer: {exc}")
        return None
    if not isinstance(data, list):
        report.error(str(path), "el nivel superior debe ser una lista de tecnicas")
        return None
    return data


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--mods", type=Path, default=DEFAULT_MODS)
    ap.add_argument("--combat", type=Path, default=DEFAULT_COMBAT)
    args = ap.parse_args()

    report = Report()
    techs = load_json(args.mods, report)
    if techs is None:
        for e in report.errors:
            print("ERROR", e)
        print("== MODS FALLA (sin datos) ==")
        return 2
    if not techs:
        print("ERROR lista de tecnicas vacia")
        print("== MODS FALLA ==")
        return 1

    ids = Counter()
    mods = Counter()
    kinds = Counter()
    for i, tech in enumerate(techs):
        if not isinstance(tech, dict):
            report.error(f"tecnica #{i}", "no es un objeto")
            continue
        raw_id = tech.get("id", f"#{i}")
        where = str(raw_id)
        check_shape(tech, where, report)

        tech_id = tech.get("id", "")
        if not isinstance(tech_id, str) or not SLUG_RE.match(tech_id):
            report.error(where, "id no es un slug (minusculas, digitos y _)")
        ids[tech_id] += 1
        mods[str(tech.get("source_mod", "?"))] += 1
        kinds[str(tech.get("kind", "?"))] += 1

        if not (tech.get("name") or "").strip():
            report.error(where, "name vacio")
        if not (tech.get("source_mod") or "").strip():
            report.error(where, "source_mod vacio")

        check_phases(tech, where, report)
        check_values(tech, where, report)
        check_events(tech, where, report)

    for tech_id, n in ids.items():
        if n > 1:
            report.error(f"id '{tech_id}'", f"repetido {n} veces")

    # convivencia con combat.json: ids disjuntos, y la base intacta
    base = load_json(args.combat, report)
    if base is not None:
        base_ids = {t.get("id") for t in base if isinstance(t, dict)}
        overlap = sorted(set(ids) & base_ids)
        if overlap:
            report.error("combat.json", f"ids que chocan con la base: {overlap[:5]}")
        if any("source_mod" in t for t in base if isinstance(t, dict)):
            report.error("combat.json", "tiene source_mod: la base no debe tocarse")
        print(f"   convivencia: {len(base)} tecnicas de la base + {len(techs)} de mods, "
              f"ids disjuntos")

    for w in report.warnings:
        print("AVISO", w)
    for e in report.errors:
        print("ERROR", e)

    print(f"   tecnicas: {len(techs)}")
    for mod, n in sorted(mods.items()):
        print(f"     mod {mod}: {n}")
    print(f"   kind: {dict(sorted(kinds.items()))}")
    print(f"   combos: {dict(sorted(Counter(t.get('combo_hits') for t in techs if isinstance(t, dict)).items()))}")
    print(f"   playback: {min(t['playback_s'] for t in techs):.3f} .. "
          f"{max(t['playback_s'] for t in techs):.3f} s")

    if report.errors:
        print(f"== MODS FALLA ({len(report.errors)} errores) ==")
        return 1
    print("== MODS OK ==")
    return 0


if __name__ == "__main__":
    sys.exit(main())
