class_name GameState
extends RefCounted
## Guardado y carga de la partida (carril AR, M2/M3). Un solo archivo JSON
## versionado en `user://` con lo que el juego SABE serializar hoy:
##
##   {
##     "version": 2,
##     "created": "2026-11-29T18:40:12",          # UTC, se conserva al re-guardar
##     "player": {                                 # FUENTE DE VERDAD del personaje
##       ...Fighter.serialize()...,
##       "combat": { ...Fighter.serialize_combat()... }   # condicion (v2)
##     },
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
##   GameState.load(path, fighter?)        -> Dictionary   (aplica el personaje)
##   GameState.exists(path)                -> bool
##   GameState.clear(path)                 -> bool
##   GameState.metadata(path)              -> Dictionary   (resumen sin aplicar nada)
##
## - **Personaje y partida van separados.** `player` (menos `combat`) es el
##   PERSONAJE (`Fighter.serialize()/load_state()`: equipo e inventario) y
##   `player.combat` es la PARTIDA (`Fighter.serialize_combat()/load_combat()`:
##   vida por parte, heridas, sangre, stun y KO). Cargar aplica los dos.
## - **v1 se migra**: un archivo de la version 1 no trae `combat`; se carga el
##   equipo y se deja al luchador **sano** (`Fighter.reset()`), con el aviso
##   `migrado_v1` y `migrated = true`.
## - **No revienta**: un JSON corrupto, un archivo vacio, un `null`, una version
##   desconocida o un bloque `combat` mal formado devuelven
##   `{ok: false, error, message}` y dejan al luchador como estaba. Los campos
##   desconocidos se ignoran con un aviso en `warnings`.
## - **No duplica la verdad**: `player` manda; `equipment`/`inventory` existen
##   para leer el guardado sin conocer el formato del `Fighter` y, si faltara
##   `player` (archivo escrito a mano o de otro origen), se reconstruye el estado
##   desde ellos. Si los espejos no coinciden con `player`, gana `player` y se
##   avisa.
## - **No valida ids contra los catalogos**: eso lo hace `load_state` (descarta
##   lo que no existe y devuelve `false`). Aqui solo se valida la ESTRUCTURA
##   (tipos y rangos), que es lo que puede reventar el parseo. La condicion se
##   valida ENTERA antes de tocar al luchador.
## - **`player.combat.prosthetics` es opcional** (carril BP). Un archivo anterior
##   a la clave carga sin protesis y la version del archivo sigue siendo la 2:
##   no hay migracion. Si viene, se valida la forma (`parte amputable -> id de
##   texto`) y que la parte venga amputada; los ids contra el catalogo los valida
##   `Fighter.load_combat()`.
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

## Version del ARCHIVO. 2 = anade `player.combat` (condicion de la partida).
const VERSION := 2
## Version mas vieja que este codigo sabe leer y migrar: la 1 (sin combate).
const MIN_VERSION := 1

const DEFAULT_PATH := "user://save.json"

## Claves que entiende cada bloque. Cualquier otra se ignora con aviso.
const ROOT_KEYS := ["version", "created", "player", "equipment", "inventory", "world"]
const PLAYER_KEYS := ["version", "label", "weapon_id", "armor_id", "armor_set",
		"inventory", "combat"]
const EQUIPMENT_KEYS := ["weapon_id", "armor_id", "armor_set"]
const WORLD_KEYS := ["faction_relations", "town_state"]

## Esquema del bloque `player.combat` (espejo de `Fighter.serialize_combat()`).
## Version propia: sube si cambia la lista de campos de la condicion.
const COMBAT_VERSION := 1
## Copia de `Fighter.PARTS`: el guardado exige las 7 partes. El test comprueba
## que las dos listas coinciden (si se anade una parte al motor, falla ahi).
const BODY_PARTS := ["head", "chest", "stomach", "left_arm", "right_arm",
		"left_leg", "right_leg"]
## Partes que admiten protesis (carril BP; copia de `Prosthetics.PARTS`). El test
## comprueba que coincide con el motor.
const PROSTHETIC_PARTS := ["left_arm", "right_arm", "left_leg", "right_leg"]
## Copia de `Fighter.PART_HP_FRACTION` y de las partes con bandera `death`
## (`body_parts.json`), solo para resumir la condicion en `metadata()` sin
## instanciar un `Fighter`. El test comprueba que coinciden con el motor.
const PART_HP_FRACTION := {
	"head": 0.12, "chest": 0.25, "stomach": 0.18, "left_arm": 0.10,
	"right_arm": 0.10, "left_leg": 0.125, "right_leg": 0.125,
}
const DEATH_PARTS := ["head", "chest", "stomach"]
## `prosthetics` es OPCIONAL (carril BP): un guardado anterior a la clave se
## carga sin protesis, sin subir la version del archivo ni la del bloque.
const COMBAT_KEYS := ["version", "max_hp", "hp", "race_id", "part_damage",
		"part_severed", "prosthetics", "blood", "bleed_rate", "blood_loss_accum",
		"blood_ko_timer", "ko_by_blood", "ko_by_stun", "stun", "ko_buildup",
		"stagger_timer", "wound_bleed_mult"]
const COMBAT_NUMBERS := ["max_hp", "hp", "blood", "bleed_rate", "blood_loss_accum",
		"blood_ko_timer", "stun", "ko_buildup", "stagger_timer", "wound_bleed_mult"]
const COMBAT_FLAGS := ["ko_by_blood", "ko_by_stun"]


# --- API publica -------------------------------------------------------------

## Escribe el guardado. `fighter` tiene que exponer `serialize()` y
## `serialize_combat()` (un `Fighter`); `world` es opcional y vacio = no se
## escribe el bloque. Devuelve `{ok, path, version, created, bytes, warnings,
## player, combat, world, error, message}`.
##
## Si ya habia un guardado VALIDO en `path`, conserva su `created` (es la fecha
## de creacion de la partida, no la del ultimo guardado).
static func save(path: String, fighter, world := {}) -> Dictionary:
	var out := _result(path)
	if path.strip_edges() == "":
		return _fail(out, "ruta_vacia", "la ruta del guardado esta vacia")
	if not (fighter is Object) or not fighter.has_method("serialize"):
		return _fail(out, "sin_luchador", "save() necesita un Fighter")
	if not fighter.has_method("serialize_combat"):
		return _fail(out, "luchador_no_serializable",
				"Fighter.serialize_combat() no existe: no se puede guardar la partida")
	var player = fighter.serialize()
	if not (player is Dictionary):
		return _fail(out, "luchador_no_serializable",
				"Fighter.serialize() no devolvio un Dictionary")
	var combat = fighter.serialize_combat()
	if not (combat is Dictionary) or (combat as Dictionary).is_empty():
		return _fail(out, "luchador_no_serializable",
				"Fighter.serialize_combat() no devolvio un Dictionary con estado")
	var player_state: Dictionary = (player as Dictionary).duplicate(true)
	var combat_state: Dictionary = (combat as Dictionary).duplicate(true)
	player_state["combat"] = combat_state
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
	out["combat"] = combat_state
	out["equipment"] = _equipment_block(player_state)
	out["inventory"] = _inventory_block(player_state)
	out["world"] = clean_world
	return out


## Lee un guardado y, si se pasa un `fighter`, le aplica el personaje
## (`Fighter.load_state`) y la condicion (`Fighter.load_combat`).
##
## Devuelve `{ok, path, error, message, version, created, warnings, state,
## player, combat, equipment, inventory, world, applied, fighter_ok, combat_ok,
## migrated, migrated_from}`. `state` es el objeto JSON crudo (util para
## depurar); `player` es lo que se aplico.
##
## v1 (sin `player.combat`) se MIGRA: se aplica el equipo y se deja al luchador
## sano (`Fighter.reset()`), con `migrated = true` y el aviso `migrado_v1`.
## v2 sin `combat` o con `combat` mal formado es un archivo invalido: error
## `combate` y el luchador NO se toca.
static func load(path: String, fighter = null) -> Dictionary:
	var out := _read(path)
	if not bool(out.get("ok", false)):
		return out
	if fighter == null:
		return out
	if not (fighter is Object) or not fighter.has_method("load_state"):
		return _fail(out, "sin_luchador",
				"load() recibio un objeto sin load_state(): " + str(fighter))
	# Capacidades comprobadas ANTES de tocar nada: si falta una, el luchador no
	# se queda a medio cargar.
	if not fighter.has_method("load_combat"):
		return _fail(out, "sin_luchador",
				"load() recibio un objeto sin load_combat(): " + str(fighter))
	var migrated := bool(out.get("migrated", false))
	if migrated and not fighter.has_method("reset"):
		return _fail(out, "sin_luchador",
				"load() necesito Fighter.reset() para migrar un guardado v1")
	if migrated:
		fighter.reset()
	var fighter_ok := bool(fighter.load_state(out["player"]))
	if not fighter_ok:
		(out["warnings"] as Array).append(
				"el equipo o el inventario traian ids que no existen: se descarto lo malo")
	out["applied"] = true
	out["fighter_ok"] = fighter_ok
	out["combat_ok"] = true
	var combat: Dictionary = out.get("combat", {})
	if not combat.is_empty():
		out["combat_ok"] = bool(fighter.load_combat(combat))
		if not out["combat_ok"]:
			(out["warnings"] as Array).append(
					"la condicion traia valores que no se pudieron aplicar: se descarto lo malo")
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
##    weapon_id, armor_slots, inventory_ids, inventory_units,
##    hp, max_hp, blood, parts_damaged, parts_severed, ko, migrated,
##    faction_relations, towns, warnings}
##
## `migrated` = el archivo es v1 (sin combate) y se cargara sano. `ko` es el
## estado guardado (vida a 0, parte mortal, KO por sangre o por stun), no una
## simulacion: en v1 siempre es `false` porque no hay condicion que leer.
static func metadata(path: String) -> Dictionary:
	var out := {
		"ok": false, "path": path, "error": "", "message": "", "exists": false,
		"version": 0, "created": "", "bytes": 0, "player_label": "",
		"weapon_id": "", "armor_slots": 0, "inventory_ids": 0,
		"inventory_units": 0, "hp": 0.0, "max_hp": 0.0, "blood": 0.0,
		"parts_damaged": 0, "parts_severed": 0, "prosthetics": 0, "ko": false,
		"migrated": false, "faction_relations": 0, "towns": 0, "warnings": [],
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
	out["migrated"] = bool(read.get("migrated", false))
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
	_summarize_combat(out, read.get("combat", {}))
	var world: Dictionary = read.get("world", {})
	var relations = world.get("faction_relations", {})
	out["faction_relations"] = (relations as Dictionary).size() if relations is Dictionary else 0
	var towns = world.get("town_state", {})
	out["towns"] = (towns as Dictionary).size() if towns is Dictionary else 0
	return out


## Rellena hp/max_hp/blood/partes/KO del resumen con el bloque ya validado.
## `ko` = vida a 0, KO por sangre/aturdimiento o una parte `death` destruida: el
## mismo criterio que `Fighter.is_ko()`, aqui sin instanciar el luchador.
static func _summarize_combat(out: Dictionary, combat: Dictionary) -> void:
	if combat.is_empty():
		return
	out["hp"] = float(combat.get("hp", 0.0))
	out["max_hp"] = float(combat.get("max_hp", 0.0))
	out["blood"] = float(combat.get("blood", 0.0))
	var damage: Dictionary = combat.get("part_damage", {})
	var severed: Dictionary = combat.get("part_severed", {})
	var prosthetics = combat.get("prosthetics", {})
	out["prosthetics"] = (prosthetics as Dictionary).size() if prosthetics is Dictionary else 0
	var damaged := 0
	var severed_count := 0
	for part in BODY_PARTS:
		if float(damage.get(part, 0.0)) > 0.0:
			damaged += 1
		if bool(severed.get(part, false)):
			severed_count += 1
	out["parts_damaged"] = damaged
	out["parts_severed"] = severed_count
	var ko := float(out["hp"]) <= 0.0 or bool(combat.get("ko_by_blood", false)) \
			or bool(combat.get("ko_by_stun", false))
	var max_hp := float(out["max_hp"])
	for part in DEATH_PARTS:
		var capacity := max_hp * float(PART_HP_FRACTION.get(part, 0.0))
		if capacity > 0.0 and float(damage.get(part, 0.0)) >= capacity:
			ko = true
	out["ko"] = ko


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
	if float(raw_version) != float(int(raw_version)):
		return _fail(out, "version",
				"la version no es un entero: " + str(raw_version))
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

	# Condicion de la partida (v2). Un v1 no la trae: se migra a sano.
	var combat := {}
	var migrated := false
	var combat_block = player.get("combat", null)
	if combat_block == null:
		if version < 2:
			migrated = true
			warnings.append(
					"migrado_v1: el guardado no traia combate; se carga el personaje entero")
		else:
			return _fail(out, "combate",
					"la version %d necesita el bloque player.combat" % version)
	elif not (combat_block is Dictionary):
		return _fail(out, "combate", "player.combat no es un objeto")
	else:
		var checked := _validate_combat(combat_block, warnings)
		if not bool(checked.get("ok", false)):
			return _fail(out, "combate", String(checked.get("error", "")))
		combat = checked.get("combat", {})

	out["warnings"] = warnings
	out["player"] = player
	out["combat"] = combat
	out["equipment"] = equipment
	out["inventory"] = inventory
	out["world"] = world
	out["migrated"] = migrated
	out["migrated_from"] = 1 if migrated else 0
	out["combat_ok"] = true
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


# --- Condicion de la partida: validacion estricta antes de aplicar ------------

## Valida `player.combat` y devuelve `{ok, error, combat}`. **Estricto**: falta
## un campo, un tipo no es el esperado, `max_hp <= 0`, un dano por parte negativo
## o falta una de las 7 partes -> `ok = false` y `GameState.load` falla sin tocar
## al luchador. Lo que sobra (campo o parte desconocidos) se ignora con aviso.
## `prosthetics` es la excepcion: OPCIONAL; si falta se devuelve `{}` y si viene
## se valida su forma (parte amputable + amputada + id de texto).
##
## El bloque limpio solo lleva las claves del esquema y las 7 partes conocidas;
## `hp` incoherente con las partes NO invalida (se recalcula al aplicar, que es
## lo que hace `Fighter.load_combat`) pero se avisa.
static func _validate_combat(raw, warnings: Array) -> Dictionary:
	var bad := {"ok": false, "error": "", "combat": {}}
	if not (raw is Dictionary):
		bad["error"] = "player.combat no es un objeto"
		return bad
	var block: Dictionary = raw
	for key in block:
		if not COMBAT_KEYS.has(String(key)):
			warnings.append("campo desconocido en combat: " + String(key))

	if not block.has("version"):
		bad["error"] = "combat sin version"
		return bad
	var version = block["version"]
	if not (version is int or version is float) or not is_finite(float(version)):
		bad["error"] = "combat.version no es un numero"
		return bad
	if float(version) != float(int(version)):
		bad["error"] = "combat.version no es un entero"
		return bad
	if int(version) != COMBAT_VERSION:
		bad["error"] = "combat de version %d (se entiende la %d)" % [
				int(version), COMBAT_VERSION]
		return bad

	for key in COMBAT_NUMBERS:
		if not block.has(key):
			bad["error"] = "combat sin " + String(key)
			return bad
		var value = block[key]
		if not (value is int or value is float) or not is_finite(float(value)):
			bad["error"] = "combat.%s no es un numero" % String(key)
			return bad
	if float(block["max_hp"]) <= 0.0:
		bad["error"] = "combat.max_hp tiene que ser > 0"
		return bad
	if float(block["hp"]) < 0.0:
		bad["error"] = "combat.hp no puede ser negativo"
		return bad

	if not block.has("race_id") or not (block["race_id"] is String):
		bad["error"] = "combat.race_id no es texto"
		return bad

	for key in COMBAT_FLAGS:
		if not block.has(key):
			bad["error"] = "combat sin " + String(key)
			return bad
		if not (block[key] is bool):
			bad["error"] = "combat.%s no es booleano" % String(key)
			return bad

	if not block.has("part_damage") or not (block["part_damage"] is Dictionary):
		bad["error"] = "combat.part_damage no es un objeto"
		return bad
	if not block.has("part_severed") or not (block["part_severed"] is Dictionary):
		bad["error"] = "combat.part_severed no es un objeto"
		return bad
	var raw_damage: Dictionary = block["part_damage"]
	var raw_severed: Dictionary = block["part_severed"]
	var damage := {}
	var severed := {}
	var total := 0.0
	for part in BODY_PARTS:
		if not raw_damage.has(part):
			bad["error"] = "combat.part_damage sin la parte " + String(part)
			return bad
		var value = raw_damage[part]
		if not (value is int or value is float) or not is_finite(float(value)):
			bad["error"] = "combat.part_damage.%s no es un numero" % String(part)
			return bad
		if float(value) < 0.0:
			bad["error"] = "combat.part_damage.%s es negativo" % String(part)
			return bad
		damage[part] = float(value)
		total += float(value)
		if not raw_severed.has(part):
			bad["error"] = "combat.part_severed sin la parte " + String(part)
			return bad
		if not (raw_severed[part] is bool):
			bad["error"] = "combat.part_severed.%s no es booleano" % String(part)
			return bad
		severed[part] = bool(raw_severed[part])
	for part in raw_damage:
		if not BODY_PARTS.has(String(part)):
			warnings.append("combat.part_damage: parte desconocida %s (se ignora)"
					% String(part))
	for part in raw_severed:
		if not BODY_PARTS.has(String(part)):
			warnings.append("combat.part_severed: parte desconocida %s (se ignora)"
					% String(part))

	# Protesis (opcional, carril BP): estructura solamente; los ids contra el
	# catalogo los valida `Fighter.load_combat()` (aqui no se conocen catalogos).
	var prosthetics := {}
	var raw_prosthetics = block.get("prosthetics", null)
	if raw_prosthetics != null:
		if not (raw_prosthetics is Dictionary):
			bad["error"] = "combat.prosthetics no es un objeto"
			return bad
		for key in raw_prosthetics:
			var part_text := String(key)
			if not PROSTHETIC_PARTS.has(part_text):
				bad["error"] = "combat.prosthetics: parte sin protesis %s" % part_text
				return bad
			if not bool(severed.get(part_text, false)):
				bad["error"] = "combat.prosthetics: %s no esta amputada" % part_text
				return bad
			var pid = (raw_prosthetics as Dictionary)[key]
			if not (pid is String) or String(pid) == "":
				bad["error"] = "combat.prosthetics.%s no es un id de texto" % part_text
				return bad
			prosthetics[part_text] = String(pid)

	var expected_hp := clampf(float(block["max_hp"]) - total, 0.0, float(block["max_hp"]))
	if absf(float(block["hp"]) - expected_hp) > 0.5:
		warnings.append("combat.hp no coincide con las partes (se recalcula)")

	var clean := {"version": COMBAT_VERSION, "race_id": String(block["race_id"]),
			"part_damage": damage, "part_severed": severed,
			"prosthetics": prosthetics}
	for key in COMBAT_NUMBERS:
		clean[String(key)] = float(block[key])
	for key in COMBAT_FLAGS:
		clean[String(key)] = bool(block[key])
	return {"ok": true, "error": "", "combat": clean}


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
		"state": {}, "player": {}, "combat": {}, "equipment": {}, "inventory": {},
		"world": {}, "applied": false, "fighter_ok": false, "combat_ok": false,
		"migrated": false, "migrated_from": 0,
	}


static func _fail(out: Dictionary, error: String, message: String) -> Dictionary:
	out["ok"] = false
	out["error"] = error
	out["message"] = message
	return out
