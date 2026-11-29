"""Exporta y valida game/data/dialogue_enums.json (enums de diálogo, carril AX).

Los nombres salen del esquema del motor (headers de KenshiLib, build 1.0.68, en
`REA_TOOLS`), no del volcado: el FCS guarda estos campos como enteros crudos.
El detalle y la evidencia de que ese orden es el de este build están en
`docs/m3-dialogo-ghidra.md`.

    python scripts\\export_dialogue_enums.py            # regenera el JSON
    python scripts\\export_dialogue_enums.py --check    # valida contra dialogue.json

`--check` comprueba que cada valor que usa `dialogue.json` tiene nombre, que
nadie se sale del enum y que el JSON del repo sigue igual a lo que dan los
headers. No toca `dialogue.json`.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOLS = os.environ.get("REA_TOOLS", os.path.expanduser(r"~\rea-tools"))
INCLUDE = os.path.join(TOOLS, "RE_Kenshi-src", "KenshiLib", "Include", "kenshi")
ENUMS_H = os.path.join(INCLUDE, "Enums.h")
DIALOGUE_H = os.path.join(INCLUDE, "Dialogue.h")
OUT = os.path.join(ROOT, "game", "data", "dialogue_enums.json")
DIALOGUE_JSON = os.path.join(ROOT, "game", "data", "dialogue.json")

# El extractor de los headers deja un prefijo de relleno donde no recuperó el
# nombre original; el identificador de detrás sí es el bueno.
FIX_NAMES = {"NULL_NULL_____DC_TARGET_SQUAD_SIZE": "DC_TARGET_SQUAD_SIZE"}


def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def parse_enum(text, name):
    """Devuelve {valor: identificador} de un `enum name { ... };`."""
    m = re.search(r"enum\s+" + name + r"\s*\{(.*?)\}\s*;", text, re.S)
    if not m:
        raise SystemExit("enum no encontrado en los headers: " + name)
    out = {}
    nxt = 0
    for raw in m.group(1).split("\n"):
        line = raw.split("//")[0].strip().rstrip(",").strip()
        if not line:
            continue
        if "=" in line:
            ident, val = line.split("=", 1)
            nxt = int(val.strip(), 0)
            ident = ident.strip()
        else:
            ident = line
        out[nxt] = FIX_NAMES.get(ident, ident)
        nxt += 1
    return {str(k): out[k] for k in sorted(out)}


def build():
    enums_h = read(ENUMS_H)
    dialogue_h = read(DIALOGUE_H)
    talker = parse_enum(dialogue_h, "TalkerEnum")
    return {
        "condition": parse_enum(enums_h, "DialogConditionEnum"),
        "action": parse_enum(dialogue_h, "DialogActionEnum"),
        "who": dict(talker),
        "speaker": dict(talker),
        "target_is_type": parse_enum(enums_h, "CharacterTypeEnum"),
        "compare_by": parse_enum(enums_h, "ComparisonEnum"),
    }


def used_values():
    """Todo entero de enum que aparece en dialogue.json, por tipo."""
    with open(DIALOGUE_JSON, encoding="utf-8") as f:
        data = json.load(f)
    used = set()
    for action in data["actions"]:
        cond = action.get("condition") or {}
        eff = action.get("action") or {}
        if "name" in cond:
            used.add(("condition", cond["name"]))
            if cond.get("who") is not None:
                used.add(("who", cond["who"]))
            if cond.get("compare_by") is not None:
                used.add(("compare_by", cond["compare_by"]))
        if "name" in eff:
            used.add(("action", eff["name"]))
    for coll in ("dialogues", "lines", "word_swaps"):
        for rec in data[coll]:
            if rec.get("speaker") is not None:
                used.add(("speaker", rec["speaker"]))
            if rec.get("target_is_type") is not None:
                used.add(("target_is_type", rec["target_is_type"]))
    return used


def main(argv):
    enums = build()
    if "--check" in argv:
        errors = []
        used = used_values()
        for kind, value in sorted(used):
            if str(value) not in enums[kind]:
                errors.append("%s=%s sin nombre" % (kind, value))
        if os.path.exists(OUT):
            with open(OUT, encoding="utf-8") as f:
                stored = json.load(f)
            if stored != enums:
                errors.append("dialogue_enums.json no coincide con los headers")
        else:
            errors.append("falta game/data/dialogue_enums.json")
        if errors:
            for e in errors:
                print("  " + e)
            print("== ENUMS DIALOGO MAL ==")
            return 1
        print("  %d valores usados, todos con nombre" % len(used))
        print("== ENUMS DIALOGO OK ==")
        return 0

    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(enums, f, ensure_ascii=False, indent=1)
        f.write("\n")
    for kind, table in enums.items():
        print("  %-14s %2d valores  %s..%s"
              % (kind, len(table), min(table, key=int), max(table, key=int)))
    print("escrito " + os.path.relpath(OUT, ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
