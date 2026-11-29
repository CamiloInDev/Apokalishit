#!/usr/bin/env python3
"""validate_regions.py - valida las regiones del mundo propio (M3) y su asignacion.

Comprueba, sin dependencias externas:

    * world_regions.json: 6 regiones iguales a las de world_theme.json (id,
      nombre, color y acento), poligonos validos y simples, prioridades unicas,
      solapes simetricos y declarados, fronteras con longitud correcta.
    * cobertura: una rejilla de muestreo cubre toda la caja +-150.000 u; los
      solapes muestreados son exactamente los declarados.
    * town_regions.json: 348 filas (172 medidas, 103 derivadas, 73 ausentes),
      ids unicos y completos, region y distancia recalculadas con la misma
      geometria, `derived` y `world` coherentes con world_positions.json.
    * zonas: 624 centroides asignados; cada region tiene pueblos y zonas.
    * 17 casos negativos sobre copias en memoria.

Salida: resumen y exit 0 si todo esta bien, 1 si hay errores, 2 si falta un
archivo o el JSON no parsea. Mensajes ASCII (solo ids), aunque los JSON usen
UTF-8 con acentos.

Uso:
    python scripts\\validate_regions.py
    python scripts\\validate_regions.py --no-selftest
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import sys
from collections import Counter
from pathlib import Path

from assign_regions import (ABSENT, FRONTIER_U, assignment, point_in_polygon,
                            polygon_area, polygon_bounds, signed_distance_to_border,
                            sorted_regions)

ROOT = Path(__file__).resolve().parent.parent
REGIONS = ROOT / "game" / "data" / "world_regions.json"
TOWNS = ROOT / "game" / "data" / "town_regions.json"
POSITIONS = ROOT / "game" / "data" / "world_positions.json"
THEME = ROOT / "game" / "data" / "world_theme.json"

BOUNDS = (-150000.0, 150000.0)
SAMPLE_STEPS = 200          # rejilla 200x200 de centros de celda
DIST_TOL = 0.15             # el JSON redondea a 0,1 u
REGION_IDS = ("caribe", "andina", "magdalena", "pacifico", "llanos", "amazonia")
SHAPES = ("box", "polygon")
RESERVED = {ABSENT}


def load(path: Path) -> object:
    return json.loads(path.read_text(encoding="utf-8"))


def is_num(value: object) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def as_pair(value: object) -> tuple[float, float] | None:
    if (isinstance(value, (list, tuple)) and len(value) == 2
            and is_num(value[0]) and is_num(value[1])):
        return float(value[0]), float(value[1])
    return None


def segments_intersect(a: tuple, b: tuple, c: tuple, d: tuple) -> bool:
    def cross(o, p, q):
        return (p[0] - o[0]) * (q[1] - o[1]) - (p[1] - o[1]) * (q[0] - o[0])

    def on_seg(o, p, q):
        return (min(o[0], p[0]) - 1e-9 <= q[0] <= max(o[0], p[0]) + 1e-9
                and min(o[1], p[1]) - 1e-9 <= q[1] <= max(o[1], p[1]) + 1e-9
                and abs(cross(o, p, q)) <= 1e-9)

    d1 = cross(a, b, c)
    d2 = cross(a, b, d)
    d3 = cross(c, d, a)
    d4 = cross(c, d, b)
    if ((d1 > 1e-9 and d2 < -1e-9) or (d1 < -1e-9 and d2 > 1e-9)) and \
       ((d3 > 1e-9 and d4 < -1e-9) or (d3 < -1e-9 and d4 > 1e-9)):
        return True
    return (on_seg(a, b, c) or on_seg(a, b, d) or on_seg(c, d, a) or on_seg(c, d, b))


def is_simple_polygon(vertices: list) -> bool:
    n = len(vertices)
    if n < 3:
        return False
    edges = [(vertices[i], vertices[(i + 1) % n]) for i in range(n)]
    for i in range(n):
        for j in range(i + 1, n):
            if j == i + 1 or (i == 0 and j == n - 1):
                continue
            if segments_intersect(edges[i][0], edges[i][1], edges[j][0], edges[j][1]):
                return False
    return True


def distance_to_line(px: float, pz: float, a: tuple, b: tuple) -> float:
    dx = b[0] - a[0]
    dz = b[1] - a[1]
    if dx == 0.0 and dz == 0.0:
        return math.hypot(px - a[0], pz - a[1])
    t = ((px - a[0]) * dx + (pz - a[1]) * dz) / (dx * dx + dz * dz)
    t = max(0.0, min(1.0, t))
    return math.hypot(px - (a[0] + t * dx), pz - (a[1] + t * dz))


class Checker:
    def __init__(self) -> None:
        self.errors: list[str] = []

    def fail(self, where: str, msg: str) -> None:
        self.errors.append(f"{where}: {msg}")

    # -- world_regions -----------------------------------------------------
    def check_regions_doc(self, doc: object, theme: dict) -> None:
        if not isinstance(doc, dict):
            self.fail("world_regions", "el JSON debe ser un objeto")
            return
        for key in ("meta", "regions", "overlaps", "borders"):
            if key not in doc:
                self.fail("world_regions", f"falta la clave '{key}'")
        meta = doc.get("meta")
        if not isinstance(meta, dict):
            self.fail("world_regions.meta", "debe ser un objeto")
            meta = {}
        meta_keys = {"version", "id", "name", "date", "generated_by", "source",
                     "units", "axes", "world", "worlds_note", "resolution", "bounds",
                     "priority", "rules", "notes", "counts"}
        missing = meta_keys - set(meta)
        extra = set(meta) - meta_keys
        if missing:
            self.fail("world_regions.meta", f"faltan claves: {sorted(missing)}")
        if extra:
            self.fail("world_regions.meta", f"claves no declaradas: {sorted(extra)}")
        for key in ("id", "name", "date", "generated_by", "world"):
            if not isinstance(meta.get(key), str) or not meta.get(key, "").strip():
                self.fail(f"world_regions.meta.{key}", "debe ser una cadena no vacia")
        version = meta.get("version")
        if isinstance(version, bool) or not isinstance(version, int) or version < 1:
            self.fail("world_regions.meta.version", "debe ser un entero >= 1")
        if meta.get("bounds") != {"x": list(BOUNDS), "z": list(BOUNDS)}:
            self.fail("world_regions.meta.bounds", "debe ser x/z en [-150000, 150000]")

        theme_rows = {r.get("id"): r for r in theme.get("regions", []) if isinstance(r, dict)}
        regions = doc.get("regions")
        if not isinstance(regions, list):
            self.fail("world_regions.regions", "debe ser una lista")
            return
        if len(regions) != len(theme_rows):
            self.fail("world_regions.regions",
                      f"debe tener {len(theme_rows)} regiones (tiene {len(regions)})")
        ids = []
        priorities = []
        vertices_by_id: dict[str, list] = {}
        for idx, region in enumerate(regions):
            where = f"world_regions.regions[{idx}]"
            if not isinstance(region, dict):
                self.fail(where, "debe ser un objeto")
                continue
            rid = region.get("id")
            if isinstance(rid, str) and rid:
                where = f"world_regions.regions[{idx}] '{rid}'"
                ids.append(rid)
            keys = {"id", "name", "color", "accent", "shape", "vertices",
                    "priority", "shared_with", "meta"}
            missing = keys - set(region)
            extra = set(region) - keys
            if missing:
                self.fail(where, f"faltan campos: {sorted(missing)}")
            if extra:
                self.fail(where, f"campos no declarados: {sorted(extra)}")
            theme_row = theme_rows.get(rid)
            if theme_row is None:
                self.fail(where, "id no existe en world_theme.json")
            else:
                for key in ("name", "color", "accent"):
                    if region.get(key) != theme_row.get(key):
                        self.fail(where, f"{key} no coincide con el tema "
                                         f"({region.get(key)!r} != {theme_row.get(key)!r})")
            prio = region.get("priority")
            if isinstance(prio, bool) or not isinstance(prio, int) or not (1 <= prio <= len(theme_rows)):
                self.fail(where, "priority debe ser un entero 1..6")
            else:
                priorities.append(prio)
            shape = region.get("shape")
            if shape not in SHAPES:
                self.fail(where, f"shape debe ser uno de {SHAPES}")
            verts = region.get("vertices")
            pairs = []
            if not isinstance(verts, list) or len(verts) < 3:
                self.fail(where, "vertices debe ser una lista de >= 3 puntos")
            else:
                for k, item in enumerate(verts):
                    pair = as_pair(item)
                    if pair is None:
                        self.fail(where, f"vertices[{k}] debe ser [x, z] numerico")
                        pairs = []
                        break
                    x, z = pair
                    if not (BOUNDS[0] <= x <= BOUNDS[1] and BOUNDS[0] <= z <= BOUNDS[1]):
                        self.fail(where, f"vertices[{k}] fuera de la caja +-150000")
                    pairs.append(pair)
            if pairs:
                if polygon_area(pairs) <= 1.0:
                    self.fail(where, "el poligono tiene area nula")
                if not is_simple_polygon(pairs):
                    self.fail(where, "el poligono se cruza a si mismo")
                if shape == "box":
                    if len(pairs) != 4:
                        self.fail(where, "shape box exige 4 vertices")
                    else:
                        for k in range(4):
                            (x1, z1), (x2, z2) = pairs[k], pairs[(k + 1) % 4]
                            if abs(x1 - x2) > 1e-6 and abs(z1 - z2) > 1e-6:
                                self.fail(where, "shape box exige lados paralelos a los ejes")
                                break
                if isinstance(rid, str):
                    vertices_by_id[rid] = pairs
            shared = region.get("shared_with")
            if not isinstance(shared, list) or not all(isinstance(s, str) for s in shared):
                self.fail(where, "shared_with debe ser una lista de ids")
            meta_r = region.get("meta")
            if not isinstance(meta_r, dict):
                self.fail(where, "meta debe ser un objeto")
            else:
                crit = meta_r.get("criterion")
                if not isinstance(crit, str) or len(crit.strip()) < 20:
                    self.fail(where, "meta.criterion debe explicar el criterio (>= 20)")
                for key in ("theme_ref", "source", "world", "resolution"):
                    if not isinstance(meta_r.get(key), str) or not meta_r.get(key, "").strip():
                        self.fail(where, f"meta.{key} debe ser una cadena no vacia")

        if len(set(ids)) != len(ids):
            self.fail("world_regions.regions", f"ids duplicados: {sorted(ids)}")
        if set(ids) != set(theme_rows):
            self.fail("world_regions.regions", "los ids no son exactamente los del tema")
        if len(set(priorities)) != len(priorities):
            self.fail("world_regions.regions", f"prioridades duplicadas: {sorted(priorities)}")

        # shared_with simetrico
        by_id = {r.get("id"): r for r in regions if isinstance(r, dict)}
        for rid in ids:
            for other in by_id.get(rid, {}).get("shared_with", []) or []:
                if other not in by_id:
                    self.fail(f"world_regions.regions '{rid}'", f"shared_with '{other}' no existe")
                elif rid not in (by_id[other].get("shared_with") or []):
                    self.fail(f"world_regions.regions '{rid}'",
                              f"shared_with '{other}' no es reciproco")

        declared = meta.get("priority")
        expected = [r[0] for r in sorted(
            [(rid, r.get("priority")) for rid, r in by_id.items()],
            key=lambda p: p[1] if isinstance(p[1], int) else 999)]
        if isinstance(declared, list) and declared != expected:
            self.fail("world_regions.meta.priority",
                      f"debe listar las regiones por prioridad: {expected}")

        counts = meta.get("counts")
        if not isinstance(counts, dict):
            self.fail("world_regions.meta.counts", "debe ser un objeto")
        else:
            pairs = {"regions": len(regions),
                     "overlaps": len(doc.get("overlaps") or []),
                     "borders": len(doc.get("borders") or [])}
            for key, value in pairs.items():
                if counts.get(key) != value:
                    self.fail("world_regions.meta.counts",
                              f"{key}={counts.get(key)!r} no cuadra con {value!r}")

        self.check_overlaps(doc.get("overlaps"), vertices_by_id, ids)
        overlap_pairs = set()
        for ov in doc.get("overlaps") or []:
            if isinstance(ov, dict) and isinstance(ov.get("regions"), list) and len(ov["regions"]) == 2:
                overlap_pairs.add(tuple(sorted(ov["regions"])))
        for rid in ids:
            shared = by_id.get(rid, {}).get("shared_with") or []
            for other in shared:
                if (tuple(sorted((rid, other))) not in overlap_pairs):
                    self.fail(f"world_regions.regions '{rid}'",
                              f"shared_with '{other}' no tiene solape declarado")
        for pair in overlap_pairs:
            for rid, other in ((pair[0], pair[1]), (pair[1], pair[0])):
                if other not in (by_id.get(rid, {}).get("shared_with") or []):
                    self.fail(f"world_regions.regions '{rid}'",
                              f"falta '{other}' en shared_with para el solape declarado")
        self.check_borders(doc.get("borders"), vertices_by_id, ids, doc.get("overlaps"))

    def check_overlaps(self, overlaps: object, verts: dict, ids: list) -> None:
        if not isinstance(overlaps, list):
            self.fail("world_regions.overlaps", "debe ser una lista")
            return
        seen_ids = set()
        seen_pairs = set()
        for idx, ov in enumerate(overlaps):
            where = f"world_regions.overlaps[{idx}]"
            if not isinstance(ov, dict):
                self.fail(where, "debe ser un objeto")
                continue
            oid = ov.get("id")
            if not isinstance(oid, str) or not oid:
                self.fail(where, "id debe ser una cadena no vacia")
            elif oid in seen_ids:
                self.fail(where, f"id duplicado '{oid}'")
            else:
                seen_ids.add(oid)
            if ov.get("shared") is not True:
                self.fail(where, "shared debe ser true")
            if not isinstance(ov.get("kind"), str) or not ov.get("kind"):
                self.fail(where, "kind debe ser una cadena")
            pair = ov.get("regions")
            if (not isinstance(pair, list) or len(pair) != 2
                    or any(r not in ids for r in pair) or pair[0] == pair[1]):
                self.fail(where, "regions debe ser un par de ids distintos existentes")
                continue
            key = tuple(sorted(pair))
            if key in seen_pairs:
                self.fail(where, f"solape repetido: {key}")
            seen_pairs.add(key)
            ov_verts = ov.get("vertices")
            pairs = [as_pair(v) for v in ov_verts] if isinstance(ov_verts, list) else []
            if not pairs or any(p is None for p in pairs) or len(pairs) < 3:
                self.fail(where, "vertices debe ser una lista de >= 3 puntos")
                continue
            pairs = [p for p in pairs if p is not None]
            if not is_simple_polygon(pairs):
                self.fail(where, "el poligono del solape se cruza")
            area = ov.get("area_u2")
            real = polygon_area(pairs)
            if not is_num(area) or abs(float(area) - real) > 1.0:
                self.fail(where, f"area_u2={area!r} no cuadra con {real:.0f}")
            for point in pairs:
                for rid in pair:
                    poly = verts.get(rid)
                    if poly and not point_in_polygon(poly, point[0], point[1]):
                        self.fail(where, f"vertice {point} fuera de la region '{rid}'")
                        break

    def check_borders(self, borders: object, verts: dict, ids: list,
                      overlaps: object) -> None:
        if not isinstance(borders, list):
            self.fail("world_regions.borders", "debe ser una lista")
            return
        overlap_pairs = set()
        if isinstance(overlaps, list):
            for ov in overlaps:
                if isinstance(ov, dict) and isinstance(ov.get("regions"), list):
                    overlap_pairs.add(tuple(sorted(ov["regions"])))
        seen_ids = set()
        for idx, border in enumerate(borders):
            where = f"world_regions.borders[{idx}]"
            if not isinstance(border, dict):
                self.fail(where, "debe ser un objeto")
                continue
            bid = border.get("id")
            if not isinstance(bid, str) or not bid:
                self.fail(where, "id debe ser una cadena")
            elif bid in seen_ids:
                self.fail(where, f"id duplicado '{bid}'")
            else:
                seen_ids.add(bid)
            pair = border.get("regions")
            if (not isinstance(pair, list) or len(pair) != 2
                    or any(r not in ids for r in pair) or pair[0] == pair[1]):
                self.fail(where, "regions debe ser un par de ids distintos existentes")
                continue
            key = tuple(sorted(pair))
            if key in overlap_pairs:
                self.fail(where, "no puede haber frontera entre regiones solapadas")
            seg = border.get("segment")
            points = [as_pair(p) for p in seg] if isinstance(seg, list) and len(seg) == 2 else []
            if len(points) != 2 or any(p is None for p in points):
                self.fail(where, "segment debe ser [punto, punto]")
                continue
            a, b = points
            length = border.get("length_u")
            real = math.dist(a, b)
            if not is_num(length) or abs(float(length) - real) > 0.5:
                self.fail(where, f"length_u={length!r} no cuadra con {real:.0f}")
            for t in (0.0, 0.5, 1.0):
                px = a[0] + (b[0] - a[0]) * t
                pz = a[1] + (b[1] - a[1]) * t
                for rid in pair:
                    poly = verts.get(rid)
                    if poly is None:
                        continue
                    d = signed_distance_to_border(poly, px, pz)
                    if abs(d) > 1.0:
                        self.fail(where, f"el punto ({px:.0f}, {pz:.0f}) no esta en el borde de '{rid}'")

    def check_coverage(self, doc: dict, positions: dict) -> None:
        regions = doc.get("regions")
        if not isinstance(regions, list) or not regions:
            return
        polys = []
        for r in regions:
            if isinstance(r, dict) and isinstance(r.get("vertices"), list):
                pairs = [as_pair(v) for v in r["vertices"]]
                if pairs and all(p is not None for p in pairs):
                    polys.append((r.get("id"), pairs))
        step = (BOUNDS[1] - BOUNDS[0]) / SAMPLE_STEPS
        half = step / 2.0
        uncovered = 0
        pair_counts: Counter = Counter()
        for i in range(SAMPLE_STEPS):
            x = BOUNDS[0] + half + i * step
            for j in range(SAMPLE_STEPS):
                z = BOUNDS[0] + half + j * step
                hits = [rid for rid, poly in polys if point_in_polygon(poly, x, z)]
                if not hits:
                    uncovered += 1
                elif len(hits) > 1:
                    pair_counts[tuple(sorted(hits))] += 1
        if uncovered:
            self.fail("cobertura", f"{uncovered} celdas de muestreo sin region")
        declared = set()
        for ov in doc.get("overlaps") or []:
            if isinstance(ov, dict) and isinstance(ov.get("regions"), list) and len(ov["regions"]) == 2:
                declared.add(tuple(sorted(ov["regions"])))
        sampled = {p for p, n in pair_counts.items() if n > 0}
        extra = sampled - declared
        if extra:
            self.fail("cobertura", f"solapes sin declarar: {sorted(extra)}")
        missing = declared - sampled
        if missing:
            self.fail("cobertura", f"solapes declarados sin area: {sorted(missing)}")

        # Todo dato medido tiene region.
        for town in positions.get("towns", []):
            pos = town.get("position")
            if not pos:
                continue
            hits = [rid for rid, poly in polys
                    if point_in_polygon(poly, float(pos["x"]), float(pos["z"]))]
            if not hits:
                self.fail(f"pueblo '{town.get('id')}'", "sin region (cae fuera de la caja)")
        for zone in positions.get("zones", []):
            cx, cz = zone.get("centroid", [None, None])
            if not is_num(cx) or not is_num(cz):
                self.fail(f"zona {zone.get('world')}", "centroide no numerico")
                continue
            if not any(point_in_polygon(poly, float(cx), float(cz)) for _, poly in polys):
                self.fail(f"zona {zone.get('world')} {zone.get('index')}", "sin region")

    # -- town_regions ------------------------------------------------------
    def check_towns_doc(self, doc: object, regions_doc: dict,
                        positions: dict, theme: dict) -> None:
        if not isinstance(doc, dict):
            self.fail("town_regions", "el JSON debe ser un objeto")
            return
        for key in ("meta", "regions", "towns", "zones"):
            if key not in doc:
                self.fail("town_regions", f"falta la clave '{key}'")
        meta = doc.get("meta")
        if not isinstance(meta, dict):
            self.fail("town_regions.meta", "debe ser un objeto")
            meta = {}
        meta_keys = {"version", "generated_by", "date", "source", "units", "worlds",
                     "priority", "assignment", "absent_rule", "frontier_u",
                     "distance_to_border", "counts"}
        missing = meta_keys - set(meta)
        extra = set(meta) - meta_keys
        if missing:
            self.fail("town_regions.meta", f"faltan claves: {sorted(missing)}")
        if extra:
            self.fail("town_regions.meta", f"claves no declaradas: {sorted(extra)}")
        if meta.get("frontier_u") != FRONTIER_U:
            self.fail("town_regions.meta.frontier_u", f"debe ser {FRONTIER_U:.0f}")
        if meta.get("generated_by") != "scripts/assign_regions.py":
            self.fail("town_regions.meta.generated_by", "debe ser scripts/assign_regions.py")

        regions = sorted_regions(regions_doc)
        region_ids = [r["id"] for r in regions]
        theme_rows = {r.get("id"): r for r in theme.get("regions", []) if isinstance(r, dict)}
        pos_towns = {t.get("id"): t for t in positions.get("towns", []) if isinstance(t, dict)}
        rows = doc.get("towns")
        if not isinstance(rows, list):
            self.fail("town_regions.towns", "debe ser una lista")
            return
        if len(rows) != len(pos_towns):
            self.fail("town_regions.towns", f"debe tener {len(pos_towns)} filas (tiene {len(rows)})")
        ids = []
        measured = derived = absent = frontier = shared = 0
        per_region: dict[str, dict] = {rid: {"towns": 0, "measured": 0, "derived": 0,
                                             "frontier_towns": 0} for rid in region_ids}
        for idx, row in enumerate(rows):
            where = f"town_regions.towns[{idx}]"
            if not isinstance(row, dict):
                self.fail(where, "debe ser un objeto")
                continue
            keys = {"town_id", "world", "region", "distance_to_border", "derived"}
            missing = keys - set(row)
            extra = set(row) - keys
            if missing:
                self.fail(where, f"faltan campos: {sorted(missing)}")
            if extra:
                self.fail(where, f"campos no declarados: {sorted(extra)}")
            tid = row.get("town_id")
            if not isinstance(tid, str) or not tid:
                self.fail(where, "town_id debe ser una cadena")
                continue
            ids.append(tid)
            town = pos_towns.get(tid)
            if town is None:
                self.fail(where, f"'{tid}' no existe en world_positions.json")
                continue
            pos = town.get("position")
            region = row.get("region")
            dist = row.get("distance_to_border")
            is_derived = row.get("derived")
            if not pos:
                absent += 1
                if region != ABSENT:
                    self.fail(where, f"sin posicion debe quedar '{ABSENT}' (tiene {region!r})")
                if row.get("world") is not None:
                    self.fail(where, "sin posicion no puede tener world")
                if dist is not None:
                    self.fail(where, "sin posicion no puede tener distance_to_border")
                if is_derived is not False:
                    self.fail(where, "sin posicion derived debe ser false")
                continue
            expected_world = pos.get("world")
            if row.get("world") != expected_world:
                self.fail(where, f"world={row.get('world')!r} no cuadra con {expected_world!r}")
            if region not in region_ids:
                self.fail(where, f"region={region!r} no es una region del tema")
                continue
            derived_expected = bool(pos.get("derived"))
            if is_derived is not derived_expected:
                self.fail(where, f"derived={is_derived!r} no cuadra con {derived_expected!r}")
            try:
                exp_region, exp_dist, hits = assignment(regions, float(pos["x"]), float(pos["z"]))
            except ValueError as exc:
                self.fail(where, str(exc))
                continue
            if region != exp_region:
                self.fail(where, f"region={region!r} no cuadra con la geometria ({exp_region!r})")
            if not is_num(dist) or dist < 0:
                self.fail(where, "distance_to_border debe ser un numero >= 0")
            elif abs(float(dist) - max(0.0, exp_dist)) > DIST_TOL:
                self.fail(where, f"distance_to_border={dist!r} no cuadra con {exp_dist:.1f}")
            elif float(dist) <= FRONTIER_U:
                frontier += 1
            if hits > 1:
                shared += 1
            if derived_expected:
                derived += 1
            else:
                measured += 1
            row_sum = per_region[region]
            row_sum["towns"] += 1
            row_sum["measured" if not derived_expected else "derived"] += 1
            if is_num(dist) and float(dist) <= FRONTIER_U:
                row_sum["frontier_towns"] += 1

        if len(set(ids)) != len(ids):
            dup = sorted({i for i in ids if ids.count(i) > 1})
            self.fail("town_regions.towns", f"town_id duplicado: {dup}")
        if ids != sorted(ids):
            self.fail("town_regions.towns", "las filas deben ir ordenadas por town_id")
        if set(ids) != set(pos_towns):
            self.fail("town_regions.towns", "los town_id no cubren exactamente world_positions.json")

        zones = doc.get("zones")
        zone_rows = zones if isinstance(zones, list) else []
        if not isinstance(zones, list):
            self.fail("town_regions.zones", "debe ser una lista")
        pos_zones = {(z.get("world"), tuple(z.get("index", []))): z
                     for z in positions.get("zones", []) if isinstance(z, dict)}
        if len(zone_rows) != len(pos_zones):
            self.fail("town_regions.zones", f"debe tener {len(pos_zones)} filas (tiene {len(zone_rows)})")
        zone_keys = set()
        zones_by_region: Counter = Counter()
        for idx, row in enumerate(zone_rows):
            where = f"town_regions.zones[{idx}]"
            if not isinstance(row, dict):
                self.fail(where, "debe ser un objeto")
                continue
            keys = {"world", "index", "region", "distance_to_border"}
            if keys - set(row):
                self.fail(where, f"faltan campos: {sorted(keys - set(row))}")
                continue
            if set(row) - keys:
                self.fail(where, f"campos no declarados: {sorted(set(row) - keys)}")
            key = (row.get("world"), tuple(row.get("index", [])))
            if key in zone_keys:
                self.fail(where, f"zona duplicada {key}")
            zone_keys.add(key)
            zone = pos_zones.get(key)
            if zone is None:
                self.fail(where, f"zona {key} no existe en world_positions.json")
                continue
            cx, cz = zone["centroid"]
            try:
                exp_region, exp_dist, _ = assignment(regions, float(cx), float(cz))
            except ValueError as exc:
                self.fail(where, str(exc))
                continue
            if row.get("region") != exp_region:
                self.fail(where, f"region={row.get('region')!r} no cuadra ({exp_region!r})")
            dist = row.get("distance_to_border")
            if not is_num(dist) or dist < 0 or abs(float(dist) - max(0.0, exp_dist)) > DIST_TOL:
                self.fail(where, f"distance_to_border={dist!r} no cuadra con {exp_dist:.1f}")
            if row.get("region") in region_ids:
                zones_by_region[row.get("region")] += 1
        if zone_keys != set(pos_zones):
            self.fail("town_regions.zones", "las zonas no cubren exactamente world_positions.json")

        # Resumen por region y conteos.
        summary = doc.get("regions")
        if not isinstance(summary, dict):
            self.fail("town_regions.regions", "debe ser un objeto")
        else:
            if set(summary) != set(region_ids):
                self.fail("town_regions.regions", "las claves no son las regiones del tema")
            for rid in region_ids:
                row = summary.get(rid)
                if not isinstance(row, dict):
                    self.fail(f"town_regions.regions '{rid}'", "debe ser un objeto")
                    continue
                theme_row = theme_rows.get(rid, {})
                if row.get("name") != theme_row.get("name"):
                    self.fail(f"town_regions.regions '{rid}'", "name no coincide con el tema")
                if row.get("color") != theme_row.get("color"):
                    self.fail(f"town_regions.regions '{rid}'", "color no coincide con el tema")
                for key in ("towns", "measured", "derived", "frontier_towns", "zones"):
                    exp = zones_by_region.get(rid, 0) if key == "zones" else per_region[rid][key]
                    if row.get(key) != exp:
                        self.fail(f"town_regions.regions '{rid}'",
                                  f"{key}={row.get(key)!r} no cuadra con {exp!r}")
                if row.get("towns", 0) < 1:
                    self.fail(f"town_regions.regions '{rid}'", "region del tema sin pueblos")
                if row.get("zones", 0) < 1:
                    self.fail(f"town_regions.regions '{rid}'", "region del tema sin zonas")

        counts = meta.get("counts")
        expected = {"towns": len(rows), "measured": measured, "derived": derived,
                    "absent": absent, "zones": len(zone_rows),
                    "shared_towns": shared, "frontier_towns": frontier}
        if not isinstance(counts, dict):
            self.fail("town_regions.meta.counts", "debe ser un objeto")
        else:
            if set(counts) != set(expected):
                self.fail("town_regions.meta.counts",
                          f"claves {sorted(counts)} != {sorted(expected)}")
            for key, value in expected.items():
                if counts.get(key) != value:
                    self.fail("town_regions.meta.counts",
                              f"{key}={counts.get(key)!r} no cuadra con {value!r}")


def run_checks(regions_doc: dict, towns_doc: dict, positions: dict,
               theme: dict, full: bool = True) -> Checker:
    ck = Checker()
    ck.check_regions_doc(regions_doc, theme)
    if full:
        ck.check_coverage(regions_doc, positions)
    ck.check_towns_doc(towns_doc, regions_doc, positions, theme)
    return ck


# -- casos negativos -------------------------------------------------------

def mut_color(docs: dict) -> None:
    docs["regions"]["regions"][0]["color"] = "#000000"


def mut_duplicate_region(docs: dict) -> None:
    docs["regions"]["regions"].append(copy.deepcopy(docs["regions"]["regions"][1]))


def mut_out_of_bounds(docs: dict) -> None:
    docs["regions"]["regions"][2]["vertices"][0] = [999999, -82000]


def mut_coverage_hole(docs: dict) -> None:
    for region in docs["regions"]["regions"]:
        if region["id"] == "amazonia":
            region["vertices"] = [[-88000, -150000], [150000, -150000],
                                  [150000, -120000], [-88000, -120000]]


def mut_undeclared_overlap(docs: dict) -> None:
    for region in docs["regions"]["regions"]:
        if region["id"] == "llanos":
            region["vertices"] = [[60000, -82000], [150000, -82000],
                                  [150000, 78000], [60000, 78000]]


def mut_border_length(docs: dict) -> None:
    docs["regions"]["borders"][0]["length_u"] = 1


def mut_overlap_area(docs: dict) -> None:
    docs["regions"]["overlaps"][0]["area_u2"] += 1000000000


def mut_priority_duplicate(docs: dict) -> None:
    for region in docs["regions"]["regions"]:
        if region["id"] == "llanos":
            region["priority"] = 1


def mut_symmetric(docs: dict) -> None:
    for region in docs["regions"]["regions"]:
        if region["id"] == "caribe":
            region["shared_with"] = []


def mut_town_region(docs: dict) -> None:
    for row in docs["towns"]["towns"]:
        if row["region"] == "pacifico":
            row["region"] = "caribe"
            break


def mut_town_distance(docs: dict) -> None:
    for row in docs["towns"]["towns"]:
        if row["distance_to_border"] is not None:
            row["distance_to_border"] = float(row["distance_to_border"]) + 5000
            break


def mut_absent_with_region(docs: dict) -> None:
    for row in docs["towns"]["towns"]:
        if row["region"] == ABSENT:
            row["region"] = "andina"
            row["distance_to_border"] = 0.0
            break


def mut_missing_town(docs: dict) -> None:
    docs["towns"]["towns"].pop()


def mut_derived_flag(docs: dict) -> None:
    for row in docs["towns"]["towns"]:
        if row["region"] != ABSENT:
            row["derived"] = not row["derived"]
            break


def mut_counts(docs: dict) -> None:
    docs["towns"]["meta"]["counts"]["towns"] += 1


def mut_zone_region(docs: dict) -> None:
    for row in docs["towns"]["zones"]:
        if row["region"] == "llanos":
            row["region"] = "caribe"
            break


def mut_summary(docs: dict) -> None:
    docs["towns"]["regions"]["llanos"]["towns"] += 1


NEGATIVES = [
    ("color_de_region", mut_color),
    ("region_duplicada", mut_duplicate_region),
    ("vertice_fuera_de_caja", mut_out_of_bounds),
    ("hueco_de_cobertura", mut_coverage_hole),
    ("solape_sin_declarar", mut_undeclared_overlap),
    ("frontera_con_longitud_mala", mut_border_length),
    ("area_de_solape_mala", mut_overlap_area),
    ("prioridad_duplicada", mut_priority_duplicate),
    ("shared_with_no_reciproco", mut_symmetric),
    ("pueblo_en_region_equivocada", mut_town_region),
    ("distancia_de_pueblo_mala", mut_town_distance),
    ("ausente_con_region", mut_absent_with_region),
    ("pueblo_que_falta", mut_missing_town),
    ("derived_cambiado", mut_derived_flag),
    ("conteos_del_meta", mut_counts),
    ("zona_en_region_equivocada", mut_zone_region),
    ("resumen_por_region", mut_summary),
]


def selftest(regions_doc: dict, towns_doc: dict, positions: dict, theme: dict) -> int:
    failed = 0
    for name, mutate in NEGATIVES:
        docs = {"regions": copy.deepcopy(regions_doc),
                "towns": copy.deepcopy(towns_doc),
                "positions": copy.deepcopy(positions)}
        try:
            mutate(docs)
        except (KeyError, IndexError, TypeError) as exc:
            print(f"  FALLO selftest: '{name}' no se pudo aplicar: {exc}", file=sys.stderr)
            failed += 1
            continue
        ck = run_checks(docs["regions"], docs["towns"], docs["positions"], theme, full=True)
        if not ck.errors:
            print(f"  FALLO selftest: '{name}' no se detecto", file=sys.stderr)
            failed += 1
    return failed


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida world_regions.json y town_regions.json")
    ap.add_argument("--no-selftest", action="store_true", help="omite los casos negativos")
    args = ap.parse_args()

    for path in (REGIONS, TOWNS, POSITIONS, THEME):
        if not path.is_file():
            print(f"ERROR: no existe {path}", file=sys.stderr)
            return 2
    try:
        regions_doc = load(REGIONS)
        towns_doc = load(TOWNS)
        positions = load(POSITIONS)
        theme = load(THEME)
    except json.JSONDecodeError as exc:
        print(f"ERROR: JSON invalido: {exc}", file=sys.stderr)
        return 2

    ck = run_checks(regions_doc, towns_doc, positions, theme, full=True)

    print(f"archivo: {REGIONS}")
    print(f"archivo: {TOWNS}")
    region_rows = regions_doc.get("regions") if isinstance(regions_doc.get("regions"), list) else []
    town_rows = towns_doc.get("towns") if isinstance(towns_doc.get("towns"), list) else []
    zone_rows = towns_doc.get("zones") if isinstance(towns_doc.get("zones"), list) else []
    print(f"regiones: {len(region_rows)}   solapes: "
          f"{len(regions_doc.get('overlaps') or [])}   fronteras: "
          f"{len(regions_doc.get('borders') or [])}")
    print(f"pueblos: {len(town_rows)}   zonas: {len(zone_rows)}")
    counts = town_rows and towns_doc.get("meta", {}).get("counts", {})
    if isinstance(counts, dict) and counts:
        print(f"  medidos: {counts.get('measured')}   derivados: {counts.get('derived')}   "
              f"ausentes: {counts.get('absent')}")
        print(f"  en solape: {counts.get('shared_towns')}   "
              f"de frontera: {counts.get('frontier_towns')}")
    summary = towns_doc.get("regions")
    if isinstance(summary, dict):
        print("pueblos por region:")
        for rid, row in summary.items():
            if isinstance(row, dict):
                print(f"  {rid:9s} total {row.get('towns')}  medidos {row.get('measured')}  "
                      f"derivados {row.get('derived')}  zonas {row.get('zones')}")

    negatives = 0 if args.no_selftest else selftest(regions_doc, towns_doc, positions, theme)

    if ck.errors:
        print(f"\n== FALLOS: {len(ck.errors)} ==")
        for err in ck.errors:
            print("  - " + err)
        return 1
    if negatives:
        print(f"\n== FALLOS: {negatives} caso(s) negativo(s) sin detectar ==", file=sys.stderr)
        return 1
    if not args.no_selftest:
        print(f"\nselftest: {len(NEGATIVES)} negativos, 0 fallos")
    print("== REGIONES OK == world_regions.json y town_regions.json validos")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
