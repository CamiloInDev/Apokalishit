#!/usr/bin/env python3
"""fcs_schema.py - convierte fcs.def (esquema de datos de Kenshi) en JSON.

fcs.def es el esquema oficial que usa el FCS: bloques [TIPO] con campos
`nombre: TIPO (forma) "descripcion"`.

Uso:
    python scripts/fcs_schema.py "C:\\...\\Kenshi" [salida]

Genera:
    <salida>/fcs_schema.json   -> {tipo: {campo: {type, shape, desc}}}
    <salida>/fcs_combate.md    -> campos de combate/animacion en texto
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

FIELD_RE = re.compile(r'^(?P<name>[^:\s][^:]*?):\s+(?P<rest>\S.*)$')
TAIL_RE = re.compile(r'^(?P<rest>.*?)\s*"(?P<desc>[^"]*)"\s*$')
TYPE_RE = re.compile(
    r'^(?P<type>"[^"]*"|[A-Za-z_][A-Za-z0-9_.]*)'
    r'(?:\s+\((?P<shape>[^)]*)\))?'
    r'(?:\s+(?P<default>.+))?$'
)
SECTION_RE = re.compile(r"^\[(?P<types>[A-Z0-9_,\s]+)\]\s*$")

COMBAT_TYPES = [
    "COMBAT_TECHNIQUE", "ANIMATION", "ANIMATION_EVENT", "ANIMATION_FILE",
    "WEAPON", "WEAPON_MANUFACTURER", "MATERIAL_SPECS_WEAPON", "STATS",
    "LOCATIONAL_DAMAGE", "CONSTANTS", "CHARACTER", "RACE", "ATTACHMENT",
]


def parse(path: Path) -> dict[str, dict]:
    text = path.read_bytes().decode("cp1252", "replace")
    schema: dict[str, dict] = {}
    current: list[str] = []
    last: tuple[str, str] | None = None

    for raw in text.splitlines():
        line = raw.rstrip()
        if not line.strip():
            continue
        m = SECTION_RE.match(line)
        if m:
            current = [t.strip() for t in m.group("types").split(",")]
            for t in current:
                schema.setdefault(t, {})
            last = None
            continue
        if not current:
            continue
        fm = FIELD_RE.match(line)
        if fm:
            rest = fm.group("rest")
            desc = ""
            tm = TAIL_RE.match(rest)
            if tm:
                rest, desc = tm.group("rest"), tm.group("desc")
            entry = {"type": "", "shape": "", "default": "", "desc": desc.strip()}
            pm = TYPE_RE.match(rest)
            if pm:
                entry["type"] = pm.group("type")
                entry["shape"] = (pm.group("shape") or "").strip()
                entry["default"] = (pm.group("default") or "").strip()
            else:
                entry["type"] = rest.strip()
            if entry["type"] in ("True", "False"):
                entry["default"], entry["type"] = entry["type"], "bool"
            elif entry["type"].startswith('"'):
                entry["default"], entry["type"] = entry["type"].strip('"'), ""
            for t in current:
                schema[t][fm.group("name").strip()] = dict(entry)
            last = (current[0], fm.group("name").strip())
        elif last and line.startswith(" "):
            # continuacion de una descripcion multilinea
            t, f = last
            schema[t][f]["desc"] = (schema[t][f]["desc"] + " " + line.strip()).strip()

    return schema


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    game = Path(sys.argv[1])
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("dumps")
    out.mkdir(parents=True, exist_ok=True)

    schema = parse(game / "fcs.def")
    (out / "fcs_schema.json").write_text(
        json.dumps(schema, indent=1, ensure_ascii=False), encoding="utf-8"
    )

    total_fields = sum(len(v) for v in schema.values())
    print(f"tipos: {len(schema)}   campos: {total_fields}")
    print(f"-> {out / 'fcs_schema.json'}")

    lines = ["# Kenshi — esquema de combate y animación", ""]
    for t in COMBAT_TYPES:
        if t not in schema:
            continue
        lines.append(f"## {t}")
        lines.append("")
        lines.append("| campo | tipo | forma | valor por defecto | descripción |")
        lines.append("|---|---|---|---|---|")
        for name, f in schema[t].items():
            desc = f["desc"].replace("|", "\\|")
            lines.append(f"| {name} | {f['type']} | {f['shape']} | {f['default']} | {desc} |")
        lines.append("")
    (out / "fcs_combate.md").write_text("\n".join(lines), encoding="utf-8")
    print(f"-> {out / 'fcs_combate.md'}")

    print("\n=== tipos presentes ===")
    print(", ".join(sorted(schema)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
