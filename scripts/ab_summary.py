#!/usr/bin/env python3
"""ab_summary.py - resumen del test A/B ciego (game/data/ab_results.csv).

El CSV lo escribe `game/scripts/ab_test.gd` (re game -Play -AB). Cada fila es un
intento: `winner` vale `measured`, `uniform` o vacio (empate). Las filas con
`same_timing=1` son pares IDENTICOS (el retime medido ya es uniforme): sus
empates no dicen nada del feel y se excluyen del test.

Uso:
    python scripts/ab_summary.py [ruta.csv] [--strict]

`--strict` sale con 1 si `measured` no gana de forma significativa (p < 0.05),
util para cerrar M0 en CI cuando haya votos.
"""
from __future__ import annotations

import csv
import math
import sys
from collections import Counter
from pathlib import Path


def binom_two_sided(k: int, n: int, p: float = 0.5) -> float:
    """p-valor exacto bilateral: suma de resultados tan o menos probables."""
    if n <= 0:
        return 1.0
    probs = [math.comb(n, i) * p ** i * (1 - p) ** (n - i) for i in range(n + 1)]
    observed = probs[k]
    return min(1.0, sum(pr for pr in probs if pr <= observed + 1e-12))


def selftest() -> int:
    cases = [
        ((0, 0), 1.0),
        ((2, 3), 1.0),
        ((5, 5), 0.0625),
        ((6, 6), 0.03125),
        ((10, 10), 0.001953125),
        ((0, 10), 0.001953125),
        ((5, 10), 1.0),
    ]
    failures = 0
    print("== selftest ab_summary ==")
    for (k, n), want in cases:
        got = binom_two_sided(k, n)
        ok = abs(got - want) < 1e-9
        print(f"  [{'OK' if ok else 'XX'}] p({k}/{n}) = {got:.6f} (esperado {want:.6f})")
        failures += 0 if ok else 1
    return 0 if failures == 0 else 1


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    strict = "--strict" in sys.argv[1:]
    if "--selftest" in sys.argv[1:]:
        return selftest()
    root = Path(__file__).resolve().parent.parent
    path = Path(args[0]) if args else root / "game" / "data" / "ab_results.csv"
    if not path.exists():
        print(f"no existe {path}; corre primero: re game -Play -AB", file=sys.stderr)
        return 2

    rows = []
    with path.open(encoding="utf-8", newline="") as fh:
        reader = csv.DictReader(fh)
        has_same = "same_timing" in (reader.fieldnames or [])
        for row in reader:
            rows.append(row)
    if not rows:
        print("el CSV esta vacio", file=sys.stderr)
        return 2

    valid = [r for r in rows if not (has_same and r.get("same_timing") == "1")]
    excluded = len(rows) - len(valid)
    counts = Counter(r.get("winner", "") for r in valid)
    measured = counts.get("measured", 0)
    uniform = counts.get("uniform", 0)
    ties = counts.get("", 0)

    print("== resumen A/B ciego ==")
    print(f"archivo: {path}")
    print(f"intentos: {len(rows)}  (validos: {len(valid)}, identicos excluidos: {excluded})")
    print(f"  measured: {measured}   uniform: {uniform}   empates: {ties}")

    decided = measured + uniform
    if decided:
        p = binom_two_sided(measured, decided)
        print(f"  decididos: {decided}  measured = {measured}/{decided} = "
              f"{100.0 * measured / decided:.1f}%")
        print(f"  p binomial bilateral (H0: 50/50): {p:.4f}")
        if p < 0.05:
            verdict = "measured gana" if measured > uniform else "uniform gana"
        else:
            verdict = "sin evidencia suficiente"
        print(f"  veredicto: {verdict}")
    else:
        p = 1.0
        verdict = "sin votos decididos"
        print("  veredicto: sin votos decididos (todo empates o identicos)")

    by_tech: dict[str, Counter] = {}
    for r in valid:
        by_tech.setdefault(r.get("tech", "?"), Counter())[r.get("winner", "")] += 1
    if len(by_tech) > 1:
        print("\npor tecnica (validos):")
        for tech, c in sorted(by_tech.items()):
            print(f"  {tech:28s} measured={c.get('measured', 0)} "
                  f"uniform={c.get('uniform', 0)} empates={c.get('', 0)}")

    if strict:
        return 0 if (p < 0.05 and measured > uniform) else 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
