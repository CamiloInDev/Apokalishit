#!/usr/bin/env python3
"""ogre_measure.py - mide el esqueleto humano de Kenshi y sus poses de katana.

No es un visor: saca numeros para compararlos con nuestro clip (`bone_clip.gd`).
Todo se calcula sobre la copia local (`re/kenshi/reference/`, ignorada por git).

Que mide
--------
1. Rest (bind pose): longitudes de segmento (hombro-codo-mano, cadera-rodilla-pie,
   torso, cuello-cabeza), estatura y proporciones.
2. Poses: en los instantes de `hesitate` (amago) e `impact` (impacto) de cada
   tecnica de `combat_timings.csv`, los angulos sagitales de torso, hombro,
   codo y muneca, y la separacion de los pies.
3. Comparacion con `game/scripts/bone_clip.gd` (solo lectura): mismos huesos a
   los mismos instantes normalizados. Nuestro clip es una cadena 2D en el plano
   sagital (sin IK), asi que se compara angulo contra angulo y la muneca
   relativa al hombro normalizada por la estatura.

Convenio de signo (el mismo que `bone_clip.gd`)
-----------------------------------------------
Angulo positivo = el hueso va hacia ADELANTE del personaje. Para huesos que
apuntan hacia arriba (torso) eso da angulos negativos al inclinarse adelante,
igual que en el clip propio (ver el comentario de `bone_clip.gd`).

Como se lee una animacion
-------------------------
Los keyframes de Kenshi NO son transforms locales absolutos como en OGRE puro:
son **deltas sobre el bind pose**.

    rot_local(t) = rot_bind * rot_keyframe(t)
    pos_local(t) = pos_bind + pos_keyframe(t)     (0 en casi todos los huesos)

Comprobado: sin sumar el delta solo los dedos de los pies quedan a 0.15-0.3 m
del suelo; sumandolo, las puntas de los pies caen en y ~= 0.0-0.2 (suelo).

Uso:
    python scripts/ogre_measure.py <male_skeleton.skeleton> \
        re/kenshi/dumps/combat_timings.csv re/kenshi/reference/medidas.json
"""
from __future__ import annotations

import csv
import json
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ogre_keyframes as ok  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent

# nombres del Biped de 3ds Max que usa Kenshi
B = {
    "root": "Bip01",
    "pelvis": "Bip01 Pelvis",
    "spine": "Bip01 Spine",
    "spine1": "Bip01 Spine1",
    "spine2": "Bip01 Spine2",
    "neck": "Bip01 Neck",
    "head": "Bip01 Head",
    "headnub": "Bip01 HeadNub",
    "clav_l": "Bip01 L Clavicle",
    "upperarm_l": "Bip01 L UpperArm",
    "forearm_l": "Bip01 L Forearm",
    "hand_l": "Bip01 L Hand",
    "clav_r": "Bip01 R Clavicle",
    "upperarm_r": "Bip01 R UpperArm",
    "forearm_r": "Bip01 R Forearm",
    "hand_r": "Bip01 R Hand",
    "thigh_l": "Bip01 L Thigh",
    "calf_l": "Bip01 L Calf",
    "foot_l": "Bip01 L Foot",
    "toe_l": "Bip01 L Toe0",
    "thigh_r": "Bip01 R Thigh",
    "calf_r": "Bip01 R Calf",
    "foot_r": "Bip01 R Foot",
    "toe_r": "Bip01 R Toe0",
    "prop1": "Bip01 Prop1",
    "prop2": "Bip01 Prop2",
}


# --------------------------------------------------------------------------- #
# poses
# --------------------------------------------------------------------------- #
def local_pose(sk: ok.Skeleton, anim: ok.Animation,
               t: float) -> dict[str, tuple[tuple, tuple]]:
    """Pose local aplicando el delta del keyframe sobre el bind pose."""
    out: dict[str, tuple[tuple, tuple]] = {}
    for bone in sk.bones:
        track = anim.tracks.get(bone.name)
        if track is None:
            out[bone.name] = (bone.rotation, bone.position)
            continue
        rot, trans = ok.sample_track(track, t)
        out[bone.name] = (
            ok.q_mul(bone.rotation, rot),
            tuple(bone.position[i] + trans[i] for i in range(3)),
        )
    return out


def world_of(sk: ok.Skeleton, local) -> dict[str, tuple]:
    return {name: pos for name, (pos, _rot) in
            ok.world_transforms(sk, local).items()}


# --------------------------------------------------------------------------- #
# geometria sagital (plano Y-Z: +Y arriba, +Z adelante del personaje)
# --------------------------------------------------------------------------- #
def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def length(v):
    return math.sqrt(sum(c * c for c in v))


def seg(a, b):
    """vector b - a"""
    return sub(b, a)


def wrap(x: float) -> float:
    while x > math.pi:
        x -= 2 * math.pi
    while x < -math.pi:
        x += 2 * math.pi
    return x


def sagittal_delta(rest_v, pose_v) -> float:
    """Giro de `rest_v` a `pose_v` en el plano sagital (positivo = adelante).

    Coincide con el convenio de `bone_clip.gd`: un brazo colgando que sube
    adelante da positivo; el torso que se inclina adelante da negativo.
    """
    au, af = rest_v[1], rest_v[2]
    bu, bf = pose_v[1], pose_v[2]
    dot = au * bu + af * bf
    cross = af * bu - au * bf
    return math.atan2(cross, dot)


def flex(v1, v2) -> float:
    """Giro del segmento `v1` al `v2` en el plano sagital (positivo = adelante).

    Se usa para codo y rodilla: un codo/rodilla con el hijo hacia atras da
    negativo. Calcularlo restando angulos medidos desde +Y falla cuando los dos
    segmentos estan cerca de la vertical (el envoltorio de +-pi se come el signo:
    una rodilla flexionada 61 grados salia como +61 en vez de -61).
    """
    u1, f1 = v1[1], v1[2]
    u2, f2 = v2[1], v2[2]
    dot = u1 * u2 + f1 * f2
    cross = f1 * u2 - u1 * f2
    return math.atan2(cross, dot)


def hand_direction(rot_world) -> tuple:
    """Eje +X del hueso de la mano en mundo (la mano apunta por su X en el Biped)."""
    return ok.q_rotate(ok.q_normalize(rot_world), (1.0, 0.0, 0.0))


# --------------------------------------------------------------------------- #
# rest
# --------------------------------------------------------------------------- #
def rest_measures(sk: ok.Skeleton) -> dict:
    w = world_of(sk, ok.rest_pose(sk))

    def d(a, b):
        return length(seg(w[B[a]], w[B[b]]))

    out = {
        "estatura": d("headnub", "toe_l"),
        "torso_pelvis_neck": d("pelvis", "neck"),
        "spine": d("pelvis", "spine2"),
        "cuello": d("neck", "head"),
        "cabeza": d("head", "headnub"),
        "clavicula_l": d("clav_l", "upperarm_l"),
        "brazo_sup_l": d("upperarm_l", "forearm_l"),
        "antebrazo_l": d("forearm_l", "hand_l"),
        "brazo_sup_r": d("upperarm_r", "forearm_r"),
        "antebrazo_r": d("forearm_r", "hand_r"),
        "muslo_l": d("thigh_l", "calf_l"),
        "pantorrilla_l": d("calf_l", "foot_l"),
        "pie_l": d("foot_l", "toe_l"),
        "muslo_r": d("thigh_r", "calf_r"),
        "pantorrilla_r": d("calf_r", "foot_r"),
        "pie_r": d("foot_r", "toe_r"),
        "cadera_rodilla_suelo": w[B["thigh_l"]][1] - w[B["toe_l"]][1],
    }
    out["pierna_total_l"] = out["muslo_l"] + out["pantorrilla_l"]
    out["brazo_total_l"] = out["brazo_sup_l"] + out["antebrazo_l"]
    h = out["estatura"]
    out["proporciones"] = {
        "pierna/estatura": out["pierna_total_l"] / h,
        "brazo/estatura": out["brazo_total_l"] / h,
        "torso/estatura": out["torso_pelvis_neck"] / h,
        "muslo/pierna": out["muslo_l"] / out["pierna_total_l"],
        "pantorrilla/pierna": out["pantorrilla_l"] / out["pierna_total_l"],
        "brazo_sup/brazo": out["brazo_sup_l"] / out["brazo_total_l"],
        "antebrazo/brazo": out["antebrazo_l"] / out["brazo_total_l"],
        "cabeza/estatura": out["cabeza"] / h,
    }
    out["aviso_unidades"] = ("unidades Kenshi; 1 u ~= 0.1 m "
                            "(estatura medida 19.6 u ~ 1.96 m)")
    return out


def rest_world(sk: ok.Skeleton) -> dict:
    return {name: pos for name, (pos, _r) in
            ok.world_transforms(sk, ok.rest_pose(sk)).items()}


# --------------------------------------------------------------------------- #
# pose por tecnica
# --------------------------------------------------------------------------- #
def pose_measures(sk: ok.Skeleton, anim: ok.Animation, t: float,
                  rest_world_pos: dict, rest_rot) -> dict:
    local = local_pose(sk, anim, t)
    wt = ok.world_transforms(sk, local)
    w = {n: p for n, (p, _r) in wt.items()}

    def v(name):
        return w[name]

    rest = rest_world_pos
    # torso: pelvis -> neck
    torso_rest = seg(rest[B["pelvis"]], rest[B["neck"]])
    torso_now = seg(v(B["pelvis"]), v(B["neck"]))
    # brazos
    arms = {}
    for side in ("l", "r"):
        up_r = seg(rest[B[f"upperarm_{side}"]], rest[B[f"forearm_{side}"]])
        up_n = seg(v(B[f"upperarm_{side}"]), v(B[f"forearm_{side}"]))
        fo_r = seg(rest[B[f"forearm_{side}"]], rest[B[f"hand_{side}"]])
        fo_n = seg(v(B[f"forearm_{side}"]), v(B[f"hand_{side}"]))
        flex_r = flex(up_r, fo_r)
        flex_n = flex(up_n, fo_n)
        hand_rot_r = wt[B[f"hand_{side}"]][1]
        # la direccion de la mano se mide sobre la pose actual; el rest guarda
        # el angulo de la mano en el bind
        arms[side] = {
            "hombro_deg": math.degrees(sagittal_delta(up_r, up_n)),
            "codo_deg": math.degrees(wrap(flex_n - flex_r)),
            "muneca_deg": math.degrees(sagittal_delta(
                ok.q_rotate(ok.q_normalize(rest_rot[B[f"hand_{side}"]]), (1, 0, 0)),
                hand_direction(hand_rot_r))),
            "muneca_rel_hombro": [
                round(v(B[f"hand_{side}"])[2] - v(B[f"upperarm_{side}"])[2], 3),
                round(v(B[f"hand_{side}"])[1] - v(B[f"upperarm_{side}"])[1], 3),
                round(v(B[f"hand_{side}"])[0] - v(B[f"upperarm_{side}"])[0], 3),
            ],
            "muneca_azimut_deg": round(math.degrees(math.atan2(
                v(B[f"hand_{side}"])[0] - v(B[f"upperarm_{side}"])[0],
                v(B[f"hand_{side}"])[2] - v(B[f"upperarm_{side}"])[2])), 1),
        }
    # piernas
    legs = {}
    for side in ("l", "r"):
        th_r = seg(rest[B[f"thigh_{side}"]], rest[B[f"calf_{side}"]])
        th_n = seg(v(B[f"thigh_{side}"]), v(B[f"calf_{side}"]))
        sh_r = seg(rest[B[f"calf_{side}"]], rest[B[f"foot_{side}"]])
        sh_n = seg(v(B[f"calf_{side}"]), v(B[f"foot_{side}"]))
        flex_r = flex(th_r, sh_r)
        flex_n = flex(th_n, sh_n)
        legs[side] = {
            "muslo_deg": math.degrees(sagittal_delta(th_r, th_n)),
            "rodilla_deg": math.degrees(wrap(flex_n - flex_r)),
            "tobillo_y": round(v(B[f"foot_{side}"])[1], 3),
            "punta_y": round(v(B[f"toe_{side}"])[1], 3),
        }
    feet = {
        "paso_z": round(v(B["toe_l"])[2] - v(B["toe_r"])[2], 3),
        "paso_z_tobillo": round(v(B["foot_l"])[2] - v(B["foot_r"])[2], 3),
        "anchura_x": round(abs(v(B["foot_l"])[0] - v(B["foot_r"])[0]), 3),
        "altura_max_punta": round(max(v(B["toe_l"])[1], v(B["toe_r"])[1]), 3),
    }
    return {
        "t": round(t, 4),
        "torso_deg": math.degrees(sagittal_delta(torso_rest, torso_now)),
        "brazo_l": arms["l"],
        "brazo_r": arms["r"],
        "pierna_l": legs["l"],
        "pierna_r": legs["r"],
        "pies": feet,
        "cabeza_y": round(v(B["head"])[1], 3),
        "pelvis": [round(c, 3) for c in v(B["pelvis"])],
        "prop1_mano_r": [round(c, 3) for c in
                         seg(v(B["hand_r"]), v(B["prop1"]))],
        "prop2_mano_r": [round(c, 3) for c in
                         seg(v(B["hand_r"]), v(B["prop2"]))],
    }


# --------------------------------------------------------------------------- #
# nuestro clip (solo lectura de constantes de game/scripts/bone_clip.gd)
# --------------------------------------------------------------------------- #
OUR_LENGTHS = {          # blender/make_m0_mannequin.py (rig M0)
    "upperarm": 0.27, "forearm": 0.23, "hand": 0.11,
    "thigh": 0.43, "shin": 0.42, "foot": 0.15,
    "shoulder_up": 1.45, "hip_up": 0.95, "stature": 1.78,
}


def read_our_clip(path: Path) -> dict:
    src = path.read_text(encoding="utf-8")
    out = {}
    for name in ("SHOULDER", "ELBOW", "WRIST", "SPINE", "CHEST",
                 "THIGH_R", "SHIN_R", "THIGH_L", "SHIN_L"):
        m = re.search(rf"const {name} := \[([^\]]+)\]", src)
        if not m:
            continue
        out[name] = [float(v) for v in m.group(1).split(",")]
    return out


def our_poses(clip: dict) -> list[dict]:
    """Descompone el clip de origen (4 poses) en angulos comparables."""
    n = len(clip["SHOULDER"])
    out = []
    for i in range(n):
        sh = clip["SHOULDER"][i]
        el = sh + clip["ELBOW"][i]
        wr = el + clip["WRIST"][i]
        th_r = clip["THIGH_R"][i]
        kn_r = th_r + clip["SHIN_R"][i]
        th_l = clip["THIGH_L"][i]
        kn_l = th_l + clip["SHIN_L"][i]
        # cinematica 2D: ( adelante, arriba ) con origen en el suelo
        def chain(up0, pairs):
            p = [0.0, up0]
            for ang, ln in pairs:
                p[0] += math.sin(ang) * ln
                p[1] -= math.cos(ang) * ln
            return p

        L = OUR_LENGTHS
        wrist = chain(L["shoulder_up"], ((sh, L["upperarm"]), (el, L["forearm"])))
        hand_tip = chain(L["shoulder_up"], ((sh, L["upperarm"]), (el, L["forearm"]),
                                           (wr, L["hand"])))
        knee_r = chain(L["hip_up"], ((th_r, L["thigh"]),))
        ankle_r = chain(L["hip_up"], ((th_r, L["thigh"]), (kn_r, L["shin"])))
        knee_l = chain(L["hip_up"], ((th_l, L["thigh"]),))
        ankle_l = chain(L["hip_up"], ((th_l, L["thigh"]), (kn_l, L["shin"])))
        out.append({
            "pose": i,
            "hombro_deg": math.degrees(sh),
            "codo_deg": math.degrees(clip["ELBOW"][i]),
            "muneca_deg": math.degrees(clip["WRIST"][i]),
            "torso_deg": math.degrees(clip["SPINE"][i] + clip["CHEST"][i]),
            "spine_deg": math.degrees(clip["SPINE"][i]),
            "pecho_deg": math.degrees(clip["CHEST"][i]),
            "muslo_r_deg": math.degrees(th_r),
            "rodilla_r_deg": math.degrees(clip["SHIN_R"][i]),
            "muslo_l_deg": math.degrees(th_l),
            "rodilla_l_deg": math.degrees(clip["SHIN_L"][i]),
            "muneca_rel_hombro": [round(wrist[0], 3),
                                  round(wrist[1] - L["shoulder_up"], 3)],
            "mano_rel_hombro": [round(hand_tip[0], 3),
                                round(hand_tip[1] - L["shoulder_up"], 3)],
            "paso_z": round(ankle_r[0] - ankle_l[0], 3),
            "tobillo_r_y": round(ankle_r[1], 3),
            "tobillo_l_y": round(ankle_l[1], 3),
            "rodilla_r_y": round(knee_r[1], 3),
            "rodilla_l_y": round(knee_l[1], 3),
        })
    return out


# --------------------------------------------------------------------------- #
# comparacion
# --------------------------------------------------------------------------- #
def markdown_tables(report: dict) -> str:
    """Tablas listas para pegar en docs/referencia-kenshi.md."""
    rest = report["rest"]
    lines = ["### Rest (bind pose)", "",
             "| medida | unidades Kenshi | ~metros (0.1 m/u) |", "|---|---|---|"]
    for key, val in rest.items():
        if isinstance(val, (int, float)):
            lines.append(f"| {key} | {val:.3f} | {val * 0.1:.3f} |")
    lines += ["", "### Proporciones", "", "| razon | valor |", "|---|---|"]
    for key, val in rest["proporciones"].items():
        lines.append(f"| {key} | {val:.3f} |")

    lines += ["", "### Angulos en amago/impacto (grados, + = adelante)", "",
              "| tecnica | anim | amago % | impacto % | torso A | torso I | "
              "hombro R A | hombro R I | codo R A | codo R I | muneca R A | muneca R I |",
              "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for t in report["tecnicas"]:
        h, i = t["hesitate"], t["impact"]
        lines.append(
            f"| {t['technique']} | {t['animation']} | "
            f"{100 * t['hesitate_frac']:.0f} | {100 * t['impact_frac']:.0f} | "
            f"{h['torso_deg']:.1f} | {i['torso_deg']:.1f} | "
            f"{h['brazo_r']['hombro_deg']:.1f} | {i['brazo_r']['hombro_deg']:.1f} | "
            f"{h['brazo_r']['codo_deg']:.1f} | {i['brazo_r']['codo_deg']:.1f} | "
            f"{h['brazo_r']['muneca_deg']:.1f} | {i['brazo_r']['muneca_deg']:.1f} |")

    lines += ["", "### Piernas y pies (grados, + = adelante)", "",
              "| tecnica | muslo R A | muslo R I | rodilla R A | rodilla R I | "
              "muslo L I | rodilla L I | paso z I | anchura x I | punta max y I |",
              "|---|---|---|---|---|---|---|---|---|---|"]
    for t in report["tecnicas"]:
        h, i = t["hesitate"], t["impact"]
        lines.append(
            f"| {t['technique']} | {h['pierna_r']['muslo_deg']:.1f} | "
            f"{i['pierna_r']['muslo_deg']:.1f} | {h['pierna_r']['rodilla_deg']:.1f} | "
            f"{i['pierna_r']['rodilla_deg']:.1f} | {i['pierna_l']['muslo_deg']:.1f} | "
            f"{i['pierna_l']['rodilla_deg']:.1f} | {i['pies']['paso_z']:.2f} | "
            f"{i['pies']['anchura_x']:.2f} | {i['pies']['altura_max_punta']:.2f} |")

    lines += ["", "### Nuestro clip (bone_clip.gd, 4 poses)", "",
              "| pose | hombro | codo | muneca | torso | muslo R | rodilla R | "
              "muslo L | rodilla L | muneca rel hombro (fwd,up) | paso z |",
              "|---|---|---|---|---|---|---|---|---|---|---|"]
    for p in report["nuestro_clip"]["poses"]:
        lines.append(
            f"| {p['pose']} | {p['hombro_deg']:.1f} | {p['codo_deg']:.1f} | "
            f"{p['muneca_deg']:.1f} | {p['torso_deg']:.1f} | {p['muslo_r_deg']:.1f} | "
            f"{p['rodilla_r_deg']:.1f} | {p['muslo_l_deg']:.1f} | "
            f"{p['rodilla_l_deg']:.1f} | {p['muneca_rel_hombro']} | {p['paso_z']:.2f} |")
    return "\n".join(lines)

def compare_with_clip(techniques: list[dict], ours: list[dict]) -> list[dict]:
    """Fila por tecnica e instante: referencia vs nuestra pose equivalente.

    Nuestra pose `raised` (indice 1) cae en el `hesitate` medido y `struck`
    (indice 2) en el `impact`, porque `Retimer` estira los tramos hasta esos
    tiempos. Asi que la comparacion es directa: mismas articulaciones, mismo
    instante normalizado.
    """
    rows = []
    for t in techniques:
        if not t["katanas"]:
            continue
        for when, idx, our_name in (("hesitate", 1, "raised"),
                                    ("impact", 2, "struck")):
            ref = t[when]
            our = ours[idx]
            d = {}
            for key, ref_v, our_v in (
                ("hombro_deg", ref["brazo_r"]["hombro_deg"], our["hombro_deg"]),
                ("codo_deg", ref["brazo_r"]["codo_deg"], our["codo_deg"]),
                ("muneca_deg", ref["brazo_r"]["muneca_deg"], our["muneca_deg"]),
                ("torso_deg", ref["torso_deg"], our["torso_deg"]),
                ("muslo_r_deg", ref["pierna_r"]["muslo_deg"], our["muslo_r_deg"]),
                ("rodilla_r_deg", ref["pierna_r"]["rodilla_deg"], our["rodilla_r_deg"]),
            ):
                d[key] = {"kenshi": round(ref_v, 1), "nuestro": round(our_v, 1),
                          "delta": round(ref_v - our_v, 1)}
            # posicion de la muneca respecto al hombro, en metros
            ref_pos = [round(c * 0.1, 3) for c in ref["brazo_r"]["muneca_rel_hombro"]]
            our_pos = our["muneca_rel_hombro"]
            d["muneca_rel_hombro_m"] = {
                "kenshi": ref_pos, "nuestro": our_pos,
                "delta_adelante": round(ref_pos[0] - our_pos[0], 3),
                "delta_arriba": round(ref_pos[1] - our_pos[1], 3),
                # nuestro clip solo se mueve en el plano sagital: lateral = 0
                "lateral_kenshi": ref_pos[2],
            }
            d["paso_z_m"] = {"kenshi": round(t[when]["pies"]["paso_z"] * 0.1, 3),
                             "nuestro": our["paso_z"]}
            rows.append({"technique": t["technique"], "animation": t["animation"],
                         "when": when, "nuestra_pose": our_name, **d})
    return rows


def build_report(sk: ok.Skeleton, timings: Path, clip_path: Path) -> dict:
    rest = rest_measures(sk)
    rest_w = rest_world(sk)
    rest_rot = {b.name: b.rotation for b in sk.bones}

    # tecnicas de katana (o las que existan en el CSV y en el esqueleto)
    rows = []
    with timings.open(encoding="utf-8") as fh:
        for t in csv.DictReader(fh):
            anim_name = (t.get("animation") or "").strip()
            if anim_name not in sk.animations:
                continue
            rows.append(t)
    seen = set()
    techniques = []
    for t in rows:
        key = t["technique"]
        if key in seen:
            continue
        seen.add(key)
        anim_name = t["animation"].strip()
        anim = sk.animations[anim_name]
        speed = float(t["anim_speed_mult"] or 1.0) or 1.0
        hesitate_s = float(t["hesitate_s"] or 0)
        impact_s = float(t["impact_s"] or 0)
        playback = float(t["playback_s"] or 0)
        # tiempo dentro de la animacion = tiempo de reproduccion * speed
        t_h = min(max(hesitate_s * speed, 0.0), anim.duration)
        t_i = min(max(impact_s * speed, 0.0), anim.duration)
        # extremos reales del gesto: pico del amago (mano mas alta) y maxima
        # extension (mano mas adelante respecto a la pelvis). En varias tecnicas
        # el `hesitate point` del FCS NO cae en el pico del amago.
        peak = (-1e9, 0.0)
        reach = (-1e9, 0.0)
        steps = 50
        for i in range(steps + 1):
            tt = anim.duration * i / steps
            ww = world_of(sk, local_pose(sk, anim, tt))
            if ww[B["hand_r"]][1] > peak[0]:
                peak = (ww[B["hand_r"]][1], tt)
            ext = ww[B["hand_r"]][2] - ww[B["pelvis"]][2]
            if ext > reach[0]:
                reach = (ext, tt)
        techniques.append({
            "technique": t["technique"],
            "kind": t["kind"],
            "katanas": int(t.get("katanas") or 0),
            "animation": anim_name,
            "duration_s": round(anim.duration, 4),
            "speed": speed,
            "playback_s": playback,
            "hesitate_frac": round(t_h / anim.duration, 3) if anim.duration else 0,
            "impact_frac": round(t_i / anim.duration, 3) if anim.duration else 0,
            "hesitate": pose_measures(sk, anim, t_h, rest_w, rest_rot),
            "impact": pose_measures(sk, anim, t_i, rest_w, rest_rot),
            "rest_t0": pose_measures(sk, anim, 0.0, rest_w, rest_rot),
            "peak": pose_measures(sk, anim, peak[1], rest_w, rest_rot),
            "peak_frac": round(peak[1] / anim.duration, 3) if anim.duration else 0.0,
            "reach": pose_measures(sk, anim, reach[1], rest_w, rest_rot),
            "reach_frac": round(reach[1] / anim.duration, 3) if anim.duration else 0.0,
        })
        techniques[-1]["root_avance_m"] = round(
            (techniques[-1]["impact"]["pelvis"][2]
             - techniques[-1]["rest_t0"]["pelvis"][2]) * 0.1, 3)

    clip = read_our_clip(clip_path)
    ours = our_poses(clip) if clip else []
    return {
        "generado_por": "scripts/ogre_measure.py",
        "aviso": "Referencia medida en local; no se usa en el juego.",
        "esqueleto": sk.path.name,
        "version": sk.version,
        "unidades": "1 u Kenshi ~ 0.1 m (estatura 19.6 u)",
        "rest": rest,
        "tecnicas": techniques,
        "comparacion": compare_with_clip(techniques, ours) if ours else [],
        "nuestro_clip": {
            "fuente": str(clip_path.relative_to(ROOT)),
            "marcas_s": [0.0, 0.40, 0.65, 1.00],
            "angulos_rad": clip,
            "poses": ours,
        },
    }


def main(argv: list[str]) -> int:
    if len(argv) < 4:
        print(__doc__)
        return 2
    skel = Path(argv[1])
    timings = Path(argv[2])
    out = Path(argv[3])
    sk = ok.parse_skeleton(skel)
    report = build_report(sk, timings, ROOT / "game" / "scripts" / "bone_clip.gd")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"esqueleto: {sk.path.name}  tecnicas: {len(report['tecnicas'])}  "
          f"-> {out}")
    if "--tables" in argv:
        print(markdown_tables(report))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
