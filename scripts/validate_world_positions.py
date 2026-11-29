#!/usr/bin/env python3
"""validate_world_positions.py - valida game/data/world_positions.json (M3, AN).

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido y forma de nivel superior (meta, worlds, placements, towns, zones).
  * `meta.counts` == lo que hay de verdad en las listas.
  * **Colocaciones** (pueblos colocados): id unico y correlativo, mundo conocido,
    `town`/`town_strid`/`town_name` cruzados con `game/data/towns.json`, x/z dentro
    del mapa (+-200.000 u), y coherente con `y_status` y el centinela -99,
    cuaternio de 4 numeros, `yaw` en [-180, 180] o nulo, sin duplicar
    (mundo, objeto del mundo).
  * **Tabla de pueblos**: mismo conjunto de id que towns.json, nombre y strid
    iguales, `placements` que apuntan de vuelta, y `position` coherente (medida:
    una de sus colocaciones; derivada: la misma de `from`, con `derived: true`).
  * **Zonas**: `index` y `file` cuadran, `building_count` == len(buildings),
    `bounds` == minimo/maximo reales, centroide dentro de los limites, `yaw` en
    rango, strid de edificio con forma `<n>-<fichero>`, `nearest_placement` del
    MISMO mundo.
  * **Cobertura**: ningun pueblo del towns.json se pierde; los pueblos con
    posicion no bajan de un minimo (si el parseo se rompe, cantan).
  * **12 casos negativos** propios: cada mutacion tiene que fallar.

Uso:

    python scripts/validate_world_positions.py
    python scripts/validate_world_positions.py --input ruta.json --towns ruta.json

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_INPUT = ROOT / "game" / "data" / "world_positions.json"
DEFAULT_TOWNS = ROOT / "game" / "data" / "towns.json"

WORLDS = ("base", "Newwworld", "rebirth", "Dialogue")
MAX_COORD = 200_000.0
MAX_Y = 6000.0            # u: la altura mas alta vista en el townlist es ~5.054
Y_SENTINEL = -99.0
MIN_PLACEMENTS = 300
MIN_TOWNS_WITH_POSITION = 250
MIN_ZONES = 500

TOP_KEYS = ("meta", "worlds", "placements", "towns", "zones")
META_KEYS = ("version", "generated_by", "source", "units", "axes", "y_sentinel",
             "link_radius", "merge_order", "counts", "derived_fields",
             "missing_fields", "unresolved", "unreadable_files", "notes")

STRID_RE = re.compile(r"^\d+-[A-Za-z0-9_.\[\]\(\)\-]+$")
BUILDING_RE = re.compile(r"^\d+-.+\.(?:base|mod)$")
SLUG_RE = re.compile(r"^[a-z0-9]+(?:_[a-z0-9]+)*$")
ZONE_FILE_RE = re.compile(r"^zone\.(\d+)\.(\d+)\.zone$")


class Validator:
    def __init__(self) -> None:
        self.errors: list[str] = []

    def err(self, msg: str) -> None:
        self.errors.append(msg)


def _num(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def _check_range(v: Validator, value, lo: float, hi: float, label: str) -> bool:
    if not _num(value):
        v.err(f"{label}: no es numero ({value!r})")
        return False
    if math.isnan(float(value)) or not lo <= value <= hi:
        v.err(f"{label}: fuera de rango [{lo}, {hi}] ({value})")
        return False
    return True


def validate_payload(payload: dict, towns_doc: dict) -> Validator:
    v = Validator()
    if not isinstance(payload, dict):
        v.err("el JSON de nivel superior no es un objeto")
        return v
    for key in TOP_KEYS:
        if key not in payload:
            v.err(f"falta la clave de nivel superior {key!r}")
    if v.errors:
        return v

    meta = payload["meta"]
    placements = payload["placements"]
    towns = payload["towns"]
    zones = payload["zones"]
    for key in META_KEYS:
        if key not in meta:
            v.err(f"meta: falta {key!r}")
    if meta.get("merge_order") != list(WORLDS):
        v.err(f"meta.merge_order: se esperaba {list(WORLDS)}")
    if meta.get("y_sentinel") != Y_SENTINEL:
        v.err(f"meta.y_sentinel: se esperaba {Y_SENTINEL}")

    # ------------------------------------------------------------- colocaciones
    towns_source = {t["id"]: t for t in towns_doc["towns"]}
    seen_ids = set()
    seen_objects = set()
    for i, p in enumerate(placements):
        label = f"placements[{i}]"
        for field in ("id", "world", "world_object", "town", "town_name",
                      "town_strid", "x", "y", "z", "y_status", "rotation",
                      "yaw", "states", "zone_cells"):
            if field not in p:
                v.err(f"{label}: falta {field!r}")
        if v.errors and any(label in e and "falta" in e for e in v.errors):
            continue
        if not isinstance(p["id"], int) or p["id"] != i:
            v.err(f"{label}: id {p['id']!r} no es correlativo")
        if p["id"] in seen_ids:
            v.err(f"{label}: id repetido {p['id']}")
        seen_ids.add(p["id"])
        if p["world"] not in WORLDS:
            v.err(f"{label}: mundo desconocido {p['world']!r}")
        key = (p["world"], p["world_object"])
        if key in seen_objects:
            v.err(f"{label}: objeto repetido {key}")
        seen_objects.add(key)
        if not p["world_object"] or not STRID_RE.match(p["world_object"]):
            v.err(f"{label}: world_object con forma rara {p['world_object']!r}")
        _check_range(v, p["x"], -MAX_COORD, MAX_COORD, f"{label}.x")
        _check_range(v, p["z"], -MAX_COORD, MAX_COORD, f"{label}.z")
        if p["y_status"] not in ("measured", "sentinel", "flat"):
            v.err(f"{label}.y_status: {p['y_status']!r} no vale")
        if p["y_status"] == "sentinel":
            if p["y"] != Y_SENTINEL:
                v.err(f"{label}: sentinel pero y={p['y']}")
        else:
            _check_range(v, p["y"], -MAX_Y, MAX_Y, f"{label}.y")
        if (p["y"] == Y_SENTINEL) != (p["y_status"] == "sentinel"):
            v.err(f"{label}: y={p['y']} no cuadra con y_status={p['y_status']}")
        if not isinstance(p["rotation"], list) or len(p["rotation"]) != 4:
            v.err(f"{label}.rotation: se esperaban 4 numeros")
        else:
            for k, value in enumerate(p["rotation"]):
                _check_range(v, value, -1.0, 1.0, f"{label}.rotation[{k}]")
        if p["yaw"] is not None:
            _check_range(v, p["yaw"], -180.0, 180.0, f"{label}.yaw")
        if not isinstance(p["states"], list) or any(
                not isinstance(s, str) for s in p["states"]):
            v.err(f"{label}.states: se esperaba una lista de cadenas")
        if not isinstance(p["zone_cells"], list):
            v.err(f"{label}.zone_cells: se esperaba una lista")
        else:
            for cell in p["zone_cells"]:
                if not (isinstance(cell, list) and len(cell) == 2
                        and all(isinstance(c, int) and 0 <= c <= 100 for c in cell)):
                    v.err(f"{label}.zone_cells: celda rara {cell!r}")
        if not SLUG_RE.match(str(p["town"])):
            v.err(f"{label}.town: {p['town']!r} no es un slug")
        source = towns_source.get(p["town"])
        if source is None:
            v.err(f"{label}.town: {p['town']!r} no esta en towns.json")
        elif p["town_strid"] != source["strid"] or p["town_name"] != source["name"]:
            v.err(f"{label}: {p['town_strid']}/{p['town_name']} no coincide con "
                  f"towns.json ({source['strid']}/{source['name']})")

    # --------------------------------------------------------- tabla de pueblos
    towns_ids = {t["id"] for t in towns_doc["towns"]}
    got_ids = {t["id"] for t in towns}
    if towns_ids != got_ids:
        faltan = sorted(towns_ids - got_ids)[:5]
        sobran = sorted(got_ids - towns_ids)[:5]
        v.err(f"towns: no coincide con towns.json (faltan {faltan}, "
              f"sobran {sobran})")
    placements_by_id = {p["id"]: p for p in placements}
    towns_by_id = {t["id"]: t for t in towns}
    for i, t in enumerate(towns):
        label = f"towns[{i}]"
        for field in ("id", "name", "strid", "removed", "override_town",
                      "placements", "worlds", "positions_by_world",
                      "position"):
            if field not in t:
                v.err(f"{label}: falta {field!r}")
        source = towns_by_id.get(t["id"])
        if source is None:
            continue
        if t["name"] != source["name"] or t["strid"] != source["strid"]:
            v.err(f"{label}: nombre/strid no coincide con towns.json")
        for pid in t["placements"]:
            p = placements_by_id.get(pid)
            if p is None:
                v.err(f"{label}: placement {pid} no existe")
            elif p["town"] != t["id"]:
                v.err(f"{label}: placement {pid} es de {p['town']}")
        pos = t["position"]
        deltas = t["positions_by_world"]
        if not isinstance(deltas, dict):
            v.err(f"{label}.positions_by_world: se esperaba un objeto")
        else:
            for world, entry in deltas.items():
                if world not in WORLDS:
                    v.err(f"{label}.positions_by_world: mundo {world!r}")
                    continue
                p = placements_by_id.get(entry.get("placement"))
                if p is None:
                    v.err(f"{label}.positions_by_world.{world}: colocacion "
                          f"{entry.get('placement')!r} no existe")
                elif p["world"] != world or (p["x"], p["z"]) != (entry["x"], entry["z"]):
                    v.err(f"{label}.positions_by_world.{world}: no cuadra con "
                          f"su colocacion")
            if t["position"] and not t["position"]["derived"] \
                    and t["position"]["world"] not in deltas:
                v.err(f"{label}: la posicion elegida no esta en "
                      f"positions_by_world")
        if pos is None:
            if t["placements"]:
                v.err(f"{label}: tiene colocaciones pero no posicion")
            continue
        for field in ("x", "y", "z", "world", "placement", "y_status", "derived"):
            if field not in pos:
                v.err(f"{label}.position: falta {field!r}")
        if v.errors and f"{label}.position" in v.errors[-1]:
            continue
        if pos["world"] not in WORLDS:
            v.err(f"{label}.position.world: {pos['world']!r}")
        if not isinstance(pos["derived"], bool):
            v.err(f"{label}.position.derived: no es bool")
        p = placements_by_id.get(pos["placement"])
        if p is None:
            v.err(f"{label}.position.placement: {pos['placement']} no existe")
            continue
        if (p["x"], p["y"], p["z"]) != (pos["x"], pos["y"], pos["z"]):
            v.err(f"{label}.position: no coincide con la colocacion "
                  f"{pos['placement']}")
        if pos["derived"]:
            origin = towns_by_id.get(pos.get("from", ""))
            if origin is None or origin["position"] is None:
                v.err(f"{label}.position: derivada sin pueblo de origen")
            elif (origin["position"]["x"], origin["position"]["z"]) != \
                    (pos["x"], pos["z"]):
                v.err(f"{label}.position: derivada pero no copia de "
                      f"{pos.get('from')}")
        elif t["placements"] and pos["placement"] not in t["placements"]:
            v.err(f"{label}.position: la colocacion elegida no es suya")

    # -------------------------------------------------------------------- zonas
    zone_keys = set()
    total_buildings = 0
    for i, z in enumerate(zones):
        label = f"zones[{i}]"
        for field in ("world", "index", "file", "filetype", "building_count",
                      "centroid", "bounds", "buildings", "nearest_placement",
                      "nearest_distance", "link"):
            if field not in z:
                v.err(f"{label}: falta {field!r}")
        if z["world"] not in WORLDS:
            v.err(f"{label}.world: {z['world']!r}")
        if z["filetype"] not in (15, 16):
            v.err(f"{label}.filetype: {z['filetype']!r}")
        path = Path(str(z["file"]).replace("\\", "/"))
        match = ZONE_FILE_RE.match(path.name)
        if not match:
            v.err(f"{label}.file: no parece zone.X.Y.zone ({z['file']!r})")
        else:
            expected = [int(x) for x in match.groups()]
            if list(z["index"]) != expected:
                v.err(f"{label}.index {z['index']} != fichero {expected}")
            key = (z["world"], tuple(expected))
            if key in zone_keys:
                v.err(f"{label}: zona repetida {key}")
            zone_keys.add(key)
        count = z["building_count"]
        if count != len(z["buildings"]):
            v.err(f"{label}: building_count {count} != {len(z['buildings'])}")
        total_buildings += len(z["buildings"])
        if not z["buildings"]:
            v.err(f"{label}: zona sin edificios exportada")
            continue
        xs = [b[1] for b in z["buildings"]]
        zs = [b[3] for b in z["buildings"]]
        ys = [b[2] for b in z["buildings"]]
        for k, (lo, hi) in enumerate((
                (z["bounds"]["x"][0], z["bounds"]["x"][1]),
                (z["bounds"]["z"][0], z["bounds"]["z"][1]),
                (z["bounds"]["y_rel"][0], z["bounds"]["y_rel"][1]))):
            if lo > hi:
                v.err(f"{label}.bounds[{k}]: minimo > maximo")
        if abs(z["bounds"]["x"][0] - min(xs)) > 0.2 or \
                abs(z["bounds"]["x"][1] - max(xs)) > 0.2:
            v.err(f"{label}.bounds.x: no cuadra con los edificios")
        if abs(z["bounds"]["z"][0] - min(zs)) > 0.2 or \
                abs(z["bounds"]["z"][1] - max(zs)) > 0.2:
            v.err(f"{label}.bounds.z: no cuadra con los edificios")
        if abs(z["bounds"]["y_rel"][0] - min(ys)) > 0.2 or \
                abs(z["bounds"]["y_rel"][1] - max(ys)) > 0.2:
            v.err(f"{label}.bounds.y_rel: no cuadra con los edificios")
        cx, cz = z["centroid"]
        if not (z["bounds"]["x"][0] - 1.0 <= cx <= z["bounds"]["x"][1] + 1.0):
            v.err(f"{label}.centroid.x: fuera de los limites")
        if not (z["bounds"]["z"][0] - 1.0 <= cz <= z["bounds"]["z"][1] + 1.0):
            v.err(f"{label}.centroid.z: fuera de los limites")
        for j, b in enumerate(z["buildings"]):
            blabel = f"{label}.buildings[{j}]"
            if not isinstance(b, list) or len(b) != 6:
                v.err(f"{blabel}: se esperaba [edificio, x, y, z, yaw, estados]")
                continue
            if not isinstance(b[0], str) or not BUILDING_RE.match(b[0]):
                v.err(f"{blabel}: strid de edificio con forma rara {b[0]!r}")
            _check_range(v, b[1], -MAX_COORD, MAX_COORD, f"{blabel}.x")
            _check_range(v, b[3], -MAX_COORD, MAX_COORD, f"{blabel}.z")
            if b[4] is not None:
                _check_range(v, b[4], -180.0, 180.0, f"{blabel}.yaw")
            if not isinstance(b[5], list) or any(
                    not isinstance(s, str) for s in b[5]):
                v.err(f"{blabel}.estados: se esperaba una lista de cadenas")
        link = z["nearest_placement"]
        if z["link"] not in ("zone_cell", "nearest", None):
            v.err(f"{label}.link: {z['link']!r} no vale")
        if (z["link"] is None) != (link is None):
            v.err(f"{label}: link y nearest_placement no cuadran")
        if link is not None:
            p = placements_by_id.get(link)
            if p is None:
                v.err(f"{label}.nearest_placement: {link} no existe")
            elif p["world"] != z["world"]:
                v.err(f"{label}.nearest_placement: es de otro mundo")
            elif z["link"] == "zone_cell" and list(z["index"]) not in \
                    p["zone_cells"]:
                v.err(f"{label}: enlazada por celda pero el pueblo no la declara")
            elif z["link"] == "nearest" and \
                    (z["nearest_distance"] or 0) > meta.get("link_radius", 2000.0):
                v.err(f"{label}: enlazada a {z['nearest_distance']} u "
                      f"(tope {meta.get('link_radius')})")
        elif z["nearest_distance"] is not None and z["nearest_distance"] < 0:
            v.err(f"{label}.nearest_distance: negativa")

    # ------------------------------------------------------------------ recuentos
    counts = meta["counts"]
    expected_counts = {
        "worlds": len(payload["worlds"]),
        "placements": len(placements),
        "towns_with_position": sum(1 for t in towns if t["position"]),
        "towns_with_position_measured": sum(
            1 for t in towns if t["position"] and not t["position"]["derived"]),
        "zones": len(zones),
        "buildings": total_buildings,
    }
    for key, value in expected_counts.items():
        if counts.get(key) != value:
            v.err(f"meta.counts.{key}: dice {counts.get(key)} y hay {value}")
    if counts.get("zones_linked") != sum(
            1 for z in zones if z["nearest_placement"] is not None):
        v.err("meta.counts.zones_linked: no cuadra")
    if counts.get("zones_linked_by_cell") != sum(
            1 for z in zones if z["link"] == "zone_cell"):
        v.err("meta.counts.zones_linked_by_cell: no cuadra")
    if counts.get("unresolved_town_refs") != len(
            meta.get("unresolved", {}).get("towns", [])):
        v.err("meta.counts.unresolved_town_refs: no cuadra")
    if counts.get("unreadable_files") != len(meta.get("unreadable_files", [])):
        v.err("meta.counts.unreadable_files: no cuadra")

    # ------------------------------------------------------------------ cobertura
    if len(placements) < MIN_PLACEMENTS:
        v.err(f"pocas colocaciones: {len(placements)} < {MIN_PLACEMENTS}")
    if expected_counts["towns_with_position"] < MIN_TOWNS_WITH_POSITION:
        v.err(f"pocos pueblos con posicion: "
              f"{expected_counts['towns_with_position']} < {MIN_TOWNS_WITH_POSITION}")
    if len(zones) < MIN_ZONES:
        v.err(f"pocas zonas: {len(zones)} < {MIN_ZONES}")
    if total_buildings < 10_000:
        v.err(f"pocos edificios: {total_buildings} < 10000")
    # todo pueblo del towns.json tiene que estar en la tabla
    missing = towns_ids - got_ids
    if missing:
        v.err(f"pueblos sin fila: {sorted(missing)[:5]}")
    # las colocaciones tienen que caer dentro de un mundo conocido
    bad_worlds = Counter(p["world"] for p in placements if p["world"] not in WORLDS)
    if bad_worlds:
        v.err(f"colocaciones en mundos desconocidos: {dict(bad_worlds)}")
    return v


def run_negative_tests(payload: dict, towns_doc: dict) -> tuple[int, list[str]]:
    """Cada mutacion tiene que producir al menos un error."""
    cases = []

    def case(name, mutate):
        cases.append((name, mutate))

    def first_placement(data):
        return data["placements"][0]

    case("x fuera del mapa",
         lambda d: first_placement(d).__setitem__("x", 999_999.0))
    case("pueblo inexistente",
         lambda d: first_placement(d).__setitem__("town", "no_existe"))
    case("strid de pueblo cambiado",
         lambda d: first_placement(d).__setitem__("town_strid", "1-gamedata.base"))
    case("id de colocacion repetido",
         lambda d: d["placements"][1].__setitem__("id", 0))
    case("sentinel sin -99",
         lambda d: first_placement(d).__setitem__("y", 12.0))
    case("yaw fuera de rango",
         lambda d: first_placement(d).__setitem__("yaw", 200.0))
    case("building_count mentiroso",
         lambda d: d["zones"][0].__setitem__(
             "building_count", d["zones"][0]["building_count"] + 1))
    case("bounds que no cuadran",
         lambda d: d["zones"][0]["bounds"]["x"].__setitem__(0, -199_999.0))
    case("centroide fuera de los limites",
         lambda d: d["zones"][0]["centroid"].__setitem__(0, 199_999.0))
    case("zona enlazada a otro mundo",
         lambda d: d["zones"][0].__setitem__("nearest_placement",
                                             len(d["placements"]) - 1))
    case("posicion derivada sin origen",
         lambda d: _break_derived(d))
    case("recuento de pueblos con posicion",
         lambda d: d["meta"]["counts"].__setitem__("towns_with_position", 1))

    failures = []
    log = []
    for name, mutate in cases:
        data = copy.deepcopy(payload)
        mutate(data)
        errors = validate_payload(data, towns_doc).errors
        if errors:
            log.append(f"ok   {name} -> {errors[0]}")
        else:
            failures.append(name)
            log.append(f"FALLA {name}: la mutacion paso")
    return len(failures), log


def _break_derived(data: dict) -> None:
    for town in data["towns"]:
        pos = town["position"]
        if pos and pos.get("derived"):
            pos.pop("from", None)
            return
    # si no hay ninguna derivada, se fuerza el caso en la primera con posicion
    for town in data["towns"]:
        pos = town["position"]
        if pos:
            pos["derived"] = True
            pos.pop("from", None)
            return


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Valida game/data/world_positions.json")
    ap.add_argument("--input", type=Path, default=DEFAULT_INPUT)
    ap.add_argument("--towns", type=Path, default=DEFAULT_TOWNS)
    ap.add_argument("--no-negative", action="store_true",
                    help="salta los casos negativos")
    args = ap.parse_args()

    if not args.input.is_file():
        print(f"falta {args.input}", file=sys.stderr)
        return 2
    if not args.towns.is_file():
        print(f"falta {args.towns}", file=sys.stderr)
        return 2

    payload = json.loads(args.input.read_text(encoding="utf-8"))
    towns_doc = json.loads(args.towns.read_text(encoding="utf-8"))

    v = validate_payload(payload, towns_doc)
    print(f"== world_positions.json ({args.input.name}) ==")
    counts = payload["meta"]["counts"]
    print(f"   mundos {counts['worlds']}  colocaciones {counts['placements']}  "
          f"zonas {counts['zones']}  edificios {counts['buildings']}  "
          f"pueblos con posicion {counts['towns_with_position']}")

    negative_failures, log = 0, []
    if not args.no_negative:
        negative_failures, log = run_negative_tests(payload, towns_doc)
        print("\n-- casos negativos (cada mutacion tiene que fallar) --")
        for line in log:
            print("  " + line)

    if v.errors:
        print(f"\n{len(v.errors)} ERROR(ES):")
        for error in v.errors[:40]:
            print("  - " + error)
    if negative_failures:
        print(f"\n{negative_failures} caso(s) negativo(s) NO fallaron")

    if v.errors or negative_failures:
        return 1
    print(f"\n== MAPA OK == ({len(log) if log else 0} negativos, 0 errores)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
