class_name Prosthetics
extends RefCounted
## Protesis de miembro (carril BP): catalogo por PARTE del cuerpo y sus efectos
## en el combate. Datos: `game/data/prosthetics.json`, validados por
## `scripts/validate_prosthetics.py`.
##
## QUE ESTA MEDIDO
## ---------------
## - Las 4 partes amputables (`left_arm`, `right_arm`, `left_leg`, `right_leg`)
##   salen de `type_16` (`body_parts.json`): las unicas con `severance = true`
##   y que no son mortales. Solo esas admiten protesis.
## - El ancla de precio es un item REAL de `economy.json`
##   (`skeleton_repair_kit`, categoria robotics, `base_value` 500) y el rango de
##   precios del catalogo (1..120000) tambien sale de ahi.
##
## QUE ES SUPUESTO (y por que)
## ---------------------------
## El volcado **no trae protesis**: `economy.json` solo tiene dos items
## `robotics` (kits de reparacion de esqueletos) y ningun miembro. Por eso:
##   - `hp_bonus`, `strength_factor`, `move_factor`, `skill_penalty`,
##     `weight_kg` y `price_mult` son DISENO;
##   - que una protesis destruida se pierda (el miembro vuelve a estar amputado)
##     es comportamiento DOCUMENTADO de Kenshi, no medido en el volcado;
##   - `requires_skill` usa `engineer` (Engineering de `skills.json`) y sus
##     niveles son diseno.
## Ver `docs/m1-protesis.md` §2.
##
## CONVENCIONES
## ------------
##   hp_bonus        fraccion de la capacidad BASE de la parte que anade la
##                   protesis (0.5 = +50 %). La capacidad con protesis es
##                   `part_max x (1 + hp_bonus)`.
##   strength_factor multiplica la fuerza EFECTIVA (solo brazos).
##   move_factor     multiplica la velocidad EFECTIVA (solo piernas).
##   skill_penalty   fraccion que se RESTA a las skills fisicas
##                   (`PHYSICAL_SKILLS`). Chatarra 0.15 = -15 %.
##   Varias protesis MULTIPLICAN sus factores y penalizaciones (SUPUESTO).
##
## Este modulo es de DATOS: no conoce al luchador. El estado (que protesis lleva
## cada parte y cuanto dano aguanta) vive en `fighter.gd`.

const DATA_PATH := "res://data/prosthetics.json"

## Partes que admiten protesis (las 4 amputables de `type_16`).
const PARTS := ["left_arm", "right_arm", "left_leg", "right_leg"]
## Tiers del catalogo, de peor a mejor.
const TIERS := ["scrap", "industrial", "military"]

## Skills fisicas que sufren `skill_penalty`: SUPUESTO. Fuerza va aparte
## (`strength_factor`), toughness/medic/ingenieria no se tocan (una protesis no
## hace al cuerpo mas blando ni al portador mejor medico).
const PHYSICAL_SKILLS := [
	"attack", "dexterity", "athletics", "dodge", "defence",
	"katana", "sabres", "blunt", "hackers", "heavy_weapons", "poles", "unarmed",
]

static var _cache := {}


static func load_json(path := DATA_PATH) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Prosthetics: no se pudo abrir " + path)
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed == null:
		push_error("Prosthetics: JSON invalido en " + path)
	return parsed


## Catalogo indexado una vez por proceso:
##   {meta, parts, tiers, entries: {id -> registro}, list: [registros]}
static func data() -> Dictionary:
	if _cache.is_empty():
		var raw = load_json()
		var by_id := {}
		var list: Array = []
		var meta := {}
		var parts := PARTS
		var tiers: Array = []
		if raw is Dictionary:
			meta = raw.get("meta", {})
			var raw_parts = raw.get("parts", PARTS)
			if raw_parts is Array:
				parts = raw_parts
			var raw_tiers = raw.get("tiers", [])
			if raw_tiers is Array:
				tiers = raw_tiers
			for e in raw.get("entries", []):
				if e is Dictionary and String(e.get("id", "")) != "":
					by_id[String(e["id"])] = e
					list.append(e)
		_cache = {
			"meta": meta if meta is Dictionary else {},
			"parts": parts,
			"tiers": tiers,
			"entries": by_id,
			"list": list,
		}
		if by_id.is_empty():
			push_error("Prosthetics: catalogo vacio o ilegible en " + DATA_PATH)
	return _cache


## Solo para tests: vuelve a leer el JSON.
static func reload() -> void:
	_cache = {}


static func meta() -> Dictionary:
	return data()["meta"]


## Id de la skill que pide `requires_skill` ("" si el JSON no la declara).
static func skill_id() -> String:
	return String(meta().get("skill_id", ""))


static func parts() -> Array:
	return (data()["parts"] as Array).duplicate()


static func tiers() -> Array:
	return (data()["tiers"] as Array).duplicate(true)


static func tier_rank(tier_id: String) -> int:
	for t in data()["tiers"]:
		if t is Dictionary and String(t.get("id", "")) == tier_id:
			return int(t.get("rank", 0))
	return 0


static func tier_name(tier_id: String) -> String:
	for t in data()["tiers"]:
		if t is Dictionary and String(t.get("id", "")) == tier_id:
			return String(t.get("name", tier_id))
	return tier_id


static func is_part(part: String) -> bool:
	return parts().has(part)


static func has(id: String) -> bool:
	return (data()["entries"] as Dictionary).has(id)


## Registro del catalogo o `{}` (sin aviso: el inventario pregunta por ids que
## no son protesis sin ensuciar la salida).
static func by_id(id: String) -> Dictionary:
	var rec = (data()["entries"] as Dictionary).get(id, {})
	return rec if rec is Dictionary else {}


## Ids ordenados por parte y luego por tier (determinista para HUD y tests).
static func entry_ids() -> Array:
	var out: Array = []
	for part in parts():
		for e in for_part(String(part)):
			out.append(String(e.get("id", "")))
	for id in (data()["entries"] as Dictionary).keys():
		if not out.has(String(id)):
			out.append(String(id))
	return out


## Registros del catalogo para una parte, ordenados por rango de tier.
static func for_part(part: String) -> Array:
	var out: Array = []
	for id in (data()["entries"] as Dictionary):
		var rec: Dictionary = (data()["entries"] as Dictionary)[id]
		if String(rec.get("part", "")) == part:
			out.append(rec)
	out.sort_custom(func(a, b):
		return tier_rank(String(a.get("tier", ""))) < tier_rank(String(b.get("tier", ""))))
	return out


static func part_of(id: String) -> String:
	return String(by_id(id).get("part", ""))


static func tier_of(id: String) -> String:
	return String(by_id(id).get("tier", ""))


static func label(id: String) -> String:
	var rec := by_id(id)
	return String(rec.get("name", id)) if not rec.is_empty() else id


static func hp_bonus(id: String) -> float:
	return maxf(0.0, float(by_id(id).get("hp_bonus", 0.0)))


## Multiplicador de la capacidad de la parte: 1 + hp_bonus.
static func capacity_multiplier(id: String) -> float:
	return 1.0 + hp_bonus(id)


static func strength_factor(id: String) -> float:
	return maxf(0.0, float(by_id(id).get("strength_factor", 1.0)))


static func move_factor(id: String) -> float:
	return maxf(0.0, float(by_id(id).get("move_factor", 1.0)))


static func skill_penalty(id: String) -> float:
	return clampf(float(by_id(id).get("skill_penalty", 0.0)), 0.0, 1.0)


static func requires_skill_level(id: String) -> int:
	var req = by_id(id).get("requires_skill", {})
	if req is Dictionary:
		return int((req as Dictionary).get("level", 0))
	return 0


static func requires_skill_id(id: String) -> String:
	var req = by_id(id).get("requires_skill", {})
	if req is Dictionary:
		return String((req as Dictionary).get("id", ""))
	return ""


static func price_of(id: String) -> int:
	return int(by_id(id).get("price", 0))


static func weight_of(id: String) -> float:
	return maxf(0.0, float(by_id(id).get("weight_kg", 0.0)))


## Producto de `key` sobre las protesis instaladas (`ids` es un Array de ids).
## Sin protesis (o con ids desconocidos) da 1.0.
static func factor(ids: Array, key: String) -> float:
	var out := 1.0
	for id in ids:
		var rec := by_id(String(id))
		if rec.is_empty():
			continue
		out *= maxf(0.0, float(rec.get(key, 1.0)))
	return out


## Producto de `(1 - skill_penalty)` de todas las protesis.
static func penalty_factor(ids: Array) -> float:
	var out := 1.0
	for id in ids:
		if by_id(String(id)).is_empty():
			continue
		out *= 1.0 - skill_penalty(String(id))
	return clampf(out, 0.0, 1.0)


## Factor de una skill concreta: solo las fisicas (`PHYSICAL_SKILLS`) pagan la
## penalizacion; el resto queda a 1.0.
static func skill_factor_for(skill: String, ids: Array) -> float:
	if not PHYSICAL_SKILLS.has(skill):
		return 1.0
	return penalty_factor(ids)


static func strength_multiplier(ids: Array) -> float:
	return factor(ids, "strength_factor")


static func move_multiplier(ids: Array) -> float:
	return factor(ids, "move_factor")


## Texto corto para HUD/tests: "brD scrap_right_arm" ("-" si no hay ninguna).
## `short` es el mapa parte -> abreviatura del HUD (`Fighter.PART_SHORT`).
static func text(by_part: Dictionary, short := {}) -> String:
	if by_part.is_empty():
		return "-"
	var bits: Array = []
	for part in parts():
		if not by_part.has(part):
			continue
		var id := String(by_part[part])
		bits.append("%s %s" % [String(short.get(part, part)), id])
	return " · ".join(bits) if not bits.is_empty() else "-"
