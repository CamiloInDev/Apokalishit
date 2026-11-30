class_name RunState
extends RefCounted
## Estado de una PARTIDA del modo "inicio solo" (carril BO).
##
## Es la capa que va POR ENCIMA de la arena: dinero, día, roster (P1 + reclutas),
## inventario compartido del campamento, heridas persistentes (viven en cada
## `Fighter`), prótesis (hueco para el carril BP), semilla y origen elegido.
##
## NO duplica `game_state.gd`: cada luchador se guarda con
## `GameState.save(path, fighter)` (personaje + condición de combate, v2) y este
## archivo solo guarda el sobre de la partida con versión propia `run_v1`:
##
##   user://run.json          sobre de la partida (este archivo)
##   user://run.p1.json       luchador del slot "p1"  (GameState v2)
##   user://run.r1.json       luchador del slot "r1"  (GameState v2)
##
## La carga valida el sobre ENTERO antes de construir nada: un JSON corrupto,
## una versión que no es `run_v1`, un roster sin `p1`, un dinero negativo o un
## inventario con cantidades malas devuelven `{ok: false, error, message}` y no
## tocan ninguna partida viva. Si falta el archivo de un luchador, la carga
## también falla entera (mejor no cargar que cargar medio roster).
##
## `create()` es el único punto que aplica un origen: dinero, equipo, reputación,
## prótesis y roster inicial salen de `game/data/origins.json`.
##
## LÍMITES (ver `docs/m3-partida.md`):
##   - las prótesis se guardan pero no dan bonificación hasta el carril BP;
##   - el inventario es del campamento (sin peso máximo: Kenshi lo tiene, no
##     está en el volcado);
##   - no hay movimiento libre ni mundo: el bucle es campamento <-> arena.
##
## CARRIL BU (progresión + viaje), CLAVES NUEVAS SIN SUBIR LA VERSIÓN:
##   - cada entrada del roster lleva `skills` (`skill -> xp acumulado`, ver
##     `progression.gd`); un `run_v1` anterior no lo trae y se carga con la
##     plantilla del preset (la ausencia es válida, no hay migración);
##   - el sobre añade `home_town`, `current_town`, `trips`, `last_travel` y
##     `pending_encounter` (opcionales, validados si vienen). `run_v1` sigue
##     siendo el nombre: los dos carriles escriben el mismo esquema.

const ORIGINS := preload("res://scripts/origins.gd")
const F := preload("res://scripts/fighter.gd")
const GS := preload("res://scripts/game_state.gd")
const PROG := preload("res://scripts/progression.gd")

## Versión del sobre de la partida. El bloque de cada luchador tiene la suya
## (`GameState.VERSION` = 2); son independientes.
const VERSION := "run_v1"
const DEFAULT_PATH := "user://run.json"
## Tope de roster: P1 + 3 reclutas. PROVISIONAL (la arena no tiene aliados; los
## reclutas entran como relevo al caer el activo).
const ROSTER_CAP := 4
## Nombre del slot del luchador activo. El resto son `r1`, `r2`...
const ACTIVE_SLOT := "p1"
## Vida con la que se crea un luchador de partida (la misma de la arena).
const MAX_HP := F.PROVISIONAL_MAX_HP
## Semilla 0 = partida no reproducible (se sortea al crear).
const SEED_STEP := 17
const LOG_CAP := 40
## Ancla medida del campamento (carril BU): colocación real de
## `world_positions.json` que hace de "La Pausa" para las distancias. Es una
## DECISIÓN DE DISEÑO (un puesto de trueque en un cruce de caminos); las
## coordenadas y los pueblos vecinos sí son medidos (`docs/m3-viaje.md`).
const HOME_TOWN := "trade_outpost"

## Partida que viaja entre escenas (`new_run` -> `camp`) sin tocar
## `project.godot` (no hay autoload). `camp` la consume y la pone a `null`.
static var pending = null

var version := VERSION
var created := ""
var seed := 0
var origin_id := ""
## Copia del origen aplicado (texto, etiquetas, facción de recluta).
var origin: Dictionary = {}
var day := 1
var money := 0
var battles := 0
var won := 0
var lost := 0
var deaths := 0
## Ofertas de recluta pedidas (mueve el nombre/rol determinista).
var offers_made := 0
var over := false
var end_reason := ""
var reputation: Dictionary = {}
## Inventario COMPARTIDO del campamento: `id -> cantidad` (enteros >= 1).
var inventory: Dictionary = {}
var prosthetics: Array = []
## `[{slot, name, role, faction, stat_preset, day_joined, paid, skills, fighter}]`.
## El activo es siempre `roster[0]` y su slot es `p1`. `skills` es el XP
## acumulado por uso (`skill -> xp`), persistido (carril BU).
var roster: Array = []
var log_lines: Array = []
var last_fight: Dictionary = {}
## --- Viaje (carril BU) -------------------------------------------------------
## Pueblo medido donde está acampada la partida (`HOME_TOWN` al empezar).
var home_town := HOME_TOWN
var current_town := HOME_TOWN
## Viajes hechos (entra en la semilla de los encuentros).
var trips := 0
## Resumen del último viaje (`Travel.travel_to`), para el HUD.
var last_travel: Dictionary = {}
## Encuentro pendiente de pelear (`Travel`): facción, escuadra y botín.
var pending_encounter: Dictionary = {}
## Subidas de la última pelea (`[{skill, from, to}]`), para el HUD. No se guarda.
var last_gains: Array = []


# --- Creación ----------------------------------------------------------------

## Crea una partida nueva con un origen. Devuelve `null` si el id no existe (el
## llamador decide: `new_run` avisa y no arranca).
static func create(origin_id: String, p_seed := 0) -> RunState:
	if not ORIGINS.has(origin_id):
		push_error("RunState.create: origen desconocido " + origin_id)
		return null
	var run := RunState.new()
	run.version = VERSION
	run.created = Time.get_datetime_string_from_system(true)
	run.seed = p_seed if p_seed != 0 else randi()
	run.origin_id = origin_id
	run.origin = ORIGINS.origin(origin_id)
	run.money = int(run.origin.get("start_money", 0))
	run.reputation = (run.origin.get("reputation", {}) as Dictionary).duplicate(true)
	run.prosthetics = (run.origin.get("prosthetics", []) as Array).duplicate(true)
	run.inventory = {}
	run.roster = []
	run.day = 1
	run.over = false
	run.end_reason = ""
	var preset := String(run.origin.get("stat_preset", "bo"))
	var gear = run.origin.get("gear", {})
	var weapon := ""
	var armor := []
	if gear is Dictionary:
		weapon = String((gear as Dictionary).get("weapon", ""))
		var raw_armor = (gear as Dictionary).get("armor", [])
		if raw_armor is Array:
			armor = (raw_armor as Array).duplicate()
	var fighter = make_fighter(String(run.origin.get("player_name", "Usted")),
			weapon, armor, preset, "", run.seed + 1)
	run.roster.append({
		"slot": ACTIVE_SLOT,
		"name": String(run.origin.get("player_name", "Usted")),
		"role": "player",
		"faction": "",
		"stat_preset": preset,
		"day_joined": 1,
		"paid": 0,
		"skills": {},
		"fighter": fighter,
	})
	run.log("día 1 · empieza «%s» (%s)" % [String(run.origin.get("name", "")),
			origin_id])
	for line in run.origin.get("text", []):
		run.log(String(line))
	return run


## Construye un `Fighter` con preset, arma, armadura y (opcional) facción.
## Con facción y skills ya puestas NO se pisa el preset (`apply_preset = false`).
static func make_fighter(label: String, weapon: String, armor: Array,
		preset: String, faction: String, p_seed: int):
	var presets := F.load_presets()
	var values := F.preset_values(preset, presets) if preset != "" else {}
	var fighter = F.new(label, weapon, "", values, MAX_HP, p_seed, faction)
	if not armor.is_empty():
		fighter.equip_set(armor)
	return fighter


# --- Roster ------------------------------------------------------------------

func p1():
	return roster[0].fighter if not roster.is_empty() else null


func member(slot: String) -> Dictionary:
	for entry in roster:
		if String(entry.get("slot", "")) == slot:
			return entry
	return {}


func active_member() -> Dictionary:
	return roster[0] if not roster.is_empty() else {}


## Miembros que no son el activo (relevos).
func reserves() -> Array:
	var out: Array = []
	for i in range(1, roster.size()):
		out.append(roster[i])
	return out


func roster_names() -> Array:
	var out: Array = []
	for entry in roster:
		out.append(String(entry.get("name", "?")))
	return out


func can_recruit() -> bool:
	return not over and roster.size() < ROSTER_CAP


## Slot libre (`r1`, `r2`...). No toca el roster.
func free_slot() -> String:
	var used := {}
	for entry in roster:
		used[String(entry.get("slot", ""))] = true
	var i := 1
	while used.has("r%d" % i):
		i += 1
	return "r%d" % i


## Deja el activo en `p1` y el resto con slots únicos `rN`. Se llama antes de
## guardar (y tras un relevo) para que los nombres de archivo no colisionen.
func reassign_slots() -> void:
	if roster.is_empty():
		return
	var used := {}
	roster[0]["slot"] = ACTIVE_SLOT
	used[ACTIVE_SLOT] = true
	for i in range(1, roster.size()):
		var slot := String(roster[i].get("slot", ""))
		if slot == "" or slot == ACTIVE_SLOT or used.has(slot):
			var n := 1
			while used.has("r%d" % n):
				n += 1
			slot = "r%d" % n
			roster[i]["slot"] = slot
		used[slot] = true


## Añade un miembro ya construido. Devuelve `{ok, slot}` o `{ok:false, error}`.
func add_member(fighter, name: String, role: String, faction: String,
		preset: String, paid := 0) -> Dictionary:
	if over:
		return {"ok": false, "error": "la partida terminó"}
	if roster.size() >= ROSTER_CAP:
		return {"ok": false, "error": "campamento lleno (%d)" % ROSTER_CAP}
	var slot := free_slot()
	roster.append({
		"slot": slot,
		"name": name,
		"role": role,
		"faction": faction,
		"stat_preset": preset,
		"day_joined": day,
		"paid": int(paid),
		"skills": {},
		"fighter": fighter,
	})
	return {"ok": true, "slot": slot}


# --- Inventario compartido ---------------------------------------------------

func stash_count(item_id: String) -> int:
	return maxi(0, int(inventory.get(item_id, 0)))


func stash_add(item_id: String, qty := 1) -> void:
	if item_id == "" or qty <= 0:
		return
	inventory[item_id] = stash_count(item_id) + qty


func stash_take(item_id: String, qty := 1) -> bool:
	if qty <= 0 or stash_count(item_id) < qty:
		return false
	var left := stash_count(item_id) - qty
	if left <= 0:
		inventory.erase(item_id)
	else:
		inventory[item_id] = left
	return true


func stash_ids() -> Array:
	var ids: Array = inventory.keys()
	ids.sort()
	return ids


func stash_weight() -> float:
	var fighter = p1()
	if fighter == null:
		return 0.0
	var total := 0.0
	for item_id in inventory:
		total += fighter.item_weight(String(item_id)) * stash_count(String(item_id))
	return total


func stash_text() -> String:
	if inventory.is_empty():
		return "-"
	var bits: Array = []
	for item_id in stash_ids():
		bits.append("%s×%d" % [String(item_id), stash_count(String(item_id))])
	return " · ".join(bits)


func reputation_of(faction: String) -> float:
	return clampf(float(reputation.get(faction, 0)), -100.0, 100.0)


# --- Herramientas de presentación -------------------------------------------

func money_text() -> String:
	return "$%d" % money


## Resumen de una unidad para el HUD del campamento: nombre, rol y vida.
func member_line(entry: Dictionary) -> String:
	var fighter = entry.get("fighter")
	if fighter == null:
		return String(entry.get("name", "?"))
	var state := "KO"
	if not fighter.is_ko():
		state = String(fighter.hp_text())
	var marks: Array = []
	if fighter.is_dead():
		state = "MUERTO"
	for part in F.PARTS:
		if fighter.is_severed(part):
			marks.append(String(F.PART_SHORT.get(part, part)))
	if not bool(entry.get("slot", "") == ACTIVE_SLOT):
		state += " (reserva)"
	var severed := "" if marks.is_empty() else "  amputado: " + ",".join(marks)
	return "%s [%s] %s%s" % [String(entry.get("name", "?")),
			String(entry.get("role", "")), state, severed]


func roster_text() -> String:
	var bits: Array = []
	for entry in roster:
		bits.append(member_line(entry))
	return " · ".join(bits)


func log(text: String) -> void:
	var line := "d%d · %s" % [day, text]
	log_lines.append(line)
	while log_lines.size() > LOG_CAP:
		log_lines.pop_front()


func log_text() -> String:
	return " · ".join(log_lines)


## Resumen de fin de partida (dict + texto legible).
func summary() -> Dictionary:
	return {
		"days": day,
		"battles": battles,
		"won": won,
		"lost": lost,
		"deaths": deaths,
		"money": money,
		"roster": roster_names(),
		"reason": end_reason,
		"text": summary_text(),
	}


func summary_text() -> String:
	var reason := end_reason if end_reason != "" else "partida en curso"
	return "Día %d · %d peleas (%d ganadas, %d perdidas) · %d muertes · %s · %s" % [
		day, battles, won, lost, deaths, money_text(), reason]


# --- Guardado ----------------------------------------------------------------

## Ruta del archivo de un luchador a partir de la del sobre:
## `user://run.json` + `p1` -> `user://run.p1.json`.
static func fighter_path(run_path: String, slot: String) -> String:
	var path := run_path if run_path.strip_edges() != "" else DEFAULT_PATH
	var base := path
	if base.ends_with(".json"):
		base = base.substr(0, base.length() - 5)
	return "%s.%s.json" % [base, slot]


## Guarda el sobre + un archivo `GameState` por luchador. Devuelve
## `{ok, path, version, created, fighters, bytes, warnings, error, message}`.
## Los luchadores se escriben primero y el sobre al final: un fallo a medias no
## deja una partida que parezca válida.
func save(path := DEFAULT_PATH) -> Dictionary:
	var out := {"ok": false, "path": path, "version": VERSION, "created": "",
			"fighters": 0, "bytes": 0, "warnings": [], "error": "", "message": ""}
	if path.strip_edges() == "":
		out["error"] = "ruta_vacia"
		out["message"] = "la ruta del guardado está vacía"
		return out
	if roster.is_empty():
		out["error"] = "sin_roster"
		out["message"] = "no hay roster que guardar"
		return out
	reassign_slots()
	created = _created_for(path)
	var written := 0
	for entry in roster:
		var slot := String(entry.get("slot", ""))
		var fighter = entry.get("fighter")
		if fighter == null:
			out["error"] = "sin_luchador"
			out["message"] = "el slot %s no tiene Fighter" % slot
			return out
		var res: Dictionary = GS.save(fighter_path(path, slot), fighter)
		if not bool(res.get("ok", false)):
			out["error"] = "luchador_no_guardado"
			out["message"] = "slot %s: %s" % [slot, String(res.get("message", ""))]
			return out
		written += 1
	var shell := serialize_shell()
	var json := JSON.stringify(shell, "\t")
	if json.length() < 2:
		out["error"] = "json_no_serializable"
		out["message"] = "no se pudo serializar la partida"
		return out
	var write_error := _write(path, json)
	if write_error != "":
		out["error"] = "escritura"
		out["message"] = write_error
		return out
	out["ok"] = true
	out["created"] = created
	out["fighters"] = written
	out["bytes"] = json.to_utf8_buffer().size()
	return out


## Sobre serializable: TODO menos los objetos `Fighter` (esos van por GameState).
func serialize_shell() -> Dictionary:
	var members: Array = []
	for entry in roster:
		members.append({
			"slot": String(entry.get("slot", "")),
			"name": String(entry.get("name", "")),
			"role": String(entry.get("role", "")),
			"faction": String(entry.get("faction", "")),
			"stat_preset": String(entry.get("stat_preset", "")),
			"day_joined": int(entry.get("day_joined", 1)),
			"paid": int(entry.get("paid", 0)),
			"skills": (entry.get("skills", {}) as Dictionary).duplicate(true),
		})
	return {
		"version": VERSION,
		"created": created,
		"seed": seed,
		"origin_id": origin_id,
		"day": day,
		"money": money,
		"battles": battles,
		"won": won,
		"lost": lost,
		"deaths": deaths,
		"offers_made": offers_made,
		"over": over,
		"end_reason": end_reason,
		"reputation": reputation.duplicate(true),
		"inventory": inventory.duplicate(true),
		"prosthetics": prosthetics.duplicate(true),
		"home_town": home_town,
		"current_town": current_town,
		"trips": trips,
		"last_travel": last_travel.duplicate(true),
		"pending_encounter": pending_encounter.duplicate(true),
		"roster": members,
		"log": log_lines.duplicate(),
		"last_fight": last_fight.duplicate(true),
	}


## Carga una partida. Devuelve `{ok, run, path, error, message, warnings}`.
## No muta nada si falla: el `RunState` se construye solo al final.
static func load_run(path := DEFAULT_PATH) -> Dictionary:
	var out := {"ok": false, "run": null, "path": path, "error": "", "message": "",
			"warnings": []}
	if path.strip_edges() == "":
		out["error"] = "ruta_vacia"
		out["message"] = "la ruta del guardado está vacía"
		return out
	if not FileAccess.file_exists(path):
		out["error"] = "no_existe"
		out["message"] = "no hay partida en " + path
		return out
	var raw := FileAccess.get_file_as_string(path)
	if raw.strip_edges() == "":
		out["error"] = "json_invalido"
		out["message"] = "el archivo de la partida está vacío"
		return out
	var parser := JSON.new()
	if parser.parse(raw) != OK:
		out["error"] = "json_invalido"
		out["message"] = "el JSON de la partida no se puede leer (línea %d: %s)" % [
			parser.get_error_line(), parser.get_error_message()]
		return out
	if not (parser.data is Dictionary):
		out["error"] = "estructura"
		out["message"] = "la partida no es un objeto JSON"
		return out
	var shell: Dictionary = parser.data
	var checked := _validate_shell(shell)
	if not bool(checked.get("ok", false)):
		out["error"] = String(checked.get("error", "estructura"))
		out["message"] = String(checked.get("message", ""))
		return out
	var warnings: Array = checked.get("warnings", [])

	# Luchadores: se construyen primero en un roster temporal. Si uno falla, no
	# se devuelve nada (mejor no cargar que cargar medio roster).
	var presets := F.load_presets()
	var temp: Array = []
	var seed_value := int(shell.get("seed", 0))
	var index := 0
	for entry in (shell.get("roster", []) as Array):
		var member: Dictionary = entry
		var slot := String(member.get("slot", ""))
		var preset := String(member.get("stat_preset", ""))
		var values := F.preset_values(preset, presets) if preset != "" else {}
		if values.is_empty():
			warnings.append("slot %s: preset desconocido '%s' (skill de relleno)" % [
				slot, preset])
		var fighter = F.new(String(member.get("name", "?")), "", "", values, MAX_HP,
				seed_value + (index + 1) * SEED_STEP, String(member.get("faction", "")))
		var res: Dictionary = GS.load(fighter_path(path, slot), fighter)
		if not bool(res.get("ok", false)):
			out["error"] = "luchador_no_cargado"
			out["message"] = "slot %s: %s" % [slot, String(res.get("message", ""))]
			return out
		if not bool(res.get("fighter_ok", true)) or not bool(res.get("combat_ok", true)):
			warnings.append("slot %s: se descartó equipo/condición inválida" % slot)
		var member_entry := {
			"slot": slot,
			"name": String(member.get("name", "?")),
			"role": String(member.get("role", "")),
			"faction": String(member.get("faction", "")),
			"stat_preset": preset,
			"day_joined": int(member.get("day_joined", 1)),
			"paid": int(member.get("paid", 0)),
			"skills": (member.get("skills", {}) as Dictionary).duplicate(true),
			"fighter": fighter,
		}
		# Progresión por uso (carril BU): el bloque `skills` de la entrada manda
		# sobre la plantilla. Sin bloque (guardado viejo) queda la plantilla.
		var applied := PROG.apply_levels(member_entry, fighter)
		if applied > 0 and applied < (member_entry["skills"] as Dictionary).size():
			warnings.append("slot %s: se descartaron skills desconocidas" % slot)
		temp.append(member_entry)
		index += 1

	# Commit: ya está todo validado y cargado.
	var run := RunState.new()
	run.version = VERSION
	run.created = String(shell.get("created", ""))
	run.seed = seed_value
	run.origin_id = String(shell.get("origin_id", ""))
	run.origin = ORIGINS.origin(run.origin_id)
	if run.origin.is_empty():
		warnings.append("origen desconocido en la partida: " + run.origin_id)
	run.day = int(shell.get("day", 1))
	run.money = int(shell.get("money", 0))
	run.battles = int(shell.get("battles", 0))
	run.won = int(shell.get("won", 0))
	run.lost = int(shell.get("lost", 0))
	run.deaths = int(shell.get("deaths", 0))
	run.offers_made = int(shell.get("offers_made", 0))
	run.over = bool(shell.get("over", false))
	run.end_reason = String(shell.get("end_reason", ""))
	run.reputation = (shell.get("reputation", {}) as Dictionary).duplicate(true)
	run.inventory = (shell.get("inventory", {}) as Dictionary).duplicate(true)
	run.prosthetics = (shell.get("prosthetics", []) as Array).duplicate(true)
	run.home_town = String(shell.get("home_town", HOME_TOWN))
	run.current_town = String(shell.get("current_town", run.home_town))
	run.trips = int(shell.get("trips", 0))
	run.last_travel = (shell.get("last_travel", {}) as Dictionary).duplicate(true)
	run.pending_encounter = (shell.get("pending_encounter", {}) as Dictionary) \
			.duplicate(true)
	run.roster = temp
	run.log_lines = (shell.get("log", []) as Array).duplicate()
	run.last_fight = (shell.get("last_fight", {}) as Dictionary).duplicate(true)
	out["ok"] = true
	out["run"] = run
	out["warnings"] = warnings
	return out


static func exists(path := DEFAULT_PATH) -> bool:
	return FileAccess.file_exists(path)


static func clear(path := DEFAULT_PATH) -> bool:
	var removed := false
	if FileAccess.file_exists(path):
		removed = DirAccess.remove_absolute(path) == OK
	var base := path
	if base.ends_with(".json"):
		base = base.substr(0, base.length() - 5)
	var dir := DirAccess.open(path.get_base_dir())
	if dir != null:
		var prefix := base.get_file() + "."
		dir.list_dir_begin()
		var name := dir.get_next()
		while name != "":
			if name.begins_with(prefix) and name.ends_with(".json"):
				if dir.remove(name) == OK:
					removed = true
			name = dir.get_next()
		dir.list_dir_end()
	return removed


# --- Validación del sobre -----------------------------------------------------

## Valida tipos y rangos del sobre. Devuelve `{ok, error, message, warnings}`.
## No construye luchadores ni lee sus archivos.
static func _validate_shell(shell: Dictionary) -> Dictionary:
	var bad := {"ok": false, "error": "", "message": "", "warnings": []}
	if String(shell.get("version", "")) != VERSION:
		bad["error"] = "version"
		bad["message"] = "versión de partida no soportada: %s (se entiende %s)" % [
			str(shell.get("version", "")), VERSION]
		return bad
	for key in ["seed", "day", "money", "battles", "won", "lost", "deaths",
			"offers_made"]:
		if not _is_int(shell.get(key, null)):
			bad["error"] = "tipo"
			bad["message"] = "%s no es un entero" % key
			return bad
	if int(shell["day"]) < 1:
		bad["error"] = "rango"
		bad["message"] = "day tiene que ser >= 1"
		return bad
	for key in ["money", "battles", "won", "lost", "deaths", "offers_made"]:
		if int(shell[key]) < 0:
			bad["error"] = "rango"
			bad["message"] = "%s no puede ser negativo" % key
			return bad
	if String(shell.get("origin_id", "")).strip_edges() == "":
		bad["error"] = "origen"
		bad["message"] = "la partida no trae origin_id"
		return bad
	if not (shell.get("over", null) is bool):
		bad["error"] = "tipo"
		bad["message"] = "over no es booleano"
		return bad
	for key in ["created", "end_reason"]:
		if shell.has(key) and not (shell.get(key) is String):
			bad["error"] = "tipo"
			bad["message"] = "%s no es texto" % key
			return bad

	var warnings: Array = []
	var reputation = shell.get("reputation", {})
	if not (reputation is Dictionary):
		bad["error"] = "reputacion"
		bad["message"] = "reputation no es un objeto"
		return bad
	for key in reputation:
		if not _is_int(reputation[key]) or int(reputation[key]) < -100 \
				or int(reputation[key]) > 100:
			bad["error"] = "reputacion"
			bad["message"] = "reputation.%s fuera de -100..100" % String(key)
			return bad

	var inventory = shell.get("inventory", {})
	if not (inventory is Dictionary):
		bad["error"] = "inventario"
		bad["message"] = "inventory no es un objeto"
		return bad
	for key in inventory:
		if String(key) == "" or not _is_int(inventory[key]) or int(inventory[key]) < 1:
			bad["error"] = "inventario"
			bad["message"] = "inventory.%s no es una cantidad válida" % String(key)
			return bad

	var prosthetics = shell.get("prosthetics", [])
	if not (prosthetics is Array):
		bad["error"] = "protesis"
		bad["message"] = "prosthetics no es una lista"
		return bad
	for item in prosthetics:
		if not (item is Dictionary):
			bad["error"] = "protesis"
			bad["message"] = "prosthetics trae una entrada que no es objeto"
			return bad
		if not F.PARTS.has(String((item as Dictionary).get("slot", ""))):
			bad["error"] = "protesis"
			bad["message"] = "prótesis con parte desconocida"
			return bad
		if String((item as Dictionary).get("id", "")) == "":
			bad["error"] = "protesis"
			bad["message"] = "prótesis sin id"
			return bad

	# Viaje y progresión (carril BU): CLAVES OPCIONALES. Un `run_v1` anterior
	# al carril no las trae y se carga igual (sin viaje y sin XP); si vienen, se
	# validan. No se sube la versión del sobre: la ausencia es válida.
	for key in ["home_town", "current_town"]:
		if shell.has(key) and not (shell.get(key) is String):
			bad["error"] = "viaje"
			bad["message"] = "%s no es texto" % key
			return bad
	if shell.has("trips"):
		if not _is_int(shell.get("trips")) or int(shell["trips"]) < 0:
			bad["error"] = "viaje"
			bad["message"] = "trips no es un entero >= 0"
			return bad
	for key in ["last_travel", "pending_encounter"]:
		if shell.has(key) and not (shell.get(key) is Dictionary):
			bad["error"] = "viaje"
			bad["message"] = "%s no es un objeto" % key
			return bad

	var roster = shell.get("roster", [])
	if not (roster is Array) or (roster as Array).is_empty():
		bad["error"] = "roster"
		bad["message"] = "la partida no trae roster"
		return bad
	var seen := {}
	for i in roster.size():
		var entry = (roster as Array)[i]
		if not (entry is Dictionary):
			bad["error"] = "roster"
			bad["message"] = "roster[%d] no es un objeto" % i
			return bad
		var slot := String((entry as Dictionary).get("slot", ""))
		if slot == "":
			bad["error"] = "roster"
			bad["message"] = "roster[%d] sin slot" % i
			return bad
		if seen.has(slot):
			bad["error"] = "roster"
			bad["message"] = "slot repetido: " + slot
			return bad
		seen[slot] = true
		for key in ["name", "role", "faction", "stat_preset"]:
			if not ((entry as Dictionary).get(key, null) is String):
				bad["error"] = "roster"
				bad["message"] = "roster[%d].%s no es texto" % [i, key]
				return bad
		if String((entry as Dictionary).get("name", "")) == "":
			bad["error"] = "roster"
			bad["message"] = "roster[%d] sin nombre" % i
			return bad
		for key in ["day_joined", "paid"]:
			if not _is_int((entry as Dictionary).get(key, null)):
				bad["error"] = "roster"
				bad["message"] = "roster[%d].%s no es entero" % [i, key]
				return bad
		var skills = (entry as Dictionary).get("skills", {})
		if not (skills is Dictionary):
			bad["error"] = "roster"
			bad["message"] = "roster[%d].skills no es un objeto" % i
			return bad
		for skill_id in skills:
			if not PROG.has_skill(String(skill_id)):
				warnings.append("roster[%d].skills: skill desconocida %s" % [i,
						String(skill_id)])
				continue
			var total = (skills as Dictionary)[skill_id]
			if not (total is int or total is float) or not is_finite(float(total)) \
					or float(total) < 0.0:
				bad["error"] = "roster"
				bad["message"] = "roster[%d].skills.%s no es un XP válido" % [i,
						String(skill_id)]
				return bad
	if not seen.has(ACTIVE_SLOT):
		bad["error"] = "roster"
		bad["message"] = "el roster no trae el slot activo '%s'" % ACTIVE_SLOT
		return bad
	if String((roster as Array)[0].get("slot", "")) != ACTIVE_SLOT:
		bad["error"] = "roster"
		bad["message"] = "el slot activo tiene que ir primero"
		return bad
	if (roster as Array).size() > ROSTER_CAP:
		bad["error"] = "roster"
		bad["message"] = "roster de %d (tope %d)" % [(roster as Array).size(), ROSTER_CAP]
		return bad

	var log_lines = shell.get("log", [])
	if not (log_lines is Array):
		bad["error"] = "log"
		bad["message"] = "log no es una lista"
		return bad
	for line in log_lines:
		if not (line is String):
			warnings.append("log: se descarta una entrada que no es texto")
			break
	if not (shell.get("last_fight", {}) is Dictionary):
		bad["error"] = "last_fight"
		bad["message"] = "last_fight no es un objeto"
		return bad

	if not ORIGINS.has(String(shell["origin_id"])):
		warnings.append("origen desconocido: " + String(shell["origin_id"]))
	return {"ok": true, "error": "", "message": "", "warnings": warnings}


# --- Utilidades --------------------------------------------------------------

static func _is_int(value) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
			and float(value) == floorf(float(value))


## `created` de un guardado válido anterior (la fecha de la partida no cambia al
## re-guardar); si no hay o está corrupto, se pone una nueva.
static func _created_for(path: String) -> String:
	if FileAccess.file_exists(path):
		var raw := FileAccess.get_file_as_string(path)
		var parser := JSON.new()
		if parser.parse(raw) == OK and parser.data is Dictionary:
			var previous: Dictionary = parser.data
			if String(previous.get("version", "")) == VERSION:
				var value := String(previous.get("created", ""))
				if value != "":
					return value
	return Time.get_datetime_string_from_system(true)


static func _write(path: String, text: String) -> String:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "no se pudo escribir %s (error %d)" % [path, FileAccess.get_open_error()]
	file.store_string(text)
	file.close()
	if not FileAccess.file_exists(path):
		return "el archivo no quedó escrito en " + path
	return ""
