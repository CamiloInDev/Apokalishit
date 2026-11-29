class_name GameState
extends RefCounted
## Guardado y carga de la partida (carril AR, M2/M3). Un solo archivo JSON
## versionado en `user://` con lo que el juego SABE serializar hoy:
##
##   {
##     "version": 1,
##     "created": "2026-11-29T18:40:12",          # UTC, se conserva al re-guardar
##     "player": { ...Fighter.serialize()... },    # FUENTE DE VERDAD del personaje
##     "equipment": {"weapon_id", "armor_id", "armor_set"},   # espejo de lectura
##     "inventory": {"id": qty},                              # espejo de lectura
##     "world": {                                  # solo si hay algo que guardar
##       "faction_relations": {"a|b": -40, ...},
##       "town_state": {"admag": {...}, ...}
##     }
##   }
##
## QUE HACE (y que NO)
## -------------------
##   GameState.save(path, fighter, world?) -> Dictionary
##   GameState.load(path, fighter?)        -> Dictionary   (aplica `Fighter.load_state`)
##   GameState.exists(path)                -> bool
##   GameState.clear(path)                 -> bool
##   GameState.metadata(path)              -> Dictionary   (resumen sin aplicar nada)
##
## - **No toca vida, sangre, stun ni heridas**: solo pasa el bloque `player` a
##   `Fighter.load_state()`, que por contrato guarda equipo e inventario
##   (`docs/m2-combate.md` §1.10). El estado de combate de la partida no esta
##   modelado todavia (ver `docs/m2-guardado.md` §5).
## - **No revienta**: un JSON corrupto, un archivo vacio, un `null` o una version
##   desconocida devuelven `{ok: false, error, message}` y dejan al luchador como
##   estaba. Los campos desconocidos se ignoran con un aviso en `warnings`.
## - **No duplica la verdad**: `player` manda; `equipment`/`inventory` existen
##   para leer el guardado sin conocer el formato del `Fighter` y, si faltara
##   `player` (archivo escrito a mano o de otro origen), se reconstruye el estado
##   desde ellos. Si los espejos no coinciden con `player`, gana `player` y se
##   avisa.
## - **No valida ids contra los catalogos**: eso lo hace `load_state` (descarta
##   lo que no existe y devuelve `false`). Aqui solo se valida la ESTRUCTURA
##   (tipos y rangos), que es lo que puede reventar el parseo.
##
## `world` es un contenedor: `faction_relations` usa la clave `"a|b"` de
## `Faction._pair_key` con valores -100..100 (fuera de rango se recorta) y
## `town_state` es `town_id -> {campo: valor}` libre. Los ids NO se validan
## contra `factions.json` / `towns.json`: un guardado de otra version del juego
## tiene que poder leerse (el consumidor decide que hace con lo que no conoce).
##
## ESCRITURA: se serializa a texto ANTES de abrir el archivo, asi que un error de
## serializacion no deja un archivo a medias. La escritura es directa (no hay
## `.tmp`): si el proceso muere justo durante `store_string`, el archivo queda
## invalido y `load()` lo informa sin romper (basta volver a guardar).

const VERSION := 1
## Version mas vieja que este codigo sabe leer. Solo existe la 1.
const MIN_VERSION := 1

const DEFAULT_PATH := "user://save.json"

## Claves que entiende cada bloque. Cualquier otra se ignora con aviso.
const ROOT_KEYS := ["version", "created", "player", "equipment", "inventory", "world"]
const PLAYER_KEYS := ["version", "label", "weapon_id", "armor_id", "armor_set", "inventory"]
const EQUIPMENT_KEYS := ["weapon_id", "armor_id", "armor_set"]
const WORLD_KEYS := ["faction_relations", "town_state"]


# --- API publica -------------------------------------------------------------

## Escribe el guardado. `fighter` tiene que exponer `serialize()` (un `Fighter`);
## `world` es opcional y vacio = no se escribe el bloque. Devuelve
## `{ok, path, version, created, bytes, warnings, player, world, error, message}`.
##
## Si ya habia un guardado VALIDO en `path`, conserva su `created` (es la fecha
## de creacion de la partida, no la del ultimo guardado).
static func save(path: String, fighter, world := {}) -> Dictionary:
	var out := _result(path)
	if path.strip_edges() == "":
		return _fail(out, "ruta_vacia", "la ruta del guardado esta vacia")
	if not (fighter is Object) or not fighter.has_method("serialize"):
		return _fail(out, "sin_luchador", "save() necesita un Fighter")
	var player = fighter.serialize()
	if not (player is Dictionary):
		return _fail(out, "luchador_no_serializable",
				"Fighter.serialize() no devolvio un Dictionary")
	var player_state: Dictionary = (player as Dictionary).duplicate(true)
	var warnings: Array = []
	var clean_world := _clean_world(world, warnings)
	var root := {
		"version": VERSION,
		"created": _created_for(path),
		"player": player_state,
		"equipment": _equipment_block(player_state),
		"inventory": _inventory_block(player_state),
	}
	if not clean_world.is_empty():
		root["world"] = clean_world
	var json := JSON.stringify(root, "\t")
	if json == "" or json.length() < 2:
		return _fail(out, "json_no_serializable", "no se pudo serializar el estado")
	var error := _write(path, json)
	if error != "":
		return _fail(out, "escritura", error)
	out["ok"] = true
	out["version"] = VERSION
	out["created"] = String(root["created"])
	out["bytes"] = json.to_utf8_buffer().size()
	out["warnings"] = warnings
	out["player"] = player_state
	out["equipment"] = _equipment_block(player_state)
	out["inventory"] = _inventory_block(player_state)
	out["world"] = clean_world
	return out


## Lee un guardado y, si se pasa un `fighter`, le aplica el bloque `player` con
## `Fighter.load_state()` (equipo e inventario; NO vida ni sangre).
##
## Devuelve `{ok, path, error, message, version, created, warnings, state,
## player, equipment, inventory, world, applied, fighter_ok}`. `state` es el
## objeto JSON crudo (util para depurar); `player` es lo que se aplico.
static func load(path: String, fighter = null) -> Dictionary:
	var out := _read(path)
	if not bool(out.get("ok", false)):
		return out
	if fighter != null:
		if not (fighter is Object) or not fighter.has_method("load_state"):
			return _fail(out, "sin_luchador",
					"load() recibio un objeto sin load_state(): " + str(fighter))
		out["applied"] = true
		out["fighter_ok"] = bool(fighter.load_state(out["player"]))
		if not out["fighter_ok"]:
			(out["warnings"] as Array).append(
					"el equipo o el inventario traian ids que no existen: se descarto lo malo")
	return out


static func exists(path: String) -> bool:
	if path.strip_edges() == "":
		return false
	return FileAccess.file_exists(path)


## Borra el guardado. `false` si no existia o no se pudo borrar.
static func clear(path: String) -> bool:
	if not exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK


## Resumen del guardado sin aplicarlo a nadie. Nunca falla en silencio:
## `{ok: false, error, message}` si el archivo no esta o no se puede leer.
##   {ok, path, error, message, exists, version, created, bytes, player_label,
##    weapon_id, armor_slots, inventory_ids, inventory_units, faction_relations,
##    towns, warnings}
static func metadata(path: String) -> Dictionary:
	var out := {
		"ok": false, "path": path, "error": "", "message": "", "exists": false,
		"version": 0, "created": "", "bytes": 0, "player_label": "",
		"weapon_id": "", "armor_slots": 0, "inventory_ids": 0,
		"inventory_units": 0, "faction_relations": 0, "towns": 0, "warnings": [],
	}
	out["exists"] = exists(path)
	if not out["exists"]:
		out["error"] = "no_existe"
		out["message"] = "no hay guardado en " + path
		return out
	var read := _read(path)
	out["warnings"] = read.get("warnings", [])
	if not bool(read.get("ok", false)):
		out["error"] = String(read.get("error", "lectura"))
		out["message"] = String(read.get("message", ""))
		return out
	out["ok"] = true
	out["version"] = int(read.get("version", 0))
	out["created"] = String(read.get("created", ""))
	out["bytes"] = _size(path)
	var player: Dictionary = read.get("player", {})
	out["player_label"] = String(player.get("label", ""))
	out["weapon_id"] = String(player.get("weapon_id", ""))
	var armor_set = player.get("armor_set", {})
	out["armor_slots"] = (armor_set as Dictionary).size() if armor_set is Dictionary else 0
	var inventory = player.get("inventory", {})
	if inventory is Dictionary:
		out["inventory_ids"] = (inventory as Dictionary).size()
		var units := 0
		for key in inventory:
			var qty = inventory[key]
			if qty is int or qty is float:
				units += int(qty)
		out["inventory_units"] = units
	var world: Dictionary = read.get("world", {})
	var relations = world.get("faction_relations", {})
	out["faction_relations"] = (relations as Dictionary).size() if relations is Dictionary else 0
	var towns = world.get("town_state", {})
	out["towns"] = (towns as Dictionary).size() if towns is Dictionary else 0
	return out


# --- Lectura (compartida por load() y metadata()) -----------------------------

## Parsea y valida el archivo, SIN aplicarlo a ningun luchador.
static func _read(path: String) -> Dictionary:
	var out := _result(path)
	if path.strip_edges() == "":
		return _fail(out, "ruta_vacia", "la ruta del guardado esta vacia")
	if not FileAccess.file_exists(path):
		return _fail(out, "no_existe", "no hay guardado en " + path)
	var raw := FileAccess.get_file_as_string(path)
	if raw.strip_edges() == "":
		return _fail(out, "json_invalido", "el archivo del guardado esta vacio")
	# `JSON.parse_string` imprime un ERROR de motor con JSON roto; el parser a
	# mano devuelve el error y lo contamos nosotros (un guardado corrupto es un
	# caso esperado, no un fallo del juego).
	var parser := JSON.new()
	if parser.parse(raw) != OK:
		return _fail(out, "json_invalido",
				"el JSON del guardado no se puede leer (linea %d: %s)"
				% [parser.get_error_line(), parser.get_error_message()])
	var parsed = parser.data
	if parsed == null:
		return _fail(out, "json_invalido", "el guardado esta vacio (null)")
	if not (parsed is Dictionary):
		return _fail(out, "estructura", "el guardado no es un objeto JSON")
	var root: Dictionary = parsed
	out["state"] = root

	# Version: primero, porque de ella depende como se lee el resto.
	if not root.has("version"):
		return _fail(out, "version", "el guardado no trae version")
	var raw_version = root["version"]
	if not (raw_version is int or raw_version is float):
		return _fail(out, "version", "la version no es un numero: " + str(raw_version))
	if not is_finite(float(raw_version)):
		return _fail(out, "version", "la version no es un numero finito")
	var version := int(raw_version)
	if version < MIN_VERSION:
		return _fail(out, "version",
				"version %d no soportada (minimo %d)" % [version, MIN_VERSION])
	if version > VERSION:
		return _fail(out, "version",
				"guardado de version %d; este juego solo entiende hasta la %d"
				% [version, VERSION])
	out["version"] = version

	var warnings: Array = []
	var created = root.get("created", "")
	if created is String:
		out["created"] = created
	elif created != null:
		warnings.append("created no es texto: se ignora")

	for key in root:
		var name := String(key)
		if not ROOT_KEYS.has(name):
			warnings.append("campo desconocido en el guardado: " + name)

	# Bloque del personaje (fuente de verdad).
	var player := {}
	var player_block = root.get("player", null)
	var player_bad := false
	if player_block is Dictionary:
		player = (player_block as Dictionary).duplicate(true)
		for key in player:
			if not PLAYER_KEYS.has(String(key)):
				warnings.append("campo desconocido en player: " + String(key))
	elif player_block != null:
		player_bad = true
		warnings.append("player no es un objeto: se ignora")

	# Espejos de lectura.
	var equipment := {}
	var equipment_block = root.get("equipment", null)
	if equipment_block is Dictionary:
		equipment = (equipment_block as Dictionary).duplicate(true)
		for key in equipment:
			if not EQUIPMENT_KEYS.has(String(key)):
				warnings.append("campo desconocido en equipment: " + String(key))
	elif equipment_block != null:
		warnings.append("equipment no es un objeto: se ignora")
	var inventory := {}
	var inventory_block = root.get("inventory", null)
	if inventory_block is Dictionary:
		inventory = (inventory_block as Dictionary).duplicate(true)
	elif inventory_block != null:
		warnings.append("inventory no es un objeto: se ignora")

	if player.is_empty():
		if player_bad and equipment.is_empty() and inventory.is_empty():
			return _fail(out, "estructura",
					"player no es un objeto y no hay equipment/inventory de donde reconstruirlo")
		if not equipment.is_empty() or not inventory.is_empty():
			warnings.append("sin bloque player: se reconstruye desde equipment/inventory")
			player = _player_from_mirrors(equipment, inventory)
	else:
		var equipment_weapon := String(equipment.get("weapon_id", ""))
		if equipment.has("weapon_id") \
				and equipment_weapon != String(player.get("weapon_id", "")):
			warnings.append("equipment.weapon_id no coincide con player (manda player)")
		var equipment_set = equipment.get("armor_set", {})
		var player_set = player.get("armor_set", {})
		if equipment.has("armor_set") and equipment_set is Dictionary \
				and player_set is Dictionary \
				and JSON.stringify(equipment_set) != JSON.stringify(player_set):
			warnings.append("equipment.armor_set no coincide con player (manda player)")
		if not inventory.is_empty() \
				and JSON.stringify(inventory) != JSON.stringify(player.get("inventory", {})):
			warnings.append("inventory no coincide con player (manda player)")

	var world := _clean_world(root.get("world", {}), warnings)

	out["warnings"] = warnings
	out["player"] = player
	out["equipment"] = equipment
	out["inventory"] = inventory
	out["world"] = world
	out["ok"] = true
	return out


## Estado de `Fighter.load_state()` a partir de los espejos, para guardados que
## no traen `player` (escritos a mano o de otra herramienta).
static func _player_from_mirrors(equipment: Dictionary, inventory: Dictionary) -> Dictionary:
	var player := {"inventory": inventory.duplicate(true)}
	if equipment.has("weapon_id"):
		player["weapon_id"] = String(equipment["weapon_id"])
	if equipment.has("armor_id"):
		player["armor_id"] = String(equipment["armor_id"])
	var armor_set = equipment.get("armor_set", {})
	if armor_set is Dictionary and not (armor_set as Dictionary).is_empty():
		player["armor_set"] = (armor_set as Dictionary).duplicate(true)
	return player


# --- Mundo: solo la forma, nunca los ids -------------------------------------

## Valida `world` y devuelve el bloque limpio (`{}` si no queda nada). Lo que no
## es serializable o esta fuera de rango se descarta con un aviso; el archivo no
## se rechaza por un campo malo.
static func _clean_world(raw, warnings: Array) -> Dictionary:
	var out := {}
	if raw == null:
		return out
	if not (raw is Dictionary):
		warnings.append("world no es un objeto: se ignora")
		return out
	for key in raw:
		var name := String(key)
		if name == "faction_relations":
			var relations := _clean_relations(raw[key], warnings)
			if not relations.is_empty():
				out["faction_relations"] = relations
		elif name == "town_state":
			var towns := _clean_towns(raw[key], warnings)
			if not towns.is_empty():
				out["town_state"] = towns
		else:
			warnings.append("campo desconocido en world: " + name)
	return out


## `{"a|b": valor}` con valores enteros -100..100 (la escala de `Faction`).
static func _clean_relations(raw, warnings: Array) -> Dictionary:
	var out := {}
	if not (raw is Dictionary):
		warnings.append("world.faction_relations no es un objeto: se ignora")
		return out
	for pair in raw:
		var pair_text := String(pair)
		if not pair_text.contains("|"):
			warnings.append("faction_relations: pareja sin '|' (%s)" % pair_text)
			continue
		var value = raw[pair]
		if not (value is int or value is float):
			warnings.append("faction_relations: valor no numerico en %s" % pair_text)
			continue
		var number := float(value)
		if not is_finite(number):
			warnings.append("faction_relations: valor no finito en %s" % pair_text)
			continue
		var as_int := int(roundf(number))
		if number != float(as_int):
			warnings.append("faction_relations: %s no es entero (se redondea)" % pair_text)
		var clamped := clampi(as_int, -100, 100)
		if clamped != as_int:
			warnings.append("faction_relations: %s fuera de -100..100 (se recorta)" % pair_text)
		out[pair_text] = clamped
	return out


## `{town_id: {campo: valor}}`. Un estado que no es objeto se descarta.
static func _clean_towns(raw, warnings: Array) -> Dictionary:
	var out := {}
	if not (raw is Dictionary):
		warnings.append("world.town_state no es un objeto: se ignora")
		return out
	for town_id in raw:
		var town_text := String(town_id)
		if town_text == "":
			warnings.append("town_state: id vacio")
			continue
		var state = raw[town_id]
		if not (state is Dictionary):
			warnings.append("town_state.%s no es un objeto: se ignora" % town_text)
			continue
		out[town_text] = (state as Dictionary).duplicate(true)
	return out


# --- Espejos y escritura ------------------------------------------------------

static func _equipment_block(player: Dictionary) -> Dictionary:
	var out := {}
	if player.has("weapon_id"):
		out["weapon_id"] = String(player["weapon_id"])
	if player.has("armor_id"):
		out["armor_id"] = String(player["armor_id"])
	var armor_set = player.get("armor_set", {})
	if armor_set is Dictionary:
		out["armor_set"] = (armor_set as Dictionary).duplicate(true)
	return out


static func _inventory_block(player: Dictionary) -> Dictionary:
	var inventory = player.get("inventory", {})
	return (inventory as Dictionary).duplicate(true) if inventory is Dictionary else {}


static func _created_for(path: String) -> String:
	var previous := _read(path)
	if bool(previous.get("ok", false)):
		var created := String(previous.get("created", ""))
		if created != "":
			return created
	return _now_iso()


static func _now_iso() -> String:
	return Time.get_datetime_string_from_system(true)


static func _write(path: String, text: String) -> String:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "no se pudo escribir %s (error %d)" % [path, FileAccess.get_open_error()]
	file.store_string(text)
	file.close()
	if not FileAccess.file_exists(path):
		return "el archivo no quedo escrito en " + path
	return ""


static func _size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	var length := file.get_length()
	file.close()
	return length


# --- Utilidades de resultado --------------------------------------------------

static func _result(path: String) -> Dictionary:
	return {
		"ok": false, "path": path, "error": "", "message": "",
		"version": 0, "created": "", "bytes": 0, "warnings": [],
		"state": {}, "player": {}, "equipment": {}, "inventory": {}, "world": {},
		"applied": false, "fighter_ok": false,
	}


static func _fail(out: Dictionary, error: String, message: String) -> Dictionary:
	out["ok"] = false
	out["error"] = error
	out["message"] = message
	return out
