#!/usr/bin/env python3
"""kenshi_symbols.py - construye RVA -> nombre desde los headers de KenshiLib.

KenshiLib anota cada funcion con `// public RVA = 0x...`. Este script:
  1. extrae (clase, funcion, rva) de Include/kenshi/*.h
  2. lee RE_Kenshi/RVAs/Steam_1.0.65.br (array uint32 little-endian)
  3. mide el solape entre ambas fuentes
  4. escribe symbols.csv (rva_hex, clase, funcion, en_br)

Uso:
    python scripts/kenshi_symbols.py <KenshiLib/Include/kenshi> <Steam_1.0.65.br> <salida.csv>
"""
from __future__ import annotations

import csv
import re
import struct
import sys
from pathlib import Path

RVA_RE = re.compile(r"//\s*(?:public|protected|private)?\s*RVA\s*=\s*(0x[0-9A-Fa-f]+)")
NAME_RE = re.compile(r"([A-Za-z_~][\w:~]*)\s*\(")


def parse_headers(root: Path) -> list[tuple[int, str, str]]:
    out: list[tuple[int, str, str]] = []
    for path in sorted(root.rglob("*.h")):
        cls = path.stem
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            m = RVA_RE.search(line)
            if not m:
                continue
            rva = int(m.group(1), 16)
            decl = line[:m.start()]
            names = NAME_RE.findall(decl)
            func = names[-1] if names else "?"
            out.append((rva, cls, func))
    return out


def read_br(path: Path) -> list[int]:
    data = path.read_bytes()
    n = len(data) // 4
    return list(struct.unpack_from(f"<{n}I", data, 0))


def main() -> int:
    if len(sys.argv) < 4:
        print(__doc__)
        return 2
    headers, br_path, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])

    syms = parse_headers(headers)
    rvas = read_br(br_path)
    br_set = set(rvas)

    matched = sum(1 for rva, _, _ in syms if rva in br_set)
    print(f"simbolos en headers: {len(syms)}")
    print(f"valores en .br     : {len(rvas)}")
    print(f"coinciden          : {matched} ({matched / max(len(syms), 1) * 100:.1f}%)")

    # un nombre por RVA (el primero gana)
    best: dict[int, tuple[str, str]] = {}
    for rva, cls, func in syms:
        best.setdefault(rva, (cls, func))

    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["rva_hex", "rva_dec", "class", "function", "in_br"])
        for rva in sorted(best):
            cls, func = best[rva]
            w.writerow([f"0x{rva:X}", rva, cls, func, int(rva in br_set)])
    print(f"-> {out}")

    if syms:
        sample = [f"{c}::{f}=0x{r:X}" for r, c, f in syms[:5]]
        print("ejemplos:", ", ".join(sample))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
