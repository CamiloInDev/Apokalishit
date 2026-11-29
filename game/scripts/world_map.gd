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
## POSICIONES (carril AS2, `game/data/world_positions.json`)
## --------------------------------------------------------
##   WorldMap.town_position(id, world := "") -> Dictionary
##   WorldMap.distance_towns(a, b, world := "") -> float      (-1.0 si falta)
##   WorldMap.nearest_town(x, z, world := "") -> Dictionary
##   WorldMap.towns_in_radius(x, z, r, world := "") -> Array
##   WorldMap.zone_for_town(id, world := "") -> Array
##   WorldMap.position_status(id) -> Dictionary
##   WorldMap.world_ids() / WorldMap.has_position(id, world := "")
##   Las coordenadas son de Kenshi en unidades (1 u = 0,1 m), plano x/z; la `y`
##   solo se usa cuando `y_status` es `measured` (en base casi todo es -99).
##   Un pueblo puede estar colocado en varios mundos: `world` vacio usa la
##   posicion de referencia del JSON (base primero), y un mundo explicito
##   devuelve solo esa colocacion (nunca cae a otro mundo).
##
## QUE ESTA MEDIDO Y QUE ES DERIVADO (docs/m3-mundo.md)
## ---------------------------------------------------
## Medido: nombre, strid, faccion, banderas, radios, artefactos, listas de
## residentes/bar/roaming (numero y prioridad/probabilidad), condiciones
## crudas, precios locales y basura/botin referenciados.
## Derivado (y marcado como tal en el JSON): poblacion (numero x tamano de
## plantilla), guarnicion (residentes con composicion que no son tenderos),
## tiendas/vendedores (interseccion con economy.shops) y color (de la FACTION).
## Posiciones: `world_positions.json` (carril AN) trae 403 colocaciones medidas
## en 4 mundos; aqui se leen sin mezclar mundos ni copiar el archivo.
## Faltan: `WORLD_EVENT_STATE`, `BUILDING`, `MATERIAL_SPEC` e `ITEMS_CULTURE`
## (no estan en el volcado).

const AI := preload("res://scripts/ai_director.gd")
const FACTION := preload("res://scripts/faction.gd")

const TOWNS_PATH := "res://data/towns.json"
const POSITIONS_PATH := "res://data/world_positions.json"

## `distance_towns` / `nearest_town` no usan `0.0` como "no hay distancia"
## (dos pueblos pueden estar a 0); el centinela es -1.0.
const NO_DISTANCE := -1.0

static var _data := {}
static var _towns := {}
static var _loaded := false

static var _positions := {}
static var _pos_towns := {}
static var _placements: Array = []
static var _zones: Array = []
static var _worlds: Array = []
static var _pos_loaded := false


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
	_positions = {}
	_pos_towns = {}
	_placements = []
	_zones = []
	_worlds = []
	_pos_loaded = false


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

# --- Posiciones (world_positions.json) ---------------------------------------
#
# Coordenadas de Kenshi (1 u = 0,1 m) en el plano x/z. Un pueblo puede estar
# colocado en varios mundos; `world` vacio usa `towns[].position` del JSON
# (mundo base primero, luego el primer mundo de la cadena) y un mundo explicito
# solo devuelve esa colocacion. Cualquier mundo que no exista devuelve vacio:
# no se cae a `base` por error de nombre.

static func _load_positions() -> void:
	if _pos_loaded:
		return
	_pos_loaded = true
	var file := FileAccess.open(POSITIONS_PATH, FileAccess.READ)
	if file == null:
		push_error("WorldMap: no se pudo abrir " + POSITIONS_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("WorldMap: JSON invalido en " + POSITIONS_PATH)
		return
	_positions = parsed
	for entry in _positions.get("towns", []):
		if not (entry is Dictionary):
			continue
		var town_id := _text(entry.get("id", ""))
		if town_id != "":
			_pos_towns[town_id] = entry
	var placements = _positions.get("placements", [])
	if placements is Array:
		_placements = placements
	var zones = _positions.get("zones", [])
	if zones is Array:
		_zones = zones
	for world in _positions.get("worlds", []):
		if world is Dictionary and _text(world.get("id", "")) != "":
			_worlds.append(_text(world["id"]))


## Datos crudos del JSON de posiciones (solo lectura).
static func positions_data() -> Dictionary:
	_load_positions()
	return _positions


static func world_ids() -> Array:
	_load_positions()
	return _worlds.duplicate()


static func has_position(town_id: String, world := "") -> bool:
	return not town_position(town_id, world).is_empty()


## Posicion de referencia o de un mundo concreto, sin copiar el JSON.
static func _raw_position(town_id: String, world: String) -> Dictionary:
	_load_positions()
	var entry = _pos_towns.get(town_id)
	if not (entry is Dictionary):
		return {}
	if world == "":
		var reference = entry.get("position")
		return reference if reference is Dictionary else {}
	if not _worlds.has(world):
		return {}
	var by_world = entry.get("positions_by_world")
	if not (by_world is Dictionary):
		return {}
	var value = by_world.get(world)
	return value if value is Dictionary else {}


## Copia normalizada de una posicion:
##   {id, name, world, x, y, z, y_status, has_altitude, derived, placement[, from]}
## `has_altitude` es true solo con `y_status == "measured"`; en la base casi
## todo es `sentinel` (-99) o `flat` (0) y la `y` no sirve como altura.
## Devuelve {} si el pueblo no existe, no tiene posicion o el mundo no existe.
## Con `world` explicito solo valen las colocaciones reales de ese mundo: una
## posicion derivada (heredada por `override_town`) solo sale sin mundo.
static func town_position(town_id: String, world := "") -> Dictionary:
	_load_positions()
	var entry = _pos_towns.get(town_id)
	if not (entry is Dictionary):
		return {}
	var raw := _raw_position(town_id, world)
	if raw.is_empty():
		return {}
	var x := float(raw.get("x", 0.0))
	var z := float(raw.get("z", 0.0))
	if not (is_finite(x) and is_finite(z)):
		return {}
	var y := float(raw.get("y", 0.0))
	if not is_finite(y):
		y = 0.0
	var y_status := _text(raw.get("y_status", ""))
	var out := {
		"id": town_id,
		"name": _text(entry.get("name", "")),
		"world": _text(raw.get("world", world)),
		"x": x,
		"y": y,
		"z": z,
		"y_status": y_status,
		"has_altitude": y_status == "measured",
		"derived": bool(raw.get("derived", false)),
		"placement": int(raw.get("placement", -1)),
	}
	if raw.has("from"):
		out["from"] = _text(raw["from"])
	return out


static func _xz_distance(x0: float, z0: float, x1: float, z1: float) -> float:
	var dx := x0 - x1
	var dz := z0 - z1
	var value := sqrt(dx * dx + dz * dz)
	return value if is_finite(value) else NO_DISTANCE


## Distancia en el plano x/z (unidades; x0.1 = metros). Dos pueblos del mismo
## mundo son comparables; si alguno no tiene posicion devuelve NO_DISTANCE
## (-1.0). `world` vacio usa la posicion de referencia de cada uno.
static func distance_towns(a: String, b: String, world := "") -> float:
	if a == "" or b == "":
		return NO_DISTANCE
	var pos_a := town_position(a, world)
	var pos_b := town_position(b, world)
	if pos_a.is_empty() or pos_b.is_empty():
		return NO_DISTANCE
	return _xz_distance(float(pos_a["x"]), float(pos_a["z"]), float(pos_b["x"]), float(pos_b["z"]))


## Pueblo con posicion mas cercana a (x, z) en el mundo pedido. Devuelve la misma
## forma que `town_position` mas `distance`, o {} si no hay ninguno.
static func nearest_town(x: float, z: float, world := "") -> Dictionary:
	if not (is_finite(x) and is_finite(z)):
		return {}
	_load_positions()
	if world != "" and not _worlds.has(world):
		return {}
	var best := {}
	var best_distance := INF
	for town_id in _pos_towns.keys():
		var pos := town_position(town_id, world)
		if pos.is_empty():
			continue
		var distance := _xz_distance(x, z, float(pos["x"]), float(pos["z"]))
		if distance < best_distance:
			best_distance = distance
			best = pos
	if best.is_empty():
		return {}
	best["distance"] = best_distance
	return best


## Pueblos a <= r del punto, de mas cerca a mas lejos (cada uno con `distance`).
## Solo posiciones de referencia: un pueblo colocado varias veces cuenta una.
static func towns_in_radius(x: float, z: float, r: float, world := "") -> Array:
	var out := []
	if not (is_finite(x) and is_finite(z) and is_finite(r)) or r <= 0.0:
		return out
	_load_positions()
	if world != "" and not _worlds.has(world):
		return out
	for town_id in _pos_towns.keys():
		var pos := town_position(town_id, world)
		if pos.is_empty():
			continue
		var distance := _xz_distance(x, z, float(pos["x"]), float(pos["z"]))
		if distance <= r:
			pos["distance"] = distance
			out.append(pos)
	out.sort_custom(_near_first)
	return out


static func _near_first(a: Dictionary, b: Dictionary) -> bool:
	return float(a.get("distance", INF)) < float(b.get("distance", INF))


## Zonas con edificios colgadas de las colocaciones de un pueblo
## (`zones[].nearest_placement` -> `placements[].town`). Devuelve resumenes:
##   {world, index, file, centroid, building_count, link, nearest_distance,
##    placement}
## 241 zonas no tienen pueblo y no aparecen. `link` es `zone_cell` (medido) o
## `nearest` (derivado, <= 2000 u).
static func zone_for_town(town_id: String, world := "") -> Array:
	_load_positions()
	var out := []
	if not _pos_towns.has(town_id):
		return out
	for zone in _zones:
		if not (zone is Dictionary):
			continue
		var zone_world := _text(zone.get("world", ""))
		if world != "" and zone_world != world:
			continue
		var raw_index = zone.get("nearest_placement")
		if raw_index == null:
			continue
		var placement_index := int(raw_index)
		if placement_index < 0 or placement_index >= _placements.size():
			continue
		var placement = _placements[placement_index]
		if not (placement is Dictionary):
			continue
		if _text(placement.get("town", "")) != town_id:
			continue
		out.append({
			"world": zone_world,
			"index": zone.get("index", []),
			"file": _text(zone.get("file", "")),
			"centroid": zone.get("centroid", []),
			"building_count": int(zone.get("building_count", 0)),
			"link": _text(zone.get("link", "")),
			"nearest_distance": float(zone.get("nearest_distance", 0.0)),
			"placement": placement_index,
		})
	out.sort_custom(_zone_first)
	return out


static func _zone_first(a: Dictionary, b: Dictionary) -> bool:
	var wa := _worlds.find(_text(a.get("world", "")))
	var wb := _worlds.find(_text(b.get("world", "")))
	if wa != wb:
		return wa < wb
	return _index_first(a.get("index", []), b.get("index", []))


static func _index_first(a, b) -> bool:
	if not (a is Array) or not (b is Array):
		return false
	var ax := int(a[0]) if a.size() > 0 else 0
	var az := int(a[1]) if a.size() > 1 else 0
	var bx := int(b[0]) if b.size() > 0 else 0
	var bz := int(b[1]) if b.size() > 1 else 0
	if ax != bx:
		return ax < bx
	return az < bz


## Estado de la posicion de un pueblo, sin inventar:
##   status: "medida"    colocada en el townlist de algun mundo
##           "derivada"  heredada por `override_town` de otro pueblo
##           "ausente"   pueblo conocido, sin posicion en ningun mundo
##           "desconocido" id que no esta en towns.json ni en el volcado
##     {ok, id, name, status, error, world, worlds, x, z, y_status,
##      has_altitude, derived}
## `ok` es true tambien para "ausente": el dato se consulto y no existe.
static func position_status(town_id: String) -> Dictionary:
	_load_positions()
	var out := {
		"ok": false,
		"id": town_id,
		"name": "",
		"status": "desconocido",
		"error": "",
		"world": "",
		"worlds": [],
		"x": 0.0,
		"z": 0.0,
		"y_status": "",
		"has_altitude": false,
		"derived": false,
	}
	var entry = _pos_towns.get(town_id)
	if not (entry is Dictionary) and not has_town(town_id):
		out["error"] = "pueblo_desconocido"
		return out
	out["ok"] = true
	if entry is Dictionary:
		out["name"] = _text(entry.get("name", ""))
		var worlds = entry.get("worlds", [])
		out["worlds"] = worlds if worlds is Array else []
	var pos := town_position(town_id, "")
	if pos.is_empty():
		out["status"] = "ausente"
		out["error"] = "sin_posicion"
		if out["name"] == "":
			out["name"] = town_name(town_id)
		return out
	out["derived"] = bool(pos["derived"])
	out["status"] = "derivada" if out["derived"] else "medida"
	out["world"] = _text(pos["world"])
	out["x"] = float(pos["x"])
	out["z"] = float(pos["z"])
	out["y_status"] = _text(pos["y_status"])
	out["has_altitude"] = bool(pos["has_altitude"])
	if out["name"] == "":
		out["name"] = _text(pos.get("name", ""))
	return out
