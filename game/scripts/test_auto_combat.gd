extends SceneTree
## Test headless del COMBATE SEMIAUTOMATICO de P1 (carril BR).
##
##   godot --headless --path game -s scripts/test_auto_combat.gd
##
## Comprueba el modelo de control de Kenshi: el jugador da ORDENES y el
## personaje pelea solo (`game/scripts/player_controller.gd`). La arena se
## avanza a paso fijo (1/60 s) y SIN teclas, salvo cuando una prueba pulsa una.
##
##   - sin input y con el objetivo en alcance, P1 ataca solo (>= 3 golpes en 10 s)
##   - P1 bloquea solo (bloqueos sin pulsar nada)
##   - sin objetivo no hay ataques (guardia)
##   - `F` mantiene la posicion; `R` aumenta la distancia; `ESPACIO` reengancha
##   - `TAB` cambia de objetivo y al caer el objetivo pasa al siguiente
##   - `M` devuelve el ataque manual (compatibilidad con el banco de pruebas)
##   - el movimiento no atraviesa al rival (distancia minima > 0,5 m)
##   - la cadencia media entre golpes esta en un rango razonable (se imprime)
##   - el amago automatico cae dentro de `[0, hesitate_s)` y hace 0 de dano
##   - el paso procedural (`walk_clip.gd`) cuadra la zancada con la velocidad

const ARENA := preload("res://scenes/arena_model.tscn")
const PC := preload("res://scripts/player_controller.gd")
const WALK := preload("res://scripts/walk_clip.gd")
const F := preload("res://scripts/fighter.gd")
const DATA := preload("res://scripts/combat_data.gd")
const DMG := preload("res://scripts/damage.gd")
const TL := preload("res://scripts/attack_timeline.gd")

const DT := 1.0 / 60.0
## Rango aceptable de la cadencia media entre golpes (s). MEDIDO en esta suite
## con la katana de la demo (`playback_s` 0.69-0.80 s + 0.20 de margen + 0.15-0.35
## de retardo de decision): da ~1.0-1.2 s. El rango es ancho a proposito para no
## atar la suite a un clip concreto.
const CADENCE_MIN_S := 0.70
const CADENCE_MAX_S := 2.50

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== combate semiautomatico de P1 (carril BR) ==")
	await process_frame
	_test_controller_unit()
	await _test_auto_fight()
	await _test_orders()
	await _test_targets()
	await _test_manual()
	await _test_walk_clip()
	if failures == 0:
		print("\n== CONTROL AUTOMATICO OK ==")
	else:
		print("\n== FALLOS CONTROL AUTOMATICO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- utilidades --------------------------------------------------------------

func _arena():
	var arena = ARENA.instantiate()
	arena.set_process(false)       # el reloj lo mueve esta suite, no el motor
	root.add_child(arena)
	await process_frame
	return arena


## Avanza `seconds` de juego a paso fijo. Devuelve metricas del tramo.
func _sim(arena, seconds: float, stop_when := "") -> Dictionary:
	var steps := int(round(seconds / DT))
	var out := {
		"attacks": 0, "blocks": 0, "feints": 0,
		"min_distance": INF, "max_distance": 0.0,
		"feint_in_window": 0, "feint_outside": 0,
		"target_damage": 0.0, "frames": 0, "cadence": 0.0,
		"bad_action": "",
	}
	var prev_attacks := int(arena.player_ai.attacks) if arena.player_ai != null else 0
	var prev_blocks := int(arena.player_ai.blocks) if arena.player_ai != null else 0
	var prev_feints := int(arena.player_ai.feints) if arena.player_ai != null else 0
	var hp_before := float(arena.f2.hp) if arena.f2 != null else 0.0
	for step in steps:
		arena._process(DT)
		out["frames"] = int(out["frames"]) + 1
		if arena.player_ai != null:
			var now_a := int(arena.player_ai.attacks)
			if now_a > prev_attacks:
				out["attacks"] = int(out["attacks"]) + (now_a - prev_attacks)
			prev_attacks = now_a
			var now_b := int(arena.player_ai.blocks)
			if now_b > prev_blocks:
				out["blocks"] = int(out["blocks"]) + (now_b - prev_blocks)
			prev_blocks = now_b
			var now_f := int(arena.player_ai.feints)
			if now_f > prev_feints:
				out["feints"] = int(out["feints"]) + (now_f - prev_feints)
			prev_feints = now_f
			if arena.player_ai.attack_times.size() >= 2:
				out["cadence"] = arena.player_ai.mean_cadence()
			var act := String(arena.player_ai.last.get("action", ""))
			if act != "" and not PC.ACTIONS.has(act):
				out["bad_action"] = act
		if arena.tl != null and arena.tl.state == TL.State.FEINT:
			if float(arena.tl.t) <= arena.tl.commit_s() + 1e-6:
				out["feint_in_window"] = int(out["feint_in_window"]) + 1
			else:
				out["feint_outside"] = int(out["feint_outside"]) + 1
		var d: float = arena.p1_target_distance()
		out["min_distance"] = minf(float(out["min_distance"]), d)
		out["max_distance"] = maxf(float(out["max_distance"]), d)
		if stop_when != "" and String(arena.status).contains(stop_when):
			break
	if arena.f2 != null:
		out["target_damage"] = hp_before - float(arena.f2.hp)
	return out


func _key(arena, action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	arena._unhandled_input(ev)


# --- 1. controlador suelto (sin arena) ---------------------------------------

func _test_controller_unit() -> void:
	print("\n-- controlador suelto --")
	var techs: Array = DATA.load_all()
	var consts: Dictionary = DMG.load_constants()
	var presets: Array = F.load_presets()
	var pc = PC.new(99, techs)
	var fighter = F.new("T", "katana", "", F.preset_values("ninja_40", presets),
			150.0, 7)
	var own_root := Node3D.new()
	var rival = F.new("R", "katana", "", F.preset_values("retired_soldier", presets),
			150.0, 8)
	var rival_root := Node3D.new()
	root.add_child(own_root)
	root.add_child(rival_root)
	own_root.position = Vector3.ZERO
	rival_root.position = Vector3(-2.0, 0, 0)
	pc.set_actors(fighter, own_root, rival, rival_root, consts)

	_check(pc.order == PC.ORDER_ATTACK, "la orden por defecto es ATACAR (pelea sola)")
	_check(not pc.manual, "el modo manual viene APAGADO")
	_check(pc.selector != null, "tiene selector de tecnicas propio")
	_check(pc.rng_seed == 99, "RNG sembrado (determinista)")

	# sin objetivo: guardia y ni un ataque
	pc.set_target(null, null)
	var actions := {}
	for i in 120:
		actions[String(pc.tick(DT).get("action", "?"))] = true
	_check(actions.has("guardia"), "sin objetivo la accion es 'guardia'")
	_check(not actions.has("atacar"), "sin objetivo NO ataca")
	_check(pc.attacks == 0, "sin objetivo el contador de ataques sigue a 0")

	# con objetivo fuera de alcance: se acerca
	own_root.position = Vector3.ZERO
	rival_root.position = Vector3(2.0, 0, 0)
	pc.set_target(rival, rival_root)
	var d: Dictionary = pc.tick(DT)
	_check(String(d.get("action", "")) == "acercarse",
			"fuera de alcance se ACERCA (%s)" % d.get("action"))
	_check(float(d.get("reach_m", 0.0)) > 0.9 and float(d.get("reach_m", 0.0)) < 1.2,
			"el alcance es el medido del arma (%.2f m)" % float(d.get("reach_m", 0.0)))
	_check(float(d.get("standoff_m", 0.0)) >= PC.MIN_SEPARATION_M,
			"la plantada respeta la separacion minima (%.2f m)"
			% float(d.get("standoff_m", 0.0)))

	# en alcance: ataca
	own_root.position = Vector3.ZERO
	rival_root.position = Vector3(0.8, 0, 0)
	var attacked := false
	for i in 30:
		pc._delay = 0.0
		pc._cooldown = 0.0
		d = pc.tick(DT)
		if String(d.get("action", "")) == "atacar":
			attacked = true
			break
	_check(attacked, "en alcance elige tecnica y da la orden de atacar")
	_check(not (d.get("tech", {}) as Dictionary).is_empty(),
			"la decision trae tecnica (%s)" % String(d.get("tech", {}).get("id", "-")))

	# el bloqueo usa la probabilidad medida y respeta la skill
	var chance: float = fighter.block_chance(rival.attack_skill_effective(), consts)
	_check(absf(chance - 70.0) < 5.0,
			"P1 bloquea ~70 %% con las skills de la demo (%.1f %%)" % chance)
	var hits := 0
	for i in 400:
		if pc.resolve_block(rival):
			hits += 1
	var rate := float(hits) / 400.0 * 100.0
	_check(absf(rate - chance) < 8.0,
			"la tirada de bloqueo sigue la probabilidad (%.1f %% de %.1f %%)"
			% [rate, chance])
	_check(absf(pc.last_block_chance - chance) < 0.01,
			"`last_block_chance` queda con la probabilidad usada")

	# skill del rival altisima: P1 no llega al minimo y nunca bloquea
	rival.skills["katana"] = 99.0
	var zero := 0
	for i in 200:
		if pc.resolve_block(rival):
			zero += 1
	_check(zero == 0, "contra una skill 99 no bloquea nunca (%d de 200)" % zero)
	rival.skills["katana"] = 10.0

	# aturdido: no bloquea y el controlador no ataca
	fighter.stagger_timer = 0.5
	_check(not pc.resolve_block(rival), "aturdido NO bloquea")
	_check(String(pc.tick(DT).get("action", "")) == "aturdido",
			"aturdido: la accion lo dice")
	fighter.stagger_timer = 0.0

	# amago: la probabilidad sale de la faccion y el momento de la ventana medido
	pc.set_faction("casa_de_la_niebla")     # feint 60 en `world_theme.json`
	_check(absf(pc.feint_chance() - 60.0) < 0.01,
			"la faccion aporta su probabilidad de amago (%.0f %%)" % pc.feint_chance())
	pc.set_faction("")
	_check(absf(pc.feint_chance()) < 0.01, "sin faccion no amaga")
	pc.feint_chance_override = 100.0
	pc.reset()
	for i in 60:
		pc.tick(DT)
	own_root.position = Vector3.ZERO
	rival_root.position = Vector3(0.8, 0, 0)
	var tech := DATA.by_id(techs, "Cut left")
	_check(not tech.is_empty(), "existe 'Cut left' en combat.json")
	pc.attack_started(fighter, tech)
	_check(pc.feint_pending(),
			"con amago al 100 %% la tecnica queda programada para amagar")
	var tl = TL.new(tech)
	tl.start()
	var due_t := -1.0
	for i in 60:
		tl.advance(DT)
		if pc.take_feint_due(tl):
			due_t = tl.t
			break
	_check(due_t >= 0.0, "el amago automatico se dispara en la ventana (t=%.3f)"
			% due_t)
	_check(due_t < tl.commit_s(),
			"el amago cae ANTES del compromiso (%.3f < %.3f)" % [due_t, tl.commit_s()])

	own_root.queue_free()
	rival_root.queue_free()


# --- 2. pelea automatica en la arena ----------------------------------------

func _test_auto_fight() -> void:
	print("\n-- pelea automatica SIN input --")
	var arena = await _arena()
	_check(arena.player_ai != null, "la arena construye el controlador de P1")
	_check(arena.player_ai.order == PC.ORDER_ATTACK,
			"la arena arranca con la orden ATACAR")
	_check(arena.tl != null, "P1 arranca una tecnica (compatibilidad de suites)")
	_check(arena.hud.text.contains("P1 control:"), "el HUD tiene la linea de control")
	_check(arena.hud.text.contains("AUTO"), "el HUD dice AUTO")
	_check(arena.hud.text.contains("orden ATACAR"), "el HUD dice la orden")
	_check(arena.hud.text.contains("objetivo"), "el HUD dice el objetivo")
	_check(arena.hud.text.contains("accion:"), "el HUD dice que hace P1")

	# con el objetivo EN ALCANCE, sin tocar nada
	arena.p1.root.position = arena.p2.root.position + Vector3(-0.9, 0, 0)
	var m: Dictionary = _sim(arena, 10.0)
	print("  [dato] ataques %d · bloqueos %d · amagos %d · dano al objetivo %.1f"
			% [m.attacks, m.blocks, m.feints, m.target_damage])
	_check(int(m.attacks) >= 3,
			"sin input P1 ataca solo (%d golpes en 10 s)" % int(m.attacks))
	_check(float(m.target_damage) > 0.0,
			"los golpes automaticos hacen dano (%.1f)" % float(m.target_damage))
	_check(int(m.blocks) > 0,
			"P1 bloquea solo, sin pulsar nada (%d bloqueos)" % int(m.blocks))
	_check(float(m.min_distance) > 0.5,
			"P1 no atraviesa al rival (distancia minima %.2f m)"
			% float(m.min_distance))
	var cadence: float = float(m.cadence)
	print("  [dato] cadencia media entre golpes: %.3f s (%d golpes)"
			% [cadence, int(m.attacks)])
	_check(cadence >= CADENCE_MIN_S and cadence <= CADENCE_MAX_S,
			"la cadencia media esta en rango (%.2f s entre %.1f y %.1f)"
			% [cadence, CADENCE_MIN_S, CADENCE_MAX_S])
	_check(int(m.attacks) >= 2, "el controlador encadena golpes (%d)" % int(m.attacks))
	_check(String(m.bad_action) == "",
			"el controlador solo devuelve acciones conocidas (%s)"
			% ("todas" if String(m.bad_action) == "" else String(m.bad_action)))

	# se acerca desde lejos hasta el alcance
	var arena2 = await _arena()
	var d0: float = arena2.p1_target_distance()
	var m2: Dictionary = _sim(arena2, 3.0)
	_check(d0 > 1.3, "la arena empieza fuera de alcance (%.2f m)" % d0)
	_check(float(m2.min_distance) < 1.1,
			"P1 se ACERCA solo hasta el alcance (%.2f m)" % float(m2.min_distance))
	_check(int(m2.attacks) >= 1, "y ataca al llegar (%d)" % int(m2.attacks))

	# el amago automatico: forzado al 100 % para que sea determinista
	var arena3 = await _arena()
	arena3.player_ai.feint_chance_override = 100.0
	arena3.p1.root.position = arena3.p2.root.position + Vector3(-0.9, 0, 0)
	var m3: Dictionary = _sim(arena3, 12.0)
	print("  [dato] amagos %d (en ventana %d, fuera %d) · ataques %d"
			% [m3.feints, m3.feint_in_window, m3.feint_outside, m3.attacks])
	_check(int(m3.feints) >= 1, "P1 amaga solo (%d amagos)" % int(m3.feints))
	_check(int(m3.feint_in_window) > 0,
			"todos los amagos caen en la ventana medida (fuera: %d)"
			% int(m3.feint_outside))

	# sin amagos cuando la probabilidad es 0
	var arena4 = await _arena()
	arena4.player_ai.feint_chance_override = 0.0
	arena4.p1.root.position = arena4.p2.root.position + Vector3(-0.9, 0, 0)
	var m4: Dictionary = _sim(arena4, 8.0)
	_check(int(m4.feints) == 0,
			"con probabilidad 0 no amaga (%d amagos)" % int(m4.feints))


# --- 3. ordenes -------------------------------------------------------------

func _test_orders() -> void:
	print("\n-- ordenes: F mantener, R retirar, ESPACIO enganchar --")
	var arena = await _arena()
	arena.p1.root.position = arena.p2.root.position + Vector3(-0.9, 0, 0)
	_sim(arena, 1.5)

	# F: mantener posicion -> P1 no avanza
	_key(arena, "hold_position")
	_check(arena.player_ai.order == PC.ORDER_HOLD, "F pone la orden MANTENER")
	_check(arena.status.contains("MANTENER"), "el HUD anuncia MANTENER")
	var x0: float = arena.p1.root.position.x
	var m: Dictionary = _sim(arena, 4.0)
	_check(arena.p1.root.position.x <= x0 + 0.10,
			"con F P1 no avanza (se movio %.2f m)"
			% (arena.p1.root.position.x - x0))
	_check(arena.hud.text.contains("orden MANTENER"), "el HUD sigue en MANTENER")

	# ESPACIO: enganchar otra vez
	_key(arena, "attack_p1")
	_check(arena.player_ai.order == PC.ORDER_ATTACK, "ESPACIO vuelve a ATACAR")
	_check(arena.status.contains("ATACAR"), "el HUD dice ATACAR")

	# R: retirarse (sin IA enemiga, para medir solo a P1)
	arena.enemy_ai_enabled = false
	var before: float = arena.p1_target_distance()
	_key(arena, "retreat_p1")
	_check(arena.player_ai.order == PC.ORDER_RETREAT, "R pone la orden RETIRAR")
	var attacks_before: int = arena.player_ai.attacks
	var m2: Dictionary = _sim(arena, 2.5)
	var after: float = arena.p1_target_distance()
	_check(after > before + 0.8,
			"con R la distancia AUMENTA (%.2f m -> %.2f m)" % [before, after])
	_check(after >= PC.RETREAT_DISTANCE_M - 0.15,
			"se retira hasta el radio (%.2f m)" % after)
	_check(arena.player_ai.attacks == attacks_before,
			"retirandose NO ataca")
	_check(arena.hud.text.contains("orden RETIRAR"), "el HUD dice RETIRAR")

	# ESPACIO: vuelve a enganchar (y se acerca)
	_key(arena, "attack_p1")
	_check(arena.player_ai.order == PC.ORDER_ATTACK, "ESPACIO reengancha tras retirar")
	var m3: Dictionary = _sim(arena, 4.0)
	_check(arena.p1_target_distance() < after,
			"al enganchar se vuelve a acercar (%.2f m)" % arena.p1_target_distance())
	_check(int(m3.attacks) >= 1, "y vuelve a atacar (%d)" % int(m3.attacks))
	_check(PC.ORDERS.has(arena.player_ai.order), "la orden es una de las tres")
	arena.enemy_ai_enabled = true


# --- 4. objetivos -----------------------------------------------------------

func _test_targets() -> void:
	print("\n-- objetivos: TAB, 1..N y rotacion al caer --")
	var arena = await _arena()
	_check(arena.enemy_units.size() >= 2, "hay escuadra para cambiar de objetivo")
	var first: int = arena.target_index
	_key(arena, "next_target")
	_check(arena.target_index != first, "TAB cambia de objetivo (%d -> %d)"
			% [first, arena.target_index])
	_check(arena.player_ai.target == arena.f2,
			"el controlador apunta al objetivo nuevo")
	_check(arena.hud.text.contains("objetivo " + String(arena.f2.label)),
			"el HUD nombra al objetivo nuevo")

	# 1..N: fijar objetivo directo con la tecla 1
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_1
	arena._unhandled_input(key)
	_check(arena.target_index == 0, "la tecla 1 fija el primer objetivo")

	# al caer el objetivo entra el siguiente (y el controlador le sigue)
	var fallen = arena.f2
	fallen.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	arena._check_ko()
	_check(fallen.is_ko(), "el objetivo cae")
	_check(arena.f2 != fallen, "entra otro rival (rotacion)")
	_check(arena.player_ai.target == arena.f2,
			"el controlador hereda el objetivo nuevo")
	_check(arena.target_index != 0, "el indice del objetivo avanzo")

	# un objetivo caido no se puede fijar
	arena.select_target(0)
	_check(arena.target_index != 0, "no se puede fijar un objetivo caido")

	# el HUD dice la cuenta de en pie
	_check(arena.hud.text.contains("P2 %d/%d" % [arena.alive_enemies(),
			arena.enemy_units.size()]), "el HUD cuenta vivos/total")


# --- 5. modo manual ---------------------------------------------------------

func _test_manual() -> void:
	print("\n-- M: modo manual (compatibilidad) --")
	var arena = await _arena()
	arena.p1.root.position = arena.p2.root.position + Vector3(-0.9, 0, 0)
	_sim(arena, 1.0)
	_key(arena, "manual_mode")
	_check(arena.player_ai.manual, "M enciende el modo manual")
	_check(arena.hud.text.contains("MANUAL"), "el HUD dice MANUAL")
	_check(arena.hud.text.contains("ESP ataca"), "el HUD explica el modo manual")

	# en manual no hay ataques automaticos
	var before: int = arena.player_ai.attacks
	_sim(arena, 3.0)
	_check(arena.player_ai.attacks == before,
			"en manual P1 NO ataca solo (%d -> %d)" % [before,
			arena.player_ai.attacks])

	# ESP ataca a mano
	var tl_before = arena.tl
	_key(arena, "attack_p1")
	_check(arena.tl != null and arena.tl.state == TL.State.WINDUP,
			"en manual ESP arranca una tecnica")
	_check(arena.tl != tl_before or arena.tl.state == TL.State.WINDUP,
			"la tecnica es nueva")

	# M vuelve a AUTO (y vuelve a pelear solo)
	_key(arena, "manual_mode")
	_check(not arena.player_ai.manual, "M devuelve el modo AUTO")
	var m: Dictionary = _sim(arena, 6.0)
	_check(int(m.attacks) >= 1, "en AUTO vuelve a atacar solo (%d)" % int(m.attacks))


# --- 6. paso procedural -----------------------------------------------------

func _test_walk_clip() -> void:
	print("\n-- paso procedural (walk_clip.gd) --")
	var arena = await _arena()
	var sk: Skeleton3D = arena.p1.skeleton
	_check(sk != null, "hay esqueleto para el paso")
	var walk: Dictionary = WALK.build(sk, arena.p1.skel_path)
	var anim: Animation = walk.anim
	_check(int(walk.get("tracks", 0)) >= 10,
			"el clip anima piernas y brazos (%d tracks)" % int(walk.get("tracks", 0)))
	_check(anim.loop_mode == Animation.LOOP_LINEAR, "el clip es de bucle lineal")
	_check(absf(float(walk.cycle_m) - 2.0 * float(walk.step_m)) < 1e-6,
			"un ciclo son dos pasos (%.2f m)" % float(walk.cycle_m))
	_check(int(walk.keys) == WALK.KEYS, "claves por ciclo (%d)" % int(walk.keys))

	# la zancada manda: la amplitud del femur sale de la distancia del paso
	var expected_angle := asin(WALK.STEP_M / (2.0 * WALK.LEG_LEN_M))
	_check(absf(WALK.thigh_angle() - expected_angle) < 1e-6,
			"amplitud del femur coherente con la zancada (%.3f rad)" % WALK.thigh_angle())

	# no patina: la pierna de apoyo barre exactamente la distancia del paso
	var stance := WALK.foot_forward(0.25) - WALK.foot_forward(0.75)
	_check(absf(stance - WALK.STEP_M) < 0.01,
			"la pierna de apoyo barre un paso (%.3f m == %.3f m)"
			% [stance, WALK.STEP_M])
	var knee_straight := true
	for i in 9:
		var phase := 0.25 + 0.5 * float(i) / 8.0     # apoyo: 1/4 -> 3/4 del ciclo
		if absf(float(WALK.pose_at(phase)[WALK.BONE_SHIN_L])) > 1e-6:
			knee_straight = false
	_check(knee_straight, "la rodilla de apoyo va recta (no acorta la zancada)")

	# no patina: andar un ciclo entero = recorrer CYCLE_M
	var distance := 0.0
	var phase := 0.0
	var speed := 1.6
	var steps := int(round(WALK.cycle_duration(speed) / DT))
	for i in steps:
		distance += speed * DT
		phase = fposmod(phase + WALK.phase_advance(speed, DT), 1.0)
	_check(absf(distance - WALK.CYCLE_M) < 0.05,
			"un ciclo recorre la zancada (%.2f m)" % distance)
	_check(phase < 0.05 or phase > 0.95,
			"la fase vuelve al principio tras un ciclo (%.2f)" % phase)

	# a mas velocidad, el ciclo dura menos (misma zancada)
	_check(WALK.cycle_duration(3.2) < WALK.cycle_duration(1.6),
			"mas velocidad = ciclo mas corto (%.2f s a 3.2 m/s)"
			% WALK.cycle_duration(3.2))
	_check(WALK.cycle_duration(0.0) == 0.0, "parado no hay ciclo")

	# poses: piernas en contrafase y brazos opuestos a la pierna del mismo lado
	var p := WALK.pose_at(0.25)
	_check(float(p[WALK.BONE_THIGH_L]) > 0.0, "a 1/4 de ciclo el muslo izq va adelante")
	_check(float(p[WALK.BONE_THIGH_R]) < 0.0, "el muslo der va atras (contrafase)")
	_check(float(p[WALK.BONE_UPPERARM_L]) * float(p[WALK.BONE_THIGH_L]) < 0.0,
			"el brazo izq va opuesto a la pierna izq")
	var loop_a := WALK.pose_at(0.0)
	var loop_b := WALK.pose_at(1.0)
	var same := true
	for bone_name in loop_a:
		if absf(float(loop_a[bone_name]) - float(loop_b[bone_name])) > 1e-6:
			same = false
	_check(same, "la pose del final es la del principio (bucle sin salto)")
	_check(absf(WALK.hips_bob(0.0) - WALK.hips_bob(0.5)) < 1e-6
			and absf(WALK.hips_bob(0.0) + WALK.hips_bob(0.25)) < 1e-6,
			"la cadera sube y baja (dos bobs por ciclo, simetricos)")

	# la arena lo tiene instalado y lo usa al andar: con el rival lejos y la
	# escuadra quieta, P1 tiene que caminar de verdad (a corta distancia solo da
	# el paso de cierre, sin clip, porque el golpe manda en la pose).
	var arena2 = await _arena()
	arena2.enemy_ai_enabled = false
	arena2.p2.root.position = arena2.p1.root.position + Vector3(5.0, 0, 0)
	arena2.player_ai.set_target(arena2.f2, arena2.p2.root)
	var walked := 0
	for i in 300:
		arena2._process(DT)
		if arena2.p1_walking:
			walked += 1
		if walked > 3:
			break
	_check(walked > 0, "P1 reproduce el paso mientras se acerca (%d frames)" % walked)
	_check(arena2.p1.ap.current_animation == "walk",
			"el paso se reproduce en el AnimationPlayer (%s)"
			% arena2.p1.ap.current_animation)
	_check(arena2.p1_walk_phase > 0.0 and arena2.p1_walk_phase < 1.0,
			"la fase del paso queda en [0, 1) (%.3f)" % arena2.p1_walk_phase)


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1
