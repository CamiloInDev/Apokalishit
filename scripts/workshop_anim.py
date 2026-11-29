#!/usr/bin/env python3
"""workshop_anim.py - inventario y medida de los mods de animacion de Kenshi.

Recorre la carpeta del Workshop de Steam y, por cada item (mod), identifica el
mod, lista sus `.skeleton` (huesos, version, sexo/animal) y MIDE todas sus
animaciones con el parser de `ogre_keyframes.py`. Compara contra la base del
juego (`anim_all.csv`) y clasifica las animaciones por nombre.

Todo se escribe en `re/kenshi/reference/` y `re/kenshi/dumps/`, que estan
IGNORADOS por git: los mods son de terceros y solo se miden, no se copian.

Uso:
    # inventario + medida + comparacion (lo normal)
    python scripts/workshop_anim.py inventory

    # tabla de animaciones de espada con direccion medida
    python scripts/workshop_anim.py katana --mods 1975098793,1691422256

    # perfil de una animacion concreta (poses: pico, alcance, recorrido)
    python scripts/workshop_anim.py profile --skeleton "..." --anim "katana_zangeki1"

Salidas por defecto:
    re/kenshi/reference/workshop_anim.csv       item,mod,skeleton,animation,...
    re/kenshi/reference/workshop_skeletons.csv  un renglon por .skeleton
    re/kenshi/reference/workshop_summary.json   conteos, nuevas, retimadas
    re/kenshi/reference/workshop_katana.csv     espada: duracion + geometria

Las rutas se pueden cambiar con --root, --base, --out.
"""
from __future__ import annotations

import argparse
import csv
import json
import math
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ogre_keyframes as ok  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_WORKSHOP = Path(r"C:\Program Files (x86)\Steam\steamapps\workshop\content\233860")
DEFAULT_BASE = ROOT / "re" / "kenshi" / "dumps" / "anim_all.csv"
DEFAULT_REF = ROOT / "re" / "kenshi" / "reference"

# nombres del Biped de 3ds Max (los mismos de ogre_measure.py)
B = {
    "root": "Bip01",
    "pelvis": "Bip01 Pelvis",
    "spine2": "Bip01 Spine2",
    "neck": "Bip01 Neck",
    "head": "Bip01 Head",
    "upperarm_r": "Bip01 R UpperArm",
    "forearm_r": "Bip01 R Forearm",
    "hand_r": "Bip01 R Hand",
    "upperarm_l": "Bip01 L UpperArm",
    "hand_l": "Bip01 L Hand",
    "thigh_r": "Bip01 R Thigh",
    "calf_r": "Bip01 R Calf",
    "foot_r": "Bip01 R Foot",
    "toe_r": "Bip01 R Toe0",
}

# --------------------------------------------------------------------------- #
# clasificacion por nombre
# --------------------------------------------------------------------------- #
# Las palabras son prefijos/subcadenas en minusculas. El orden importa: gana el
# primer grupo que casa.
CATEGORIES = [
    ("bloqueo", ("block", "blk", "parry", "guard")),
    ("esquiva", ("dodge", "sidestep", "stepback", "roll dodge", "risky dodge",
                 "evade", "fast dodge")),
    ("ataque", ("chop", "cut", "slash", "strike", "attack", "attk", "combo",
                "swing", "thrust", "stab", "kick", "punch", "jab", "elbow",
                "headbutt", "uppercut", "shotei", "blow", "zangeki", "rengeki",
                "dageki", "harai", "tuki", "tsuki", "issen", "oroshi",
                "kiriharai", "nagiharai", "yoroinuki", "oraora", "hit", "smash",
                "slam", "big", "heavy", "arc", "slice", "sweep", "spin",
                "bunmawashi", "nitoryu", "poke", "shot", "shoot")),
    ("idle", ("idle", "stand", "breath", "stance", "taunt", "posture", "sit",
              "sleep", "hand2", "handchest", "handhead", "handribs",
              "handshoulder", "handtowounds", "hand2", "gotobed", "kneel",
              "squat", "crouch idle", "foetal", "rest", "t pose", "bowing")),
    ("locomocion", ("walk", "run", "jog", "sprint", "strafe", "crawl", "limp",
                    "climb", "swim", "jump", "hop")),
    ("trabajo", ("craft", "smith", "research", "cook", "farm", "mine", "harvest",
                 "medic", "use", "pickup", "carry", "haul", "tanning", "leather")),
]

WEAPONS = [
    ("katana", ("katana", "nitoryu", "wakizashi", "zangeki", "rengeki",
                "tuki", "tsuki", "harai", "kiriharai", "yoroinuki", "issen",
                "chiburi", "nagiharai")),
    ("sable", ("saber", "sabre")),
    ("espada", ("sword", "blade", "great sword", "heavy sword", "slash",
                "orochi", "slice", "cleave")),
    ("pesada", ("heavy", "blunt", "hatchet", "axe", "club", "hammer", "mace")),
    ("asta", ("pole", "polearm", "naginata", "spear", "staff")),
    ("arco", ("bow", "arrow", "aim", "shoot", "nock", "reload")),
    ("desarmado", ("unarmed", "ma ", "ma_", "kick", "punch", "jab", "elbow",
                   "headbutt", "uppercut", "shotei", "oraora", "grapple")),
]

DIRECTIONS = [
    ("lateral", ("harai", "nagiharai", "kiriharai", "level", "side", "sweep",
                 "left", "right", "yoko", "horizontal", "arc", "spin",
                 "bunmawashi", "winding", "figure eight")),
    ("descendente", ("down", "zangeki", "kesa", "oroshi", "overhead", "high",
                     "slam", "smash", "chop", "big chop", "desperate", "jump slash")),
    ("estocada", ("tuki", "tsuki", "thrust", "stab", "pierce", "yoroinuki",
                  "poke", "tuki")),
    ("combo", ("rengeki", "combo", "double", "three", "x cut", "one two",
               "twin", "dual", "two step", "advancing")),
]


def classify(name: str) -> str:
    low = name.lower()
    # "nitoryu stance bushi" o "stand 1 katana MCA 1" llevan verbo de arma en el
    # nombre pero son esperas: si huele a stance/idle y no hay verbo de golpe,
    # manda el idle.
    if any(k in low for k in ("stance", "idle", "stand")):
        if not any(k in low for k in ("attack", "attk", "strike", "combo",
                                      "zangeki", "rengeki", "chop", "cut",
                                      "slash", "thrust", "stab")):
            return "idle"
    for cat, keys in CATEGORIES:
        if any(k in low for k in keys):
            return cat
    return "otro"


def weapon_of(name: str) -> str:
    low = name.lower()
    for w, keys in WEAPONS:
        if any(k in low for k in keys):
            return w
    return ""


def direction_of(name: str) -> str:
    low = name.lower()
    for d, keys in DIRECTIONS:
        if any(k in low for k in keys):
            return d
    return ""


# --------------------------------------------------------------------------- #
# inventario del workshop
# --------------------------------------------------------------------------- #
@dataclass
class Item:
    id: str
    path: Path
    mods: list[str] = field(default_factory=list)
    title: str = ""
    tags: list[str] = field(default_factory=list)
    last_update: str = ""
    mod_bytes: int = 0
    files: dict[str, int] = field(default_factory=dict)

    @property
    def mod(self) -> str:
        return " + ".join(self.mods) if self.mods else "(sin .mod)"


@dataclass
class SkeletonInfo:
    item: Item
    path: Path                 # ruta absoluta
    rel: str                   # ruta relativa al item
    mod: str
    version: str
    bones: int
    animations: int
    links: int
    family: str
    sex: str

    @property
    def label(self) -> str:
        return f"{self.item.id}/{self.rel}"


def read_info(path: Path) -> dict:
    try:
        root = ET.fromstring(path.read_text(encoding="utf-8", errors="replace"))
    except Exception:                                        # noqa: BLE001
        return {}
    out = {"title": (root.findtext("title") or "").strip(),
           "mod": (root.findtext("mod") or "").strip(),
           "last_update": (root.findtext("lastUpdate") or "").strip(),
           "tags": [t.text or "" for t in root.findall("tags/string")]}
    return out


def scan_items(root: Path) -> list[Item]:
    items: list[Item] = []
    for d in sorted(p for p in root.iterdir() if p.is_dir()):
        it = Item(id=d.name, path=d)
        mods = sorted(d.rglob("*.mod"))
        it.mods = [m.stem for m in mods]
        it.mod_bytes = sum(m.stat().st_size for m in mods)
        infos = sorted(d.rglob("*.info"))
        for inf in infos:
            data = read_info(inf)
            if data and (not it.title or len(data.get("title", "")) > len(it.title)):
                it.title = data.get("title") or it.title
                it.tags = data.get("tags") or it.tags
                it.last_update = data.get("last_update") or it.last_update
        counts: dict[str, int] = {}
        for f in d.rglob("*"):
            if f.is_file():
                counts[f.suffix.lower() or "(sin ext)"] = counts.get(
                    f.suffix.lower() or "(sin ext)", 0) + 1
        it.files = counts
        items.append(it)
    return items


def mod_for(path: Path, item: Item) -> str:
    """El .mod del subarbol mas cercano; si no hay, el del item."""
    parent = path.parent
    while parent != item.path.parent:
        for m in parent.glob("*.mod"):
            return m.stem
        if parent == item.path:
            break
        parent = parent.parent
    return " + ".join(item.mods) if item.mods else "(sin .mod)"


def family_of(sk: ok.Skeleton, rel: str) -> tuple[str, str]:
    """(familia, sexo). Humano = rig Biped de 30 huesos; arco = props con mas.

    El rig femenino NO es todo `Bip01`: lleva dos huesos extra (`L Boob`,
    `R Boob`) y el contador baja a 28 de 30, asi que se mira la mayoria y no
    `all()` (con `all()` todas las hembras caian en "otro (animal?)").
    """
    low = rel.lower()
    biped = sum(b.name.startswith("Bip01") for b in sk.bones) if sk.bones else 0
    if sk.bones and len(sk.bones) == 30 and biped >= 25:
        sex = "female" if ("female" in low or "_f." in low or "_f/" in low) else "male"
        return "humano", sex
    if "bow" in low:
        return "arco (prop)", ""
    if sk.bones and biped < 25:
        return "otro (animal?)", ""
    return "otro", ""


def scan_skeletons(items: list[Item]) -> list[SkeletonInfo]:
    out: list[SkeletonInfo] = []
    for it in items:
        for f in sorted(it.path.rglob("*.skeleton")):
            sk = ok.parse_skeleton(f)
            rel = str(f.relative_to(it.path))
            fam, sex = family_of(sk, rel)
            out.append(SkeletonInfo(item=it, path=f, rel=rel,
                                    mod=mod_for(f, it), version=sk.version,
                                    bones=len(sk.bones),
                                    animations=len(sk.animations),
                                    links=len(sk.links), family=fam, sex=sex))
    return out


# --------------------------------------------------------------------------- #
# comparacion con la base del juego
# --------------------------------------------------------------------------- #
def load_base(path: Path) -> dict[str, list[tuple[str, float]]]:
    per: dict[str, list[tuple[str, float]]] = {}
    if not path.exists():
        print(f"[!] no existe la base {path}; se omite la comparacion")
        return per
    with path.open(encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            per.setdefault(row["animation"], []).append(
                (row["skeleton"], float(row["duration_s"])))
    return per


def base_duration(base, name: str, sex: str):
    cands = base.get(name)
    if not cands:
        return None
    want = "female_skeleton.skeleton" if sex == "female" else "male_skeleton.skeleton"
    for skeleton, dur in cands:
        if skeleton == want:
            return dur
    return cands[0][1]


# --------------------------------------------------------------------------- #
# geometria de la animacion (deltas sobre el bind, como ogre_measure.py)
# --------------------------------------------------------------------------- #
def local_pose(sk: ok.Skeleton, anim: ok.Animation, t: float):
    out = {}
    for bone in sk.bones:
        track = anim.tracks.get(bone.name)
        if track is None:
            out[bone.name] = (bone.rotation, bone.position)
            continue
        rot, trans = ok.sample_track(track, t)
        out[bone.name] = (ok.q_mul(bone.rotation, rot),
                          tuple(bone.position[i] + trans[i] for i in range(3)))
    return out


def world_positions(sk, local):
    return {n: p for n, (p, _r) in ok.world_transforms(sk, local).items()}


def swing_profile(sk: ok.Skeleton, anim: ok.Animation, steps: int = 32) -> dict:
    """Perfil del gesto de la mano derecha respecto a la pelvis.

    - `peak_frac`: instante en que la mano esta mas alta (amago real).
    - `reach_frac`: instante de maxima extension adelante.
    - `impact_frac`: instante de maxima VELOCIDAD de la mano (el golpe). Mas
      robusto que peak/reach: en un latigazo lateral los dos maximos pueden
      caer en la misma muestra y el desplazamiento sale 0.
    - `stroke_u`: desplazamiento de la mano en la ventana del golpe, relativo a
      la pelvis: x lateral, y arriba/abajo, z adelante.
    """
    dur = anim.duration or 1e-6
    hand = B["hand_r"]
    pelvis = B["pelvis"]
    if hand not in [b.name for b in sk.bones]:
        return {}
    samples = []
    for i in range(steps + 1):
        t = dur * i / steps
        w = world_positions(sk, local_pose(sk, anim, t))
        rel = tuple(w[hand][a] - w[pelvis][a] for a in range(3))
        samples.append((t, rel, w))
    peak_t, peak = max(((t, rel) for t, rel, _ in samples), key=lambda p: p[1][1])
    reach_t, reach = max(((t, rel) for t, rel, _ in samples), key=lambda p: p[1][2])
    # velocidad de la mano entre muestras consecutivas
    best = (0.0, 1, 0.0)
    for i in range(1, len(samples)):
        dt = samples[i][0] - samples[i - 1][0]
        if dt <= 0:
            continue
        d = math.dist(samples[i][1], samples[i - 1][1]) / dt
        if d > best[0]:
            best = (d, i, samples[i][0])
        elif d == best[0]:
            best = (best[0], best[1], best[2])
    _speed, vi, impact_t = best
    lo = max(0, vi - 1)
    hi = min(len(samples) - 1, vi + 1)
    stroke_imp = tuple(samples[hi][1][k] - samples[lo][1][k] for k in range(3))
    # recorrido amago -> impacto (lo que dibuja el golpe entero). Si peak y
    # reach caen en la misma muestra (animaciones cortas) se usa la ventana
    # instantanea, que es mas ruidosa pero no degenera.
    stroke = tuple(reach[k] - peak[k] for k in range(3))
    if max(abs(v) for v in stroke) < 0.2:
        stroke = stroke_imp
    comp = {"x": abs(stroke[0]), "y": abs(stroke[1]), "z": abs(stroke[2])}
    m = max(comp.values()) or 1.0
    # umbral 0.7: un corte descendente arrastra tambien Z (el cuerpo avanza),
    # asi que "solo z" no basta para llamarlo estocada; se valida con la base:
    # `chop down` (-0.01,-5.28,+4.67) sale descendente y `katana_tuki1`
    # (+1.74,-2.08,+4.51) sale adelante.
    if abs(stroke[1]) >= 0.7 * m and stroke[1] < 0:
        stroke_class = "descendente"
    elif comp["x"] >= 0.7 * m:
        stroke_class = "lateral"
    elif stroke[2] > 0:
        stroke_class = "adelante"
    else:
        stroke_class = "retroceso"
    root = (samples[-1][2][pelvis][2] - samples[0][2][pelvis][2])
    return {
        "duration_s": round(anim.duration, 4),
        "peak_frac": round(peak_t / dur, 3),
        "reach_frac": round(reach_t / dur, 3),
        "impact_frac": round(impact_t / dur, 3),
        "hand_speed_max_u_s": round(best[0], 1),
        "hand_peak_rel_pelvis_u": [round(v, 2) for v in peak],
        "hand_reach_rel_pelvis_u": [round(v, 2) for v in reach],
        "range_u": {"x": round(max(s[1][0] for s in samples) - min(s[1][0] for s in samples), 2),
                    "y": round(max(s[1][1] for s in samples) - min(s[1][1] for s in samples), 2),
                    "z": round(max(s[1][2] for s in samples) - min(s[1][2] for s in samples), 2)},
        "stroke_u": [round(v, 2) for v in stroke],
        "stroke_impact_u": [round(v, 2) for v in stroke_imp],
        "stroke_class": stroke_class,
        "root_advance_u": round(root, 2),
        "root_advance_m": round(root * 0.1, 3),
    }


# --------------------------------------------------------------------------- #
# salidas
# --------------------------------------------------------------------------- #
def write_skeletons(skels: list[SkeletonInfo], out: Path) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["item", "mod", "skeleton", "bones", "version", "animations",
                    "links", "family", "sex", "bytes"])
        for s in skels:
            w.writerow([s.item.id, s.mod, s.rel, s.bones, s.version,
                        s.animations, s.links, s.family, s.sex,
                        s.path.stat().st_size])


def measure(skels: list[SkeletonInfo], base) -> list[dict]:
    rows: list[dict] = []
    for s in skels:
        sk = ok.parse_skeleton(s.path)
        for anim in sk.animations.values():
            bd = base_duration(base, anim.name, s.sex)
            if bd is None:
                status = "nueva"
            elif abs(bd - anim.duration) > 5e-4:
                status = "retimada"
            else:
                status = "igual"
            rows.append({
                "item": s.item.id,
                "mod": s.mod,
                "skeleton": s.rel,
                "animation": anim.name,
                "duration_s": round(anim.duration, 4),
                "keyframes": anim.keyframe_count,
                "tracks": len(anim.tracks),
                "bones": s.bones,
                "version": s.version,
                "family": s.family,
                "sex": s.sex,
                "category": classify(anim.name),
                "weapon": weapon_of(anim.name),
                "direction": direction_of(anim.name),
                "status": status,
                "base_duration_s": "" if bd is None else round(bd, 4),
            })
    return rows


def write_rows(rows: list[dict], out: Path, fields: list[str]) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=fields, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)


# --------------------------------------------------------------------------- #
# subcomandos
# --------------------------------------------------------------------------- #
def cmd_inventory(args) -> int:
    items = scan_items(args.root)
    skels = scan_skeletons(items)
    base = load_base(args.base)
    rows = measure(skels, base)
    fields = ["item", "mod", "skeleton", "animation", "duration_s", "keyframes",
              "tracks", "bones", "version", "family", "sex", "category",
              "weapon", "direction", "status", "base_duration_s"]
    write_rows(rows, args.out, fields)
    write_skeletons(skels, args.ref / "workshop_skeletons.csv")

    # resumen
    humans = [r for r in rows if r["family"] == "humano"]
    new = sorted({r["animation"] for r in rows if r["status"] == "nueva"})
    retimed = sorted({r["animation"] for r in rows if r["status"] == "retimada"})
    same = sorted({r["animation"] for r in rows if r["status"] == "igual"})
    per_item = {}
    for r in rows:
        e = per_item.setdefault(r["item"], {"mod": r["mod"], "anims": 0,
                                            "new": 0, "retimed": 0})
        e["anims"] += 1
        e["new"] += r["status"] == "nueva"
        e["retimed"] += r["status"] == "retimada"
    summary = {
        "generado_por": "scripts/workshop_anim.py",
        "aviso": "Mods de terceros: solo se miden, no se copian al juego.",
        "workshop": str(args.root),
        "items": len(items),
        "items_con_skeleton": len({s.item.id for s in skels}),
        "skeletons": len(skels),
        "animaciones": len(rows),
        "nombres_unicos": len({r["animation"] for r in rows}),
        "humanos": {
            "skeletons": sum(1 for s in skels if s.family == "humano"),
            "animaciones": len(humans),
            "male": len([r for r in humans if r["sex"] == "male"]),
            "female": len([r for r in humans if r["sex"] == "female"]),
        },
        "otros_skeletons": [{"skeleton": s.label, "family": s.family,
                             "bones": s.bones} for s in skels
                            if s.family != "humano"],
        "base_animaciones": len(base),
        "nuevas": len(new),
        "retimadas": len(retimed),
        "iguales": len(same),
        "nombres_nuevos": new,
        "nombres_retimados": retimed,
        "por_item": per_item,
        "por_categoria": {},
        "por_arma": {},
    }
    for r in rows:
        summary["por_categoria"][r["category"]] = summary["por_categoria"].get(
            r["category"], 0) + 1
        if r["weapon"]:
            summary["por_arma"][r["weapon"]] = summary["por_arma"].get(
                r["weapon"], 0) + 1
    args.ref.mkdir(parents=True, exist_ok=True)
    (args.ref / "workshop_summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=1), encoding="utf-8")

    print(f"items: {len(items)}  con .skeleton: {summary['items_con_skeleton']}  "
          f"skeletons: {len(skels)}  animaciones: {len(rows)}")
    print(f"nuevas: {len(new)}  retimadas: {len(retimed)}  iguales: {len(same)}  "
          f"base: {len(base)} nombres")
    print(f"-> {args.out}")
    print(f"-> {args.ref / 'workshop_skeletons.csv'}")
    print(f"-> {args.ref / 'workshop_summary.json'}")
    return 0


def cmd_katana(args) -> int:
    items = scan_items(args.root)
    if args.mods:
        wanted = {m.strip() for m in args.mods.split(",")}
        items = [it for it in items if it.id in wanted]
    skels = scan_skeletons(items)
    base = load_base(args.base)
    rows = [r for r in measure(skels, base)
            if r["family"] == "humano" and r["category"] == "ataque"
            and r["weapon"] in ("katana", "sable", "espada")]
    # perfil geometrico por animacion (una vez por nombre y sexo)
    cache: dict[tuple[str, str], dict] = {}
    if args.profile:
        for s in skels:
            if s.family != "humano" or s.sex != "male":
                continue
            # las variantes `_Savage` son copias con retoques: se mide solo la
            # principal para que el perfil del CSV sea uno por (item, animacion)
            if "_savage" in s.path.name.lower():
                continue
            sk = ok.parse_skeleton(s.path)
            for anim in sk.animations.values():
                if classify(anim.name) != "ataque":
                    continue
                if weapon_of(anim.name) not in ("katana", "sable", "espada"):
                    continue
                cache[(s.item.id, anim.name)] = swing_profile(sk, anim)
    for r in rows:
        prof = cache.get((r["item"], r["animation"]), {})
        r["peak_frac"] = prof.get("peak_frac", "")
        r["reach_frac"] = prof.get("reach_frac", "")
        r["impact_frac"] = prof.get("impact_frac", "")
        r["hand_speed_max"] = prof.get("hand_speed_max_u_s", "")
        r["stroke"] = "/".join(str(v) for v in prof.get("stroke_u", []))
        r["stroke_class"] = prof.get("stroke_class", "")
        r["root_advance_u"] = prof.get("root_advance_u", "")
        r["range_x_u"] = prof.get("range_u", {}).get("x", "")
        r["range_y_u"] = prof.get("range_u", {}).get("y", "")
        r["range_z_u"] = prof.get("range_u", {}).get("z", "")
    out = args.ref / "workshop_katana.csv"
    write_rows(rows, out, ["item", "mod", "skeleton", "animation", "duration_s",
                           "keyframes", "tracks", "sex", "weapon", "direction",
                           "status", "base_duration_s", "peak_frac", "reach_frac",
                           "impact_frac", "hand_speed_max", "stroke",
                           "stroke_class", "range_x_u", "range_y_u",
                           "range_z_u", "root_advance_u"])
    print(f"ataques de espada: {len(rows)}  "
          f"con perfil: {sum(1 for r in rows if r['stroke_class'])}")
    print(f"-> {out}")
    return 0


def cmd_chains(args) -> int:
    """Cadena de animaciones: la pose final de A == la inicial de B.

    Los mods de combate se autorizan como combos encadenados; aqui se mide el
    parecido entre el ultimo frame de cada animacion y el primero de las demas
    (posiciones mundiales de pelvis/manos/pies/cabeza).
    """
    items = scan_items(args.root)
    if args.mods:
        wanted = {m.strip() for m in args.mods.split(",")}
        items = [it for it in items if it.id in wanted]
    keys = ["Bip01 Pelvis", "Bip01 Head", "Bip01 R Hand", "Bip01 L Hand",
            "Bip01 R Foot", "Bip01 L Foot", "Bip01 R Toe0", "Bip01 L Toe0"]

    def desc(sk, anim, t):
        w = world_positions(sk, local_pose(sk, anim, t))
        # relativo a la pelvis: quita el avance de raiz horneado (los mods
        # desplazan todo el cuerpo y luego encadenan; si no se resta, dos
        # animaciones identicas salen a 1.12 u por pura traslacion).
        base = w[keys[0]]
        return [tuple(w[k][i] - base[i] for i in range(3))
                for k in keys if k in w]

    out = []
    for s in scan_skeletons(items):
        if s.family != "humano" or s.sex != "male":
            continue
        sk = ok.parse_skeleton(s.path)
        anims = {n: a for n, a in sk.animations.items()
                 if classify(n) in ("ataque", "bloqueo", "idle")
                 and (classify(n) == "ataque" or "katana" in n.lower()
                      or n.lower().startswith("nitoryu"))}
        if len(anims) < 2:
            continue
        starts = {n: desc(sk, a, 0.0) for n, a in anims.items()}
        ends = {n: desc(sk, a, a.duration) for n, a in anims.items()}
        for a_name, end in ends.items():
            best = None
            for b_name, start in starts.items():
                if b_name == a_name or len(start) != len(end):
                    continue
                d = max(math.dist(p, q) for p, q in zip(end, start))
                if best is None or d < best[0]:
                    best = (d, b_name)
            if best and best[0] <= args.tol:
                out.append({"item": s.item.id, "skeleton": s.rel,
                            "from": a_name, "to": best[1],
                            "max_dist_u": round(best[0], 2)})
    path = args.ref / "workshop_chains.csv"
    write_rows(out, path, ["item", "skeleton", "from", "to", "max_dist_u"])
    print(f"enlaces (<= {args.tol} u): {len(out)}")
    for r in out:
        print(f"  {r['item']}  {r['from']}  ->  {r['to']}   ({r['max_dist_u']} u)")
    print(f"-> {path}")
    return 0


def cmd_profile(args) -> int:
    sk = ok.parse_skeleton(Path(args.skeleton))
    base = load_base(args.base)
    names = args.anim or sorted(sk.animations)
    out = []
    for name in names:
        anim = sk.animations.get(name)
        if anim is None:
            print(f"[!] no existe {name!r}")
            continue
        prof = swing_profile(sk, anim, steps=args.steps)
        prof.update({
            "animation": name,
            "skeleton": sk.path.name,
            "version": sk.version,
            "tracks": len(anim.tracks),
            "keyframes": anim.keyframe_count,
            "category": classify(name),
            "weapon": weapon_of(name),
            "direction": direction_of(name),
            "status": ("nueva" if base_duration(base, name, "male") is None
                       else "existe"),
            "base_duration_s": base_duration(base, name, "male"),
        })
        out.append(prof)
        print(json.dumps(prof, ensure_ascii=False))
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(out, ensure_ascii=False, indent=1),
                             encoding="utf-8")
        print(f"-> {args.json}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", type=Path, default=DEFAULT_WORKSHOP,
                    help="carpeta del Workshop (content/233860)")
    ap.add_argument("--base", type=Path, default=DEFAULT_BASE,
                    help="anim_all.csv de la base del juego")
    ap.add_argument("--ref", type=Path, default=DEFAULT_REF,
                    help="carpeta de salida (ignorada por git)")
    sub = ap.add_subparsers(dest="cmd")

    inv = sub.add_parser("inventory", help="inventario + medida + comparacion")
    inv.add_argument("--out", type=Path,
                     default=DEFAULT_REF / "workshop_anim.csv")
    inv.set_defaults(func=cmd_inventory)

    kat = sub.add_parser("katana", help="ataques de espada + geometria")
    kat.add_argument("--mods", default="", help="ids de item separados por coma")
    kat.add_argument("--profile", action="store_true",
                     help="mide la geometria (mas lento)")
    kat.set_defaults(func=cmd_katana)

    prof = sub.add_parser("profile", help="perfil de una animacion")
    prof.add_argument("--skeleton", required=True)
    prof.add_argument("--anim", action="append", default=[])
    prof.add_argument("--steps", type=int, default=32)
    prof.add_argument("--json", type=Path, default=None)
    prof.set_defaults(func=cmd_profile)

    ch = sub.add_parser("chains", help="cadenas pose final -> pose inicial")
    ch.add_argument("--mods", default="", help="ids de item separados por coma")
    ch.add_argument("--tol", type=float, default=1.0,
                    help="distancia maxima (u) para considerar enlace")
    ch.set_defaults(func=cmd_chains)
    return ap


def main(argv: list[str] | None = None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)
    if not getattr(args, "func", None):
        args.func = cmd_inventory
        args.out = DEFAULT_REF / "workshop_anim.csv"
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
