class_name PlayerController
extends RefCounted
## Controlador de P1: combate SEMIAUTOMATICO como Kenshi (carril BR).
##
## El jugador da ORDENES (a quien atacar, donde colocarse, retirarse) y el
## personaje pelea solo: elige tecnica por pesos, se acerca hasta el alcance,
## bloquea por su skill, amaga por su cuenta y encadena golpes a su cadencia.
## Es el equivalente de `enemy_ai.gd` para P1: `EnemyAI` decide para un miembro
## de la escuadra, este decide para el jugador. La arena aplica la decision
## (mueve el `Node3D`, lanza el `AttackTimeline`, reproduce el clip de caminar);
## este modulo no toca nodos ni el `Fighter` (solo lo LEE).
##
## EL PASO (carril BX) lo genera `walk_cycle.gd`; aqui se decide CUANDO andar y
## con que CADENCIA (velocidad / zancada), que la arena aplica con la misma
## formula sobre su fase de reproduccion.
##
## ORDENES (`order`)
##   atacar    engancha: se acerca, ataca en alcance y encadena. Es la orden por
##             defecto, por eso "sin pulsar nada" P1 pelea (es el modelo de
##             Kenshi: el jugador no pulsa "atacar" en cada golpe).
##   mantener  no avanza (mantiene la posicion), pero ataca si el rival entra en
##             alcance y bloquea igual.
##   retirar   se aleja hasta `RETREAT_DISTANCE_M` y deja de atacar; se vuelve
##             con la orden `atacar` (ESPACIO).
##
## MODO MANUAL (`manual = true`, tecla `M`): para DEPURAR. El controlador no
## decide nada: P1 vuelve a ser el banco de pruebas de antes (ESP ataca, C amaga,
## B fuerza el bloqueo de P2). Apagado por defecto; el HUD lo anuncia.
##
## QUE ES MEDIDO Y QUE ES DISENO
## -----------------------------
## MEDIDO (sale de las tablas, no de aqui):
##   - alcance del arma (`Damage.reach_m`, katana 21 -> 1.05 m);
##   - probabilidad de bloqueo (`Fighter.block_chance` -> `Damage.block_chance`:
##     base 70, +12/-15 por 10 niveles de skill, de `constants.json`);
##   - ventana de amago `[0, hesitate_s)` (`anim hesitate point` de la tecnica);
##   - pesos de la tecnica (`TechniqueSelector`, campo `chance` del FCS);
##   - cadencia base: `playback_s` de la tecnica (duracion real del clip);
##   - probabilidad de amagar: `feint` de la doctrina de faccion
##     (`world_theme.json` via `FactionProfile`), la misma que expone
##     `EnemyAI.feint_chance()`.
##
## DISENO (PROVISIONAL, marcado en el codigo y en `docs/m2-control.md`):
##   - retardo de decision `[0.15, 0.35] s` con semilla: separa un golpe del
##     siguiente (el motor encadena por su propia linea de tiempo y no expone un
##     tiempo de reaccion de PNJ);
##   - margen de cooldown 0.20 s, igual que `EnemyAI.COOLDOWN_MARGIN_S`;
##   - velocidades 1,6 m/s (acercarse) y 1,9 m/s (retirarse): no hay dato de
##     locomocion en el FCS; la de retirada es mayor que la de `EnemyAI` para que
##     el jugador pueda desengancharse de una escuadra que le sigue;
##   - radio de retirada 3,0 m y separacion minima 0,55 m (que no se atraviesen);
##   - umbral de "en alcance" (cuando GOLPEA): el alcance MEDIDO del arma
##     (`Damage.reach_m`, katana 1.05 m); se planta a `standoff` de la tactica
##     (0.8 x alcance, la misma fraccion que la escuadra) para no oscilar.
## NO HAY: pathfinding (linea recta), formacion, ordenes de escuadra, esquiva,
## cambio de arma ni objetivo multiple a la vez (P1 pega a UN objetivo).

const DMG := preload("res://scripts/damage.gd")
const SEL := preload("res://scripts/technique_selector.gd")
const EAI := preload("res://scripts/enemy_ai.gd")
const WC := preload("res://scripts/walk_cycle.gd")

## Las tres ordenes. Un test comprueba que el controlador nunca devuelve otra.
const ORDER_ATTACK := "atacar"
const ORDER_HOLD := "mantener"
const ORDER_RETREAT := "retirar"
const ORDERS := [ORDER_ATTACK, ORDER_HOLD, ORDER_RETREAT]

## Acciones que puede devolver `tick()` (para el HUD y los tests).
const ACTIONS := ["guardia", "manual", "fuera", "aturdido", "acercarse",
		"atacar", "espera", "mantener", "retirar"]

## Velocidades de la demo (m/s). PROVISIONAL: no hay locomocion de PNJ en el FCS.
## Se escalan por `Fighter.move_speed_factor()` (piernas/estomago danados).
const APPROACH_SPEED_MPS := 1.6
const RETREAT_SPEED_MPS := 1.9

## Distancia a la que se deja de retirar (m). PROVISIONAL.
const RETREAT_DISTANCE_M := 3.0

## Nunca se acerca mas que esto al rival: evita atravesarlo y que dos cuerpos
## queden en el mismo punto (el modelo no tiene colision fisica). PROVISIONAL.
const MIN_SEPARATION_M := 0.55

## Retardo de decision tras cada tecnica (s). PROVISIONAL Y DOCUMENTADO: es lo
## que separa un golpe del siguiente; sale de una tirada con semilla.
const DECISION_DELAY_MIN_S := 0.15
const DECISION_DELAY_MAX_S := 0.35

## Margen del cooldown sobre el `playback_s` medido (igual que `EnemyAI`).
const COOLDOWN_MARGIN_S := 0.20

## Cuanto se pinta la intencion de bloqueo en el HUD (s).
const BLOCK_HOLD_S := 0.60

## Tramo de la ventana de amago en el que se suelta el amago: fraccion de
## `hesitate_s` (siempre dentro de `[0, hesitate_s)`). PROVISIONAL.
const FEINT_AT_LO := 0.10
const FEINT_AT_HI := 0.90
## Por debajo de esto la ventana es tan corta que no se intenta el amago (la
## tecnica `ground attack L/R` mide 7 ms, imposible de "decidir" ahi).
const FEINT_MIN_WINDOW_S := 0.02

var rng_seed := 0
var rng := RandomNumberGenerator.new()
## `TechniqueSelector` propio, sembrado (mismos pesos que la escuadra y P1 manual).
var selector = null
## `EnemyAI` solo por sus NUMEROS (faccion, alcance de contacto, amago): no se
## usa su `decide()`, que decide retirada por vida y no obedece ordenes.
var ai = null
var consts: Dictionary = {}

## Actores: `Fighter` de P1, su raiz, el `Fighter` objetivo y su raiz.
var own = null
var own_root: Node3D = null
var target = null
var target_root: Node3D = null

## Orden actual y modo manual (debug).
var order := ORDER_ATTACK
var manual := false
## Faccion del tema de la que salen el amago y el `standoff` ("" = sin doctrina).
var faction_id := ""

## Reloj de la simulacion (s) y contadores para HUD/tests.
var clock := 0.0
var attacks := 0
var blocks := 0
var feints := 0
## CICLO DE CAMINAR (carril BX): intencion de paso de este frame y la cadencia
## con la que la arena debe reproducirlo. La fase de reproduccion la lleva la
## arena (`p1_walk_phase`) con la MISMA formula (`WalkCycle.phase_advance`):
##     vueltas/s = velocidad / zancada   (nada de `speed_scale` ni patinaje)
## Aqui solo se decide CUANDO se anda (orden + alcance) y a que cadencia.
var gait_active := false
var gait := WC.GAIT_WALK
var gait_speed_mps := 0.0
var gait_stride_m := 0.0
## Instantes (s de `clock`) en los que arranco cada tecnica: cadencia medida.
var attack_times: Array = []
## Ultima decision devuelta por `tick()` (para el HUD/estado).
var last: Dictionary = {}
var last_distance := 0.0
var last_contact := 0.0
var last_reach := 0.0
var last_block_chance := 0.0
## `true` mientras se pinta el bloqueo (dura `BLOCK_HOLD_S`).
var blocking := false
## `>= 0` fuerza la probabilidad de amago (tests); `-1` = la de la faccion.
var feint_chance_override := -1.0

var _cooldown := 0.0
var _delay := 0.0
var _block_hold := 0.0
## Momento (t de la linea de tiempo) del amago pendiente de esta tecnica; -1 =
## esta tecnica no se amaga.
var _feint_at := -1.0


func _init(seed_value := 0, techniques: Array = []) -> void:
	rng_seed = seed_value
	rng.seed = seed_value
	# +11 para no chocar con la semilla de los selectores de `EnemyAI` (+7).
	selector = SEL.new(techniques, seed_value * 31 + 11)
	ai = EAI.new(seed_value, techniques)


## Cambia la tabla de tecnicas (la arena la carga despues de construir el nodo).
func set_techniques(techniques: Array) -> void:
	selector = SEL.new(techniques, rng_seed * 31 + 11)


## Adopta una faccion del tema: `feint` (probabilidad de amagar), `standoff` y
## margen de alcance salen de su doctrina. `false` si el id no existe.
func set_faction(p_faction_id: String) -> bool:
	if p_faction_id == "":
		clear_faction()
		return false
	var ok: bool = ai != null and ai.set_faction(p_faction_id)
	faction_id = p_faction_id if ok else ""
	return ok


func clear_faction() -> void:
	faction_id = ""
	if ai != null:
		ai.clear_faction()


## Actores del frame. `p_consts` = `constants.json` (bloqueo y alcance).
func set_actors(fighter, root: Node3D, p_target, p_target_root: Node3D,
		p_consts: Dictionary = {}) -> void:
	own = fighter
	own_root = root
	target = p_target
	target_root = p_target_root
	if not p_consts.is_empty():
		consts = p_consts


## Cambia el objetivo (rotacion al caer o eleccion del jugador). El cooldown NO
## se hereda: si cambia de rival, empieza con el retardo de decision.
func set_target(p_target, p_target_root: Node3D = null) -> void:
	target = p_target
	target_root = p_target_root
	_cooldown = 0.0
	_feint_at = -1.0
	_delay = rng.randf_range(DECISION_DELAY_MIN_S, DECISION_DELAY_MAX_S)


## Cambia la orden. Al entrar en `atacar` hay un retardo de decision (reaccion).
func set_order(p_order: String) -> void:
	if not ORDERS.has(p_order):
		return
	if order != p_order and p_order == ORDER_ATTACK:
		_delay = rng.randf_range(DECISION_DELAY_MIN_S, DECISION_DELAY_MAX_S)
	order = p_order


## Pone/quita el modo manual (debug).
func set_manual(value: bool) -> void:
	manual = value
	if manual:
		_cooldown = 0.0
		_feint_at = -1.0
		blocking = false


## Nueva ronda: olvida cooldowns y amagos. NO re-siembra el RNG.
func reset() -> void:
	_cooldown = 0.0
	_delay = rng.randf_range(DECISION_DELAY_MIN_S, DECISION_DELAY_MAX_S)
	_block_hold = 0.0
	_feint_at = -1.0
	blocking = false
	last = {}
	attack_times.clear()
	attacks = 0
	blocks = 0
	feints = 0
	clock = 0.0
	order = ORDER_ATTACK
	gait_active = false
	gait = WC.GAIT_WALK
	gait_speed_mps = 0.0
	gait_stride_m = WC.cycle_m(WC.GAIT_WALK)


func distance() -> float:
	if own_root == null or target_root == null:
		return 0.0
	var a: Vector3 = own_root.global_position
	var b: Vector3 = target_root.global_position
	return Vector2(b.x - a.x, b.z - a.z).length()


## Alcance del arma de P1 en metros (`Damage.reach_m`, medido).
func reach_m() -> float:
	if own == null:
		return 0.0
	return DMG.reach_m(own.weapon, consts)


## Distancia a la que se PLANTA al acercarse (m): `standoff` de la tactica de
## grupo por el alcance medido, nunca menos de `MIN_SEPARATION_M`. Es la misma
## fraccion 0.8 que usa la escuadra (`arena_model.ENEMY_STANDOFF_FRACTION`).
## PROVISIONAL; el alcance que decide si se puede GOLPEAR es el medido
## (`reach_m`), no este.
func standoff_m() -> float:
	if own == null:
		return 0.0
	var fraction := 0.8
	if ai != null:
		var tactics: Dictionary = ai.tactics
		if not tactics.is_empty():
			fraction = float(tactics.get("standoff", 0.8))
	return maxf(MIN_SEPARATION_M, reach_m() * fraction)


## True si la tecnica llega: distancia <= alcance medido del arma.
func in_reach() -> bool:
	return distance() <= reach_m()


## Probabilidad (0..100) de amagar: la de la faccion, o la forzada por un test.
func feint_chance() -> float:
	if feint_chance_override >= 0.0:
		return clampf(feint_chance_override, 0.0, 100.0)
	return ai.feint_chance() if ai != null else 0.0


## Segundos que le quedan antes de poder atacar otra vez.
func cooldown() -> float:
	return maxf(0.0, _cooldown)


## True si este frame toca andar (acercarse o retirarse).
func is_walking() -> bool:
	return gait_active


## Velocidad de la fase de paso (m/s) que la arena debe reproducir. 0 parado.
func walk_speed() -> float:
	return gait_speed_mps


## Zancada del perfil en uso (m, un ciclo = dos pasos).
func walk_stride() -> float:
	return gait_stride_m


## Cadencia del paso: velocidad / zancada (ciclos/s). 0 parado.
func walk_cadence_hz() -> float:
	if gait_stride_m <= 0.0:
		return 0.0
	return gait_speed_mps / gait_stride_m


## Duracion de un ciclo de paso a la velocidad actual (s). 0 parado.
func walk_cycle_s() -> float:
	if gait_speed_mps <= 0.0:
		return 0.0
	return gait_stride_m / gait_speed_mps


## Avance de fase de este frame (vueltas). La arena aplica EXACTAMENTE la misma
## formula sobre su `p1_walk_phase`, asi que el pie de apoyo no patina.
func walk_phase_advance(delta: float) -> float:
	return WC.phase_advance(gait_speed_mps, delta, gait)


## Decide la cadencia del frame a partir de la orden y la velocidad de P1. La
## aplica la arena: aqui solo quedan la velocidad, la zancada y el perfil.
func _update_gait() -> void:
	var action := String(last.get("action", ""))
	var moving := bool(last.get("walk", false)) \
			and (action == "acercarse" or action == "retirar")
	if not moving:
		gait_active = false
		gait_speed_mps = 0.0
		gait_stride_m = WC.cycle_m(gait)
		return
	var factor := 1.0
	if own != null:
		factor = clampf(own.move_speed_factor(), 0.0, 1.0)
	var base := RETREAT_SPEED_MPS if action == "retirar" else APPROACH_SPEED_MPS
	gait_speed_mps = base * factor
	var prof := WC.profile_for_speed(gait_speed_mps)
	gait = String(prof.get("id", WC.GAIT_WALK))
	gait_stride_m = WC.cycle_m(gait)
	gait_active = gait_speed_mps > 0.0


## Retardo de decision pendiente (s).
func delay() -> float:
	return maxf(0.0, _delay)


## Cadencia media entre golpes lanzados (s). 0 si hay menos de dos.
func mean_cadence() -> float:
	if attack_times.size() < 2:
		return 0.0
	return (float(attack_times[attack_times.size() - 1]) \
			- float(attack_times[0])) / float(attack_times.size() - 1)


## Avanza el reloj y decide. `delta` = 0 (hit-stop) no mueve nada.
func tick(delta: float) -> Dictionary:
	if delta <= 0.0:
		return last if not last.is_empty() else _out("guardia", "sin tiempo")
	clock += delta
	_cooldown = maxf(0.0, _cooldown - delta)
	_delay = maxf(0.0, _delay - delta)
	_block_hold = maxf(0.0, _block_hold - delta)
	if _block_hold <= 0.0:
		blocking = false
	last = _decide()
	_update_gait()
	return last


## Tirada de bloqueo de P1 cuando un miembro de la escuadra arranca una tecnica.
## La probabilidad es la MEDIDA (`Fighter.block_chance` = `Damage.block_chance`)
## y la entrada es la skill efectiva del rival, igual que `Fighter.block_roll`,
## pero con el RNG propio del controlador (el del `Fighter` es de las tiradas de
## dano/estado). Un P1 aturdido, KO o muerto no bloquea.
func resolve_block(attacker) -> bool:
	last_block_chance = 0.0
	if own == null or attacker == null or manual:
		return false
	if own.is_staggered() or own.is_ko() or own.is_dead():
		own.last_block_chance = 0.0
		return false
	var chance := clampf(own.block_chance(attacker.attack_skill_effective(), consts),
			0.0, 100.0)
	own.last_block_chance = chance
	last_block_chance = chance
	var ok := rng.randf_range(0.0, 100.0) < chance
	blocking = ok
	_block_hold = BLOCK_HOLD_S
	if ok:
		blocks += 1
	return ok


## Aviso de que la arena lanzo una tecnica: abre el cooldown (playback medido +
## margen), sortea el retardo de decision y decide si ESTA tecnica se amaga.
func attack_started(_fighter, tech: Dictionary) -> void:
	attacks += 1
	attack_times.append(clock)
	var playback := float(tech.get("playback_s", 0.0))
	_cooldown = playback + COOLDOWN_MARGIN_S
	_delay = rng.randf_range(DECISION_DELAY_MIN_S, DECISION_DELAY_MAX_S)
	_feint_at = -1.0
	var chance := feint_chance()
	if chance <= 0.0 or rng.randf_range(0.0, 100.0) >= chance:
		return
	var phases: Dictionary = tech.get("phases", {})
	var window := float(phases.get("hesitate_s", 0.0))
	if window < FEINT_MIN_WINDOW_S:
		return
	_feint_at = window * rng.randf_range(FEINT_AT_LO, FEINT_AT_HI)


## True UNA vez si esta tecnica toca amagarla ahora y la ventana medida lo
## permite (`[0, hesitate_s)`). La arena llama a `try_feint()` y luego a
## `note_feint()`.
func take_feint_due(tl) -> bool:
	if _feint_at < 0.0 or tl == null:
		return false
	if not tl.can_feint():
		return false
	if float(tl.t) + 1e-9 < _feint_at:
		return false
	_feint_at = -1.0
	return true


## La arena confirma que el amago se aplico.
func note_feint() -> void:
	feints += 1


## Hay un amago pendiente para la tecnica en curso.
func feint_pending() -> bool:
	return _feint_at >= 0.0


func _ready_to_attack() -> bool:
	return _cooldown <= 0.0 and _delay <= 0.0


func _decide() -> Dictionary:
	if manual:
		return _out("manual", "modo manual (ESP ataca, C amaga)")
	if own == null:
		return _out("guardia", "sin luchador")
	if own.is_dead() or own.is_ko():
		return _out("fuera", "fuera de combate")
	if own.is_staggered():
		return _out("aturdido", "aturdido %.2fs" % own.stagger_timer)
	if target == null or target.is_dead() or target.is_ko():
		return _out("guardia", "sin objetivo")
	if own.attack_skill_effective() <= 0.0:
		return _out("espera", "brazo inutilizado")
	var dist := distance()
	var contact := standoff_m()
	var reach := reach_m()
	last_distance = dist
	last_contact = contact
	last_reach = reach
	var base := {
		"action": "guardia",
		"tech": {},
		"reason": "",
		"distance": dist,
		"standoff_m": contact,
		"reach_m": reach,
		"cooldown_s": cooldown(),
		"delay_s": delay(),
		"order": order,
		"manual": manual,
		"feint_chance": feint_chance(),
	}

	if order == ORDER_RETREAT:
		base["action"] = "retirar"
		base["walk"] = dist < RETREAT_DISTANCE_M - 0.01
		base["reason"] = "retirarse a %.1f m (ahora %.2f)" % [RETREAT_DISTANCE_M, dist]
		return base

	if order == ORDER_HOLD:
		base["walk"] = false
		if dist > reach:
			base["action"] = "mantener"
			base["reason"] = "mantener posicion (%.2f m > %.2f m)" % [dist, reach]
			return base
		if not _ready_to_attack():
			base["action"] = "espera"
			base["reason"] = "recuperando (%.2fs + %.2fs)" % [cooldown(), delay()]
			return base
		return _pick_attack(base, dist)

	# ORDEN_ATTACK
	if dist > reach:
		base["action"] = "acercarse"
		base["walk"] = true
		base["reason"] = "fuera de alcance (%.2f m > %.2f m)" % [dist, reach]
		return base
	if not _ready_to_attack():
		base["action"] = "espera"
		base["reason"] = "recuperando (%.2fs + %.2fs)" % [cooldown(), delay()]
		return base
	return _pick_attack(base, dist)


func _pick_attack(base: Dictionary, dist: float) -> Dictionary:
	var tech := {}
	if selector != null:
		tech = selector.pick(String(own.weapon.get("category", "unarmed")), dist,
				own.attack_skill_effective())
	if tech.is_empty():
		base["action"] = "espera"
		base["reason"] = "sin tecnica a %.2f m" % dist
		return base
	base["action"] = "atacar"
	base["tech"] = tech
	base["walk"] = false
	base["reason"] = "%s (%.2fs)" % [String(tech.get("id", "?")),
			float(tech.get("playback_s", 0.0))]
	return base


func _out(action: String, reason: String) -> Dictionary:
	return {
		"action": action,
		"tech": {},
		"reason": reason,
		"distance": last_distance,
		"standoff_m": last_contact,
		"reach_m": last_reach,
		"cooldown_s": cooldown(),
		"delay_s": delay(),
		"order": order,
		"manual": manual,
		"feint_chance": feint_chance(),
		"walk": false,
	}


## Estado para el HUD/tests: `acercarse fuera de alcance (1.80 m > 1.28 m)`.
static func decision_text(decision: Dictionary) -> String:
	if decision.is_empty():
		return "-"
	return "%s %s" % [String(decision.get("action", "?")),
			String(decision.get("reason", ""))]


## Texto de la orden para el HUD: `ATACAR` / `MANTENER` / `RETIRAR`.
static func order_label(p_order: String) -> String:
	return String(p_order).to_upper()
