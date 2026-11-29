class_name WorldMap
extends RefCounted
## Pueblos de M3 (carril AG): lee `game/data/towns.json` y resuelve su
## guarnicion con el arbitro de IA de M2. NO genera escenas ni toca la arena:
## `arena_model.gd`, `fighter.gd` y `ai_director.gd` quedan como estan.
##
## QUE HACE
## --------
##   WorldMap.town(id) -> Dictionary            ({} si no existe)
##   WorldMap.towns_of(faccion) -> Array        de registros de pueblo
##   WorldMap.garrison(id) -> Array             guarnicion derivada del JSON
##   WorldMap.population(id) -> Dictionary      {min,max,source,declared,note}
##   WorldMap.vendor_ids(id) / shop_ids(id)
##   WorldMap.spawn_guards(id, semilla) -> Dictionary
##       Elige el rol segun lo que el pueblo declara (residents > bar >
##       roaming > default_resident > default), pide la escuadra a
##       `AIDirector.squad_for` y la pasa por `AIDirector.can_spawn`. Determinista
##       para la misma semilla.
##
## QUE ESTA MEDIDO Y QUE ES DERIVADO (docs/m3-mundo.md)
## ---------------------------------------------------
## Medido: nombre, strid, faccion, banderas, radios, artefactos, listas de
## residentes/bar/roaming (numero y prioridad/probabilidad), condiciones
## crudas, precios locales y basura/botin referenciados.
## Derivado (y marcado como tal en el JSON): poblacion (numero x tamano de
## plantilla), guarnicion (residentes con composicion que no son tenderos),
## tiendas/vendedores (interseccion con economy.shops) y color (de la FACTION).
## Faltan: posiciones, `WORLD_EVENT_STATE`, `BUILDING`, `MATERIAL_SPEC` e
## `ITEMS_CULTURE` (no estan en el volcado).

const AI := preload("res://scripts/ai_director.gd")
const FACTION := preload("res://scripts/faction.gd")

const TOWNS_PATH := "res://data/towns.json"

static var _data := {}
static var _towns := {}
static var _loaded := false


# --- Carga -------------------------------------------------------------------

## Texto seguro: JSON trae null y `str(null)` daria "<null>".
static func _text(value) -> String:
	if value == null:
		return ""
	return str(value)


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var file := FileAccess.open(TOWNS_PATH, FileAccess.READ)
	if file == null:
		push_error("WorldMap: no se pudo abrir " + TOWNS_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("WorldMap: JSON invalido en " + TOWNS_PATH)
		return
	_data = parsed
	for entry in _data.get("towns", []):
		if not (entry is Dictionary):
			continue
		var town_id := _text(entry.get("id", ""))
		if town_id != "":
			_towns[town_id] = entry


## Solo para tests: vuelve a leer el JSON.
static func reload() -> void:
	_data = {}
	_towns = {}
	_loaded = false


static func data() -> Dictionary:
	_load()
	return _data


static func layouts() -> Array:
	_load()
	var out: Array = _data.get("layouts", [])
	return out


# --- Consultas ---------------------------------------------------------------

static func has_town(town_id: String) -> bool:
	_load()
	return _towns.has(town_id)


static func town(town_id: String) -> Dictionary:
	_load()
	var entry = _towns.get(town_id, {})
	return entry if entry is Dictionary else {}


static func town_ids() -> Array:
	_load()
	var ids := []
	for entry in _data.get("towns", []):
		if entry is Dictionary and _text(entry.get("id", "")) != "":
			ids.append(_text(entry["id"]))
	return ids


static func town_name(town_id: String) -> String:
	return _text(town(town_id).get("name", ""))


## Registros completos de los pueblos de una faccion. Por defecto solo los
## activos: `include_removed = true` tambien devuelve los marcados REMOVED.
static func towns_of(faction_id: String, include_removed := false) -> Array:
	_load()
	var out := []
	for entry in _data.get("towns", []):
		if not (entry is Dictionary):
			continue
		if _text(entry.get("faction", "")) != faction_id:
			continue
		if not include_removed and bool(entry.get("removed", false)):
			continue
		out.append(entry)
	return out


static func garrison(town_id: String) -> Array:
	var town_entry := town(town_id)
	if town_entry.is_empty():
		return []
	var out: Array = town_entry.get("garrison", [])
	return out


static func population(town_id: String) -> Dictionary:
	var town_entry := town(town_id)
	if town_entry.is_empty():
		return {}
	var value = town_entry.get("population")
	return value if value is Dictionary else {}


static func vendor_ids(town_id: String) -> Array:
	var out := []
	for vendor in town(town_id).get("vendors", []):
		if vendor is Dictionary and _text(vendor.get("id", "")) != "":
			out.append(_text(vendor["id"]))
	return out


static func shop_ids(town_id: String) -> Array:
	var out := []
	for shop in town(town_id).get("shops", []):
		if shop is Dictionary and _text(shop.get("id", "")) != "":
			out.append(_text(shop["id"]))
	return out


## Condiciones crudas de aparicion (`ref.world state`). No se evaluan:
## `WORLD_EVENT_STATE` no esta en el volcado.
static func conditions(town_id: String) -> Array:
	var out: Array = town(town_id).get("conditions", [])
	return out


## Rol de escuadra que el pueblo declara, en el orden del FCS.
static func guard_role(town_id: String) -> String:
	var town_entry := town(town_id)
	if town_entry.is_empty():
		return ""
	var residents_list = town_entry.get("residents", [])
	if residents_list is Array and not residents_list.is_empty():
		return "residents"
	var bar_list = town_entry.get("bar_squads", [])
	if bar_list is Array and not bar_list.is_empty():
		return "bar"
	var roaming_list = town_entry.get("roaming_squads", [])
	if roaming_list is Array and not roaming_list.is_empty():
		return "roaming"
	if town_entry.get("default_resident") is Dictionary:
		return "default_resident"
	return "default"


# --- Guarnicion --------------------------------------------------------------

## Escuadra de guardia para un pueblo.
##   {ok, error, town, town_name, faction, role, seed, template, template_name,
##    size, members, leader, leaders, ai_packages, conditions, spawn_allowed,
##    spawn_gate, template_in_town, population, garrison}
##
## `ok` es true solo si el pueblo existe, no esta retirado, tiene faccion y el
## arbitro devuelve composicion. Si el pueblo declara residentes, el rol es
## `residents` y se avisa en `template_in_town` si la plantilla elegida no esta
## entre las que el pueblo lista (el arbitro tira de la FACCIÓN, no del pueblo).
static func spawn_guards(town_id: String, seed := 0) -> Dictionary:
	var out := {
		"ok": false,
		"error": "",
		"town": town_id,
		"town_name": "",
		"faction": "",
		"role": "",
		"role_used": "",
		"seed": int(seed),
		"template": "",
		"template_name": "",
		"size": 0,
		"members": [],
		"leader": "",
		"leaders": [],
		"ai_packages": [],
		"conditions": [],
		"spawn_allowed": false,
		"spawn_gate": {},
		"template_in_town": false,
		"population": {},
		"garrison": [],
	}
	var town_entry := town(town_id)
	if town_entry.is_empty():
		out["error"] = "pueblo_desconocido"
		return out
	out["town_name"] = _text(town_entry.get("name", ""))
	out["population"] = town_entry.get("population", {})
	out["garrison"] = town_entry.get("garrison", [])
	if bool(town_entry.get("removed", false)):
		out["error"] = "pueblo_retirado"
		return out
	var faction_id := _text(town_entry.get("faction", ""))
	out["faction"] = faction_id
	if faction_id == "":
		out["error"] = "pueblo_sin_faccion"
		return out
	if not FACTION.has_faction(faction_id):
		out["error"] = "faccion_desconocida"
		return out

	var role := guard_role(town_id)
	out["role"] = role
	var roll := AI.squad_for(faction_id, role, int(seed))
	out["role_used"] = _text(roll.get("role_used", role))
	if not bool(roll.get("ok", false)):
		out["error"] = _text(roll.get("error", "escuadra_sin_composicion"))
		return out

	out["template"] = _text(roll.get("template", ""))
	out["template_name"] = _text(roll.get("template_name", ""))
	out["size"] = int(roll.get("size", 0))
	out["members"] = roll.get("members", [])
	out["leader"] = _text(roll.get("leader", ""))
	out["leaders"] = roll.get("leaders", [])
	out["ai_packages"] = roll.get("ai_packages", [])
	# Condiciones de la PLANTILLA (spawn_conditions); las del pueblo se
	# consultan con `WorldMap.conditions(id)` y no se evaluan.
	out["conditions"] = roll.get("conditions", [])

	# Sin `WORLD_EVENT_STATE` el arbitro deja pasar y lo avisa; se conserva el
	# desglose para que el llamante sepa que no se evaluo nada.
	var gate := AI.can_spawn(roll, {})
	out["spawn_gate"] = gate
	out["spawn_allowed"] = bool(gate.get("ok", false))

	var listed := {}
	for key in ["residents", "bar_squads", "roaming_squads"]:
		for ref in town_entry.get(key, []):
			if ref is Dictionary and _text(ref.get("squad", "")) != "":
				listed[_text(ref["squad"])] = true
	out["template_in_town"] = listed.has(out["template"])

	out["ok"] = out["spawn_allowed"] and out["size"] > 0
	if not out["ok"] and out["error"] == "":
		out["error"] = "guarnicion_vacia"
	return out
