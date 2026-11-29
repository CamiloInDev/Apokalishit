class_name Dialogue
extends RefCounted
## Grafo de dialogo de M3 (carril AI): lee `game/data/dialogue.json`.
##
## QUE HACE
## --------
##   Dialogue.line(id) / dialogue(id) / action(id) / package(id) / world_state(id)
##   Dialogue.choices(id) -> Array de ids de salida (respuestas / siguiente linea)
##   Dialogue.next(id, choice) -> Dictionary
##       choice: "" (primera), indice int o id String. Devuelve
##       {id, chance, kind, end, exists}; al final del hilo, {end: true}.
##   Dialogue.available(id, world_state) -> Dictionary
##       Evalua las condiciones CRUDAS de una linea/dialogo. Si el llamador no
##       pasa estado de mundo, avisa y deja pasar (es lo honesto: el
##       `WORLD_EVENT_STATE` del juego base no esta en el volcado).
##   Dialogue.pick(npc, faction, relation, seed) -> Dictionary
##       Elige un DIALOGUE determinista para una faccion y una relacion.
##   Dialogue.condition_name(n) / action_name(n) / speaker_name(n) /
##   target_type_name(n) / compare_name(n) -> String
##       Nombre del enum medido en Ghidra (`game/data/dialogue_enums.json`).
##       Desconocido -> "" (no se inventa ninguno).
##   Dialogue.evaluate(cond, world_state) -> Dictionary
##       Evalua UNA condicion con la semantica medida en el binario; las que no
##       tienen cuerpo leido devuelven `{evaluable: false, reason: "sin_cuerpo"}`.
##   Dialogue.evaluate_node(id, world_state) -> Dictionary
##       Todas las condiciones de un nodo + el gate `target is type`.
##   Dialogue.target_type_check(declarado, real, slave_state) -> Dictionary
##       Regla medida de `target is type` (0 = cualquiera; 6 = esclavo).
##
## LO QUE NO HACE
## --------------
##   * NO devuelve texto: el JSON solo trae `text: {pages, chars, hash}`. El
##     guion del juego es contenido de Kenshi y no se copia (repo publico).
##   * NO inventa nombres de enum: los que no estan en el medido quedan en "".
##   * NO evalua condiciones sin cuerpo leido: las marca `sin_cuerpo` en vez de
##     adivinar (docs/m3-dialogo-ghidra.md §9.3 lista cuales faltan).
##   * NO toca la arena, `fighter.gd`, `ai_director.gd` ni `world_map.gd`.
##
## MEDIDO vs DERIVADO (docs/m3-dialogo.md)
## ---------------------------------------
## Medido: ids, hablante, banderas, probabilidades, condiciones, efectos,
## enlaces `next`, referencias a faccion/raza/personaje/item/paquete, estado de
## mundo y recuentos. Derivado: el peso de `pick`, los recuentos del grafo y el
## hash del texto. Codigo del motor: cero.

const DATA_PATH := "res://data/dialogue.json"
const ENUMS_PATH := "res://data/dialogue_enums.json"

## Condiciones cuyo cuerpo se leyo en el binario (docs/m3-dialogo-ghidra.md §4):
## id -> "bool" | "number". El resto NO se evalua (fallback `sin_cuerpo`).
##   bool   -> el motor calcula un bool y lo compara con `value != 0`
##             (`compare by` no se usa).
##   number -> se compara con `compare by`: 0 ==, 1 <, 2 >.
const CONDITION_KIND := {
	0: "bool", 1: "number", 2: "number", 3: "number",
	7: "bool", 8: "bool",
	9: "bool", 10: "number", 11: "bool", 12: "number", 13: "number",
	14: "bool", 16: "bool", 18: "number", 19: "bool", 20: "bool",
	23: "bool", 24: "bool", 25: "bool", 26: "bool", 27: "bool",
	28: "bool", 29: "bool", 31: "bool", 36: "bool", 40: "number",
	47: "number", 48: "bool", 52: "bool", 53: "bool", 54: "bool",
	55: "bool", 56: "bool", 57: "bool", 58: "bool", 59: "bool",
	61: "bool", 62: "bool", 63: "bool", 64: "bool", 65: "bool",
	66: "number", 67: "bool", 70: "bool", 73: "number", 74: "number",
	75: "bool", 76: "bool", 78: "bool",
}

## Que lee cada condicion numerica (medido en `_checkCondition`).
const CONDITION_INPUT := {
	1: "relation", 2: "player_money", 3: "reputation", 10: "faction_rank",
	12: "player_tech_level", 13: "event_repeats", 18: "hours_since_last_seen",
	40: "bounty_perceived", 47: "bounty_actual", 66: "player_money",
	73: "town_level", 74: "town_level",
}

static var _data := {}
static var _lines := {}
static var _dialogues := {}
static var _actions := {}
static var _packages := {}
static var _word_swaps := {}
static var _world_states := {}
static var _loaded := false
static var _enums := {}
static var _enums_loaded := false


# --- Carga -------------------------------------------------------------------

static func _text(value) -> String:
	if value == null:
		return ""
	return str(value)


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("Dialogue: no se pudo abrir " + DATA_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("Dialogue: JSON invalido en " + DATA_PATH)
		return
	_data = parsed
	_lines = _index(_data.get("lines", []))
	_dialogues = _index(_data.get("dialogues", []))
	_actions = _index(_data.get("actions", []))
	_packages = _index(_data.get("packages", []))
	_word_swaps = _index(_data.get("word_swaps", []))
	_world_states = _index(_data.get("world_states", []))


static func _index(entries) -> Dictionary:
	var out := {}
	if not (entries is Array):
		return out
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var entry_id := _text(entry.get("id", ""))
		if entry_id != "":
			out[entry_id] = entry
	return out


## Solo para tests: vuelve a leer el JSON.
static func reload() -> void:
	_data = {}
	_lines = {}
	_dialogues = {}
	_actions = {}
	_packages = {}
	_word_swaps = {}
	_world_states = {}
	_loaded = false
	_enums = {}
	_enums_loaded = false


static func data() -> Dictionary:
	_load()
	return _data


static func meta() -> Dictionary:
	_load()
	var value = _data.get("meta", {})
	return value if value is Dictionary else {}


static func counts() -> Dictionary:
	var value = meta().get("counts", {})
	return value if value is Dictionary else {}


# --- Nodos -------------------------------------------------------------------

static func line(line_id: String) -> Dictionary:
	_load()
	var entry = _lines.get(line_id, {})
	return entry if entry is Dictionary else {}


static func dialogue(dialogue_id: String) -> Dictionary:
	_load()
	var entry = _dialogues.get(dialogue_id, {})
	return entry if entry is Dictionary else {}


static func action(action_id: String) -> Dictionary:
	_load()
	var entry = _actions.get(action_id, {})
	return entry if entry is Dictionary else {}


static func package(package_id: String) -> Dictionary:
	_load()
	var entry = _packages.get(package_id, {})
	return entry if entry is Dictionary else {}


static func world_state(state_id: String) -> Dictionary:
	_load()
	var entry = _world_states.get(state_id, {})
	return entry if entry is Dictionary else {}


static func has_line(line_id: String) -> bool:
	return not line(line_id).is_empty()


static func has_dialogue(dialogue_id: String) -> bool:
	return not dialogue(dialogue_id).is_empty()


static func line_ids() -> Array:
	_load()
	return _lines.keys()


static func dialogue_ids() -> Array:
	_load()
	return _dialogues.keys()


## El nodo puede ser linea, dialogo o word_swap; devuelve {} si no existe.
static func node(node_id: String) -> Dictionary:
	_load()
	if _lines.has(node_id):
		return _lines[node_id]
	if _dialogues.has(node_id):
		return _dialogues[node_id]
	if _word_swaps.has(node_id):
		return _word_swaps[node_id]
	return {}


static func node_kind(node_id: String) -> String:
	_load()
	if _lines.has(node_id):
		return "line"
	if _dialogues.has(node_id):
		return "dialogue"
	if _word_swaps.has(node_id):
		return "word_swap"
	return ""


# --- Campos con defaults del JSON --------------------------------------------

## -1 = el registro no declara hablante (no es lo mismo que 0).
static func speaker(node_id: String) -> int:
	var value = node(node_id).get("speaker")
	if value == null:
		return -1
	return int(value)


static func chances(node_id: String) -> Dictionary:
	var value = node(node_id).get("chances", {})
	var out := {"permanent": 100.0, "temporary": 100.0}
	if value is Dictionary:
		if value.has("permanent"):
			out["permanent"] = float(value["permanent"])
		if value.has("temporary"):
			out["temporary"] = float(value["temporary"])
	return out


static func conditions(node_id: String) -> Array:
	var value = node(node_id).get("conditions", [])
	return value if value is Array else []


static func effects(node_id: String) -> Array:
	var value = node(node_id).get("effects", [])
	return value if value is Array else []


static func refs(node_id: String) -> Dictionary:
	var value = node(node_id).get("refs", {})
	return value if value is Dictionary else {}


## Texto: solo metadatos (pages/chars/hash). Nunca el contenido.
static func text_meta(node_id: String) -> Dictionary:
	var value = node(node_id).get("text", {})
	return value if value is Dictionary else {}


static func world_state_refs(node_id: String) -> Array:
	var value = node(node_id).get("world_state", [])
	return value if value is Array else []


# --- Enlaces -----------------------------------------------------------------

## Ids de salida del nodo, en el orden del FCS.
static func choices(node_id: String) -> Array:
	var entry := node(node_id)
	if entry.is_empty():
		return []
	var links = entry.get("next", [])
	if not (links is Array) or links.is_empty():
		links = entry.get("lines", [])
	var out := []
	if not (links is Array):
		return out
	for link in links:
		if link is Dictionary and _text(link.get("id", "")) != "":
			out.append(_text(link["id"]))
	return out


## Siguiente nodo. `choice` vacio = primera salida; tambien acepta indice o id.
## Al final del hilo devuelve {end: true}. Id desconocido -> {}.
static func next(node_id: String, choice = "") -> Dictionary:
	var entry := node(node_id)
	if entry.is_empty():
		return {}
	var links = entry.get("next", [])
	if not (links is Array) or links.is_empty():
		links = entry.get("lines", [])
	if not (links is Array) or links.is_empty():
		return {"id": "", "kind": "end", "end": true, "exists": true,
				"chance": 0, "source": node_id}
	var picked = null
	if choice is String:
		if choice == "":
			picked = links[0]
		else:
			for link in links:
				if link is Dictionary and _text(link.get("id", "")) == choice:
					picked = link
					break
	elif choice is int or choice is float:
		var index := int(choice)
		if index >= 0 and index < links.size():
			picked = links[index]
	if picked == null or not (picked is Dictionary):
		return {}
	var target := _text(picked.get("id", ""))
	if target == "":
		return {}
	var chance := int(picked.get("chance", 0))
	if chance == 0:
		chance = 100  # 0 = sin valor explicito (derivado; ver meta.derived_fields)
	var target_kind := "line" if _lines.has(target) else node_kind(target)
	return {
		"id": target,
		"kind": target_kind,
		"end": false,
		"exists": target_kind != "",
		"chance": chance,
		"source": node_id,
	}


## Recorre el hilo hasta el final o hasta `limit`, con visitados (hay ciclos
## reales: 67 componentes). Devuelve los ids visitados; repetir id = bucle.
static func walk(node_id: String, choice = "", limit := 64) -> Array:
	var out := []
	var seen := {}
	var current := node_id
	var remaining := limit
	while current != "" and remaining > 0:
		if node(current).is_empty():
			break
		out.append(current)
		if seen.has(current):
			break
		seen[current] = true
		var step := next(current, choice if out.size() == 1 else "")
		if step.is_empty() or bool(step.get("end", false)):
			break
		current = _text(step.get("id", ""))
		remaining -= 1
	return out


# --- Condiciones -------------------------------------------------------------

## Evalua las condiciones crudas de un nodo contra `world_state`.
##
## `world_state` puede traer:
##   flags        Dictionary accion_id / "c<name>" / <name:int> -> bool o numero
##   world_states Dictionary id de WORLD_EVENT_STATE -> bool
##   strict       bool; si true, una condicion desconocida NO deja pasar
##
## Contrato de `flags` (el de siempre, NO el del motor): un valor bool es un
## VEREDICTO ya aplicado por el llamador ("esta condicion pasa"); un numero es
## el ESTADO y se compara con `compare by` (eso sigue siendo hipotesis, se marca
## en `comparator_hypothesis`). Para la semantica medida en el binario (value 0 =
## "espero falso", tag como mascara de bits, `who`/`target is type`) esta
## `evaluate_node`; aqui solo se anotan los nombres (`condition_name`, `kind`).
##
## Sin `flags` ni `world_states` se avisa y se deja pasar: el estado de mundo
## del juego base no esta en el volcado (0 registros; 152 solo de mods).
static func available(node_id: String, world_state := {}) -> Dictionary:
	var entry := node(node_id)
	if entry.is_empty():
		return {"ok": false, "exists": false, "error": "nodo_desconocido"}
	var ws: Dictionary = world_state if world_state is Dictionary else {}
	var flags = ws.get("flags", {})
	var states = ws.get("world_states", {})
	var strict := bool(ws.get("strict", false))
	var present := ws.has("flags") or ws.has("world_states")
	var flags_ok := flags is Dictionary
	var states_ok := states is Dictionary
	if not flags_ok:
		flags = {}
	if not states_ok:
		states = {}

	var cond_list := conditions(node_id)
	var failed := []
	var unknown := []
	var unknown_conditions := []
	var passed := 0
	var evaluated := 0
	var hypothesis := false
	var bodies := 0
	for cond in cond_list:
		if not (cond is Dictionary):
			continue
		var action_id := _text(cond.get("action", ""))
		var expected := int(cond.get("value", 0))
		var act := action(action_id)
		var cond_data = act.get("condition", {})
		if not (cond_data is Dictionary):
			cond_data = {}
		var cond_id := int(cond_data.get("name", -1))
		if has_body(cond_id):
			bodies += 1
		var state = _lookup(flags, action_id, cond_id)
		if state == null:
			unknown.append(action_id)
			unknown_conditions.append({
				"action": action_id,
				"condition": cond_id,
				"condition_name": condition_name(cond_id),
				"kind": condition_kind(cond_id),
				"needs": _needs(cond_id, int(cond_data.get("who", 0))),
			})
			continue
		var compare_by := int(cond_data.get("compare_by", 0))
		if state is int or state is float:
			hypothesis = true  # comparador interpretado por hipotesis
		var verdict = _compare(state, compare_by, expected)
		if verdict == null:
			unknown.append(action_id)
			unknown_conditions.append({
				"action": action_id,
				"condition": cond_id,
				"condition_name": condition_name(cond_id),
				"kind": condition_kind(cond_id),
				"needs": "no_comparable",
			})
			hypothesis = true
			continue
		evaluated += 1
		if bool(verdict):
			passed += 1
		else:
			failed.append({
				"action": action_id,
				"condition": cond_id,
				"condition_name": condition_name(cond_id),
				"kind": condition_kind(cond_id),
				"compare_by": compare_by,
				"expected": expected,
				"state": state,
			})

	var ws_refs := world_state_refs(node_id)
	var ws_unknown := []
	var ws_failed := []
	for ref in ws_refs:
		if not (ref is Dictionary):
			continue
		var state_id := _text(ref.get("id", ""))
		var want := int(ref.get("value", 0))
		if not states.has(state_id):
			ws_unknown.append(state_id)
			continue
		evaluated += 1
		var got := bool(states[state_id])
		if got == (want != 0):
			passed += 1
		else:
			ws_failed.append({"id": state_id, "expected": want, "state": got})

	var unknown_total := unknown.size() + ws_unknown.size()
	var ok := failed.is_empty() and ws_failed.is_empty()
	if strict and unknown_total > 0:
		ok = false
	var warning := ""
	if not present:
		warning = ("world_state_ausente: WORLD_EVENT_STATE tiene 0 registros en base "
				+ "(152 solo en mods); las condiciones se dejan pasar")
	elif unknown_total > 0:
		warning = "condiciones_sin_estado: %d sin valor; se dejan pasar" % unknown_total
	return {
		"ok": ok,
		"exists": true,
		"node": node_id,
		"kind": node_kind(node_id),
		"conditions": cond_list.size(),
		"world_state_refs": ws_refs.size(),
		"evaluated": evaluated,
		"passed": passed,
		"failed": failed,
		"unknown": unknown,
		"unknown_conditions": unknown_conditions,
		"world_state_failed": ws_failed,
		"world_state_unknown": ws_unknown,
		"unknown_total": unknown_total,
		"strict": strict,
		"world_state_present": present,
		"bodies": bodies,
		"comparator_hypothesis": hypothesis,
		"warning": warning,
	}


static func _lookup(flags: Dictionary, action_id: String, condition_name: int):
	if flags.has(action_id):
		return flags[action_id]
	var named := "c%d" % condition_name
	if flags.has(named):
		return flags[named]
	if flags.has(condition_name):
		return flags[condition_name]
	return null


## Comparador `long.compare by`: 0 = igual, 1 = menor, 2 = mayor (hipotesis;
## el volcado no trae tabla de enums). Cualquier otro valor -> null (desconocido).
static func _compare(state, compare_by: int, expected: int):
	if state is bool:
		return bool(state)
	if not (state is int or state is float):
		return null
	var value := float(state)
	match compare_by:
		0:
			return is_equal_approx(value, float(expected))
		1:
			return value < float(expected)
		2:
			return value > float(expected)
	return null


# --- Eleccion ----------------------------------------------------------------

## Elige un DIALOGUE activo para `faction` y `relation` (negativa = hostil).
##
## Filtros: `for_enemies` solo entra si relation < 0; `refs.my_faction` y
## `refs.target_faction` deben coincidir o no estar declarados (solo 6 dialogos
## los declaran en todo el volcado: el resto son universales).
##
## Peso = max(1, 1 + score_bonus) * chance_permanent/100. Determinista por
## `seed` (y `npc`/`faction`/`relation`, que entran en el hash). `npc` no filtra:
## el vinculo por personaje vive en las lineas (`is_character`), no en DIALOGUE.
static func pick(npc := "", faction := "", relation := 0, seed := 0) -> Dictionary:
	_load()
	var candidates := []
	for entry in _data.get("dialogues", []):
		if not (entry is Dictionary):
			continue
		if bool(entry.get("removed", false)):
			continue
		var enemies := bool(entry.get("for_enemies", false))
		if relation >= 0 and enemies:
			continue
		var node_refs: Dictionary = entry.get("refs", {})
		if not _faction_ok(node_refs.get("my_faction"), faction):
			continue
		if not _faction_ok(node_refs.get("target_faction"), faction):
			continue
		candidates.append(entry)
	candidates.sort_custom(func(a, b): return _text(a.get("id", "")) < _text(b.get("id", "")))

	var result := {
		"id": "",
		"candidates": candidates.size(),
		"faction": faction,
		"relation": relation,
		"npc": npc,
		"seed": seed,
		"lines": [],
		"weight": 0.0,
	}
	if candidates.is_empty():
		result["note"] = "sin candidatos para esa faccion/relacion"
		return result

	var weights := []
	var total := 0.0
	for entry in candidates:
		var weight := _weight(entry)
		weights.append(weight)
		total += weight

	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s|%d|%d" % [npc, faction, int(relation), int(seed)])
	var chosen: Dictionary = candidates[0]
	var chosen_weight := float(weights[0])
	if total <= 0.0:
		var index := clampi(int(rng.randf() * float(candidates.size())), 0, candidates.size() - 1)
		chosen = candidates[index]
		chosen_weight = float(weights[index])
	else:
		var roll := rng.randf() * total
		var acc := 0.0
		for i in range(candidates.size()):
			acc += float(weights[i])
			if roll <= acc:
				chosen = candidates[i]
				chosen_weight = float(weights[i])
				break

	var line_ids := []
	for link in chosen.get("lines", []):
		if link is Dictionary and _text(link.get("id", "")) != "":
			line_ids.append(_text(link["id"]))
	result["id"] = _text(chosen.get("id", ""))
	result["lines"] = line_ids
	result["weight"] = chosen_weight
	result["weight_total"] = total
	result["for_enemies"] = bool(chosen.get("for_enemies", false))
	result["note"] = ("relacion hostil: solo dialogos for_enemies" if relation < 0
			else "relacion no hostil: se excluyen for_enemies")
	return result


static func _faction_ok(ref, faction: String) -> bool:
	if not (ref is Dictionary):
		return true
	var declared = ref.get("id")
	if declared == null:
		return true  # sin resolver: no se puede filtrar
	if faction == "":
		return false
	return _text(declared) == faction


static func _weight(entry: Dictionary) -> float:
	var score := float(int(entry.get("score_bonus", 0)))
	var base := maxf(1.0, 1.0 + score)
	var chance_data: Dictionary = entry.get("chances", {})
	var chance := 100.0
	if chance_data is Dictionary and chance_data.has("permanent"):
		chance = float(chance_data["permanent"])
	chance = clampf(chance / 100.0, 0.0, 1.0)
	return base * chance


## Pesos de todos los candidatos (para depurar el sorteo sin cambiar la semilla).
static func pick_weights(faction := "", relation := 0) -> Array:
	_load()
	var out := []
	for entry in _data.get("dialogues", []):
		if not (entry is Dictionary) or bool(entry.get("removed", false)):
			continue
		if relation >= 0 and bool(entry.get("for_enemies", false)):
			continue
		var node_refs: Dictionary = entry.get("refs", {})
		if not _faction_ok(node_refs.get("my_faction"), faction):
			continue
		if not _faction_ok(node_refs.get("target_faction"), faction):
			continue
		out.append({"id": _text(entry.get("id", "")), "weight": _weight(entry)})
	return out


# --- Condiciones del nodo, en crudo -----------------------------------------

## Condicion cruda de una accion, tal cual viaja del volcado (sin interpretar).
static func condition(action_id: String) -> Dictionary:
	var value = action(action_id).get("condition", {})
	return value if value is Dictionary else {}


static func effect(action_id: String) -> Dictionary:
	var value = action(action_id).get("action", {})
	return value if value is Dictionary else {}


## Todas las condiciones resueltas (accion + condicion + valor + nombres del
## enum medido). Sirve para que una capa superior decida con su propia tabla.
static func resolved_conditions(node_id: String) -> Array:
	var out := []
	for cond in conditions(node_id):
		if not (cond is Dictionary):
			continue
		var action_id := _text(cond.get("action", ""))
		var data := condition(action_id)
		var cond_id := int(data.get("name", -1))
		var who := int(data.get("who", 0))
		var compare_by := int(data.get("compare_by", 0))
		out.append({
			"action": action_id,
			"value": int(cond.get("value", 0)),
			"condition": cond_id,
			"condition_name": condition_name(cond_id),
			"kind": condition_kind(cond_id),
			"compare_by": compare_by,
			"compare_name": compare_name(compare_by),
			"who": who,
			"who_name": speaker_name(who),
			"tag": int(action(action_id).get("tag", 0)),
			"var": _text(data.get("var", "")),
		})
	return out


# --- Enums medidos (Ghidra) ---------------------------------------------------

## Tabla completa `{kind: {valor: nombre}}` (ver `docs/m3-dialogo-ghidra.md`).
static func enums() -> Dictionary:
	_load_enums()
	return _enums


static func _load_enums() -> void:
	if _enums_loaded:
		return
	_enums_loaded = true
	var file := FileAccess.open(ENUMS_PATH, FileAccess.READ)
	if file == null:
		push_error("Dialogue: no se pudo abrir " + ENUMS_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("Dialogue: JSON invalido en " + ENUMS_PATH)
		return
	_enums = parsed


static func enum_table(kind: String) -> Dictionary:
	_load_enums()
	var table = _enums.get(kind, {})
	return table if table is Dictionary else {}


## Nombre del valor en ese enum; "" si no existe (nunca se inventa).
static func enum_name(kind: String, value) -> String:
	var table := enum_table(kind)
	var key := str(int(value))
	if table.has(key):
		return _text(table[key])
	return ""


## Inverso: id del nombre en ese enum; -1 si no existe.
static func enum_value(kind: String, name: String) -> int:
	var table := enum_table(kind)
	for key in table:
		if _text(table[key]) == name:
			return int(key)
	return -1


static func condition_name(value) -> String:
	return enum_name("condition", value)


static func action_name(value) -> String:
	return enum_name("action", value)


## `TalkerEnum`: vale para `speaker` y para `who` (son el mismo enum).
static func speaker_name(value) -> String:
	return enum_name("speaker", value)


static func who_name(value) -> String:
	return enum_name("who", value)


## `CharacterTypeEnum` (`target is type`).
static func target_type_name(value) -> String:
	return enum_name("target_is_type", value)


## `ComparisonEnum` (`compare by`).
static func compare_name(value) -> String:
	return enum_name("compare_by", value)


## "bool" / "number" / "" (sin cuerpo leido).
static func condition_kind(value) -> String:
	return _text(CONDITION_KIND.get(int(value), ""))


## True si la condicion tiene cuerpo leido y se puede evaluar aqui.
static func has_body(value) -> bool:
	return CONDITION_KIND.has(int(value))


## Ids de condicion evaluables, en orden.
static func evaluable_conditions() -> Array:
	var out := CONDITION_KIND.keys()
	out.sort()
	return out


# --- Evaluacion medida --------------------------------------------------------

## Evalua UNA condicion con la semantica leida en el binario.
##
## `cond` puede ser:
##   * el id de la accion (`"8218-Dialogue.mod"`), o
##   * un Dictionary como los de `conditions(id)` ({action, value}) o
##     `resolved_conditions(id)` ({action, value, condition, compare_by, who,
##     tag}).
##
## `world_state` (misma forma que en `available`):
##   flags         estado de las condiciones de `who == 0` (`T_ME`)
##   target_flags  estado de las condiciones de `who != 0` (el objetivo); si no
##                 viene, se usa `flags` y se marca `who_fallback`
##   slave_state   1 = esclavo, 2 = escapando, 0 = no (para `target is type` 6)
##   target_type   `CharacterTypeEnum` real del objetivo
##   strict        no se usa aqui; lo mira `available` / `evaluate_node`
##
## Devuelve `{ok, evaluable, evaluated, reason, action, condition,
## condition_name, kind, compare_by, compare_name, who, who_name, value, tag,
## needs, who_pool, who_fallback, state, expected, source}`.
## `reason` explica el `ok = false`: `sin_condicion`, `sin_cuerpo`,
## `sin_estado`, `no_comparable`. Con `evaluated = false` no se ha decidido nada.
static func evaluate(cond, world_state := {}) -> Dictionary:
	_load()
	var ws: Dictionary = world_state if world_state is Dictionary else {}
	var data := _condition_data(cond)
	var cond_id := int(data.get("condition", -1))
	var value := int(data.get("value", 0))
	var compare_by := int(data.get("compare_by", 0))
	var who := int(data.get("who", 0))
	var tag := int(data.get("tag", 0))
	var action_id := _text(data.get("action", ""))
	var kind := condition_kind(cond_id)
	var out := {
		"ok": false,
		"evaluable": kind != "",
		"evaluated": false,
		"reason": "",
		"action": action_id,
		"condition": cond_id,
		"condition_name": condition_name(cond_id),
		"kind": kind,
		"compare_by": compare_by,
		"compare_name": compare_name(compare_by),
		"who": who,
		"who_name": speaker_name(who),
		"value": value,
		"tag": tag,
		"needs": _needs(cond_id, who),
		"who_pool": "",
		"who_fallback": false,
		"state": null,
		"expected": value,
		"source": "",
	}
	if cond_id < 0:
		out["reason"] = "sin_condicion"
		return out
	if kind == "":
		out["reason"] = "sin_cuerpo"
		return out
	if cond_id == 0:  # DC_NONE: el motor la da por buena sin mirar nada
		out["ok"] = true
		out["evaluated"] = true
		out["source"] = "cuerpo"
		return out

	var pool = ws.get("flags", {})
	if who != 0:
		if ws.get("target_flags") is Dictionary:
			pool = ws["target_flags"]
			out["who_pool"] = "target_flags"
		else:
			out["who_fallback"] = true
	if not (pool is Dictionary):
		pool = {}
	if out["who_pool"] == "":
		out["who_pool"] = "flags"
	var state = _lookup(pool, action_id, cond_id)
	if state == null:
		out["reason"] = "sin_estado"
		return out
	out["state"] = state
	out["evaluated"] = true
	out["source"] = "cuerpo"

	if kind == "bool":
		var got := false
		if (cond_id == 23 or cond_id == 26) and (state is int or state is float):
			# DC_HAS_TAG / DC_PERSONALITY_TAG: el campo es el INDICE del bit.
			got = (int(state) & (1 << (tag & 0x1F))) != 0
		else:
			got = bool(state)
		out["ok"] = got == (value != 0)
		return out

	if not (state is int or state is float):
		out["evaluated"] = false
		out["reason"] = "no_comparable"
		return out
	var verdict = _compare(state, compare_by, value)
	if verdict == null:
		out["evaluated"] = false
		out["reason"] = "no_comparable"
		return out
	out["ok"] = bool(verdict)
	return out


## Todas las condiciones de un nodo + el gate `target is type`.
##
## Devuelve `{ok, exists, node, kind, conditions, results, passed, failed,
## unknown, unknown_total, evaluable, bodies_used, target_is_type, warning}`.
## Sin estado de mundo avisa igual que `available` y deja pasar lo que no se
## puede evaluar. `results` es la lista completa (una por condicion).
static func evaluate_node(node_id: String, world_state := {}) -> Dictionary:
	var entry := node(node_id)
	if entry.is_empty():
		return {"ok": false, "exists": false, "error": "nodo_desconocido",
				"node": node_id}
	var ws: Dictionary = world_state if world_state is Dictionary else {}
	var strict := bool(ws.get("strict", false))
	var results := []
	var failed := []
	var unknown := []
	var passed := 0
	var bodies := 0
	var unknown_total := 0
	for cond in conditions(node_id):
		if not (cond is Dictionary):
			continue
		var res := evaluate(cond, ws)
		results.append(res)
		if bool(res.get("evaluable", false)):
			bodies += 1
		if not bool(res.get("evaluated", false)):
			unknown.append(_text(res.get("action", "")))
			unknown_total += 1
			continue
		if bool(res.get("ok", false)):
			passed += 1
		else:
			failed.append(res)

	var gate := target_type_check(int(entry.get("target_is_type", 0)),
			ws.get("target_type", null), int(ws.get("slave_state", -1)))
	var ok := failed.is_empty()
	if strict and unknown_total > 0:
		ok = false
	if bool(gate.get("evaluated", false)) and not bool(gate.get("ok", true)):
		ok = false
	var warning := ""
	if unknown_total > 0:
		warning = "condiciones_sin_estado_o_sin_cuerpo: %d sin decidir" % unknown_total
	return {
		"ok": ok,
		"exists": true,
		"node": node_id,
		"kind": node_kind(node_id),
		"conditions": results.size(),
		"results": results,
		"passed": passed,
		"failed": failed,
		"unknown": unknown,
		"unknown_total": unknown_total,
		"evaluable": bodies,
		"bodies_used": results.size() - unknown_total,
		"target_is_type": gate,
		"strict": strict,
		"warning": warning,
	}


## `target is type` con la regla medida en `checkConditions`:
##   0 (`OT_NONE`)  -> cualquiera pasa
##   6 (`OT_SLAVE`) -> tambien pasan los estados de esclavitud 1 y 2
##   otro           -> igualdad con el tipo real
## `actual` puede ser null (no se sabe) -> `evaluated = false`.
static func target_type_check(declared, actual, slave_state := -1) -> Dictionary:
	var want := int(declared) if declared != null else 0
	var out := {
		"evaluated": false,
		"ok": true,
		"declared": want,
		"declared_name": target_type_name(want),
		"actual": null,
		"actual_name": "",
		"reason": "",
	}
	if want == 0:
		out["reason"] = "sin_filtro"
		return out
	if actual == null:
		out["reason"] = "sin_tipo_objetivo"
		return out
	var got := int(actual)
	out["actual"] = got
	out["actual_name"] = target_type_name(got)
	out["evaluated"] = true
	if want == 6:
		var slave := int(slave_state)
		out["ok"] = got == 6 or slave == 1 or slave == 2
		return out
	out["ok"] = got == want
	return out


static func target_type_ok(declared, actual, slave_state := -1) -> bool:
	return bool(target_type_check(declared, actual, slave_state).get("ok", true))


## Resuelve la entrada de `evaluate` a los campos crudos del DIALOG_ACTION.
static func _condition_data(cond) -> Dictionary:
	var out := {"action": "", "value": 0, "condition": -1, "compare_by": 0,
			"who": 0, "tag": 0}
	var given := {}
	if cond is String:
		out["action"] = _text(cond)
	elif cond is int or cond is float:
		out["condition"] = int(cond)
	elif cond is Dictionary:
		given = cond
		out["action"] = _text(cond.get("action", ""))
		out["value"] = int(cond.get("value", 0))
		if cond.has("condition"):
			out["condition"] = int(cond["condition"])
	out["condition"] = int(out["condition"])
	if out["action"] != "":
		var data := condition(String(out["action"]))
		if out["condition"] < 0:
			out["condition"] = int(data.get("name", -1))
		if not given.has("compare_by"):
			out["compare_by"] = int(data.get("compare_by", 0))
		if not given.has("who"):
			out["who"] = int(data.get("who", 0))
		if not given.has("tag"):
			out["tag"] = int(action(String(out["action"])).get("tag", -1))
	if given.has("compare_by"):
		out["compare_by"] = int(given["compare_by"])
	if given.has("who"):
		out["who"] = int(given["who"])
	if given.has("tag"):
		out["tag"] = int(given["tag"])
	return out


## Qué dato necesita el llamador para esta condicion (informativo).
static func _needs(cond_id: int, who: int) -> String:
	if cond_id == 23 or cond_id == 26:
		return "tag_mask"
	if CONDITION_INPUT.has(cond_id):
		return _text(CONDITION_INPUT[cond_id])
	if who != 0:
		return "target"
	if not CONDITION_KIND.has(cond_id):
		return ""
	return "flag"

