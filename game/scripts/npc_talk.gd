class_name NpcTalk
extends RefCounted
## Saludo de PNJ sobre el grafo de dialogo medido (M3, carril AW).
##
## QUE HACE
## --------
##   NpcTalk.greeting(fighter, seed, opts) -> Dictionary
##       Elige un DIALOGUE activo con `Dialogue.pick` (determinista por PNJ,
##       faccion, relacion y semilla), toma su linea de entrada y devuelve los
##       ids, los recuentos y las opciones. NO devuelve texto.
##   NpcTalk.choices(line_id, world_state) -> Array
##       Salidas del nodo: id, tipo, condiciones, efectos, cajas/caracteres y si
##       pasarian `available`. Sin texto.
##   NpcTalk.available(line_id, world_state) -> Dictionary
##       Envuelve `Dialogue.available`: sin estado de mundo avisa
##       (`world_state_ausente`) y deja pasar.
##   NpcTalk.summary(greeting) -> String
##       La linea del HUD: `P2-1 [berserkers]: linea 6071 (2 cajas, 3
##       condiciones) -> opciones: 13806, 15155`.
##
## LO QUE NO HACE
## --------------
##   * No pinta texto de Kenshi ni lo guarda: el JSON solo trae
##     `text: {pages, chars, hash}` y aqui se copia tal cual (ids y numeros).
##   * No traduce los enums de condicion/accion: viajan crudos.
##   * No toca el combate: `arena_model.gd` solo lo llama al pulsar `T`.
##   * No inventa el estado de mundo: si el llamador no lo pasa, se avisa.
##
## RELACION
## --------
## `opts.relation` manda si viene. Si no, con `opts.player_faction` se calcula con
## `Faction.relation(faccion, player_faction)` (dato medido de `factions.json`).
## Sin nada de eso la relacion es 0 y se dice en `relation_source`.
## `relation < 0` = hostil: `Dialogue.pick` admite ademas los `for_enemies`.

const DLG := preload("res://scripts/dialogue.gd")
const FACTION := preload("res://scripts/faction.gd")

## Claves que puede traer el nodo de texto: solo metadatos, nunca la frase.
const TEXT_KEYS := ["pages", "chars", "hash"]
## Ids de `dialogue.json` no pasan de 37 caracteres; por encima de esto solo van
## nuestros propios mensajes (`warning`, `note`), que no son texto del juego.
const MAX_ID_LENGTH := 40


# --- Saludo ------------------------------------------------------------------

## Saludo de `fighter` con `seed`. `opts` (todo opcional):
##   faction        id de `factions.json` del PNJ ("" = universal)
##   player_faction id de la faccion del jugador, para derivar la relacion
##   relation       entero explicito (manda sobre `player_faction`)
##   npc            id del PNJ para el hash (por defecto `fighter.label`)
##   world_state    dict de `Dialogue.available` (si no viene, se avisa)
##
## Devuelve `{ok, npc, faction, relation, relation_source, seed, dialogue,
## line, speaker, text, conditions, effects, world_state_refs, choices,
## available, candidates, weight, for_enemies, note}`. Los ids son los del
## volcado (`strid-sufijo.mod`); `text` solo `{pages, chars, hash}`.
static func greeting(fighter, seed := 0, opts := {}) -> Dictionary:
	var options: Dictionary = opts if opts is Dictionary else {}
	var out := {
		"ok": false, "npc": "", "faction": "", "relation": 0,
		"relation_source": "", "seed": int(seed), "dialogue": "", "line": "",
		"speaker": -1, "text": {}, "conditions": 0, "effects": 0,
		"world_state_refs": 0, "choices": [], "available": {},
		"candidates": 0, "weight": 0.0, "for_enemies": false, "note": "",
	}
	if fighter == null:
		out["note"] = "sin PNJ"
		return out
	var npc := String(options.get("npc", ""))
	if npc == "":
		npc = _npc_label(fighter)
	if npc == "":
		out["note"] = "PNJ sin nombre"
		return out
	var faction := String(options.get("faction", _npc_faction(fighter)))
	var relation := 0
	var relation_source := "default:0"
	if options.has("relation"):
		relation = int(options["relation"])
		relation_source = "opts"
	elif String(options.get("player_faction", "")) != "":
		var other := String(options["player_faction"])
		if FACTION.has_faction(faction) and FACTION.has_faction(other):
			relation = FACTION.relation(faction, other)
			relation_source = "faction.relation"
		else:
			relation_source = "faccion_desconocida"
	# `Dialogue.pick` ya hashea npc|faccion|relacion|semilla: aqui no se remezcla.
	var picked: Dictionary = DLG.pick(npc, faction, relation, int(seed))
	out["npc"] = npc
	out["faction"] = faction
	out["relation"] = relation
	out["relation_source"] = relation_source
	out["candidates"] = int(picked.get("candidates", 0))
	out["weight"] = float(picked.get("weight", 0.0))
	out["for_enemies"] = bool(picked.get("for_enemies", false))
	var dialogue_id := String(picked.get("id", ""))
	if dialogue_id == "":
		out["note"] = String(picked.get("note", "sin dialogo para esa faccion"))
		return out
	var line_id := ""
	for candidate in picked.get("lines", []):
		var candidate_id := String(candidate)
		if DLG.has_line(candidate_id):
			line_id = candidate_id
			break
	if line_id == "":
		out["dialogue"] = dialogue_id
		out["note"] = "el dialogo elegido no declara linea de entrada"
		return out
	out["ok"] = true
	out["dialogue"] = dialogue_id
	out["line"] = line_id
	out["speaker"] = DLG.speaker(line_id)
	out["text"] = _text_meta(line_id)
	out["conditions"] = DLG.conditions(line_id).size()
	out["effects"] = DLG.effects(line_id).size()
	out["world_state_refs"] = DLG.world_state_refs(line_id).size()
	out["choices"] = DLG.choices(line_id).duplicate()
	out["available"] = available(line_id, options.get("world_state", {}))
	out["note"] = "saludo elegido por Dialogue.pick"
	return out


# --- Opciones ----------------------------------------------------------------

## Salidas del nodo `line_id`, en el orden del FCS, sin texto. Cada entrada:
## `{id, kind, exists, chance, conditions, effects, pages, chars,
##   world_state_refs, available_ok, warning}`.
## Las condiciones son RECUENTOS: el valor crudo de cada una lo da
## `Dialogue.resolved_conditions(id)` (aqui no se interpreta nada).
static func choices(line_id: String, world_state = {}) -> Array:
	var out := []
	if DLG.node(line_id).is_empty():
		return out
	var ws: Dictionary = world_state if world_state is Dictionary else {}
	for choice_id in DLG.choices(line_id):
		var target := String(choice_id)
		var entry := DLG.node(target)
		if entry.is_empty():
			out.append({
				"id": target, "kind": "", "exists": false, "chance": 0,
				"conditions": 0, "effects": 0, "pages": 0, "chars": 0,
				"world_state_refs": 0, "available_ok": false,
				"warning": "nodo_desconocido",
			})
			continue
		var step: Dictionary = DLG.next(line_id, target)
		var av: Dictionary = DLG.available(target, ws)
		var meta := _text_meta(target)
		out.append({
			"id": target,
			"kind": DLG.node_kind(target),
			"exists": true,
			"chance": int(step.get("chance", 100)),
			"conditions": DLG.conditions(target).size(),
			"effects": DLG.effects(target).size(),
			"pages": int(meta.get("pages", 0)),
			"chars": int(meta.get("chars", 0)),
			"world_state_refs": DLG.world_state_refs(target).size(),
			"available_ok": bool(av.get("ok", false)),
			"warning": String(av.get("warning", "")),
		})
	return out


# --- Disponibilidad ----------------------------------------------------------

## `Dialogue.available` con el aviso puesto delante. Sin `flags` ni
## `world_states` devuelve `ok = true` y `warning = world_state_ausente…` (el
## `WORLD_EVENT_STATE` del juego base no esta en el volcado: 0 registros).
static func available(line_id: String, world_state = {}) -> Dictionary:
	var ws: Dictionary = world_state if world_state is Dictionary else {}
	var res: Dictionary = DLG.available(line_id, ws)
	if res.is_empty():
		return {
			"ok": false, "exists": false, "error": "nodo_desconocido",
			"node": line_id, "warning": "nodo_desconocido",
			"world_state_given": false, "advised": true,
		}
	var out := res.duplicate(true)
	var given := ws.has("flags") or ws.has("world_states")
	out["world_state_given"] = given
	out["advised"] = String(out.get("warning", "")) != ""
	if not given:
		out["advised"] = true
	return out


# --- HUD ---------------------------------------------------------------------

## Linea del HUD para un saludo (ids cortos, sin texto del juego):
## `P2-1 [berserkers]: linea 6071 (2 cajas, 3 condiciones) -> opciones: 13806`.
static func summary(greeting_data) -> String:
	if not (greeting_data is Dictionary) or greeting_data.is_empty():
		return "saludo: -"
	if not bool(greeting_data.get("ok", false)):
		var who := String(greeting_data.get("npc", ""))
		if who == "":
			who = "PNJ"
		return "%s: sin saludo (%s)" % [who,
				String(greeting_data.get("note", "?"))]
	var text: Dictionary = greeting_data.get("text", {})
	if not (text is Dictionary):
		text = {}
	var choices_read: Array = []
	for choice_id in greeting_data.get("choices", []):
		choices_read.append(short_id(String(choice_id)))
	var options_text := "-" if choices_read.is_empty() else ", ".join(choices_read)
	return "%s [%s]: linea %s (%d cajas, %d condiciones) -> opciones: %s" % [
		String(greeting_data.get("npc", "")),
		String(greeting_data.get("faction", "")),
		short_id(String(greeting_data.get("line", ""))),
		int(text.get("pages", 0)),
		int(greeting_data.get("conditions", 0)),
		options_text,
	]


## `6071-Dialogue.mod` -> `6071`; un id ya corto se queda igual.
static func short_id(node_id: String) -> String:
	var text := String(node_id)
	var cut := text.find("-")
	if cut > 0:
		var head := text.substr(0, cut)
		if head.is_valid_int():
			return head
	return text


# --- utilidades --------------------------------------------------------------

static func _text_meta(node_id: String) -> Dictionary:
	var meta: Dictionary = DLG.text_meta(node_id)
	var out := {}
	for key in TEXT_KEYS:
		if meta.has(key):
			out[key] = meta[key]
	return out


static func _npc_label(fighter) -> String:
	if fighter == null:
		return ""
	if fighter is Dictionary:
		return String(fighter.get("label", ""))
	var value = fighter.get("label")
	return "" if value == null else String(value)


static func _npc_faction(fighter) -> String:
	if fighter is Dictionary:
		return String(fighter.get("faction", ""))
	if fighter == null:
		return ""
	var value = fighter.get("faction")
	return "" if value == null else String(value)
