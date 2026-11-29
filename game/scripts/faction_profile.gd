class_name FactionProfile
extends RefCounted
## Perfil de COMBATE de las facciones propias (carril BA, mundo colombiano).
##
## QUE HACE
## --------
## Lee `game/data/world_theme.json` (SOLO LECTURA) y responde por faccion:
##
##   FactionProfile.profile("procesion_del_clavo")
##       -> {id, name, doctrine, gear, skill_preset, multipliers, tactics,
##           colors, silhouette, symbol, ...}
##
##   FactionProfile.measured_faction("procesion_del_clavo")
##       -> {id: "the_holy_nation", exact, note}  (puente a `factions.json`)
##
##   FactionProfile.creature_race("beak_thing")
##       -> fila de `race_stats.json` (animales y maquinas; NUNCA humanos)
##
## LA REGLA DEL PROYECTO (docs/m3-colombia.md §4.1)
## ------------------------------------------------
## Una sola especie humana: la identidad es la FACCION, no la raza. Por eso
## `race_stats.json` queda para animales y maquinas, y un humano se diferencia
## por doctrina + multiplicadores SUAVES (+-10 %). No hay biologias distintas.
##
## QUE ES DATO Y QUE ES DISENO
## ---------------------------
## Dato del tema (`world_theme.json`, carril AZ): las 12 facciones, su doctrina
## 0..100, `group`, `gear`, `skill_preset`, color y silueta.
##
## **PROVISIONAL (diseño, no medido)**:
##   - `multipliers`: `1 + (doctrina - 50) * 0.002`, recortado a 0.9..1.1.
##     Fuerza sale de `aggression`, aguante de `morale`, velocidad de `feint`.
##   - `tactics.extra_slots`, `standoff` y `cooldown_mult` por tactica de grupo
##     (tabla `GROUP_TACTICS`). Los slots base SI son medidos (1, `type_27`).
##   - `measured_faction`: puente declarado a `factions.json`; las tres marcadas
##     `exact = false` son la aproximacion mas cercana, no una equivalencia.
## Nada de esto sale de una formula extraida del binario: es la propuesta de
## diseño que pide `docs/m3-colombia.md` §4.3, aislada para poder ajustarla con
## datos cuando se pruebe en la arena.

const THEME_PATH := "res://data/world_theme.json"
const RACES_PATH := "res://data/race_stats.json"
const PRESETS_PATH := "res://data/stat_presets.json"

## Rango de los multiplicadores: NUNCA fuera de +-10 %.
const MULT_MIN := 0.9
const MULT_MAX := 1.1
## Cuanto mueve UN punto de doctrina (0..100 -> -0.1..+0.1).
const MULT_PER_POINT := 0.002

## La raza humana: una sola. De ella solo se toma la sangre base medida.
const HUMAN_RACE_ID := "human"

## Base medida de los slots de ataque (`combat.max_num_attack_slots` = 1).
const BASE_ATTACK_SLOTS := 1
## Tope de slots (el mismo de `ai_director.gd`: 8).
const ATTACK_SLOTS_CAP := 8

## Campos enteros de doctrina.
const DOCTRINE_KEYS := ["aggression", "block", "feint", "morale", "retreat"]

## Tacticas de grupo que declara el tema (`meta.group_tactics`).
## PROVISIONAL: lo que aporta cada una al combate. `extra_slots` se SUMA a la
## base medida (1); `standoff` es la fraccion del alcance a la que se planta;
## `cooldown_mult` escala el `playback_s` medido de la tecnica.
const GROUP_TACTICS := {
	"solo": {"extra_slots": 0, "standoff": 0.80, "cooldown_mult": 1.0},
	"pair": {"extra_slots": 1, "standoff": 0.80, "cooldown_mult": 1.0},
	"squad": {"extra_slots": 0, "standoff": 0.80, "cooldown_mult": 1.0},
	"line": {"extra_slots": 1, "standoff": 0.78, "cooldown_mult": 1.0},
	"wall": {"extra_slots": 1, "standoff": 0.72, "cooldown_mult": 1.0},
	"swarm": {"extra_slots": 2, "standoff": 0.85, "cooldown_mult": 0.85},
	"charge": {"extra_slots": 1, "standoff": 0.95, "cooldown_mult": 0.90},
	"siege": {"extra_slots": 0, "standoff": 0.90, "cooldown_mult": 1.05},
	"ambush": {"extra_slots": 0, "standoff": 0.60, "cooldown_mult": 1.0},
}

## Que multiplicador mueve cada skill (las que no estan, x1.0). PROVISIONAL:
## fuerza pega (armas y cuerpo), aguante sostiene (defensa, toughness) y
## velocidad mueve (destreza, esquiva, atletismo).
const MULTIPLIER_GROUPS := {
	"strength": ["strength", "attack", "katana", "sabres", "hackers",
			"heavy_weapons", "blunt", "poles", "unarmed", "bow", "turrets",
			"weapon_smith", "armour_smith"],
	"endurance": ["toughness2", "defence", "ff", "labouring", "swimming"],
	"speed": ["dexterity", "athletics", "dodge", "stealth", "thievery",
			"lockpicking"],
}

## Puente declarado faccion propia -> faccion MEDIDA (`factions.json`).
## Fuente: `docs/m3-colombia.md` §4.8. `exact = false` = aproximacion.
const MEASURED_FACTION := {
	"procesion_del_clavo": {"id": "the_holy_nation", "exact": true},
	"cortocircuito": {"id": "flotsam_ninjas", "exact": true},
	"arco_quemado": {"id": "dead_cat", "exact": true},
	"los_faros": {"id": "patriotic_militia", "exact": false},
	"los_salineros": {"id": "traders_guild", "exact": true},
	"consejo_de_aguas": {"id": "fisher", "exact": false},
	"los_terrazos": {"id": "empire_peasants", "exact": true},
	"la_contaduria": {"id": "united_cities", "exact": true},
	"los_fundidores": {"id": "free_traders", "exact": false},
	"consejos_de_marea": {"id": "swampers", "exact": true},
	"casa_de_la_niebla": {"id": "western_hive", "exact": true},
	"guardia_del_llano": {"id": "shek_kingdom", "exact": true},
}

## Nota de las aproximaciones (para HUD/documentacion; no se pinta sola).
const MEASURED_FACTION_NOTE := {
	"los_faros": "gremio armado con contrato (no hay faccion de mantenedores)",
	"consejo_de_aguas": "pescadores de ribera (no hay faccion de juntas de compuerta)",
	"los_fundidores": "gremio de comercio (no hay faccion de forjadores)",
}

static var _cache := {}


# --- Carga -------------------------------------------------------------------

static func _load_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("FactionProfile: no se pudo abrir " + path)
		return null
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("FactionProfile: JSON invalido en " + path)
	return parsed


## Indices del tema, las razas y los presets. Una carga por proceso.
static func data() -> Dictionary:
	if not _cache.is_empty():
		return _cache
	var factions := {}
	var order: Array = []
	var regions := {}
	var meta := {}
	var groups: Array = []
	var theme = _load_json(THEME_PATH)
	if theme is Dictionary:
		meta = theme.get("meta", {})
		for entry in theme.get("factions", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				var fid := String(entry["id"])
				factions[fid] = entry
				order.append(fid)
		for entry in theme.get("regions", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				regions[String(entry["id"])] = entry
		for group in (meta.get("group_tactics", []) if meta is Dictionary else []):
			groups.append(String(group))
	if groups.is_empty():
		groups = GROUP_TACTICS.keys()
	var races := {}
	var races_doc = _load_json(RACES_PATH)
	if races_doc is Dictionary:
		for entry in races_doc.get("races", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				races[String(entry["id"])] = entry
	var presets := {}
	var presets_doc = _load_json(PRESETS_PATH)
	if presets_doc is Dictionary:
		for entry in presets_doc.get("presets", []):
			if entry is Dictionary and String(entry.get("id", "")) != "":
				presets[String(entry["id"])] = entry
	var human = races.get(HUMAN_RACE_ID, {})
	if not (human is Dictionary):
		human = {}
	_cache = {
		"factions": factions,
		"order": order,
		"regions": regions,
		"meta": meta,
		"groups": groups,
		"races": races,
		"presets": presets,
		"human": human,
		"profiles": {},
	}
	return _cache


## Solo para tests: vuelve a leer los JSON.
static func reload() -> void:
	_cache = {}


# --- Facciones ---------------------------------------------------------------

static func faction_ids() -> Array:
	var ids: Array = data()["order"].duplicate()
	return ids


static func has_faction(faction_id: String) -> bool:
	var factions: Dictionary = data()["factions"]
	return factions.has(faction_id)


static func faction_name(faction_id: String) -> String:
	var factions: Dictionary = data()["factions"]
	var raw = factions.get(faction_id, {})
	return String((raw as Dictionary).get("name", "")) if raw is Dictionary else ""


## `1 + (valor - 50) * 0.002` recortado a 0.9..1.1. PROVISIONAL (ver cabecera).
static func multiplier_for(value: float) -> float:
	return clampf(1.0 + (value - 50.0) * MULT_PER_POINT, MULT_MIN, MULT_MAX)


## Tactica de grupo resuelta, con el empuje de la agresion al `standoff`.
## `base_slots` es la base MEDIDA de slots (1 por defecto).
static func tactics_for(group: String, doctrine: Dictionary,
		base_slots := BASE_ATTACK_SLOTS) -> Dictionary:
	var key := group if GROUP_TACTICS.has(group) else "squad"
	var base: Dictionary = (GROUP_TACTICS[key] as Dictionary)
	var aggression := float(doctrine.get("aggression", 50))
	var standoff := clampf(float(base["standoff"])
			+ (aggression - 50.0) * 0.001, 0.5, 1.0)
	var extra := int(base["extra_slots"])
	var raw := int(base_slots) + extra
	return {
		"group": key,
		"extra_slots": extra,
		"attack_slots": clampi(raw, 1, ATTACK_SLOTS_CAP),
		"raw_slots": raw,
		"standoff": standoff,
		"cooldown_mult": float(base["cooldown_mult"]),
		"provisional": true,
	}


## Perfil completo de una faccion ({} si el id no esta en el tema). Devuelve una
## COPIA: el llamante no puede mutar la cache.
static func profile(faction_id: String) -> Dictionary:
	var built := _profile_read(faction_id)
	return built.duplicate(true) if not built.is_empty() else {}


## Perfil de la cache SIN copiar: solo para lecturas internas (una por skill o
## por golpe no puede duplicar todo el perfil).
static func _profile_read(faction_id: String) -> Dictionary:
	var d := data()
	var cached = (d["profiles"] as Dictionary).get(faction_id, null)
	if cached is Dictionary:
		return cached
	var raw = (d["factions"] as Dictionary).get(faction_id, null)
	if not (raw is Dictionary):
		return {}
	var built := _build_profile(raw as Dictionary, d)
	(d["profiles"] as Dictionary)[faction_id] = built
	return built


static func _build_profile(raw: Dictionary, d: Dictionary) -> Dictionary:
	var doctrine_raw = raw.get("doctrine", {})
	if not (doctrine_raw is Dictionary):
		doctrine_raw = {}
	var doctrine := {}
	for key in DOCTRINE_KEYS:
		doctrine[String(key)] = clampi(int(doctrine_raw.get(key, 50)), 0, 100)
	var declared_group := String(doctrine_raw.get("group", "squad"))
	var groups: Array = d["groups"]
	var group := declared_group if groups.has(declared_group) else "squad"
	doctrine["group"] = group
	var multipliers := {
		"strength": multiplier_for(float(doctrine["aggression"])),
		"endurance": multiplier_for(float(doctrine["morale"])),
		"speed": multiplier_for(float(doctrine["feint"])),
	}
	var gear_raw = raw.get("gear", {})
	if not (gear_raw is Dictionary):
		gear_raw = {}
	var weapons := _string_list(gear_raw.get("weapons", []))
	var armor := _string_list(gear_raw.get("armor", []))
	var gear := {
		"weapons": weapons,
		"armor": armor,
		# PROVISIONAL: clase medida de arma (categoria de `weapons.json`) y slot
		# real (`armors.json`) para cada etiqueta del tema. "" = proyectil,
		# herramienta o pieza sin equivalente; NO es un id de catalogo todavia.
		"weapon_classes": {},
		"armor_slots": {},
		"provisional": true,
	}
	for label in weapons:
		gear["weapon_classes"][String(label)] = weapon_class(String(label))
	for label in armor:
		gear["armor_slots"][String(label)] = armor_slot(String(label))
	var preset := String(raw.get("skill_preset", ""))
	var measured := measured_faction(String(raw.get("id", "")))
	var human: Dictionary = d["human"] if d["human"] is Dictionary else {}
	return {
		"id": String(raw.get("id", "")),
		"name": String(raw.get("name", "")),
		"region": String(raw.get("region", "")),
		"ethos": String(raw.get("ethos", "")),
		"taboo": String(raw.get("taboo", "")),
		"colors": _string_list(raw.get("colors", [])),
		"tags": _string_list(raw.get("tags", [])),
		"economy": _string_list(raw.get("economy", [])),
		"gear": gear,
		"doctrine": doctrine,
		"tactics": tactics_for(group, doctrine),
		"skill_preset": preset,
		"skill_preset_known": (d["presets"] as Dictionary).has(preset),
		"multipliers": multipliers,
		"vitals": {
			"max_blood": float(human.get("max_blood", 150.0)),
			"bleed_rate": float(human.get("bleed_rate", 1.0)),
			"source": "race_stats.json:" + HUMAN_RACE_ID,
		},
		"silhouette": String(raw.get("silhouette", "")),
		"symbol": String(raw.get("symbol", "")),
		"relations": (raw.get("relations", {}) as Dictionary).duplicate(true) \
				if raw.get("relations") is Dictionary else {},
		"measured_faction": measured,
		"human": true,
	}


static func _string_list(value) -> Array:
	var out: Array = []
	if value is Array:
		for item in value:
			out.append(String(item))
	return out


## Clase medida (`weapons.json.category`) mas cercana a una etiqueta del tema.
## PROVISIONAL: es una heuristica por nombre, no una equivalencia medida. ""
## para lo que no es un arma cuerpo a cuerpo (fusil, honda, dardo, molotov).
static func weapon_class(label: String) -> String:
	var l := label.to_lower()
	if l.contains("machete"):
		return "hackers"
	if l.contains("sable") or l.contains("cuchilla"):
		return "sabre"
	if l.contains("lanza") or l.contains("arpon") or l.contains("chuzo") \
			or l.contains("rejon"):
		return "polearm"
	if l.contains("martillo") or l.contains("cadena") or l.contains("barra") \
			or l.contains("baston") or l.contains("cayado") or l.contains("pala") \
			or l.contains("candado") or l.contains("tubo") or l.contains("azadon") \
			or l.contains("macana") or l.contains("garrote") or l.contains("llave"):
		return "blunt"
	return ""


## Slot real (`armors.json.slot`) mas cercano a una etiqueta de armadura del
## tema. PROVISIONAL, por nombre; "" si no se puede deducir.
static func armor_slot(label: String) -> String:
	var l := label.to_lower()
	if l.contains("guante") or l.contains("bolsa") or l.contains("alforja") \
			or l.contains("cinta") or l.contains("parche"):
		return "shirt"
	if l.contains("bota"):
		return "feet"
	if l.contains("canillera") or l.contains("polaina"):
		return "legs"
	if l.contains("capirote") or l.contains("careta") or l.contains("casco") \
			or l.contains("gafas") or l.contains("sombrero") or l.contains("jipa") \
			or l.contains("capucha"):
		return "head"
	if l.contains("tunica") or l.contains("peto") or l.contains("coraza") \
			or l.contains("mandil") or l.contains("chaleco") or l.contains("manto") \
			or l.contains("ruana") or l.contains("chaqueta") or l.contains("delantal") \
			or l.contains("camisa") or l.contains("hombrera") or l.contains("tela"):
		return "body"
	return ""


static func doctrine(faction_id: String) -> Dictionary:
	var prof := _profile_read(faction_id)
	var out = prof.get("doctrine", {})
	return (out as Dictionary).duplicate(true) if out is Dictionary else {}


static func tactics(faction_id: String) -> Dictionary:
	var prof := _profile_read(faction_id)
	var out = prof.get("tactics", {})
	return (out as Dictionary).duplicate(true) if out is Dictionary else {}


static func multipliers(faction_id: String) -> Dictionary:
	var prof := _profile_read(faction_id)
	var out = prof.get("multipliers", {})
	return (out as Dictionary).duplicate(true) if out is Dictionary else {}


static func skill_preset(faction_id: String) -> String:
	return String(_profile_read(faction_id).get("skill_preset", ""))


## Multiplicador que toca a una skill (1.0 si ninguna doctrina la mueve).
static func stat_multiplier(faction_id: String, skill_id: String) -> float:
	var prof := _profile_read(faction_id)
	if prof.is_empty():
		return 1.0
	var mults = prof.get("multipliers", {})
	if not (mults is Dictionary):
		return 1.0
	for group in MULTIPLIER_GROUPS:
		if (MULTIPLIER_GROUPS[group] as Array).has(skill_id):
			return float((mults as Dictionary).get(String(group), 1.0))
	return 1.0


# --- Slots de ataque ---------------------------------------------------------

## Slots que aporta la faccion sobre la base medida. Un humano con faccion NO
## mira su raza: la doctrina de grupo manda.
static func attack_slots(faction_id: String,
		base_slots := BASE_ATTACK_SLOTS) -> int:
	return int(attack_slots_breakdown(faction_id, base_slots)["slots"])


static func attack_slots_breakdown(faction_id: String,
		base_slots := BASE_ATTACK_SLOTS) -> Dictionary:
	var tac := tactics(faction_id)
	if tac.is_empty():
		var raw := int(base_slots)
		return {
			"slots": clampi(raw, 1, ATTACK_SLOTS_CAP),
			"base": int(base_slots),
			"extra": 0,
			"raw": raw,
			"cap": ATTACK_SLOTS_CAP,
			"capped": raw != clampi(raw, 1, ATTACK_SLOTS_CAP),
			"group": "",
			"faction": faction_id,
			"known": false,
			"source": "sin_faccion",
		}
	var extra := int(tac.get("extra_slots", 0))
	var raw_slots := int(base_slots) + extra
	var slots := clampi(raw_slots, 1, ATTACK_SLOTS_CAP)
	return {
		"slots": slots,
		"base": int(base_slots),
		"extra": extra,
		"raw": raw_slots,
		"cap": ATTACK_SLOTS_CAP,
		"capped": raw_slots != slots,
		"group": String(tac.get("group", "")),
		"faction": faction_id,
		"known": true,
		"source": "faction_profile",
	}


# --- Puente a los datos medidos ---------------------------------------------

## Faccion medida homonima (para pedir su escuadra a `ai_director.gd`). Devuelve
## `{}` si la faccion propia no declara puente.
static func measured_faction(faction_id: String) -> Dictionary:
	var entry = MEASURED_FACTION.get(faction_id, null)
	if not (entry is Dictionary):
		return {}
	var mapped: Dictionary = entry
	return {
		"id": String(mapped.get("id", "")),
		"exact": bool(mapped.get("exact", false)),
		"note": String(MEASURED_FACTION_NOTE.get(faction_id, "")),
		"source": "docs/m3-colombia.md §4.8",
	}


## Raza de un animal o una maquina (`race_stats.json`). Los humanos NO la usan:
## devuelve `{}` para "human" para que nadie vuelva a diferenciar por biologia.
static func creature_race(race_id: String) -> Dictionary:
	if race_id == "" or race_id == HUMAN_RACE_ID:
		return {}
	var races: Dictionary = data()["races"]
	var row = races.get(race_id, null)
	return (row as Dictionary).duplicate(true) if row is Dictionary else {}


static func has_creature_race(race_id: String) -> bool:
	return not creature_race(race_id).is_empty()


## Ids de animales y maquinas (54 razas medidas, sin el humano).
static func creature_race_ids() -> Array:
	var races: Dictionary = data()["races"]
	var ids: Array = []
	for id in races:
		if String(id) != HUMAN_RACE_ID:
			ids.append(String(id))
	ids.sort()
	return ids


## Sangre base de la especie humana (medida en `RACE`): 150 y sangrado x1.0.
static func human_baseline() -> Dictionary:
	var d := data()
	var human: Dictionary = d["human"] if d["human"] is Dictionary else {}
	return {
		"race_id": HUMAN_RACE_ID,
		"max_blood": float(human.get("max_blood", 150.0)),
		"bleed_rate": float(human.get("bleed_rate", 1.0)),
		"source": "race_stats.json:" + HUMAN_RACE_ID,
	}


## Atajos sin asignar memoria (se llaman por golpe y por frame).
static func human_max_blood() -> float:
	var d := data()
	var human: Dictionary = d["human"] if d["human"] is Dictionary else {}
	return maxf(1.0, float(human.get("max_blood", 150.0)))


static func human_bleed_rate() -> float:
	var d := data()
	var human: Dictionary = d["human"] if d["human"] is Dictionary else {}
	return maxf(0.0, float(human.get("bleed_rate", 1.0)))


## Ids de plantillas `STATS` validas (para comprobar `skill_preset`).
static func preset_ids() -> Array:
	var presets: Dictionary = data()["presets"]
	var ids: Array = presets.keys()
	ids.sort()
	return ids


static func has_preset(preset_id: String) -> bool:
	var presets: Dictionary = data()["presets"]
	return presets.has(preset_id)


## Valores de una plantilla `STATS` ({} si no existe).
static func preset_values(preset_id: String) -> Dictionary:
	var presets: Dictionary = data()["presets"]
	var row = presets.get(preset_id, null)
	if not (row is Dictionary):
		return {}
	var values = (row as Dictionary).get("values", {})
	return (values as Dictionary).duplicate(true) if values is Dictionary else {}
