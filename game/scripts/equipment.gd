class_name Equipment
extends RefCounted
## Instancias de arma M1: tipo (`weapons.json`) x fabricante x modelo
## (`weapon_grades.json`) y calidad por instancia de armadura (`armors.json` +
## `armor_grades.json`). Carril Q + carril AJ.
##
## QUE HACE
## --------
## Un arma "real" de una partida no es el tipo pelado: es el tipo del catalogo
## con los multiplicadores de la marca que la fabrico. Este modulo une las tres
## tablas y devuelve un diccionario **compatible con `damage.gd`** (mismas
## claves: `damage.cut/blunt/pierce`, `weight_kg`, `strength_required`,
## `category`...), sin tocar el arma base.
##
## QUE ESTA MEDIDO Y QUE ES HIPOTESIS
## ----------------------------------
## Medido (carril M, `docs/m1-grades.md` §3): `cut_mod`, `blunt_mod`,
## `price_mod`, `weight_mod`, `min_cut`, `overall_level`, `attack_mod` y
## `defence_mod` del modelo, leidos de `type_51` / `type_50` del FCS.
##
## Medido (carril F, `docs/m1-formula-ghidra.md` §4.4): `strength_required =
## 2 x peso_kg`; por eso se **recalcula** con el peso ya escalado (si no, el
## requisito de fuerza se queda con el del arma base y `weight_mod` no serviria
## de nada).
##
## HIPOTESIS (marcada en cada instancia, `unverified`):
##   - `value` (precio) = `value` base x `price_mod`. El motor lee un
##     `price mod`, pero **no se confirmo** que sea el del fabricante ni que
##     multiplique a `long.value` (`docs/m1-grades.md` §5.2).
##   - No se apilan `attack_mod` / `defence_mod` del modelo con los del arma:
##     la regla (suma, mayor, uno solo) no esta verificada (§5.5). Se conservan
##     los del arma y los del modelo viajan en `grade`.
##   - `min_cut` del fabricante (absoluto, 1) no se aplica: `damage.gd` usa el
##     suelo de las constantes. Se expone en `grade`/`min_cut` para cuando se
##     sepa donde entra (§5.4).
##
## El resultado lleva `price_verified: false` para que nadie consuma el precio
## como si estuviera medido.
##
## Regla de datos: si el fabricante no lista el modelo, la pareja no existe y
## se devuelve `{}` con error (docs/m1-grades.md §6.1). Que el fabricante no
## fabrique ese TIPO de arma no invalida la instancia (el catalogo de tipos y
## el de fabricantes no se solapan del todo); se marca en `grade.compatible`.
##
## ARMADURA (carril AJ, `docs/m1-armor-grades.md`)
## ---------------------------------------------
## La armadura no tiene "fabricante x modelo": tiene una **calidad por
## instancia** de 0 a 100 que el juego genera al fabricar. `armor_instance(id,
## nivel)` copia el registro de `armors.json` y le pone:
##   - `quality` = nivel / 100 (0..1), que es lo que lee `Damage.quality_t`;
##   - `level` = el nivel entero;
##   - `level_bonus` intacto (es de la plantilla, no de la instancia).
## Asi `Damage.quality_t(instancia, consts)` da `clamp(0.01*level_bonus +
## nivel/100, 0, 1)`, exactamente la formula medida. No se toca el original.

const WEAPONS_PATH := "res://data/weapons.json"
const GRADES_PATH := "res://data/weapon_grades.json"
const ARMORS_PATH := "res://data/armors.json"
const ARMOR_GRADES_PATH := "res://data/armor_grades.json"
## Protesis de miembro (carril BP): el catalogo vive en `prosthetics.gd`.
const PROSTHETICS := preload("res://scripts/prosthetics.gd")

## Misma regla que `damage.gd` (`docs/m1-equipo.md` §7): 2 x kg.
const STRENGTH_PER_KG := 2.0

## Lo que no esta medido y viaja en cada instancia.
const UNVERIFIED := [
	"price: value x price_mod (no confirmado en Ghidra; docs/m1-grades.md §5.2)",
	"attack_mod/defence_mod del modelo no se apilan con los del arma (§5.5)",
	"min_cut del fabricante no se aplica al dano (§5.4)",
	"overall_level 1-100: nivel de calidad, no multiplicador de dano (§5.3)",
]

static var _cache := {}


static func load_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Equipment: no se pudo abrir " + path)
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed == null:
		push_error("Equipment: JSON invalido en " + path)
	return parsed


static func load_grades(path: String = GRADES_PATH) -> Dictionary:
	var data = load_json(path)
	return data if data is Dictionary else {}


static func load_armor_grades(path: String = ARMOR_GRADES_PATH) -> Dictionary:
	return load_grades(path)


# --- Indices (una vez por proceso) ----------------------------------------

## Todo indexado por id: armas, fabricantes y modelos (y armaduras + sus
## gradas). Se construye una vez. Los `path` solo cuentan en la primera llamada
## del proceso (o tras `reload()`); luego se usa la cache.
static func data(weapons_path := WEAPONS_PATH, grades_path := GRADES_PATH,
		armors_path := ARMORS_PATH, armor_grades_path := ARMOR_GRADES_PATH) -> Dictionary:
	if _cache.is_empty():
		var grades := load_grades(grades_path)
		var armor_grade_doc := load_armor_grades(armor_grades_path)
		var raw_weapons = load_json(weapons_path)
		var raw_armors = load_json(armors_path)
		var weapon_list: Array = []
		if raw_weapons is Dictionary:
			var list = raw_weapons.get("weapons", [])
			if list is Array:
				weapon_list = list
		var armor_list: Array = []
		if raw_armors is Dictionary:
			var list = raw_armors.get("armors", [])
			if list is Array:
				armor_list = list
		var makers := {}
		for m in grades.get("manufacturers", []):
			if m is Dictionary and String(m.get("id", "")) != "":
				makers[String(m["id"])] = m
		var models := {}
		for m in grades.get("materials", []):
			if m is Dictionary and String(m.get("id", "")) != "":
				models[String(m["id"])] = m
		var weapons := {}
		for w in weapon_list:
			if w is Dictionary and String(w.get("id", "")) != "":
				weapons[String(w["id"])] = w
		var armors := {}
		for a in armor_list:
			if a is Dictionary and String(a.get("id", "")) != "":
				armors[String(a["id"])] = a
		_cache = {
			"grades": grades,
			"weapons": weapons,
			"manufacturers": makers,
			"models": models,
			"armor_grades": armor_grade_doc,
			"armors": armors,
		}
		if weapons.is_empty() or makers.is_empty() or models.is_empty():
			push_error("Equipment: faltan armas, fabricantes o modelos")
		if armors.is_empty():
			push_error("Equipment: falta armors.json")
		if armor_grade_doc.is_empty():
			push_error("Equipment: falta armor_grades.json")
	return _cache


## Solo para tests: vuelve a leer los JSON (por si se editan entre casos).
static func reload() -> void:
	_cache = {}


# --- Selector -------------------------------------------------------------

## Todos los fabricantes, ordenados por nombre. Cada entrada lleva los
## multiplicadores y cuantos modelos/tipos declara.
static func manufacturers() -> Array:
	var d := data()
	var makers: Dictionary = d["manufacturers"]
	var out := []
	for id in makers:
		var m: Dictionary = makers[id]
		out.append({
			"id": String(m.get("id", "")),
			"name": String(m.get("name", "")),
			"cut_mod": float(m.get("cut_mod", 1.0)),
			"blunt_mod": float(m.get("blunt_mod", 1.0)),
			"price_mod": float(m.get("price_mod", 1.0)),
			"weight_mod": float(m.get("weight_mod", 1.0)),
			"min_cut": int(m.get("min_cut", 0)),
			"models": (m.get("weapon_models", []) as Array).size(),
			"weapon_types": (m.get("weapon_type_ids", []) as Array).size(),
			"source": String(m.get("source", "")),
		})
	out.sort_custom(func(a, b): return String(a["name"]) < String(b["name"]))
	return out


static func manufacturer_by_id(manufacturer_id: String) -> Dictionary:
	var makers: Dictionary = data()["manufacturers"]
	if not makers.has(manufacturer_id):
		push_error("Equipment: fabricante desconocido: " + manufacturer_id)
		return {}
	return makers[manufacturer_id]


static func model_by_id(model_id: String) -> Dictionary:
	var models: Dictionary = data()["models"]
	if not models.has(model_id):
		push_error("Equipment: modelo desconocido: " + model_id)
		return {}
	return models[model_id]


## Hereda los datos del fabricante en cada modelo (los multiplicadores son de
## la marca, no del modelo).
static func _grade_row(maker_id: String, model_id: String, entry: Dictionary) -> Dictionary:
	var maker: Dictionary = data()["manufacturers"].get(maker_id, {})
	var model: Dictionary = data()["models"].get(model_id, {})
	return {
		"manufacturer_id": maker_id,
		"manufacturer_name": String(maker.get("name", "")),
		"model_id": model_id,
		"model_name": String(model.get("name", entry.get("name", ""))),
		"level": int(entry.get("level", model.get("overall_level", 0))),
		"chance": int(entry.get("chance", 0)),
		"cut_mod": float(maker.get("cut_mod", 1.0)),
		"blunt_mod": float(maker.get("blunt_mod", 1.0)),
		"price_mod": float(maker.get("price_mod", 1.0)),
		"weight_mod": float(maker.get("weight_mod", 1.0)),
		"min_cut": int(maker.get("min_cut", 0)),
		"attack_mod": int(model.get("attack_mod", 0)),
		"defence_mod": int(model.get("defence_mod", 0)),
		"overall_scale": float(model.get("overall_scale", 1.0)),
		"scale_length": float(model.get("scale_length", 1.0)),
		"specular_mult": float(model.get("specular_mult", 0.0)),
	}


## Modelos que pueden salir para `weapon_id`, ordenados por nivel.
##
## Sin `manufacturer_id`: solo fabricantes cuyo `weapon_type_ids` incluye el
## tipo (es el selector de botin: "que calidades puede tener esta katana?").
## Con `manufacturer_id`: todos los modelos de ese fabricante, aunque no
## declare el tipo (se usa para construir una instancia concreta).
static func models_for(weapon_id: String, manufacturer_id := "") -> Array:
	var out := []
	var makers: Dictionary = data()["manufacturers"]
	for maker_id in makers:
		if manufacturer_id != "" and String(maker_id) != manufacturer_id:
			continue
		var maker: Dictionary = makers[maker_id]
		if manufacturer_id == "" and not _lists_type(maker, weapon_id):
			continue
		for entry in maker.get("weapon_models", []):
			if entry is Dictionary:
				out.append(_grade_row(String(maker_id),
						String(entry.get("id", "")), entry))
	out.sort_custom(func(a, b):
		if int(a["level"]) != int(b["level"]):
			return int(a["level"]) < int(b["level"])
		return String(a["manufacturer_id"]) < String(b["manufacturer_id"]))
	return out


static func _lists_type(maker: Dictionary, weapon_id: String) -> bool:
	for t in maker.get("weapon_type_ids", []):
		if String(t) == weapon_id:
			return true
	return false


static func _lists_model(maker: Dictionary, model_id: String) -> bool:
	for entry in maker.get("weapon_models", []):
		if entry is Dictionary and String(entry.get("id", "")) == model_id:
			return true
	return false


static func _model_entry(maker: Dictionary, model_id: String) -> Dictionary:
	for entry in maker.get("weapon_models", []):
		if entry is Dictionary and String(entry.get("id", "")) == model_id:
			return entry
	return {}


# --- Instancia ------------------------------------------------------------

## Arma concreta: tipo + fabricante + modelo. Devuelve un dict compatible con
## `damage.gd` (no muta el arma base) o `{}` si algun id no existe o si el
## fabricante no produce ese modelo.
static func instance(weapon_id: String, manufacturer_id: String,
		model_id: String) -> Dictionary:
	var d := data()
	var weapons: Dictionary = d["weapons"]
	if not weapons.has(weapon_id):
		push_error("Equipment: tipo de arma desconocido: " + weapon_id)
		return {}
	var makers: Dictionary = d["manufacturers"]
	if not makers.has(manufacturer_id):
		push_error("Equipment: fabricante desconocido: " + manufacturer_id)
		return {}
	var models: Dictionary = d["models"]
	if not models.has(model_id):
		push_error("Equipment: modelo desconocido: " + model_id)
		return {}
	var maker: Dictionary = makers[manufacturer_id]
	if not _lists_model(maker, model_id):
		push_error("Equipment: el fabricante %s no produce el modelo %s"
				% [manufacturer_id, model_id])
		return {}

	var base: Dictionary = weapons[weapon_id]
	var cut_mod := float(maker.get("cut_mod", 1.0))
	var blunt_mod := float(maker.get("blunt_mod", 1.0))
	var weight_mod := float(maker.get("weight_mod", 1.0))
	var price_mod := float(maker.get("price_mod", 1.0))

	var base_damage: Dictionary = base.get("damage", {})
	var cut := float(base_damage.get("cut", 0.0)) * cut_mod
	var blunt := float(base_damage.get("blunt", 0.0)) * blunt_mod
	var pierce := float(base_damage.get("pierce", 0.0))
	var weight := maxf(0.0, float(base.get("weight_kg", 0.0)) * weight_mod)
	var strength := STRENGTH_PER_KG * weight
	var base_value := int(base.get("value", 0))
	var value := int(round(float(base_value) * price_mod))

	var model: Dictionary = models[model_id]
	var grade := _grade_row(manufacturer_id, model_id,
			_model_entry(maker, model_id))
	grade["compatible"] = _lists_type(maker, weapon_id)
	grade["level_known"] = model.get("overall_level") != null
	grade["craft_list_fixed"] = bool(model.get("craft_list_fixed", false))

	# Copia profunda: el arma base del catalogo no se toca nunca.
	var out: Dictionary = base.duplicate(true)
	out["damage"] = {
		"cut": snappedf(cut, 1e-6),
		"blunt": snappedf(blunt, 1e-6),
		"pierce": snappedf(pierce, 1e-6),
	}
	out["weight_kg"] = snappedf(weight, 1e-6)
	out["strength_required"] = snappedf(strength, 1e-6)
	out["value"] = value
	out["instance_id"] = "%s@%s/%s" % [weapon_id, manufacturer_id, model_id]
	out["grade"] = grade
	out["level"] = int(grade["level"])
	out["min_cut"] = int(grade["min_cut"])
	out["price_verified"] = false
	out["applied"] = {
		"cut_mod": cut_mod,
		"blunt_mod": blunt_mod,
		"weight_mod": weight_mod,
		"price_mod": price_mod,
	}
	out["base"] = {
		"damage": {
			"cut": float(base_damage.get("cut", 0.0)),
			"blunt": float(base_damage.get("blunt", 0.0)),
			"pierce": float(base_damage.get("pierce", 0.0)),
		},
		"weight_kg": float(base.get("weight_kg", 0.0)),
		"strength_required": float(base.get("strength_required",
				STRENGTH_PER_KG * float(base.get("weight_kg", 0.0)))),
		"value": base_value,
	}
	out["unverified"] = UNVERIFIED.duplicate()
	return out


# --- Consumo --------------------------------------------------------------

## El id de instancia que se guarda en un luchador/partida ("katana@ancient/refitted_blade").
static func instance_from_id(instance_id: String) -> Dictionary:
	var at := instance_id.find("@")
	var slash := instance_id.find("/")
	if at <= 0 or slash <= at:
		push_error("Equipment: id de instancia mal formado: " + instance_id)
		return {}
	return instance(instance_id.substr(0, at), instance_id.substr(at + 1, slash - at - 1),
			instance_id.substr(slash + 1))


## Resumen legible para el HUD: "Katana (Ancient, Refitted Blade, nivel 25)".
static func display_name(weapon: Dictionary) -> String:
	var grade = weapon.get("grade", {})
	if not (grade is Dictionary) or grade.is_empty():
		return String(weapon.get("name", ""))
	return "%s (%s, %s, nivel %d)" % [
		String(weapon.get("name", "")),
		String(grade.get("manufacturer_name", "")),
		String(grade.get("model_name", "")),
		int(grade.get("level", 0)),
	]


# --- Armadura: calidad por instancia (carril AJ) --------------------------

## Registro de armadura del catalogo (sin calidad). No se muta: para una pieza
## con calidad se usa `armor_instance()`.
static func armor_by_id(armor_id: String) -> Dictionary:
	var armors: Dictionary = data()["armors"]
	if not armors.has(armor_id):
		push_error("Equipment: armadura desconocida: " + armor_id)
		return {}
	return armors[armor_id]


## El JSON de gradas de armadura entero (`{meta, quality_ladder, materials,
## classes, level_bonus, clothing_specs}`).
static func armor_grades() -> Dictionary:
	return data()["armor_grades"]


## Las 4 specs de material de armadura (cloth/leather/chain/plate), copiadas.
static func armor_materials() -> Array:
	var materials = armor_grades().get("materials", [])
	return (materials as Array).duplicate(true) if materials is Array else []


## Pieza de armadura con calidad: `nivel` 0..100 (acepta float; se recorta).
##
## Devuelve el registro de `armors.json` **copiado en profundidad** con:
##   - `quality` = nivel / 100 (0..1): lo que lee `Damage.quality_t`;
##   - `level` = nivel entero (0..100);
##   - `level_bonus` intacto (viene de la plantilla, no de la instancia);
##   - `instance_id` = "id@nivel" para guardar/HUD;
##   - `applied` y `quality_source` para auditar.
##
## `Damage.quality_t(instancia, consts)` = `clamp(0.01*level_bonus + nivel/100,
## 0, 1)` (`docs/m1-formula-ghidra-2.md` §2.5). El setter real de
## `Armour+0x220` no esta localizado: `quality_verified` viaja en false.
static func armor_instance(armor_id: String, quality := 100.0) -> Dictionary:
	var armors: Dictionary = data()["armors"]
	if not armors.has(armor_id):
		push_error("Equipment: armadura desconocida: " + armor_id)
		return {}
	var raw := float(quality)
	if not is_finite(raw):
		push_error("Equipment: calidad no finita para la armadura " + armor_id)
		return {}
	var level := clampf(raw, 0.0, 100.0)
	var base: Dictionary = armors[armor_id]
	var bonus := int(base.get("level_bonus", 0))
	# Copia profunda: el catalogo (y sus dicts anidados) no se toca nunca.
	var out: Dictionary = base.duplicate(true)
	out["quality"] = snappedf(level / 100.0, 1e-6)
	out["level"] = int(round(level))
	out["level_bonus"] = bonus
	out["instance_id"] = "%s@%d" % [armor_id, int(round(level))]
	out["quality_verified"] = false
	out["quality_source"] = (
		"nivel 0-100 -> quality 0..1 (Armour+0x220, setter no localizado); "
		+ "Damage.quality_t aplica 0.01*level_bonus (docs/m1-armor-grades.md)")
	out["applied"] = {
		"level": out["level"],
		"quality": out["quality"],
		"level_bonus": bonus,
	}
	return out


## Reconstruye una pieza desde el id guardado ("armoured_rags@50").
static func armor_instance_from_id(instance_id: String) -> Dictionary:
	var at := instance_id.rfind("@")
	if at <= 0 or at >= instance_id.length() - 1:
		push_error("Equipment: id de armadura mal formado: " + instance_id)
		return {}
	var level_text := instance_id.substr(at + 1)
	if not level_text.is_valid_float():
		push_error("Equipment: nivel no numerico en " + instance_id)
		return {}
	return armor_instance(instance_id.substr(0, at), float(level_text))


## Resumen para el HUD: "Armoured Rags (nivel 50, plate, medium)".
static func armor_display_name(armor: Dictionary) -> String:
	if armor.is_empty():
		return ""
	var level := int(armor.get("level",
			round(float(armor.get("quality", 1.0)) * 100.0)))
	return "%s (nivel %d, %s, %s)" % [
		String(armor.get("name", "")),
		level,
		String(armor.get("material_type", "")),
		String(armor.get("armour_class", "")),
	]


# --- Protesis de miembro (carril BP) ---------------------------------------
## Una protesis NO es un arma ni una pieza de armadura: no tiene instancia ni
## calidad 0-100 y no ocupa slot (`armors.json` no trae un slot de protesis).
## El catalogo esta en `data/prosthetics.json` y lo lee `prosthetics.gd`; aqui
## solo se expone el id para que `Fighter.equip_from_inventory()` pueda
## distinguirlo de armas y armaduras y para el HUD.

## `true` si el id es una protesis del catalogo (`scrap_left_arm`, ...).
static func is_prosthetic(item_id: String) -> bool:
	return PROSTHETICS.has(item_id)


## Registro de la protesis por id (`{}` si no existe, sin aviso).
static func prosthetic_by_id(item_id: String) -> Dictionary:
	return PROSTHETICS.by_id(item_id)


## Parte que ocupa la protesis ("left_arm"...; "" si el id no existe).
static func prosthetic_part(item_id: String) -> String:
	return PROSTHETICS.part_of(item_id)


## Nombre legible para el HUD ("Brazo de chatarra (izquierdo)").
static func prosthetic_display_name(item_id: String) -> String:
	return PROSTHETICS.label(item_id)


## Atajo de instalacion desde el INVENTARIO: enruta el id del catalogo a su
## parte y delega en `Fighter.install_prosthetic_from_inventory()` (que consume
## la unidad solo si la instalacion tiene exito). `Equipment` no guarda estado:
## esto existe para que el carril de equipo tenga un unico punto de entrada y no
## tenga que conocer el catalogo. Devuelve el mismo dict del `Fighter`.
static func install_prosthetic(fighter, item_id: String) -> Dictionary:
	if fighter == null or not fighter.has_method("install_prosthetic_from_inventory"):
		return {"ok": false, "id": item_id,
				"error": "el luchador no soporta protesis"}
	if not is_prosthetic(item_id):
		return {"ok": false, "id": item_id,
				"error": "protesis desconocida: " + item_id}
	return fighter.install_prosthetic_from_inventory(prosthetic_part(item_id), item_id)
