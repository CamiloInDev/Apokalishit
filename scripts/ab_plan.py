#!/usr/bin/env python3
"""ab_plan.py - cuantos votos hacen falta para que el A/B decida.

El test A/B ciego compara `measured` vs `uniform`. Con pocos intentos, ni una
victoria perfecta es significativa: con 6 pares decididos hacen falta 6/6
(p=0.031); con 5/6 el p es 0.219 y no se puede concluir nada.

Este script imprime, para cada tamano de muestra, cuantas victorias de
`measured` hacen falta (test binomial exacto bilateral, alfa=0.05) y la
potencia si la preferencia real fuese 55/60/65/70 %.

Uso:
    python scripts/ab_plan.py            # tabla 6..30
    python scripts/ab_plan.py --n 18     # detalle para 18 pares
    python scripts/ab_plan.py --selftest
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ab_summary import binom_two_sided  # noqa: E402

ALPHA = 0.05


def min_wins(n: int) -> int:
    """Menor k (mayoria) tal que p bilateral < ALPHA para k victorias de n."""
    for k in range(n // 2 + 1, n + 1):
        if binom_two_sided(k, n) < ALPHA:
            return k
    return n + 1  # imposible con alfa=0.05


def power(n: int, p_true: float) -> float:
    """P(ganar al menos min_wins | preferencia real p_true)."""
    k0 = min_wins(n)
    return sum(math.comb(n, k) * p_true ** k * (1 - p_true) ** (n - k)
               for k in range(k0, n + 1))


def selftest() -> int:
    cases = {6: 6, 12: 10, 18: 14, 24: 18, 30: 21}
    failures = 0
    print("== selftest ab_plan ==")
    for n, want in cases.items():
        got = min_wins(n)
        ok = got == want
        print(f"  [{'OK' if ok else 'XX'}] n={n}: hacen falta {got} (esperado {want})")
        failures += 0 if ok else 1
    for n in (6, 18, 30):
        if power(n, 0.5) >= ALPHA:
            print(f"  [XX] alfa mal calibrado en n={n}: {power(n, 0.5):.3f}")
            failures += 1
    if power(18, 1.0) < 0.999:
        print("  [XX] con preferencia total la potencia debe ser 1")
        failures += 1
    print(f"  potencia n=18 con 70% real: {power(18, 0.7):.3f}")
    return 0 if failures == 0 else 1


def main() -> int:
    if "--selftest" in sys.argv[1:]:
        return selftest()
    n_arg = None
    args = sys.argv[1:]
    for i, a in enumerate(args):
        if a == "--n" and i + 1 < len(args):
            n_arg = int(args[i + 1])
        elif a.startswith("--n="):
            n_arg = int(a.split("=", 1)[1])
    if n_arg:
        k = min_wins(n_arg)
        print(f"n={n_arg}: hacen falta {k} victorias de measured ({100.0*k/n_arg:.0f} %)")
        for p in (0.5, 0.55, 0.6, 0.65, 0.7):
            print(f"  si la preferencia real es {int(p*100)} % -> potencia {power(n_arg, p):.3f}")
        return 0
    print("pares decididos | victorias necesarias | potencia 55% | 60% | 65% | 70%")
    print("----------------+----------------------+--------------+-----+-----+-----")
    for n in (6, 8, 10, 12, 15, 18, 21, 24, 30):
        k = min_wins(n)
        if k > n:
            print(f"{n:15d} | imposible            |")
            continue
        print(f"{n:15d} | {k:2d}/{n:<2d} ({100.0*k/n:3.0f} %)      | "
              f"{power(n,0.55):.3f}        | {power(n,0.6):.3f} | "
              f"{power(n,0.65):.3f} | {power(n,0.7):.3f}")
    print("\nRecomendacion: fija n ANTES de votar (p. ej. --rounds=3 -> 18 pares),")
    print("vota una sola vez y analiza. Repetir hasta que salga significativo es")
    print("p-hacking: si no sale, cambia el clip, no la muestra.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
