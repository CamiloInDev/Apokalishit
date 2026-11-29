#!/usr/bin/env python3
"""ogre_keyframes.py - parser completo de `.skeleton` de OGRE (Kenshi).

`ogre_skeleton.py` solo mide duraciones buscando el chunk de animacion. Este
parser recorre la jerarquia de chunks, lee los huesos con su rest y volca los
KEYFRAMES (tiempo + rotacion + traslacion [+ escala]) para poder MEDIR poses.

Formato (OgreSkeletonFileFormat.h, little-endian):

    chunk = uint16 id + uint32 length + datos
    length INCLUYE la cabecera (6 bytes) salvo donde se indique.

    0x1000 SKELETON_HEADER      version en texto hasta '\\n' + NUL; SIN length
    0x1010 SKELETON_BLENDMODE   uint16
    0x2000 SKELETON_BONE        nombre hasta '\\n' + uint16 handle
                                + vec3 posicion + quat rotacion (x,y,z,w)
                                [+ vec3 escala]
                                OJO: el length declarado del BONE en los ficheros
                                de Kenshi es 36 (6 + 30) sea cual sea el nombre:
                                el nombre queda FUERA de la cuenta. Por eso el
                                avance se calcula por estructura (nombre + 30),
                                no por length.
    0x3000 SKELETON_BONE_PARENT uint16 hijo + uint16 padre
    0x4000 SKELETON_ANIMATION   nombre hasta '\\n' + float duracion (s)
      0x4010 ANIMATION_BASEINFO   nombre de la animacion base (+ float opcional)
      0x4100 ANIMATION_TRACK      uint16 indice de hueso + keyframes
        0x4110 KEYFRAME           float tiempo + quat (x,y,z,w)
                                  + vec3 traslacion [+ vec3 escala]
    0x5000 SKELETON_ANIMATION_LINK  otro .skeleton + escala

El tamano del payload del KEYFRAME decide el layout (20 = solo rotacion,
32 = rotacion+traslacion, 44 = +escala), asi que los ficheros v1.10 (100 en
Kenshi) y v1.80 (264) se leen con el mismo codigo.

Uso:
    # inventario de todo un arbol (sustituye/amplia anim_all.csv)
    python scripts/ogre_keyframes.py "<Kenshi>/data" re/kenshi/dumps/anim_keyframes.csv

    # volcar animaciones concretas a JSON (una por animacion + index.json)
    python scripts/ogre_keyframes.py "<Kenshi>/data" re/kenshi/reference \
        --skeleton male_skeleton.skeleton --dump "chop left" --dump "chop down"

    # elegir las animaciones de las tecnicas de combate
    python scripts/ogre_keyframes.py \
        "<Kenshi>/data/character/meshes/male_skeleton" re/kenshi/reference \
        --techniques re/kenshi/dumps/combat_timings.csv

El JSON resultante es SOLO para observar y medir en local
(`re/kenshi/reference/` esta en .gitignore). Nada de esto entra al juego.
"""
from __future__ import annotations

import argparse
import csv
import json
import math
import re
import struct
import sys
from dataclasses import dataclass, field
from pathlib import Path

HEADER = 0x1000
BLENDMODE = 0x1010
BONE = 0x2000
BONE_PARENT = 0x3000
ANIMATION = 0x4000
ANIM_BASEINFO = 0x4010
ANIM_TRACK = 0x4100
ANIM_KEYFRAME = 0x4110
ANIM_LINK = 0x5000

KNOWN_IDS = {HEADER, BLENDMODE, BONE, BONE_PARENT, ANIMATION,
             ANIM_BASEINFO, ANIM_TRACK, ANIM_KEYFRAME, ANIM_LINK}

MAX_LINE = 512


# --------------------------------------------------------------------------- #
# estructuras
# --------------------------------------------------------------------------- #
@dataclass
class KeyFrame:
    time: float
    rotation: tuple[float, float, float, float]      # (x, y, z, w) como en disco
    translation: tuple[float, float, float] = (0.0, 0.0, 0.0)
    scale: tuple[float, float, float] | None = None

    def as_list(self) -> list:
        out = [round(self.time, 6), [round(v, 6) for v in self.rotation],
               [round(v, 6) for v in self.translation]]
        if self.scale is not None:
            out.append([round(v, 6) for v in self.scale])
        return out


@dataclass
class Track:
    bone_index: int
    keys: list[KeyFrame] = field(default_factory=list)

    @property
    def first(self) -> float:
        return self.keys[0].time if self.keys else 0.0

    @property
    def last(self) -> float:
        return self.keys[-1].time if self.keys else 0.0

    def is_monotonic(self, eps: float = 1e-6) -> bool:
        return all(b.time >= a.time - eps for a, b in zip(self.keys, self.keys[1:]))


@dataclass
class Animation:
    name: str
    duration: float
    tracks: dict[str, Track] = field(default_factory=dict)
    base_info: str | None = None
    offset: int = 0

    @property
    def keyframe_count(self) -> int:
        return sum(len(t.keys) for t in self.tracks.values())


@dataclass
class Bone:
    index: int
    handle: int
    name: str
    position: tuple[float, float, float]
    rotation: tuple[float, float, float, float]      # (x, y, z, w)
    scale: tuple[float, float, float] | None = None
    parent: int | None = None


@dataclass
class Skeleton:
    path: Path
    version: str
    bones: list[Bone] = field(default_factory=list)
    animations: dict[str, Animation] = field(default_factory=dict)
    links: list[tuple[str, float]] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    def bone_names(self) -> list[str]:
        return [b.name for b in self.bones]

    def find_bone(self, name: str) -> Bone | None:
        for b in self.bones:
            if b.name == name:
                return b
        low = name.lower()
        for b in self.bones:
            if b.name.lower() == low:
                return b
        return None


# --------------------------------------------------------------------------- #
# lectura de bajo nivel
# --------------------------------------------------------------------------- #
def _read_line(buf: bytes, pos: int) -> tuple[str, int]:
    end = buf.find(b"\n", pos, pos + MAX_LINE)
    if end < 0:
        raise ValueError(f"linea sin fin en {pos}")
    return buf[pos:end].decode("latin-1"), end + 1


def _u16(buf: bytes, pos: int) -> int:
    return struct.unpack_from("<H", buf, pos)[0]


def _u32(buf: bytes, pos: int) -> int:
    return struct.unpack_from("<I", buf, pos)[0]


def _f32(buf: bytes, pos: int) -> float:
    return struct.unpack_from("<f", buf, pos)[0]


def _chunk_at(buf: bytes, pos: int) -> tuple[int, int] | None:
    """(id, length) si en `pos` empieza un chunk conocido y con pinta valida."""
    if pos + 6 > len(buf):
        return None
    cid = _u16(buf, pos)
    if cid not in KNOWN_IDS:
        return None
    clen = _u32(buf, pos + 2)
    if not (6 <= clen <= len(buf) - pos):
        return None
    return cid, clen


# --------------------------------------------------------------------------- #
# parser
# --------------------------------------------------------------------------- #
def parse_skeleton(source: Path | bytes, path: Path | None = None) -> Skeleton:
    buf = source.read_bytes() if isinstance(source, Path) else source
    path = path or (source if isinstance(source, Path) else Path("<bytes>"))
    sk = Skeleton(path=path, version="")
    if len(buf) < 8:
        sk.warnings.append("fichero vacio o truncado")
        return sk

    pos = 0
    if _u16(buf, 0) == HEADER:
        sk.version, pos = _read_line(buf, 2)

    while pos + 6 <= len(buf):
        chunk = _chunk_at(buf, pos)
        if chunk is None:
            sk.warnings.append(f"chunk desconocido en {pos}")
            break
        cid, clen = chunk
        end = pos + clen

        if cid == BLENDMODE:
            pos = end
        elif cid == BONE:
            bone, pos = _read_bone(buf, pos, len(sk.bones))
            sk.bones.append(bone)
        elif cid == BONE_PARENT:
            child = _u16(buf, pos + 6)
            parent = _u16(buf, pos + 8)
            for b in sk.bones:
                if b.handle == child:
                    b.parent = parent
            pos = end
        elif cid == ANIMATION:
            anim, pos = _read_animation(buf, pos, clen, sk)
            if anim is not None:
                sk.animations[anim.name] = anim
        elif cid == ANIM_LINK:
            name, p = _read_line(buf, pos + 6)
            scale = _f32(buf, p) if p + 4 <= end else 1.0
            sk.links.append((name, scale))
            pos = end
        else:
            sk.warnings.append(f"chunk 0x{cid:04x} inesperado en {pos}")
            pos = end

    # traducir padres (handle) a indices estables
    handle_to_index = {b.handle: b.index for b in sk.bones}
    for b in sk.bones:
        if b.parent is not None:
            b.parent = handle_to_index.get(b.parent)
    return sk


def _read_bone(buf: bytes, pos: int, index: int) -> tuple[Bone, int]:
    """Lee un chunk BONE. Devuelve el hueso y la posicion del chunk siguiente."""
    name, p = _read_line(buf, pos + 6)
    handle = _u16(buf, p)
    # layouts posibles tras el nombre, de mas moderno a mas antiguo
    for extra, has_scale in ((30, False), (42, True), (28, False), (40, True)):
        if _chunk_at(buf, p + extra) is not None:
            scale = None
            tail = p + 2
            x, y, z = struct.unpack_from("<3f", buf, tail)
            qx, qy, qz, qw = struct.unpack_from("<4f", buf, tail + 12)
            if has_scale:
                scale = struct.unpack_from("<3f", buf, tail + 28)
            return Bone(index=index, handle=handle, name=name,
                        position=(x, y, z), rotation=(qx, qy, qz, qw),
                        scale=scale), p + extra
    # ultimo recurso: asumir handle + pos + quat
    x, y, z = struct.unpack_from("<3f", buf, p + 2)
    qx, qy, qz, qw = struct.unpack_from("<4f", buf, p + 14)
    return Bone(index=index, handle=handle, name=name,
                position=(x, y, z), rotation=(qx, qy, qz, qw)), p + 30


def _read_animation(buf: bytes, pos: int, clen: int,
                    sk: Skeleton) -> tuple[Animation | None, int]:
    name, p = _read_line(buf, pos + 6)
    duration = _f32(buf, p)
    anim = Animation(name=name, duration=duration, offset=pos)
    cpos = p + 4
    end = pos + clen
    if cpos > end:
        sk.warnings.append(f"animacion {name!r} con length absurdo")
        return None, end

    while cpos + 6 <= end:
        chunk = _chunk_at(buf, cpos)
        if chunk is None:
            sk.warnings.append(f"animacion {name!r}: hijo raro en {cpos}")
            break
        cid, cclen = chunk
        cend = cpos + cclen
        if cid == ANIM_TRACK:
            track, cpos = _read_track(buf, cpos, cclen, sk)
            anim.tracks[sk.bones[track.bone_index].name] = track
        elif cid == ANIM_BASEINFO:
            base, bp = _read_line(buf, cpos + 6)
            anim.base_info = base
            cpos = cend
        else:
            sk.warnings.append(f"animacion {name!r}: chunk 0x{cid:04x}")
            cpos = cend
    return anim, end


def _read_track(buf: bytes, pos: int, clen: int,
                sk: Skeleton) -> tuple[Track, int]:
    cpos = pos + 6
    end = pos + clen
    bone_index = 0
    # los ficheros de Kenshi siempre llevan el indice; si no, el primer hijo
    # seria directamente un KEYFRAME.
    nxt = _chunk_at(buf, cpos)
    if nxt is not None and nxt[0] == ANIM_KEYFRAME:
        bone_index = 0
    else:
        bone_index = _u16(buf, cpos)
        cpos += 2
    track = Track(bone_index=bone_index)
    while cpos + 6 <= end:
        chunk = _chunk_at(buf, cpos)
        if chunk is None or chunk[0] != ANIM_KEYFRAME:
            break
        _, kclen = chunk
        kf = _read_keyframe(buf, cpos, kclen)
        track.keys.append(kf)
        cpos += kclen
    return track, end


def _read_keyframe(buf: bytes, pos: int, clen: int) -> KeyFrame:
    payload = clen - 6
    time = _f32(buf, pos + 6)
    if payload >= 44:
        qx, qy, qz, qw = struct.unpack_from("<4f", buf, pos + 10)
        x, y, z = struct.unpack_from("<3f", buf, pos + 26)
        sx, sy, sz = struct.unpack_from("<3f", buf, pos + 38)
        return KeyFrame(time, (qx, qy, qz, qw), (x, y, z), (sx, sy, sz))
    if payload >= 32:
        qx, qy, qz, qw = struct.unpack_from("<4f", buf, pos + 10)
        x, y, z = struct.unpack_from("<3f", buf, pos + 26)
        return KeyFrame(time, (qx, qy, qz, qw), (x, y, z))
    qx, qy, qz, qw = struct.unpack_from("<4f", buf, pos + 10)
    return KeyFrame(time, (qx, qy, qz, qw))


# --------------------------------------------------------------------------- #
# matematicas de poses (para medir)
# --------------------------------------------------------------------------- #
def q_normalize(q):
    x, y, z, w = q
    n = math.sqrt(x * x + y * y + z * z + w * w) or 1.0
    return (x / n, y / n, z / n, w / n)


def q_mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz)


def q_rotate(q, v):
    x, y, z, w = q
    vx, vy, vz = v
    tx = 2 * (y * vz - z * vy)
    ty = 2 * (z * vx - x * vz)
    tz = 2 * (x * vy - y * vx)
    return (vx + w * tx + (y * tz - z * ty),
            vy + w * ty + (z * tx - x * tz),
            vz + w * tz + (x * ty - y * tx))


def q_slerp(a, b, t: float):
    a = q_normalize(a)
    b = q_normalize(b)
    dot = sum(x * y for x, y in zip(a, b))
    if dot < 0.0:
        b = tuple(-v for v in b)
        dot = -dot
    if dot > 0.9995:
        out = tuple(x + t * (y - x) for x, y in zip(a, b))
        return q_normalize(out)
    theta = math.acos(min(1.0, dot))
    sin_t = math.sin(theta)
    wa = math.sin((1.0 - t) * theta) / sin_t
    wb = math.sin(t * theta) / sin_t
    return q_normalize(tuple(wa * x + wb * y for x, y in zip(a, b)))


def sample_track(track: Track, t: float) -> tuple[tuple, tuple]:
    """Rotacion (x,y,z,w) y traslacion interpoladas en el tiempo t."""
    keys = track.keys
    if not keys:
        return (0.0, 0.0, 0.0, 1.0), (0.0, 0.0, 0.0)
    if t <= keys[0].time:
        return keys[0].rotation, keys[0].translation
    if t >= keys[-1].time:
        return keys[-1].rotation, keys[-1].translation
    lo, hi = 0, len(keys) - 1
    while lo + 1 < hi:
        mid = (lo + hi) // 2
        if keys[mid].time <= t:
            lo = mid
        else:
            hi = mid
    a, b = keys[lo], keys[hi]
    span = b.time - a.time
    u = 0.0 if span <= 0 else (t - a.time) / span
    rot = q_slerp(a.rotation, b.rotation, u)
    trans = tuple(x + u * (y - x) for x, y in zip(a.translation, b.translation))
    return rot, trans


def pose_at(sk: Skeleton, anim: Animation, t: float) -> dict[str, tuple[tuple, tuple]]:
    """Pose local de cada hueso en el instante t (huesos sin track = rest)."""
    out = {}
    for bone in sk.bones:
        track = anim.tracks.get(bone.name)
        if track is None:
            out[bone.name] = (bone.rotation, bone.position)
        else:
            out[bone.name] = sample_track(track, t)
    return out


def rest_pose(sk: Skeleton) -> dict[str, tuple[tuple, tuple]]:
    return {b.name: (b.rotation, b.position) for b in sk.bones}


def world_transforms(sk: Skeleton, local: dict[str, tuple[tuple, tuple]]) -> dict[str, tuple]:
    """{hueso: (posicion_mundial, rotacion_mundial)} en una pasada."""
    world_pos: dict[str, tuple] = {}
    world_rot: dict[str, tuple] = {}
    for bone in sk.bones:                      # los padres van antes: por eso
        rot, trans = local[bone.name]          # los ficheros escriben en orden
        rot = q_normalize(rot)
        if bone.parent is None:
            world_pos[bone.name] = trans
            world_rot[bone.name] = rot
        else:
            parent = sk.bones[bone.parent]
            r = q_rotate(world_rot[parent.name], trans)
            p = world_pos[parent.name]
            world_pos[bone.name] = (p[0] + r[0], p[1] + r[1], p[2] + r[2])
            world_rot[bone.name] = q_mul(world_rot[parent.name], rot)
    return {name: (world_pos[name], world_rot[name]) for name in world_pos}


# --------------------------------------------------------------------------- #
# volcado
# --------------------------------------------------------------------------- #
def slugify(name: str) -> str:
    s = re.sub(r"[^A-Za-z0-9]+", "-", name.strip().lower()).strip("-")
    return s or "anim"


def linked_skeletons(sk: Skeleton) -> list[tuple[float, Skeleton]]:
    """Esqueletos a los que apunta ANIMATION_LINK (nombre + escala).

    Kenshi los usa para repartir animaciones entre varios ficheros (p. ej. una
    prenda `..._pants_...skeleton` enlaza 118 animaciones de otros). Se resuelven
    solo al volcar; el inventario ya recorre los 365 ficheros por separado.
    """
    out = []
    for name, scale in sk.links:
        path = sk.path.parent / name
        if path.exists():
            out.append((scale, parse_skeleton(path)))
    return out


def animation_to_dict(sk: Skeleton, anim: Animation) -> dict:
    return {
        "generated_by": "scripts/ogre_keyframes.py",
        "note": "Referencia extraida en local SOLO para medir. No es contenido del juego.",
        "source_skeleton": sk.path.name,
        "skeleton_version": sk.version,
        "animation": anim.name,
        "duration_s": round(anim.duration, 6),
        "track_count": len(anim.tracks),
        "keyframe_count": anim.keyframe_count,
        "base_info": anim.base_info,
        "conventions": {
            "quaternion_order": "x, y, z, w (orden crudo de OGRE)",
            "up_axis": "+Y (mundo)",
            "forward_axis": "+Z (mundo; los pies apuntan a +Z en el rest)",
            "units": "unidades Kenshi; el humano mide ~19.6 u de alto (~0.1 m/u)",
            "key_keyframe": "[tiempo_s, [qx,qy,qz,qw], [x,y,z]]",
        },
        "bones": [
            {"index": b.index, "name": b.name, "handle": b.handle,
             "parent": b.parent,
             "position": [round(v, 6) for v in b.position],
             "rotation_xyzw": [round(v, 6) for v in b.rotation]}
            for b in sk.bones
        ],
        "tracks": {
            name: {"bone_index": tr.bone_index,
                   "keys": [k.as_list() for k in tr.keys]}
            for name, tr in anim.tracks.items()
        },
    }


def inventory_rows(sk: Skeleton, rel: str = "") -> list[dict]:
    rows = []
    for anim in sk.animations.values():
        tracks = list(anim.tracks.values())
        first = min((t.first for t in tracks), default=0.0)
        last = max((t.last for t in tracks), default=0.0)
        mono = all(t.is_monotonic() for t in tracks)
        rows.append({
            "path": rel or sk.path.name,
            "skeleton": sk.path.name,
            "animation": anim.name,
            "duration_s": round(anim.duration, 4),
            "tracks": len(tracks),
            "keyframes": anim.keyframe_count,
            "first_s": round(first, 4),
            "last_s": round(last, 4),
            "duration_delta": round(last - anim.duration, 4),
            "monotonic": int(mono),
            "base_info": anim.base_info or "",
        })
    return rows


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def _iter_files(source: Path) -> list[Path]:
    return sorted(source.rglob("*.skeleton")) if source.is_dir() else [source]


def _tech_animations(csv_path: Path) -> list[str]:
    names: list[str] = []
    with csv_path.open(encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            anim = (row.get("animation") or "").strip()
            if anim and anim not in names:
                names.append(anim)
    return names


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("source", type=Path, help="directorio o .skeleton")
    ap.add_argument("out", type=Path, help="CSV de inventario o carpeta de JSON")
    ap.add_argument("--dump", action="append", default=[], metavar="ANIM",
                    help="animacion a volcar a JSON (repetible)")
    ap.add_argument("--techniques", type=Path,
                    help="combat_timings.csv: vuelca sus animaciones")
    ap.add_argument("--skeleton", default="",
                    help="nombre del .skeleton a usar para los volcados")
    args = ap.parse_args(argv)

    files = _iter_files(args.source)
    if not files:
        print(f"[!] no hay .skeleton en {args.source}")
        return 1

    wanted = list(args.dump)
    if args.techniques:
        wanted += [a for a in _tech_animations(args.techniques) if a not in wanted]

    if not wanted:
        rows: list[dict] = []
        bad = 0
        for f in files:
            try:
                sk = parse_skeleton(f)
            except Exception as exc:                     # noqa: BLE001
                print(f"[!] {f.name}: {exc}")
                bad += 1
                continue
            if sk.warnings:
                print(f"[!] {f.name}: {'; '.join(sk.warnings[:3])}")
            rel = str(f.relative_to(args.source)) if args.source.is_dir() else f.name
            rows.extend(inventory_rows(sk, rel))
        args.out.parent.mkdir(parents=True, exist_ok=True)
        with args.out.open("w", newline="", encoding="utf-8") as fh:
            w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()) if rows else
                               ["path", "skeleton", "animation"])
            w.writeheader()
            w.writerows(rows)
        mono = sum(1 for r in rows if r["monotonic"])
        print(f"archivos: {len(files)}  animaciones: {len(rows)}  "
              f"tracks monotonos: {mono}/{len(rows)}  keyframes: "
              f"{sum(r['keyframes'] for r in rows)}  errores: {bad}")
        print(f"-> {args.out}")
        return 0

    # volcado: elegir el esqueleto
    chosen: Skeleton | None = None
    for f in files:
        sk = parse_skeleton(f)
        if args.skeleton and sk.path.name.lower() != args.skeleton.lower():
            continue
        if chosen is None:
            chosen = sk
        if any(a in sk.animations for a in wanted):
            chosen = sk
            if all(a in sk.animations for a in wanted):
                break
    if chosen is None:
        print(f"[!] no hay ningun .skeleton en {args.source}")
        return 1

    args.out.mkdir(parents=True, exist_ok=True)
    index = {"source_skeleton": chosen.path.name, "version": chosen.version,
             "animations": []}
    missing = []
    for name in wanted:
        anim = chosen.animations.get(name)
        owner = chosen
        if anim is None:
            for scale, lsk in linked_skeletons(chosen):
                if name in lsk.animations:
                    anim = lsk.animations[name]
                    owner = lsk
                    break
        if anim is None:
            missing.append(name)
            continue
        data = animation_to_dict(owner, anim)
        if owner is not chosen:
            data["linked_from"] = chosen.path.name
        dest = args.out / f"{slugify(name)}.json"
        dest.write_text(json.dumps(data, ensure_ascii=False, indent=1),
                        encoding="utf-8")
        index["animations"].append({
            "name": name, "file": dest.name,
            "duration_s": data["duration_s"],
            "tracks": data["track_count"],
            "keyframes": data["keyframe_count"],
        })
    (args.out / "index.json").write_text(
        json.dumps(index, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"esqueleto: {chosen.path.name} ({chosen.version})  "
          f"volcadas: {len(index['animations'])}  "
          f"keyframes: {sum(a['keyframes'] for a in index['animations'])}")
    if missing:
        print(f"[!] no estan: {', '.join(missing)}")
    print(f"-> {args.out}")
    return 0 if not missing else 0


if __name__ == "__main__":
    raise SystemExit(main())
