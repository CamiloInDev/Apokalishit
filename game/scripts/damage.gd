class_name Damage
extends RefCounted
## Modelo de dano M1: ESQUELETO con constantes MEDIDAS y formula HIPOTESIS.
##
## POR QUE ESTA MARCADO COMO HIPOTESIS
## ----------------------------------
## Las constantes salen del registro GLOBAL CONSTANTS (`type_27`, exportado por
## `scripts/export_constants_json.py` a `game/data/constants.json`) y el equipo
## de `weapons.json`/`armors.json`. Pero la forma de combinarlas (curva de skill,
## tabla clase x material, escala de reach) NO esta en ningun CSV: vive en el
## binario y la esta buscando el carril F de Ghidra (docs/m1-formula-ghidra.md).
##
## Mientras no se confirme, cada funcion que depende de una suposicion lo dice y
## el test solo comprueba INVARIANTES (monotonia, topes, cero sin arma), nunca
## numeros de balance. Cuando Ghidra confirme, se cambia `_skill_base`,
## `class_material_resistance` y `block_chance`, y los tests de invariantes
## siguen valiendo.
##
## Lo medido (no es hipotesis):
##   - cut/blunt damage a skill 1 y 99: 20 y 100
##   - damage multiplier global: 0.75
##   - resistencia: se recorta a [-0.5, 0.5]
##   - pierce: multiplicador global 1.0
##   - sin arma: multiplicador 1.5
##   - bloqueo: base 70, +12 / -15 por 10 niveles
##
## Lo hipotetico (a confirmar con Ghidra):
##   - interpolacion lineal de skill 1..99 (no se sabe si es curva)
##   - el multiplicador global se aplica al dano bruto
##   - pierce usa la base de corte (no tiene constantes 1/99 propias)
##   - la resistencia de armadura es bonus + tabla(clase, material) recortada
##   - block_chance = base + (def - atk) / 10 * (12 o 15)

const CONSTANTS_PATH := "res://data/constants.json"
const WEAPONS_PATH := "res://data/weapons.json"
const ARMORS_PATH := "res://data/armors.json"

const MODEL_STATUS := "hipotesis"

const KINDS := ["cut", "blunt", "pierce"]

## Parte concreta -> grupo de cobertura de `armors.json`.
const PART_GROUPS := {
	"head": "head",
	"chest": "chest",
	"stomach": "stomach",
	"left_arm": "arms",
	"right_arm": "arms",
	"left_leg": "legs",
	"right_leg": "legs",
	"arms": "arms",
	"legs": "legs",
}


static func load_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Damage: no se pudo abrir " + path)
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed == null:
		push_error("Damage: JSON invalido en " + path)
	return parsed


static func load_constants(path: String = CONSTANTS_PATH) -> Dictionary:
	var data = load_json(path)
	return data if data is Dictionary else {}


static func load_weapons(path: String = WEAPONS_PATH) -> Array:
	var data = load_json(path)
	if data is Dictionary:
		var list = data.get("weapons", [])
		return list if list is Array else []
	return []


static func load_armors(path: String = ARMORS_PATH) -> Array:
	var data = load_json(path)
	if data is Dictionary:
		var list = data.get("armors", [])
		return list if list is Array else []
	return []


static func weapon_by_id(weapons: Array, id: String) -> Dictionary:
	for w in weapons:
		if w is Dictionary and String(w.get("id", "")) == id:
			return w
	push_error("Damage: arma no encontrada: " + id)
	return {}


static func armor_by_id(armors: Array, id: String) -> Dictionary:
	for a in armors:
		if a is Dictionary and String(a.get("id", "")) == id:
			return a
	push_error("Damage: armadura no encontrada: " + id)
	return {}


## Posicion de la skill en la recta 1..99 -> 0..1. Fuera de rango se recorta.
static func skill_factor(skill: float) -> float:
	return clampf((skill - 1.0) / 98.0, 0.0, 1.0)


## Dano base por tipo a una skill dada (hipotesis: interpolacion lineal).
static func skill_damage(kind: String, skill: float, consts: Dictionary) -> float:
	var d: Dictionary = consts.get("damage", {})
	var lo := 0.0
	var hi := 0.0
	match kind:
		"cut":
			lo = float(d.get("cut_damage_1", 0.0))
			hi = float(d.get("cut_damage_99", 0.0))
		"blunt":
			lo = float(d.get("blunt_damage_1", 0.0))
			hi = float(d.get("blunt_damage_99", 0.0))
		"pierce":
			# sin constantes 1/99 propias: se usa la base de corte (hipotesis)
			lo = float(d.get("cut_damage_1", 0.0))
			hi = float(d.get("cut_damage_99", 0.0))
		_:
			push_warning("Damage: tipo desconocido " + kind)
			return 0.0
	return lerpf(lo, hi, skill_factor(skill))


## Dano bruto de un arma a una skill. Sin arma ({}) se usa el golpe desnudo:
## solo contundente, con el multiplicador global de 1.5.
static func weapon_damage(weapon: Dictionary, skill: float, consts: Dictionary) -> Dictionary:
	var d: Dictionary = consts.get("damage", {})
	var mult := float(d.get("damage_multiplier", 1.0))
	var unarmed := weapon.is_empty()
	var dmg: Dictionary = weapon.get("damage", {})
	var cut_mult := 0.0 if unarmed else float(dmg.get("cut", 0.0))
	var blunt_mult := 1.0 if unarmed else float(dmg.get("blunt", 0.0))
	var pierce_mult := 0.0 if unarmed else float(dmg.get("pierce", 0.0))
	if unarmed:
		mult *= float(d.get("unarmed_multiplier", 1.0))
		pierce_mult = 0.0
	return {
		"cut": maxf(0.0, skill_damage("cut", skill, consts) * cut_mult * mult),
		"blunt": maxf(0.0, skill_damage("blunt", skill, consts) * blunt_mult * mult),
		"pierce": maxf(0.0, skill_damage("pierce", skill, consts) * pierce_mult
				* float(d.get("pierce_multiplier", 1.0)) * mult),
	}


static func part_group(part: String) -> String:
	return String(PART_GROUPS.get(part, part))


## Resistencia 0..(tope) de una armadura en una parte para un tipo de dano.
## Si la parte no esta cubierta, no hay resistencia. El bonus medido (hoy 0 en
## las 94) se suma a la tabla clase x material, que es hipotesis (0.0).
static func armor_resistance(armor: Dictionary, part: String,
		kind: String, consts: Dictionary) -> float:
	if armor.is_empty():
		return 0.0
	var groups: Dictionary = armor.get("coverage_groups", {})
	var group := part_group(part)
	if float(groups.get(group, 0.0)) <= 0.0:
		return 0.0
	var bonus := 0.0
	match kind:
		"cut":
			bonus = float(armor.get("cut_def_bonus", 0.0))
		"blunt":
			bonus = float(armor.get("blunt_def_bonus", 0.0))
		"pierce":
			bonus = 1.0 - float(armor.get("pierce_def_mult", 1.0))
		_:
			bonus = 0.0
	var table := class_material_resistance(
			String(armor.get("armour_class", "")),
			String(armor.get("material_type", "")),
			kind)
	var d: Dictionary = consts.get("damage", {})
	return clampf(bonus + table,
			float(d.get("resistance_min", -0.5)),
			float(d.get("resistance_max", 0.5)))


## TODO(ghidra): tabla real clase x material x calidad -> resistencia.
## Hasta que el carril F la confirme, 0.0 (no inventar).
static func class_material_resistance(_armour_class: String,
		_material_type: String, _kind: String) -> float:
	return 0.0


## Un golpe: dano final por tipo y total. `armor` es la armadura de la parte
## (o {} si no lleva); `part` = "chest", "left_arm", ...
static func hit(weapon: Dictionary, armor: Dictionary, part: String,
		skill: float, consts: Dictionary) -> Dictionary:
	var raw := weapon_damage(weapon, skill, consts)
	var out := {"cut": 0.0, "blunt": 0.0, "pierce": 0.0, "total": 0.0,
			"resistance": {}, "part": part, "model_status": MODEL_STATUS}
	for kind in KINDS:
		var resist := armor_resistance(armor, part, kind, consts)
		var final: float = maxf(0.0, float(raw[kind]) * (1.0 - resist))
		out[kind] = final
		out["resistance"][kind] = resist
		out["total"] = float(out["total"]) + final
	return out


## Probabilidad de bloqueo (hipotesis). `diff` en niveles de habilidad.
static func block_chance(attacker_skill: float, defender_skill: float,
		consts: Dictionary) -> float:
	var b: Dictionary = consts.get("block", {})
	var diff := (defender_skill - attacker_skill) / 10.0
	var per := float(b.get("block_per_10_up" if diff >= 0.0 else "block_per_10_down", 0.0))
	var base := float(b.get("base_block_chance", 0.0))
	return clampf(base + diff * per, 0.0, 100.0)
