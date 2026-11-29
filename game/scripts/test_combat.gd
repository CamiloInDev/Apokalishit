extends MainLoop
## Test headless de la maquina de estados de combate.
##
##   godot --headless --path game -s scripts/test_combat.gd
##
## Valida contra los tiempos MEDIDOS en Kenshi (combat.json):
##   - golpe libre: hesitate, impacto, fin
##   - golpe bloqueado: clash antes del impacto
##   - cancelacion: ventana cancel_after_s
##   - combo: dos impactos
##   - eventos: al tiempo exacto

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const SEL := preload("res://scripts/technique_selector.gd")

const STEP := 1.0 / 240.0
const TOL := 1.5 / 240.0

var failures := 0
var done := false


func _initialize() -> void:
	var techs: Array = DATA.load_all()
	print("tecnicas cargadas: %d" % techs.size())
	if techs.is_empty():
		_fail("sin datos: combat.json no cargado")
		_end()
		return

	test_free_hit(techs)
	test_blocked(techs)
	test_cancel(techs)
	test_combo(techs)
	test_events(techs)
	test_selector(techs)
	_end()


func _process(_delta: float) -> bool:
	return done


func _end() -> void:
	done = true
	if failures == 0:
		print("\n== TODO OK ==")
	else:
		print("\n== FALLOS: %d ==" % failures)


func _check(label: String, got: float, want: float) -> void:
	var ok := absf(got - want) <= TOL
	print("  [%s] %-28s got=%-7.3f want=%-7.3f" % ["OK" if ok else "XX", label, got, want])
	if not ok:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1


func _check_true(label: String, cond: bool) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func run(tl, blocked_from_start := false) -> Dictionary:
	var log := {
		"hesitate": -1.0, "impacts": [], "clash": -1.0, "finish": -1.0,
		"events": [], "cancel_signals": 0,
	}
	tl.hesitate_reached.connect(func(): log.hesitate = tl.t)
	tl.impact.connect(func(i): log.impacts.append(tl.t))
	tl.clash.connect(func(): log.clash = tl.t)
	tl.finished.connect(func(): log.finish = tl.t)
	tl.event_fired.connect(func(n): log.events.append([n, tl.t]))
	tl.cancel_available.connect(func(): log.cancel_signals += 1)
	tl.start()
	if blocked_from_start:
		tl.blocked = true
	var guard := 0
	while tl.state != TL.State.DONE and tl.state != TL.State.CLASHED and guard < 100000:
		tl.advance(STEP)
		guard += 1
	return log


func test_free_hit(techs: Array) -> void:
	print("\n-- golpe libre (Cut left) --")
	var tech := DATA.by_id(techs, "Cut left")
	if tech.is_empty():
		_fail("tecnica 'Cut left' no existe")
		return
	var log := run(TL.new(tech))
	var p: Dictionary = tech.phases
	_check("hesitate", log.hesitate, p.hesitate_s)
	_check("impacto", log.impacts[0] if log.impacts.size() > 0 else -1.0, p.impact_s)
	_check("fin (playback)", log.finish, float(tech.playback_s))
	if log.impacts.size() != 1:
		_fail("debe haber 1 impacto, hubo %d" % log.impacts.size())


func test_blocked(techs: Array) -> void:
	print("\n-- golpe bloqueado (Cut left) --")
	var tech := DATA.by_id(techs, "Cut left")
	var log := run(TL.new(tech), true)
	var p: Dictionary = tech.phases
	_check("clash", log.clash, p.clash_s)
	_check("fin == clash", log.finish, log.clash)
	if log.impacts.size() != 0:
		_fail("bloqueado no debe impactar, impacto %d veces" % log.impacts.size())


func test_cancel(techs: Array) -> void:
	print("\n-- cancelacion (Cut left) --")
	var tech := DATA.by_id(techs, "Cut left")
	var tl := TL.new(tech)
	tl.start()
	var p: Dictionary = tech.phases
	var guard := 0
	# antes de la ventana: no se puede
	while tl.t < p.cancel_after_s - 0.1 and guard < 20000:
		tl.advance(STEP)
		guard += 1
	if tl.can_cancel():
		_fail("cancel antes de la ventana devolvio true")
	else:
		print("  [OK] antes de cancel_after_s no se puede cancelar")
	# dentro de la ventana (antes de que el golpe termine): si
	guard = 0
	while tl.t < p.cancel_after_s + 0.01 \
			and tl.state not in [TL.State.DONE, TL.State.CLASHED] \
			and guard < 20000:
		tl.advance(STEP)
		guard += 1
	if tl.state in [TL.State.DONE, TL.State.CLASHED]:
		print("  [--] el golpe termino antes de abrir la ventana (valido)")
	elif tl.can_cancel():
		print("  [OK] tras cancel_after_s (t=%.3f) se puede cancelar" % tl.t)
	else:
		_fail("cancel dentro de la ventana devolvio false (t=%.3f)" % tl.t)


func test_combo(techs: Array) -> void:
	print("\n-- combo de 2 golpes (Downward combo) --")
	var tech := DATA.by_id(techs, "Downward combo")
	if tech.is_empty():
		_fail("tecnica 'Downward combo' no existe")
		return
	var log := run(TL.new(tech))
	var p: Dictionary = tech.phases
	if log.impacts.size() != int(tech.combo_hits):
		_fail("combo debe dar %d impactos, dio %d" % [int(tech.combo_hits), log.impacts.size()])
		return
	_check("impacto 1", log.impacts[0], p.impact_s)
	_check("impacto 2", log.impacts[1], p.impact2_s)


func test_events(techs: Array) -> void:
	print("\n-- eventos temporizados (Cut left) --")
	var tech := DATA.by_id(techs, "Cut left")
	var log := run(TL.new(tech))
	if log.events.is_empty():
		_fail("no se disparo ningun evento")
		return
	var ev: Dictionary = tech.events[0]
	_check("evento '%s'" % ev.name, log.events[0][1], ev.time_s)

func test_selector(techs: Array) -> void:
	print("\n-- selector por pesos (katanas) --")
	var sel := SEL.new(techs, 4242)
	var cands := sel.candidates("katanas", 1.8, 50.0)
	_check_true("hay candidatas para katanas (%d)" % cands.size(), cands.size() > 0)

	var all_katana := true
	for t in cands:
		if not Array(t.get("weapons", [])).has("katanas"):
			all_katana = false
	_check_true("todas las candidatas son de katanas", all_katana)

	var n := 3000
	var counts := {}
	for i in n:
		var t: Dictionary = sel.pick("katanas", 1.8, 50.0)
		var id: String = t.get("id", "?")
		counts[id] = counts.get(id, 0) + 1

	var total := 0.0
	for t in cands:
		total += float(t.get("chance", 1.0))
	var max_dev := 0.0
	for t in cands:
		var expected := float(t.get("chance", 1.0)) / total
		var observed := float(counts.get(t.get("id", ""), 0)) / float(n)
		max_dev = maxf(max_dev, absf(observed - expected))
	print("  candidatas=%d  desviacion maxima=%.3f" % [cands.size(), max_dev])
	_check_true("distribucion proporcional a chance (<0.05)", max_dev < 0.05)

	var none := sel.candidates("katanas", 1.8, 5000.0)
	_check_true("skill fuera de rango deja 0 candidatas", none.is_empty())
