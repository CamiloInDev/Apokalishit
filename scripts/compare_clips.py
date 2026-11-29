#!/usr/bin/env python3
"""compare_clips.py - compara nuestros clips con la referencia medida (MCA).

Lee los volcados que escribe `game/scripts/dump_our_clips.gd` en
`re/kenshi/reference/` (IGNORADO por git; es material LOCAL para medir):

    ours_sagital.json / ours_lateral.json / ours_downward.json
        los tres clips del juego muestreados a 41 tiempos normalizados
    mca_<clip>_rig.json
        el volcado del mod (`mca_<clip>.json`) cargado con `reference_clip.gd`
        y muestreado por el MISMO codigo, o sea medido sobre nuestro rig

Por que no se compara contra `mca_<clip>.json` directamente: ese JSON solo trae
cuaterniones de delta por hueso y la altura de la cadera; no tiene posiciones de
mano ni de pies, asi que no se puede medir en metros. `mca_<clip>_rig.json` es
ese mismo clip retargeteado a `m0_mannequin.glb`, que es la unica forma honesta
de poner los dos en la misma vara (el mismo camino que `docs/anim-retarget.md`).

Que imprime, por pareja (clip propio, referencia):
  * una tabla con las articulaciones medidas: media de |delta|, p95 y maximo
    sobre los 41 tiempos;
  * el delta en las marcas del gesto (`hesitate` e `impacto`, normalizadas);
  * veredicto con umbrales: hombro < 10 grados, torso < 10, rodilla < 15,
    paso < 0.10 m (duros); codo, pitch sagital y mano solo avisan;
  * el ranking de que clip propio esta mas cerca de la referencia.

El "hombro" duro es el SWING en 3D (cuanto se separa el humero de su rest), no
el pitch proyectado: cuando el brazo barre en el plano lateral la proyeccion
sagital se vuelve ambigua y salta de signo (medido: 172 grados de diferencia
aparente en el barrido de `katana_kiriharai`). El pitch sagital se sigue
imprimiendo como aviso, porque es la medida de `docs/referencia-kenshi.md` §5 y
sirve para los clips que se mueven en ese plano.

Salidas:
  0  informe hecho (aunque haya deltas fuera de umbral) o "no disponible"
  1  con --strict y algun delta duro fuera de umbral
  2  volcado ilegible o incompleto (41 muestras, tiempos, finitos)

Uso:
    python scripts/compare_clips.py
    python scripts/compare_clips.py --strict
    python scripts/compare_clips.py --dir "C:/.../re/kenshi/reference"
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DIR = ROOT / "re" / "kenshi" / "reference"
SAMPLES = 41
TOL_T = 1e-6


@dataclass(frozen=True)
class Metric:
    key: str
    label: str
    unit: str
    threshold: float
    hard: bool
    angular: bool


## Los umbrales duros son los del encargo (hombro, torso, rodilla, paso). El codo
## y la mano se informan con umbral blando: son sensibles a la calibracion de la
## hoja y a la longitud del brazo (el nuestro es 18 % mas corto que el de Kenshi).
METRICS: tuple[Metric, ...] = (
    Metric("shoulder_swing_deg", "hombro (swing 3D)", "grados", 10.0, True, False),
    Metric("shoulder_pitch_deg", "hombro (pitch sagital)", "grados", 15.0, False, True),
    Metric("elbow_deg", "codo (flexion)", "grados", 15.0, False, False),
    Metric("torso_pitch_deg", "torso (inclinacion)", "grados", 10.0, True, True),
    Metric("torso_yaw_deg", "torso (yaw)", "grados", 10.0, True, True),
    Metric("knee_R_deg", "rodilla R", "grados", 15.0, True, False),
    Metric("hand_height_m", "mano (altura)", "m", 0.15, False, False),
    Metric("hand_forward_m", "mano (avance)", "m", 0.15, False, False),
    Metric("hand_lateral_m", "mano (lateral)", "m", 0.15, False, False),
    Metric("stance_width_m", "postura (ancho de pies)", "m", 0.10, False, False),
    Metric("hips_drop_m", "cadera (descenso)", "m", 0.05, False, False),
    Metric("step_m", "paso (L - R)", "m", 0.10, True, False),
)


class DumpError(Exception):
    """El volcado no tiene la forma esperada."""


def wrap_deg(value: float) -> float:
    """Diferencia angular envuelta a (-180, 180]."""
    v = math.fmod(value + 180.0, 360.0)
    if v < 0.0:
        v += 360.0
    return v - 180.0


def load(path: Path) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise DumpError(f"{path.name}: no se puede leer ({exc})") from exc


def check_dump(data: dict, path: Path) -> None:
    """Invariantes del volcado: 41 muestras, tiempos monotonos y valores finitos."""
    n = int(data.get("samples", 0))
    if n != SAMPLES:
        raise DumpError(f"{path.name}: {n} muestras, se esperaban {SAMPLES}")
    measures = data.get("measures")
    if not isinstance(measures, dict):
        raise DumpError(f"{path.name}: falta 'measures'")
    for metric in METRICS:
        values = measures.get(metric.key)
        if not isinstance(values, list) or len(values) != n:
            raise DumpError(f"{path.name}: '{metric.key}' no trae {n} valores")
        if any(not isinstance(v, (int, float)) or not math.isfinite(v) for v in values):
            raise DumpError(f"{path.name}: '{metric.key}' trae valores no finitos")
    hand = data.get("hand")
    if not isinstance(hand, list) or len(hand) != n:
        raise DumpError(f"{path.name}: 'hand' no trae {n} muestras")
    prev = -1.0
    for row in hand:
        if not isinstance(row, list) or len(row) != 4:
            raise DumpError(f"{path.name}: muestra de mano mal formada")
        t = float(row[0])
        if not math.isfinite(t) or t < prev - TOL_T or t > 1.0 + TOL_T:
            raise DumpError(f"{path.name}: tiempos de mano no monotonos ({t})")
        prev = t
    if not (data.get("bones") and isinstance(data["bones"], dict)):
        raise DumpError(f"{path.name}: falta 'bones'")


def interp(values: list[float], frac: float) -> float:
    """Valor en `frac` (0..1) sobre una rejilla uniforme de 41 muestras."""
    n = len(values)
    x = min(max(frac, 0.0), 1.0) * (n - 1)
    i = int(math.floor(x))
    if i >= n - 1:
        return float(values[-1])
    u = x - i
    return float(values[i]) * (1.0 - u) + float(values[i + 1]) * u


def delta(ours: float, ref: float, angular: bool) -> float:
    d = ours - ref
    return wrap_deg(d) if angular else d


def p95(values: list[float]) -> float:
    ordered = sorted(abs(v) for v in values)
    idx = max(0, math.ceil(0.95 * len(ordered)) - 1)
    return ordered[idx]


def compare_pair(ours: dict, ref: dict) -> dict:
    marks = ours.get("marks") or {}
    hesitate = float(marks.get("hesitate", 0.5))
    impact = float(marks.get("impact", 1.0))
    rows = []
    for metric in METRICS:
        a = [float(v) for v in ours["measures"][metric.key]]
        b = [float(v) for v in ref["measures"][metric.key]]
        diffs = [delta(x, y, metric.angular) for x, y in zip(a, b)]
        d_hes = delta(interp(a, hesitate), interp(b, hesitate), metric.angular)
        d_imp = delta(interp(a, impact), interp(b, impact), metric.angular)
        worst_landmark = max(abs(d_hes), abs(d_imp))
        rows.append({
            "metric": metric,
            "mean": sum(abs(d) for d in diffs) / len(diffs),
            "p95": p95(diffs),
            "max": max(abs(d) for d in diffs),
            "hesitate": d_hes,
            "impact": d_imp,
            "fail": metric.hard and worst_landmark > metric.threshold,
            "warn": (not metric.hard) and worst_landmark > metric.threshold,
        })
    hard_rows = [r for r in rows if r["metric"].hard]
    score = sum(max(abs(r["hesitate"]), abs(r["impact"])) / r["metric"].threshold
                for r in hard_rows) / len(hard_rows)
    curve_score = sum(r["p95"] / r["metric"].threshold
                      for r in hard_rows) / len(hard_rows)
    return {
        "rows": rows,
        "hesitate": hesitate,
        "impact": impact,
        "score": score,
        "curve_score": curve_score,
        "failures": [r for r in rows if r["fail"]],
        "warnings": [r for r in rows if r["warn"]],
    }


def print_pair(ours: dict, ref: dict, result: dict) -> None:
    clip = ours.get("clip", "?")
    refname = ref.get("clip", "?")
    print(f"\n== {clip} ({ours.get('source', '?')}) vs {refname} "
          f"(mca sobre el rig) ==")
    print(f"   duracion {float(ours.get('duration_s', 0.0)):.3f} s vs "
          f"{float(ref.get('duration_s', 0.0)):.3f} s | {SAMPLES} muestras | "
          f"marcas: hesitate {result['hesitate']:.2f}, impacto {result['impact']:.2f}")
    if ours.get("technique"):
        print(f"   tecnica {ours['technique']} ({ours.get('technique_animation', '?')})")
    print(f"   {'articulacion':<20} {'medio':>7} {'p95':>7} {'max':>7} | "
          f"{'Dhes':>7} {'Dimp':>7} | {'umbral':>6}  estado")
    for row in result["rows"]:
        metric: Metric = row["metric"]
        estado = "FALLO" if row["fail"] else ("aviso" if row["warn"] else "OK")
        print(f"   {metric.label:<20} {row['mean']:7.2f} {row['p95']:7.2f} "
              f"{row['max']:7.2f} | {row['hesitate']:+7.2f} {row['impact']:+7.2f} | "
              f"{metric.threshold:6.2f}  {estado} ({metric.unit})")
    fails = result["failures"]
    warns = result["warnings"]
    if fails:
        print(f"   VEREDICTO: {len(fails)} fuera de umbral -> "
              + ", ".join(r["metric"].label for r in fails))
    else:
        print("   VEREDICTO: dentro de umbral en hombro, torso, rodilla y paso")
    if warns:
        print("   AVISOS (blandos): " + ", ".join(r["metric"].label for r in warns))
    print(f"   puntuacion de marcas (delta / umbral, menor = mas cerca): "
          f"{result['score']:.2f}")
    print(f"   puntuacion de curva (p95 / umbral, menor = mas cerca):   "
          f"{result['curve_score']:.2f}")


def find_ours(directory: Path) -> list[Path]:
    return sorted(directory.glob("ours_*.json"))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dir", type=Path, default=DEFAULT_DIR,
                    help="carpeta de los volcados (por defecto re/kenshi/reference)")
    ap.add_argument("--strict", action="store_true",
                    help="sale 1 si algun delta duro esta fuera de umbral")
    args = ap.parse_args(argv)

    directory: Path = args.dir
    print(f"== compare_clips ==  {directory}")
    files = find_ours(directory)
    if not files:
        print("  [--] no hay volcados propios (ours_*.json): no disponible.")
        print("       Se generan con:")
        print("         godot --headless --path game -s scripts/dump_our_clips.gd")
        return 0

    fails = 0
    compared = 0
    missing_ref = 0
    results = []
    try:
        for path in files:
            try:
                ours = load(path)
                check_dump(ours, path)
            except DumpError as exc:
                print(f"  [XX] {exc}")
                fails += 1
                continue
            refname = str(ours.get("reference", "")).strip()
            ref_path = directory / str(ours.get("reference_file")
                                       or f"mca_{refname}_rig.json")
            if not refname or not ref_path.exists():
                print(f"\n  [--] {path.name}: referencia no disponible "
                      f"({ref_path.name}). No se compara.")
                missing_ref += 1
                continue
            try:
                ref = load(ref_path)
                check_dump(ref, ref_path)
            except DumpError as exc:
                print(f"  [XX] {exc}")
                fails += 1
                continue
            result = compare_pair(ours, ref)
            print_pair(ours, ref, result)
            result["clip"] = ours.get("clip", path.stem)
            result["reference"] = refname
            results.append(result)
            compared += 1
    except OSError as exc:  # pragma: no cover - defensivo
        print(f"  [XX] {exc}")
        return 2

    print("\n== resumen ==")
    if compared == 0:
        if missing_ref:
            print(f"  referencia no disponible para {missing_ref} clip(s): "
                  "nada que comparar.")
        if fails:
            print(f"  {fails} volcado(s) con problemas de forma")
            return 2
        return 0
    print("  clip      referencia        marcas  curva  fallos")
    for result in sorted(results, key=lambda r: r["score"]):
        n_fail = len(result["failures"])
        print(f"  {result['clip']:<9} {result['reference']:<16} "
              f"{result['score']:6.2f} {result['curve_score']:6.2f}  "
              f"{'OK' if n_fail == 0 else f'{n_fail} fallo(s)'}")
    by_ref: dict[str, list[dict]] = {}
    for result in results:
        by_ref.setdefault(result["reference"], []).append(result)
    for refname, group in by_ref.items():
        if len(group) < 2:
            continue
        best_marks = min(group, key=lambda r: r["score"])
        best_curve = min(group, key=lambda r: r["curve_score"])
        print(f"  mas cerca de {refname} en las marcas: {best_marks['clip']} "
              f"({best_marks['score']:.2f}); en la curva: {best_curve['clip']} "
              f"({best_curve['curve_score']:.2f})")
    hard_fail_total = sum(len(r["failures"]) for r in results)
    print(f"  deltas duros fuera de umbral: {hard_fail_total}")
    if fails:
        print(f"  {fails} volcado(s) con problemas de forma")
        return 2
    if args.strict and hard_fail_total:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
