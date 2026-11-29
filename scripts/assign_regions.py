#!/usr/bin/env python3
"""assign_regions.py - asigna pueblos y zonas a las 6 regiones del mundo propio.

Lee:

    game/data/world_positions.json   (posiciones medidas; 172 pueblos + 103 derivados)
    game/data/world_regions.json     (poligonos/cajas de las 6 regiones, tema)
    game/data/world_theme.json       (ids, nombres y colores de region)

Escribe:

    game/data/town_regions.json      (una fila por pueblo y una por zona)

Reglas (las mismas que aplica scripts/validate_regions.py):

    * un punto cae en una region si su poligono lo contiene (borde incluido);
    * si cae en varias, manda la region con menor `priority` en world_regions.json;
    * `distance_to_border` es la distancia con signo al borde de la region
      asignada en unidades de mundo (1 u = 0,1 m): positiva dentro, 0 en el borde;
    * un pueblo sin posicion medida ni derivada queda con region "ausente":
      no se inventa una region ni una distancia.

Sin dependencias externas. Uso:

    python scripts\\assign_regions.py
    python scripts\\assign_regions.py --out game\\data\\town_regions.json
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
POSITIONS = ROOT / "game" / "data" / "world_positions.json"
REGIONS = ROOT / "game" / "data" / "world_regions.json"
THEME = ROOT / "game" / "data" / "world_theme.json"
OUT = ROOT / "game" / "data" / "town_regions.json"

ABSENT = "ausente"
FRONTIER_U = 5000.0  # 500 m: pueblo de frontera


# -- geometria (stdlib) -----------------------------------------------------

def load_json(path: Path) -> object:
    return json.loads(path.read_text(encoding="utf-8"))


def polygon_edges(vertices: list) -> list[tuple[float, float, float, float]]:
    n = len(vertices)
    return [(vertices[i][0], vertices[i][1],
             vertices[(i + 1) % n][0], vertices[(i + 1) % n][1])
            for i in range(n)]


def polygon_area(vertices: list) -> float:
    """Area absoluta por la formula del zapato (u^2)."""
    s = 0.0
    n = len(vertices)
    for i in range(n):
        x1, z1 = vertices[i]
        x2, z2 = vertices[(i + 1) % n]
        s += x1 * z2 - x2 * z1
    return abs(s) / 2.0


def polygon_bounds(vertices: list) -> tuple[float, float, float, float]:
    xs = [v[0] for v in vertices]
    zs = [v[1] for v in vertices]
    return min(xs), min(zs), max(xs), max(zs)


def distance_to_segment(px: float, pz: float,
                        x1: float, z1: float, x2: float, z2: float) -> float:
    dx = x2 - x1
    dz = z2 - z1
    if dx == 0.0 and dz == 0.0:
        return math.hypot(px - x1, pz - z1)
    t = ((px - x1) * dx + (pz - z1) * dz) / (dx * dx + dz * dz)
    t = max(0.0, min(1.0, t))
    return math.hypot(px - (x1 + t * dx), pz - (z1 + t * dz))


def point_in_polygon(vertices: list, x: float, z: float, eps: float = 1e-6) -> bool:
    """Ray casting; el borde cuenta como dentro (tolerancia eps en u)."""
    x0, z0, x1, z1 = polygon_bounds(vertices)
    if x < x0 - eps or x > x1 + eps or z < z0 - eps or z > z1 + eps:
        return False
    d = min(distance_to_segment(x, z, *edge) for edge in polygon_edges(vertices))
    if d <= eps:
        return True
    inside = False
    n = len(vertices)
    for i in range(n):
        xa, za = vertices[i]
        xb, zb = vertices[(i + 1) % n]
        if (za > z) != (zb > z):
            xi = xa + (z - za) * (xb - xa) / (zb - za)
            if x < xi:
                inside = not inside
    return inside


def signed_distance_to_border(vertices: list, x: float, z: float) -> float:
    """Distancia al borde del poligono: positiva dentro, negativa fuera, 0 borde."""
    d = min(distance_to_segment(x, z, *edge) for edge in polygon_edges(vertices))
    if not point_in_polygon(vertices, x, z):
        return -d
    return d


def region_hits(regions: list[dict], x: float, z: float) -> list[dict]:
    """Regiones que contienen el punto, de mayor a menor prioridad."""
    return [r for r in regions if point_in_polygon(r["vertices"], x, z)]


def assignment(regions: list[dict], x: float, z: float) -> tuple[str, float, int]:
    """(region, distancia con signo, numero de regiones que lo contienen)."""
    hits = region_hits(regions, x, z)
    if not hits:
        raise ValueError(f"punto fuera de toda region: x={x} z={z}")
    chosen = hits[0]
    return chosen["id"], signed_distance_to_border(chosen["vertices"], x, z), len(hits)


# -- construccion -----------------------------------------------------------

def sorted_regions(doc: dict) -> list[dict]:
    regions = sorted(doc["regions"], key=lambda r: r.get("priority", 999))
    return regions


def theme_regions(theme: dict) -> list[dict]:
    return [r for r in theme.get("regions", []) if isinstance(r, dict)]


def build(positions: dict, regions_doc: dict, theme: dict) -> dict:
    regions = sorted_regions(regions_doc)
    by_id = {r["id"]: r for r in regions}
    theme_rows = theme_regions(theme)
    theme_ids = [r["id"] for r in theme_rows]
    if set(theme_ids) != set(by_id):
        raise ValueError("world_regions.json y world_theme.json no tienen las mismas regiones")

    summary = {}
    for row in theme_rows:
        rid = row["id"]
        summary[rid] = {
            "name": row["name"],
            "color": row["color"],
            "towns": 0,
            "measured": 0,
            "derived": 0,
            "frontier_towns": 0,
            "zones": 0,
            "area_u2": round(polygon_area(by_id[rid]["vertices"])),
            "priority": by_id[rid]["priority"],
        }

    towns = []
    absent = 0
    shared = 0
    for town in positions["towns"]:
        tid = town["id"]
        pos = town.get("position")
        if not pos:
            absent += 1
            towns.append({
                "town_id": tid,
                "world": None,
                "region": ABSENT,
                "distance_to_border": None,
                "derived": False,
            })
            continue
        rid, dist, hits = assignment(regions, float(pos["x"]), float(pos["z"]))
        if hits > 1:
            shared += 1
        derived = bool(pos.get("derived"))
        summary[rid]["towns"] += 1
        summary[rid]["measured" if not derived else "derived"] += 1
        if dist <= FRONTIER_U:
            summary[rid]["frontier_towns"] += 1
        towns.append({
            "town_id": tid,
            "world": pos.get("world"),
            "region": rid,
            "distance_to_border": round(max(0.0, dist), 1),
            "derived": derived,
        })

    worlds_order = {w: i for i, w in enumerate(positions["meta"].get("merge_order", []))}
    zones = []
    for zone in positions["zones"]:
        cx, cz = zone["centroid"]
        rid, dist, _ = assignment(regions, float(cx), float(cz))
        summary[rid]["zones"] += 1
        zones.append({
            "world": zone["world"],
            "index": list(zone["index"]),
            "region": rid,
            "distance_to_border": round(max(0.0, dist), 1),
        })
    zones.sort(key=lambda z: (worlds_order.get(z["world"], 99), z["index"][0], z["index"][1]))
    towns.sort(key=lambda t: t["town_id"])

    measured = sum(1 for t in towns if t["region"] != ABSENT and not t["derived"])
    derived = sum(1 for t in towns if t["derived"])
    frontier = sum(1 for t in towns if t["distance_to_border"] is not None
                   and t["distance_to_border"] <= FRONTIER_U)

    return {
        "meta": {
            "version": 1,
            "generated_by": "scripts/assign_regions.py",
            "date": "2026-11-29",
            "source": [
                "game/data/world_positions.json",
                "game/data/world_regions.json",
                "game/data/world_theme.json",
            ],
            "units": positions["meta"].get("units", {}),
            "worlds": positions["meta"].get("merge_order", []),
            "priority": regions_doc["meta"].get("priority", []),
            "assignment": "primera region que contiene el punto segun priority; el borde cuenta como dentro",
            "absent_rule": "sin posicion medida ni derivada no se asigna region (no se inventa)",
            "frontier_u": FRONTIER_U,
            "distance_to_border": "distancia con signo al borde de la region asignada, en u (1 u = 0,1 m); positiva dentro, 0 en el borde",
            "counts": {
                "towns": len(towns),
                "measured": measured,
                "derived": derived,
                "absent": absent,
                "zones": len(zones),
                "shared_towns": shared,
                "frontier_towns": frontier,
            },
        },
        "regions": summary,
        "towns": towns,
        "zones": zones,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Asigna pueblos y zonas a las 6 regiones del tema")
    ap.add_argument("--out", default=str(OUT))
    args = ap.parse_args()

    for path in (POSITIONS, REGIONS, THEME):
        if not path.is_file():
            print(f"ERROR: no existe {path}", file=sys.stderr)
            return 2
    try:
        positions = load_json(POSITIONS)
        regions_doc = load_json(REGIONS)
        theme = load_json(THEME)
        data = build(positions, regions_doc, theme)
    except (json.JSONDecodeError, KeyError, ValueError, TypeError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    out = Path(args.out)
    out.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")

    counts = data["meta"]["counts"]
    print(f"archivo: {out}")
    print(f"regiones: {len(data['regions'])}   solapes declarados: "
          f"{len(regions_doc.get('overlaps', []))}   fronteras: {len(regions_doc.get('borders', []))}")
    print(f"pueblos: {counts['towns']}  ({counts['measured']} medidos, "
          f"{counts['derived']} derivados, {counts['absent']} ausentes)")
    print(f"zonas: {counts['zones']}   pueblos en solape: {counts['shared_towns']}   "
          f"pueblos de frontera (<= {FRONTIER_U:.0f} u): {counts['frontier_towns']}")
    print("pueblos por region:")
    for rid, row in data["regions"].items():
        print(f"  {rid:9s} total {row['towns']:3d}  medidos {row['measured']:3d}  "
              f"derivados {row['derived']:3d}  frontera {row['frontier_towns']:3d}  "
              f"zonas {row['zones']:3d}  area {row['area_u2'] / 1e8:6.2f} km2")
    print("== REGIONES OK ==")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
