#!/usr/bin/env python3
"""retarget_mca.py - retarget LOCAL de un clip de MCA al rig M0 (prueba de concepto).

Lee una animacion del `.skeleton` de un mod de Kenshi (More Combat Animation
Extended, item `1975098793`), mapea su rig Biped de 30 huesos al rig M0 de 20
huesos y escribe los DELTAS DE ROTACION ya expresados en el mundo de nuestro rig.

Que NO hace: no escribe nada en `game/`. El JSON va a `re/kenshi/reference/`,
que esta en `.gitignore`. Los mods son de terceros y su licencia es la del
Workshop: esto es material de REFERENCIA para mirar y medir en local, nunca un
asset del juego (regla 1 de `CLAUDE.md`).

Metodo (ver `docs/anim-retarget.md`)
-----------------------------------
1. Pose local de cada hueso del mod en el instante t (clave + bind, con la misma
   `local_pose` que usan las medidas de `workshop_anim.py`).
2. Rotacion MUNDIAL de cada hueso y delta respecto al bind:
       D(t) = W(t) * W_bind^-1
3. El rig de Kenshi mira a +Z y el nuestro a -Z (los dos con la derecha en -X).
   El cambio de sistema es el ESPEJO M = diag(1, 1, -1), asi que el delta se
   transporta con D_t = M * D * M. En cuaterniones (x,y,z,w) eso es
   (-x, -y, z, w): el eje se refleja y el angulo cambia de signo (una reflexion
   conjugando una rotacion sigue siendo una rotacion).
4. La raiz horneada (`Bip01`, que avanza la pelvis 1,5-1,7 m de mediana en MCA)
   y los huesos que el rig M0 no tiene (dedos de pie, mandibula, Props del arma)
   se tiran: el clip queda en el sitio y gira, no patina. Lo unico que se
   conserva de la traslacion es la componente VERTICAL de la pelvis
   (`hips_height_m`): sin ella el personaje flota 0,25-0,40 m, porque el mod
   compensa con la cadera la flexion de rodillas. El avance horizontal (2,0 m
   en `zangeki1`) se descarta: en el juego lo pone el movimiento, no el clip.

El JSON que sale lleva, por hueso, `{t, q}` con `q` = delta en el mundo del rig
destino: el juego lo convierte a pose local con
`W(bone) = q * W_rest(bone)` y `L(bone) = W(padre)^-1 * W(bone)` (lo hace
`game/scripts/reference_clip.gd` sobre el `Skeleton3D` vivo, asi no hay que
duplicar los rests del .glb aqui).

Uso:
    python scripts/retarget_mca.py                     # los dos clips del doc
    python scripts/retarget_mca.py --anim katana_zangeki1
    python scripts/retarget_mca.py --skeleton "...\\COMBAT_animation_male.skeleton"

Si el `.skeleton` no esta (maquina sin el mod), sale 0 diciendo que la
referencia no esta disponible: el test de Godot hace lo mismo.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ogre_keyframes as ok          # noqa: E402
import workshop_anim as wa           # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_REF = ROOT / "re" / "kenshi" / "reference"
DEFAULT_WORKSHOP = Path(r"C:\Program Files (x86)\Steam\steamapps\workshop\content\233860")
MCA_ITEM = "1975098793"
MCA_REL = Path("Extended editon") / "More Combat Animation" / "character" / \
    "meshes" / "male_skeleton" / "COMBAT_animation_male.skeleton"
DEFAULT_CLIPS = ["katana_zangeki1", "katana_kiriharai"]

## rig M0 (20 huesos) -> rig Biped del mod (30 huesos).
## `root` no se mapea: su movimiento es la raiz horneada que hay que quitar.
## Los 11 huesos del mod que no tienen pareja se pierden (se listan en el JSON).
MAPPING = {
    "hips": "Bip01 Pelvis",
    "spine": "Bip01 Spine",
    "chest": "Bip01 Spine2",
    "neck": "Bip01 Neck",
    "head": "Bip01 Head",
    "shoulder.L": "Bip01 L Clavicle",
    "upperarm.L": "Bip01 L UpperArm",
    "forearm.L": "Bip01 L Forearm",
    "hand.L": "Bip01 L Hand",
    "shoulder.R": "Bip01 R Clavicle",
    "upperarm.R": "Bip01 R UpperArm",
    "forearm.R": "Bip01 R Forearm",
    "hand.R": "Bip01 R Hand",
    "thigh.L": "Bip01 L Thigh",
    "shin.L": "Bip01 L Calf",
    "foot.L": "Bip01 L Foot",
    "thigh.R": "Bip01 R Thigh",
    "shin.R": "Bip01 R Calf",
    "foot.R": "Bip01 R Foot",
}

## Por que Spine1 no se mapea y Spine2 si: el delta es MUNDIAL, asi que `chest`
## hereda la rotacion acumulada de Spine+Spine1+Spine2 y no se pierde la
## inclinacion total del torso; lo unico que se pierde es el reparto en tres
## tramos (nuestro rig tiene dos).
UNMAPPED_REASON = {
    "Bip01": "raiz horneada (avance de la pelvis); se quita para que no patine",
    "Bip01 Spine1": "sin pareja: el rig M0 tiene un hueso de torso menos",
    "Bip01 L Toe0": "sin dedos de pie en el rig M0",
    "Bip01 R Toe0": "sin dedos de pie en el rig M0",
    "Bip01 L Toe0Nub": "nub de OGRE",
    "Bip01 R Toe0Nub": "nub de OGRE",
    "Bip01 HeadNub": "nub de OGRE",
    "Bip01 Jaw": "sin mandibula en el rig M0",
    "Bip01 JawNub": "nub de OGRE",
    "Bip01 Prop1": "hueso de arma: la katana del M0 cuelga de `hand.R`",
    "Bip01 Prop2": "hueso de arma: la katana del M0 cuelga de `hand.R`",
}

## Por que el mapeo de nombres y no de indices: el orden del Biped es estable en
## los 42 esqueletos del workshop (docs/anim-mods.md §6.1), pero el nombre es lo
## unico que sobrevive a un re-export. `find_bone` no distingue mayusculas.


def q_conj(q):
    x, y, z, w = q
    return (-x, -y, -z, w)


def mirror_q(q):
    """Conjuga el giro con M = diag(1,1,-1) (Kenshi +Z adelante, M0 -Z)."""
    x, y, z, w = q
    return (-x, -y, z, w)


def q_angle_deg(q) -> float:
    w = min(1.0, max(-1.0, abs(q[3])))
    return math.degrees(2.0 * math.acos(w))


def slug(name: str) -> str:
    s = re.sub(r"[^A-Za-z0-9]+", "_", name.strip()).strip("_").lower()
    return s or "clip"


def find_skeleton(explicit: Path | None, workshop: Path) -> Path | None:
    if explicit:
        return explicit if explicit.exists() else None
    for base in (workshop, wa.DEFAULT_WORKSHOP):
        p = base / MCA_ITEM / MCA_REL
        if p.exists():
            return p
    return None


def hand_arc(sk, anim, fps: int, bone="Bip01 R Hand", ref="Bip01 Pelvis") -> dict:
    """Arco de la mano derecha respecto a la pelvis, en metros (1 u = 0.1 m)."""
    n = max(1, round(anim.duration * fps))
    pts = []
    for i in range(n + 1):
        t = min(i / fps, anim.duration)
        w = {k: v[0] for k, v in ok.world_transforms(sk, wa.local_pose(sk, anim, t)).items()}
        pts.append(tuple((w[bone][a] - w[ref][a]) * 0.1 for a in range(3)))
    path = sum(math.dist(pts[i - 1], pts[i]) for i in range(1, len(pts)))
    p0 = pts[0]
    return {
        "path_m": round(path, 3),
        "max_displacement_m": round(max(math.dist(p0, p) for p in pts), 3),
        "range_m": {a: round(max(p[i] for p in pts) - min(p[i] for p in pts), 3)
                    for i, a in enumerate("xyz")},
        "speed_max_m_s": round(max(
            math.dist(pts[i - 1], pts[i]) / (1.0 / fps)
            for i in range(1, len(pts))), 2),
    }


def retarget_clip(sk, anim, fps: int) -> dict:
    rest = ok.rest_pose(sk)
    wr = ok.world_transforms(sk, rest)
    w_rest = {n: r for n, (_p, r) in wr.items()}
    p_rest = {n: p for n, (p, _r) in wr.items()}
    n = max(1, round(anim.duration * fps))
    samples = []
    hips_height = []
    for i in range(n + 1):
        t = min(i / fps, anim.duration)
        world = ok.world_transforms(sk, wa.local_pose(sk, anim, t))
        samples.append((t, {k: v[1] for k, v in world.items()}))
        # solo la Y: el avance horizontal de la pelvis es la raiz horneada
        dy = (world["Bip01 Pelvis"][0][1] - p_rest["Bip01 Pelvis"][1]) * 0.1
        hips_height.append({"t": round(t, 6), "y": round(dy, 4)})

    bones: dict[str, list] = {}
    missing = []
    for tgt, src in MAPPING.items():
        if src not in w_rest:
            missing.append(src)
            continue
        keys = []
        for t, w in samples:
            delta = ok.q_mul(w[src], q_conj(w_rest[src]))
            delta = ok.q_normalize(mirror_q(delta))
            keys.append({"t": round(t, 6), "q": [round(v, 6) for v in delta]})
        bones[tgt] = keys

    dropped = {}
    for b in sk.bones:
        if b.name not in MAPPING.values():
            dropped[b.name] = UNMAPPED_REASON.get(b.name, "sin pareja en el rig M0")

    prof = wa.swing_profile(sk, anim)
    root_adv = prof.get("root_advance_m", 0.0)
    return {
        "generated_by": "scripts/retarget_mca.py",
        "legal": ("Referencia LOCAL de un mod de terceros (Steam Workshop). "
                  "No se versiona, no se copia al juego y no se publica: solo se "
                  "mira y se mide. Ver docs/anim-retarget.md."),
        "skeleton": sk.path.name,
        "source_item": MCA_ITEM,
        "clip": anim.name,
        "fps": fps,
        "duration_s": round(anim.duration, 6),
        "samples": n + 1,
        "source_bones": len(sk.bones),
        "target_bones": 20,
        "mapped_bones": len(bones),
        "mirror": ("M = diag(1,1,-1): el origen mira a +Z y el rig M0 a -Z; "
                   "los dos llevan la derecha en -X, asi que el delta se "
                   "conjuga (eje reflejado, angulo negado)"),
        "convention": ("q = delta de rotacion en el MUNDO del rig destino "
                       "(Y arriba, -Z adelante, orden x,y,z,w). El juego hace "
                       "W(bone) = q * W_rest(bone) y L = W(padre)^-1 * W(bone)"),
        "hips_height_m": hips_height,
        "hips_height_note": ("desplazamiento VERTICAL de la pelvis en metros "
                             "respecto al rest (track POSITION_3D de `hips`); "
                             "el avance horizontal se descarta"),
        "missing_source_bones": missing,
        "mapping": MAPPING,
        "dropped": dropped,
        "source_profile": {
            "stroke_class": prof.get("stroke_class"),
            "stroke_u": prof.get("stroke_u"),
            "peak_frac": prof.get("peak_frac"),
            "impact_frac": prof.get("impact_frac"),
            "root_advance_m": root_adv,
            "hand_arc": hand_arc(sk, anim, fps),
        },
        "bones": bones,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--skeleton", type=Path, default=None,
                    help="ruta del .skeleton del mod")
    ap.add_argument("--workshop", type=Path, default=DEFAULT_WORKSHOP)
    ap.add_argument("--out", type=Path, default=DEFAULT_REF)
    ap.add_argument("--anim", action="append", default=[])
    ap.add_argument("--fps", type=int, default=24,
                    help="rejilla de muestreo (los keyframes de MCA van a 24 fps)")
    args = ap.parse_args(argv)

    path = find_skeleton(args.skeleton, args.workshop)
    if path is None:
        print("[!] referencia no disponible: no esta el .skeleton de MCA "
              f"(item {MCA_ITEM}) en el Workshop.")
        print("    Instala 'More Combat Animation (Extended edition)' o pasa "
              "--skeleton. No es un fallo: sin el mod no hay nada que medir.")
        return 0

    sk = ok.parse_skeleton(path)
    clips = args.anim or DEFAULT_CLIPS
    args.out.mkdir(parents=True, exist_ok=True)
    written = 0
    for name in clips:
        anim = sk.animations.get(name)
        if anim is None:
            print(f"[!] no existe {name!r} en {path.name}")
            continue
        data = retarget_clip(sk, anim, args.fps)
        dest = args.out / f"mca_{slug(name)}.json"
        dest.write_text(json.dumps(data, ensure_ascii=False, indent=1),
                        encoding="utf-8")
        written += 1
        arc = data["source_profile"]["hand_arc"]
        print(f"{name}: {data['duration_s']:.3f} s  {data['mapped_bones']} huesos  "
              f"{data['samples']} muestras @ {args.fps} fps  "
              f"mano {arc['path_m']:.2f} m de recorrido / "
              f"{arc['max_displacement_m']:.2f} m de desplazamiento  "
              f"raiz {data['source_profile']['root_advance_m']:+.2f} m  "
              f"({data['source_profile']['stroke_class']})")
        print(f"  -> {dest}")

    if written == 0:
        print("[!] no se ha generado ningun clip")
        return 1
    print(f"\n{written} clip(s) en {args.out}")
    if args.out.resolve() == DEFAULT_REF.resolve():
        print("  (ignorado por git: esto NO es contenido del juego)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
