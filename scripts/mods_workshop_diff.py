#!/usr/bin/env python3
"""mods_workshop_diff.py - compara los .mod del workshop con la base.

Lee `re/kenshi/dumps/records.jsonl` (gamedata.base) + los tres mods ya volcados
(`mods/rebirth`, `mods/Newwworld`, `mods/Dialogue`) y cada volcado de
`mods_workshop/<id>/records.jsonl`, y clasifica cada registro por `strid`:

    nuevo      el strid solo lo declara ese mod del taller (contenido propio)
    compartido el strid lo declaran dos o mas mods del taller (`...mod` común):
               se estan parcheando entre ellos, no son tecnicas nuevas
    parche_base el strid viene de gamedata.base o de los 3 mods conocidos
    redundante copia sin efecto (ningun campo cambia respecto al merge)

Para las tecnicas nuevas resuelve los tiempos con `anim_all.csv` (duracion de la
animacion del `.skeleton` de la base; las animaciones de los propios mods las mide
el carril H, aqui se marcan `anim_found=NO`).

Escribe `mods_workshop/summary.json` (ignorado por git) y saca por pantalla los
fragmentos markdown del informe.

Uso:
    python scripts/mods_workshop_diff.py
    python scripts/mods_workshop_diff.py --json <ruta>
"""
from __future__ import annotations

import argparse
import csv
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DUMPS = ROOT / "re" / "kenshi" / "dumps"
WS = DUMPS / "mods_workshop"
KNOWN_MODS = ("rebirth", "Newwworld", "Dialogue")

TYPECODES = {
    0: "BUILDING", 1: "CHARACTER", 2: "WEAPON", 3: "ARMOUR", 4: "ITEM",
    5: "ANIMAL_ANIMATION", 6: "ATTACHMENT", 7: "RACE", 10: "FACTION",
    13: "TOWN", 16: "LOCATIONAL_DAMAGE", 17: "COMBAT_TECHNIQUE", 18: "DIALOGUE",
    19: "DIALOGUE_LINE", 21: "RESEARCH", 22: "AI_TASK", 24: "ANIMATION",
    25: "STATS", 26: "PERSONALITY", 27: "CONSTANTS", 28: "BIOMES",
    29: "BUILDING_PART", 31: "DIALOG_ACTION", 44: "MATERIAL_SPEC",
    46: "CONTAINER", 47: "MATERIAL_SPECS_CLOTHING", 49: "VENDOR_LIST",
    50: "MATERIAL_SPECS_WEAPON", 51: "WEAPON_MANUFACTURER", 52: "SQUAD_TEMPLATE",
    55: "COLOR_DATA", 59: "FOLIAGE_LAYER", 60: "FOLIAGE_MESH", 61: "GRASS",
    62: "BUILDING_FUNCTIONALITY", 64: "NEW_GAME_STARTOFF", 69: "MAP_FEATURES",
    72: "AI_PACKAGE", 73: "DIALOGUE_PACKAGE", 74: "GUN_DATA",
    76: "ANIMAL_CHARACTER", 80: "WEATHER", 81: "SEASON", 82: "EFFECT",
    83: "ITEM_PLACEMENT_GROUP", 84: "WORD_SWAPS", 87: "CHARACTER_PHYSICS_ATTACHMENT",
    88: "LIGHT", 89: "HEAD", 93: "FACTION_CAMPAIGN", 95: "BIOME_GROUP",
    97: "FARM_DATA", 98: "FARM_PART", 100: "RACE_GROUP", 102: "MAP_ITEM",
    103: "BUILDINGS_SWAP", 104: "ITEMS_CULTURE", 105: "ANIMATION_EVENT",
    107: "CROSSBOW", 109: "AMBIENT_SOUND", 110: "WORLD_EVENT_STATE",
    111: "LIMB_REPLACEMENT", 112: "ANIMATION_FILE",
}
META = {"name", "strid", "typecode"}
# tipos con interes para combate / M0 / M1
FOCUS = {17: "COMBAT_TECHNIQUE", 24: "ANIMATION", 112: "ANIMATION_FILE",
         105: "ANIMATION_EVENT", 5: "ANIMAL_ANIMATION", 2: "WEAPON",
         3: "ARMOUR", 7: "RACE", 25: "STATS"}


def tname(tc: int) -> str:
    return TYPECODES.get(tc, f"type_{tc}")


def fnum(v, default=0.0) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def frac(value, num_frames: float) -> float:
    v = fnum(value)
    if num_frames and num_frames > 1.0001:
        return v / num_frames
    return v


def read_jsonl(path: Path) -> list[dict]:
    rows = []
    with path.open(encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    return rows


def merge_into(dest: dict[str, dict], rows: list[dict]) -> None:
    """Merge campo a campo: un .mod solo trae los campos no vacios."""
    for row in rows:
        key = row.get("strid") or ""
        cur = dest.get(key)
        if cur is None:
            dest[key] = dict(row)
            continue
        for k, v in row.items():
            if k in META:
                continue
            if v not in (None, ""):
                cur[k] = v


def diff_fields(new: dict, old: dict) -> list[str]:
    out = []
    for k, v in new.items():
        if k in META or v in (None, ""):
            continue
        if str(old.get(k, "")) != str(v):
            out.append(k)
    return out


def load_durations() -> dict[str, float]:
    path = DUMPS / "anim_all.csv"
    dur: dict[str, float] = {}
    fallback: dict[str, float] = {}
    if not path.exists():
        return dur
    with path.open(encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            name, d = row["animation"], fnum(row["duration_s"])
            if row["skeleton"] == "male_skeleton.skeleton":
                dur[name] = d
            else:
                fallback.setdefault(name, d)
    for k, v in fallback.items():
        dur.setdefault(k, v)
    return dur


def weapon_flags(row: dict) -> list[str]:
    flags = []
    for flag in ("katanas", "sabre", "blunt", "hackers", "heavy weapons",
                 "polearm", "unarmed"):
        if fnum(row.get(f"bool.{flag}")):
            flags.append(flag)
    return flags


def technique_timing(row: dict, durations: dict[str, float]) -> dict:
    anim = (row.get("string.anim name") or "").strip()
    dur = durations.get(anim, 0.0)
    nf = fnum(row.get("float.num frames"), 1.0) or 1.0
    speed = fnum(row.get("float.anim speed mult"), 1.0) or 1.0
    eff = dur / speed if dur and speed else 0.0

    def at(field: str) -> float:
        return round(frac(row.get(field), nf) * eff, 3)

    return {
        "kind": "block" if fnum(row.get("bool.is block")) else
                "dodge" if fnum(row.get("bool.is dodge")) else "attack",
        "animation": anim,
        "anim_found": anim in durations,
        "anim_duration_s": round(dur, 3),
        "anim_speed_mult": round(speed, 3),
        "playback_s": round(eff, 3),
        "num_frames": nf,
        "num_techniques": int(fnum(row.get("long.num techniques"), 1)),
        "hesitate_s": at("float.anim hesitate point"),
        "impact_s": at("float.anim stop frame 1"),
        "impact2_s": at("float.anim stop frame 2"),
        "blocked_impact_s": at("float.anim blocked frame 1"),
        "acceptable_end_s": at("float.acceptable end time"),
        "hesitate_raw": fnum(row.get("float.anim hesitate point")),
        "stop_raw": fnum(row.get("float.anim stop frame 1")),
        "end_raw": fnum(row.get("float.acceptable end time")),
        "power_1": int(fnum(row.get("long.power 1"), 100)),
        "power_2": int(fnum(row.get("long.power 2"), 100)),
        "chance": fnum(row.get("float.chance"), 1.0),
        "attack_direction": row.get("long.attack direction 1", ""),
        "weapons": weapon_flags(row),
        "one_handed": int(fnum(row.get("bool.1 handed"))),
        "min_skill": fnum(row.get("float.min skill"), -100),
        "max_skill": fnum(row.get("float.max skill"), 999),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", type=Path, default=WS / "summary.json")
    ap.add_argument("--index", type=Path, default=None,
                    help="escribe un indice ligero {mod_id, name, counts} (para game/data)")
    args = ap.parse_args()
    try:  # la consola de Windows es cp1252 y hay nombres con kanji
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:  # noqa: BLE001 - consola que no lo soporte
        pass

    base = {}
    for row in read_jsonl(DUMPS / "records.jsonl"):
        base.setdefault(row.get("strid") or row.get("name"), row)
    known = {}
    merge_into(known, list(base.values()))
    for m in KNOWN_MODS:
        p = DUMPS / "mods" / m / "records.jsonl"
        if p.exists():
            merge_into(known, read_jsonl(p))

    # nombre -> strid, para detectar colisiones de nombre visible
    names_base: dict[str, str] = {}
    for row in base.values():
        names_base.setdefault(row.get("name", ""), row.get("strid", ""))

    durations = load_durations()
    manifest = {m["label"]: m for m in json.loads((WS / "manifest.json").read_text(encoding="utf-8"))}

    # quien declara cada strid: un strid con varios duenos del taller es un
    # registro que dos mods se parchean entre si (p. ej. MCA y MCA Battle Fury
    # comparten el namespace `...-More Combat Animation.mod`), no contenido nuevo.
    dumps_by_mod: dict[str, list[dict]] = {}
    for d in sorted(p for p in WS.iterdir() if p.is_dir()):
        recs = d / "records.jsonl"
        if recs.exists():
            dumps_by_mod[d.name] = read_jsonl(recs)
    owners: dict[str, set[str]] = {}
    for label, rows in dumps_by_mod.items():
        for row in rows:
            owners.setdefault(row.get("strid") or "", set()).add(label)

    mods: list[dict] = []
    for label, rows in dumps_by_mod.items():
        new: list[dict] = []
        shared: list[dict] = []
        patched: list[dict] = []
        redundant: list[dict] = []
        for row in rows:
            key = row.get("strid") or ""
            if key in known:
                changed = diff_fields(row, known[key])
                (patched if changed else redundant).append(dict(row, _changed=changed))
            elif len(owners.get(key, ())) > 1:
                shared.append(dict(row, _also=sorted(owners[key] - {label})))
            else:
                new.append(row)

        def by_type(rws: list[dict]) -> dict[str, int]:
            c: dict[str, int] = {}
            for r in rws:
                c[tname(int(r["typecode"]))] = c.get(tname(int(r["typecode"])), 0) + 1
            return dict(sorted(c.items(), key=lambda kv: -kv[1]))

        mods.append({
            "label": label,
            "mod_id": label.split("__")[0],
            "name": manifest.get(label, {}).get("name", label),
            "fcs_records": len(rows),
            "new": len(new),
            "shared": len(shared),
            "patched": len(patched),
            "redundant": len(redundant),
            "new_by_type": by_type(new),
            "shared_by_type": by_type(shared),
            "patched_by_type": by_type(patched),
            "_new": new,
            "_shared": shared,
            "_patched": patched,
        })

    # --- foco combate / equipo ------------------------------------------------
    techs = []
    techs_shared = []
    weapons, armours, races, stats, anims, animfiles, events = [], [], [], [], [], [], []
    for m in mods:
        for r in m["_new"] + m["_shared"]:
            tc = int(r["typecode"])
            item = {"mod": m["label"], "name": r.get("name", ""), "strid": r.get("strid", "")}
            if r.get("_also"):
                item["shared_with"] = r["_also"]
            if tc == 17:
                (techs_shared if item.get("shared_with") else techs).append(
                    dict(item, **technique_timing(r, durations)))
                continue
            if item.get("shared_with"):
                continue
            if tc == 2:
                weapons.append(dict(item, category=r.get("long.skill category", ""),
                                    cut=fnum(r.get("float.cut damage multiplier")),
                                    blunt=fnum(r.get("float.blunt damage multiplier")),
                                    reach=r.get("long.length", ""),
                                    weight=fnum(r.get("float.weight kg"))))
            elif tc == 3:
                armours.append(dict(item, slot=r.get("long.slot", ""),
                                    cls=r.get("long.class", ""),
                                    material=r.get("long.material type", "")))
            elif tc == 7:
                races.append(item)
            elif tc == 25:
                stats.append(item)
            elif tc == 24:
                anims.append(dict(item, file=r.get("string.file name", ""),
                                  length=fnum(r.get("float.length"))))
            elif tc == 112:
                animfiles.append(dict(item, path=r.get("filename.male animation", "")
                                      or r.get("filename.female animation", "")))
            elif tc == 105:
                events.append(item)

    # parches sobre tecnicas/armas/armaduras existentes
    tech_patches = []
    retimes = []
    TIMING = ("float.anim hesitate point", "float.anim stop frame 1",
              "float.anim stop frame 2", "float.acceptable end time",
              "float.anim speed mult", "float.num frames")
    for m in mods:
        for r in m["_patched"]:
            if int(r["typecode"]) != 17:
                continue
            tech_patches.append({"mod": m["label"], "name": r.get("name", ""),
                                 "strid": r.get("strid", ""),
                                 "changed": r["_changed"]})
            if not any(f in r["_changed"] for f in TIMING):
                continue
            old = known[r["strid"]]
            new_row = dict(old)
            new_row.update({k: v for k, v in r.items() if v not in (None, "") and k not in META})
            o = technique_timing(old, durations)
            n = technique_timing(new_row, durations)
            retimes.append({
                "mod": m["label"], "name": r.get("name", ""), "strid": r.get("strid", ""),
                "changed": [f for f in r["_changed"] if f in TIMING],
                "before": {k: o[k] for k in ("hesitate_s", "impact_s", "impact2_s",
                                             "acceptable_end_s", "anim_speed_mult", "num_frames")},
                "after": {k: n[k] for k in ("hesitate_s", "impact_s", "impact2_s",
                                            "acceptable_end_s", "anim_speed_mult", "num_frames")},
            })

    collisions = []
    for m in mods:
        for r in m["_new"]:
            tc = int(r["typecode"])
            if tc not in FOCUS:
                continue
            nm = r.get("name", "")
            other = names_base.get(nm)
            if other and other != r.get("strid") and not nm.startswith("_"):
                collisions.append({"mod": m["label"], "name": nm, "type": tname(tc),
                                   "new_strid": r.get("strid"), "base_strid": other})

    summary = {
        "source_base": "re/kenshi/dumps/records.jsonl",
        "known_mods": list(KNOWN_MODS),
        "mods": [{k: v for k, v in m.items() if not k.startswith("_")} for m in mods],
        "techniques_new": techs,
        "techniques_shared": techs_shared,
        "techniques_patched": tech_patches,
        "techniques_retimed": retimes,
        "weapons_new": weapons,
        "armours_new": armours,
        "races_new": races,
        "stats_new": stats,
        "animations_new": anims,
        "animation_files_new": animfiles,
        "animation_events_new": events,
        "name_collisions": collisions,
    }
    args.json.parent.mkdir(parents=True, exist_ok=True)
    args.json.write_text(json.dumps(summary, indent=1, ensure_ascii=False), encoding="utf-8")

    if args.index:
        index = {
            "meta": {
                "generated_by": "scripts/mods_workshop_diff.py --index",
                "source": "workshop de Kenshi (233860) + re/kenshi/dumps (fuera de git)",
                "note": "solo indices: id, nombre y conteos; el contenido no se versiona",
            },
            "mods": [
                {
                    "mod_id": m["mod_id"],
                    "name": m["name"],
                    "label": m["label"],
                    "fcs_records": m["fcs_records"],
                    "new": m["new"],
                    "shared": m["shared"],
                    "patched": m["patched"],
                    "counts": m["new_by_type"],
                }
                for m in mods
            ],
        }
        args.index.parent.mkdir(parents=True, exist_ok=True)
        args.index.write_text(json.dumps(index, indent=1, ensure_ascii=False) + "\n",
                              encoding="utf-8")
        print(f"-> {args.index}")

    # --- salida por pantalla --------------------------------------------------
    print(f"{len(mods)} mods procesados ({sum(1 for m in mods if m['fcs_records'])} con registros)"
          f"  |  base {len(base)} strids\n")
    print("## conteos por mod\n")
    print("| mod | id | regs | nuevos | compartidos | parches | redundantes | tipos nuevos |")
    print("|---|---|---|---|---|---|---|---|")
    for m in mods:
        t = ", ".join(f"{k} {v}" for k, v in list(m["new_by_type"].items())[:6])
        print(f"| {m['name']} | {m['mod_id']} | {m['fcs_records']} | {m['new']} | "
              f"{m['shared']} | {m['patched']} | {m['redundant']} | {t or '—'} |")

    print("\n## tecnicas nuevas\n")
    print(f"{len(techs)} tecnicas nuevas, {len(techs_shared)} compartidas entre mods, "
          f"{len(tech_patches)} parcheadas\n")
    print("| # | tecnica | mod | anim | dur | speed | hesitate | impacto | fin | power | chance | armas | anim? |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for i, t in enumerate(sorted(techs, key=lambda x: (x["mod"], x["name"])), 1):
        print(f"| {i} | {t['name']} | {t['mod']} | {t['animation']} | {t['anim_duration_s']} | "
              f"{t['anim_speed_mult']} | {t['hesitate_s']} | {t['impact_s']} | {t['acceptable_end_s']} | "
              f"{t['power_1']} | {round(t['chance'], 2)} | {','.join(t['weapons']) or '—'} | "
              f"{'si' if t['anim_found'] else 'NO'} |")

    print("\n## tecnicas compartidas (mismo strid en varios mods)\n")
    for t in sorted(techs_shared, key=lambda x: (x["strid"], x["mod"])):
        print(f"- {t['name']}  [{t['mod']}]  {t['strid']}  tambien: {','.join(t['shared_with'])}")

    print("\n## tecnicas de la base parcheadas\n")
    for t in tech_patches:
        print(f"- {t['name']}  [{t['mod']}]  {t['strid']}  campos: {','.join(t['changed'])}")

    print("\n## retiming de tecnicas de la base (antes -> despues, segundos)\n")
    print("| tecnica | mod | hesitate | impacto | fin | speed | campos |")
    print("|---|---|---|---|---|---|---|")
    for t in retimes:
        b, a = t["before"], t["after"]
        def d(k: str) -> str:
            if b[k] == a[k]:
                return f"{a[k]}"
            return f"{b[k]} -> {a[k]}"
        print(f"| {t['name']} | {t['mod']} | {d('hesitate_s')} | {d('impact_s')} | "
              f"{d('acceptable_end_s')} | {d('anim_speed_mult')} | {len(t['changed'])} |")

    print("\n## armas nuevas\n")
    for w in sorted(weapons, key=lambda x: (x["mod"], x["name"])):
        print(f"- {w['name']}  [{w['mod']}]  cat={w['category']} cut={round(w['cut'], 3)} "
              f"blunt={round(w['blunt'], 3)} reach={w['reach']} kg={round(w['weight'], 3)}")
    print("\n## armaduras nuevas\n")
    for a in sorted(armours, key=lambda x: (x["mod"], x["name"])):
        print(f"- {a['name']}  [{a['mod']}]  slot={a['slot']} class={a['cls']} mat={a['material']}")
    print("\n## razas nuevas\n")
    for r in races:
        print(f"- {r['name']}  [{r['mod']}]  {r['strid']}")
    print("\n## stats nuevos\n")
    for s in stats:
        print(f"- {s['name']}  [{s['mod']}]")
    print(f"\n## animaciones nuevas: {len(anims)}  animation_file: {len(animfiles)}  events: {len(events)}")
    for a in animfiles:
        print(f"- ANIMATION_FILE {a['name']}: {a['path']}  [{a['mod']}]")
    print("\n## colisiones de nombre\n")
    for c in collisions:
        print(f"- {c['name']}: nuevo {c['new_strid']} vs base {c['base_strid']} [{c['mod']}]")
    print(f"\n-> {args.json}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
