#!/usr/bin/env python3
"""validate_dialogue.py - valida game/data/dialogue.json (M3, carril AI).

Sin dependencias: solo la libreria estandar. Comprueba

  * JSON valido y forma de nivel superior (meta + 6 colecciones).
  * Campos obligatorios, tipos y CAMPOS DESCONOCIDOS (una errata no pasa).
  * `id` unico y no vacio en cada coleccion; ningun registro sin id.
  * Rangos: speaker 0..7, target_is_type 0..9, compare_by 0..3, who 0..5,
    chances 0..100, repeticion >= 0, chance de enlace 0..100, valor 0/1.
  * Referencias internas: todo `next`/`lines` -> DIALOGUE_LINE, toda condicion y
    efecto -> DIALOG_ACTION, todo `world_state` -> WORLD_EVENT_STATE, todo
    paquete -> DIALOGUE/DIALOGUE_PACKAGE.
  * Referencias externas: faccion, raza, personaje, item y paquete de IA contra
    `factions.json`, `race_stats.json`, `economy.json` y `ai_packages.json`.
  * Grafo: recalcula enlaces, alcanzabilidad, componentes ciclicas (Tarjan) y
    compara con `meta.counts`. Un ciclo NO es un error: es un bucle de dialogo;
    lo que se vigila es que el recuento sea verdad y que se pueda recorrer con
    visitados sin colgarse.
  * `meta.counts` == lo que hay en las listas y `meta.unresolved` == recuento.
  * Ley: ni un campo `string.text*` ni un `name` de registro; el texto solo
    puede aparecer como `text: {pages, chars, hash}`.
  * **12 casos negativos** propios: cada mutacion tiene que fallar.

Uso:

    python scripts/validate_dialogue.py
    python scripts/validate_dialogue.py --input ruta.json

Sale con 0 si todo esta bien, 1 si hay errores y 2 si falta un archivo.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import re
import sys
from pathlib import Path

REQUIRED_TOP = ("meta", "dialogues", "lines", "actions", "packages",
                "word_swaps", "world_states")
REQUIRED_META = ("version", "generated_by", "source", "legal", "typecodes",
                 "defaults", "counts", "merge", "unresolved", "derived_fields",
                 "missing_fields", "notes")

LINE_FIELDS = {
    "id", "removed", "speaker", "target_is_type", "chances", "repetition_limit",
    "score_bonus", "flags", "conditions", "effects", "next", "world_state",
    "refs", "text",
}
DIALOGUE_FIELDS = {
    "id", "removed", "speaker", "target_is_type", "chances", "repetition_limit",
    "score_bonus", "for_enemies", "monologue", "locked", "one_at_a_time",
    "once_only", "conditions", "lines", "world_state", "refs",
}
WORD_SWAP_FIELDS = {
    "id", "removed", "speaker", "target_is_type", "chances", "repetition_limit",
    "score_bonus", "persistent_use", "lines", "world_state", "refs",
}
ACTION_FIELDS = {"id", "removed", "kind", "tag", "condition", "action"}
PACKAGE_FIELDS = {"id", "removed", "dialogs", "inherits_from"}
WORLD_STATE_FIELDS = {"id", "player_involvement", "has_notes", "npc_is",
                      "npc_is_not", "player_ally", "player_enemy"}

# clave de `refs` -> coleccion interna o tabla externa
REF_TARGETS = {
    "my_faction": "faction",
    "target_faction": "faction",
    "in_town_of": "faction",
    "change_relations": "faction",
    "my_race": "race",
    "my_subrace": "race",
    "target_race": "race",
    "is_character": "character",
    "target_carrying_character": "character",
    "give_item": "item",
    "target_has_item": "item",
    "target_has_item_type": "item",
    "has_package": "package",
    "change_ai": "ai_package",
    "ai_contract": "ai_package",
    "delivery_ai_package": "ai_package",
    "set_ai_package": "ai_package",
    "interrupt": "dialogue",
    "locks": "dialogue",
    "unlocks": "dialogue",
    "unlock_but_keep_me": "dialogue",
    "crowd_trigger": "dialogue",
    "trigger_campaign": "campaign",
    "lock_campaign": "campaign",
}
LIST_REFS = {"give_item", "target_has_item", "target_has_item_type",
             "change_relations", "has_package", "change_ai", "ai_contract",
             "delivery_ai_package", "set_ai_package", "interrupt", "locks",
             "unlocks", "unlock_but_keep_me", "crowd_trigger",
             "trigger_campaign", "lock_campaign"}
HASH_RE = re.compile(r"^[0-9a-f]{12}$")
KINDS = ("condition", "action", "both", "empty")


class Validator:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def err(self, msg: str) -> None:
        self.errors.append(msg)

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)


def is_int(value) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def is_number(value) -> bool:
    return (isinstance(value, (int, float)) and not isinstance(value, bool)
            and math.isfinite(value))


def is_str_list(value) -> bool:
    return isinstance(value, list) and all(isinstance(x, str) and x for x in value)


def load_json(path: Path) -> dict:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        return {}


def by_strid(entries) -> dict:
    return {str(e["strid"]): e for e in entries
            if isinstance(e, dict) and e.get("strid")}


def ids_of(entries) -> set:
    return {str(e["id"]) for e in entries
            if isinstance(e, dict) and e.get("id")}


def graph_stats(nodes: dict[str, list[str]]) -> dict:
    """Tarjan iterativo: mismos numeros que el exportador, sin recursion."""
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


def check_fields(v: Validator, where: str, entry: dict, allowed: set) -> None:
    unknown = set(entry) - allowed
    for key in sorted(unknown):
        v.err(f"{where}: campo desconocido {key!r}")
    if "id" not in entry:
        v.err(f"{where}: falta id")
    elif not isinstance(entry["id"], str) or not entry["id"].strip():
        v.err(f"{where}: id vacio o no textual")


def check_node_common(v: Validator, where: str, entry: dict) -> None:
    if "removed" in entry and not isinstance(entry["removed"], bool):
        v.err(f"{where}.removed no es booleano")
    if "speaker" in entry:
        speaker = entry["speaker"]
        if not is_int(speaker) or not 0 <= speaker <= 7:
            v.err(f"{where}.speaker fuera de 0..7: {speaker!r}")
    if "target_is_type" in entry:
        value = entry["target_is_type"]
        if not is_int(value) or not 0 <= value <= 9:
            v.err(f"{where}.target_is_type fuera de 0..9: {value!r}")
    if "chances" in entry:
        chances = entry["chances"]
        if not isinstance(chances, dict):
            v.err(f"{where}.chances no es dict")
        else:
            for key, value in chances.items():
                if key not in ("permanent", "temporary"):
                    v.err(f"{where}.chances: clave desconocida {key!r}")
                elif not is_number(value) or not 0 <= value <= 100:
                    v.err(f"{where}.chances.{key} fuera de 0..100: {value!r}")
    if "repetition_limit" in entry:
        value = entry["repetition_limit"]
        if not is_int(value) or value < 0:
            v.err(f"{where}.repetition_limit no entero >= 0: {value!r}")
    if "score_bonus" in entry:
        value = entry["score_bonus"]
        if not is_int(value):
            v.err(f"{where}.score_bonus no es entero: {value!r}")


def check_conditions(v: Validator, where: str, entry: dict, actions: dict) -> None:
    conditions = entry.get("conditions", [])
    if not isinstance(conditions, list):
        v.err(f"{where}.conditions no es lista")
        return
    for i, cond in enumerate(conditions):
        label = f"{where}.conditions[{i}]"
        if not isinstance(cond, dict):
            v.err(f"{label} no es dict")
            continue
        if set(cond) - {"action", "value"}:
            v.err(f"{label}: campos desconocidos {set(cond) - {'action', 'value'}}")
        action = cond.get("action")
        if not isinstance(action, str) or action not in actions:
            v.err(f"{label}.action no resuelve: {action!r}")
        elif actions[action]["kind"] not in ("condition", "both"):
            v.err(f"{label}.action {action} no es de tipo condicion")
        if not is_int(cond.get("value")):
            v.err(f"{label}.value no es entero: {cond.get('value')!r}")


def check_effects(v: Validator, where: str, entry: dict, actions: dict) -> None:
    effects = entry.get("effects", [])
    if not isinstance(effects, list):
        v.err(f"{where}.effects no es lista")
        return
    for i, eff in enumerate(effects):
        label = f"{where}.effects[{i}]"
        if not isinstance(eff, dict):
            v.err(f"{label} no es dict")
            continue
        if set(eff) - {"action", "params"}:
            v.err(f"{label}: campos desconocidos {set(eff) - {'action', 'params'}}")
        action = eff.get("action")
        if not isinstance(action, str) or action not in actions:
            v.err(f"{label}.action no resuelve: {action!r}")
        elif actions[action]["kind"] not in ("action", "both"):
            v.err(f"{label}.action {action} no es de tipo efecto")
        params = eff.get("params", [])
        if not isinstance(params, list) or not all(is_int(p) for p in params):
            v.err(f"{label}.params no es lista de enteros: {params!r}")


def check_line_links(v: Validator, where: str, entry: dict, lines: set,
                     field: str) -> None:
    links = entry.get(field, [])
    if not isinstance(links, list):
        v.err(f"{where}.{field} no es lista")
        return
    for i, link in enumerate(links):
        label = f"{where}.{field}[{i}]"
        if not isinstance(link, dict):
            v.err(f"{label} no es dict")
            continue
        if set(link) - {"id", "chance"}:
            v.err(f"{label}: campos desconocidos {set(link) - {'id', 'chance'}}")
        if link.get("id") not in lines:
            v.err(f"{label}.id no resuelve: {link.get('id')!r}")
        chance = link.get("chance", 0)
        if not is_int(chance) or not 0 <= chance <= 100:
            v.err(f"{label}.chance fuera de 0..100: {chance!r}")


def check_world_refs(v: Validator, where: str, entry: dict, world_states: set) -> None:
    refs = entry.get("world_state", [])
    if not isinstance(refs, list):
        v.err(f"{where}.world_state no es lista")
        return
    for i, ref in enumerate(refs):
        label = f"{where}.world_state[{i}]"
        if not isinstance(ref, dict):
            v.err(f"{label} no es dict")
            continue
        if set(ref) - {"id", "value"}:
            v.err(f"{label}: campos desconocidos {set(ref) - {'id', 'value'}}")
        if ref.get("id") not in world_states:
            v.err(f"{label}.id no resuelve: {ref.get('id')!r}")
        if ref.get("value", 0) not in (0, 1):
            v.err(f"{label}.value no es 0/1: {ref.get('value')!r}")


def check_refs(v: Validator, where: str, entry: dict, tables: dict,
               external: dict) -> None:
    refs = entry.get("refs", {})
    if not isinstance(refs, dict):
        v.err(f"{where}.refs no es dict")
        return
    for key, value in refs.items():
        target = REF_TARGETS.get(key)
        if target is None:
            v.err(f"{where}.refs: clave desconocida {key!r}")
            continue
        items = value if key in LIST_REFS else [value]
        if key in LIST_REFS and not isinstance(value, list):
            v.err(f"{where}.refs.{key} deberia ser lista")
            continue
        if key not in LIST_REFS and not isinstance(value, dict):
            v.err(f"{where}.refs.{key} deberia ser dict")
            continue
        for i, item in enumerate(items):
            label = f"{where}.refs.{key}" + (f"[{i}]" if key in LIST_REFS else "")
            if not isinstance(item, dict):
                v.err(f"{label} no es dict")
                continue
            if set(item) - {"id", "params", "strid"}:
                v.err(f"{label}: campos desconocidos {set(item) - {'id', 'params', 'strid'}}")
            params = item.get("params", [])
            if not isinstance(params, list) or not all(is_int(p) for p in params):
                v.err(f"{label}.params no es lista de enteros")
            ref_id = item.get("id")
            if ref_id is None:
                if not isinstance(item.get("strid"), str) or not item["strid"]:
                    v.err(f"{label} sin id ni strid")
                # Los huecos se cuentan en meta.unresolved (campanas, razas
                # borradas por mods...); aqui solo se exige trazabilidad.
                continue
            if target == "dialogue":
                if ref_id not in tables["dialogues"]:
                    v.err(f"{label}.id no es un dialogo: {ref_id!r}")
            elif target == "package":
                if ref_id not in tables["packages"]:
                    v.err(f"{label}.id no es un paquete: {ref_id!r}")
            elif ref_id not in external.get(target, set()):
                v.err(f"{label}.id no esta en la tabla {target}: {ref_id!r}")


def check_text(v: Validator, where: str, entry: dict) -> None:
    text = entry.get("text")
    if text is None:
        return
    if not isinstance(text, dict):
        v.err(f"{where}.text no es dict")
        return
    if set(text) != {"pages", "chars", "hash"}:
        v.err(f"{where}.text: campos {sorted(text)} (deberia ser pages/chars/hash)")
    pages = text.get("pages")
    chars = text.get("chars")
    if not is_int(pages) or pages <= 0:
        v.err(f"{where}.text.pages no entero > 0: {pages!r}")
    if not is_int(chars) or chars <= 0:
        v.err(f"{where}.text.chars no entero > 0: {chars!r}")
    digest = text.get("hash")
    if not isinstance(digest, str) or not HASH_RE.match(digest):
        v.err(f"{where}.text.hash no es 12 hex: {digest!r}")


def check_legal(v: Validator, payload: dict) -> None:
    """Ni texto de Kenshi ni nombres con frases: solo ids y numeros."""
    def walk(value, where: str) -> None:
        if isinstance(value, dict):
            for key, child in value.items():
                if key.startswith("string."):
                    v.err(f"{where}: campo de texto del volcado {key!r} (prohibido)")
                walk(child, f"{where}.{key}")
        elif isinstance(value, list):
            for i, child in enumerate(value):
                walk(child, f"{where}[{i}]")

    for collection in REQUIRED_TOP[1:]:
        for entry in payload.get(collection, []):
            if not isinstance(entry, dict):
                continue
            if "name" in entry:
                v.err(f"{collection} {entry.get('id')}: campo 'name' de registro "
                      f"(prohibido: los nombres de dialogo son frases del juego)")
            walk(entry, collection)


def validate_payload(payload: dict, root: Path) -> Validator:
    v = Validator()
    if not isinstance(payload, dict):
        v.err("el JSON no es un objeto")
        return v

    missing = [k for k in REQUIRED_TOP if k not in payload]
    for key in missing:
        v.err(f"falta la clave de nivel superior {key!r}")
    extra = set(payload) - set(REQUIRED_TOP)
    for key in sorted(extra):
        v.err(f"clave de nivel superior desconocida {key!r}")
    if missing:
        return v

    meta = payload["meta"]
    if not isinstance(meta, dict):
        v.err("meta no es dict")
        return v
    for key in REQUIRED_META:
        if key not in meta:
            v.err(f"meta: falta {key!r}")

    factions = load_json(root / "game" / "data" / "factions.json")
    races = load_json(root / "game" / "data" / "race_stats.json")
    economy = load_json(root / "game" / "data" / "economy.json")
    ai = load_json(root / "game" / "data" / "ai_packages.json")
    external = {
        "faction": ids_of(factions.get("factions", [])),
        "race": ids_of(races.get("races", [])),
        "character": ids_of(races.get("characters", [])),
        "item": ids_of(economy.get("items", [])),
        "ai_package": ids_of(ai.get("packages", [])),
    }

    # --- indices y unicidad ------------------------------------------------
    tables = {}
    for collection in ("dialogues", "lines", "actions", "packages",
                       "word_swaps", "world_states"):
        entries = payload[collection]
        if not isinstance(entries, list):
            v.err(f"{collection} no es lista")
            payload[collection] = []
            entries = []
        seen = set()
        index = {}
        for entry in entries:
            if not isinstance(entry, dict):
                v.err(f"{collection}: entrada no dict")
                continue
            entry_id = entry.get("id")
            if isinstance(entry_id, str):
                if entry_id in seen:
                    v.err(f"{collection}: id repetido {entry_id!r}")
                seen.add(entry_id)
                index[entry_id] = entry
        tables[collection] = index
        if not entries:
            v.err(f"{collection}: coleccion vacia")

    lines = tables["lines"]
    dialogues = tables["dialogues"]
    actions = tables["actions"]
    packages = tables["packages"]
    line_ids = set(lines)
    world_ids = set(tables["world_states"])

    # --- acciones ----------------------------------------------------------
    for entry in payload["actions"]:
        if not isinstance(entry, dict):
            continue
        where = f"action {entry.get('id')}"
        check_fields(v, where, entry, ACTION_FIELDS)
        if "removed" in entry and not isinstance(entry["removed"], bool):
            v.err(f"{where}.removed no es booleano")
        kind = entry.get("kind")
        if kind not in KINDS:
            v.err(f"{where}.kind invalido: {kind!r}")
            continue
        has_cond = "condition" in entry
        has_act = "action" in entry
        expected = ("both" if has_cond and has_act else
                    "condition" if has_cond else "action" if has_act else "empty")
        if kind != expected:
            v.err(f"{where}.kind dice {kind!r} y sus campos dicen {expected!r}")
        if "tag" in entry and not is_int(entry["tag"]):
            v.err(f"{where}.tag no es entero")
        if has_cond:
            cond = entry["condition"]
            if not isinstance(cond, dict):
                v.err(f"{where}.condition no es dict")
            else:
                if set(cond) - {"name", "compare_by", "who", "var"}:
                    v.err(f"{where}.condition: campos desconocidos")
                name = cond.get("name")
                if not is_int(name) or name < -1:
                    v.err(f"{where}.condition.name invalido: {name!r}")
                compare = cond.get("compare_by", 0)
                if not is_int(compare) or not 0 <= compare <= 3:
                    v.err(f"{where}.condition.compare_by fuera de 0..3: {compare!r}")
                who = cond.get("who", 0)
                if not is_int(who) or not 0 <= who <= 5:
                    v.err(f"{where}.condition.who fuera de 0..5: {who!r}")
                if "var" in cond and not isinstance(cond["var"], str):
                    v.err(f"{where}.condition.var no es texto")
        if has_act:
            act = entry["action"]
            if not isinstance(act, dict):
                v.err(f"{where}.action no es dict")
            else:
                if set(act) - {"name", "value", "compare"}:
                    v.err(f"{where}.action: campos desconocidos")
                if not is_int(act.get("name", 0)) or act.get("name", 0) < 0:
                    v.err(f"{where}.action.name invalido: {act.get('name')!r}")
                if not is_int(act.get("value", 0)):
                    v.err(f"{where}.action.value no es entero")
                if "compare" in act and act["compare"] not in ("==", ">", "<", ">=", "<="):
                    v.err(f"{where}.action.compare invalido: {act['compare']!r}")

    # --- lineas ------------------------------------------------------------
    for entry in payload["lines"]:
        if not isinstance(entry, dict):
            continue
        where = f"line {entry.get('id')}"
        check_fields(v, where, entry, LINE_FIELDS)
        check_node_common(v, where, entry)
        flags = entry.get("flags", {})
        if not isinstance(flags, dict) or set(flags) - {"owner", "interjection"}:
            v.err(f"{where}.flags invalido: {flags!r}")
        elif not all(isinstance(x, bool) for x in flags.values()):
            v.err(f"{where}.flags con valores no booleanos")
        check_conditions(v, where, entry, actions)
        check_effects(v, where, entry, actions)
        check_line_links(v, where, entry, line_ids, "next")
        check_world_refs(v, where, entry, world_ids)
        check_refs(v, where, entry, tables, external)
        check_text(v, where, entry)

    # --- dialogos ----------------------------------------------------------
    for entry in payload["dialogues"]:
        if not isinstance(entry, dict):
            continue
        where = f"dialogue {entry.get('id')}"
        check_fields(v, where, entry, DIALOGUE_FIELDS)
        check_node_common(v, where, entry)
        for flag in ("for_enemies", "monologue", "locked", "one_at_a_time", "once_only"):
            if flag in entry and not isinstance(entry[flag], bool):
                v.err(f"{where}.{flag} no es booleano")
        check_conditions(v, where, entry, actions)
        check_line_links(v, where, entry, line_ids, "lines")
        check_world_refs(v, where, entry, world_ids)
        check_refs(v, where, entry, tables, external)

    # --- word swaps --------------------------------------------------------
    for entry in payload["word_swaps"]:
        if not isinstance(entry, dict):
            continue
        where = f"word_swap {entry.get('id')}"
        check_fields(v, where, entry, WORD_SWAP_FIELDS)
        check_node_common(v, where, entry)
        if "persistent_use" in entry and not isinstance(entry["persistent_use"], bool):
            v.err(f"{where}.persistent_use no es booleano")
        check_line_links(v, where, entry, line_ids, "lines")
        check_world_refs(v, where, entry, world_ids)
        check_refs(v, where, entry, tables, external)

    # --- paquetes ----------------------------------------------------------
    inherit_graph: dict[str, list[str]] = {}
    for entry in payload["packages"]:
        if not isinstance(entry, dict):
            continue
        where = f"package {entry.get('id')}"
        check_fields(v, where, entry, PACKAGE_FIELDS)
        if "removed" in entry and not isinstance(entry["removed"], bool):
            v.err(f"{where}.removed no es booleano")
        dialogs = entry.get("dialogs", [])
        if not isinstance(dialogs, list):
            v.err(f"{where}.dialogs no es lista")
            dialogs = []
        for i, link in enumerate(dialogs):
            label = f"{where}.dialogs[{i}]"
            if not isinstance(link, dict) or set(link) - {"id", "param"}:
                v.err(f"{label} invalido")
                continue
            if link.get("id") not in dialogues:
                v.err(f"{label}.id no es un dialogo: {link.get('id')!r}")
            if not is_int(link.get("param", 0)):
                v.err(f"{label}.param no es entero")
        inherits = entry.get("inherits_from", [])
        if not isinstance(inherits, list):
            v.err(f"{where}.inherits_from no es lista")
            inherits = []
        edges = []
        for i, link in enumerate(inherits):
            label = f"{where}.inherits_from[{i}]"
            if not isinstance(link, dict) or set(link) - {"id", "param"}:
                v.err(f"{label} invalido")
                continue
            if link.get("id") not in packages:
                v.err(f"{label}.id no es un paquete: {link.get('id')!r}")
            else:
                edges.append(link["id"])
            if not is_int(link.get("param", 0)):
                v.err(f"{label}.param no es entero")
        inherit_graph[str(entry.get("id"))] = edges
    inherit_stats = graph_stats(inherit_graph)
    if inherit_stats["cycle_components"]:
        v.err(f"herencia de paquetes: {inherit_stats['cycle_components']} ciclo(s) "
              f"({inherit_stats['cycle_nodes']} paquetes)")

    # --- estado de mundo ---------------------------------------------------
    for entry in payload["world_states"]:
        if not isinstance(entry, dict):
            continue
        where = f"world_state {entry.get('id')}"
        check_fields(v, where, entry, WORLD_STATE_FIELDS)
        for flag in ("player_involvement", "has_notes"):
            if flag in entry and not isinstance(entry[flag], bool):
                v.err(f"{where}.{flag} no es booleano")
        for key in ("npc_is", "npc_is_not", "player_ally", "player_enemy"):
            if key in entry and not is_str_list(entry[key]):
                v.err(f"{where}.{key} no es lista de textos")

    check_legal(v, payload)

    # --- recuentos y grafo -------------------------------------------------
    lines_list = [e for e in payload["lines"] if isinstance(e, dict)]
    dlg_list = [e for e in payload["dialogues"] if isinstance(e, dict)]
    act_list = [e for e in payload["actions"] if isinstance(e, dict)]
    pkg_list = [e for e in payload["packages"] if isinstance(e, dict)]
    ws_list = [e for e in payload["word_swaps"] if isinstance(e, dict)]
    world_list = [e for e in payload["world_states"] if isinstance(e, dict)]

    graph = {e["id"]: [n["id"] for n in e.get("next", [])
                       if isinstance(n, dict) and n.get("id") in lines]
             for e in lines_list if e.get("id")}
    gstats = graph_stats(graph)
    roots = [link["id"] for e in dlg_list + ws_list
             for link in e.get("lines", [])
             if isinstance(link, dict) and link.get("id") in lines]
    reachable = reachable_from(roots, graph)

    def removed(items):
        return sum(1 for x in items if x.get("removed"))

    computed = {
        "dialogues": len(dlg_list),
        "lines": len(lines_list),
        "actions": len(act_list),
        "packages": len(pkg_list),
        "word_swaps": len(ws_list),
        "world_states": len(world_list),
        "removed_dialogues": removed(dlg_list),
        "removed_lines": removed(lines_list),
        "removed_actions": removed(act_list),
        "removed_packages": removed(pkg_list),
        "removed_word_swaps": removed(ws_list),
        "dialogues_with_lines": sum(1 for x in dlg_list if x.get("lines")),
        "dialogues_with_conditions": sum(1 for x in dlg_list if x.get("conditions")),
        "dialogues_no_lines": sum(1 for x in dlg_list if not x.get("lines")),
        "dialogues_for_enemies": sum(1 for x in dlg_list if x.get("for_enemies")),
        "lines_with_text": sum(1 for x in lines_list if x.get("text")),
        "lines_without_text": sum(1 for x in lines_list if not x.get("text")),
        "lines_with_conditions": sum(1 for x in lines_list if x.get("conditions")),
        "lines_with_effects": sum(1 for x in lines_list if x.get("effects")),
        "lines_with_next": sum(1 for x in lines_list if x.get("next")),
        "lines_dead_end": sum(1 for x in lines_list if not x.get("next")),
        "lines_with_faction": sum(1 for x in lines_list
                                  if "my_faction" in x.get("refs", {})
                                  or "target_faction" in x.get("refs", {})),
        "lines_with_race": sum(1 for x in lines_list
                               if "my_race" in x.get("refs", {})
                               or "target_race" in x.get("refs", {})),
        "lines_interjection": sum(1 for x in lines_list
                                  if x.get("flags", {}).get("interjection")),
        "lines_owner": sum(1 for x in lines_list if x.get("flags", {}).get("owner")),
        "condition_refs": (sum(len(x.get("conditions", [])) for x in lines_list)
                           + sum(len(x.get("conditions", [])) for x in dlg_list)),
        "effect_refs": sum(len(x.get("effects", [])) for x in lines_list),
        "next_refs": gstats["edges"],
        "world_state_refs": (sum(len(x.get("world_state", [])) for x in lines_list)
                             + sum(len(x.get("world_state", [])) for x in dlg_list)
                             + sum(len(x.get("world_state", [])) for x in ws_list)),
        "package_dialog_refs": sum(len(x.get("dialogs", [])) for x in pkg_list),
        "package_inherit_refs": sum(len(x.get("inherits_from", [])) for x in pkg_list),
        "graph_nodes": gstats["nodes"],
        "graph_edges": gstats["edges"],
        "graph_reachable_lines": reachable,
        "graph_orphan_lines": len(lines_list) - reachable,
        "cycle_components": gstats["cycle_components"],
        "cycle_nodes": gstats["cycle_nodes"],
        "self_loops": gstats["self_loops"],
        "largest_cycle": gstats["largest_cycle"],
        "actions_condition": sum(1 for x in act_list if x.get("kind") == "condition"),
        "actions_action": sum(1 for x in act_list if x.get("kind") == "action"),
        "actions_both": sum(1 for x in act_list if x.get("kind") == "both"),
        "actions_empty": sum(1 for x in act_list if x.get("kind") == "empty"),
        "text_pages": sum(x.get("text", {}).get("pages", 0) for x in lines_list),
        "text_chars": sum(x.get("text", {}).get("chars", 0) for x in lines_list),
    }

    counts = meta.get("counts", {})
    if not isinstance(counts, dict):
        v.err("meta.counts no es dict")
    else:
        for key, value in computed.items():
            if key not in counts:
                v.err(f"meta.counts: falta {key!r}")
            elif counts[key] != value:
                v.err(f"meta.counts.{key}: dice {counts[key]!r}, hay {value!r}")
        extra_counts = set(counts) - set(computed)
        for key in sorted(extra_counts):
            v.err(f"meta.counts: clave desconocida {key!r}")

    # --- sin resolver ------------------------------------------------------
    computed_unresolved: dict[str, int] = {}
    examples = []
    for collection in ("lines", "dialogues", "word_swaps"):
        for entry in payload[collection]:
            for key, value in entry.get("refs", {}).items():
                items = value if isinstance(value, list) else [value]
                for item in items:
                    if isinstance(item, dict) and item.get("id") is None:
                        computed_unresolved[key] = computed_unresolved.get(key, 0) + 1
                        if len(examples) < 20:
                            examples.append(item.get("strid"))
    # los enlaces de paquete/linea/condicion que no resuelven se DESCARTAN al
    # exportar y solo viven en meta.unresolved; el resto de huecos son refs con
    # `id: null` (campanas, razas o paquetes de IA que el volcado no trae).
    declared = meta.get("unresolved", {})
    dropped = ("line", "condition", "effect", "package_dialog",
               "package_inherits", "world_state")
    if not isinstance(declared, dict):
        v.err("meta.unresolved no es dict")
    else:
        for key, value in declared.items():
            if key in dropped:
                if not is_int(value) or value < 0:
                    v.err(f"meta.unresolved.{key} no es entero >= 0: {value!r}")
                continue
            if key not in computed_unresolved:
                v.err(f"meta.unresolved.{key}: declarado y no hay ninguno")
            elif declared[key] != computed_unresolved[key]:
                v.err(f"meta.unresolved.{key}: dice {declared[key]!r}, "
                      f"hay {computed_unresolved[key]!r}")
        for key, value in computed_unresolved.items():
            if key not in declared:
                v.err(f"meta.unresolved: falta {key!r} ({value} refs con id null)")

    if gstats["cycle_components"] and not meta.get("notes"):
        v.err("hay ciclos y meta.notes no lo explica")
    if computed["graph_orphan_lines"] < 0:
        v.err("lineas huerfanas negativas: el grafo no cuadra")
    return v


def run_negative_tests(payload: dict, root: Path) -> tuple[int, list[str]]:
    """Cada mutacion TIENE que producir al menos un error."""
    log: list[str] = []
    failures = 0

    def mutate(name: str, fn) -> None:
        nonlocal failures
        data = copy.deepcopy(payload)
        try:
            fn(data)
        except Exception as exc:  # una mutacion mal escrita es un fallo del test
            failures += 1
            log.append(f"  [XX] {name}: la mutacion peto ({exc})")
            return
        problems = validate_payload(data, root).errors
        if problems:
            log.append(f"  [OK] {name}: {len(problems)} error(es)")
        else:
            failures += 1
            log.append(f"  [XX] {name}: la mutacion PASO la validacion")

    def line_with_next(data):
        return next(x for x in data["lines"] if x.get("next"))

    def line_with_conditions(data):
        return next(x for x in data["lines"] if x.get("conditions"))

    def dialogue_with_lines(data):
        return next(x for x in data["dialogues"] if x.get("lines"))

    def dup_id(data):
        data["lines"][1]["id"] = data["lines"][0]["id"]

    def dangling_next(data):
        line_with_next(data)["next"][0]["id"] = "no-existe.mod"

    def dangling_condition(data):
        line_with_conditions(data)["conditions"][0]["action"] = "no-existe.mod"

    def dangling_dialogue_line(data):
        dialogue_with_lines(data)["lines"][0]["id"] = "no-existe.mod"

    def counts_mismatch(data):
        data["meta"]["counts"]["lines"] += 1

    def cycle_count_wrong(data):
        data["meta"]["counts"]["cycle_components"] += 1

    def text_leak(data):
        data["lines"][0]["string.text0"] = "hola"

    def name_leak(data):
        data["dialogues"][0]["name"] = "frase del juego"

    def chance_range(data):
        data["lines"][0]["chances"] = {"permanent": 150.0}

    def dangling_world_state(data):
        target = next(x for x in data["lines"] if x.get("world_state"))
        target["world_state"][0]["id"] = "no-existe.mod"

    def unresolved_wrong(data):
        data["meta"]["unresolved"]["target_race"] += 1

    def bad_kind(data):
        data["actions"][0]["kind"] = "condition"

    for name, fn in (
        ("id de linea repetido", dup_id),
        ("siguiente colgando", dangling_next),
        ("condicion a accion inexistente", dangling_condition),
        ("dialogo apunta a linea inexistente", dangling_dialogue_line),
        ("counts descuadrados", counts_mismatch),
        ("recuento de ciclos falso", cycle_count_wrong),
        ("texto del juego colado", text_leak),
        ("nombre con frase colado", name_leak),
        ("chance fuera de rango", chance_range),
        ("estado de mundo colgando", dangling_world_state),
        ("unresolved manipulado", unresolved_wrong),
        ("kind incoherente", bad_kind),
    ):
        mutate(name, fn)

    return failures, log


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida game/data/dialogue.json")
    ap.add_argument("--input", default=None, help="ruta del JSON (por defecto el del repo)")
    args = ap.parse_args()

    root = Path(__file__).resolve().parent.parent
    path = Path(args.input) if args.input else root / "game" / "data" / "dialogue.json"
    if not path.exists():
        print(f"ERROR: no existe {path}")
        print("       genera el fichero con: python scripts/export_dialogue.py")
        return 2

    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: JSON invalido: {exc}")
        return 1

    if not args.input:
        negative_failures, log = run_negative_tests(payload, root)
    else:
        negative_failures, log = 0, []

    v = validate_payload(payload, root)
    print(f"== dialogue.json ({path}) ==")
    if isinstance(payload, dict):
        counts = payload.get("meta", {}).get("counts", {})
        print(f"  dialogos {counts.get('dialogues')}  lineas {counts.get('lines')}  "
              f"acciones {counts.get('actions')}  paquetes {counts.get('packages')}")
        print(f"  grafo {counts.get('graph_edges')} enlaces, "
              f"{counts.get('graph_reachable_lines')} alcanzables, "
              f"{counts.get('cycle_components')} ciclos "
              f"({counts.get('cycle_nodes')} nodos)")
    if log:
        print("\n-- casos negativos (cada mutacion tiene que fallar) --")
        for line in log:
            print(line)
    for warning in v.warnings:
        print(f"  aviso: {warning}")
    if v.errors:
        print(f"\n{len(v.errors)} ERROR(ES):")
        for error in v.errors[:40]:
            print(f"  - {error}")
        if len(v.errors) > 40:
            print(f"  ... y {len(v.errors) - 40} mas")
    if negative_failures:
        print(f"\n{negative_failures} caso(s) negativo(s) NO detectado(s)")

    if v.errors or negative_failures:
        print("\n== DIALOGO CON ERRORES ==")
        return 1
    print(f"\n== DIALOGO OK ==  ({len(log)} negativos, 0 errores)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
