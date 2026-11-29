class_name DialogueEffects
extends RefCounted
## Efectos de dialogo M3 (carril AY): aplica lo que el volcado permite aplicar.
##
## QUE HACE
## --------
##   DialogueEffects.apply(action, ctx) -> Dictionary
##       Aplica UN efecto. `action` puede ser:
##         * un Dictionary de `Dialogue.effects(id)`: `{action: <id>, params: [...]}`
##         * un Dictionary de `Dialogue.refs(id)["give_item"]` con `ref`:
##           `{ref: "give_item", id: "bread", params: [3]}`
##         * el id de la accion (String), su nombre de enum (`"DA_TAKE_MONEY"`)
##           o su entero de enum (8).
##       Devuelve `{ok, action, name, kind, applied, reason, changes, end,
##       evidence, note}`. Si no hay cuerpo medido o no hay modelo, `ok = false`
##       y NO muta nada.
##   DialogueEffects.apply_node(node_id, ctx) -> Dictionary
##       Aplica los `effects` del nodo y sus refs de linea (`give_item`,
##       `change_relations`) en UNA transaccion: se planifica todo, y si algo
##       falla no se aplica nada. Las acciones con cuerpo medido pero sin sistema
##       en nuestro juego (`DA_ATTACK_CHASE_FOREVER`, `DA_TRADE`, ...) se OMITEN
##       y se informan en `skipped`; las desconocidas abortan la transaccion.
##   DialogueEffects.treat(ctx, item_id, part := "") -> Dictionary
##       Cura con un item real del inventario (`Fighter.apply_treatment`) y gasta
##       UNA unidad. No hay accion de curar en los 60 nombres del enum: esto es
##       la primitiva para el guion propio, no una accion del volcado.
##   DialogueEffects.summary(result) -> String
##       Una linea para el HUD: `efectos: 1 aplicado, 2 omitidos | ...`.
##   DialogueEffects.modeled_actions() / action_evidence(id) -> Dictionary/String
##       La tabla de lo cableado y su evidencia.
##
## `ctx`
## -----
##   fighter        Fighter del jugador (inventario, tratamiento).
##   world          Dictionary mutable: `faction_relations` ({"a|b": -100..100},
##                  la forma de `GameState`), `money`, `dialogue_locked`.
##   player_faction id de la faccion del jugador (para `change_relations`).
##   npc            Fighter / Dictionary / id del PNJ (informativo).
##   speaker        `TalkerEnum` del nodo (0 = T_ME, 1 = T_TARGET). `apply_node`
##                  lo toma de `Dialogue.speaker(node_id)`.
##   relation_refs  lista de `refs.change_relations` de la linea; `apply_node` la
##                  pone sola y `DA_AFFECT_RELATIONS` la necesita para saber que
##                  facciones cambia.
##   relation       la relacion de entrada (informativa; no se muta aqui).
##
## MEDIDO vs DERIVADO
## ------------------
## Medido: ids y nombres de accion (`dialogue_enums.json`), `params` de los
## efectos, refs de linea (`ref.give item`, `ref.change relations`) y la escala
## de relacion de `Faction` (-100..100).
## Derivado (marcado en `evidence`): que `ref.give item` entregue al hablante y
## `ref.change relations` cambie la pareja faccion|jugador; el punto de
## aplicacion en runtime no se ha decompilado. El dinero y el bloqueo de dialogo
## no existen aun en el modelo de partida (`GameState` solo guarda
## `faction_relations` y `town_state`).
##
## LO QUE NO HACE
## --------------
##   * No inventa semantica: sin cuerpo medido -> `sin_cuerpo`; con cuerpo pero
##     sin sistema en el juego -> `sin_modelo`; id que no resuelve -> `desconocida`.
##   * No pinta ni devuelve texto de Kenshi.
##   * No toca `fighter.gd`: usa su API publica (`pick_up`, `is_known_item`,
##     `inventory_count`, `apply_treatment`, `_take_one` como helper existente).
##   * No modifica `game/data/`: solo lee `dialogue.json` y `dialogue_enums.json`
##     a traves de `Dialogue`.

const DLG := preload("res://scripts/dialogue.gd")
const FACTION := preload("res://scripts/faction.gd")

## Escala de la relacion de faccion (`Faction`, `GameState._clean_relations`).
const RELATION_MIN := -100
const RELATION_MAX := 100
## `TalkerEnum` (docs/m3-dialogo-ghidra.md §6).
const TALKER_ME := 0
const TALKER_TARGET := 1

## Acciones SIN cuerpo leido en el binario (docs/m3-dialogo-ghidra.md §9.3.3).
const SIN_CUERPO := [22, 26, 27, 31, 44, 45, 46, 50, 51]

## Lo que SI se aplica, con su evidencia. `needs` es lo que el ctx tiene que dar.
const MODELED := {
	4: {
		"name": "DA_AFFECT_RELATIONS",
		"needs": ["world.faction_relations", "player_faction", "refs.change_relations"],
		"evidence": ("docs/m3-dialogo-ghidra.md §5: 4 llama al metodo de relaciones "
				+ "del objeto de faccion; las facciones y su delta vienen de "
				+ "`ref.change relations` (faccion + params con signo)"),
	},
	8: {
		"name": "DA_TAKE_MONEY",
		"needs": ["world.money"],
		"evidence": ("docs/m3-dialogo-ghidra.md §5: 8 avisa del importe y toca "
				+ "el dinero; params[0] = importe (50..75000 en el volcado)"),
	},
	9: {
		"name": "DA_GIVE_MONEY",
		"needs": ["world.money"],
		"evidence": ("docs/m3-dialogo-ghidra.md §5: 9 suma/resta el mismo campo "
				+ "de dinero que DC_PLAYERMONEY; params[0] = importe"),
	},
	36: {
		"name": "DA_LOCK_THIS_DIALOG",
		"needs": ["world"],
		"evidence": ("docs/m3-dialogo-ghidra.md §5: 36 bloquea la conversacion "
				+ "en curso (244 usos, 234 sin parametros)"),
	},
	59: {
		"name": "DA_END",
		"needs": [],
		"evidence": ("centinela del enum (docs §5); 0 usos en el volcado: el fin "
				+ "real del hilo es el grafo (`Dialogue.next` -> end)"),
	},
}

## Refs de linea que se aplican. Evidencia: campo del FCS + constructor.
const MODELED_REFS := {
	"give_item": ("ref.give item (DIALOGUE_LINE; presente en los mods, "
			+ "materializado por el constructor 0x14067B070): params[0] = cantidad. "
			+ "Direccion derivada del hablante: T_ME entrega al jugador, "
			+ "T_TARGET recibe del jugador"),
	"change_relations": ("ref.change relations (DIALOGUE_LINE; leido por "
			+ "FUN_14067D260): cada entrada = faccion + params[0] con signo "
			+ "(-100..200 en el volcado); se aplica a la pareja con la faccion "
			+ "del jugador y se recorta a -100..100"),
}


# --- API ---------------------------------------------------------------------

## Aplica UN efecto. Ver la cabecera para las formas de `action`.
static func apply(action, ctx := {}) -> Dictionary:
	var context: Dictionary = ctx if ctx is Dictionary else {}
	var out := {
		"ok": false, "action": "", "name": "", "kind": "", "applied": false,
		"reason": "", "changes": [], "end": false, "evidence": "", "note": "",
	}
	var sandbox := _sandbox(context)
	var plan := _plan(action, context, sandbox)
	out["action"] = String(plan.get("action", ""))
	out["name"] = String(plan.get("name", ""))
	out["kind"] = String(plan.get("kind", ""))
	out["reason"] = String(plan.get("reason", ""))
	out["evidence"] = String(plan.get("evidence", ""))
	if plan.get("status", "fail") != "apply":
		out["note"] = _reason_note(out["reason"])
		return out
	var committed := _commit(plan.get("mutations", []), context)
	out["ok"] = bool(committed.get("ok", false))
	out["applied"] = out["ok"]
	out["changes"] = plan.get("changes", []) if out["ok"] else []
	out["reason"] = String(committed.get("reason", ""))
	out["end"] = bool(plan.get("end", false))
	return out


## Aplica los efectos + refs de linea de un nodo, en una transaccion.
static func apply_node(node_id: String, ctx := {}) -> Dictionary:
	var context: Dictionary = ctx if ctx is Dictionary else {}
	var out := {
		"ok": false, "node": node_id, "exists": false, "effects": 0,
		"applied": [], "skipped": [], "failed": [], "changes": [],
		"end": false, "reason": "", "summary": "", "note": "",
	}
	var entry := DLG.node(node_id)
	if entry.is_empty():
		out["note"] = "nodo_desconocido"
		out["summary"] = summary(out)
		return out
	out["exists"] = true
	var refs: Dictionary = DLG.refs(node_id)
	var speaker := DLG.speaker(node_id)
	var relation_refs: Array = refs.get("change_relations", []) \
			if refs.get("change_relations", []) is Array else []
	var give_refs: Array = refs.get("give_item", []) \
			if refs.get("give_item", []) is Array else []
	var local := context.duplicate()
	local["speaker"] = speaker
	local["relation_refs"] = relation_refs
	var sandbox := _sandbox(local)
	var state := {"plans": [], "skipped": [], "mutations": [], "failed": [],
			"changes": [], "end": false}

	for effect in DLG.effects(node_id):
		if not (effect is Dictionary):
			continue
		# Si la linea declara sus facciones, el parametro de DA_AFFECT_RELATIONS
		# es el espejo de la magnitud: se aplican los refs, no el parametro.
		# Se decide ANTES de planificar para no tocar dos veces el sandbox.
		if _effect_name(effect) == "DA_AFFECT_RELATIONS" \
				and not relation_refs.is_empty():
			_collect(state, _skip({
				"status": "fail", "action": String(effect.get("action", "")),
				"name": "DA_AFFECT_RELATIONS", "kind": "action",
				"reason": "", "mutations": [], "end": false, "evidence": "",
			}, "delegado_a_refs"))
			continue
		_collect(state, _plan(effect, local, sandbox))

	for item_ref in give_refs:
		if item_ref is Dictionary:
			var ref_action: Dictionary = item_ref.duplicate()
			ref_action["ref"] = "give_item"
			_collect(state, _plan(ref_action, local, sandbox))
	if not relation_refs.is_empty():
		_collect(state, _plan({
			"ref": "change_relations", "params": [],
			"entries": relation_refs,
		}, local, sandbox))

	out["effects"] = DLG.effects(node_id).size()
	out["applied"] = state["plans"]
	out["skipped"] = state["skipped"]
	out["failed"] = state["failed"]
	var failures: Array = state["failed"]
	if not failures.is_empty():
		var first: Dictionary = failures[0]
		out["reason"] = String(first.get("reason", ""))
		out["note"] = "%s: %s" % [String(first.get("name", "")),
				_reason_note(String(first.get("reason", "")))]
		out["summary"] = summary(out)
		return out
	var committed := _commit(state["mutations"], local)
	out["ok"] = bool(committed.get("ok", false))
	out["changes"] = state["changes"]
	out["reason"] = String(committed.get("reason", ""))
	out["end"] = bool(state.get("end", false))
	if not out["ok"]:
		out["note"] = _reason_note(out["reason"])
	else:
		out["note"] = "efectos aplicados"
	out["summary"] = summary(out)
	return out


## Cura con un item real del inventario y gasta UNA unidad.
##
## No hay accion `DA_HEAL`/`DA_BANDAGE` en los 60 nombres: esto NO es un efecto
## del volcado, es la primitiva que usara el guion propio. Si el tratamiento
## falla, el item NO se gasta (la comprobacion va antes).
static func treat(ctx := {}, item_id := "", part := "") -> Dictionary:
	var context: Dictionary = ctx if ctx is Dictionary else {}
	var out := {
		"ok": false, "item_id": String(item_id), "kind": "", "part": String(part),
		"consumed": false, "damage_before": 0.0, "damage_after": 0.0,
		"healed": 0.0, "reason": "", "treatment": {},
	}
	var fighter = context.get("fighter", null)
	if fighter == null or not (fighter is Object) \
			or not fighter.has_method("apply_treatment") \
			or not fighter.has_method("inventory_count"):
		out["reason"] = "sin_luchador"
		return out
	if String(item_id) == "":
		out["reason"] = "item_vacio"
		return out
	if int(fighter.inventory_count(item_id)) <= 0:
		out["reason"] = "sin_item"
		return out
	var item: Dictionary = fighter.item_by_id(item_id) if fighter.has_method("item_by_id") else {}
	var kind := String(fighter.treatment_kind(item_id, item)) \
			if fighter.has_method("treatment_kind") else ""
	if kind == "":
		out["reason"] = "no_es_tratamiento"
		return out
	out["kind"] = kind
	var before := float(fighter.part_damage.get(part, 0.0)) if part != "" else 0.0
	var treatment: Dictionary = fighter.apply_treatment(item_id, part)
	out["treatment"] = treatment
	if not bool(treatment.get("ok", false)):
		out["reason"] = "tratamiento_fallido"
		out["error"] = String(treatment.get("error", ""))
		return out
	# El modelo actual no lleva cargos por item: una accion = una unidad.
	var consumed := bool(fighter._take_one(item_id))
	out["consumed"] = consumed
	out["ok"] = consumed
	if not consumed:
		out["reason"] = "sin_item"
		return out
	out["part"] = String(treatment.get("part", part))
	var after := float(fighter.part_damage.get(out["part"], 0.0)) \
			if String(out["part"]) != "" else 0.0
	out["damage_before"] = before if String(out["part"]) == "" else float(
			treatment.get("part_before", before))
	out["damage_after"] = after
	out["healed"] = float(treatment.get("healed", 0.0))
	return out


## Tabla de acciones cableadas (copia; no se muta).
static func modeled_actions() -> Dictionary:
	return MODELED.duplicate(true)


## Evidencia de una accion (por nombre de enum, id de enum o nombre del id).
static func action_evidence(action) -> String:
	var name := ""
	if action is int or action is float:
		name = DLG.action_name(int(action))
	elif action is String:
		name = DLG.action_name(DLG.enum_value("action", String(action)))
		if name == "":
			name = DLG.action_name(int(DLG.effect(String(action)).get("name", -1)))
	for value in MODELED:
		if String((MODELED[value] as Dictionary).get("name", "")) == name:
			return String((MODELED[value] as Dictionary).get("evidence", ""))
	return ""


## Una linea de HUD, sin texto del juego.
static func summary(result) -> String:
	if not (result is Dictionary) or result.is_empty():
		return "efectos: -"
	var applied = result.get("applied", [])
	if result.has("node") and applied is Array:
		var skipped: Array = result.get("skipped", [])
		var failed: Array = result.get("failed", [])
		var names := []
		for plan in applied:
			if plan is Dictionary:
				names.append(String(plan.get("name", plan.get("action", ""))))
		var line := "efectos: %d aplicado(s), %d omitido(s), %d fallo(s)" % [
			applied.size(), skipped.size(), failed.size(),
		]
		if not names.is_empty():
			line += " | " + ", ".join(names)
		if bool(result.get("end", false)):
			line += " | fin"
		return line
	# Resultado de `apply()`.
	var action_name := String(result.get("name", result.get("action", "")))
	if action_name == "":
		action_name = "accion"
	if bool(result.get("ok", false)):
		var changes: Array = result.get("changes", [])
		var detail := _changes_text(changes)
		return "efecto: %s ok%s" % [action_name, "" if detail == "" else " (" + detail + ")"]
	var reason := String(result.get("reason", "sin_modelo"))
	return "efecto: %s no aplicado (%s)" % [action_name, reason]


# --- Planificacion -----------------------------------------------------------

## Estado de trabajo: se planifica sobre copias y solo se commitea si TODO vale.
static func _sandbox(ctx: Dictionary) -> Dictionary:
	var world = ctx.get("world", null)
	var fighter = ctx.get("fighter", null)
	var relations := {}
	var money = null
	if world is Dictionary:
		var raw_rel = world.get("faction_relations", {})
		if raw_rel is Dictionary:
			for key in raw_rel:
				relations[String(key)] = int(raw_rel[key])
		var raw_money = world.get("money", null)
		if raw_money is int or raw_money is float:
			money = float(raw_money)
	var inventory := {}
	if fighter != null and fighter is Object and fighter.has_method("inventory_count"):
		for item_id in fighter.inventory:
			inventory[String(item_id)] = int(fighter.inventory[item_id])
	return {
		"relations": relations, "money": money, "inventory": inventory,
	}


static func _plan(action, ctx: Dictionary, sandbox: Dictionary) -> Dictionary:
	if action is Dictionary:
		if action.has("ref"):
			return _plan_ref(action, ctx, sandbox)
		var raw_action = action.get("action", null)
		var action_id := "" if raw_action == null else String(raw_action)
		var params: Array = action.get("params", []) if action.get("params", []) is Array else []
		return _plan_effect(action_id, params, ctx, sandbox)
	if action is int or action is float:
		return _plan_enum(int(action), [], ctx, sandbox)
	if action is String:
		var text := String(action)
		if text == "":
			return _fail_plan("", "", "desconocida")
		var enum_value := DLG.enum_value("action", text)
		if enum_value >= 0:
			return _plan_enum(enum_value, [], ctx, sandbox)
		return _plan_effect(text, [], ctx, sandbox)
	return _fail_plan("", "", "forma_de_accion_no_reconocida")


static func _plan_effect(action_id: String, params: Array, ctx: Dictionary,
		sandbox: Dictionary) -> Dictionary:
	var data: Dictionary = DLG.action(action_id)
	if data.is_empty():
		return _fail_plan(action_id, "", "desconocida")
	var name_id := int(data.get("action", {}).get("name", -1))
	return _plan_enum(name_id, params, ctx, sandbox, action_id)


static func _plan_enum(name_id: int, params: Array, ctx: Dictionary,
		sandbox: Dictionary, action_id := "") -> Dictionary:
	var action_name := DLG.action_name(name_id)
	var base := {
		"status": "fail", "action": action_id, "name": action_name, "kind": "action",
		"reason": "", "mutations": [], "end": false, "evidence": "",
	}
	if name_id < 0 or action_name == "":
		base["reason"] = "desconocida"
		return base
	base["evidence"] = _evidence(name_id)
	if name_id == 0:
		return _skip(base, "descartada_por_el_constructor")
	if name_id in SIN_CUERPO:
		return _skip(base, "sin_cuerpo")
	if not MODELED.has(name_id):
		return _skip(base, "sin_modelo")
	match name_id:
		4:
			var refs: Array = ctx.get("relation_refs", [])
			if refs.is_empty():
				return _skip(base, "destino_no_declarado")
			return _plan_relations(refs, ctx, sandbox, base)
		8:
			return _plan_money(-1, params, sandbox, base)
		9:
			return _plan_money(1, params, sandbox, base)
		36:
			if not (ctx.get("world", null) is Dictionary):
				return _fail_plan(action_id, action_name, "sin_mundo")
			base["status"] = "apply"
			base["mutations"] = [{"type": "lock"}]
			return base
		59:
			base["status"] = "apply"
			base["end"] = true
			return base
	return _skip(base, "sin_modelo")


static func _plan_ref(action: Dictionary, ctx: Dictionary,
		sandbox: Dictionary) -> Dictionary:
	var ref := String(action.get("ref", ""))
	var base := {
		"status": "fail", "action": ref, "name": ref, "kind": "ref",
		"reason": "", "mutations": [], "end": false, "evidence": "",
	}
	if not MODELED_REFS.has(ref):
		base["reason"] = "ref_desconocida"
		return base
	base["evidence"] = String(MODELED_REFS[ref])
	if ref == "give_item":
		return _plan_give_item(action, ctx, sandbox, base)
	if ref == "change_relations":
		var entries: Array = action.get("entries", [])
		if entries.is_empty():
			return _skip(base, "sin_facciones")
		return _plan_relations(entries, ctx, sandbox, base)
	return _skip(base, "ref_sin_modelo")


static func _plan_give_item(action: Dictionary, ctx: Dictionary,
		sandbox: Dictionary, base: Dictionary) -> Dictionary:
	var fighter = ctx.get("fighter", null)
	if fighter == null or not (fighter is Object) \
			or not fighter.has_method("inventory_count"):
		base["reason"] = "sin_luchador"
		return base
	var raw_id = action.get("id", null)
	var item_id := "" if raw_id == null else String(raw_id)
	if item_id == "":
		base["reason"] = "item_no_resuelto"
		return base
	var params: Array = action.get("params", []) if action.get("params", []) is Array else []
	var qty := 1
	if not params.is_empty():
		qty = int(params[0])
	if qty < 1:
		base["reason"] = "cantidad_invalida"
		return base
	var speaker := int(ctx.get("speaker", -1))
	base["speaker"] = speaker
	if speaker != TALKER_ME and speaker != TALKER_TARGET:
		base["reason"] = "hablante_no_modelado"
		return base
	if speaker == TALKER_ME:
		if fighter.has_method("is_known_item") and not bool(fighter.is_known_item(item_id)):
			base["reason"] = "item_desconocido"
			return base
		var have := int((sandbox["inventory"] as Dictionary).get(item_id, 0))
		(sandbox["inventory"] as Dictionary)[item_id] = have + qty
		base["status"] = "apply"
		base["mutations"] = [{
			"type": "inventory_add", "id": item_id, "qty": qty,
			"before": have, "after": have + qty,
		}]
		base["changes"] = [{"type": "item", "id": item_id, "qty": qty,
				"direction": "entra"}]
		return base
	var have_target := int((sandbox["inventory"] as Dictionary).get(item_id, 0))
	if have_target < qty:
		base["reason"] = "sin_item"
		return base
	(sandbox["inventory"] as Dictionary)[item_id] = have_target - qty
	base["status"] = "apply"
	base["mutations"] = [{
		"type": "inventory_take", "id": item_id, "qty": qty,
		"before": have_target, "after": have_target - qty,
	}]
	base["changes"] = [{"type": "item", "id": item_id, "qty": qty,
			"direction": "sale"}]
	return base


static func _plan_relations(entries: Array, ctx: Dictionary,
		sandbox: Dictionary, base: Dictionary) -> Dictionary:
	if not (ctx.get("world", null) is Dictionary):
		base["reason"] = "sin_mundo"
		return base
	var player := String(ctx.get("player_faction", ""))
	if player == "":
		base["reason"] = "sin_faccion_jugador"
		return base
	var mutations := []
	var changes := []
	for entry in entries:
		if not (entry is Dictionary):
			base["reason"] = "faccion_no_resuelta"
			return base
		var faction = entry.get("id", null)
		if faction == null or String(faction) == "":
			base["reason"] = "faccion_no_resuelta"
			return base
		var params: Array = entry.get("params", []) if entry.get("params", []) is Array else []
		if params.is_empty():
			base["reason"] = "sin_delta"
			return base
		var delta := int(params[0])
		var pair := _pair_key(String(faction), player)
		var before := int((sandbox["relations"] as Dictionary).get(pair, -9999))
		if before == -9999:
			before = FACTION.relation(String(faction), player)
		var after := clampi(before + delta, RELATION_MIN, RELATION_MAX)
		(sandbox["relations"] as Dictionary)[pair] = after
		mutations.append({"type": "relation", "pair": pair, "delta": delta,
				"before": before, "after": after,
				"clipped": after != before + delta, "faction": String(faction)})
		changes.append({"type": "relation", "pair": pair, "delta": delta,
				"before": before, "after": after,
				"clipped": after != before + delta})
	base["status"] = "apply"
	base["mutations"] = mutations
	base["changes"] = changes
	return base


static func _plan_money(sign: int, params: Array, sandbox: Dictionary,
		base: Dictionary) -> Dictionary:
	var amount := 0
	if params.is_empty():
		base["reason"] = "sin_importe"
		return base
	amount = int(params[0])
	if amount <= 0:
		base["reason"] = "importe_invalido"
		return base
	if sandbox["money"] == null:
		base["reason"] = "sin_dinero_en_el_mundo"
		return base
	var before := float(sandbox["money"])
	if sign < 0 and before < float(amount):
		base["reason"] = "sin_dinero"
		return base
	var after := before + float(sign * amount)
	sandbox["money"] = after
	base["status"] = "apply"
	base["mutations"] = [{"type": "money", "delta": sign * amount,
			"before": before, "after": after}]
	base["changes"] = [{"type": "money", "delta": sign * amount,
			"before": before, "after": after}]
	return base


# --- Commit ------------------------------------------------------------------

## Aplica las mutaciones ya validadas. No puede fallar si la planificacion fue
## completa; aun asi devuelve `ok = false` si el mundo desaparecio.
static func _commit(mutations: Array, ctx: Dictionary) -> Dictionary:
	var world = ctx.get("world", null)
	if not (world is Dictionary):
		world = null
	for mutation in mutations:
		if not (mutation is Dictionary):
			continue
		var kind := String(mutation.get("type", ""))
		if kind == "inventory_add":
			var fighter = ctx.get("fighter", null)
			if fighter == null or not (fighter is Object) \
					or not fighter.has_method("_add_to_inventory"):
				return {"ok": false, "reason": "sin_luchador", "changes": []}
			fighter._add_to_inventory(String(mutation["id"]), int(mutation["qty"]))
		elif kind == "inventory_take":
			var fighter = ctx.get("fighter", null)
			if fighter == null or not (fighter is Object) \
					or not fighter.has_method("_take_one"):
				return {"ok": false, "reason": "sin_luchador", "changes": []}
			for i in int(mutation["qty"]):
				if not bool(fighter._take_one(String(mutation["id"]))):
					return {"ok": false, "reason": "sin_item", "changes": []}
		elif kind == "relation":
			if world == null:
				return {"ok": false, "reason": "sin_mundo", "changes": []}
			var relations: Dictionary = world.get("faction_relations", {})
			if not (relations is Dictionary):
				relations = {}
			relations[String(mutation["pair"])] = int(mutation["after"])
			world["faction_relations"] = relations
		elif kind == "money":
			if world == null:
				return {"ok": false, "reason": "sin_mundo", "changes": []}
			world["money"] = int(round(float(mutation["after"])))
		elif kind == "lock":
			if world == null:
				return {"ok": false, "reason": "sin_mundo", "changes": []}
			world["dialogue_locked"] = true
	return {"ok": true, "reason": "", "changes": mutations}


static func _collect(state: Dictionary, plan: Dictionary) -> void:
	var status := String(plan.get("status", "fail"))
	var failures: Array = state["failed"]
	if status == "fail":
		failures.append(plan)
		return
	var skipped: Array = state["skipped"]
	if status == "skip":
		skipped.append(plan)
		return
	var plans: Array = state["plans"]
	plans.append(plan)
	var mutations: Array = state["mutations"]
	mutations.append_array(plan.get("mutations", []))
	var changes: Array = state["changes"]
	changes.append_array(plan.get("changes", []))
	if bool(plan.get("end", false)):
		state["end"] = true


# --- Utilidades --------------------------------------------------------------

static func _skip(plan: Dictionary, reason: String) -> Dictionary:
	var out := plan.duplicate(true)
	out["status"] = "skip"
	out["reason"] = reason
	out["mutations"] = []
	return out


static func _fail_plan(action_id: String, name: String, reason: String) -> Dictionary:
	return {
		"status": "fail", "action": action_id, "name": name, "kind": "",
		"reason": reason, "mutations": [], "end": false, "evidence": "",
	}


## Nombre medido de un efecto sin planificarlo (para decidir antes de tocar el
## sandbox).
static func _effect_name(effect: Dictionary) -> String:
	var action_id := String(effect.get("action", ""))
	if action_id == "":
		return ""
	return DLG.action_name(int(DLG.effect(action_id).get("name", -1)))


static func _evidence(name_id: int) -> String:
	if MODELED.has(name_id):
		return String((MODELED[name_id] as Dictionary).get("evidence", ""))
	return ""


static func _pair_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


static func _reason_note(reason: String) -> String:
	match reason:
		"desconocida":
			return "accion desconocida: no resuelve en dialogue_enums.json"
		"sin_cuerpo":
			return "accion sin cuerpo medido en el binario"
		"sin_modelo":
			return "accion con cuerpo medido pero sin sistema en este juego"
		"destino_no_declarado":
			return "DA_AFFECT_RELATIONS necesita las facciones de ref.change relations"
		"sin_faccion_jugador":
			return "falta ctx.player_faction"
		"sin_facciones":
			return "la linea no declara facciones"
		"sin_delta":
			return "la faccion no trae delta"
		"faccion_no_resuelta":
			return "faccion sin resolver en el volcado"
		"item_no_resuelto":
			return "item sin resolver en el volcado"
		"item_desconocido":
			return "item fuera de economy.json/weapons.json/armors.json"
		"sin_item":
			return "el inventario no tiene esa cantidad"
		"sin_luchador":
			return "falta ctx.fighter con inventario"
		"sin_dinero":
			return "el jugador no tiene ese dinero"
		"sin_dinero_en_el_mundo":
			return "ctx.world no modela money"
		"sin_importe":
			return "el efecto no trae importe"
		"importe_invalido":
			return "importe <= 0"
		"hablante_no_modelado":
			return "solo T_ME y T_TARGET tienen direccion medida"
		"descartada_por_el_constructor":
			return "DA_NONE: el constructor la descarta"
	return reason


static func _changes_text(changes: Array) -> String:
	var parts := []
	for change in changes:
		if not (change is Dictionary):
			continue
		var kind := String(change.get("type", ""))
		if kind == "money":
			parts.append("dinero %+d -> %d" % [int(change.get("delta", 0)),
					int(change.get("after", 0))])
		elif kind == "item":
			parts.append("%s x%d %s" % [String(change.get("id", "")),
					int(change.get("qty", 0)), String(change.get("direction", ""))])
		elif kind == "relation":
			parts.append("%s %+d -> %d" % [String(change.get("pair", "")),
					int(change.get("delta", 0)), int(change.get("after", 0))])
	return ", ".join(parts)
