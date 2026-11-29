class_name EnemyAI
extends RefCounted
## IA de comportamiento MINIMA de un miembro de la escuadra de P2 (carril AV).
##
## Hoy la escuadra del arbitro (`ai_director.gd`) solo trae composicion, mando y
## slots: nadie se movia ni atacaba. Este modulo decide, para UNA unidad y UN
## objetivo, que hacer en este frame. La arena es quien aplica la decision
## (mueve el `Node3D` y lanza el `AttackTimeline`).
##
##   var ai := EnemyAI.new(semilla, CombatData.load_all())
##   var d  := ai.decide(fighter, rival, distancia_m, consts)
##   # {action, tech, reason, distance, reach_m, cooldown_s, block_chance}
##
## ESTADOS (`action`)
##   approach  fuera de alcance: el arma no llega (`Damage.reach_m` + margen).
##   attack    en alcance, cooldown listo y sin aturdimiento: tecnica por
##             `TechniqueSelector` (mismos pesos `chance` medidos que P1).
##   block     el rival esta atacando y la tirada de `block_chance` sale.
##   retreat   vida o sangre por debajo del umbral PROVISIONAL.
##   idle      aturdido, derribado, brazo inutilizado, cooldown o sin tecnica.
##
## REGLAS
##   - **No muta el `Fighter`**: solo lee. La tirada de bloqueo usa el RNG
##     propio (no `Fighter.block_roll`, que escribe `last_block_chance` y el rng
##     del luchador); el cooldown y la retirada viven aqui, por instancia.
##   - **Determinista con semilla**: mismo estado + mismas llamadas en el mismo
##     orden -> misma secuencia de decisiones (rng y selector sembrados).
##   - Los umbrales son PROVISIONALES: Kenshi no expone una "moral" ni un
##     "cooldown" de PNJ en el FCS (ver `docs/m2-ia.md` §5.2).
##
## No hay pathfinding: `approach`/`retreat` solo dicen la direccion; la arena
## mueve en linea recta. Tampoco hay ordenes de escuadra, formacion ni huida de
## grupo: eso necesita el enum `AI_TASK` (sin tabla) y estado de mundo.

const DMG := preload("res://scripts/damage.gd")
const SEL := preload("res://scripts/technique_selector.gd")

## Las cinco acciones posibles. Un test comprueba que la IA nunca devuelve otra.
const ACTIONS := ["approach", "attack", "block", "retreat", "idle"]

## Margen sobre el alcance del arma: sin el, la unidad oscila entre `approach` y
## `attack` justo en el borde. PROVISIONAL (0.35 m ~ un paso corto a 0.1 m/unidad).
const REACH_MARGIN_M := 0.35

## Fraccion de vida/sangre por debajo de la cual se retira. PROVISIONAL: no hay
## campo de moral en el FCS; 30 % / 35 % deja que la escuadra pelee casi entera.
## La histéresis evita que el vaiven de la recuperacion de sangre la haga temblar.
const RETREAT_HP_FRACTION := 0.30
const RETREAT_BLOOD_FRACTION := 0.35
const RETREAT_RESUME_HP_FRACTION := 0.45
const RETREAT_RESUME_BLOOD_FRACTION := 0.50

## Cooldown tras atacar = `playback_s` MEDIDO de la tecnica + este margen.
## PROVISIONAL: el motor encadena tecnicas por su propia linea de tiempo.
const COOLDOWN_MARGIN_S := 0.20

## Cuanto dura la intencion de bloqueo antes de poder volver a tirarla. Evita
## tirar 60 veces por segundo mientras el jugador esta en el windup.
const BLOCK_HOLD_S := 0.60

## Velocidades de la demo (m/s). PROVISIONAL; se escalan por
## `Fighter.move_speed_factor()` (piernas/estomago danados).
const APPROACH_SPEED_MPS := 1.6
const RETREAT_SPEED_MPS := 1.4

var rng_seed := 0
var rng := RandomNumberGenerator.new()
## `TechniqueSelector` propio: comparte pesos con P1 pero con su RNG sembrado.
var selector = null

## `instance_id -> segundos de cooldown` y `instance_id -> bool` (retirada).
var _cooldown := {}
var _block_hold := {}
var _retreat := {}


func _init(seed_value := 0, techniques: Array = []) -> void:
	rng_seed = seed_value
	rng.seed = seed_value
	# +7 para que la semilla del selector nunca sea 0 (0 = aleatoria alli).
	selector = SEL.new(techniques, seed_value * 31 + 7)


## Cambia la tabla de tecnicas (la arena la carga despues de construir la IA).
func set_techniques(techniques: Array) -> void:
	selector = SEL.new(techniques, rng_seed * 31 + 7)


## Avanza cooldowns e intenciones. La arena lo llama una vez por frame y unidad
## (tambien con `delta = 0` durante el hit-stop, que no debe mover nada).
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	for id in _cooldown.keys():
		_cooldown[id] = maxf(0.0, float(_cooldown[id]) - delta)
	for id in _block_hold.keys():
		_block_hold[id] = maxf(0.0, float(_block_hold[id]) - delta)


## Olvida cooldowns, bloqueos y retiradas (cambio de ronda). No re-siembra el
## RNG: la secuencia de una ronda no depende de cuantas rondas hayan pasado.
func reset() -> void:
	_cooldown.clear()
	_block_hold.clear()
	_retreat.clear()


## Segundos que le quedan a la unidad antes de poder atacar otra vez.
func cooldown(unit) -> float:
	if unit == null:
		return 0.0
	return maxf(0.0, float(_cooldown.get(unit.get_instance_id(), 0.0)))


## Marca el ataque como lanzado: el cooldown es el `playback_s` medido de la
## tecnica (lo que tarda en volver a estar lista) mas el margen provisional.
func attack_started(unit, tech: Dictionary) -> void:
	if unit == null:
		return
	var playback := float(tech.get("playback_s", 0.0))
	_cooldown[unit.get_instance_id()] = playback + COOLDOWN_MARGIN_S


## Alcance efectivo del arma en metros (`Damage.reach_m`, katana 21 -> 1.05 m).
static func weapon_reach_m(weapon: Dictionary, consts: Dictionary) -> float:
	return DMG.reach_m(weapon, consts)


## True si el enemigo esta lo bastante cerca como para que la tecnica llegue.
static func in_reach(weapon: Dictionary, distance: float,
		consts: Dictionary) -> bool:
	return distance <= DMG.reach_m(weapon, consts) + REACH_MARGIN_M


## Decision del frame.
##
## `unit` y `target` son `Fighter` (solo lectura). `distance` en metros entre los
## dos cuerpos. `context` opcional:
##   - `target_attacking` (bool): el rival esta en windup/swing -> se puede
##     intentar el bloqueo. La arena lo rellena con `p1_attacking()`.
func decide(unit, target, distance: float, consts: Dictionary = {},
		context: Dictionary = {}) -> Dictionary:
	var out := {
		"action": "idle",
		"tech": {},
		"reason": "",
		"distance": distance,
		"reach_m": 0.0,
		"cooldown_s": 0.0,
		"block_chance": 0.0,
	}
	if unit == null or target == null:
		out["reason"] = "sin objetivo"
		return out
	if unit.is_dead() or unit.is_ko():
		out["reason"] = "fuera de combate"
		return out

	var weapon: Dictionary = unit.weapon
	var reach: float = DMG.reach_m(weapon, consts)
	out["reach_m"] = reach
	var id: int = unit.get_instance_id()
	out["cooldown_s"] = cooldown(unit)

	if unit.is_staggered():
		out["reason"] = "aturdido %.2fs" % unit.stagger_timer
		return out
	if unit.is_collapsed():
		out["reason"] = "derribado (piernas)"
		return out
	if unit.attack_skill_effective() <= 0.0:
		out["reason"] = "brazo inutilizado"
		return out

	# --- retirada (vida/sangre bajas, con histeresis) -----------------------
	var hp_frac := float(unit.hp) / maxf(1.0, float(unit.max_hp))
	var blood_frac := 1.0
	if unit.has_method("blood_max"):
		var bmax := float(unit.blood_max())
		if bmax > 0.0:
			blood_frac = float(unit.blood) / bmax
	var retreating := bool(_retreat.get(id, false))
	if retreating and hp_frac > RETREAT_RESUME_HP_FRACTION \
			and blood_frac > RETREAT_RESUME_BLOOD_FRACTION:
		retreating = false
	if hp_frac <= RETREAT_HP_FRACTION or blood_frac <= RETREAT_BLOOD_FRACTION:
		retreating = true
	_retreat[id] = retreating
	if retreating:
		out["action"] = "retreat"
		out["reason"] = "retirada: vida %.0f%% / sangre %.0f%%" % [
			hp_frac * 100.0, blood_frac * 100.0]
		return out

	var contact: bool = distance <= reach + REACH_MARGIN_M

	# --- bloqueo reactivo ---------------------------------------------------
	if contact and bool(context.get("target_attacking", false)) \
			and float(_block_hold.get(id, 0.0)) <= 0.0:
		var chance: float = unit.block_chance(target.attack_skill_effective(),
				consts)
		out["block_chance"] = chance
		# Se gasta la tirada aunque falle: si no, en los ~20 frames del windup
		# de P1 se tiraria 20 veces y el bloqueo saldria casi siempre.
		_block_hold[id] = BLOCK_HOLD_S
		if chance > 0.0 and rng.randf_range(0.0, 100.0) < chance:
			out["action"] = "block"
			out["reason"] = "bloqueo (%.0f%%)" % chance
			return out

	# --- fuera de alcance ---------------------------------------------------
	if not contact:
		out["action"] = "approach"
		out["reason"] = "fuera de alcance (%.2f m > %.2f m)" % [
			distance, reach + REACH_MARGIN_M]
		return out

	# --- cooldown / tecnica -------------------------------------------------
	if out["cooldown_s"] > 0.0:
		out["reason"] = "recuperando (%.2fs)" % float(out["cooldown_s"])
		return out
	var tech := {}
	if selector != null:
		tech = selector.pick(String(weapon.get("category", "unarmed")),
				distance, unit.attack_skill_effective())
	if tech.is_empty():
		out["reason"] = "sin tecnica para '%s' a %.2f m" % [
			String(weapon.get("category", "?")), distance]
		return out
	out["action"] = "attack"
	out["tech"] = tech
	out["reason"] = "%s (%.2fs)" % [String(tech.get("id", "?")),
			float(tech.get("playback_s", 0.0))]
	return out


## Estado de una unidad para el HUD/estado: `attack Cut left (0.69s)`.
static func decision_text(decision: Dictionary) -> String:
	if decision.is_empty():
		return "-"
	return "%s %s" % [String(decision.get("action", "?")),
			String(decision.get("reason", ""))]
