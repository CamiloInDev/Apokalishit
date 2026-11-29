class_name AIDirector
extends RefCounted
## Arbitro de escuadra para M2 (carril Z). Sin comportamiento de IA: decide
## COMPOSICION, MANDO y cuantos atacan a la vez, leyendo los JSON medidos del FCS.
##
## QUE HACE
## --------
##   AIDirector.squad_for(faccion, rol, semilla) -> Dictionary
##       Elige una plantilla de `squads.json` de la faccion/rol, tira las
##       cantidades entre min..max (determinista con la semilla) y devuelve
##       miembros, lider, tamano recalculado, paquetes de IA y condiciones.
##
##   AIDirector.attack_slots(faccion, raza, consts) -> int
##       Slots de ataque simultaneos = base global + `extra_attack_slots` de la
##       raza, recortado a 1..MAX_ATTACK_SLOTS_CAP.
##
##   AIDirector.goals(paquete) -> Dictionary
##       Tareas del paquete y de sus `inherits_from`, con la tarea resuelta
##       (nombre + enteros crudos del enum `AI_TASK`).
##
##   AIDirector.can_spawn(escuadra, world_state) -> Dictionary
##       Evalua `ref.world state` SOLO si hay estado disponible; si no, deja
##       pasar con aviso (WORLD_EVENT_STATE no esta en el volcado).
##
## QUE ESTA MEDIDO Y QUE ES HIPOTESIS (docs/m2-ia.md)
## --------------------------------------------------
## Medido: roles de escuadra y sus cantidades (min/max, `num random chars`),
## `ref.squads` -> `priority`, `ref.AI Goals` y `inherits_from`,
## `extra attack slots` por raza y los topes globales de `constants.json`
## (`combat.max_num_attack_slots` = 1, `faction.max_squad_size` = 10,
## `faction.max_faction_size` = 30).
##
## HIPOTESIS:
##   - Si `constants.json` no trae `max_num_attack_slots` (p. ej. un export
##     viejo), se usa `DEFAULT_MAX_ATTACK_SLOTS = 1` y `source = "provisional"`.
##   - El peso de una plantilla es su `priority` (0 = peso 1 si todas son 0).
##     `count` NO es probabilidad: es cuantas existen en el mundo.
##   - Al resolver herencia, los goals del padre se ANADEN a los del hijo
##     (hijo primero). El motor no documenta si sustituyen o se mezclan.
##   - Una condicion de aparicion pasa si el `WORLD_EVENT_STATE` vale
##     exactamente el entero declarado (0/1 en el volcado) y falla si el estado
##     no trae ese strid (conservador: no se engendra lo que no se confirma).
##   - Un `leader` con cantidad 0 (12 plantillas del volcado) no manda: `leader`
##     queda vacio. Los nombres de rango de `factions.json` no se aplican.
##   - Las plantillas sin composicion (68, casi todas generadores) se descartan:
##     no hay a quien poner en el mundo.
##   - El tope global de escuadra se aplica RECORTANDO la tirada ya hecha (no
##     truncando el rango); el recorte se avisa y puede dejar el tamano por
##     debajo del `size.min` declarado. El motor podria usar `max squad size`
##     para otra cosa: no esta confirmado en Ghidra.
##
## La arena pide composicion y slots (`squad_for`/`attack_slots`), pero este
## arbitro no ejecuta goals: el comportamiento por miembro es `enemy_ai.gd`.
##
## **Carril BA (mundo colombiano)**: las facciones propias de `world_theme.json`
## se aceptan como id en `squad_for()` (se piden a su homonima medida declarada
## en `faction_profile.gd`) y en `attack_slots()`, donde su doctrina de grupo
## manda sobre la raza porque los humanos son una sola especie.

const FACTION := preload("res://scripts/faction.gd")
const FP := preload("res://scripts/faction_profile.gd")

const RACES_PATH := "res://data/race_stats.json"
const CONSTANTS_PATH := "res://data/constants.json"

const SQUAD_ROLES := ["default", "bar", "roaming", "special", "residents"]
const GOAL_CHANNELS := ["leader", "squad", "squad2", "slave"]

## Base si `constants.json` no trae `max num attack slots` (export viejo).
## El valor medido en `type_27` es 1 (`combat.max_num_attack_slots`).
const DEFAULT_MAX_ATTACK_SLOTS := 1
## Tope propio: el volcado declara 0..3 extra por raza; 8 deja aire a mods sin
## permitir un 1 vs 50.
const MAX_ATTACK_SLOTS_CAP := 8
## Profundidad maxima al resolver `inherits_from` (el volcado llega a 2).
const MAX_INHERITANCE_DEPTH := 8

## Nombres posibles de la constante global en `constants.json` (futuro).
const MAX_SLOTS_KEYS := ["max_num_attack_slots", "max_attack_slots"]

static var _races := {}
static var _constants := {}
static var _tables_loaded := false


# --- Carga -------------------------------------------------------------------

static func _load_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("AIDirector: no se pudo abrir " + path)
		return null
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("AIDirector: JSON invalido en " + path)
	return parsed


static func _load_tables() -> void:
	if _tables_loaded:
		return
	_tables_loaded = true
	var races_doc = _load_json(RACES_PATH)
	if races_doc is Dictionary:
		for entry in races_doc.get("races", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				_races[String(entry["id"])] = entry
	var constants_doc = _load_json(CONSTANTS_PATH)
	_constants = constants_doc if constants_doc is Dictionary else {}


## Solo para tests: vuelve a leer raza y constantes.
static func reload() -> void:
	_races = {}
	_constants = {}
	_tables_loaded = false


static func has_race(race_id: String) -> bool:
	_load_tables()
	return _races.has(race_id)


static func race_ids() -> Array:
	_load_tables()
	var ids: Array = _races.keys()
	ids.sort()
	return ids


# --- Escuadra ----------------------------------------------------------------

## Resuelve un id de faccion: MEDIDA (`factions.json`) o PROPIA del tema
## (`world_theme.json` -> homonima medida, `docs/m3-colombia.md` §4.8).
## Devuelve `{id, theme, source, measured, exact}`; `id` = "" si no existe.
static func resolve_faction(faction_id: String) -> Dictionary:
	if FACTION.has_faction(faction_id):
		return {"id": faction_id, "theme": "", "source": "measured",
				"measured": true, "exact": true}
	var mapped := FP.measured_faction(faction_id)
	if mapped.is_empty():
		return {"id": "", "theme": faction_id, "source": "desconocida",
				"measured": false, "exact": false}
	return {
		"id": String(mapped.get("id", "")),
		"theme": faction_id,
		"source": "theme:" + String(mapped.get("source", "")),
		"measured": true,
		"exact": bool(mapped.get("exact", false)),
		"note": String(mapped.get("note", "")),
	}


## Ref del rol pedido. `role == "any"` junta todos los roles de la faccion,
## deduplicado por id (una plantilla puede estar en `bar` y en `roaming`).
static func _refs_for_role(faction_id: String, role: String) -> Array:
	if role != "any":
		return FACTION.squad_refs(faction_id, role)
	var out := []
	var seen := {}
	for squad_role in SQUAD_ROLES:
		for ref in FACTION.squad_refs(faction_id, String(squad_role)):
			if not (ref is Dictionary):
				continue
			var ref_id := String(ref.get("id", ""))
			if ref_id == "" or seen.has(ref_id):
				continue
			seen[ref_id] = true
			out.append(ref)
	for ref in FACTION.squad_refs(faction_id, "default_resident"):
		if not (ref is Dictionary):
			continue
		var resident_id := String(ref.get("id", ""))
		if resident_id == "" or seen.has(resident_id):
			continue
		seen[resident_id] = true
		out.append(ref)
	return out


## Cadena de reserva si el rol pedido no tiene plantillas: default ->
## default_resident -> any. El rol pedido nunca se repite.
static func _fallback_chain(role: String) -> Array:
	var chain := ["default", "default_resident", "any"]
	chain.erase(role)
	return chain


static func _as_int(value, fallback := 0) -> int:
	if value == null:
		return fallback
	if value is int or value is float:
		return int(value)
	return fallback


## Tirada entera. `max == 0` significa "fijo en el minimo" (campo del FCS, ya
## comprobado en docs/m2-facciones.md y en la suite de facciones). Se mira ANTES
## de ordenar min/max: `num_random_chars_max = 0` con min 1 es "1 fijo", no 0..1.
static func _roll(rng: RandomNumberGenerator, min_value: int, max_value: int) -> int:
	if max_value == 0:
		return min_value
	if max_value < min_value:
		return max_value
	if max_value == min_value:
		return min_value
	return rng.randi_range(min_value, max_value)


static func _append_warning(out: Dictionary, text: String) -> void:
	var current := String(out.get("warning", ""))
	out["warning"] = text if current == "" else current + "; " + text


static func _error(out: Dictionary, code: String) -> Dictionary:
	out["ok"] = false
	out["error"] = code
	return out


## Arbitro de composicion. Devuelve SIEMPRE la misma forma (con `ok`/`error`):
##   {ok, error, faction, faction_requested, faction_theme, faction_source,
##    role_requested, role_used, seed, template,
##    template_name, members:[{id,count,role,animal[,age]}], leader, leaders,
##    size, size_uncapped, size_cap, capped, size_range:{min,max},
##    ai_packages, conditions, warning}
static func squad_for(faction_id: String, role := "default", seed := 0) -> Dictionary:
	# La faccion puede ser MEDIDA (`factions.json`) o PROPIA (`world_theme.json`,
	# carril BA): una faccion propia se pide a su homonima medida declarada.
	var resolved := resolve_faction(faction_id)
	var out := {
		"ok": false,
		"error": "",
		"faction": String(resolved.get("id", faction_id)),
		"faction_requested": faction_id,
		"faction_theme": String(resolved.get("theme", "")),
		"faction_source": String(resolved.get("source", "")),
		"role_requested": role,
		"role_used": role,
		"seed": int(seed),
		"template": "",
		"template_name": "",
		"members": [],
		"leader": "",
		"leaders": [],
		"size": 0,
		"size_range": {"min": 0, "max": 0},
		"ai_packages": [],
		"conditions": [],
		"warning": "",
	}
	var measured := String(out["faction"])
	if measured == "" or not FACTION.has_faction(measured):
		return _error(out, "faccion_desconocida")
	var known_roles := SQUAD_ROLES.duplicate()
	known_roles.append("any")
	known_roles.append("default_resident")
	if not role in known_roles:
		return _error(out, "rol_desconocido")

	var refs := _refs_for_role(measured, role)
	var role_used := role
	for fallback_role in _fallback_chain(role):
		if not refs.is_empty():
			break
		refs = _refs_for_role(measured, String(fallback_role))
		role_used = String(fallback_role)
	out["role_used"] = role_used
	if refs.is_empty():
		return _error(out, "rol_sin_plantillas")
	if role_used != role:
		_append_warning(out, "rol_sin_plantillas: se usa " + role_used)

	# Plantillas validas y con composicion (las vacias no se pueden engendrar).
	var pool := []
	var seen_ids := {}
	for ref in refs:
		if not (ref is Dictionary):
			continue
		var squad_id := String(ref.get("id", ""))
		if squad_id == "" or seen_ids.has(squad_id) or not FACTION.has_squad(squad_id):
			continue
		var candidate_squad: Dictionary = FACTION.get_squad(squad_id)
		if bool(candidate_squad.get("composition_empty", false)) \
				or candidate_squad.get("members", []).is_empty():
			continue
		seen_ids[squad_id] = true
		pool.append({
			"id": squad_id,
			"squad": candidate_squad,
			"priority": _as_int(ref.get("priority"), 0),
		})
	if pool.is_empty():
		return _error(out, "composicion_vacia")

	# Eleccion ponderada por `priority`; si todas valen 0, uniforme.
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed)
	var total_weight := 0
	for candidate in pool:
		total_weight += maxi(0, int(candidate["priority"]))
	var pick := 0
	if total_weight > 0:
		var roll := rng.randi_range(1, total_weight)
		var accumulated := 0
		for i in pool.size():
			accumulated += maxi(0, int(pool[i]["priority"]))
			if roll <= accumulated:
				pick = i
				break
	else:
		pick = rng.randi_range(0, pool.size() - 1)
	var chosen: Dictionary = pool[pick]
	var squad: Dictionary = chosen["squad"]

	# Cantidades por entrada de composicion. Los animales NO cuentan en `size`.
	var members := []
	var leaders := []
	var random_pool := []
	var size := 0
	for member in squad.get("members", []):
		if not (member is Dictionary):
			continue
		var member_role := String(member.get("role", ""))
		var member_id := ""
		if member.get("character_id") != null:
			member_id = String(member["character_id"])
		elif member.get("animal_name") != null:
			member_id = String(member["animal_name"])
		if member_role == "random":
			if member_id != "":
				random_pool.append(member_id)
			continue
		if member_id == "":
			continue
		var count := 0
		if member_role == "leader":
			count = _as_int(member.get("min"), 0)
		else:
			count = _roll(rng, _as_int(member.get("min"), 0), _as_int(member.get("max"), 0))
		if count <= 0:
			continue
		var entry := {
			"id": member_id,
			"count": count,
			"role": member_role,
			"animal": member_role == "animal" or member_role == "animal2",
		}
		if entry["animal"]:
			entry["age"] = _as_int(member.get("age"), 0)
		members.append(entry)
		if member_role == "leader":
			leaders.append(member_id)
		if not entry["animal"]:
			size += count

	# `choosefrom list`: cuantos salen lo dicen `num_random_chars` (min) y
	# `num_random_chars_max` (0 = fijo en el min); a quien, la lista.
	var random_min := _as_int(squad.get("num_random_chars"), 0)
	var random_max := _as_int(squad.get("num_random_chars_max"), 0)
	var random_count := _roll(rng, random_min, random_max)
	if random_count > 0 and not random_pool.is_empty():
		var available := random_pool.duplicate()
		for _i in range(random_count):
			if available.is_empty():
				available = random_pool.duplicate()
			var at := rng.randi_range(0, available.size() - 1)
			var random_id := String(available[at])
			available.remove_at(at)
			members.append({"id": random_id, "count": 1, "role": "random", "animal": false})
			size += 1
	elif random_count > 0:
		_append_warning(out, "random_sin_personaje")

	# Agrega entradas repetidas (mismo id y rol) sumando cantidades.
	var merged := []
	var position := {}
	for entry in members:
		var key := String(entry["role"]) + "|" + String(entry["id"])
		if position.has(key):
			var at: int = position[key]
			merged[at]["count"] = int(merged[at]["count"]) + int(entry["count"])
		else:
			position[key] = merged.size()
			merged.append(entry)

	var declared := {}
	if squad.get("size") is Dictionary:
		declared = squad["size"]
	var size_min := _as_int(declared.get("min"), 0)
	var size_max := _as_int(declared.get("max"), 0)

	# Tope global de PNJ por escuadra (`constants.json`, medido: 10). Se recorta
	# la tirada ya hecha, nunca el lider y nunca un animal; se avisa siempre y,
	# si el recorte baja del `size.min` declarado, se dice tambien (el dato
	# declarado y el tope global se contradicen en algunas plantillas).
	var size_uncapped := size
	var size_cap := squad_size_cap()
	var capped := false
	if size_cap > 0 and size > size_cap:
		var excess := size - size_cap
		for i in range(merged.size() - 1, -1, -1):
			if excess <= 0:
				break
			var entry: Dictionary = merged[i]
			if bool(entry.get("animal", false)):
				continue
			if String(entry.get("role", "")) == "leader":
				continue
			var take := mini(excess, int(entry["count"]))
			entry["count"] = int(entry["count"]) - take
			excess -= take
			size -= take
		var kept := []
		for entry in merged:
			if int(entry.get("count", 0)) > 0:
				kept.append(entry)
		merged = kept
		capped = true
		if size > size_cap:
			# Solo quedan lideres por encima del tope: se respeta el mando.
			_append_warning(out, "tope_global_no_aplicable: lideres=%d" % size)
		else:
			_append_warning(out, "max_squad_size: %d -> %d" % [size_uncapped, size])
			if size < size_min:
				_append_warning(out, "tope_global_bajo_min_declarado: %d < %d"
						% [size, size_min])

	if not capped and (size < size_min or size > size_max):
		# No deberia pasar: la suite barre las 967 plantillas.
		_append_warning(out, "size_fuera_de_rango")

	out["ok"] = true
	out["template"] = String(chosen["id"])
	out["template_name"] = String(squad.get("name", ""))
	out["members"] = merged
	out["leaders"] = leaders
	out["leader"] = String(leaders[0]) if not leaders.is_empty() else ""
	out["size"] = size
	out["size_uncapped"] = size_uncapped
	out["size_cap"] = size_cap
	out["capped"] = capped
	out["size_range"] = {"min": size_min, "max": size_max}
	out["ai_packages"] = squad.get("ai_packages", []).duplicate()
	out["conditions"] = FACTION.spawn_conditions(String(chosen["id"]))
	return out


# --- Slots de ataque ---------------------------------------------------------

## Busca un numero por clave en cualquier profundidad de `constants.json`.
static func _find_number(node, keys: Array, path := "") -> Dictionary:
	if node is Dictionary:
		for key in node:
			var key_text := String(key)
			var full := key_text if path == "" else path + "." + key_text
			if key_text in keys:
				var value = node[key]
				if value is int or value is float:
					return {"key": full, "value": int(value)}
			var found: Dictionary = _find_number(node[key], keys, full)
			if not found.is_empty():
				return found
	elif node is Array:
		for i in node.size():
			var found: Dictionary = _find_number(
					node[i], keys, "%s[%d]" % [path, i])
			if not found.is_empty():
				return found
	return {}


## Base global: `consts` del llamante > `combat` de `constants.json` (medido) >
## cualquier profundidad del JSON (por si un export futuro la mueve) > provisional.
static func _base_slots(consts: Dictionary) -> Dictionary:
	for key in MAX_SLOTS_KEYS:
		if consts.has(key):
			var value = consts[key]
			if value is int or value is float:
				return {"value": int(value), "source": "consts:" + String(key)}
	_load_tables()
	var combat = _constants.get("combat")
	if combat is Dictionary:
		for key in MAX_SLOTS_KEYS:
			var value = combat.get(key)
			if value is int or value is float:
				return {"value": int(value), "source": "measured"}
	var found: Dictionary = _find_number(_constants, MAX_SLOTS_KEYS)
	if not found.is_empty():
		return {"value": int(found["value"]), "source": "measured"}
	return {"value": DEFAULT_MAX_ATTACK_SLOTS, "source": "provisional"}


## Un entero de `constants.json` (primero `faction.*`, luego en cualquier
## profundidad). 0 = no esta en el JSON.
static func _limit(key: String) -> int:
	_load_tables()
	var faction = _constants.get("faction")
	if faction is Dictionary:
		var value = faction.get(key)
		if value is int or value is float:
			return int(value)
	var found: Dictionary = _find_number(_constants, [key])
	if not found.is_empty():
		return int(found["value"])
	return 0


## Tope global de PNJ por escuadra: `min(faction.max_squad_size,
## faction.max_faction_size)`. 0 si el export no los trae (entonces no se recorta).
## Hoy son 10 y 30: manda el de escuadra; el de faccion solo ataria por debajo.
static func squad_size_cap() -> int:
	var squad_cap := _limit("max_squad_size")
	var faction_cap := _limit("max_faction_size")
	if squad_cap <= 0:
		return faction_cap
	if faction_cap <= 0:
		return squad_cap
	return mini(squad_cap, faction_cap)



## Cuantos rivales pueden golpear a la vez a esta raza.
## Con una faccion PROPIA (`world_theme.json`) manda su perfil (carril BA); con
## una faccion medida o ninguna, el `extra_attack_slots` de la raza.
static func attack_slots(faction_id: String, race_id: String, consts := {}) -> int:
	return int(attack_slots_breakdown(faction_id, race_id, consts)["slots"])


## Igual que `attack_slots` pero con el desglose (base, extra, fuente, tope).
## Con una faccion PROPIA (`world_theme.json`) los slots salen del perfil
## (tactica de grupo) y NO de la raza: los humanos son una sola especie. Con una
## faccion medida o sin faccion, la raza sigue decidiendo como siempre.
static func attack_slots_breakdown(faction_id: String, race_id: String, consts := {}) -> Dictionary:
	_load_tables()
	var base := _base_slots(consts)
	if FP.has_faction(faction_id):
		var pb := FP.attack_slots_breakdown(faction_id, int(base["value"]))
		var resolved := resolve_faction(faction_id)
		return {
			"slots": int(pb["slots"]),
			"base": int(pb["base"]),
			"extra": int(pb["extra"]),
			"raw": int(pb["raw"]),
			"cap": int(pb["cap"]),
			"capped": bool(pb["capped"]),
			"source": String(base["source"]),
			"theme": faction_id,
			"group": String(pb["group"]),
			"slots_source": "faction_profile",
			"race": race_id,
			"race_known": _races.has(race_id),
			"faction": String(resolved.get("id", "")),
			"faction_known": String(resolved.get("id", "")) != "",
		}
	var race_known := _races.has(race_id)
	var extra := 0
	if race_known:
		extra = _as_int(_races[race_id].get("extra_attack_slots"), 0)
	var raw := int(base["value"]) + extra
	var slots := clampi(raw, 1, MAX_ATTACK_SLOTS_CAP)
	return {
		"slots": slots,
		"base": int(base["value"]),
		"extra": extra,
		"raw": raw,
		"cap": MAX_ATTACK_SLOTS_CAP,
		"capped": raw != slots,
		"source": String(base["source"]),
		"theme": "",
		"group": "",
		"slots_source": "race",
		"race": race_id,
		"race_known": race_known,
		"faction": faction_id,
		"faction_known": FACTION.has_faction(faction_id),
	}


# --- Goals -------------------------------------------------------------------

## Tareas de un paquete de IA, con la herencia resuelta (hijo primero).
##   {ok, error, package, name, clears_existing_jobs, signal_func,
##    channels:{leader,squad,squad2,slave}, goals:[{channel,task,name,
##    start_hour,end_hour,weight,from,depth}], inherits_from, chain, leads_to,
##    tasks:{id:{name,classification,targeting,ending,task}}, warning}
## El entero `task` es el enum `AI_TASK` crudo: no hay tabla de nombres.
static func goals(package_id: String) -> Dictionary:
	var out := {
		"ok": false,
		"error": "",
		"package": package_id,
		"name": "",
		"clears_existing_jobs": false,
		"signal_func": 0,
		"channels": {"leader": [], "squad": [], "squad2": [], "slave": []},
		"goals": [],
		"inherits_from": [],
		"chain": [],
		"leads_to": [],
		"tasks": {},
		"warning": "",
	}
	var package := FACTION.ai_package(package_id)
	if package.is_empty():
		return _error(out, "paquete_desconocido")

	var all_tasks: Dictionary = FACTION.data()["tasks"]
	var chain := []
	var visited := {package_id: true}
	var queue := [{"id": package_id, "depth": 0}]
	var head := 0
	while head < queue.size():
		var item: Dictionary = queue[head]
		head += 1
		var current_id := String(item["id"])
		var depth := int(item["depth"])
		var current: Dictionary = FACTION.ai_package(current_id)
		if current.is_empty():
			continue
		chain.append(current_id)
		for channel in GOAL_CHANNELS:
			for goal in FACTION.goals(current_id, String(channel)):
				var entry: Dictionary = goal.duplicate()
				entry["channel"] = String(channel)
				entry["from"] = current_id
				entry["depth"] = depth
				out["channels"][channel].append(entry)
				out["goals"].append(entry)
				var task_id := String(entry.get("task", ""))
				if task_id != "" and not out["tasks"].has(task_id):
					var raw: Dictionary = all_tasks.get(task_id, {})
					out["tasks"][task_id] = {
						"name": String(raw.get("name", "")),
						"classification": _as_int(raw.get("classification"), 0),
						"targeting": _as_int(raw.get("targeting"), 0),
						"ending": _as_int(raw.get("ending"), 0),
						"task": _as_int(raw.get("task"), 0),
					}
		if depth >= MAX_INHERITANCE_DEPTH:
			continue
		for parent in current.get("inherits_from", []):
			var parent_id := String(parent)
			if parent_id == "" or visited.has(parent_id):
				continue
			visited[parent_id] = true
			queue.append({"id": parent_id, "depth": depth + 1})

	if (out["goals"] as Array).is_empty():
		_append_warning(out, "paquete_sin_goals")
	out["ok"] = true
	out["name"] = String(package.get("name", ""))
	out["clears_existing_jobs"] = bool(package.get("clears_existing_jobs", false))
	out["signal_func"] = _as_int(package.get("signal_func"), 0)
	out["inherits_from"] = package.get("inherits_from", []).duplicate()
	out["chain"] = chain
	out["leads_to"] = package.get("leads_to", []).duplicate()
	return out


# --- Condiciones de aparicion ------------------------------------------------

## Acepta el resultado de `squad_for()` o el id de una plantilla.
## `world_state` = {strid: valor} (o {"states": {...}}).
## Devuelve {ok, error, squad, evaluated, conditions, passed, failed, unknown,
## warning}. Sin estado: `evaluated = false`, `ok = true` y aviso.
static func can_spawn(squad, world_state := {}) -> Dictionary:
	var out := {
		"ok": false,
		"error": "",
		"squad": "",
		"evaluated": false,
		"conditions": 0,
		"passed": 0,
		"failed": [],
		"unknown": [],
		"warning": "",
	}
	var conditions := []
	if squad is Dictionary:
		out["squad"] = String(squad.get("template", ""))
		var raw = squad.get("conditions", [])
		if raw is Array:
			conditions = raw
	elif squad is String:
		out["squad"] = squad
		if not FACTION.has_squad(squad):
			return _error(out, "escuadra_desconocida")
		conditions = FACTION.spawn_conditions(squad)
	else:
		return _error(out, "escuadra_invalida")
	out["conditions"] = conditions.size()
	if conditions.is_empty():
		out["ok"] = true
		out["warning"] = "sin_condiciones"
		return out

	var states := {}
	if world_state is Dictionary:
		if world_state.get("states") is Dictionary:
			states = world_state["states"]
		else:
			states = world_state
	if states.is_empty():
		out["ok"] = true
		out["warning"] = "world_state_ausente: WORLD_EVENT_STATE no esta en el volcado"
		return out

	out["evaluated"] = true
	for condition in conditions:
		if not (condition is Dictionary):
			continue
		var strid := String(condition.get("strid", ""))
		if strid == "" or not states.has(strid):
			out["unknown"].append(strid)
			continue
		if _as_int(states[strid], 0) == _as_int(condition.get("value"), 0):
			out["passed"] = int(out["passed"]) + 1
		else:
			out["failed"].append(strid)
	out["ok"] = (out["failed"] as Array).is_empty() and (out["unknown"] as Array).is_empty()
	return out
