class_name Damage
extends RefCounted
## Modelo de dano M1 v2: estructura CONFIRMADA en Ghidra y entradas ASUMIDAS
## marcadas como tales. Fuentes: `docs/m1-formula-ghidra.md` (carril F) y
## `docs/m1-formula-ghidra-2.md` (segunda pasada: tabla clase x material y
## escala de reach, carril N).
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
## - Tabla de armadura (docs/m1-formula-ghidra-2.md §2):
##       t          = clamp(0.01*level_bonus + calidad, 0, 1)
##       base(m,k)  = lerp(A, B, t)          # A = grado 0, B = grado 100
##       cut        = clamp(cut_bonus   + clase_cut   * base_cut,   0, 0.9)
##       blunt      = clamp(blunt_bonus + clase_blunt * base_blunt, 0, 0.8)
##       pierce     = clamp(pierce_def_mult * base_pierce, 0, 0.8)
##   Las 16 entradas (4 clases x 2 mapas + 4 materiales x 2 grados) son
##   literales del binario, no estimaciones. El perforante se guarda en % y se
##   normaliza a fraccion antes del tope (ver `material_base`).
## - Slot 8 ("shirt"): las tres resistencias se multiplican por 0.8 / 0.8 / 0.5
##   DESPUES del clamp (el loader lo hace al final, §2.7).
## - `reach`: `reach_m = 0.05 * reach` (= factor 0.5 confirmado x 0.1 m/unidad
##   probable, §3). `reach_units = 0.5 * reach` es la comparacion del motor.
## - Bloqueo: base 70 con +1.2 / -1.5 **por nivel** (el loader ya divide 12/15
##   entre 10).
##
## QUE SIGUE ABIERTO (`PENDING`, se devuelve en cada golpe)
## --------------------------------------------------------
## - `weapon_base` (+0x18), `mulChar` (+0x34) y `type_mult` (+0x19C): asumidos.
## - Calidad (`Armour+0x220`): el setter no esta localizado; 1.0 por defecto.
## - Recorte final de bloqueo (+ multiplicador por arma).
##
## Regla: ningun numero de aqui es de balance. Sale de `type_27` o del binario;
## lo que no se midio esta en `MODEL_INPUTS` con estado "asumido".

const CONSTANTS_PATH := "res://data/constants.json"
const WEAPONS_PATH := "res://data/weapons.json"
const ARMORS_PATH := "res://data/armors.json"

## Estado del modelo: la estructura, la tabla clase x material y la escala de
## `reach` estan confirmadas en Ghidra; las entradas de `MODEL_INPUTS` y el
## origen de la calidad (`Armour+0x220`) no.
const MODEL_STATUS := "confirmado_parcial"

## Lo que falta por medir. Viaja en cada `hit()` para que no se pierda de vista.
const PENDING := [
	"weapon_base (CharStats +0x18) y mulChar (+0x34): asumidos 0.0 y 1.0",
	"type_mult (CharStats +0x19C): asumido 1.0",
	"recorte final de bloqueo y multiplicador de bloqueo por arma (+0x70)",
	"donde aplica el motor `unarmed damage mult` (1.5): la rama desnuda de la formula no lo incluye",
	"orden de los argumentos del lerp desnudo (§4.5): tal cual, r=0.25 y mix=0.55 constantes",
	"calidad del item (Armour+0x220): setter no localizado; se usa 1.0 (extremo grado 100)",
	"el binario NO recorta `t`: aqui se recorta 0..1, asi que level bonus +-10 no extrapola",
	"tope 0.8 del perforante: lo pide el carril V, el binario no lo recorta",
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

# Tabla clase x material (docs/m1-formula-ghidra-2.md §2.2/§2.3). Los fallbacks
# son los mismos valores medidos: si constants.json viene viejo, la tabla
# sigue siendo la del binario y no una invencion.
const CLASS_ORDER := ["cloth", "light", "medium", "heavy"]
const MATERIAL_ORDER := ["cloth", "leather", "chain", "plate"]
const DEFAULT_CLASS_FACTORS := {
	"cloth": {"cut": 0.4, "blunt": 0.1},
	"light": {"cut": 0.8, "blunt": 0.7},
	"medium": {"cut": 0.9, "blunt": 0.9},
	"heavy": {"cut": 1.0, "blunt": 1.0},
}
const DEFAULT_MATERIAL_BASE := {
	"cloth": {"cut": [0.0, 0.10], "blunt": [0.0, 0.30], "pierce": [0.0, 0.0]},
	"leather": {"cut": [0.0, 0.55], "blunt": [0.0, 0.40], "pierce": [0.0, 35.0]},
	"chain": {"cut": [0.05, 0.65], "blunt": [0.0, 0.30], "pierce": [0.0, 60.0]},
	"plate": {"cut": [0.10, 0.85], "blunt": [0.0, 0.60], "pierce": [0.0, 90.0]},
}
const DEFAULT_SLOT8_MULT := {"cut": 0.8, "blunt": 0.8, "pierce": 0.5}
const DEFAULT_QUALITY_SCALE := 0.01
const DEFAULT_QUALITY := 1.0
const SLOT_SHIRT := 8
const PIERCE_PERCENT := 100.0
const DEFAULT_REACH_FACTOR := 0.5
const DEFAULT_REACH_UNIT_M := 0.05
const DEFAULT_M_PER_UNIT := 0.1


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


static func armour_group(consts: Dictionary) -> Dictionary:
	var a = consts.get("armour", {})
	return a if a is Dictionary else {}


static func reach_group(consts: Dictionary) -> Dictionary:
	var r = consts.get("reach", {})
	return r if r is Dictionary else {}


static func table_of(consts: Dictionary, key: String, fallback: Dictionary) -> Dictionary:
	var table = armour_group(consts).get(key, fallback)
	return table if table is Dictionary else fallback


## Acepta el nombre ("plate") o el enum numerico (`material_raw` 0..3).
static func enum_key(value: Variant, order: Array) -> String:
	var name := str(value).to_lower().strip_edges()
	if name in order:
		return name
	var idx := -1
	if value is int or value is float:
		idx = int(value)
	elif name.is_valid_int():
		idx = int(name)
	if idx >= 0 and idx < order.size():
		return String(order[idx])
	return ""


static func order_of(consts: Dictionary, key: String, fallback: Array) -> Array:
	var order = armour_group(consts).get(key, fallback)
	return order if order is Array and not order.is_empty() else fallback


static func material_key(material: Variant, consts: Dictionary) -> String:
	return enum_key(material, order_of(consts, "material_order", MATERIAL_ORDER))


static func class_key(armour_class: Variant, consts: Dictionary) -> String:
	return enum_key(armour_class, order_of(consts, "class_order", CLASS_ORDER))


## Tope de resistencia de la armadura: 0.9 corte, 0.8 contundente/perforante
## (`armour.caps`; las claves viejas `damage.armour_cap_*` siguen valiendo).
static func armour_cap(kind: String, consts: Dictionary) -> float:
	var caps = armour_group(consts).get("caps", {})
	if caps is Dictionary and caps.has(kind):
		return float(caps[kind])
	var d := damage_group(consts)
	if kind == "cut":
		return float(d.get("armour_cap_cut", DEFAULT_ARMOUR_CAP_CUT))
	return float(d.get("armour_cap_blunt_pierce", DEFAULT_ARMOUR_CAP_BLUNT_PIERCE))


static func covered(armor: Dictionary, part: String) -> bool:
	if armor.is_empty():
		return false
	var groups: Dictionary = armor.get("coverage_groups", {})
	return float(groups.get(part_group(part), 0.0)) > 0.0


# --- Tabla clase x material (§2.2 / §2.3) ---------------------------------

## Extremos [A (grado 0), B (grado 100)] del material para un eje. Vacio si el
## material no se conoce: no se inventa una fila.
static func material_endpoints(material: Variant, kind: String,
		consts: Dictionary) -> Array:
	var key := material_key(material, consts)
	if key == "":
		return []
	var table := table_of(consts, "material_base", DEFAULT_MATERIAL_BASE)
	var row = table.get(key, DEFAULT_MATERIAL_BASE.get(key, {}))
	var ends = (row as Dictionary).get(kind, [])
	if ends is Array and (ends as Array).size() == 2:
		return ends
	return []


## base(material, eje) = lerp(A, B, t).
## El perforante esta medido en **porcentaje** (0..90) y aqui se normaliza a
## fraccion 0..0.9: el binario lo deja crudo y el dano se aplica como fraccion
## (docs/m1-formula-ghidra-2.md §2.4 y §5.3, "dividir entre 100").
static func material_base(material: Variant, kind: String, t: float,
		consts: Dictionary) -> float:
	var ends := material_endpoints(material, kind, consts)
	if ends.is_empty():
		return 0.0
	var value := lerpf(float(ends[0]), float(ends[1]), t)
	if kind == "pierce":
		value /= PIERCE_PERCENT
	return value


## Factor de clase: solo corte y contundente (§2.2). El perforante NO tiene
## factor de clase (confirmado: no hay segunda consulta en ese bloque).
static func class_factor(armour_class: Variant, kind: String,
		consts: Dictionary) -> float:
	if kind != "cut" and kind != "blunt":
		return 0.0
	var key := class_key(armour_class, consts)
	if key == "":
		return 0.0
	var table := table_of(consts, "class_factors", DEFAULT_CLASS_FACTORS)
	var row = table.get(key, DEFAULT_CLASS_FACTORS.get(key, {}))
	return float((row as Dictionary).get(kind, 0.0))


static func quality_scale(consts: Dictionary) -> float:
	return float(armour_group(consts).get("quality_scale", DEFAULT_QUALITY_SCALE))


static func default_quality(consts: Dictionary) -> float:
	return float(armour_group(consts).get("default_quality", DEFAULT_QUALITY))


## Calidad/interpolante de grado: `t = clamp(0.01*level_bonus + calidad, 0, 1)`.
## `quality` = `Armour+0x220` si el objeto lo trae; por defecto 1.0, que es el
## valor que escribe el loader y el extremo "grado 100" (§2.5). OJO: el binario
## NO recorta `t` (con level bonus +-10 extrapola); aqui se recorta 0..1.
static func quality_t(armor: Dictionary, consts: Dictionary) -> float:
	var scale := quality_scale(consts)
	var bonus := float(armor.get("level_bonus", 0.0))
	var quality := float(armor.get("quality", default_quality(consts)))
	return clampf(scale * bonus + quality, 0.0, 1.0)


## Correctivo por slot (§2.7): solo el 8 ("shirt") toca resistencias y lo hace
## despues del clamp, asi que aqui se aplica sobre la resistencia ya recortada.
static func slot_factor(kind: String, slot: int, consts: Dictionary) -> float:
	if slot != SLOT_SHIRT:
		return 1.0
	var mult = armour_group(consts).get("slot8_mult", DEFAULT_SLOT8_MULT)
	if mult is Dictionary and (mult as Dictionary).has(kind):
		return float(mult[kind])
	return float(DEFAULT_SLOT8_MULT.get(kind, 1.0))


## Resistencia pura (sin mirar cobertura), con las piezas que usa el loader:
##   corte       = clamp(cut_bonus  + class_cut  * base_material, 0, 0.9)
##   contundente = clamp(blunt_bonus + class_blunt * base_material, 0, 0.8)
##   perforante  = clamp(pierce_def_mult * base_material, 0, 0.8)  [MULTIPLICA]
## `slot` >= 0 aplica el correctivo del slot 8 (0.8 / 0.8 / 0.5).
static func armour_resistance_parts(kind: String, material_base: float,
		class_cut: float, class_blunt: float, cut_bonus: float,
		blunt_bonus: float, pierce_def_mult: float,
		consts: Dictionary, slot := -1) -> float:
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
	var resist := clampf(raw, 0.0, armour_cap(kind, consts))
	if slot >= 0:
		resist *= slot_factor(kind, slot, consts)
	return resist


## Parte de la resistencia que aportan clase x material, sin bonus del FCS.
## `t` es el interpolante (0 = grado 0, 1 = grado 100); por defecto el extremo
## alto, que es el que reproduce el juego para armaduras normales.
static func class_material_resistance(armour_class: String,
		material_type: String, kind: String, consts: Dictionary,
		t := 1.0) -> float:
	if kind != "cut" and kind != "blunt" and kind != "pierce":
		return 0.0
	return armour_resistance_parts(kind,
			material_base(material_type, kind, t, consts),
			class_factor(armour_class, "cut", consts),
			class_factor(armour_class, "blunt", consts),
			0.0, 0.0, 1.0, consts)


## Resistencia 0..(tope) de una armadura en una parte. Sin cobertura -> 0.
static func armor_resistance(armor: Dictionary, part: String,
		kind: String, consts: Dictionary) -> float:
	if not covered(armor, part):
		return 0.0
	var material = armor.get("material_type", "")
	if String(material) == "":
		material = armor.get("material_raw", "")
	var t := quality_t(armor, consts)
	var cls := String(armor.get("armour_class", ""))
	return armour_resistance_parts(kind,
			material_base(material, kind, t, consts),
			class_factor(cls, "cut", consts),
			class_factor(cls, "blunt", consts),
			float(armor.get("cut_def_bonus", 0.0)),
			float(armor.get("blunt_def_bonus", 0.0)),
			float(armor.get("pierce_def_mult", 1.0)),
			consts,
			int(armor.get("slot_raw", -1)))


## Fraccion del corte final que pasa a aturdimiento en esa parte (0..1).
static func cut_into_stun(armor: Dictionary, part: String) -> float:
	if not covered(armor, part):
		return 0.0
	return clampf(float(armor.get("cut_into_stun", 0.0)), 0.0, 1.0)


# --- Reach (§3) -----------------------------------------------------------

static func reach_factor(consts: Dictionary) -> float:
	return float(reach_group(consts).get("factor", DEFAULT_REACH_FACTOR))


static func reach_unit_m(consts: Dictionary) -> float:
	return float(reach_group(consts).get("unit_m", DEFAULT_REACH_UNIT_M))


static func m_per_unit(consts: Dictionary) -> float:
	return float(reach_group(consts).get("m_per_unit", DEFAULT_M_PER_UNIT))


## `weaponReach` del motor: `0.5 * long.length` en unidades de mundo (0x140608320,
## constante 0x14167E8D8 = 0.5, **confirmado**). Es la unidad en la que el motor
## compara distancias (`0x14060A190`).
static func reach_units(weapon: Dictionary, consts: Dictionary) -> float:
	return reach_factor(consts) * float(weapon.get("reach", 0.0))


## Metros: `reach_m = 0.05 * reach` (katana 21 -> 1.05 m). El 0.5 esta
## confirmado; 1 unidad = 0.1 m es **probable** (docs/m1-formula-ghidra-2.md §3.2).
static func reach_m(weapon: Dictionary, consts: Dictionary) -> float:
	return reach_unit_m(consts) * float(weapon.get("reach", 0.0))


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
