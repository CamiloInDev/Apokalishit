#!/usr/bin/env python3
"""ab_summary.py - resumen del test A/B ciego (game/data/ab_results.csv).

El CSV lo escribe `game/scripts/ab_test.gd` (re game -Play -AB). Cada fila es un
intento: `winner` vale `measured`, `uniform` o vacio (empate). Las filas con
`same_timing=1` son pares IDENTICOS (el retime medido ya es uniforme): sus
empates no dicen nada del feel y se excluyen del test.

AUDITORIA DE POSICION: el voto se lee por POSICION, nunca por etiqueta. El CSV
trae `chose_pos` (`primero`/`segundo` o vacio) ademas de la columna historica
`chose_side` (mismo valor). Si `chose_pos` no existe (CSV antiguo) se usa
`chose_side`. `choice`/`present_first` solo sirven para auditar esa coherencia:
la etiqueta A/B es interna y se sortea por par, asi que NO debe usarse para
contar votos.

Si el CSV trae la columna `clip` (`sagital`/`lateral`) se reporta, ademas del
total, un desglose **por clip**: cada plano de golpe es una muestra distinta y
mezclarlos en un solo p-valor puede ocultar que uno gane y el otro no.

Uso:
    python scripts/ab_summary.py [ruta.csv] [--strict]

`--strict` sale con 1 si `measured` no gana de forma significativa (p < 0.05),
util para cerrar M0 en CI cuando haya votos. Evalua el TOTAL; con dos clips
mira el desglose por clip antes de decidir.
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


def stats_of(rows: list[dict]) -> dict:
    """Cuenta measured/uniform/empates, sesgo de posicion y p-valor de un grupo."""
    counts = Counter(r.get("winner", "") for r in rows)
    measured = counts.get("measured", 0)
    uniform = counts.get("uniform", 0)
    ties = counts.get("", 0)
    # La posicion manda: `chose_pos` si existe (CSV nuevo), `chose_side` si no.
    sides = Counter((r.get("chose_pos") or r.get("chose_side") or "") for r in rows)
    first = sides.get("primero", 0)
    second = sides.get("segundo", 0)
    decided = measured + uniform
    bias = (max(first, second) / decided) if decided else 0.0
    if decided:
        p = binom_two_sided(measured, decided)
        if bias >= 0.8:
            verdict = "sesgo de posicion: no concluyente"
        elif p < 0.05:
            verdict = "measured gana" if measured > uniform else "uniform gana"
        else:
            verdict = "sin evidencia suficiente"
    else:
        p = 1.0
        verdict = "sin votos decididos"
    return {
        "valid": len(rows),
        "measured": measured,
        "uniform": uniform,
        "ties": ties,
        "decided": decided,
        "first": first,
        "second": second,
        "bias": bias,
        "p": p,
        "verdict": verdict,
    }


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
        fields = set(reader.fieldnames or [])
        has_same = "same_timing" in fields
        has_perceived = "same_perceived" in fields
        has_clip = "clip" in fields
        for row in reader:
            rows.append(row)
    if not rows:
        print("el CSV esta vacio", file=sys.stderr)
        return 2

    def excluded(row: dict) -> bool:
        if has_same and row.get("same_timing") == "1":
            return True
        if has_perceived and row.get("same_perceived") == "1":
            return True
        return False

    valid = [r for r in rows if not excluded(r)]
    excluded_n = len(rows) - len(valid)
    same_perceived = sum(1 for r in rows if r.get("same_perceived") == "1")
    total = stats_of(valid)

    print("== resumen A/B ciego ==")
    print(f"archivo: {path}")
    print(f"intentos: {len(rows)}  (validos: {len(valid)}, excluidos: {excluded_n}, "
          f"percibidos iguales: {same_perceived})")
    print(f"  measured: {total['measured']}   uniform: {total['uniform']}   "
          f"empates: {total['ties']}")
    if total["first"] + total["second"]:
        print(f"  eligio primero/segundo: {total['first']}/{total['second']}"
              + ("  <-- SESGO DE POSICION" if total["bias"] >= 0.8 else ""))

    if total["decided"]:
        print(f"  decididos: {total['decided']}  measured = {total['measured']}/"
              f"{total['decided']} = {100.0 * total['measured'] / total['decided']:.1f}%")
        print(f"  p binomial bilateral (H0: 50/50): {total['p']:.4f}")
        print(f"  veredicto: {total['verdict']}")
    else:
        print("  veredicto: sin votos decididos (todo empates o iguales)")

    # Desglose por clip: cada plano de golpe tiene su propia muestra. Mezclar
    # sagital y lateral en el p-valor total puede ocultar que uno gana y el otro
    # no; por eso el protocolo pide decidir por la fila del clip que se vota.
    groups: dict[str, list[dict]] = {}
    if has_clip:
        for r in valid:
            key = (r.get("clip") or "(sin clip)").strip() or "(sin clip)"
            groups.setdefault(key, []).append(r)
        print("\npor clip (validos; un p-valor por clip):")
        order = ["sagital", "lateral"]
        order += sorted(k for k in groups if k not in order)
        for clip in order:
            if clip not in groups:
                continue
            g = stats_of(groups[clip])
            bias = "  SESGO %d/%d" % (g["first"], g["second"]) if g["bias"] >= 0.8 else ""
            print(f"  {clip:11s} n={g['valid']:2d}  measured={g['measured']}  "
                  f"uniform={g['uniform']}  empates={g['ties']}  "
                  f"p={g['p']:.4f}  {g['verdict']}{bias}")
        if len(groups) > 1:
            print("  OJO: el total de arriba mezcla clips; no lo uses como un solo")
            print("  p-valor. Decide por la fila del clip que se estaba votando.")
        else:
            print("  un solo clip en el CSV: el total y esta fila coinciden")

    by_tech: dict[str, Counter] = {}
    for r in valid:
        by_tech.setdefault(r.get("tech", "?"), Counter())[r.get("winner", "")] += 1
    if len(by_tech) > 1:
        print("\npor tecnica (validos):")
        for tech, c in sorted(by_tech.items()):
            print(f"  {tech:28s} measured={c.get('measured', 0)} "
                  f"uniform={c.get('uniform', 0)} empates={c.get('', 0)}")

    if strict:
        if len(groups) > 1:
            print("\n(--strict evalua el TOTAL; con dos clips usa el desglose por clip)")
        return 0 if (total["p"] < 0.05 and total["measured"] > total["uniform"]
                     and total["bias"] < 0.8) else 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
