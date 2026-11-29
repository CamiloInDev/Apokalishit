extends SceneTree
## Test headless del amago (feint) y de su separacion de la cancelacion.
##
##   godot --headless --path game -s scripts/test_feint.gd
##
## Comprueba INVARIANTES sobre los tiempos MEDIDOS de `combat.json`:
##   - la ventana de amago es `[0, hesitate_s)` y coincide con el dato en las 44
##     tecnicas (el `acceptable end time` NO es la ventana: cae despues)
##   - amagar dentro de la ventana no emite `impact` y congela el reloj
##   - pasado el compromiso `feint()` devuelve false y el golpe sigue hasta su
##     impacto
##   - el estado FEINT no se puede repetir y es distinto de CANCELLED
##   - un amago hace 0 de dano (unitario y a traves de la arena)

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const DMG := preload("res://scripts/damage.gd")
const F := preload("res://scripts/fighter.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

const STEP := 1.0 / 240.0
const TOL := 1.5 / 240.0


## Selector fijo para que la arena use una tecnica concreta en el test.
class FixedSelector:
	var tech: Dictionary

	func _init(t: Dictionary) -> void:
		tech = t

	func pick(_weapon: String, _distance: float, _skill: float) -> Dictionary:
		return tech


var failures := 0
var techs: Array
var consts: Dictionary
var weapons: Array


func _initialize() -> void:
	print("== amago (feint) ==")
	techs = DATA.load_all()
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	if techs.is_empty() or consts.is_empty() or weapons.is_empty():
		_fail("no cargan combat.json / constants.json / weapons.json")
		quit(1)
		return
	await process_frame
	_test_window_matches_data()
	_test_feint_inside_window()
	_test_feint_too_late()
	_test_no_repeat()
	_test_cancel_is_another_state()
	_test_zero_damage()
	await _test_arena_feint()
	if failures == 0:
		print("\n== AMAGO OK ==")
	else:
		print("\n== FALLOS AMAGO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


## Avanza el reloj hasta `target` (sin pasarse del compromiso si se pide antes).
func _run_until(tl, target: float) -> void:
	var guard := 0
	while tl.t < target and tl.state not in [TL.State.DONE, TL.State.CLASHED,
			TL.State.FEINT, TL.State.CANCELLED] and guard < 100000:
		tl.advance(STEP)
		guard += 1


func _test_window_matches_data() -> void:
	print("\n-- ventana de amago contra combat.json --")
	var bad_window := []
	var bad_cancel := []
	var playable := 0
	for t in techs:
		var tl = TL.new(t)
		var p: Dictionary = t.phases
		var w: Vector2 = tl.feint_window()
		if absf(w.x) > TOL or absf(w.y - float(p.hesitate_s)) > TOL:
			bad_window.append(String(t.id))
		# el `acceptable end time` NO sirve de ventana de amago: siempre es posterior
		if float(p.cancel_after_s) <= float(p.hesitate_s):
			bad_cancel.append(String(t.id))
		if float(p.hesitate_s) >= 0.10:
			playable += 1
	_check(bad_window.is_empty(), "las 44 ventanas acaban en hesitate_s: %s"
			% ("todas" if bad_window.is_empty() else ", ".join(bad_window)))
	_check(bad_cancel.is_empty(),
			"en las 44 cancel_after_s es POSTERIOR a hesitate_s (no es el amago): %s"
			% ("todas" if bad_cancel.is_empty() else ", ".join(bad_cancel)))
	_check(playable >= 20,
			"al menos 20 tecnicas con ventana >= 0.10 s (%d de %d)" % [playable, techs.size()])

	var cut := DATA.by_id(techs, "Cut left")
	var tl2 = TL.new(cut)
	_check_eq(tl2.commit_s(), float(cut.phases.hesitate_s),
			"commit_s = hesitate_s de Cut left")
	tl2.start()
	_check(tl2.can_feint(), "en t=0 (recien empezada) se puede amagar")
	_check_eq(tl2.feint_window().x, 0.0, "la ventana empieza en t=0 (inicio del windup)")


func _test_feint_inside_window() -> void:
	print("\n-- amago dentro de la ventana --")
	var tech := DATA.by_id(techs, "Cut left")
	var tl = TL.new(tech)
	var log := {"impacts": 0, "clash": 0, "finished": 0, "feinted": 0, "phases": []}
	tl.impact.connect(func(_i): log.impacts += 1)
	tl.clash.connect(func(): log.clash += 1)
	tl.finished.connect(func(): log.finished += 1)
	tl.feinted.connect(func(): log.feinted += 1)
	tl.phase_changed.connect(func(ph): log.phases.append(ph))
	tl.start()

	_run_until(tl, float(tech.phases.hesitate_s) - 0.02)
	_check(tl.state == TL.State.WINDUP, "todavia en windup antes del compromiso")
	_check(tl.can_feint(), "can_feint() cierto dentro de la ventana")
	var ok: bool = tl.feint()
	_check(ok, "feint() devuelve true dentro de la ventana")
	_check(tl.state == TL.State.FEINT, "el estado pasa a FEINT")
	_check_eq(float(log.impacts), 0.0, "un amago no emite impact")
	_check(String(log.phases[-1]) == "feint", "la fase emitida es 'feint'")
	_check_eq(float(log.finished), 1.0, "el amago cierra la tecnica (finished)")

	# el reloj queda congelado: por mucho que se avance, no hay impacto ni t
	var t_frozen: float = tl.t
	for i in 600:
		tl.advance(STEP)
	_check_eq(tl.t, t_frozen, "tras el amago el reloj no avanza")
	_check_eq(float(log.impacts), 0.0, "2.5 s despues del amago sigue sin impacto")
	_check_eq(float(log.clash), 0.0, "un amago no provoca clash")


func _test_feint_too_late() -> void:
	print("\n-- C fuera de la ventana (comprometido) --")
	var tech := DATA.by_id(techs, "Cut left")
	var tl = TL.new(tech)
	var counter := {"impacts": 0}
	tl.impact.connect(func(_i): counter.impacts += 1)
	tl.start()
	_run_until(tl, float(tech.phases.hesitate_s) + 0.01)
	_check(tl.state == TL.State.SWING, "pasado hesitate_s el estado es SWING")
	_check(not tl.can_feint(), "can_feint() falso tras el compromiso")
	var ok: bool = tl.feint()
	_check(not ok, "feint() devuelve false tras el compromiso")
	_check(tl.state == TL.State.SWING, "el estado NO cambia: la tecnica sigue")
	_run_until(tl, float(tech.phases.impact_s) + 0.01)
	_check_eq(float(counter.impacts), 1.0, "el golpe sigue y emite su impacto")
	_run_until(tl, float(tech.playback_s) + 0.1)
	_check(tl.state == TL.State.DONE, "la tecnica termina normalmente (DONE)")


func _test_no_repeat() -> void:
	print("\n-- el amago no se repite --")
	var tech := DATA.by_id(techs, "Downward cut")
	var tl = TL.new(tech)
	var counter := {"feints": 0}
	tl.feinted.connect(func(): counter.feints += 1)
	tl.start()
	_check(tl.feint(), "primer amago aceptado")
	tl.advance(STEP)
	var later := 0
	for i in 20:
		if tl.feint():
			later += 1
	_check_eq(float(later), 0.0, "20 intentos mas de feint() devuelven false")
	_check(tl.state == TL.State.FEINT, "el estado sigue siendo FEINT")
	_check_eq(float(counter.feints), 1.0, "solo se emitio un feinted")


func _test_cancel_is_another_state() -> void:
	print("\n-- CANCELLED es distinto de FEINT --")
	var tech := DATA.by_id(techs, "Cut left")
	var tl = TL.new(tech)
	tl.start()
	_check(not tl.cancel(), "cancel() false antes de cancel_after_s")
	_check(not tl.can_cancel(), "can_cancel() false antes de cancel_after_s")
	_run_until(tl, float(tech.phases.cancel_after_s) + 0.001)
	_check(tl.can_cancel(), "can_cancel() cierto en la ventana de acceptable end time")
	_check(tl.cancel(), "cancel() acepta dentro de su ventana")
	_check(tl.state == TL.State.CANCELLED, "el estado pasa a CANCELLED")
	_check(tl.state != TL.State.FEINT, "CANCELLED no es FEINT")
	_check(not tl.feint(), "tras cancelar no se puede amagar")

	# un amago tambien cierra la puerta a la cancelacion
	var tl2 = TL.new(tech)
	tl2.start()
	tl2.feint()
	_check(not tl2.can_cancel(), "tras un amago ya no hay ventana de cancelacion")


func _test_zero_damage() -> void:
	print("\n-- el amago hace 0 de dano --")
	var presets := F.load_presets()
	var f1 = F.new("P1", "katana", "", F.preset_values("ninja_40", presets), 100.0, 11)
	var f2 = F.new("P2", "katana", "armoured_rags",
			F.preset_values("retired_soldier", presets), 100.0, 22)
	var tech := DATA.by_id(techs, "Cut left")

	# mismo cableado que la arena: el impacto aplica Damage.hit al rival
	var tl = TL.new(tech)
	tl.impact.connect(func(_i):
		f2.take_hit(DMG.hit(f1.weapon, f2.armor_for("chest"), "chest", f1.attack_skill(), consts)))
	tl.start()
	_run_until(tl, float(tech.phases.hesitate_s) - 0.02)
	tl.feint()
	for i in 300:
		tl.advance(STEP)
	_check_eq(f2.hp, f2.max_hp, "vida del rival intacta tras el amago")
	_check(f2.last_damage.is_empty(), "el rival no registro ningun golpe")
	_check(f2.block_chance(f1.attack_skill(), consts) > 0.0,
			"control: el rival habria podido bloquear (no es un caso degenerado)")

	# control: la misma tecnica sin amagar SI baja la vida
	var tl_ok = TL.new(tech)
	tl_ok.impact.connect(func(_i):
		f2.take_hit(DMG.hit(f1.weapon, f2.armor_for("chest"), "chest", f1.attack_skill(), consts)))
	tl_ok.start()
	_run_until(tl_ok, float(tech.playback_s) + 0.1)
	_check(f2.hp < f2.max_hp, "control: sin amago el mismo golpe si hace dano")


func _test_arena_feint() -> void:
	print("\n-- la arena amaga (integracion) --")
	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	if arena.tl == null:
		_fail("la arena no arranco su tecnica")
		return
	var tech := DATA.by_id(techs, "Cut left")
	arena.selector = FixedSelector.new(tech)
	arena.p2_block = false
	arena.f2.reset()
	arena.f2.skills["defence"] = 1.0     # 0 % de bloqueo: si golpea, se nota
	arena._new_attack()
	_check(arena.tl != null and String(arena.tl.tech.id) == "Cut left",
			"la arena usa la tecnica fijada (Cut left)")
	_check(arena.try_feint(), "try_feint() acepta dentro de la ventana")
	_check(arena.tl.state == TL.State.FEINT, "la arena queda en FEINT")
	_check(arena.status.contains("AMAGO"), "el HUD dice AMAGO (%s)" % arena.status)
	_check_eq(arena.f2.hp, arena.f2.max_hp, "el rival no recibe dano con el amago")

	# pasan frames con la recuperacion larga: sigue sin impacto ni dano
	arena.feint_timer = 10.0
	for i in 60:
		await process_frame
	_check_eq(arena.f2.hp, arena.f2.max_hp, "60 frames despues sigue sin dano")
	_check(arena.tl != null and arena.tl.state == TL.State.FEINT,
			"el amago sigue vivo durante su recuperacion")

	# al agotarse la recuperacion la tecnica se libera y el reloj es 0
	arena.feint_timer = 0.0
	await process_frame
	_check(arena.tl == null, "al acabar la recuperacion se libera la tecnica")
	_check_eq(arena.feint_timer, 0.0, "el temporizador de amago queda a 0")

	# comprometido: C ya no aborta y el golpe sigue
	arena._new_attack()
	arena.tl.advance(arena.tl.commit_s() + 0.01)
	_check(arena.tl.state == TL.State.SWING, "la tecnica de la arena esta en SWING")
	_check(not arena.try_feint(), "try_feint() rechaza fuera de la ventana")
	_check(arena.tl.state == TL.State.SWING, "la arena no aborta: el golpe sigue")
	_check(arena.status.contains("sin amago"), "el HUD avisa de que no se amago (%s)"
			% arena.status)


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _check_eq(got: float, want: float, label: String) -> void:
	_check(absf(got - want) <= TOL, "%s (%.3f)" % [label, got])


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
