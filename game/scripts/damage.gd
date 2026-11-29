class_name Damage
extends RefCounted
## Modelo de dano M1 v2: estructura CONFIRMADA en Ghidra y entradas ASUMIDAS
## marcadas como tales. Fuente: `docs/m1-formula-ghidra.md` (carril F).
##
## QUE ESTA CONFIRMADO (docs/m1-formula-ghidra.md §3–§6)
## -----------------------------------------------------
## - `damage multiplier` (0.75) se aplica **al cargar** las constantes: los topes
##   efectivos son cut/blunt 15 y 75, y el multiplicador global de perforante
##   0.75. No hay factor 0.75 sobre el dano final.
## - Corte (usa skill de arma):
##       t = clamp((weapon_base + skill*cutMult*mulChar*typeMult) / 200, 0, 1)
##       cut = lerp(min_cut, cut99, t)
##   y `min_cut` cae a 0.4x si la fuerza no llega al requisito (2 x peso_kg).
## - Contundente (usa FUERZA, no skill):
##       t = clamp((0.5*weapon_base + 1.5*fuerza*pesoMult) * mulChar / 200, 0, 1)
##       blunt = lerp(min_blunt, blunt99, t)
## - Perforante (reutiliza la base de corte, sin curva 1/99 propia):
##       pierce = pierceGlobal*(weapon_base + skill*cutMult*mulChar)*pierceMult
##                + pierceMult*10
## - Golpe desnudo: reparte un bruto entre corte y contundente:
##       r = lerp(skill01, 0.25, 1.0)
##       bruto = max(1, r*(0.9 + fuerza*pesoMult + 10))
##       mix = lerp(r, 1.0, 0.4) -> blunt = mix*bruto, cut = (1-mix)*bruto
##   Con la convencion de lerp de F (§2) y los argumentos tal cual, r queda en
##   0.25 y mix en 0.55: la skill solo entraria por el termino `k` de §4.5, que
##   aqui se asume 1. Esta en PENDING hasta que F confirme el orden de argumentos.
## - Armadura: `clamp(0, 0.9)` corte y `clamp(0, 0.8)` contundente/perforante,
##   **sin negativos**; el perforante **multiplica** (`base*pierce_def_mult`),
##   no resta. Los +-0.5 de `damage resistance min/max` son dureza/toughness del
##   personaje, no armadura (por eso siguen en constants.json, sin usar aqui).
## - Bloqueo: base 70 con +1.2 / -1.5 **por nivel** (el loader ya divide 12/15
##   entre 10).
##
## QUE SIGUE ABIERTO (`PENDING`, se devuelve en cada golpe)
## --------------------------------------------------------
## - Tabla clase x material de resistencia de armadura (mapas en runtime).
## - `weapon_base` (+0x18), `mulChar` (+0x34) y `type_mult` (+0x19C): asumidos.
## - Escala de `reach` y recorte final de bloqueo (+ multiplicador por arma).
##
## Regla: ningun numero de aqui es de balance. Sale de `type_27` o del binario;
## lo que no se midio esta en `MODEL_INPUTS` con estado "asumido".

const CONSTANTS_PATH := "res://data/constants.json"
const WEAPONS_PATH := "res://data/weapons.json"
const ARMORS_PATH := "res://data/armors.json"

## Estado del modelo: la estructura esta confirmada en Ghidra; la tabla de
## armadura y las entradas de `MODEL_INPUTS`, no.
const MODEL_STATUS := "confirmado_parcial"

## Lo que falta por medir. Viaja en cada `hit()` para que no se pierda de vista.
const PENDING := [
	"tabla clase x material de resistencia de armadura (mapas 0x142134DA0/0x142134D60/0x142134CE0)",
	"weapon_base (CharStats +0x18) y mulChar (+0x34): asumidos 0.0 y 1.0",
	"type_mult (CharStats +0x19C): asumido 1.0",
	"escala de reach (long.length guardado crudo en +0x200)",
	"recorte final de bloqueo y multiplicador de bloqueo por arma (+0x70)",
	"donde aplica el motor `unarmed damage mult` (1.5): la rama desnuda de la formula no lo incluye",
	"orden de los argumentos del lerp desnudo (§4.5): tal cual, r=0.25 y mix=0.55 constantes",
]

## Entradas de la formula que NO se leyeron del binario (§4 de la ficha).
## Las tres numericas son las unicas incognitas de la parte del atacante; si
## cambian, el test de invariantes sigue valiendo (solo se mueven los valores).
const MODEL_INPUTS := {
	"status": "asumido",
	"source": "docs/m1-formula-ghidra.md §4 (entradas no medidas)",
	"weapon_base": 0.0,
	"mul_char": 1.0,
	"type_mult": 1.0,
	"min_cut": "damage.cut_damage_1 (efectivo 15; x0.4 sin fuerza)",
	"min_blunt": "damage.blunt_damage_1 (efectivo 15)",
	"weight_mult": "weapon.weight_kg",
}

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

# Literales del binario (docs/m1-formula-ghidra.md §4 y §9).
const CUT_DIVISOR := 200.0       # normalizacion de la curva de corte
const BLUNT_BASE_WEIGHT := 0.5   # peso de weapon_base en contundente
const BLUNT_STRENGTH_WEIGHT := 1.5  # peso de fuerza*peso (3x la base)
const MIN_CUT_FACTOR := 0.4      # suelo de corte sin fuerza suficiente
const PIERCE_FLOOR := 10.0       # +pierceMult*10 de la formula de perforante
const UNARMED_R_FLOOR := 0.25    # r = lerp(skill01, 0.25, 1.0)
const UNARMED_MIX := 0.4         # mix = lerp(r, 1.0, 0.4)
const UNARMED_CUT_BASE := 0.9    # 0.9*k*mulChar*K de la rama desnuda (K=1)
const UNARMED_FLAT := 10.0       # suelo fijo de la rama desnuda
const UNARMED_MIN_RAW := 1.0     # bruto minimo 1.0
const STRENGTH_PER_KG := 2.0     # fuerza requerida = 2 x peso (docs/m1-equipo.md §7)

# Fallbacks: solo se usan si constants.json viene viejo (los valores reales
# estan exportados y medidos).
const DEFAULT_CUT_1 := 15.0
const DEFAULT_CUT_99 := 75.0
const DEFAULT_BLUNT_1 := 15.0
const DEFAULT_BLUNT_99 := 75.0
const DEFAULT_PIERCE_GLOBAL := 0.75
const DEFAULT_ARMOUR_CAP_CUT := 0.9
const DEFAULT_ARMOUR_CAP_BLUNT_PIERCE := 0.8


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


# --- Constantes efectivas -------------------------------------------------

static func damage_group(consts: Dictionary) -> Dictionary:
	var d = consts.get("damage", {})
	return d if d is Dictionary else {}


static func cut_ceiling(consts: Dictionary) -> float:
	return float(damage_group(consts).get("cut_damage_99", DEFAULT_CUT_99))


static func cut_floor_base(consts: Dictionary) -> float:
	return float(damage_group(consts).get("cut_damage_1", DEFAULT_CUT_1))


static func blunt_ceiling(consts: Dictionary) -> float:
	return float(damage_group(consts).get("blunt_damage_99", DEFAULT_BLUNT_99))


static func blunt_floor(consts: Dictionary) -> float:
	return float(damage_group(consts).get("blunt_damage_1", DEFAULT_BLUNT_1))


static func pierce_global(consts: Dictionary) -> float:
	return float(damage_group(consts).get("pierce_multiplier", DEFAULT_PIERCE_GLOBAL))


# --- Entradas del arma ----------------------------------------------------

## Sin arma o con la "categoria" puños: el binario usa la rama desnuda cuando
## el portador esta en estado de puños (+0x1F0 == 5).
static func is_unarmed(weapon: Dictionary) -> bool:
	return weapon.is_empty() or String(weapon.get("category", "")) == "unarmed"


static func weapon_weight(weapon: Dictionary) -> float:
	return maxf(0.0, float(weapon.get("weight_kg", 0.0)))


## Fuerza que pide el arma: la regla medida es 2 x peso_kg. Si el JSON trae
## `strength_required` (hoy derivado con la misma regla) se usa tal cual.
static func strength_required(weapon: Dictionary) -> float:
	if weapon.has("strength_required"):
		return float(weapon.get("strength_required"))
	return STRENGTH_PER_KG * weapon_weight(weapon)


## §4.4: si la fuerza disponible no llega, el SUELO de corte cae a 0.4x.
static func strength_ok(weapon: Dictionary, strength: float) -> bool:
	return strength >= strength_required(weapon)


static func min_cut(weapon: Dictionary, strength: float, consts: Dictionary) -> float:
	var base := cut_floor_base(consts)
	if strength_ok(weapon, strength):
		return base
	return base * MIN_CUT_FACTOR


# --- Dano del atacante (§4) -----------------------------------------------

## Corte: usa la SKILL de arma. `t = (weapon_base + skill*cutMult*mulChar*k)/200`.
static func cut_damage(weapon: Dictionary, skill: float, consts: Dictionary,
		strength := 50.0) -> float:
	var dmg: Dictionary = weapon.get("damage", {})
	var cut_mult := float(dmg.get("cut", 0.0))
	var base := float(MODEL_INPUTS["weapon_base"])
	var mul := float(MODEL_INPUTS["mul_char"]) * float(MODEL_INPUTS["type_mult"])
	var t := clampf((base + clampf(skill, 0.0, 100.0) * cut_mult * mul)
			/ CUT_DIVISOR, 0.0, 1.0)
	return lerpf(min_cut(weapon, strength, consts), cut_ceiling(consts), t)


## Contundente: usa FUERZA x peso, no la skill del arma.
## Suposicion documentada: `damage.blunt` solo decide si el arma hace
## contundente (0 -> nada). Su magnitud entraria en `weapon_base`/`min_blunt`,
## que no se midieron; el peso si entra (pesoMult). Ver docs/m1-dano.md.
static func blunt_damage(weapon: Dictionary, consts: Dictionary,
		strength := 50.0) -> float:
	var dmg: Dictionary = weapon.get("damage", {})
	if float(dmg.get("blunt", 0.0)) <= 0.0:
		return 0.0
	var base := BLUNT_BASE_WEIGHT * float(MODEL_INPUTS["weapon_base"])
	var weight := strength * weapon_weight(weapon)
	var t := clampf((base + BLUNT_STRENGTH_WEIGHT * weight)
			* float(MODEL_INPUTS["mul_char"]) / CUT_DIVISOR, 0.0, 1.0)
	return lerpf(blunt_floor(consts), blunt_ceiling(consts), t)


## Perforante: `pierceGlobal*base_corte*pierceMult + pierceMult*10`. Sin curva
## 1/99 propia: si el arma no perfora (`damage.pierce == 0`) no hace nada.
static func pierce_damage(weapon: Dictionary, skill: float,
		consts: Dictionary) -> float:
	var dmg: Dictionary = weapon.get("damage", {})
	var pierce_mult := float(dmg.get("pierce", 0.0))
	if pierce_mult <= 0.0:
		return 0.0
	var base := float(MODEL_INPUTS["weapon_base"])
	var skill_part := clampf(skill, 0.0, 100.0) * float(dmg.get("cut", 0.0))
	base += skill_part * float(MODEL_INPUTS["mul_char"])
	return pierce_global(consts) * base * pierce_mult + pierce_mult * PIERCE_FLOOR


## Rama sin arma (§4.5): reparte el bruto entre contundente y corte.
static func unarmed_damage(skill: float, strength := 50.0,
		weapon := {}) -> Dictionary:
	var weight := weapon_weight(weapon)
	var skill01 := clampf(skill, 0.0, 100.0) / 100.0
	var r := lerpf(skill01, UNARMED_R_FLOOR, 1.0)
	var bruto := maxf(UNARMED_MIN_RAW,
			r * (UNARMED_CUT_BASE + strength * weight + UNARMED_FLAT))
	var mix := lerpf(r, 1.0, UNARMED_MIX)
	return {
		"cut": (1.0 - mix) * bruto,
		"blunt": mix * bruto,
		"pierce": 0.0,
	}


## Dano bruto por tipo. `weapon` = {} o categoria "unarmed" -> golpe desnudo.
static func weapon_damage(weapon: Dictionary, skill: float, consts: Dictionary,
		strength := 50.0) -> Dictionary:
	if is_unarmed(weapon):
		return unarmed_damage(skill, strength, weapon)
	return {
		"cut": cut_damage(weapon, skill, consts, strength),
		"blunt": blunt_damage(weapon, consts, strength),
		"pierce": pierce_damage(weapon, skill, consts),
	}


# --- Armadura (§5) --------------------------------------------------------

static func part_group(part: String) -> String:
	return String(PART_GROUPS.get(part, part))


## Tope de resistencia de la armadura: 0.9 corte, 0.8 contundente/perforante.
static func armour_cap(kind: String, consts: Dictionary) -> float:
	var d := damage_group(consts)
	if kind == "cut":
		return float(d.get("armour_cap_cut", DEFAULT_ARMOUR_CAP_CUT))
	return float(d.get("armour_cap_blunt_pierce", DEFAULT_ARMOUR_CAP_BLUNT_PIERCE))


static func covered(armor: Dictionary, part: String) -> bool:
	if armor.is_empty():
		return false
	var groups: Dictionary = armor.get("coverage_groups", {})
	return float(groups.get(part_group(part), 0.0)) > 0.0


## Resistencia pura (sin mirar cobertura), con las piezas que usa el loader:
##   corte       = clamp(cut_bonus  + class_cut  * base_material, 0, 0.9)
##   contundente = clamp(blunt_bonus + class_blunt * base_material, 0, 0.8)
##   perforante  = clamp(pierce_def_mult * base_material, 0, 0.8)   [MULTIPLICA]
static func armour_resistance_parts(kind: String, material_base: float,
		class_cut: float, class_blunt: float, cut_bonus: float,
		blunt_bonus: float, pierce_def_mult: float,
		consts: Dictionary) -> float:
	var raw := 0.0
	match kind:
		"cut":
			raw = cut_bonus + class_cut * material_base
		"blunt":
			raw = blunt_bonus + class_blunt * material_base
		"pierce":
			raw = pierce_def_mult * material_base
		_:
			return 0.0
	return clampf(raw, 0.0, armour_cap(kind, consts))


## TODO(ghidra): tabla material -> resistencia base (mapas 0x142134DA0 /
## 0x142134D60, dos tablas interpoladas). Sin extraer: 0.0, no inventar.
static func material_base_resistance(_material_type: String) -> float:
	return 0.0


## TODO(ghidra): factor de clase para corte (mapa 0x142134CE0, entrada +8).
## Neutro 1.0 hasta tener la tabla.
static func class_factor_cut(_armour_class: String) -> float:
	return 1.0


## TODO(ghidra): factor de clase para contundente (misma entrada, +0xC).
static func class_factor_blunt(_armour_class: String) -> float:
	return 1.0


## Parte de la resistencia que aportan clase x material. Hoy 0.0 (tabla pendiente).
static func class_material_resistance(armour_class: String,
		material_type: String, kind: String) -> float:
	var base := material_base_resistance(material_type)
	match kind:
		"cut":
			return class_factor_cut(armour_class) * base
		"blunt":
			return class_factor_blunt(armour_class) * base
		"pierce":
			return base
	return 0.0


## Resistencia 0..(tope) de una armadura en una parte. Sin cobertura -> 0.
static func armor_resistance(armor: Dictionary, part: String,
		kind: String, consts: Dictionary) -> float:
	if not covered(armor, part):
		return 0.0
	var cls := String(armor.get("armour_class", ""))
	return armour_resistance_parts(kind,
			material_base_resistance(String(armor.get("material_type", ""))),
			class_factor_cut(cls),
			class_factor_blunt(cls),
			float(armor.get("cut_def_bonus", 0.0)),
			float(armor.get("blunt_def_bonus", 0.0)),
			float(armor.get("pierce_def_mult", 1.0)),
			consts)


## Fraccion del corte final que pasa a aturdimiento en esa parte (0..1).
static func cut_into_stun(armor: Dictionary, part: String) -> float:
	if not covered(armor, part):
		return 0.0
	return clampf(float(armor.get("cut_into_stun", 0.0)), 0.0, 1.0)


# --- Golpe ----------------------------------------------------------------

## Un golpe: dano final por tipo, total, resistencia aplicada, aturdimiento y
## estado del modelo. `armor` es la armadura que cubre la parte (o {} si no
## lleva); `part` = "chest", "left_arm", ...
static func hit(weapon: Dictionary, armor: Dictionary, part: String,
		skill: float, consts: Dictionary, strength := 50.0) -> Dictionary:
	var raw := weapon_damage(weapon, skill, consts, strength)
	var out := {"cut": 0.0, "blunt": 0.0, "pierce": 0.0, "stun": 0.0,
			"total": 0.0, "raw": raw, "resistance": {}, "part": part,
			"model_status": MODEL_STATUS, "pending": PENDING.duplicate()}
	for kind in KINDS:
		var resist := armor_resistance(armor, part, kind, consts)
		var final: float = maxf(0.0, float(raw[kind]) * (1.0 - resist))
		out[kind] = final
		out["resistance"][kind] = resist
		out["total"] = float(out["total"]) + final
	out["stun"] = float(out["cut"]) * cut_into_stun(armor, part)
	return out


## Probabilidad de bloqueo. La forma es la del motor: base 70 y +1.2 / -1.5
## POR NIVEL de diferencia (los 12/15 del FCS ya vienen divididos por 10 al
## cargar). Falta el multiplicador por arma (+0x70) y el recorte final, que el
## binario hace en canBlock/checkForNeedBlock (no medido).
static func block_chance(attacker_skill: float, defender_skill: float,
		consts: Dictionary) -> float:
	var b: Dictionary = consts.get("block", {})
	var diff := defender_skill - attacker_skill
	var per := 0.0
	if diff >= 0.0:
		per = float(b.get("block_per_level_up",
				float(b.get("block_per_10_up", 0.0)) / 10.0))
	else:
		per = float(b.get("block_per_level_down",
				float(b.get("block_per_10_down", 0.0)) / 10.0))
	return clampf(float(b.get("base_block_chance", 0.0)) + diff * per, 0.0, 100.0)
