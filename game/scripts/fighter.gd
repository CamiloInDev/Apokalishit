class_name Fighter
extends RefCounted
## Luchador del combate jugable (M2): vida, skills y equipo, y resolucion de un
## golpe. Es estado puro (RefCounted): no sabe de mallas ni de animaciones; la
## arena le pasa el `Damage.hit()` ya calculado.
##
## QUE ES DATO Y QUE ES PROVISIONAL
## --------------------------------
## Se consume TAL CUAL lo medido (no se reimplementa ni se reajusta aqui):
##   - dano por golpe .......... `Damage.hit()` (curva 1..99 = 20..100, x0.75,
##                               resistencia recortada a [-0.5, 0.5])
##   - probabilidad de bloqueo . `Damage.block_chance()` (base 70,
##                               +12 / -15 por 10 niveles)
##   - skills .................. plantillas `STATS` de `data/stat_presets.json`
##                               (carril G: 33 skills medidas por plantilla)
##   - arma y armadura ......... `data/weapons.json` / `data/armors.json`
##
## PROVISIONAL (no hay dato en el volcado; ver docs/m2-combate.md):
##   - `PROVISIONAL_MAX_HP`: Kenshi no tiene una barra de vida global en ningun
##     CSV; lleva el dano por PARTE del cuerpo (`LOCATIONAL_DAMAGE`, type_16) y
##     sangre. Aqui, una barra unica de 100 para poder ver consecuencias.
##   - `PROVISIONAL_BLOCK_DAMAGE_MULT`: cuanto dano ATRAVIESA un bloqueo. El
##     `GLOBAL CONSTANTS` no trae el factor; 0.25 deja pasar el 25 % y es una
##     suposicion hasta que Ghidra la confirme.
##   - `PROVISIONAL_SKILL`: skill de relleno (10) cuando no se pasa plantilla.
##
## Cuando Ghidra confirme la formula, se cambian `damage.gd` y estas dos
## constantes; los invariantes de `test_fighter.gd` siguen valiendo.

const DMG := preload("res://scripts/damage.gd")

const WEAPONS_PATH := "res://data/weapons.json"
const ARMORS_PATH := "res://data/armors.json"
const PRESETS_PATH := "res://data/stat_presets.json"

## Vida inicial: PROVISIONAL, ver cabecera.
const PROVISIONAL_MAX_HP := 100.0
## Fraccion del dano que pasa cuando el golpe se bloquea: PROVISIONAL.
const PROVISIONAL_BLOCK_DAMAGE_MULT := 0.25
## Skill de relleno para plantillas incompletas: PROVISIONAL.
const PROVISIONAL_SKILL := 10.0

const KINDS := ["cut", "blunt", "pierce"]

## Categoria de arma (`weapons.json`) -> skill que la mide (`skills.json`).
## Las categorias `attack_<n>` son de animales/robots y no tienen skill propia.
const WEAPON_SKILL := {
	"katanas": "katana",
	"sabre": "sabres",
	"blunt": "blunt",
	"hackers": "hackers",
	"heavy": "heavy_weapons",
	"polearm": "poles",
	"unarmed": "unarmed",
}

static var _data_cache := {}

var label := "P1"
var max_hp := PROVISIONAL_MAX_HP
var hp := PROVISIONAL_MAX_HP
## Las 33 skills de la plantilla (o el diccionario que pase la arena).
var skills: Dictionary = {}
var weapon: Dictionary = {}
var armor: Dictionary = {}
var weapon_id := ""
var armor_id := ""
## Ultimo golpe recibido (el dict de `Damage.hit()` ya aplicado).
var last_damage: Dictionary = {}
## Ultima probabilidad usada por `block_roll()` (0..100).
var last_block_chance := 0.0
var rng := RandomNumberGenerator.new()


func _init(p_label := "P1", p_weapon_id := "katana", p_armor_id := "",
		p_skills := {}, p_max_hp := PROVISIONAL_MAX_HP, p_seed := 0) -> void:
	label = p_label
	max_hp = maxf(0.0, p_max_hp)
	hp = max_hp
	if p_skills is Dictionary:
		skills = p_skills.duplicate(true)
	else:
		skills = {}
	seed_rng(p_seed)
	equip(p_weapon_id, p_armor_id)


## Semilla 0 = aleatoria; cualquier otra hace la tirada reproducible.
func seed_rng(p_seed: int) -> void:
	if p_seed == 0:
		rng.randomize()
	else:
		rng.seed = p_seed


## Constantes, armas y armaduras se cargan una vez por proceso.
static func data() -> Dictionary:
	if _data_cache.is_empty():
		_data_cache = {
			"constants": DMG.load_constants(),
			"weapons": DMG.load_weapons(WEAPONS_PATH),
			"armors": DMG.load_armors(ARMORS_PATH),
		}
	return _data_cache


static func load_presets(path := PRESETS_PATH) -> Array:
	var raw = DMG.load_json(path)
	if raw is Dictionary:
		var list = raw.get("presets", [])
		return list if list is Array else []
	return []


## Skills completas de una plantilla `STATS` medida (33 campos). Devuelve {} si
## el id no existe (y lo avisa), para que el llamador decida el relleno.
static func preset_values(preset_id: String, presets: Array = []) -> Dictionary:
	var src: Array = presets if not presets.is_empty() else load_presets()
	for p in src:
		if p is Dictionary and String(p.get("id", "")) == preset_id:
			var values = p.get("values", {})
			return values.duplicate(true) if values is Dictionary else {}
	push_error("Fighter: plantilla de skills no encontrada: " + preset_id)
	return {}


## Resuelve los ids contra el JSON medido. Cadena vacia = sin arma / sin armadura.
func equip(p_weapon_id: String, p_armor_id := "") -> void:
	var d := data()
	weapon_id = p_weapon_id
	armor_id = p_armor_id
	weapon = {} if p_weapon_id == "" else DMG.weapon_by_id(d.weapons, p_weapon_id)
	armor = {} if p_armor_id == "" else DMG.armor_by_id(d.armors, p_armor_id)


func skill(skill_id: String) -> float:
	return float(skills.get(skill_id, PROVISIONAL_SKILL))


## Skill que se usa para pegar: la de la categoria del arma (katana 50, ...).
func attack_skill() -> float:
	var cat := "unarmed" if weapon.is_empty() else String(weapon.get("category", "unarmed"))
	if not WEAPON_SKILL.has(cat):
		# animal/robot o categoria nueva: no hay skill de arma, se usa la base
		return skill("attack")
	return skill(String(WEAPON_SKILL[cat]))


func defence_skill() -> float:
	return skill("defence")


func dodge_skill() -> float:
	return skill("dodge")


## Probabilidad (0..100) de bloquear un golpe de `attacker_skill_value`.
## Delega entero en `Damage.block_chance`: aqui no hay formula propia.
func block_chance(attacker_skill_value: float, consts: Dictionary) -> float:
	return DMG.block_chance(attacker_skill_value, defence_skill(), consts)


## Tirada de bloqueo del golpe en curso. Deja la probabilidad usada en
## `last_block_chance`; con `chance = 0` nunca bloquea y con `100` siempre.
func block_roll(attacker_skill_value: float, consts: Dictionary) -> bool:
	last_block_chance = block_chance(attacker_skill_value, consts)
	return rng.randf_range(0.0, 100.0) < last_block_chance


## Escala un `Damage.hit()` (bloqueo, futuras reducciones). No toca `damage`.
static func scale_damage(damage: Dictionary, mult: float) -> Dictionary:
	var out: Dictionary = damage.duplicate(true)
	var total := 0.0
	for kind in KINDS:
		out[kind] = maxf(0.0, float(damage.get(kind, 0.0)) * mult)
		total += float(out[kind])
	out["total"] = total
	out["hit_mult"] = mult
	return out


## Aplica un `Damage.hit()` ya calculado (o escalado). Devuelve el resumen:
## `{applied, before, after, ko}`. `applied` es lo que bajo la vida de verdad
## (nunca mas que la vida restante).
func take_hit(damage: Dictionary) -> Dictionary:
	var before := hp
	var amount := maxf(0.0, float(damage.get("total", 0.0)))
	hp = clampf(hp - amount, 0.0, max_hp)
	last_damage = damage.duplicate(true)
	return {"applied": before - hp, "before": before, "after": hp, "ko": is_ko()}


func is_ko() -> bool:
	return hp <= 0.0


func reset() -> void:
	hp = max_hp
	last_damage = {}
	last_block_chance = 0.0


func hp_text() -> String:
	return "%d/%d" % [roundi(hp), roundi(max_hp)]
