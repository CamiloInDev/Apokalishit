#!/usr/bin/env python3
"""test_ogre_keyframes.py - autochequeo del parser OGRE y de las medidas.

Corre sin red y sin necesidad de abrir Godot. Si la instalacion de Kenshi o los
dumps no estan, los bloques que dependen de ellos se saltan (no fallan).

    python scripts/test_ogre_keyframes.py

Comprueba:
  1. Parser sobre ficheros SINTETICOS: v1.80 (con blendmode), v1.10 (sin el) y
     keyframes con y sin escala (payload 32 y 44). Nombres, padres, rest y
     tiempos exactos.
  2. Duracion y monotonia de los tiempos del keyframe.
  3. Sobre el esqueleto real de Kenshi: 30 huesos, `chop left` con 30 tracks y
     840 keyframes, duracion 1.0667 s, y TODAS las animaciones monotonas.
  4. Cruce con `anim_all.csv` (si existe): duracion identica a 1e-3.
  5. Medidas: estatura y proporciones, y que la pose tenga sentido (pies en el
     suelo, la mano baja en el impacto del corte descendente).
  6. Los JSON de `re/kenshi/reference/` (si existen) cuadran con el .skeleton y
     sus cuaterniones son unitarios.

Tambien admite `KENSHI_DIR` para apuntar a otra instalacion.
"""
from __future__ import annotations

import csv
import json
import os
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import ogre_keyframes as ok      # noqa: E402
import ogre_measure as om        # noqa: E402

Kenshi = Path(os.environ.get(
    "KENSHI_DIR", r"C:\Program Files (x86)\Steam\steamapps\common\Kenshi"))
SKEL_DIR = Kenshi / "data" / "character" / "meshes" / "male_skeleton"
SKEL = SKEL_DIR / "male_skeleton.skeleton"
DUMPS = ROOT / "re" / "kenshi" / "dumps"
REF = ROOT / "re" / "kenshi" / "reference"

checks = 0


def check(cond: bool, msg: str) -> None:
    global checks
    checks += 1
    if not cond:
        raise AssertionError(msg)


# --------------------------------------------------------------------------- #
# ficheros sinteticos
# --------------------------------------------------------------------------- #
def chunk(cid: int, payload: bytes) -> bytes:
    return struct.pack("<HI", cid, len(payload) + 6) + payload


def fbone(name: str, handle: int, pos, quat, declared: int = 36) -> bytes:
    """BONE tal y como lo escribe Kenshi: el length declarado es 6 + 30."""
    pay = name.encode() + b"\n" + struct.pack("<H", handle)
    pay += struct.pack("<3f", *pos) + struct.pack("<4f", *quat)
    return struct.pack("<HI", 0x2000, declared) + pay


def fparent(child: int, parent: int) -> bytes:
    return chunk(0x3000, struct.pack("<HH", child, parent))


def fkey(time: float, quat, pos=None, scale=None) -> bytes:
    pay = struct.pack("<f", time) + struct.pack("<4f", *quat)
    if pos is not None:
        pay += struct.pack("<3f", *pos)
    if scale is not None:
        pay += struct.pack("<3f", *scale)
    return chunk(0x4110, pay)


def ftrack(index: int, keys: list[bytes]) -> bytes:
    return chunk(0x4100, struct.pack("<H", index) + b"".join(keys))


def fanim(name: str, duration: float, tracks: list[bytes]) -> bytes:
    return chunk(0x4000, name.encode() + b"\n" + struct.pack("<f", duration)
                 + b"".join(tracks))


def build(version: str, blendmode: bool, with_scale: bool,
          rot_only: bool = False) -> bytes:
    out = struct.pack("<H", 0x1000) + version.encode() + b"\n"
    if blendmode:
        out += chunk(0x1010, struct.pack("<H", 0))
    out += fbone("root", 0, (0.0, 10.0, 0.0), (0.0, 0.0, 0.0, 1.0))
    out += fbone("hand", 1, (2.0, 0.0, 0.0), (0.0, 0.0, 0.0, 1.0))
    out += fparent(1, 0)
    keys0 = [fkey(0.0, (0, 0, 0, 1), (0, 10, 0)),
             fkey(0.5, (0, 0, 0.7071, 0.7071), (0, 10.5, 0.25)),
             fkey(1.0, (0, 0, 0, 1), (0, 10, 0))]
    keys1 = [fkey(0.0, (0, 0, 0, 1), None if rot_only else (2, 0, 0),
                  (1, 1, 1) if with_scale else None),
             fkey(0.25, (0, 0.3827, 0, 0.9239), None if rot_only else (2, 0, 0.5),
                  (1, 1, 1) if with_scale else None),
             fkey(1.0, (0, 0, 0, 1), None if rot_only else (2, 0, 0),
                  (1, 1, 1) if with_scale else None)]
    out += fanim("test swing", 1.0, [ftrack(0, keys0), ftrack(1, keys1)])
    return out


def test_synthetic() -> None:
    sk = ok.parse_skeleton(build("[Serializer_v1.80]", True, False))
    check(sk.version == "[Serializer_v1.80]", "version v1.80")
    check(len(sk.bones) == 2, "2 huesos sinteticos")
    check(sk.bones[0].name == "root" and sk.bones[1].name == "hand", "nombres")
    check(sk.bones[1].parent == 0, "padre del segundo hueso")
    check(abs(sk.bones[0].position[1] - 10.0) < 1e-5, "rest del root")
    check(sk.bones[1].scale is None, "sin escala en el hueso")
    anim = sk.animations["test swing"]
    check(abs(anim.duration - 1.0) < 1e-6, "duracion sintetica")
    check(len(anim.tracks) == 2, "2 tracks")
    check(len(anim.tracks["hand"].keys) == 3, "3 keyframes en hand")
    check(abs(anim.tracks["hand"].keys[1].time - 0.25) < 1e-6, "tiempo del key")
    check(anim.tracks["hand"].is_monotonic(), "tiempos monotonos")
    check(anim.tracks["root"].keys[1].translation[1] == 10.5,
          "traslacion del keyframe")

    # v1.10: sin blendmode y con escala en hueso y keyframes
    sk10 = ok.parse_skeleton(build("[Serializer_v1.10]", False, True))
    check(sk10.version == "[Serializer_v1.10]", "version v1.10")
    check(len(sk10.bones) == 2, "v1.10 lee los huesos")
    kf = sk10.animations["test swing"].tracks["hand"].keys[0]
    check(kf.scale == (1.0, 1.0, 1.0), "escala del keyframe")
    check(abs(sum(v * v for v in kf.rotation) - 1.0) < 1e-5,
          "cuaternion unitario")

    # un keyframe de solo rotacion (payload 20) tambien debe leerse
    sk_rot = ok.parse_skeleton(build("[Serializer_v1.80]", True, False, rot_only=True))
    kf = sk_rot.animations["test swing"].tracks["hand"].keys[1]
    check(kf.translation == (0.0, 0.0, 0.0), "keyframe de solo rotacion")
    check(abs(kf.rotation[3] - 0.9239) < 1e-4, "rotacion del keyframe corto")

    # fichero vacio: no debe reventar
    empty = ok.parse_skeleton(b"")
    check(empty.bones == [] and empty.warnings, "fichero vacio tolerado")


def test_real() -> None:
    if not SKEL.exists():
        print("  (se salta el esqueleto real: no esta Kenshi)")
        return
    sk = ok.parse_skeleton(SKEL)
    check(len(sk.bones) == 30, f"30 huesos (hay {len(sk.bones)})")
    check(len(sk.animations) >= 170,
          f"~174 animaciones (hay {len(sk.animations)})")
    check(not sk.warnings, f"sin avisos de parseo: {sk.warnings[:3]}")
    anim = sk.animations["chop left"]
    check(abs(anim.duration - 1.066667) < 1e-3, "duracion de chop left")
    check(len(anim.tracks) == 30, "chop left tiene 30 tracks")
    check(anim.keyframe_count == 840,
          f"chop left tiene 840 keyframes (hay {anim.keyframe_count})")
    mono = all(t.is_monotonic() for a in sk.animations.values()
               for t in a.tracks.values())
    check(mono, "todos los tracks son monotonos")
    last_ok = all(abs(t.last - a.duration) < 1e-3
                  for a in sk.animations.values() for t in a.tracks.values())
    check(last_ok, "el ultimo keyframe cae en la duracion declarada")
    quats = [k.rotation for a in sk.animations.values()
             for t in a.tracks.values() for k in t.keys]
    bad = sum(1 for q in quats if abs(sum(v * v for v in q) - 1.0) > 2e-3)
    check(bad == 0, f"cuaterniones unitarios ({bad} malos de {len(quats)})")

    # medidas de rest
    rest = om.rest_measures(sk)
    check(abs(rest["estatura"] - 19.639) < 0.15,
          f"estatura 19.64 u (hay {rest['estatura']:.3f})")
    check(abs(rest["proporciones"]["pierna/estatura"] - 0.458) < 0.01,
          "proporcion pierna/estatura")
    check(abs(rest["proporciones"]["brazo/estatura"] - 0.310) < 0.01,
          "proporcion brazo/estatura")

    # la convencion delta+bind deja los pies en el suelo y la cabeza arriba
    for name in ("chop left", "chop down", "bigchopv2"):
        a = sk.animations[name]
        for frac in (0.0, 0.5, 1.0):
            w = om.world_of(sk, om.local_pose(sk, a, a.duration * frac))
            check(max(w[om.B["toe_l"]][1], w[om.B["toe_r"]][1]) < 4.0,
                  f"{name} {frac:.1f}: puntas de pie cerca del suelo")
            check(w[om.B["head"]][1] > w[om.B["pelvis"]][1] + 3.0,
                  f"{name} {frac:.1f}: cabeza por encima de la pelvis")

    # el corte descendente baja la mano respecto al pico del amago
    a = sk.animations["chop down"]
    peak = max((om.world_of(sk, om.local_pose(sk, a, a.duration * i / 20))
                [om.B["hand_r"]][1], i) for i in range(21))
    at_impact = om.world_of(sk, om.local_pose(sk, a, 0.77 * a.duration))[
        om.B["hand_r"]][1]
    check(peak[0] > at_impact + 4.0, "chop down: amago alto, impacto bajo")

    # cruce con anim_all.csv
    anim_all = DUMPS / "anim_all.csv"
    if anim_all.exists():
        old = {}
        with anim_all.open(encoding="utf-8") as fh:
            for row in csv.DictReader(fh):
                old[(row["skeleton"], row["animation"])] = float(row["duration_s"])
        kf_csv = DUMPS / "anim_keyframes.csv"
        if kf_csv.exists():
            bad = 0
            n = 0
            with kf_csv.open(encoding="utf-8") as fh:
                for row in csv.DictReader(fh):
                    key = (row["skeleton"], row["animation"])
                    if key in old:
                        n += 1
                        if abs(float(row["duration_s"]) - old[key]) > 1e-3:
                            bad += 1
            check(bad == 0, f"anim_keyframes.csv vs anim_all.csv ({bad} de {n})")
            check(n >= 500, f"se cruzaron {n} animaciones")
        else:
            print("  (se salta el cruce CSV: falta anim_keyframes.csv)")


def test_reference() -> None:
    if not REF.exists() or not SKEL.exists():
        print("  (se saltan los JSON de reference)")
        return
    sk = ok.parse_skeleton(SKEL)
    # En `reference/` conviven otros volcados que NO son de este parser: los de
    # MCA (`mca_*`, claves `clip`/`bones`) y los de la comparacion de clips
    # (`ours_*`, `mca_*_rig`, claves `measures`). Los de aqui son los unicos que
    # traen keyframes de OGRE (`keyframe_count` + `tracks`).
    files = []
    skipped = 0
    for p in REF.glob("*.json"):
        if p.name in ("index.json", "medidas.json"):
            continue
        try:
            data = json.loads(p.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            skipped += 1
            continue
        if "keyframe_count" not in data or "tracks" not in data:
            skipped += 1
            continue
        files.append(p)
    if not files:
        print("  (no hay JSON volcados)")
        return
    for path in files:
        data = json.loads(path.read_text(encoding="utf-8"))
        anim = sk.animations.get(data["animation"])
        check(anim is not None, f"{path.name}: la animacion existe")
        check(abs(data["duration_s"] - anim.duration) < 1e-3,
              f"{path.name}: duracion")
        check(data["keyframe_count"] == anim.keyframe_count,
              f"{path.name}: numero de keyframes")
        check(len(data["tracks"]) == len(anim.tracks),
              f"{path.name}: numero de tracks")
        qs = [k[1] for keys in data["tracks"].values() for k in keys["keys"]]
        bad = sum(1 for q in qs if abs(sum(v * v for v in q) - 1.0) > 2e-3)
        check(bad == 0, f"{path.name}: cuaterniones unitarios")
    print(f"  JSON de referencia comprobados: {len(files)}"
          + (f" (saltados {skipped} de otros volcados)" if skipped else ""))

    medidas = REF / "medidas.json"
    if medidas.exists():
        m = json.loads(medidas.read_text(encoding="utf-8"))
        check(m["rest"]["estatura"] > 0, "medidas: estatura")
        kat = [t for t in m["tecnicas"] if t["katanas"]]
        kat_att = [t for t in kat if t["kind"] == "attack"]
        check(len(kat_att) == 8,
              f"medidas: 8 ataques de katana (hay {len(kat_att)})")
        check(len(kat) == 18,
              f"medidas: 18 tecnicas marcadas katanas (hay {len(kat)})")
        cmp_rows = [r for r in m["comparacion"] if r["technique"] == "Cut left"]
        check(len(cmp_rows) == 2, "medidas: Cut left comparada en 2 instantes")
        check(abs(cmp_rows[0]["hombro_deg"]["kenshi"] - (-48.2)) < 1.0,
              "medidas: hombro de Cut left en el amago")
        for t in kat:
            check(0.0 <= t["hesitate_frac"] <= 1.0, "fraccion de amago en rango")
            check(0.0 <= t["impact_frac"] <= 1.0, "fraccion de impacto en rango")


def main() -> int:
    print("== test_ogre_keyframes ==")
    test_synthetic()
    print(f"  sinteticos OK ({checks} checks)")
    test_real()
    print(f"  real OK ({checks} checks)")
    test_reference()
    print(f"== OGRE KEYFRAMES OK == ({checks} checks)")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as exc:
        print(f"== FALLO == {exc}")
        raise SystemExit(1)
