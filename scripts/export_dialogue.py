#!/usr/bin/env python3
"""export_dialogue.py - grafo de dialogo (M3, carril AI) -> game/data/dialogue.json.

Fuentes (copia local en `re/kenshi/dumps/`, fuera de git):

    records.jsonl                     todos los tipos de `gamedata.base`
    mods/rebirth/records.jsonl        mod rebirth
    mods/Newwworld/records.jsonl      mod Newwworld
    mods/Dialogue/records.jsonl       74 mods del taller con dialogo

De ahi se leen seis tipos. OJO: el volcado NO trae typecodes 32..36; la familia
de dialogo real es esta (verificada por la firma de campos, no por el nombre):

    18  DIALOGUE          2203 filas -> 1904 tras fusion
    19  DIALOGUE_LINE    23889 filas -> 22828 tras fusion
    31  DIALOG_ACTION    21225 filas -> 21179 tras fusion
    73  DIALOGUE_PACKAGE   385 filas ->  293 tras fusion
    84  WORD_SWAPS         317 filas ->  292 tras fusion
    110 WORLD_EVENT_STATE  155 filas ->  152 tras fusion (0 en base, solo mods)

Los `.mod` guardan solo los campos cambiados: la fusion es CAMPO A CAMPO por
`strid`, en el orden `gamedata.base -> rebirth -> Newwworld -> Dialogue`; una
celda vacia significa "sin cambio" (no cero) y gana el ultimo que define. Un
mismo `strid` repetido en varios ficheros es el MISMO registro (mod que lo
copia o lo retoca), por eso tras la fusion bajan los conteos.

REGLA LEGAL DEL REPO: **no se exporta ni un caracter del texto de Kenshi**. De
cada linea solo viajan `pages` (cuantas cajas de texto), `chars` (longitud) y un
hash corto para detectar duplicados. Los `name` de los registros tambien se
descartan cuando son frases (DIALOGUE); el `id` es el `strid`.

Las referencias del volcado son `strid|v0|v1|v2` (siempre 3 enteros):

    ref.lines        -> DIALOGUE_LINE       v0 = probabilidad cruda 0/50/66/100
    ref.conditions   -> DIALOG_ACTION       v0 = valor a comparar
    ref.effects      -> DIALOG_ACTION       v0..v2 = parametros del efecto
    ref.dialogs      -> DIALOGUE            v0 = parametro/prioridad
    ref.world state  -> WORLD_EVENT_STATE   v0 = 0/1
    resto            -> faccion, raza, personaje, item, paquete, campana, ...

El JSON va COMPACTO y sin valores por defecto: `speaker` ausente = no declarado,
`chances` ausente = 100/100, `target_is_type` ausente = 0, `conditions` ausente =
ninguna. Asi el grafo pesa la mitad y `dialogue.gd` rellena los defaults.

Sin dependencias: solo la libreria estandar.

Uso:

    python scripts/export_dialogue.py
    python scripts/export_dialogue.py --dumps otra/ruta --out otro.json
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
from collections import Counter, OrderedDict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DUMPS = ROOT / "re" / "kenshi" / "dumps"
OUT_PATH = ROOT / "game" / "data" / "dialogue.json"

# Orden de fusion: base primero, luego los mods.
MOD_ORDER = [
    ("rebirth.mod", "rebirth"),
    ("Newwworld.mod", "Newwworld"),
    ("Dialogue.mod", "Dialogue"),
]
BASE_SOURCE = "gamedata.base"

# typecode -> (clave de coleccion, fichero). Se comprueba la firma al leer.
TYPES = OrderedDict([
    (18, ("dialogues", "type_18.csv")),
    (19, ("lines", "type_19.csv")),
    (31, ("actions", "type_31.csv")),
    (73, ("packages", "type_73.csv")),
    (84, ("word_swaps", "type_84.csv")),
    (110, ("world_states", "type_110.csv")),
])

META_COLUMNS = ("name", "strid", "typecode")

# Clave del JSON -> (campo del FCS, resolver o None, es_lista)
REF_KEYS = OrderedDict([
    ("my_faction", ("ref.my faction", "faction", False)),
    ("target_faction", ("ref.target faction", "faction", False)),
    ("in_town_of", ("ref.in town of", "faction", False)),
    ("my_race", ("ref.my race", "race", False)),
    ("my_subrace", ("ref.my subrace", "race", False)),
    ("target_race", ("ref.target race", "race", False)),
    ("is_character", ("ref.is character", "character", False)),
    ("target_carrying_character", ("ref.target carrying character", "character", False)),
    ("give_item", ("ref.give item", "item", True)),
    ("target_has_item", ("ref.target has item", "item", True)),
    ("target_has_item_type", ("ref.target has item type", "item", True)),
    ("change_relations", ("ref.change relations", "faction", True)),
    ("has_package", ("ref.has package", "package", True)),
    ("change_ai", ("ref.change AI", "ai_package", True)),
    ("ai_contract", ("ref.AI contract", "ai_package", True)),
    ("delivery_ai_package", ("ref.delivery AI package", "ai_package", True)),
    ("set_ai_package", ("ref.set AI package", "ai_package", True)),
    ("interrupt", ("ref.interrupt", "dialogue", True)),
    ("locks", ("ref.locks", "dialogue", True)),
    ("unlocks", ("ref.unlocks", "dialogue", True)),
    ("unlock_but_keep_me", ("ref.unlock but keep me", "dialogue", True)),
    ("crowd_trigger", ("ref.crowd trigger", "dialogue", True)),
    ("trigger_campaign", ("ref.trigger campaign", None, True)),
    ("lock_campaign", ("ref.lock campaign", None, True)),
])


# --- Utilidades --------------------------------------------------------------
class Report:
    def __init__(self) -> None:
        self.warnings: list[str] = []
        self.unresolved: Counter = Counter()
        self.unresolved_examples: list[dict] = []

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)

    def miss(self, kind: str, source: str, field: str, strid: str) -> None:
        self.unresolved[kind] += 1
        if len(self.unresolved_examples) < 20:
            self.unresolved_examples.append(
                {"kind": kind, "from": source, "field": field, "strid": strid})


def read_csv(path: Path, expected_tc: int) -> list[dict]:
    with path.open(encoding="utf-8", errors="replace", newline="") as fh:
        rows = list(csv.DictReader(fh))
    if rows:
        seen = {row.get("typecode") for row in rows}
        if seen != {str(expected_tc)}:
            raise SystemExit(
                f"ERROR: {path} deberia ser typecode {expected_tc}, trae {sorted(seen)}")
    return rows


def source_files(filename: str, dumps_root: Path) -> list[tuple[str, Path]]:
    entries = [(BASE_SOURCE, dumps_root / filename)]
    for label, folder in MOD_ORDER:
        entries.append((label, dumps_root / "mods" / folder / filename))
    return entries


def merge_sources(filename: str, typecode: int, report: Report,
                  dumps_root: Path) -> tuple[OrderedDict, dict]:
    """Fusiona registros por `strid`, campo a campo (celda vacia = sin cambio)."""
    merged: OrderedDict = OrderedDict()
    records_by_source: Counter = Counter()
    overwrites = 0
    touched: set[str] = set()
    for source, path in source_files(filename, dumps_root):
        if not path.exists():
            if source == BASE_SOURCE:
                try:
                    shown = path.relative_to(ROOT)
                except ValueError:
                    shown = path.name
                report.warn(f"falta {shown} (se omite)")
            continue
        rows = read_csv(path, typecode)
        records_by_source[source] += len(rows)
        for row in rows:
            strid = (row.get("strid") or "").strip()
            if not strid:
                report.warn(f"{source}: fila sin strid ({row.get('name')!r})")
                continue
            rec = merged.setdefault(strid, {"sources": [], "fields": {}})
            if source not in rec["sources"]:
                rec["sources"].append(source)
            for column, raw in row.items():
                if column in META_COLUMNS:
                    continue
                value = (raw or "").strip()
                if value == "":
                    continue
                previous = rec["fields"].get(column)
                if previous is not None and previous != value:
                    overwrites += 1
                    touched.add(strid)
                rec["fields"][column] = value
    stats = {
        "records_by_source": dict(sorted(records_by_source.items())),
        "records_read": sum(records_by_source.values()),
        "after_merge": len(merged),
        "merged_from_several": sum(1 for r in merged.values() if len(r["sources"]) > 1),
        "overwrites": overwrites,
        "records_with_overwrite": len(touched),
    }
    return merged, stats


def parse_refs(raw: str) -> list[tuple[str, list[int | None]]]:
    """'a|1|2|3;b|4|5|6' -> [('a',[1,2,3]), ('b',[4,5,6])] (numeros tolerantes)."""
    out = []
    for chunk in (raw or "").split(";"):
        chunk = chunk.strip()
        if not chunk:
            continue
        parts = chunk.split("|")
        strid = parts[0].strip()
        if not strid:
            continue
        values: list[int | None] = []
        for piece in parts[1:]:
            try:
                values.append(int(float(piece.strip())))
            except ValueError:
                values.append(None)
        out.append((strid, values))
    return out


def as_bool(raw: str | None) -> bool:
    return (raw or "0") == "1"


def as_int(raw: str | None, default: int = 0) -> int:
    if raw is None or raw.strip() == "":
        return default
    try:
        return int(float(raw))
    except ValueError:
        return default


def as_float(raw: str | None, default: float = 0.0) -> float:
    if raw is None or raw.strip() == "":
        return default
    try:
        return round(float(raw), 3)
    except ValueError:
        return default


def as_opt_int(raw: str | None) -> int | None:
    if raw is None or raw.strip() == "":
        return None
    try:
        return int(float(raw))
    except ValueError:
        return None


def val(values: list[int | None], index: int, default: int = 0) -> int:
    if index < len(values) and values[index] is not None:
        return int(values[index])
    return default


def params_of(values: list[int | None]) -> list[int]:
    """Triple crudo; se recortan los ceros de la cola para no engordar el JSON."""
    out = [int(v) if v is not None else 0 for v in values]
    while out and out[-1] == 0:
        out.pop()
    return out


def load_json(path: Path) -> dict:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        return {}


def by_strid(entries, key: str = "strid") -> dict:
    out = {}
    for entry in entries:
        if isinstance(entry, dict) and entry.get(key):
            out[str(entry[key])] = entry
    return out


def short_hash(text: str) -> str:
    return hashlib.sha1(text.encode("utf-8", errors="replace")).hexdigest()[:12]


def put(entry: dict, key: str, value, default=None) -> None:
    """Escribe solo si aporta: nada de ceros, listas vacias ni null redundantes."""
    if value is None or value == default or value == [] or value == {}:
        return
    entry[key] = value


# --- Carga de fuentes --------------------------------------------------------
def load_resolvers() -> dict:
    factions = load_json(ROOT / "game" / "data" / "factions.json")
    races = load_json(ROOT / "game" / "data" / "race_stats.json")
    economy = load_json(ROOT / "game" / "data" / "economy.json")
    ai = load_json(ROOT / "game" / "data" / "ai_packages.json")
    return {
        "faction": by_strid(factions.get("factions", [])),
        "race": by_strid(races.get("races", [])),
        "character": by_strid(races.get("characters", [])),
        "item": by_strid(economy.get("items", [])),
        "ai_package": by_strid(ai.get("packages", [])),
    }


# --- Construccion -------------------------------------------------------------
def build_actions(merged: OrderedDict) -> list[dict]:
    out = []
    for strid, rec in merged.items():
        f = rec["fields"]
        has_cond = any(k in f for k in ("long.condition name", "long.compare by", "long.who"))
        has_act = "long.action name" in f
        kind = ("both" if has_cond and has_act else
                "condition" if has_cond else
                "action" if has_act else "empty")
        entry = {"id": strid, "kind": kind}
        put(entry, "removed", as_bool(f.get("bool.REMOVED")), False)
        put(entry, "tag", as_int(f.get("long.tag")), 0)
        if has_cond:
            cond = {}
            put(cond, "name", as_int(f.get("long.condition name"), -1))
            put(cond, "compare_by", as_int(f.get("long.compare by"), 0), 0)
            put(cond, "who", as_int(f.get("long.who"), 0), 0)
            put(cond, "var", (f.get("string.stringvar") or ""), "")
            entry["condition"] = cond
        if has_act:
            act = {}
            put(act, "name", as_int(f.get("long.action name"), 0), 0)
            put(act, "value", as_int(f.get("long.action value"), 0), 0)
            compare = (f.get("string.compare by") or "").strip()
            if compare and compare != "==":
                act["compare"] = compare
            entry["action"] = act
        out.append(entry)
    return out


def build_node_common(entry: dict, rec: dict, f: dict, ids: dict, resolvers: dict,
                      report: Report) -> None:
    put(entry, "removed", as_bool(f.get("bool.REMOVED")), False)
    put(entry, "speaker", as_opt_int(f.get("long.speaker")))
    put(entry, "target_is_type", as_int(f.get("long.target is type")), 0)
    chances = {}
    put(chances, "permanent", as_float(f.get("float.chance permanent"), 100.0), 100.0)
    put(chances, "temporary", as_float(f.get("float.chance temporary"), 100.0), 100.0)
    put(entry, "chances", chances)
    put(entry, "repetition_limit", as_int(f.get("long.repetition limit")), 0)
    put(entry, "score_bonus", as_int(f.get("long.score bonus")), 0)


def build_line(strid: str, rec: dict, resolvers: dict, ids: dict, report: Report) -> dict:
    f = rec["fields"]
    entry = {"id": strid}
    build_node_common(entry, rec, f, ids, resolvers, report)
    flags = {}
    put(flags, "owner", as_bool(f.get("bool.owner")), False)
    put(flags, "interjection", as_bool(f.get("bool.interjection")), False)
    put(entry, "flags", flags)
    put(entry, "conditions", condition_refs(strid, f, ids, report))
    put(entry, "effects", effect_refs(strid, f, ids, report))
    put(entry, "next", line_refs(strid, f.get("ref.lines"), ids, report))
    put(entry, "world_state", world_refs(strid, f.get("ref.world state"), ids, report))
    put(entry, "refs", resolve_refs(strid, f, resolvers, ids, report))
    put(entry, "text", text_meta(f))
    return entry


def build_dialogue(strid: str, rec: dict, resolvers: dict, ids: dict, report: Report) -> dict:
    f = rec["fields"]
    entry = {"id": strid}
    build_node_common(entry, rec, f, ids, resolvers, report)
    put(entry, "for_enemies", as_bool(f.get("bool.for enemies")), False)
    put(entry, "monologue", as_bool(f.get("bool.monologue")), False)
    put(entry, "locked", as_bool(f.get("bool.locked")), False)
    put(entry, "one_at_a_time", as_bool(f.get("bool.one at a time")), False)
    put(entry, "once_only", as_bool(f.get("bool.once only")), False)
    put(entry, "conditions", condition_refs(strid, f, ids, report))
    put(entry, "lines", line_refs(strid, f.get("ref.lines"), ids, report))
    put(entry, "world_state", world_refs(strid, f.get("ref.world state"), ids, report))
    put(entry, "refs", resolve_refs(strid, f, resolvers, ids, report))
    return entry


def build_word_swap(strid: str, rec: dict, resolvers: dict, ids: dict, report: Report) -> dict:
    f = rec["fields"]
    entry = {"id": strid}
    build_node_common(entry, rec, f, ids, resolvers, report)
    put(entry, "persistent_use", as_bool(f.get("bool.persistent use")), False)
    put(entry, "lines", line_refs(strid, f.get("ref.lines"), ids, report))
    put(entry, "world_state", world_refs(strid, f.get("ref.world state"), ids, report))
    put(entry, "refs", resolve_refs(strid, f, resolvers, ids, report))
    return entry


def build_package(strid: str, rec: dict, ids: dict, report: Report) -> dict:
    f = rec["fields"]
    entry = {"id": strid}
    put(entry, "removed", as_bool(f.get("bool.REMOVED")), False)
    dialogs = []
    for target, params in parse_refs(f.get("ref.dialogs", "")):
        if target in ids["dialogues"]:
            dialogs.append({"id": target, "param": val(params, 0)})
        else:
            report.miss("package_dialog", strid, "ref.dialogs", target)
    put(entry, "dialogs", dialogs)
    inherits = []
    for target, params in parse_refs(f.get("ref.inheritsFrom", "")):
        if target in ids["packages"]:
            inherits.append({"id": target, "param": val(params, 0)})
        else:
            report.miss("package_inherits", strid, "ref.inheritsFrom", target)
    put(entry, "inherits_from", inherits)
    return entry


def build_world_state(strid: str, rec: dict, resolvers: dict, report: Report) -> dict:
    f = rec["fields"]
    entry = {"id": strid}
    put(entry, "player_involvement", as_bool(f.get("bool.player involvement")), False)
    put(entry, "has_notes", bool((f.get("string.notes") or "").strip()), False)
    put(entry, "npc_is", char_refs(strid, f.get("ref.NPC is"), resolvers, report))
    put(entry, "npc_is_not", char_refs(strid, f.get("ref.NPC is NOT"), resolvers, report))
    put(entry, "player_ally", faction_refs(strid, f.get("ref.player ally"), resolvers, report))
    put(entry, "player_enemy", faction_refs(strid, f.get("ref.player enemy"), resolvers, report))
    return entry


def char_refs(node: str, raw, resolvers: dict, report: Report) -> list[str]:
    out = []
    for strid in parse_refs(raw or ""):
        table = resolvers.get("character", {})
        if strid[0] in table:
            out.append(table[strid[0]]["id"])
        else:
            report.miss("character", node, "ref.NPC is", strid[0])
            out.append(strid[0])
    return out


def faction_refs(node: str, raw, resolvers: dict, report: Report) -> list[str]:
    out = []
    for strid in parse_refs(raw or ""):
        table = resolvers.get("faction", {})
        if strid[0] in table:
            out.append(table[strid[0]]["id"])
        else:
            report.miss("faction", node, "ref.player ally", strid[0])
            out.append(strid[0])
    return out


def condition_refs(node: str, fields: dict, ids: dict, report: Report) -> list[dict]:
    out = []
    for target, params in parse_refs(fields.get("ref.conditions", "")):
        if target not in ids["actions"]:
            report.miss("condition", node, "ref.conditions", target)
            continue
        out.append({"action": target, "value": val(params, 0)})
    return out


def effect_refs(node: str, fields: dict, ids: dict, report: Report) -> list[dict]:
    out = []
    for target, params in parse_refs(fields.get("ref.effects", "")):
        if target not in ids["actions"]:
            report.miss("effect", node, "ref.effects", target)
            continue
        entry = {"action": target}
        put(entry, "params", params_of(params))
        out.append(entry)
    return out


def line_refs(node: str, raw, ids: dict, report: Report) -> list[dict]:
    out = []
    for target, params in parse_refs(raw or ""):
        if target not in ids["lines"]:
            report.miss("line", node, "ref.lines", target)
            continue
        entry = {"id": target}
        put(entry, "chance", val(params, 0), 0)
        out.append(entry)
    return out


def world_refs(node: str, raw, ids: dict, report: Report) -> list[dict]:
    out = []
    for target, params in parse_refs(raw or ""):
        if target not in ids["world_states"]:
            report.miss("world_state", node, "ref.world state", target)
            continue
        entry = {"id": target}
        put(entry, "value", val(params, 0), 0)
        out.append(entry)
    return out


def resolve_refs(node_id: str, fields: dict, resolvers: dict, ids: dict,
                 report: Report) -> dict:
    refs: dict = {}
    for key, (field, resolver, is_list) in REF_KEYS.items():
        raw = fields.get(field)
        if not raw:
            continue
        items = []
        for strid, params in parse_refs(raw):
            entry = {}
            target = None
            if resolver == "dialogue":
                target = strid if strid in ids["dialogues"] else None
            elif resolver == "package":
                target = strid if strid in ids["packages"] else None
            elif resolver is not None:
                table = resolvers.get(resolver, {})
                if strid in table:
                    target = table[strid].get("id")
            if target:
                entry["id"] = target
            else:
                entry["id"] = None
                entry["strid"] = strid
                report.miss(key, node_id, field, strid)
            put(entry, "params", params_of(params))
            items.append(entry)
        if is_list:
            refs[key] = items
        else:
            refs[key] = items[0]
    return refs


def text_meta(fields: dict) -> dict | None:
    texts = [v for k, v in fields.items()
             if k.startswith("string.text") and isinstance(v, str) and v.strip()]
    if not texts:
        return None
    joined = "\u0000".join(texts)
    return {"pages": len(texts), "chars": len(joined), "hash": short_hash(joined)}


# --- Grafo --------------------------------------------------------------------
def graph_stats(nodes: dict[str, list[str]]) -> dict:
    """Tarjan iterativo sobre el grafo de lineas: ciclos y nodos implicados."""
    index: dict[str, int] = {}
    low: dict[str, int] = {}
    on_stack: set[str] = set()
    stack: list[str] = []
    counter = [0]
    components: list[list[str]] = []

    for root in nodes:
        if root in index:
            continue
        work = [(root, 0)]
        while work:
            node, pos = work.pop()
            if pos == 0:
                index[node] = low[node] = counter[0]
                counter[0] += 1
                stack.append(node)
                on_stack.add(node)
            recurse = False
            edges = nodes.get(node, [])
            for i in range(pos, len(edges)):
                nxt = edges[i]
                if nxt not in nodes:
                    continue
                if nxt not in index:
                    work.append((node, i + 1))
                    work.append((nxt, 0))
                    recurse = True
                    break
                if nxt in on_stack:
                    low[node] = min(low[node], index[nxt])
            if recurse:
                continue
            if low[node] == index[node]:
                comp = []
                while True:
                    other = stack.pop()
                    on_stack.discard(other)
                    comp.append(other)
                    if other == node:
                        break
                components.append(comp)
            if work:
                parent = work[-1][0]
                low[parent] = min(low[parent], low[node])

    self_loops = sum(1 for n, edges in nodes.items() if n in edges)
    cyclic = [c for c in components if len(c) > 1]
    return {
        "nodes": len(nodes),
        "edges": sum(len(v) for v in nodes.values()),
        "cycle_components": len(cyclic),
        "cycle_nodes": sum(len(c) for c in cyclic),
        "self_loops": self_loops,
        "largest_cycle": max((len(c) for c in cyclic), default=0),
    }


def reachable_from(entries: list[str], nodes: dict[str, list[str]]) -> int:
    seen = set()
    todo = list(entries)
    while todo:
        node = todo.pop()
        if node in seen or node not in nodes:
            continue
        seen.add(node)
        todo.extend(nodes[node])
    return len(seen)


# --- Programa ------------------------------------------------------------------
def main() -> int:
    ap = argparse.ArgumentParser(description="Exporta el grafo de dialogo a JSON.")
    ap.add_argument("--dumps", type=Path, default=DUMPS)
    ap.add_argument("--out", type=Path, default=OUT_PATH)
    args = ap.parse_args()

    report = Report()
    merged: dict[int, OrderedDict] = {}
    merge_stats: dict[str, dict] = {}
    for tc, (key, filename) in TYPES.items():
        recs, stats = merge_sources(filename, tc, report, args.dumps)
        merged[tc] = recs
        merge_stats[key] = stats
        if not recs:
            report.warn(f"{key}: 0 registros ({filename}); el tipo no esta en el volcado")

    resolvers = load_resolvers()
    ids = {key: set(merged[tc]) for tc, (key, _) in TYPES.items()}

    actions = build_actions(merged[31])
    lines = [build_line(s, r, resolvers, ids, report) for s, r in merged[19].items()]
    dialogues = [build_dialogue(s, r, resolvers, ids, report) for s, r in merged[18].items()]
    word_swaps = [build_word_swap(s, r, resolvers, ids, report) for s, r in merged[84].items()]
    packages = [build_package(s, r, ids, report) for s, r in merged[73].items()]
    world_states = [build_world_state(s, r, resolvers, report) for s, r in merged[110].items()]

    # El grafo solo usa enlaces linea -> linea; las raices son las lineas de
    # entrada de DIALOGUE y WORD_SWAPS.
    graph = {line["id"]: [n["id"] for n in line.get("next", [])] for line in lines}
    gstats = graph_stats(graph)
    roots = [link["id"] for d in dialogues for link in d.get("lines", [])]
    roots += [link["id"] for w in word_swaps for link in w.get("lines", [])]
    reachable = reachable_from(roots, graph)

    def removed(items: list[dict]) -> int:
        return sum(1 for x in items if x.get("removed"))

    pages = sum(x.get("text", {}).get("pages", 0) for x in lines)
    chars = sum(x.get("text", {}).get("chars", 0) for x in lines)

    counts = {
        "dialogues": len(dialogues),
        "lines": len(lines),
        "actions": len(actions),
        "packages": len(packages),
        "word_swaps": len(word_swaps),
        "world_states": len(world_states),
        "removed_dialogues": removed(dialogues),
        "removed_lines": removed(lines),
        "removed_actions": removed(actions),
        "removed_packages": removed(packages),
        "removed_word_swaps": removed(word_swaps),
        "dialogues_with_lines": sum(1 for x in dialogues if x.get("lines")),
        "dialogues_with_conditions": sum(1 for x in dialogues if x.get("conditions")),
        "dialogues_no_lines": sum(1 for x in dialogues if not x.get("lines")),
        "dialogues_for_enemies": sum(1 for x in dialogues if x.get("for_enemies")),
        "lines_with_text": sum(1 for x in lines if x.get("text")),
        "lines_without_text": sum(1 for x in lines if not x.get("text")),
        "lines_with_conditions": sum(1 for x in lines if x.get("conditions")),
        "lines_with_effects": sum(1 for x in lines if x.get("effects")),
        "lines_with_next": sum(1 for x in lines if x.get("next")),
        "lines_dead_end": sum(1 for x in lines if not x.get("next")),
        "lines_with_faction": sum(1 for x in lines
                                  if "my_faction" in x.get("refs", {})
                                  or "target_faction" in x.get("refs", {})),
        "lines_with_race": sum(1 for x in lines
                               if "my_race" in x.get("refs", {})
                               or "target_race" in x.get("refs", {})),
        "lines_interjection": sum(1 for x in lines if x.get("flags", {}).get("interjection")),
        "lines_owner": sum(1 for x in lines if x.get("flags", {}).get("owner")),
        "condition_refs": (sum(len(x.get("conditions", [])) for x in lines)
                           + sum(len(x.get("conditions", [])) for x in dialogues)),
        "effect_refs": sum(len(x.get("effects", [])) for x in lines),
        "next_refs": gstats["edges"],
        "world_state_refs": (sum(len(x.get("world_state", [])) for x in lines)
                             + sum(len(x.get("world_state", [])) for x in dialogues)
                             + sum(len(x.get("world_state", [])) for x in word_swaps)),
        "package_dialog_refs": sum(len(x.get("dialogs", [])) for x in packages),
        "package_inherit_refs": sum(len(x.get("inherits_from", [])) for x in packages),
        "graph_nodes": gstats["nodes"],
        "graph_edges": gstats["edges"],
        "graph_reachable_lines": reachable,
        "graph_orphan_lines": len(lines) - reachable,
        "cycle_components": gstats["cycle_components"],
        "cycle_nodes": gstats["cycle_nodes"],
        "self_loops": gstats["self_loops"],
        "largest_cycle": gstats["largest_cycle"],
        "actions_condition": sum(1 for x in actions if x["kind"] == "condition"),
        "actions_action": sum(1 for x in actions if x["kind"] == "action"),
        "actions_both": sum(1 for x in actions if x["kind"] == "both"),
        "actions_empty": sum(1 for x in actions if x["kind"] == "empty"),
        "text_pages": pages,
        "text_chars": chars,
    }

    meta = {
        "version": 1,
        "generated_by": "scripts/export_dialogue.py",
        "source": ("re/kenshi/dumps (fuera de git): records.jsonl + "
                   "mods/{rebirth,Newwworld,Dialogue}"),
        "legal": ("sin texto de Kenshi: solo ids, condiciones, numeros y un hash corto "
                  "por linea (pages/chars/hash); los name con frases no se exportan"),
        "typecodes": {str(tc): {"collection": key, "file": filename}
                      for tc, (key, filename) in TYPES.items()},
        "defaults": {
            "speaker": None,
            "chances.permanent": 100.0,
            "chances.temporary": 100.0,
            "target_is_type": 0,
            "repetition_limit": 0,
            "score_bonus": 0,
            "next[].chance": 100,
            "world_state[].value": 0,
            "refs[].params": [0, 0, 0],
            "note": "los campos por defecto NO se escriben en el JSON",
        },
        "counts": counts,
        "merge": {
            "order": [BASE_SOURCE] + [label for label, _ in MOD_ORDER],
            "rules": "por strid, campo a campo; celda vacia = sin cambio; gana el ultimo",
            "by_type": merge_stats,
        },
        "unresolved": dict(sorted(report.unresolved.items())),
        "unresolved_examples": report.unresolved_examples,
        "derived_fields": [
            "graph_* y cycle_*: recuento del grafo linea -> linea (Tarjan iterativo)",
            "text.pages/chars/hash: derivados del texto; el texto no se exporta",
            "next[].chance 0 se lee como 'sin valor' (DIALOGUE_LINE.chances manda)",
            "pick: peso = max(1, 1 + score_bonus) * chance_permanent/100",
            "available: comparador 0/1/2 leido como ==, <, > (hipotesis marcada)",
        ],
        "missing_fields": [
            "texto de las lineas (no se copia por licencia)",
            "enum de long.condition name (76 valores, sin tabla en el volcado)",
            "enum de long.action name (54 valores, sin tabla)",
            "enum de long.speaker (0..7), long.target is type (0..9), long.who (0..5)",
            "WORLD_EVENT_STATE en gamedata.base: 0 registros (152 en mods del taller)",
            "CAMPAIGN (tc 93): trigger/lock campaign queda como strid crudo",
            "posicion/escena: el dialogo no trae donde ocurre",
        ],
        "notes": [
            "El volcado no trae typecodes 32..36; la familia es 18/19/31/73/84 y 110.",
            "DIALOG_ACTION es la primitiva de condicion Y de efecto: 12651 condicion, "
            "6259 efecto y 2269 con ambos campos.",
            "ref.lines apunta a DIALOGUE_LINE; ref.conditions y ref.effects a DIALOG_ACTION.",
            "WORLD_EVENT_STATE solo existe en mods: las condiciones de mundo se evaluan "
            "solo si el llamador pasa el estado; si no, se dejan pasar con aviso.",
            "22828 lineas en el grafo, 20940 alcanzables desde un DIALOGUE; 67 ciclos "
            "reales (598 nodos) obligan a recorrer con visitados.",
        ],
        "warnings": report.warnings,
    }

    data = {
        "meta": meta,
        "dialogues": dialogues,
        "lines": lines,
        "actions": actions,
        "packages": packages,
        "word_swaps": word_swaps,
        "world_states": world_states,
    }

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8")

    print(f"dialogos {counts['dialogues']} ({counts['dialogues_no_lines']} sin lineas)")
    print(f"lineas   {counts['lines']} ({counts['lines_with_text']} con texto, "
          f"{counts['lines_without_text']} sin texto)")
    print(f"acciones {counts['actions']} (cond {counts['actions_condition']}, "
          f"efecto {counts['actions_action']}, ambos {counts['actions_both']})")
    print(f"paquetes {counts['packages']}, word_swaps {counts['word_swaps']}, "
          f"world_states {counts['world_states']}")
    print(f"grafo    {counts['graph_nodes']} nodos, {counts['graph_edges']} enlaces, "
          f"{counts['graph_reachable_lines']} alcanzables, {counts['cycle_components']} ciclos "
          f"({counts['cycle_nodes']} nodos)")
    print(f"texto    {counts['text_chars']} caracteres en {counts['text_pages']} cajas "
          f"(NO se copia)")
    print(f"refs     {counts['condition_refs']} condiciones, {counts['effect_refs']} efectos, "
          f"{counts['next_refs']} siguientes, {counts['world_state_refs']} estado de mundo")
    if report.unresolved:
        print(f"sin resolver {dict(sorted(report.unresolved.items()))}")
    print(f"-> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
