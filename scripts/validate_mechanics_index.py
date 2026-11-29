#!/usr/bin/env python3
"""validate_mechanics_index.py - valida game/data/mechanics_index.json.

Comprueba, sin dependencias externas:

    * claves de primer nivel obligatorias y del tipo correcto
    * que cada mecanica tenga las 8 claves y solo esas
    * estados y familias validos (los declara el propio JSON y los fija ESTADOS)
    * ids unicos, en snake_case ASCII
    * registros entero >= 0
    * coste/impacto dentro de los valores permitidos
    * depende_de: lista de ids existentes, sin auto-dependencia y sin ciclos

Imprime un resumen por familia y sale con codigo != 0 si algo falla.

Uso:
    python scripts/validate_mechanics_index.py [ruta_al_json]
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ESTADOS = ("implementado", "dato_listo", "necesita_re", "no_extraido")
COSTES = ("S", "M", "L", "XL")
IMPACTOS = ("alto", "medio", "bajo")
CAMPOS = ("id", "familia", "fuente", "registros", "estado", "depende_de", "coste", "impacto")
ID_RE = re.compile(r"^[a-z][a-z0-9_]*$")

TOP_REQUIRED = ("version", "fecha", "fuente", "estados", "familias", "mecanicas")

DEFAULT = Path(__file__).resolve().parent.parent / "game" / "data" / "mechanics_index.json"


class Checker:
    def __init__(self) -> None:
        self.errors: list[str] = []

    def fail(self, where: str, msg: str) -> None:
        self.errors.append(f"{where}: {msg}")

    # -- top level ---------------------------------------------------------
    def check_top(self, data: object) -> dict:
        if not isinstance(data, dict):
            self.fail("raiz", "el JSON debe ser un objeto")
            return {}
        for key in TOP_REQUIRED:
            if key not in data:
                self.fail("raiz", f"falta la clave obligatoria '{key}'")
        version = data.get("version")
        if not isinstance(version, int) or isinstance(version, bool) or version < 1:
            self.fail("raiz.version", "debe ser un entero >= 1")
        for key in ("fecha", "fuente"):
            if not isinstance(data.get(key), str) or not data.get(key, "").strip():
                self.fail(f"raiz.{key}", "debe ser una cadena no vacia")
        if not isinstance(data.get("estados"), list):
            self.fail("raiz.estados", "debe ser una lista")
        elif set(data["estados"]) != set(ESTADOS):
            self.fail("raiz.estados", f"debe declarar exactamente {list(ESTADOS)}")
        familias = data.get("familias")
        if not isinstance(familias, list) or not familias:
            self.fail("raiz.familias", "debe ser una lista no vacia")
            familias = []
        else:
            dups = {f for f in familias if familias.count(f) > 1}
            if dups:
                self.fail("raiz.familias", f"familias repetidas: {sorted(dups)}")
            bad = [f for f in familias if not isinstance(f, str) or not ID_RE.match(f)]
            if bad:
                self.fail("raiz.familias", f"nombres no validos: {bad}")
        if not isinstance(data.get("mecanicas"), list) or not data.get("mecanicas"):
            self.fail("raiz.mecanicas", "debe ser una lista no vacia")
        return data

    # -- mecanicas ---------------------------------------------------------
    def check_mechanic(self, idx: int, m: object, familias: list[str]) -> str | None:
        where = f"mecanicas[{idx}]"
        if not isinstance(m, dict):
            self.fail(where, "debe ser un objeto")
            return None

        mid = m.get("id")
        if isinstance(mid, str) and mid:
            where = f"mecanicas[{idx}] '{mid}'"

        missing = [k for k in CAMPOS if k not in m]
        extra = [k for k in m if k not in CAMPOS]
        if missing:
            self.fail(where, f"faltan campos: {missing}")
        if extra:
            self.fail(where, f"campos no declarados en el contrato: {extra}")

        if not isinstance(mid, str) or not ID_RE.match(mid or ""):
            self.fail(where, "id debe ser snake_case ASCII (a-z, 0-9, _)")

        fam = m.get("familia")
        if fam not in familias:
            self.fail(where, f"familia '{fam}' no declarada en raiz.familias")

        fuente = m.get("fuente")
        if not isinstance(fuente, str) or len(fuente.strip()) < 8:
            self.fail(where, "fuente debe ser una cadena descriptiva (>= 8 chars)")

        reg = m.get("registros")
        if isinstance(reg, bool) or not isinstance(reg, int):
            self.fail(where, f"registros debe ser un entero, es {type(reg).__name__}")
        elif reg < 0:
            self.fail(where, f"registros no puede ser negativo ({reg})")

        if m.get("estado") not in ESTADOS:
            self.fail(where, f"estado '{m.get('estado')}' no valido (usa {list(ESTADOS)})")
        if m.get("coste") not in COSTES:
            self.fail(where, f"coste '{m.get('coste')}' no valido (usa {list(COSTES)})")
        if m.get("impacto") not in IMPACTOS:
            self.fail(where, f"impacto '{m.get('impacto')}' no valido (usa {list(IMPACTOS)})")

        deps = m.get("depende_de")
        if not isinstance(deps, list):
            self.fail(where, "depende_de debe ser una lista (puede estar vacia)")
        else:
            for d in deps:
                if not isinstance(d, str):
                    self.fail(where, f"depende_de contiene un valor no textual: {d!r}")
                elif d == mid:
                    self.fail(where, "se declara dependiente de si misma")
        return mid if isinstance(mid, str) else None

    def check_graph(self, ids: list[str], deps: dict[str, list[str]]) -> None:
        known = set(ids)
        for mid, ds in deps.items():
            for d in ds:
                if d not in known:
                    self.fail(f"mecanicas '{mid}'", f"depende_de '{d}' no existe")

        # ciclos (DFS con marcas gris/negro)
        WHITE, GREY, BLACK = 0, 1, 2
        color = {i: WHITE for i in ids}

        def visit(node: str, path: list[str]) -> None:
            color[node] = GREY
            for nxt in deps.get(node, []):
                if nxt not in color:
                    continue
                if color[nxt] == GREY:
                    ciclo = " -> ".join(path + [node, nxt])
                    self.fail("depende_de", f"ciclo detectado: {ciclo}")
                elif color[nxt] == WHITE:
                    visit(nxt, path + [node])
            color[node] = BLACK

        for mid in ids:
            if color[mid] == WHITE:
                visit(mid, [])


def summarise(mecanicas: list[dict], familias: list[str]) -> None:
    print()
    print(f"{'familia':16s} {'total':>5}  {'implementado':>12} {'dato_listo':>10} "
          f"{'necesita_re':>11} {'no_extraido':>11}  {'alto':>4}")
    print("-" * 78)
    for fam in familias:
        sub = [m for m in mecanicas if m.get("familia") == fam]
        if not sub:
            print(f"{fam:16s} {0:5d}  (sin mecanicas)")
            continue
        c = {e: sum(1 for m in sub if m.get("estado") == e) for e in ESTADOS}
        alto = sum(1 for m in sub if m.get("impacto") == "alto")
        print(f"{fam:16s} {len(sub):5d}  {c['implementado']:12d} {c['dato_listo']:10d} "
              f"{c['necesita_re']:11d} {c['no_extraido']:11d}  {alto:4d}")

    total = len(mecanicas)
    c = {e: sum(1 for m in mecanicas if m.get("estado") == e) for e in ESTADOS}
    print("-" * 78)
    print(f"{'TOTAL':16s} {total:5d}  {c['implementado']:12d} {c['dato_listo']:10d} "
          f"{c['necesita_re']:11d} {c['no_extraido']:11d}")
    print()
    print("  implementado = lo usa game/ hoy | dato_listo = extraido, falta codigo")
    print("  necesita_re  = falta formula o enum del binario | no_extraido = sin registros")
    print()
    print("orden bruto por impacto/coste; el orden razonado esta en")
    print("docs/mecanicas-catalogo.md, seccion 9:")
    rank = {"S": 0, "M": 1, "L": 2, "XL": 3}
    imp = {"alto": 0, "medio": 1, "bajo": 2}
    pend = [m for m in mecanicas if m.get("estado") != "implementado"
            and isinstance(m.get("coste"), str) and isinstance(m.get("impacto"), str)]
    for m in sorted(pend, key=lambda x: (imp[x["impacto"]], rank[x["coste"]]))[:10]:
        print(f"  {m['impacto']:5s}/{m['coste']:2s}  {m['id']:24s} {m['estado']:13s} {m['familia']}")


def main() -> int:
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT
    if not path.is_file():
        print(f"ERROR: no existe {path}", file=sys.stderr)
        return 2
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: JSON invalido en {path}: {exc}", file=sys.stderr)
        return 2

    ck = Checker()
    data = ck.check_top(data)
    familias = data.get("familias") if isinstance(data.get("familias"), list) else []
    mecanicas = data.get("mecanicas") if isinstance(data.get("mecanicas"), list) else []

    ids: list[str] = []
    deps: dict[str, list[str]] = {}
    for i, m in enumerate(mecanicas):
        mid = ck.check_mechanic(i, m, familias)
        if mid is None:
            continue
        if mid in ids:
            ck.fail(f"mecanicas[{i}]", f"id duplicado: '{mid}'")
            continue
        ids.append(mid)
        ds = m.get("depende_de")
        deps[mid] = [d for d in ds if isinstance(d, str)] if isinstance(ds, list) else []

    ck.check_graph(ids, deps)

    print(f"archivo: {path}")
    print(f"mecanicas: {len(ids)}   familias: {len(familias)}")
    summarise([m for m in mecanicas if isinstance(m, dict)], familias)

    if ck.errors:
        print(f"\n== FALLOS: {len(ck.errors)} ==")
        for e in ck.errors:
            print("  - " + e)
        return 1
    print("== OK == mecanicas_index.json valido")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
