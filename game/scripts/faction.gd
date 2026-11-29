class_name Faction
extends RefCounted
## Facciones, relaciones y escuadras de Kenshi medidas en el FCS (carril T, M2).
##
## QUE HACE
## --------
## Lee `game/data/factions.json`, `squads.json` y `ai_packages.json` (los genera
## `scripts/export_factions_json.py`) y responde tres preguntas, sin tocar la
## arena ni el combate:
##
##   Faction.relation(a, b)      -> -100..+100
##   Faction.is_hostile(a, b)    -> bool (segun `enemy_threshold` de `a`)
##   Faction.is_allied(a, b)     -> bool (>= ALLY_MIN)
##   Faction.squad_for(f, role)  -> ids de `squads.json` para ese rol
##
## QUE ESTA MEDIDO Y QUE ES HIPOTESIS (docs/m2-facciones.md)
## --------------------------------------------------------
## Medido: los valores de `ref.relations` (-100..100), `default relation`,
## `enemy classification` (max relacion para ser enemigo), los roles de escuadra
## y sus cantidades, y el reparto faccion -> escuadra.
##
## HIPOTESIS:
##   - ALLY_MIN = 50: Kenshi no publica un umbral de alianza; solo el de enemigo.
##   - Si dos facciones declaran valores distintos para la misma pareja (pasa en
##     5 parejas del volcado), gana la primera declaracion en orden de fichero
##     (nombre alfabetico). `relation_conflict()` lo delata.
##   - `squad_for()` devuelve TODAS las plantillas del rol, sin tirada: el
##     `count`/`priority` de cada una viaja en `squad_refs()`.
##
## No consume `race_stats.json`: un miembro de escuadra trae su `character_id`
## ya resuelto y `animal_name` para los animales.

const FACTIONS_PATH := "res://data/factions.json"
const SQUADS_PATH := "res://data/squads.json"
const AI_PATH := "res://data/ai_packages.json"

## Umbral de alianza propio (Kenshi no lo declara). Ver docstring.
const ALLY_MIN := 50

## `long.enemy classification` por defecto cuando la faccion no lo trae.
const DEFAULT_ENEMY_THRESHOLD := -10
const DEFAULT_RELATION := 0

## Relacion de una faccion consigo misma (Kenshi no la declara; es una regla
## nuestra para que `relation(a, a)` no devuelva "neutral").
const SELF_RELATION := 100

const SQUAD_ROLES := ["default", "bar", "roaming", "special", "residents"]

static var _cache := {}


# --- Carga -------------------------------------------------------------------
static func load_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Faction: no se pudo abrir " + path)
		return null
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("Faction: JSON invalido en " + path)
	return parsed


## Indices por id. Se construye una vez por proceso.
static func data(factions_path := FACTIONS_PATH, squads_path := SQUADS_PATH,
		ai_path := AI_PATH) -> Dictionary:
	if not _cache.is_empty():
		return _cache
	var factions_doc = load_json(factions_path)
	var squads_doc = load_json(squads_path)
	var ai_doc = load_json(ai_path)
	var factions := {}
	var squads := {}
	var tasks := {}
	var packages := {}
	if factions_doc is Dictionary:
		for entry in factions_doc.get("factions", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				factions[String(entry["id"])] = entry
	if squads_doc is Dictionary:
		for entry in squads_doc.get("squads", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				squads[String(entry["id"])] = entry
	if ai_doc is Dictionary:
		for entry in ai_doc.get("tasks", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				tasks[String(entry["id"])] = entry
		for entry in ai_doc.get("packages", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				packages[String(entry["id"])] = entry
	_cache = {
		"factions": factions,
		"squads": squads,
		"tasks": tasks,
		"packages": packages,
		"pairs": _build_pairs(factions),
		"meta": {
			"factions": factions_doc.get("meta", {}) if factions_doc is Dictionary else {},
			"squads": squads_doc.get("meta", {}) if squads_doc is Dictionary else {},
			"ai": ai_doc.get("meta", {}) if ai_doc is Dictionary else {},
		},
	}
	if factions.is_empty() or squads.is_empty():
		push_error("Faction: faltan facciones o escuadras")
	return _cache


## Solo para tests: vuelve a leer los JSON.
static func reload() -> void:
	_cache = {}


static func _pair_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


## Pareja -> {value, declared_by, conflict}. Gana la PRIMERA declaracion (el
## orden de `factions` es alfabetico por nombre, asi que es determinista).
static func _build_pairs(factions: Dictionary) -> Dictionary:
	var pairs := {}
	for faction_id in factions:
		var faction: Dictionary = factions[faction_id]
		for relation in faction.get("relations", []):
			if not (relation is Dictionary):
				continue
			var target := String(relation.get("faction_id", ""))
			if target == "" or target == String(faction_id):
				continue
			var key := _pair_key(String(faction_id), target)
			var value := int(relation.get("value", 0))
			if not pairs.has(key):
				pairs[key] = {
					"value": value,
					"declared_by": String(faction_id),
					"conflict": false,
				}
			elif int(pairs[key]["value"]) != value:
				pairs[key]["conflict"] = true
	return pairs


# --- Consultas ---------------------------------------------------------------
static func has_faction(faction_id: String) -> bool:
	return data()["factions"].has(faction_id)


static func has_squad(squad_id: String) -> bool:
	return data()["squads"].has(squad_id)


static func faction_ids() -> Array:
	var factions: Dictionary = data()["factions"]
	var ids: Array = factions.keys()
	ids.sort()
	return ids


static func squad_ids() -> Array:
	var squads: Dictionary = data()["squads"]
	var ids: Array = squads.keys()
	ids.sort()
	return ids


static func get_faction(faction_id: String) -> Dictionary:
	var factions: Dictionary = data()["factions"]
	if not factions.has(faction_id):
		return {}
	return factions[faction_id]


static func get_squad(squad_id: String) -> Dictionary:
	var squads: Dictionary = data()["squads"]
	if not squads.has(squad_id):
		return {}
	return squads[squad_id]


static func faction_name(faction_id: String) -> String:
	return String(get_faction(faction_id).get("name", ""))


static func squad_name(squad_id: String) -> String:
	return String(get_squad(squad_id).get("name", ""))


## Umbral de enemistad de `faction_id` (max relacion que considera enemiga).
static func enemy_threshold(faction_id: String) -> int:
	var faction := get_faction(faction_id)
	if faction.has("enemy_threshold") and faction["enemy_threshold"] != null:
		return int(faction["enemy_threshold"])
	return DEFAULT_ENEMY_THRESHOLD


static func default_relation(faction_id: String) -> int:
	var faction := get_faction(faction_id)
	if faction.has("default_relation") and faction["default_relation"] != null:
		return int(faction["default_relation"])
	return DEFAULT_RELATION


## Relacion entre dos facciones, SIMETRICA: si solo una la declara, vale para
## las dos; si ninguna, la `default_relation` de `a`.
static func relation(a: String, b: String) -> int:
	if a == b:
		return SELF_RELATION if has_faction(a) else DEFAULT_RELATION
	var pairs: Dictionary = data()["pairs"]
	var key := _pair_key(a, b)
	if pairs.has(key):
		return int(pairs[key]["value"])
	return default_relation(a)


## Quien declaro la pareja ("a", "b", "ambas" o "ninguna").
static func relation_source(a: String, b: String) -> String:
	var pairs: Dictionary = data()["pairs"]
	var key := _pair_key(a, b)
	if not pairs.has(key):
		return "ninguna"
	var declared_by := String(pairs[key]["declared_by"])
	var other := b if declared_by == a else a
	var other_declares := false
	var other_faction := get_faction(other)
	for item in other_faction.get("relations", []):
		if item is Dictionary and String(item.get("faction_id", "")) == declared_by:
			other_declares = true
			break
	if declared_by == a:
		return "ambas" if other_declares else "a"
	return "ambas" if other_declares else "b"


## Las dos facciones declaran valores distintos para la misma pareja.
static func relation_conflict(a: String, b: String) -> bool:
	var pairs: Dictionary = data()["pairs"]
	var key := _pair_key(a, b)
	return pairs.has(key) and bool(pairs[key]["conflict"])


## Enemigo si la relacion cae en o por debajo del umbral de `a`.
static func is_hostile(a: String, b: String) -> bool:
	if not has_faction(a) or not has_faction(b) or a == b:
		return false
	return relation(a, b) <= enemy_threshold(a)


## Aliado si la relacion llega a ALLY_MIN (umbral propio, ver docstring).
static func is_allied(a: String, b: String) -> bool:
	if not has_faction(a) or not has_faction(b) or a == b:
		return false
	return relation(a, b) >= ALLY_MIN


## "mismo" | "aliado" | "enemigo" | "neutral" | "desconocida"
static func relationship_label(a: String, b: String) -> String:
	if a == b:
		return "mismo"
	if not has_faction(a) or not has_faction(b):
		return "desconocida"
	if is_hostile(a, b):
		return "enemigo"
	if is_allied(a, b):
		return "aliado"
	return "neutral"


# --- Escuadras ---------------------------------------------------------------
## Entradas completas (`id`, `strid`, `count`, `priority`) del rol pedido.
## `role` = default | bar | roaming | special | residents | default_resident.
static func squad_refs(faction_id: String, role := "default") -> Array:
	var faction := get_faction(faction_id)
	if faction.is_empty():
		return []
	var refs = faction.get("squads", {})
	if not (refs is Dictionary):
		return []
	if role == "default_resident":
		var resident = refs.get("default_resident")
		return [resident] if resident is Dictionary else []
	var out := []
	for ref in refs.get(role, []):
		if ref is Dictionary:
			out.append(ref)
	return out


## Ids de escuadra del rol pedido (sin tirada: salen todas las plantillas).
static func squad_for(faction_id: String, role := "default") -> Array:
	var out := []
	for ref in squad_refs(faction_id, role):
		var squad_id := String(ref.get("id", ""))
		if squad_id != "" and has_squad(squad_id):
			out.append(squad_id)
	return out


## Faccion duena de la plantilla ("" si la plantilla no fija faccion).
static func squad_faction(squad_id: String) -> String:
	var squad := get_squad(squad_id)
	if squad.is_empty() or squad.get("faction") == null:
		return ""
	return String(squad["faction"])


## Composicion ya resuelta: tamano y miembros, sin tocar el JSON.
static func composition(squad_id: String) -> Dictionary:
	var squad := get_squad(squad_id)
	if squad.is_empty():
		return {}
	var members := []
	for member in squad.get("members", []):
		if not (member is Dictionary):
			continue
		members.append({
			"role": String(member.get("role", "")),
			"character": String(member.get("character_id", "")) if member.get("character_id") != null else "",
			"animal": String(member.get("animal_name", "")) if member.get("animal_name") != null else "",
			"min": int(member.get("min", 0)) if member.get("min") != null else 0,
			"max": int(member.get("max", 0)) if member.get("max") != null else 0,
			"chance": int(member.get("chance", 0)) if member.get("chance") != null else 0,
			"age": int(member.get("age", 0)) if member.get("age") != null else 0,
		})
	var size = squad.get("size", {})
	return {
		"id": squad_id,
		"name": String(squad.get("name", "")),
		"faction": squad_faction(squad_id),
		"kind": String(squad.get("kind", "")),
		"size": {
			"min": int(size.get("min", 0)) if size is Dictionary else 0,
			"max": int(size.get("max", 0)) if size is Dictionary else 0,
		},
		"members": members,
		"empty": bool(squad.get("composition_empty", members.is_empty())),
		"ai_packages": squad.get("ai_packages", []).duplicate(),
	}


## Condiciones de aparicion (`ref.world state`). WORLD_EVENT_STATE no esta en
## el volcado: se devuelven strids crudos, sin evaluar.
static func spawn_conditions(squad_id: String) -> Array:
	var squad := get_squad(squad_id)
	var out := []
	for condition in squad.get("spawn_state_raw", []):
		if condition is Dictionary:
			out.append({
				"strid": String(condition.get("strid", "")),
				"value": condition.get("value"),
			})
	return out


static func has_composition(squad_id: String) -> bool:
	var squad := get_squad(squad_id)
	return not squad.is_empty() and not bool(squad.get("composition_empty", false))


# --- IA (puente para M2, sin comportamiento) ---------------------------------
static func ai_package(package_id: String) -> Dictionary:
	var packages: Dictionary = data()["packages"]
	return packages.get(package_id, {})


## Goals de un canal ("leader" | "squad" | "squad2" | "slave") con la tarea
## resuelta: [{task, name, start_hour, end_hour, weight}].
static func goals(package_id: String, channel := "squad") -> Array:
	var package := ai_package(package_id)
	var tasks: Dictionary = data()["tasks"]
	var out := []
	for goal in package.get("goals", {}).get(channel, []):
		if not (goal is Dictionary):
			continue
		var task_id := String(goal.get("task", "")) if goal.get("task") != null else ""
		out.append({
			"task": task_id,
			"name": String(tasks.get(task_id, {}).get("name", "")),
			"start_hour": goal.get("start_hour"),
			"end_hour": goal.get("end_hour"),
			"weight": goal.get("weight"),
		})
	return out


static func task_count() -> int:
	return data()["tasks"].size()


static func package_count() -> int:
	return data()["packages"].size()
