#!/usr/bin/env python3
"""kenshi_combat.py - tecnicas de combate de Kenshi en tiempos absolutos.

Cruza:
    combat_techniques.csv (base) + mods/rebirth/combat_techniques.csv
    anim_all.csv           (duracion real de cada animacion OGRE, segundos)
    animation_events.csv   (strid -> nombre del evento de audio/efecto)

Reglas (fcs.def):
    num frames == 1 -> el valor del frame es 0..1
    num frames >  1 -> el valor es numero de frame; fraccion = valor / num_frames
    tiempo_real = fraccion * duracion / anim_speed_mult

Salida:
    combat_timings.csv
    docs/kenshi-combate.md
"""
from __future__ import annotations

import csv
import sys
from pathlib import Path


def fnum(value, default=0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def frac(value, num_frames: float) -> float:
    v = fnum(value)
    if num_frames and num_frames > 1.0001:
        return v / num_frames
    return v


def load_techs(dumps: Path) -> list[dict]:
    """Merge campo a campo: un .mod solo guarda los campos que cambia."""
    sources = [dumps / "combat_techniques.csv",
               dumps / "mods" / "rebirth" / "combat_techniques.csv"]
    merged: dict[str, dict] = {}
    order: list[str] = []
    for path in sources:
        if not path.exists():
            continue
        src = "rebirth" if "rebirth" in str(path) else "base"
        with path.open(encoding="utf-8") as fh:
            for row in csv.DictReader(fh):
                name = row["name"]
                if name not in merged:
                    merged[name] = dict(row, _source=src)
                    order.append(name)
                    continue
                for key, val in row.items():
                    if key in ("name", "strid", "typecode", "_source"):
                        continue
                    if val not in (None, ""):
                        merged[name][key] = val
                if row.get("ref.events") and not merged[name].get("ref.events"):
                    merged[name]["ref.events"] = row["ref.events"]
    return [merged[n] for n in order]


def load_event_names(dumps: Path) -> dict[str, str]:
    path = dumps / "mods" / "rebirth" / "animation_events.csv"
    names: dict[str, str] = {}
    if path.exists():
        with path.open(encoding="utf-8") as fh:
            for row in csv.DictReader(fh):
                names[row["strid"]] = row["name"]
    return names


def parse_events(raw: str, event_names: dict[str, str], eff: float) -> tuple[int, str]:
    if not raw:
        return 0, ""
    out = []
    for part in raw.split(";"):
        bits = part.split("|")
        if len(bits) < 2:
            continue
        target, pct = bits[0], fnum(bits[1])
        name = event_names.get(target, target)
        out.append(f"{name}@{round(pct / 100.0 * eff, 3)}s({pct:g}%)")
    return len(out), "; ".join(out)


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    dumps = root / "re" / "kenshi" / "dumps"
    anim_path = dumps / "anim_all.csv"
    if not anim_path.exists():
        print("Falta anim_all.csv. Corre antes ogre_skeleton.py")
        return 1

    durations: dict[str, float] = {}
    fallback: dict[str, float] = {}
    with anim_path.open(encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            name, dur = row["animation"], fnum(row["duration_s"])
            if row["skeleton"] == "male_skeleton.skeleton":
                durations[name] = dur
            else:
                fallback.setdefault(name, dur)
    for name, dur in fallback.items():
        durations.setdefault(name, dur)

    event_names = load_event_names(dumps)
    techs = load_techs(dumps)

    out_rows = []
    for t in techs:
        anim = (t.get("string.anim name") or "").strip()
        dur = durations.get(anim, 0.0)
        num_frames = fnum(t.get("float.num frames"), 1.0) or 1.0
        speed = fnum(t.get("float.anim speed mult"), 1.0) or 1.0
        eff = dur / speed if dur and speed else 0.0

        def at(field: str) -> float:
            return round(frac(t.get(field), num_frames) * eff, 3)

        n_events, events = parse_events(t.get("ref.events", ""), event_names, eff)
        out_rows.append({
            "technique": t.get("name", ""),
            "source": t["_source"],
            "kind": "block" if fnum(t.get("bool.is block")) else
                    "dodge" if fnum(t.get("bool.is dodge")) else "attack",
            "animation": anim,
            "anim_duration_s": round(dur, 3),
            "anim_speed_mult": round(speed, 3),
            "playback_s": round(eff, 3),
            "num_frames": num_frames,
            "num_techniques": int(fnum(t.get("long.num techniques"), 1)),
            "hesitate_s": at("float.anim hesitate point"),
            "impact_s": at("float.anim stop frame 1"),
            "impact2_s": at("float.anim stop frame 2"),
            "blocked_impact_s": at("float.anim blocked frame 1"),
            "blocked_impact2_s": at("float.anim blocked frame 2"),
            "acceptable_end_s": at("float.acceptable end time"),
            "n_events": n_events,
            "events": events,
            "power_1": int(fnum(t.get("long.power 1"), 100)),
            "power_2": int(fnum(t.get("long.power 2"), 100)),
            "attack_distance": fnum(t.get("float.attack distance")),
            "attack_distance_static": fnum(t.get("float.attack distance min vs static")),
            "chance": fnum(t.get("float.chance"), 1.0),
            "direction_1": t.get("long.attack direction 1", ""),
            "direction_2": t.get("long.attack direction 2", ""),
            "limb_1": t.get("long.limb 1", ""),
            "limb_2": t.get("long.limb 2", ""),
            "min_skill": fnum(t.get("float.min skill"), -100),
            "max_skill": fnum(t.get("float.max skill"), 999),
            "one_handed": int(fnum(t.get("bool.1 handed"))),
            "unarmed": int(fnum(t.get("bool.unarmed"))),
            "katanas": int(fnum(t.get("bool.katanas"))),
            "sabre": int(fnum(t.get("bool.sabre"))),
            "blunt": int(fnum(t.get("bool.blunt"))),
            "hackers": int(fnum(t.get("bool.hackers"))),
            "heavy": int(fnum(t.get("bool.heavy weapons"))),
            "polearm": int(fnum(t.get("bool.polearm"))),
            "gains_ground": int(fnum(t.get("bool.gains ground"))),
            "low_strike": int(fnum(t.get("bool.low strike"))),
            "anim_found": "si" if anim in durations else "NO",
        })

    out_rows.sort(key=lambda r: (r["kind"], r["technique"]))
    out_csv = dumps / "combat_timings.csv"
    with out_csv.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=list(out_rows[0].keys()))
        w.writeheader()
        w.writerows(out_rows)

    md = ["# Kenshi - combate completo (build 1.0.65)", "",
          "Generado desde `gamedata.base` + `rebirth.mod` + los `.skeleton`.",
          "`tiempo = fraccion * duracion / anim_speed_mult`, en segundos.", ""]
    for kind in ("attack", "block", "dodge"):
        group = [r for r in out_rows if r["kind"] == kind]
        if not group:
            continue
        md += [f"## {kind} ({len(group)})", "",
               "| tecnica | anim | dur | speed | hesitate | impacto | bloqueo | fin | power | eventos |",
               "|---|---|---|---|---|---|---|---|---|---|"]
        for r in group:
            md.append(
                f"| {r['technique']} | {r['animation']} | {r['anim_duration_s']} | {r['anim_speed_mult']} | "
                f"{r['hesitate_s']} | {r['impact_s']} | {r['blocked_impact_s']} | {r['acceptable_end_s']} | "
                f"{r['power_1']}/{r['power_2']} | {r['events']} |"
            )
        md.append("")

    missing = [r["technique"] for r in out_rows if r["anim_found"] == "NO"]
    md += ["## Animaciones sin duracion", "", ", ".join(missing) if missing else "ninguna", ""]
    (root / "docs" / "kenshi-combate.md").write_text("\n".join(md), encoding="utf-8")

    print(f"tecnicas: {len(out_rows)}  (base 16 + rebirth 44, deduplicadas)")
    print(f"con eventos: {sum(1 for r in out_rows if r['n_events'])}   sin animacion: {len(missing)}")
    print(f"-> {out_csv}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
