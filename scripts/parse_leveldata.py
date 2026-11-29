#!/usr/bin/env python3
"""parse_leveldata.py - saca POSICIONES (x/z) del mundo de Kenshi para M3.

Los `leveldata` de Kenshi (`leveldata.level`, `leveldata/zone.X.Y.zone`) **no**
son el FCS: son el mismo contenedor que los saves (`filetype 15`), que aqui se
reimplementa con la libreria estandar (sin dependencias). Las 28 zonas del mod
rebirth que vienen como `filetype 16` (FCS antiguo) llevan el MISMO cuerpo de
registro y tambien se leen. Formato verificado contra los 700 `zone.*.zone` y los
`*.level` de `data/` (ver `docs/m3-mapa.md`):

    cabecera   = L filetype (15) + L next_id + L n_registros
                 [filetype 16: L mod_version + S autor + S descripcion +
                                S dependencias + S refs + L desconocido + L n]
    registro   = L instance_count + L typecode + L id
                 + S nombre + S strid + L mod_data_type
                 + 7 secciones tipadas, en este orden y con la cuenta delante:
                     bool    n * (S clave + ?)
                     float   n * (S clave + F)
                     long    n * (S clave + L)
                     vec3    n * (S clave + F F F)
                     vec4    n * (S clave + F F F F)
                     string  n * (S clave + S)
                     filename n * (S clave + S)
                 + extra: L n * (S categoria + L m + m * (S strid + L L L))
                 + instances: L n * (S strid + S objetivo + F F F pos
                                     + F F F F rot + L m + m * S estado)
    cola       = [L cantidad + L valor *] * hasta el final (pools de ids; solo ft15)

    S = L longitud + bytes (sin NUL)     L = int32 LE     F = float32 LE
    ? = 1 byte

De ahi salen cuatro cosas utiles:

  * `leveldata.level` (registro typecode 38, strid `0-townlist`): la **lista de
    pueblos colocados** del mundo. Cada instancia es
    (id del objeto, strid del TOWN del FCS, posicion, rotacion, estados). Es la
    tabla que cruza con `game/data/towns.json` por `strid`.
  * `leveldata.level` (registros typecode 94, "estado de pueblo"): la **rejilla de
    zonas** que ocupa cada pueblo (`zones_count`, `zone_x_i`, `zone_y_i`) y un
    campo `instance` con el strid del objeto de mundo al que pertenece. Ese strid
    es el de la instancia del townlist: es el unico enlace MEDIDO entre un pueblo
    y sus `zone.X.Y.zone`.
  * `zone.X.Y.zone` (registro typecode 30, strid `...-buildinglist`): los
    **edificios** de esa zona, con posicion y rotacion absolutas en x/z.
  * `zone.X.Y.zone` (registros typecode 35): objetos colocados (muebles,
    puertas, carteles). Solo aportan `world Y pos` (altura absoluta).

Lo que NO se puede sacar (y por eso no se inventa):

  * El **nombre** de la zona/pueblo dentro del `.zone`: los registros se llaman
    "0" y el strid es un id de guardado (`0-base-S23`). La unica union con el
    nombre es por `strid` del TOWN en el townlist.
  * La **rejilla** zona (i, j) -> coordenada del mundo: no hay relacion afin
    exacta (residuo de ~2.300 u en el mundo base y ~25.000 u en los mods). El
    indice del fichero se conserva como etiqueta opaca; la posicion absoluta de
    los edificios se usa tal cual.
  * La `y` de los edificios: es **relativa** (la altura absoluta esta en el
    campo `world Y pos` de los typecode 35). No se mezcla con la `y` de los
    pueblos, que si es absoluta (o el centinela -99).
  * `interiors.level`: posiciones **locales** al edificio (muebles), no del
    mundo. Se cuenta pero no se exporta.
  * Las **carreteras** (typecode 53): hay 2.109 tramos con polilinea en el
    leveldata de Newwworld; quedan para un paso posterior.

Uso:

    python scripts/parse_leveldata.py                 # autodetecta Steam
    python scripts/parse_leveldata.py --kenshi "D:\\Kenshi"
    python scripts/parse_leveldata.py --out game/data/world_positions.json
    python scripts/parse_leveldata.py --towns game/data/towns.json

Salida: `game/data/world_positions.json` (posiciones, no contenido de Kenshi).
"""
from __future__ import annotations

import argparse
import json
import math
import re
import struct
import sys
from pathlib import Path

# 1 unidad del mundo = 0.1 m (docs/referencia-kenshi.md; coincide con el tamano
# del mapa: +-150.000 u = 30 km de lado).
UNIT_M = 0.1

# filetype del contenedor (save). Solo el 15 se exporta; el 10 y el 13 son
# versiones antiguas del mismo contenedor con `instances` distinto y no se
# descifraron (ver docs/m3-mapa.md, "lo que falta").
FILETYPE_LEVELDATA = 15
FILETYPE_FCS_OLD = 16
LEGACY_FILETYPES = (10, 13)

SECTIONS = ("bool", "float", "long", "vec3", "vec4", "string", "filename")

# Mundo -> (leveldata.level, [carpetas de zonas]). El orden es el de DEPENDENCIA
# de los datos de mundo, no el del FCS: dentro del `leveldata.level` de rebirth
# aparecen objetos "N-Newwworld-INGAME" y dentro del de Dialogue, objetos
# "N-rebirth-INGAME"; o sea que se construyeron uno encima de otro. El mundo base
# es el de referencia.
WORLDS = (
    ("base", "leveldata.level", ("leveldata", "newland/leveldata")),
    ("Newwworld", "newland/leveldata/Newwworld/leveldata.level",
     ("newland/leveldata/Newwworld",)),
    ("rebirth", "newland/leveldata/rebirth/leveldata.level",
     ("newland/leveldata/rebirth",)),
    ("Dialogue", "newland/leveldata/Dialogue/leveldata.level",
     ("newland/leveldata/Dialogue",)),
)
WORLD_IDS = tuple(w[0] for w in WORLDS)

# `leveldata - Copy.level` son copias de seguridad del autor del mod: el juego
# carga `leveldata.level` y nada mas. Se excluyen (y se cuentan).
COPY_RE = re.compile(r" - Copy(\s*\(\d+\))?\.level$", re.IGNORECASE)
ZONE_RE = re.compile(r"^zone\.(\d+)\.(\d+)\.zone$")
# un `buildinglist` apunta a registros BUILDING del FCS con forma "<n>-<fichero>";
# lo que no cuadre con esto no es un edificio con geometria
BUILDING_RE = re.compile(r"^\d+-.+\.(?:base|mod)$")

Y_SENTINEL = -99.0        # "sin altura" en el townlist
LINK_RADIUS = 2000.0      # u: umbral para colgar una zona de un pueblo (200 m)
MAX_COUNT = 1_000_000
MAX_COORD = 200_000.0     # u: el mapa mide ~30 km de lado (+-150.000)
MAX_Y_REL = 5000.0        # u: mas alla de esto la `y` del buildinglist no es altura

DEFAULT_KENSHI = Path(r"C:\Program Files (x86)\Steam\steamapps\common\Kenshi")
DEFAULT_OUT = Path(__file__).resolve().parent.parent / "game" / "data" / "world_positions.json"
DEFAULT_TOWNS = Path(__file__).resolve().parent.parent / "game" / "data" / "towns.json"


class LeveldataError(Exception):
    """Cabecera, recuento o registro que no cuadra con el formato."""


# --------------------------------------------------------------------------- #
# lectura de bajo nivel
# --------------------------------------------------------------------------- #
class Reader:
    def __init__(self, data: bytes, name: str = "") -> None:
        self.d = data
        self.p = 0
        self.name = name

    def _need(self, n: int) -> None:
        if self.p + n > len(self.d):
            raise LeveldataError(
                f"{self.name}: se piden {n} bytes en {self.p} y el fichero mide "
                f"{len(self.d)}")

    def i32(self) -> int:
        self._need(4)
        v = struct.unpack_from("<i", self.d, self.p)[0]
        self.p += 4
        return v

    def u8(self) -> int:
        self._need(1)
        v = self.d[self.p]
        self.p += 1
        return v

    def f32(self) -> float:
        self._need(4)
        v = struct.unpack_from("<f", self.d, self.p)[0]
        self.p += 4
        return v

    def s(self) -> bytes:
        n = self.i32()
        if n < 0 or n > len(self.d):
            raise LeveldataError(
                f"{self.name}: longitud de cadena invalida {n} en {self.p - 4}")
        self._need(n)
        v = self.d[self.p:self.p + n]
        self.p += n
        return v

    def count(self, what: str) -> int:
        n = self.i32()
        if not 0 <= n <= MAX_COUNT:
            raise LeveldataError(
                f"{self.name}: recuento absurdo en {what}: {n} ({self.p - 4})")
        return n

    def done(self) -> bool:
        return self.p >= len(self.d)


def _text(b: bytes) -> str:
    return b.decode("utf-8", "replace")


def read_record(r: Reader) -> dict:
    rec = {
        "instance_count": r.i32(),
        "typecode": r.i32(),
        "id": r.i32(),
        "name": r.s(),
        "strid": r.s(),
        "mod_data_type": r.i32(),
    }
    for section in SECTIONS:
        n = r.count(section)
        values = []
        for _ in range(n):
            key = r.s()
            if section == "bool":
                v = r.u8()
            elif section == "float":
                v = r.f32()
            elif section == "long":
                v = r.i32()
            elif section == "vec3":
                v = (r.f32(), r.f32(), r.f32())
            elif section == "vec4":
                v = (r.f32(), r.f32(), r.f32(), r.f32())
            else:
                v = r.s()
            values.append((key, v))
        rec[section] = values

    cat_count = r.count("extra")
    extra = []
    for _ in range(cat_count):
        cat = r.s()
        m = r.count("extra items")
        extra.append((cat, [(r.s(), r.i32(), r.i32(), r.i32()) for _ in range(m)]))
    rec["extra"] = extra

    inst_count = r.count("instances")
    instances = []
    for _ in range(inst_count):
        strid = r.s()
        target = r.s()
        pos = (r.f32(), r.f32(), r.f32())
        rot = (r.f32(), r.f32(), r.f32(), r.f32())
        states = [r.s() for _ in range(r.count("states"))]
        instances.append((strid, target, pos, rot, states))
    rec["instances"] = instances
    return rec


def read_leveldata(path: Path) -> dict:
    """Lee un contenedor de leveldata.

    Acepta `filetype 15` (save: cabecera corta + cola de pools de ids) y
    `filetype 16` (FCS antiguo: cabecera con autor/descripcion y SIN cola).
    Las 29 zonas del mod rebirth vienen en filetype 16 con el MISMO cuerpo de
    registro, asi que se leen igual. Los filetypes 10 y 13 (versiones antiguas)
    no se descifraron: se rechazan y se informan.
    """
    data = path.read_bytes()
    r = Reader(data, path.name)
    filetype = r.i32()
    if filetype in LEGACY_FILETYPES:
        raise LeveldataError(f"{path.name}: filetype {filetype} (legacy)")
    if filetype == FILETYPE_FCS_OLD:
        r.i32()                      # mod_version
        r.s(), r.s(), r.s(), r.s()   # autor, descripcion, dependencias, refs
        r.i32()                      # desconocido
        records = [read_record(r) for _ in range(r.count("registros"))]
        if not r.done():
            raise LeveldataError(f"{path.name}: sobran {len(data) - r.p} bytes")
        return {"filetype": filetype, "next_id": None, "records": records,
                "tail_blocks": []}
    if filetype != FILETYPE_LEVELDATA:
        raise LeveldataError(f"{path.name}: filetype {filetype} no es leveldata")
    next_id = r.i32()
    records = [read_record(r) for _ in range(r.count("registros"))]

    blocks = []
    while not r.done():
        n = r.i32()
        if n < 0 or r.p + n * 4 > len(data):
            raise LeveldataError(f"{path.name}: cola invalida en {r.p - 4}")
        blocks.append(n)
        r.p += n * 4
    if not r.done():
        raise LeveldataError(f"{path.name}: sobran {len(data) - r.p} bytes")
    return {"filetype": filetype, "next_id": next_id, "records": records,
            "tail_blocks": blocks}


def read_townlist(path: Path) -> tuple[list, dict[str, list[list[int]]], list[str]]:
    """Instancias del registro `0-townlist` (typecode 38) y celdas de zona.

    Las celdas salen de los registros typecode 94 ("estado de pueblo"): cada uno
    tiene `zones_count` y pares `zone_x_i` / `zone_y_i` (la rejilla de zonas que
    ocupa el pueblo) y un campo `instance` con el strid del objeto de mundo al
    que pertenece. Ese strid es el mismo que el de la instancia del townlist, asi
    que se pueden cruzar sin inventar nada.
    """
    mod = read_leveldata(path)
    out = []
    warnings = []
    cells: dict[str, list[list[int]]] = {}
    for rec in mod["records"]:
        if rec["typecode"] == 38:
            if _text(rec["strid"]) != "0-townlist":
                warnings.append(f"{path.name}: typecode 38 con strid "
                                f"{_text(rec['strid'])!r} (no es 0-townlist)")
            out.extend(rec["instances"])
        elif rec["typecode"] == 94:
            strings = {_text(k): v for k, v in rec["string"]}
            longs = {_text(k): v for k, v in rec["long"]}
            target = _text(strings.get("instance", b""))
            if not target:
                continue
            count = longs.get("zones_count", 0)
            found = []
            for i in range(max(0, count)):
                x, y = longs.get(f"zone_x_{i}"), longs.get(f"zone_y_{i}")
                if x is None or y is None:
                    continue
                found.append([x, y])
            # las variantes del mismo pueblo coinciden; se queda la mas completa
            if len(found) > len(cells.get(target, [])):
                cells[target] = found
    return out, cells, warnings


def yaw_deg(rot: tuple) -> float | None:
    """Giro sobre Y a partir del cuaternio (w, x, y, z). None si no es unitario."""
    w, x, y, z = rot
    norm = math.sqrt(w * w + x * x + y * y + z * z)
    if norm < 0.5:
        return None
    w, y = w / norm, y / norm
    deg = math.degrees(2.0 * math.atan2(y, w))
    return round((deg + 180.0) % 360.0 - 180.0, 1)


def zone_buildings(path: Path) -> tuple[int, list[list], int]:
    """Instancias del `buildinglist` (typecode 30).

    Devuelve (filetype, filas, huecos). Cada fila es
    [edificio, x, y, z, giro_y, estados]; el giro sale del cuaternio de ESA
    instancia (no es un campo del registro). Los "huecos" son instancias sin
    edificio objetivo: slots liberados o referencias a un objeto colocado que no
    llevan geometria.
    """
    mod = read_leveldata(path)
    rows = []
    holes = 0
    for rec in mod["records"]:
        if rec["typecode"] != 30:
            continue
        for strid, target, pos, rot, states in rec["instances"]:
            if not target:
                holes += 1
                continue
            name = _text(target)
            if not BUILDING_RE.match(name):
                # no es un BUILDING del FCS: referencia a un objeto de mundo
                # (sin geometria propia); no sirve para el mapa
                holes += 1
                continue
            rows.append([name, pos[0], pos[1], pos[2],
                         yaw_deg(rot), [_text(s) for s in states]])
    return mod["filetype"], rows, holes


# --------------------------------------------------------------------------- #
# extraccion
# --------------------------------------------------------------------------- #
def _round(value: float, digits: int = 1) -> float:
    return round(value, digits)


def build(kenshi: Path, towns_path: Path) -> dict:
    if not (kenshi / "data").is_dir():
        raise SystemExit(f"no encuentro {kenshi / 'data'}")
    data_dir = kenshi / "data"

    towns_doc = json.loads(towns_path.read_text(encoding="utf-8"))
    towns_by_strid = {t["strid"]: t for t in towns_doc["towns"]}

    worlds = []
    placements = []
    zones = []
    unreadable = []
    empty_zones = []
    empty_slots = 0
    warnings = []
    unresolved = {"towns": [], "backups": []}
    state_cells: dict[str, list[list[int]]] = {}

    for world, rel_level, zone_dirs in WORLDS:
        level_path = data_dir / rel_level
        info = {"id": world, "leveldata": rel_level, "zone_dirs": list(zone_dirs),
                "placements": 0, "zones": 0, "buildings": 0,
                "leveldata_filetype": None}
        instances = []
        if level_path.is_file():
            try:
                instances, cells, warns = read_townlist(level_path)
                info["leveldata_filetype"] = FILETYPE_LEVELDATA
                warnings.extend(warns)
                for key, found in cells.items():
                    if len(found) > len(state_cells.get(key, [])):
                        state_cells[key] = found
            except LeveldataError as exc:
                unreadable.append({"file": rel_level, "reason": str(exc)})
        else:
            warnings.append(f"{rel_level}: no existe")

        for inst in instances:
            world_object = _text(inst[0])
            target = _text(inst[1])
            pos, rot, states = inst[2], inst[3], inst[4]
            town = towns_by_strid.get(target)
            if town is None:
                unresolved["towns"].append({"world": world, "target": target,
                                            "world_object": world_object})
                continue
            if not (-MAX_COORD <= pos[0] <= MAX_COORD
                    and -MAX_COORD <= pos[2] <= MAX_COORD):
                warnings.append(f"{world}/{world_object}: coordenada fuera de "
                                f"rango {pos[0]:.0f},{pos[2]:.0f}")
            y_status = "measured"
            if pos[1] == Y_SENTINEL:
                y_status = "sentinel"
            elif world == "base" and pos[1] == 0.0:
                y_status = "flat"
            placements.append({
                "id": len(placements),
                "world": world,
                "world_object": world_object,
                "town": town["id"],
                "town_name": town["name"],
                "town_strid": target,
                "x": _round(pos[0]),
                "y": _round(pos[1], 3),
                "z": _round(pos[2]),
                "y_status": y_status,
                "rotation": [_round(v, 4) for v in rot],
                "yaw": yaw_deg(rot),
                "states": [_text(s) for s in states],
                "zone_cells": [],
            })
        info["placements"] = len(instances)

        for zone_dir in zone_dirs:
            folder = data_dir / zone_dir
            if not folder.is_dir():
                continue
            for path in sorted(folder.iterdir()):
                if not path.is_file() or not ZONE_RE.match(path.name):
                    continue
                index = [int(x) for x in ZONE_RE.match(path.name).groups()]
                rel = f"{zone_dir}/{path.name}"
                try:
                    filetype, buildings, holes = zone_buildings(path)
                except LeveldataError as exc:
                    unreadable.append({"file": rel, "reason": str(exc)})
                    continue
                empty_slots += holes
                if not buildings:
                    empty_zones.append(rel)
                    continue
                xs = [b[1] for b in buildings]
                zs = [b[3] for b in buildings]
                ys = [b[2] for b in buildings]
                rows = [[b[0], _round(b[1]), _round(b[2]), _round(b[3]), b[4],
                         b[5]] for b in buildings]
                zones.append({
                    "world": world,
                    "index": index,
                    "file": rel,
                    "filetype": filetype,
                    "building_count": len(buildings),
                    "centroid": [_round(sum(xs) / len(xs)),
                                 _round(sum(zs) / len(zs))],
                    "bounds": {
                        "x": [_round(min(xs)), _round(max(xs))],
                        "y_rel": [_round(min(ys)), _round(max(ys))],
                        "z": [_round(min(zs)), _round(max(zs))],
                    },
                    "buildings": rows,
                })
                info["zones"] += 1
                info["buildings"] += len(buildings)
                info.setdefault("zone_filetypes", {})
                info["zone_filetypes"][str(filetype)] = \
                    info["zone_filetypes"].get(str(filetype), 0) + 1

        worlds.append(info)

    # copias de seguridad del autor del mod (no las carga el juego)
    for path in sorted(data_dir.rglob("* - Copy*.level")):
        unresolved["backups"].append(str(path.relative_to(data_dir)))

    unreadable_files = sorted(unreadable, key=lambda e: e["file"])
    unresolved["empty_zones"] = empty_zones
    # las celdas de zona llegan de cualquier mundo; se atan despues de leerlos todos
    for p in placements:
        p["zone_cells"] = state_cells.get(p["world_object"], [])
    zones = _link_zones(zones, placements)
    towns = _town_table(towns_doc, placements)

    outliers = [(b[0], b[2]) for z in zones for b in z["buildings"]
                if abs(b[2]) > MAX_Y_REL]
    if outliers:
        names = ", ".join(sorted({name for name, _ in outliers}))
        warnings.append(f"{len(outliers)} edificios con |y| > {MAX_Y_REL:.0f}: "
                        f"la y no es altura ({names})")
    counts = {
        "worlds": len(worlds),
        "placements": len(placements),
        "towns_with_position": sum(1 for t in towns if t["position"]),
        "towns_with_position_measured": sum(
            1 for t in towns if t["position"] and not t["position"]["derived"]),
        "zones": len(zones),
        "zones_empty": len(empty_zones),
        "buildings": sum(z["building_count"] for z in zones),
        "empty_building_slots": empty_slots,
        "zones_linked": sum(1 for z in zones if z["nearest_placement"] is not None),
        "zones_linked_by_cell": sum(1 for z in zones if z["link"] == "zone_cell"),
        "placements_with_zone_cells": sum(1 for p in placements if p["zone_cells"]),
        "unreadable_files": len(unreadable_files),
        "unresolved_town_refs": len(unresolved["towns"]),
    }

    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/parse_leveldata.py",
            "source": "Kenshi 1.0.65 - copia local de data/ (no se redistribuye)",
            "units": {
                "unit_m": UNIT_M,
                "note": "1 u = 0,1 m; +-150.000 u = +-15 km por eje (30 km de lado)",
            },
            "axes": {
                "x": "absoluto (u)",
                "z": "absoluto (u)",
                "y_towns": "absoluto; -99 = sin altura en el fichero",
                "y_buildings": "RELATIVO a la zona: no comparable con y_towns",
            },
            "y_sentinel": Y_SENTINEL,
            "link_radius": LINK_RADIUS,
            "merge_order": list(WORLD_IDS),
            "counts": counts,
            "derived_fields": [
                "zones[].link / nearest_placement / nearest_distance (celda medida "
                "o distancia)",
                "towns[].position (mundo base primero; si no, el primer mundo de la "
                "cadena)",
                "towns[].position.derived (heredada de la cadena override_town)",
                "placements[].yaw (del cuaternion; no es un campo del fichero)",
                "placements[].y_status (sentinel/flat solo en el townlist base)",
            ],
            "missing_fields": [
                "nombre de pueblo dentro de zone.*.zone (solo hay id de guardado)",
                "rejilla zona (i,j) -> coordenada del mundo: no hay relacion afin "
                "exacta (residuo de ~2.300 u en base y ~25.000 u en los mods)",
                "altura absoluta de los edificios en el buildinglist (la absoluta "
                "esta en el campo `world Y pos` de los typecode 35, no se exporta)",
                "filetype 10/13 (5 zonas del mundo base): layout de `instances` "
                "distinto, sin descifrar",
            ],
            "unresolved": unresolved,
            "unreadable_files": unreadable_files,
            "notes": [
                "placements = lista de pueblos colocados (typecode 38, 0-townlist) "
                "con posicion absoluta; un pueblo puede aparecer varias veces "
                "(pueblos genericos) y en varios mundos.",
                "zone_cells = rejilla (i, j) que el estado del pueblo (typecode 94) "
                "declara para ese objeto de mundo; es el unico enlace medido entre "
                "un pueblo y sus ficheros zone.*.zone.",
                "zones = typecode 30 (buildinglist) de zone.X.Y.zone: edificios con "
                "x/z absolutas, y relativa y giro sobre Y.",
                "towns = tabla de cruce con towns.json: cada pueblo, sus "
                "apariciones por mundo y su posicion de referencia.",
                "buildings[x] = [edificio, x, y, z, yaw, estados]; la rotacion es "
                "por instancia y se convierte a giro sobre Y.",
                "Los mods de mundo (Newwworld, rebirth, Dialogue) colocan los "
                "pueblos en OTRO sitio que el mundo base: sus posiciones no se "
                "mezclan, cada una va con su mundo.",
                "No se exporta interiors.level: sus posiciones son locales al "
                "edificio (muebles), no del mundo.",
                "No se exporta la red de carreteras (typecode 53): 2.109 tramos y "
                "25.797 puntos en el leveldata de Newwworld, listos para un paso "
                "posterior.",
            ],
            "warnings": warnings[:80],
        },
        "worlds": worlds,
        "placements": placements,
        "towns": towns,
        "zones": zones,
    }


def _link_zones(zones: list[dict], placements: list[dict]) -> list[dict]:
    """Cuelga cada zona de una colocacion.

    Primero por el dato medido: si el estado del pueblo (typecode 94) declara la
    celda (i, j) de esta zona y solo un pueblo la reclama, ese manda
    (`link = "zone_cell"`). Si no, por distancia al centroide del mismo mundo
    (`link = "nearest"`) y solo hasta LINK_RADIUS. Se guarda la distancia para
    poder auditarlo.
    """
    claims: dict[tuple[str, tuple], list[int]] = {}
    for p in placements:
        for cell in p.get("zone_cells") or []:
            claims.setdefault((p["world"], tuple(cell)), []).append(p["id"])

    for zone in zones:
        cx, cz = zone["centroid"]
        best = None
        for p in placements:
            if p["world"] != zone["world"]:
                continue
            d = math.hypot(p["x"] - cx, p["z"] - cz)
            if best is None or d < best[0]:
                best = (d, p["id"])
        distance = None if best is None else _round(best[0])

        owners = claims.get((zone["world"], tuple(zone["index"])), [])
        if len(owners) == 1:
            zone["nearest_placement"] = owners[0]
            zone["link"] = "zone_cell"
            p = placements[owners[0]]
            distance = _round(math.hypot(p["x"] - cx, p["z"] - cz))
        elif best is not None and best[0] <= LINK_RADIUS:
            zone["nearest_placement"] = best[1]
            zone["link"] = "nearest"
        else:
            zone["nearest_placement"] = None
            zone["link"] = None
        zone["nearest_distance"] = distance
    return zones


def _town_table(towns_doc: dict, placements: list[dict]) -> list[dict]:
    """Tabla de cruce: cada pueblo de towns.json con sus apariciones y posicion.

    `ref.override town` apunta del pueblo BASE a su VARIANTE (Port North ->
    port_north_override_destroyed -> ...), asi que la variante hereda la
    posicion de la cadena a la que pertenece (derivado, marcado como tal).
    """
    by_town: dict[str, list[dict]] = {}
    for p in placements:
        by_town.setdefault(p["town"], []).append(p)

    rank = {w: i for i, w in enumerate(WORLD_IDS)}

    def pick(own: list[dict]) -> dict:
        # la posicion de referencia es la del mundo base (mapa vanilla, coherente);
        # si el pueblo no esta en la base, la del primer mundo de la cadena.
        # Dentro del mismo mundo, la primera aparicion con altura real.
        chosen = sorted(own, key=lambda p: (rank[p["world"]],
                                            0 if p["y_status"] == "measured" else 1,
                                            p["id"]))[0]
        return {
            "x": chosen["x"], "y": chosen["y"], "z": chosen["z"],
            "world": chosen["world"], "placement": chosen["id"],
            "y_status": chosen["y_status"], "derived": False,
        }

    rows = []
    for town in towns_doc["towns"]:
        own = by_town.get(town["id"], [])
        by_world = {}
        for p in sorted(own, key=lambda p: (rank[p["world"]], p["id"])):
            by_world.setdefault(p["world"], p)
        rows.append({
            "id": town["id"],
            "name": town["name"],
            "strid": town["strid"],
            "removed": bool(town.get("removed")),
            "override_town": (town.get("override_town") or {}).get("id"),
            "placements": [p["id"] for p in own],
            "worlds": sorted({p["world"] for p in own},
                             key=lambda w: rank.get(w, 99)),
            "positions_by_world": {
                w: {"x": p["x"], "y": p["y"], "z": p["z"], "placement": p["id"],
                    "y_status": p["y_status"]}
                for w, p in by_world.items()
            },
            "position": pick(own) if own else None,
        })

    index = {row["id"]: row for row in rows}
    # aristas base <-> variante, en los dos sentidos
    neighbours: dict[str, set[str]] = {}
    for row in rows:
        other = row["override_town"]
        if other and other in index:
            neighbours.setdefault(row["id"], set()).add(other)
            neighbours.setdefault(other, set()).add(row["id"])

    # BFS desde los pueblos con posicion medida: el resto de la cadena hereda
    queue = [(row["id"], row["id"]) for row in rows if row["position"]]
    seen = {tid for tid, _ in queue}
    while queue:
        current, origin = queue.pop(0)
        for other in sorted(neighbours.get(current, ())):
            if other in seen or index[other]["position"]:
                seen.add(other)
                continue
            inherited = dict(index[current]["position"])
            inherited.update({"derived": True, "from": origin, "origin": origin})
            index[other]["position"] = inherited
            seen.add(other)
            queue.append((other, origin))
    return rows


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def main() -> int:
    ap = argparse.ArgumentParser(
        description="Extrae posiciones del mundo de Kenshi (leveldata) para M3.")
    ap.add_argument("--kenshi", type=Path, default=DEFAULT_KENSHI,
                    help="carpeta de Kenshi (la que contiene data/)")
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--towns", type=Path, default=DEFAULT_TOWNS,
                    help="game/data/towns.json para cruzar por strid")
    args = ap.parse_args()

    if not args.towns.is_file():
        print(f"falta {args.towns}", file=sys.stderr)
        return 2
    payload = build(args.kenshi, args.towns)

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(payload, ensure_ascii=False,
                                   separators=(",", ":")), encoding="utf-8")

    counts = payload["meta"]["counts"]
    print(f"mundos: {counts['worlds']}   colocaciones: {counts['placements']}   "
          f"zonas: {counts['zones']}   edificios: {counts['buildings']}")
    print(f"pueblos con posicion: {counts['towns_with_position']} "
          f"({counts['towns_with_position_measured']} medidas, "
          f"{counts['towns_with_position'] - counts['towns_with_position_measured']} por override)")
    print(f"zonas colgadas de un pueblo: {counts['zones_linked']}/{counts['zones']}")
    print(f"ficheros ilegibles: {counts['unreadable_files']}   "
          f"refs de pueblo sin resolver: {counts['unresolved_town_refs']}")
    print(f"-> {args.out}  ({args.out.stat().st_size / 1e6:.1f} MB)")

    for item in payload["meta"]["unreadable_files"]:
        print(f"   ! {item['file']}  ({item['reason']})")
    for warning in payload["meta"]["warnings"][:10]:
        print(f"   ~ {warning}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
