#!/usr/bin/env python3
"""ogre_skeleton.py - extrae animaciones y duraciones de un .skeleton de OGRE.

Solo mide duraciones (inventario historico). Para POSES y keyframes esta
`scripts/ogre_keyframes.py`, que recorre los mismos chunks pero lee los huesos y
los keyframes completos; este se conserva porque `docs/kenshi-datos.md` y los
dumps antiguos se generan con el.

Formato (OgreSkeletonFileFormat.h):
    chunk = uint16 id + uint32 length (incluye cabecera) + datos
    0x1000 SKELETON_HEADER  (cabecera antigua: string hasta '\\n')
    0x1010 BLENDMODE
    0x2000 BONE
    0x3000 BONE_PARENT
    0x4000 ANIMATION        -> nombre (hasta '\\n', + NUL) + float duracion (s)
      0x4100 TRACK -> uint16 boneIndex + keyframes 0x4110
    0x5000 ANIMATION_LINK   -> otro .skeleton + escala

Uso:
    python scripts/ogre_skeleton.py <directorio o .skeleton> <salida.csv>
"""
from __future__ import annotations

import csv
import struct
import sys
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

KNOWN = {HEADER, BLENDMODE, BONE, BONE_PARENT, ANIMATION,
         ANIM_BASEINFO, ANIM_TRACK, ANIM_KEYFRAME, ANIM_LINK}


def read_cstr_line(buf: bytes, pos: int, limit: int = 256) -> tuple[str, int]:
    end = buf.find(b"\n", pos, pos + limit)
    if end < 0:
        end = buf.find(b"\0", pos, pos + limit)
    if end < 0:
        return "", pos
    name = buf[pos:end].decode("latin-1", "replace")
    nxt = end + 1
    if nxt < len(buf) and buf[nxt] == 0:
        nxt += 1
    return name, nxt


def parse_skeleton(path: Path, stats: dict) -> list[dict]:
    buf = path.read_bytes()
    n = len(buf)
    rows: list[dict] = []
    seen: set[str] = set()
    i = 0

    while True:
        i = buf.find(b"\x00\x40", i)  # id 0x4000 (little-endian)
        if i < 0 or i + 12 > n:
            break
        clen = struct.unpack_from("<I", buf, i + 2)[0]
        if not (12 <= clen <= 4_000_000) or i + clen > n:
            i += 2
            continue
        name_end = buf.find(b"\n", i + 6, min(i + 90, n))
        if name_end < 0:
            i += 2
            continue
        raw = buf[i + 6:name_end]
        if not (2 <= len(raw) <= 64) or any(c < 32 or c > 126 for c in raw):
            i += 2
            continue
        name = raw.decode("latin-1")
        if name in seen:
            i += clen
            continue

        # duracion: float justo tras el nombre (con o sin NUL de padding)
        duration = 0.0
        p = name_end + 1
        for off in range(0, 4):
            if p + off + 4 > n:
                break
            f = struct.unpack_from("<f", buf, p + off)[0]
            if 0.0005 < f < 900.0:
                duration = f
                break

        has_track = buf.find(b"\x00\x41", p, i + clen) >= 0
        if not has_track and duration == 0.0:
            i += 2
            continue

        tracks = buf.count(b"\x00\x41", p, i + clen)
        rows.append({
            "skeleton": path.name,
            "animation": name,
            "duration_s": round(duration, 4),
            "tracks": tracks,
            "bytes": clen,
        })
        seen.add(name)
        stats["anims"] += 1
        i += clen

    return rows


def find_next_chunk(buf: bytes, start: int) -> int | None:
    for i in range(start, len(buf) - 6):
        if struct.unpack_from("<H", buf, i)[0] in KNOWN:
            clen = struct.unpack_from("<I", buf, i + 2)[0]
            if 6 <= clen <= len(buf) - i:
                return i
    return None


def count_children(buf: bytes, start: int, end: int, want: int) -> int:
    count = 0
    pos = start
    while pos + 6 <= end:
        cid, clen = struct.unpack_from("<HI", buf, pos)
        if clen < 6 or pos + clen > end:
            break
        if cid == want:
            count += 1
        pos += clen
    return count


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    src = Path(sys.argv[1])
    out = Path(sys.argv[2])
    files = sorted(src.rglob("*.skeleton")) if src.is_dir() else [src]

    stats = {"headers": 0, "anims": 0, "bad_chunks": 0}
    rows: list[dict] = []
    for f in files:
        try:
            rows.extend(parse_skeleton(f, stats))
        except Exception as exc:  # noqa: BLE001
            print(f"[!] {f.name}: {exc}")

    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=["skeleton", "animation", "duration_s", "tracks", "bytes"])
        w.writeheader()
        w.writerows(rows)

    total = sum(r["duration_s"] for r in rows)
    print(f"archivos: {len(files)}   animaciones: {len(rows)}   "
          f"duracion total: {total/60:.1f} min   chunks invalidos: {stats['bad_chunks']}")
    print(f"-> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
