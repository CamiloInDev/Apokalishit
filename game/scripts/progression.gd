class_name Progression
extends RefCounted
## PROGRESIÓN POR USO (carril BU): las skills suben usándolas, como en Kenshi.
##
## QUÉ ES MEDIDO Y QUÉ ES DISEÑO (docs/m3-progresion.md)
## -----------------------------------------------------
## - Las 33 skills y su nombre salen de `game/data/skills.json` (medido, carril
##   G). La plantilla de cada luchador sale de `stat_presets.json` (medido).
## - **La curva de XP NO está en el FCS**: Kenshi no exporta la tabla de
##   experiencia. Todo lo de aquí (`xp_to_next`, ganancias por acción, tope 100)
##   es **DISEÑO**, marcado así en el código y en la ficha.
## - El NIVEL es entero 1..100 (como el juego original) y vive en
##   `Fighter.skills`, así que `effective_skill()` lo ve sin cambios. El XP
##   acumulado de cada skill vive en el bloque `skills` de la ENTRADA del roster
##   (`RunState.roster[i].skills`), que es lo que viaja en el guardado `run_v1`.
##   Se guarda por ENTRADA y no por slot porque un relevo cambia los slots
##   (`camp._send_reserve`) y el XP tiene que seguir al luchador, no al puesto.
##
## API
## ---
##   Progression.xp_to_next(level)            -> XP para pasar de nivel
##   Progression.total_xp_for(level)          -> XP acumulado al empezar el nivel
##   Progression.level_from_total(xp)         -> nivel 1..100
##   Progression.award(run, fighter, "swing") -> XP de UNA acción (dict)
##   Progression.award_battle(run, f, stats)  -> XP de una pelea entera
##   Progression.apply_levels(entry, fighter) -> aplica el bloque al Fighter
##   Progression.snapshot(run, fighter)       -> niveles y % para el HUD
##   Progression.gains_text(levelups)         -> "+1 attack · +1 katana"
##
## LÍMITES: no hay XP de habilidades pasivas de Kenshi que el modelo no usa
## (robo, sigilo, ciencia…): las acciones existen pero el juego no las dispara
## todavía. `repair` (robótica) queda listo para el carril BP.

const SKILLS_PATH := "res://data/skills.json"

## Tope de skill: el de Kenshi (1..100).
const MAX_LEVEL := 100
const MIN_LEVEL := 1

## Curva de DISEÑO. XP para pasar de L a L+1:
##   coste(L) = BASE + LINEAL x (L-1) + CUAD x (L-1)^2
## L=1 -> 20, L=30 -> 317, L=50 -> 769, L=99 -> 2.723. Crece siempre (sin meseta)
## y el rendimiento cae porque la misma acción da el mismo XP. SUPUESTO: el FCS
## no trae la curva real.
const BASE_COST := 20.0
const COST_LINEAR := 3.0
const COST_QUAD := 0.25

## Ganancias por acción (DISEÑO). `weapon` = skill del arma que empuña
## (`katana`, `blunt`, `hackers`…); `fists` si va desarmado.
const ACTION_GAINS := {
	"swing": {"weapon": 5.0, "attack": 3.0, "strength": 1.0, "dexterity": 2.0},
	"hit": {"weapon": 3.0, "attack": 2.0, "dexterity": 1.0},
	"blocked_hit": {"weapon": 2.0, "attack": 1.0},
	"block": {"defence": 5.0, "dexterity": 1.0},
	"taken_hit": {"toughness2": 6.0, "strength": 1.0},
	"feint": {"attack": 1.0, "dexterity": 2.0},
	"treat": {"medic": 6.0},
	"repair": {"robotics": 6.0},
	"travel_day": {"athletics": 4.0},
}

## Contadores de la arena que alimentan `award_battle` (mismas claves que
## `arena_model.combat_stats`).
const BATTLE_ACTIONS := [
	["swing", "swings"],
	["hit", "hits"],
	["blocked_hit", "blocked_hits"],
	["block", "blocks"],
	["taken_hit", "hits_taken"],
	["feint", "feints"],
	["treat", "treatments"],
]

## Skills que pinta el HUD del campamento (las seis que deciden la pelea).
const HUD_SKILLS := ["attack", "defence", "toughness2", "strength", "dexterity",
		"athletics"]

## Nombres de PANTALLA (el id del FCS se queda tal cual en los datos y en el
## guardado). `toughness2` es el campo `float.toughness2` de Kenshi.
const DISPLAY_NAMES := {"toughness2": "toughness"}

static var _skill_ids := {}
static var _skill_names := {}
static var _loaded := false


# --- Catálogo de skills -------------------------------------------------------

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var file := FileAccess.open(SKILLS_PATH, FileAccess.READ)
	if file == null:
		push_error("Progression: no se pudo abrir " + SKILLS_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("Progression: JSON inválido en " + SKILLS_PATH)
		return
	for row in (parsed as Dictionary).get("skills", []):
		if not (row is Dictionary):
			continue
		var id := String((row as Dictionary).get("id", ""))
		if id == "":
			continue
		_skill_ids[id] = true
		_skill_names[id] = String((row as Dictionary).get("name", id))


## Solo para tests: vuelve a leer `skills.json`.
static func reload() -> void:
	_skill_ids = {}
	_skill_names = {}
	_loaded = false


static func skill_ids() -> Array:
	_load()
	var out: Array = _skill_ids.keys()
	out.sort()
	return out


static func has_skill(skill_id: String) -> bool:
	_load()
	return _skill_ids.has(skill_id)


## Nombre legible (`toughness2` -> `toughness`); el id si no está en el JSON.
static func skill_name(skill_id: String) -> String:
	_load()
	if DISPLAY_NAMES.has(skill_id):
		return String(DISPLAY_NAMES[skill_id])
	return String(_skill_names.get(skill_id, skill_id))


# --- Curva (DISEÑO) -----------------------------------------------------------

## XP para pasar de `level` al siguiente. 0 en el tope.
static func xp_to_next(level: int) -> int:
	if level >= MAX_LEVEL:
		return 0
	var l := float(clampi(level, MIN_LEVEL, MAX_LEVEL) - 1)
	return int(roundf(BASE_COST + COST_LINEAR * l + COST_QUAD * l * l))


## XP acumulado al EMPEZAR `level` (nivel 1 = 0).
static func total_xp_for(level: int) -> int:
	var total := 0
	for step in range(MIN_LEVEL, clampi(level, MIN_LEVEL, MAX_LEVEL)):
		total += xp_to_next(step)
	return total


## Nivel 1..100 para un XP acumulado (monótono, con tope).
static func level_from_total(xp: float) -> int:
	if not is_finite(xp) or xp <= 0.0:
		return MIN_LEVEL
	var remaining := xp
	var level := MIN_LEVEL
	while level < MAX_LEVEL and remaining >= float(xp_to_next(level)):
		remaining -= float(xp_to_next(level))
		level += 1
	return level


## XP dentro del nivel actual (`total - total_xp_for(level)`).
static func xp_in_level(xp: float) -> float:
	if not is_finite(xp) or xp <= 0.0:
		return 0.0
	var level := level_from_total(xp)
	return maxf(0.0, xp - float(total_xp_for(level)))


## Progreso 0..1 hacia el siguiente nivel (1.0 en el tope).
static func level_progress(xp: float) -> float:
	var level := level_from_total(xp)
	if level >= MAX_LEVEL:
		return 1.0
	var need := float(xp_to_next(level))
	if need <= 0.0:
		return 1.0
	return clampf(xp_in_level(xp) / need, 0.0, 1.0)


# --- Estado por luchador ------------------------------------------------------

## Entrada del roster del `RunState` a la que pertenece `fighter` ({} si no
## está: p. ej. luchadores de la arena que no son de la partida).
static func entry_for(run, fighter) -> Dictionary:
	if run == null or fighter == null:
		return {}
	for entry in run.roster:
		if entry.get("fighter") == fighter:
			return entry
	return {}


## Bloque `skills` de la entrada (`skill -> xp acumulado`). Lo crea si falta.
static func skills_block(run, fighter, create := true) -> Dictionary:
	var entry := entry_for(run, fighter)
	if entry.is_empty():
		return {}
	var block = entry.get("skills", null)
	if block is Dictionary:
		return block
	if not create:
		return {}
	var fresh := {}
	entry["skills"] = fresh
	return fresh


## Nivel ACTUAL de una skill: del XP guardado; si no hay, el de la plantilla.
static func level_of(run, fighter, skill_id: String) -> int:
	if fighter == null:
		return MIN_LEVEL
	var block := skills_block(run, fighter, false)
	if block.has(skill_id):
		return level_from_total(float(block[skill_id]))
	return clampi(int(roundf(fighter.skill(skill_id))), MIN_LEVEL, MAX_LEVEL)


## XP acumulado de una skill (sembrado desde la plantilla si aún no hay).
static func xp_of(run, fighter, skill_id: String) -> float:
	if fighter == null:
		return 0.0
	var block := skills_block(run, fighter, false)
	if block.has(skill_id):
		return maxf(0.0, float(block[skill_id]))
	return float(total_xp_for(level_of(run, fighter, skill_id)))


## Aplica el bloque `skills` de una entrada al `Fighter` (se llama al cargar la
## partida). Solo toca las skills presentes; el resto queda con la plantilla.
static func apply_levels(entry: Dictionary, fighter) -> int:
	if fighter == null:
		return 0
	var block = entry.get("skills", {})
	if not (block is Dictionary):
		return 0
	var applied := 0
	for key in block:
		var skill_id := String(key)
		if not has_skill(skill_id):
			continue
		var total = block[key]
		if not (total is int or total is float):
			continue
		fighter.skills[skill_id] = float(level_from_total(float(total)))
		applied += 1
	return applied


# --- Subida de XP -------------------------------------------------------------

## Suma XP a UNA skill. Devuelve
## `{ok, skill, xp_added, level_from, level_to, leveled, xp, xp_next, pct, error}`.
static func award_skill(run, fighter, skill_id: String, amount: float) -> Dictionary:
	var out := {"ok": false, "skill": skill_id, "xp_added": 0.0, "level_from": 0,
			"level_to": 0, "leveled": false, "xp": 0.0, "xp_next": 0, "pct": 0.0,
			"error": ""}
	if run == null or fighter == null:
		out["error"] = "sin partida o sin luchador"
		return out
	if not has_skill(skill_id):
		out["error"] = "skill desconocida: " + skill_id
		return out
	if not is_finite(amount) or amount <= 0.0:
		out["error"] = "xp inválido"
		return out
	if entry_for(run, fighter).is_empty():
		out["error"] = "el luchador no está en el roster"
		return out
	var block := skills_block(run, fighter, true)
	var before := xp_of(run, fighter, skill_id)
	var cap := float(total_xp_for(MAX_LEVEL))
	var after := minf(before + amount, cap)
	var from := level_from_total(before)
	var to := level_from_total(after)
	if to > from:
		fighter.skills[skill_id] = float(to)
	block[skill_id] = after
	out["ok"] = true
	out["xp_added"] = after - before
	out["level_from"] = from
	out["level_to"] = to
	out["leveled"] = to > from
	out["xp"] = after
	out["xp_next"] = xp_to_next(to)
	out["pct"] = level_progress(after)
	return out


## XP de UNA acción de `ACTION_GAINS` (`swing`, `hit`, `block`, `taken_hit`,
## `treat`, `repair`, `travel_day`, `feint`, `blocked_hit`). `ctx` admite
## `{"weapon_skill": "katana"}` para no mirar el arma del luchador.
## Devuelve `{ok, action, gains:{skill:xp}, levelups:[{skill,from,to}], text}`.
static func award(run, fighter, action: String, ctx := {}) -> Dictionary:
	var out := {"ok": false, "action": action, "gains": {}, "levelups": [],
			"text": "", "error": ""}
	if not ACTION_GAINS.has(action):
		out["error"] = "acción desconocida: " + action
		return out
	if fighter == null or entry_for(run, fighter).is_empty():
		out["error"] = "el luchador no está en el roster"
		return out
	var table: Dictionary = ACTION_GAINS[action]
	for key in table:
		var skill_id := String(key)
		if skill_id == "weapon":
			skill_id = weapon_skill(fighter, ctx)
		if skill_id == "":
			continue
		var res := award_skill(run, fighter, skill_id, float(table[key]))
		if not bool(res.get("ok", false)):
			continue
		out["gains"][skill_id] = float(out["gains"].get(skill_id, 0.0)) \
				+ float(res["xp_added"])
		if bool(res["leveled"]):
			out["levelups"].append({"skill": skill_id,
					"from": int(res["level_from"]), "to": int(res["level_to"])})
	out["ok"] = not (out["gains"] as Dictionary).is_empty()
	out["text"] = levelups_text(out["levelups"])
	return out


## Skill del arma en uso (`unarmed` con los puños). `ctx.weapon_skill` manda si
## viene; si no, se pregunta al `Fighter`.
static func weapon_skill(fighter, ctx := {}) -> String:
	var hinted := String(ctx.get("weapon_skill", ""))
	if hinted != "":
		return hinted
	if fighter == null:
		return "unarmed"
	if fighter.has_method("weapon_skill_id"):
		var id := String(fighter.weapon_skill_id())
		if id != "":
			return id
	return "unarmed"


# --- Pelea completa -----------------------------------------------------------

## XP de una pelea a partir de los contadores de `arena_model.combat_stats`.
## Devuelve `{ok, actions, gains, levelups, text}`; `actions` cuenta lo usado.
static func award_battle(run, fighter, stats: Dictionary,
		outcome := "victoria") -> Dictionary:
	var out := {"ok": false, "actions": {}, "gains": {}, "levelups": [],
			"text": "", "error": ""}
	if run == null or fighter == null:
		out["error"] = "sin partida o sin luchador"
		return out
	if entry_for(run, fighter).is_empty():
		out["error"] = "el luchador no está en el roster"
		return out
	# Todo se acumula y se aplica UNA vez por skill: menos escrituras y el
	# resumen de subidas sale limpio.
	var total := {}
	for pair in BATTLE_ACTIONS:
		var action := String(pair[0])
		var count := int(stats.get(String(pair[1]), 0))
		if count <= 0:
			continue
		out["actions"][action] = count
		var table: Dictionary = ACTION_GAINS[action]
		for key in table:
			var skill_id := String(key)
			if skill_id == "weapon":
				skill_id = weapon_skill(fighter)
			if skill_id == "":
				continue
			total[skill_id] = float(total.get(skill_id, 0.0)) \
					+ float(table[key]) * float(count)
	for skill_id in total:
		var res := award_skill(run, fighter, String(skill_id), float(total[skill_id]))
		if not bool(res.get("ok", false)):
			continue
		out["gains"][String(skill_id)] = float(res["xp_added"])
		if bool(res["leveled"]):
			out["levelups"].append({"skill": String(skill_id),
					"from": int(res["level_from"]), "to": int(res["level_to"])})
	out["ok"] = true
	out["outcome"] = String(outcome)
	out["text"] = levelups_text(out["levelups"])
	return out


## XP por los días de camino (atletismo): 4 XP por día de marcha (diseño).
static func award_travel(run, fighter, days: int) -> Dictionary:
	var out := {"ok": false, "action": "travel_day", "gains": {}, "levelups": [],
			"text": "", "error": ""}
	if days <= 0:
		out["error"] = "sin días de viaje"
		return out
	if run == null or fighter == null or entry_for(run, fighter).is_empty():
		out["error"] = "el luchador no está en el roster"
		return out
	var amount := float(ACTION_GAINS["travel_day"]["athletics"]) * float(days)
	var res := award_skill(run, fighter, "athletics", amount)
	if not bool(res.get("ok", false)):
		out["error"] = String(res.get("error", "no se pudo dar XP"))
		return out
	out["ok"] = true
	out["gains"] = {"athletics": amount}
	if bool(res["leveled"]):
		out["levelups"].append({"skill": "athletics",
				"from": int(res["level_from"]), "to": int(res["level_to"])})
		out["text"] = levelups_text(out["levelups"])
	return out


# --- Presentación -------------------------------------------------------------

## `[{skill, name, level, pct, xp, xp_next}]` de las 6 skills del HUD, en orden.
## Si el luchador tiene arma propia, va delante de `attack`.
static func snapshot(run, fighter) -> Array:
	var out: Array = []
	if fighter == null:
		return out
	var ids: Array = HUD_SKILLS.duplicate()
	var weapon := weapon_skill(fighter)
	if weapon != "" and not ids.has(weapon):
		ids.push_front(weapon)
	for skill_id in ids:
		var xp := xp_of(run, fighter, String(skill_id))
		var level := level_of(run, fighter, String(skill_id))
		out.append({"skill": String(skill_id), "name": skill_name(String(skill_id)),
				"level": level, "pct": level_progress(xp), "xp": xp,
				"xp_next": xp_to_next(level)})
	return out


## Línea del HUD con nivel y progreso: `attack 30 ███░░ 42 %`.
static func snapshot_text(run, fighter) -> String:
	var bits: Array = []
	for row in snapshot(run, fighter):
		var pct := int(roundf(float(row["pct"]) * 100.0))
		bits.append("%s %d %s %d%%" % [String(row["name"]), int(row["level"]),
				_bar(float(row["pct"])), pct])
	return " · ".join(bits)


## Barra ASCII de 5 celdas (el HUD es un `Label`, no un `ProgressBar`).
static func _bar(pct: float) -> String:
	var filled := clampi(int(roundf(clampf(pct, 0.0, 1.0) * 5.0)), 0, 5)
	return "[%s%s]" % ["#".repeat(filled), ".".repeat(5 - filled)]


## Texto de subidas: `"+1 attack · +1 katana"`; vacío si no subió nada.
static func levelups_text(levelups: Array) -> String:
	var bits: Array = []
	for row in levelups:
		if not (row is Dictionary):
			continue
		var delta := int((row as Dictionary).get("to", 0)) \
				- int((row as Dictionary).get("from", 0))
		if delta <= 0:
			continue
		bits.append("+%d %s" % [delta, skill_name(String((row as Dictionary).get(
				"skill", "")))])
	return " · ".join(bits)
