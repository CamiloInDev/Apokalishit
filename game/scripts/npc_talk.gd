class_name NpcTalk
extends RefCounted
## Saludo de PNJ sobre el grafo de dialogo medido (M3, carril AW).
##
## QUE HACE
## --------
##   NpcTalk.greeting(fighter, seed, opts) -> Dictionary
##       Elige un DIALOGUE activo con `Dialogue.pick` (determinista por PNJ,
##       faccion, relacion y semilla), toma su linea de entrada y devuelve los
##       ids, los recuentos, los NOMBRES de los enums medidos, las opciones y la
##       FRASE propia (`speech`, carril BH) que viste ese nodo.
##   NpcTalk.text_context(faction, relation, opts) -> String
##       El contexto del pack que toca: `greeting`/`threat` (por relacion) o
##       `trade`/`rumor`/`surrender`/`taunt` si el llamador lo declara.
##   NpcTalk.choices(line_id, world_state) -> Array
##       Salidas del nodo: id, tipo del nodo, tipo de objetivo (`target is
##       type`), nombres de condiciones/efectos, recuentos y si pasarian
##       `available`. Sin texto.
##   NpcTalk.available(line_id, world_state) -> Dictionary
##       Envuelve `Dialogue.available`: sin estado de mundo avisa
##       (`world_state_ausente`) y deja pasar.
##   NpcTalk.evaluate(line_id, world_state) -> Dictionary
##       La via MEDIDA (`Dialogue.evaluate_node`): condiciones con cuerpo leido,
##       `compare by`, booleanas, `who`/`target` y `target is type`.
##   NpcTalk.summary(greeting) -> String
##       La linea del HUD, con la frase REAL delante y el id del nodo al lado:
##       `P2-1 [berserkers]: «Baje la voz…» [linea 6071 · 2 cajas · 3
##       condiciones] -> opciones: 13806 | cond: DC_...`.
##       Sin frase (faccion del tema sin puente) cae al formato de ids de antes.
##   NpcTalk.apply_choice(line_id, choice_id, ctx) -> Dictionary
##       Avanza con `Dialogue.next` y aplica los efectos del nodo elegido con
##       `DialogueEffects.apply_node` (transaccional). `ctx` = {fighter, world,
##       relation, npc, player_faction}.
##
## LO QUE NO HACE
## --------------
##   * No pinta texto de Kenshi ni lo guarda: el JSON solo trae
##     `text: {pages, chars, hash}` y aqui se copia tal cual (ids y numeros).
##     La frase que se muestra sale del pack PROPIO (`world_text.json`, carril
##     BH): `speech` es la linea elegida y `text` sigue siendo solo metadatos.
##   * No inventa nombres de enum: los que no estan en `dialogue_enums.json`
##     quedan fuera de las listas ("" en `Dialogue.*_name`).
##   * No traduce una faccion medida a una del tema por capricho: usa el puente
##     declarado de `FactionProfile.MEASURED_FACTION` o `opts.text_faction`.
##   * No evalua condiciones sin cuerpo leido: `evaluate` las marca `sin_cuerpo`.
##   * No toca el combate: `arena_model.gd` solo lo llama al pulsar `T`.
##   * No aplica efectos: eso es `DialogueEffects` (`docs/m3-dialogo.md` §12);
##     `apply_choice` solo lo invoca y resume el resultado.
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
const EFFECTS := preload("res://scripts/dialogue_effects.gd")
const TEXT := preload("res://scripts/text_pack.gd")

## Claves que puede traer el nodo de texto: solo metadatos, nunca la frase.
const TEXT_KEYS := ["pages", "chars", "hash"]
## Ids de `dialogue.json` no pasan de 37 caracteres, pero un identificador de
## enum medido si: el mas largo es `DA_PLAYER_SURRENDER_MEMBER_DIFFERENT_RACE`
## (41). Por encima de esto solo van nuestros propios mensajes (`warning`,
## `note`), que no son texto del juego.
const MAX_ID_LENGTH := 48
## Cuantos nombres de enum caben en la linea del HUD antes de resumir.
const MAX_NAMES_IN_HUD := 3


# --- Saludo ------------------------------------------------------------------

## Saludo de `fighter` con `seed`. `opts` (todo opcional):
##   faction        id de `factions.json` del PNJ ("" = universal)
##   player_faction id de la faccion del jugador, para derivar la relacion
##   relation       entero explicito (manda sobre `player_faction`)
##   npc            id del PNJ para el hash (por defecto `fighter.label`)
##   world_state    dict de `Dialogue.available` (si no viene, se avisa)
##   text_faction   faccion del TEMA para el pack (si no, puente medido->tema)
##   text_context   fuerza el contexto del pack (greeting/threat/trade/...)
##   trade          true -> contexto `trade` (vendedor, trueque)
##   rumor          true -> contexto `rumor`; `surrender`/`taunt` igual
##   player_name    relleno de `{player}` (defecto: "forastero")
##   town           relleno de `{town}`; `rival_name` de `{faction}`; `item` de
##                  `{item}`; `text_ctx` = dict extra con esos cuatro huecos
##
## Devuelve `{ok, npc, faction, relation, relation_source, seed, dialogue,
## line, speaker, speaker_name, text, conditions, condition_names, effects,
## effect_names, target_type, target_type_name, world_state_refs, choices,
## available, candidates, weight, for_enemies, speech, speech_context,
## speech_faction, speech_id, speech_ok, speech_missing, speech_note, note}`.
## Los ids son los del volcado (`strid-sufijo.mod`); `text` solo
## `{pages, chars, hash}`; `speech` es la frase PROPIA del pack y los
## `*_name` son los enums medidos (`Dialogue.condition_name` y compania).
static func greeting(fighter, seed := 0, opts := {}) -> Dictionary:
	var options: Dictionary = opts if opts is Dictionary else {}
	var out := {
		"ok": false, "npc": "", "faction": "", "relation": 0,
		"relation_source": "", "seed": int(seed), "dialogue": "", "line": "",
		"speaker": -1, "speaker_name": "", "text": {}, "conditions": 0,
		"condition_names": [], "effects": 0, "effect_names": [],
		"target_type": 0, "target_type_name": "",
		"world_state_refs": 0, "choices": [], "available": {},
		"candidates": 0, "weight": 0.0, "for_enemies": false, "note": "",
		"speech": "", "speech_context": "", "speech_faction": "",
		"speech_id": "", "speech_ok": false, "speech_missing": [],
		"speech_note": "",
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
	out["speaker_name"] = DLG.speaker_name(out["speaker"])
	out["text"] = _text_meta(line_id)
	out["conditions"] = DLG.conditions(line_id).size()
	out["condition_names"] = _names("condition", line_id, "conditions")
	out["effects"] = DLG.effects(line_id).size()
	out["effect_names"] = _names("action", line_id, "effects")
	var target_type := int(DLG.line(line_id).get("target_is_type", 0))
	out["target_type"] = target_type
	out["target_type_name"] = DLG.target_type_name(target_type)
	out["world_state_refs"] = DLG.world_state_refs(line_id).size()
	out["choices"] = DLG.choices(line_id).duplicate()
	out["available"] = available(line_id, options.get("world_state", {}))
	out["note"] = "saludo elegido por Dialogue.pick"
	# La FRASE la pone el pack propio (carril BH): el nodo medido manda el id y
	# el contexto de la relacion; aqui solo se elige la linea.
	var speech := _speech(faction, relation, int(seed), options)
	for key in speech:
		out[String(key)] = speech[key]
	return out


## Contexto del pack que toca. Prioridad: `opts.text_context` explicito; luego
## los interruptores `trade`/`rumor`/`surrender`/`taunt`; si no, por relacion:
## `relation < 0` = `threat`, el resto = `greeting`. La regla es del contrato
## (§5 de `docs/m3-texto.md`) y no adivina mas de lo que el llamador declara.
static func text_context(faction: String, relation: int, opts := {}) -> String:
	var options: Dictionary = opts if opts is Dictionary else {}
	var forced := String(options.get("text_context", ""))
	if forced != "":
		return forced
	for key in ["trade", "rumor", "surrender", "taunt"]:
		if bool(options.get(key, false)):
			return String(key)
	return "threat" if int(relation) < 0 else "greeting"


## Frase del pack para el saludo: `{speech, speech_context, speech_faction,
## speech_id, speech_ok, speech_missing, speech_note}`. Sin faccion del tema
## resuelta no se inventa texto: `speech` queda "" y la nota lo dice.
static func _speech(faction: String, relation: int, seed: int,
		options: Dictionary) -> Dictionary:
	var out := {"speech": "", "speech_context": "", "speech_faction": "",
			"speech_id": "", "speech_ok": false, "speech_missing": [],
			"speech_note": ""}
	var text_faction := String(options.get("text_faction", ""))
	if text_faction == "":
		text_faction = TEXT.resolve_faction(faction)
	out["speech_faction"] = text_faction
	if text_faction == "":
		out["speech_note"] = "sin_faccion_del_tema"
		return out
	var context := text_context(faction, relation, options)
	out["speech_context"] = context
	var filled := TEXT.line(text_faction, context, seed, _text_ctx(options))
	out["speech_ok"] = bool(filled.get("ok", false))
	out["speech"] = String(filled.get("text", ""))
	out["speech_id"] = String(filled.get("id", ""))
	out["speech_missing"] = filled.get("missing", [])
	out["speech_note"] = String(filled.get("note", ""))
	return out


## Relleno de los cuatro huecos: `opts.text_ctx` y los atajos `player_name`,
## `town`, `rival_name`, `item`. TextPack pone los defectos neutros.
static func _text_ctx(options: Dictionary) -> Dictionary:
	var ctx := {}
	var extra = options.get("text_ctx", {})
	if extra is Dictionary:
		for key in extra:
			ctx[String(key)] = String(extra[key])
	var shortcuts := {"player": "player_name", "town": "town",
			"faction": "rival_name", "item": "item"}
	for key in shortcuts:
		var value := String(options.get(shortcuts[key], ""))
		if value != "" and not ctx.has(String(key)):
			ctx[String(key)] = value
	return ctx


# --- Opciones ----------------------------------------------------------------

## Salidas del nodo `line_id`, en el orden del FCS, sin texto. Cada entrada:
## `{id, kind, exists, chance, conditions, condition_names, effects,
##   effect_names, target_type, target_type_name, speaker_name, pages, chars,
##   world_state_refs, available_ok, warning}`.
## Los `*_name` son los enums medidos; los valores crudos los da
## `Dialogue.resolved_conditions(id)`.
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
				"conditions": 0, "condition_names": [], "effects": 0,
				"effect_names": [], "target_type": 0, "target_type_name": "",
				"speaker_name": "", "pages": 0, "chars": 0,
				"world_state_refs": 0, "available_ok": false,
				"warning": "nodo_desconocido",
			})
			continue
		var step: Dictionary = DLG.next(line_id, target)
		var av: Dictionary = DLG.available(target, ws)
		var meta := _text_meta(target)
		var target_type := int(entry.get("target_is_type", 0))
		out.append({
			"id": target,
			"kind": DLG.node_kind(target),
			"exists": true,
			"chance": int(step.get("chance", 100)),
			"conditions": DLG.conditions(target).size(),
			"condition_names": _names("condition", target, "conditions"),
			"effects": DLG.effects(target).size(),
			"effect_names": _names("action", target, "effects"),
			"target_type": target_type,
			"target_type_name": DLG.target_type_name(target_type),
			"speaker_name": DLG.speaker_name(DLG.speaker(target)),
			"pages": int(meta.get("pages", 0)),
			"chars": int(meta.get("chars", 0)),
			"world_state_refs": DLG.world_state_refs(target).size(),
			"available_ok": bool(av.get("ok", false)),
			"warning": String(av.get("warning", "")),
		})
	return out


# --- Elegir y aplicar --------------------------------------------------------

## Aplica la opcion `choice_id` de `line_id`. `choice_id` puede ser el id de la
## salida (String), su indice (int) o "" (la primera). Devuelve:
##   `{ok, line, choice, next, end, effects, applied, skipped, failed, changes,
##     summary, note}`.
## Los efectos del nodo DESTINO se aplican con `DialogueEffects.apply_node` en
## una transaccion; si alguno falla, no se muta nada y `ok = false` (pero el
## grafo `next` se informa igual). Un `world.dialogue_locked` bloquea la
## eleccion (`DA_LOCK_THIS_DIALOG`).
static func apply_choice(line_id: String, choice_id = "", ctx := {}) -> Dictionary:
	var context: Dictionary = ctx if ctx is Dictionary else {}
	var out := {
		"ok": false, "line": line_id, "choice": "", "next": "", "end": false,
		"effects": 0, "applied": [], "skipped": [], "failed": [], "changes": [],
		"summary": "efectos: -", "note": "",
	}
	var world = context.get("world", null)
	if world is Dictionary and bool(world.get("dialogue_locked", false)):
		out["note"] = "dialogo_bloqueado: DA_LOCK_THIS_DIALOG ya se aplico"
		out["summary"] = _effects_line(out)
		return out
	if DLG.node(line_id).is_empty():
		out["note"] = "linea_desconocida"
		out["summary"] = _effects_line(out)
		return out
	var options: Array = DLG.choices(line_id)
	var picked := ""
	if choice_id is int or choice_id is float:
		var index := int(choice_id)
		if index >= 0 and index < options.size():
			picked = String(options[index])
	elif choice_id is String:
		var text := String(choice_id)
		if text == "" and not options.is_empty():
			picked = String(options[0])
		elif options.has(text):
			picked = text
	if picked == "":
		out["note"] = "opcion_desconocida"
		out["summary"] = _effects_line(out)
		return out
	out["choice"] = picked
	var step: Dictionary = DLG.next(line_id, picked)
	if step.is_empty():
		out["note"] = "enlace_desconocido"
		out["summary"] = _effects_line(out)
		return out
	if bool(step.get("end", false)):
		out["ok"] = true
		out["end"] = true
		out["note"] = "fin del hilo"
		out["summary"] = "efectos: fin del hilo"
		return out
	var target := String(step.get("id", ""))
	out["next"] = target
	if DLG.node(target).is_empty():
		out["note"] = "siguiente_desconocido"
		out["summary"] = _effects_line(out)
		return out
	var result: Dictionary = EFFECTS.apply_node(target, context)
	out["effects"] = int(result.get("effects", 0))
	out["applied"] = result.get("applied", [])
	out["skipped"] = result.get("skipped", [])
	out["failed"] = result.get("failed", [])
	out["changes"] = result.get("changes", [])
	out["end"] = bool(result.get("end", false)) or DLG.choices(target).is_empty()
	out["ok"] = bool(result.get("ok", false))
	out["note"] = "efectos aplicados" if out["ok"] else String(
			result.get("note", "efectos_no_aplicados"))
	out["summary"] = _effects_line(out)
	return out


## Resumen de efectos de un resultado de `apply_choice` (o de
## `DialogueEffects.apply_node`). Sin texto del juego.
static func effects_summary(result) -> String:
	if not (result is Dictionary) or result.is_empty():
		return "efectos: -"
	if result.has("node") and not result.has("line"):
		return EFFECTS.summary(result)
	return _effects_line(result)


static func _effects_line(result: Dictionary) -> String:
	var applied = result.get("applied", [])
	var skipped = result.get("skipped", [])
	var failed = result.get("failed", [])
	if not (applied is Array):
		applied = []
	if not (skipped is Array):
		skipped = []
	if not (failed is Array):
		failed = []
	var names := []
	for plan in applied:
		if plan is Dictionary:
			var name := String(plan.get("name", plan.get("action", "")))
			if name != "":
				names.append(name)
	var line := "efectos: %d aplicado(s), %d omitido(s), %d fallo(s)" % [
		applied.size(), skipped.size(), failed.size(),
	]
	if not names.is_empty():
		line += " | " + ", ".join(names)
	if bool(result.get("end", false)):
		line += " | fin"
	return line


# --- Evaluacion medida -------------------------------------------------------

## La via MEDIDA (`Dialogue.evaluate_node`): cada condicion con su nombre, su
## tipo (`bool`/`number`), `compare_by`, `who` y veredicto; mas el gate
## `target is type`. Sin estado de mundo las condiciones quedan `sin_estado`
## (no se inventan).
static func evaluate(line_id: String, world_state = {}) -> Dictionary:
	var ws: Dictionary = world_state if world_state is Dictionary else {}
	return DLG.evaluate_node(line_id, ws)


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
## `P2-1 [berserkers]: linea 6071 (2 cajas, 3 condiciones) -> opciones: 13806
##  | cond: DC_PERSONALITY_TAG, DC_I_HATE_THIS_GUY`.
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
	var node_id := short_id(String(greeting_data.get("line", "")))
	var speech := String(greeting_data.get("speech", ""))
	var line := ""
	if speech != "":
		line = "%s [%s]: «%s»  [linea %s · %d cajas · %d condiciones] -> opciones: %s" % [
			String(greeting_data.get("npc", "")),
			String(greeting_data.get("faction", "")),
			speech, node_id, int(text.get("pages", 0)),
			int(greeting_data.get("conditions", 0)), options_text,
		]
	else:
		line = "%s [%s]: linea %s (%d cajas, %d condiciones) -> opciones: %s" % [
			String(greeting_data.get("npc", "")),
			String(greeting_data.get("faction", "")),
			node_id, int(text.get("pages", 0)),
			int(greeting_data.get("conditions", 0)), options_text,
		]
	var named := []
	var condition_names = greeting_data.get("condition_names", [])
	if condition_names is Array and not condition_names.is_empty():
		named.append("cond: " + _name_list(condition_names))
	var effect_names = greeting_data.get("effect_names", [])
	if effect_names is Array and not effect_names.is_empty():
		named.append("accion: " + _name_list(effect_names))
	if not named.is_empty():
		line += " | " + " | ".join(named)
	return line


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


## Nombres del enum medido para las condiciones (`kind` = "condition") o los
## efectos (`kind` = "action") de un nodo. Lo que no resuelve no se lista.
static func _names(kind: String, node_id: String, field: String) -> Array:
	var out := []
	var entries: Array = DLG.conditions(node_id) if field == "conditions" \
			else DLG.effects(node_id)
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var action_id := String(entry.get("action", ""))
		if action_id == "":
			continue
		var data: Dictionary = DLG.condition(action_id) if kind == "condition" \
				else DLG.effect(action_id)
		var name := DLG.enum_name(kind, int(data.get("name", -1)))
		if name != "":
			out.append(name)
	return out


## Lista corta para el HUD: hasta `MAX_NAMES_IN_HUD` nombres y "+N".
static func _name_list(names: Array) -> String:
	var out := []
	for i in names.size():
		if i >= MAX_NAMES_IN_HUD:
			out.append("+%d" % (names.size() - MAX_NAMES_IN_HUD))
			break
		out.append(String(names[i]))
	return ", ".join(out)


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
