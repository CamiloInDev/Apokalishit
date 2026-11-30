class_name Origins
extends RefCounted
## Orígenes de partida (carril BO, "modo partida: inicio solo").
##
## `game/data/origins.json` es la ÚNICA fuente: tres inicios con texto propio
## ("Sin nada", "Deudor" y "Chatarrero"), el equipo y dinero con los que se
## empieza, la reputación de facción, las prótesis de chatarra (sin efecto hasta
## el carril BP) y la etiqueta del primer combate. También trae la tabla de roles
## de recluta y la lista corta de la tienda del campamento.
##
## Nada de aquí inventa ids: el arma sale de `weapons.json`, la armadura de
## `armors.json`, las facciones de `world_theme.json` y las plantillas `STATS` de
## `stat_presets.json`. `validate_all()` lo comprueba y la suite
## `test_run_state.gd` lo exige.
##
## Uso:
##   Origins.ids()                    -> ["sin_nada", "deudor", "chatarrero"]
##   Origins.origin("deudor")         -> copia del origen ({} si no existe)
##   Origins.validate_all()           -> {ok, checked, errors, origins}
##   Origins.recruit_roles()          -> {rol: {name, stat_preset, weapon, ...}}

const PATH := "res://data/origins.json"
## Versión del esquema de `origins.json` (no la del guardado de partida).
const VERSION := 1
## Los tres inicios que promete el carril. Un id fuera de esta lista se marca
## como error en el validador (el juego no inventa orígenes).
const ORIGIN_IDS := ["sin_nada", "deudor", "chatarrero"]
## Palabras que NUNCA deben aparecer en el texto propio (regla dura del repo).
const BANNED_WORDS := ["kenshi"]

const F := preload("res://scripts/fighter.gd")
const FP := preload("res://scripts/faction_profile.gd")
const PX := preload("res://scripts/prosthetics.gd")

static var _cache := {}


# --- Carga -------------------------------------------------------------------

## Contenido del JSON con índices. Una carga por proceso.
## Devuelve `{ok, error, meta, origins, by_id, recruit_roles, names, shop}`.
static func data() -> Dictionary:
	if not _cache.is_empty():
		return _cache
	var out := {
		"ok": false, "error": "", "meta": {}, "origins": [], "by_id": {},
		"recruit_roles": {}, "names": {}, "shop": [],
	}
	var raw = _load_json(PATH)
	if not (raw is Dictionary):
		out["error"] = "origins.json no se pudo leer"
		_cache = out
		return out
	var doc: Dictionary = raw
	var list: Array = []
	var by_id := {}
	for entry in doc.get("origins", []):
		if not (entry is Dictionary):
			continue
		var origin: Dictionary = entry
		var origin_id := String(origin.get("id", ""))
		if origin_id == "":
			continue
		list.append(origin)
		by_id[origin_id] = origin
	var roles = doc.get("recruit_roles", {})
	var names = doc.get("names", {})
	var shop = doc.get("shop", [])
	out["ok"] = not list.is_empty()
	out["error"] = "" if out["ok"] else "origins.json sin origenes"
	out["meta"] = doc.get("meta", {})
	out["origins"] = list
	out["by_id"] = by_id
	out["recruit_roles"] = roles if roles is Dictionary else {}
	out["names"] = names if names is Dictionary else {}
	out["shop"] = shop if shop is Array else []
	_cache = out
	return out


static func reload() -> void:
	_cache = {}


static func _load_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Origins: no se pudo abrir " + path)
		return null
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		push_error("Origins: JSON invalido en %s (linea %d)" % [path,
				parser.get_error_line()])
		return null
	return parser.data


# --- Consultas ---------------------------------------------------------------

static func all() -> Array:
	return (data().get("origins", []) as Array).duplicate(true)


static func ids() -> Array:
	var out: Array = []
	for origin in data().get("origins", []):
		out.append(String((origin as Dictionary).get("id", "")))
	return out


static func has(origin_id: String) -> bool:
	var by_id: Dictionary = data().get("by_id", {})
	return by_id.has(origin_id)


## Copia del origen (`{}` si no existe): nunca se devuelve la referencia viva.
static func origin(origin_id: String) -> Dictionary:
	var by_id: Dictionary = data().get("by_id", {})
	var raw = by_id.get(origin_id, {})
	return (raw as Dictionary).duplicate(true) if raw is Dictionary else {}


static func first_origin() -> String:
	var list: Array = ids()
	return String(list[0]) if not list.is_empty() else ""


static func recruit_roles() -> Dictionary:
	return (data().get("recruit_roles", {}) as Dictionary).duplicate(true)


static func recruit_role(role_id: String) -> Dictionary:
	var roles: Dictionary = data().get("recruit_roles", {})
	var raw = roles.get(role_id, {})
	return (raw as Dictionary).duplicate(true) if raw is Dictionary else {}


static func shop() -> Array:
	return (data().get("shop", []) as Array).duplicate(true)


static func names() -> Dictionary:
	return (data().get("names", {}) as Dictionary).duplicate(true)


# --- Validación ---------------------------------------------------------------

## Valida un origen contra las tablas medidas. Devuelve `{ok, id, errors}`.
static func validate(origin: Dictionary) -> Dictionary:
	var errors: Array = []
	var origin_id := String(origin.get("id", ""))
	if origin_id == "":
		errors.append("sin id")
	elif not ORIGIN_IDS.has(origin_id):
		errors.append("id fuera de los tres inicios: " + origin_id)
	if String(origin.get("name", "")).strip_edges() == "":
		errors.append("sin nombre")
	if String(origin.get("tagline", "")).strip_edges() == "":
		errors.append("sin tagline")
	var text = origin.get("text", [])
	if not (text is Array) or (text as Array).size() < 3:
		errors.append("text: se piden al menos 3 lineas")
	else:
		for line in text:
			if not (line is String) or String(line).strip_edges() == "":
				errors.append("text: linea vacia")
				break
			if _has_banned(String(line)):
				errors.append("text: linea con contenido de Kenshi")

	var money = origin.get("start_money", null)
	if not _is_int(money) or int(money) < 0:
		errors.append("start_money: entero >= 0")

	var preset := String(origin.get("stat_preset", ""))
	if not _preset_ids().has(preset):
		errors.append("stat_preset desconocido: " + preset)

	var gear = origin.get("gear", {})
	if not (gear is Dictionary):
		errors.append("gear: no es un objeto")
	else:
		var weapon := String((gear as Dictionary).get("weapon", ""))
		if weapon != "":
			var rec := F.weapon_record(weapon)
			if rec.is_empty():
				errors.append("gear.weapon desconocida: " + weapon)
			elif not bool(rec.get("playable", false)):
				errors.append("gear.weapon no es jugable: " + weapon)
		var armor = (gear as Dictionary).get("armor", [])
		if not (armor is Array):
			errors.append("gear.armor: no es una lista")
		else:
			for piece in armor:
				if F.armor_record(String(piece)).is_empty():
					errors.append("gear.armor desconocida: " + String(piece))

	var reputation = origin.get("reputation", {})
	if not (reputation is Dictionary):
		errors.append("reputation: no es un objeto")
	else:
		for key in reputation:
			var value = reputation[key]
			if not _is_int(value) or int(value) < -100 or int(value) > 100:
				errors.append("reputation.%s fuera de -100..100" % String(key))
			if not FP.has_faction(String(key)):
				errors.append("reputation: faccion desconocida " + String(key))

	if not (origin.get("roster", []) is Array):
		errors.append("roster: no es una lista")

	var prosthetics = origin.get("prosthetics", [])
	if not (prosthetics is Array):
		errors.append("prosthetics: no es una lista")
	else:
		for item in prosthetics:
			if not (item is Dictionary):
				errors.append("prosthetics: entrada que no es objeto")
				continue
			var slot := String((item as Dictionary).get("slot", ""))
			if not F.PARTS.has(slot):
				errors.append("prosthetics: parte desconocida " + slot)
			if String((item as Dictionary).get("id", "")) == "":
				errors.append("prosthetics: sin id")
			if String((item as Dictionary).get("name", "")) == "":
				errors.append("prosthetics: sin nombre")
			var bonus = (item as Dictionary).get("bonus", null)
			if not _is_number(bonus) or not is_equal_approx(float(bonus), 0.0):
				errors.append("prosthetics: bonus tiene que ser 0")
			var pid := String((item as Dictionary).get("id", ""))
			if pid != "" and not PX.has(pid):
				errors.append("prosthetics: id fuera del catalogo " + pid)
			elif pid != "" and PX.part_of(pid) != slot:
				errors.append("prosthetics: %s no es de la parte %s" % [pid, slot])

	var recruit_faction := String(origin.get("recruit_faction", ""))
	if not FP.has_faction(recruit_faction):
		errors.append("recruit_faction desconocida: " + recruit_faction)

	var fight = origin.get("first_fight", {})
	if not (fight is Dictionary):
		errors.append("first_fight: no es un objeto")
	else:
		if String((fight as Dictionary).get("label", "")).strip_edges() == "":
			errors.append("first_fight: sin etiqueta")
		if not FP.has_faction(String((fight as Dictionary).get("faction", ""))):
			errors.append("first_fight: faccion desconocida")
		var quality = (fight as Dictionary).get("enemy_quality", null)
		if not _is_number(quality) or float(quality) < 0.0 or float(quality) > 100.0:
			errors.append("first_fight: enemy_quality fuera de 0..100")

	return {"ok": errors.is_empty(), "id": origin_id, "errors": errors}


## Valida los tres orígenes, los roles de recluta, la tienda y los nombres.
## Devuelve `{ok, checked, origins, errors}` con `errors` como lista de texto.
static func validate_all() -> Dictionary:
	var errors: Array = []
	var checked := 0
	var origins: Array = all()
	for origin in origins:
		var res := validate(origin)
		checked += 1
		for error in res.get("errors", []):
			errors.append("%s: %s" % [String((origin as Dictionary).get("id", "?")),
					String(error)])
	var found: Array = []
	for origin in origins:
		found.append(String((origin as Dictionary).get("id", "")))
	found.sort()
	var expected: Array = ORIGIN_IDS.duplicate()
	expected.sort()
	if found != expected:
		errors.append("los origenes no son los tres pedidos: " + str(found))

	var roles: Dictionary = recruit_roles()
	if roles.is_empty():
		errors.append("recruit_roles vacio")
	for role_id in roles:
		var role: Dictionary = roles[role_id]
		checked += 1
		if String(role.get("name", "")) == "":
			errors.append("rol %s sin nombre" % String(role_id))
		if not _preset_ids().has(String(role.get("stat_preset", ""))):
			errors.append("rol %s con preset desconocido" % String(role_id))
		var weapon := String(role.get("weapon", ""))
		if weapon != "" and F.weapon_record(weapon).is_empty():
			errors.append("rol %s con arma desconocida" % String(role_id))
		for piece in role.get("armor", []):
			if F.armor_record(String(piece)).is_empty():
				errors.append("rol %s con armadura desconocida" % String(role_id))
		if not _is_int(role.get("base_price", null)) \
				or int(role.get("base_price", -1)) < 0:
			errors.append("rol %s con base_price invalido" % String(role_id))

	for entry in shop():
		checked += 1
		if not (entry is Dictionary):
			errors.append("shop: entrada que no es objeto")
			continue
		var item_id := String((entry as Dictionary).get("id", ""))
		if not F.is_known_item(item_id):
			errors.append("shop: id desconocido " + item_id)
		if String((entry as Dictionary).get("label", "")) == "":
			errors.append("shop: sin etiqueta " + item_id)
		if not _is_int((entry as Dictionary).get("qty", null)) \
				or int((entry as Dictionary).get("qty", 0)) < 1:
			errors.append("shop: qty invalida " + item_id)
		if (entry as Dictionary).has("quality"):
			var quality = (entry as Dictionary)["quality"]
			if not _is_number(quality) or float(quality) < 0.0 or float(quality) > 100.0:
				errors.append("shop: calidad fuera de 0..100 " + item_id)

	var name_doc := names()
	checked += 1
	if (name_doc.get("first", []) as Array).is_empty() \
			or (name_doc.get("last", []) as Array).is_empty():
		errors.append("names: faltan nombres o apellidos")

	return {"ok": errors.is_empty(), "checked": checked, "origins": origins.size(),
			"errors": errors}


# --- Utilidades ---------------------------------------------------------------

static func _preset_ids() -> Array:
	var out: Array = []
	for preset in F.load_presets():
		if preset is Dictionary:
			out.append(String(preset.get("id", "")))
	return out


static func _has_banned(text: String) -> bool:
	var low := text.to_lower()
	for word in BANNED_WORDS:
		if low.contains(String(word)):
			return true
	return false


static func _is_int(value) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
			and float(value) == floorf(float(value))


static func _is_number(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))
