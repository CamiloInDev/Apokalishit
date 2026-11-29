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
##
## LO QUE NO HACE
## --------------
##   * NO devuelve texto: el JSON solo trae `text: {pages, chars, hash}`. El
##     guion del juego es contenido de Kenshi y no se copia (repo publico).
##   * NO inventa el significado de los enums `condition name` / `action name`:
##     viajan crudos y `available` solo los evalua si el llamador los conoce.
##   * NO toca la arena, `fighter.gd`, `ai_director.gd` ni `world_map.gd`.
##
## MEDIDO vs DERIVADO (docs/m3-dialogo.md)
## ---------------------------------------
## Medido: ids, hablante, banderas, probabilidades, condiciones, efectos,
## enlaces `next`, referencias a faccion/raza/personaje/item/paquete, estado de
## mundo y recuentos. Derivado: el peso de `pick`, los recuentos del grafo y el
## hash del texto. Codigo del motor: cero.

const DATA_PATH := "res://data/dialogue.json"

static var _data := {}
static var _lines := {}
static var _dialogues := {}
static var _actions := {}
static var _packages := {}
static var _word_swaps := {}
static var _world_states := {}
static var _loaded := false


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
	var passed := 0
	var evaluated := 0
	var hypothesis := false
	for cond in cond_list:
		if not (cond is Dictionary):
			continue
		var action_id := _text(cond.get("action", ""))
		var expected := int(cond.get("value", 0))
		var act := action(action_id)
		var cond_data = act.get("condition", {})
		if not (cond_data is Dictionary):
			cond_data = {}
		var state = _lookup(flags, action_id, int(cond_data.get("name", -1)))
		if state == null:
			unknown.append(action_id)
			continue
		var compare_by := int(cond_data.get("compare_by", 0))
		if state is int or state is float:
			hypothesis = true  # comparador interpretado por hipotesis
		var verdict = _compare(state, compare_by, expected)
		if verdict == null:
			unknown.append(action_id)
			hypothesis = true
			continue
		evaluated += 1
		if bool(verdict):
			passed += 1
		else:
			failed.append({
				"action": action_id,
				"condition": int(cond_data.get("name", -1)),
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
		"world_state_failed": ws_failed,
		"world_state_unknown": ws_unknown,
		"unknown_total": unknown_total,
		"strict": strict,
		"world_state_present": present,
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


## Todas las condiciones resueltas (accion + condicion + valor). Sirve para que
## una capa superior decida con su propia tabla de enums.
static func resolved_conditions(node_id: String) -> Array:
	var out := []
	for cond in conditions(node_id):
		if not (cond is Dictionary):
			continue
		var action_id := _text(cond.get("action", ""))
		var data := condition(action_id)
		out.append({
			"action": action_id,
			"value": int(cond.get("value", 0)),
			"condition": int(data.get("name", -1)),
			"compare_by": int(data.get("compare_by", 0)),
			"who": int(data.get("who", 0)),
			"tag": int(action(action_id).get("tag", 0)),
			"var": _text(data.get("var", "")),
		})
	return out
