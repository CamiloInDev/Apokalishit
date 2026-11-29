extends MainLoop
## Test headless del RETIMING (paso 1 de M0).
##
##   godot --headless --path game -s scripts/test_retiming.gd
##
## Que valida:
##   - el mapa piecewise-linear (marcas exactas, interpolacion, sujecion)
##   - marcas invalidas -> Retimer.is_valid() == false sin romper
##   - retime_animation: copia, tiempos remapeados, recorte y length
##   - todas las tecnicas de combat.json producen un clip valido y monotono
##   - el clip de golpe cae en hesitate/impact/playback medidos
##   - coherencia con AttackTimeline (la pose en t es la del impacto medido)

const RT := preload("res://scripts/retiming.gd")
const SWING := preload("res://scripts/swing_clip.gd")
const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.002
const POSE_TOL := 0.02

var failures := 0
var done := false


func _initialize() -> void:
	print("== retiming ==")
	test_identity()
	test_marks_and_interpolation()
	test_clamping()
	test_invalid_marks()
	test_retime_animation_basic()
	test_retime_keeps_order_when_dst_exceeds_src()
	test_retime_animation_truncates()
	test_technique_with_recovery()
	test_all_techniques()
	test_clip_lands_on_measured_times()
	test_timeline_agrees_with_clip()
	_end()


func _process(_delta: float) -> bool:
	return done


func _end() -> void:
	done = true
	if failures == 0:
		print("\n== RETIMING OK ==")
	else:
		print("\n== FALLOS RETIMING: %d ==" % failures)


func _check(label: String, got: float, want: float, tol: float = TOL) -> void:
	var ok := absf(got - want) <= tol
	print("  [%s] %-30s got=%-8.4f want=%-8.4f" % ["OK" if ok else "XX", label, got, want])
	if not ok:
		failures += 1


func _check_true(label: String, cond: bool) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1


func test_identity() -> void:
	print("\n-- mapa identidad --")
	var r := RT.new([0.0, 0.5, 1.0], [0.0, 0.5, 1.0])
	_check_true("valido", r.is_valid())
	_check("map(0.25)", r.map(0.25), 0.25)
	_check("map(0.75)", r.map(0.75), 0.75)
	_check("duracion", r.duration(), 1.0)


func test_marks_and_interpolation() -> void:
	print("\n-- marcas exactas + interpolacion --")
	var r := RT.new([0.0, 0.4, 0.65], [0.0, 0.344, 0.688])
	_check_true("valido", r.is_valid())
	_check("src 0.40 -> 0.344", r.map(0.40), 0.344)
	_check("src 0.65 -> 0.688", r.map(0.65), 0.688)
	# 0.20 esta a mitad del primer tramo
	_check("mitad windup", r.map(0.20), 0.172)
	# 0.525 esta a mitad del segundo tramo (0.4..0.65)
	_check("mitad swing", r.map(0.525), 0.516)
	_check("duracion", r.duration(), 0.688)


func test_clamping() -> void:
	print("\n-- sujecion fuera de rango --")
	var r := RT.new([0.5, 1.0], [0.2, 0.9])
	_check("antes del inicio", r.map(0.0), 0.2)
	_check("despues del final", r.map(99.0), 0.9)


func test_invalid_marks() -> void:
	print("\n-- marcas invalidas --")
	var r1 := RT.new([0.0, 1.0], [0.0])
	_check_true("longitudes distintas -> invalido", not r1.is_valid())
	var r2 := RT.new([0.0, 0.5, 0.4], [0.0, 0.3, 0.6])
	_check_true("src no creciente -> invalido", not r2.is_valid())
	var r3 := RT.new([0.0, 1.0], [0.5, 0.2])
	_check_true("dst no creciente -> invalido", not r3.is_valid())
	_check("fallback no rompe", r3.map(0.5), 0.5)


func _anim_with_keys(times: Array) -> Animation:
	var a := Animation.new()
	a.length = float(times[times.size() - 1])
	var ti := a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(ti, NodePath("X:y"))
	for t in times:
		a.track_insert_key(ti, float(t), 1.0)
	return a


func _key_times(a: Animation) -> Array:
	var out := []
	for k in a.track_get_key_count(0):
		out.append(a.track_get_key_time(0, k))
	return out


func test_retime_animation_basic() -> void:
	print("\n-- retime_animation: claves y copia --")
	var src := _anim_with_keys([0.0, 0.4, 0.65])
	var r := RT.new([0.0, 0.4, 0.65], [0.0, 0.344, 0.688])
	var out := r.retime_animation(src)
	var times := _key_times(out)
	_check("clave 1", float(times[1]), 0.344)
	_check("clave 2", float(times[2]), 0.688)
	_check("length", out.length, 0.688)
	_check_true("loop NONE", out.loop_mode == Animation.LOOP_NONE)
	# el original no se toca
	var orig := _key_times(src)
	_check("original intacto (clave 2)", float(orig[2]), 0.65)
	_check("original intacto (length)", src.length, 0.65)


func test_retime_keeps_order_when_dst_exceeds_src() -> void:
	print("\n-- regresion: destino posterior a la clave siguiente --")
	# Impacto medido de 1.133 s sobre un clip de origen de 1 s: la clave del
	# impacto (0.65 -> 1.133) queda DESPUES de la clave de recuperacion sin
	# remapear (1.0). `track_set_key_time` reordena el track y corrompia el clip
	# (quedaba 0 / 0.013 / 1.0 / 1.5). Debe quedar 0 / 0.013 / 1.133 / 1.5.
	var src := _anim_with_keys([0.0, 0.4, 0.65, 1.0])
	var r := RT.new([0.0, 0.4, 0.65, 1.0], [0.0, 0.013, 1.133, 1.5])
	var out := r.retime_animation(src)
	var times := _key_times(out)
	_check_true("4 claves conservadas (%d)" % times.size(), times.size() == 4)
	_check("clave impacto", float(times[2]), 1.133)
	_check("clave recuperacion", float(times[3]), 1.5)
	_check("length = playback", out.length, 1.5)


func test_retime_animation_truncates() -> void:
	print("\n-- retime_animation: recorte tras el ultimo src_mark --")
	var src := _anim_with_keys([0.0, 0.9, 2.0])
	var r := RT.new([0.0, 1.0], [0.0, 0.5])
	var out := r.retime_animation(src)
	var times := _key_times(out)
	_check_true("se descarto la clave fuera del clip (2 claves)", times.size() == 2)
	_check("clave dentro remapeada", float(times[1]), 0.45)
	_check("length = duracion destino", out.length, 0.5)


func test_technique_with_recovery() -> void:
	print("\n-- tecnica con recuperacion (Downward cut) --")
	var techs: Array = DATA.load_all()
	var tech := DATA.by_id(techs, "Downward cut")
	if tech.is_empty():
		_fail("falta 'Downward cut'")
		return
	var p: Dictionary = tech.phases
	_check_true("playback > impact (tiene recuperacion)", float(tech.playback_s) > float(p.impact_s))
	var clip := SWING.build(tech)
	_check_true("retimer valido", clip.valid)
	var times := _key_times(clip.anim)
	_check_true("conserva 4 claves", times.size() == 4)
	_check("raised -> hesitate", float(times[1]), float(p.hesitate_s))
	_check("struck -> impact", float(times[2]), float(p.impact_s))
	_check("rest -> playback", float(times[3]), float(tech.playback_s))


func test_all_techniques() -> void:
	print("\n-- las 44 tecnicas producen clip valido --")
	var techs: Array = DATA.load_all()
	var bad := 0
	var bad_mono := 0
	var bad_len := 0
	for tech in techs:
		var clip := SWING.build(tech)
		if not clip.valid or clip.anim == null:
			bad += 1
			continue
		if clip.anim.get_track_count() < 2:
			bad_len += 1
			continue
		for ti in clip.anim.get_track_count():
			var prev := -INF
			for k in clip.anim.track_get_key_count(ti):
				var t: float = clip.anim.track_get_key_time(ti, k)
				if t <= prev:
					bad_mono += 1
					break
				prev = t
		var want := float(tech.playback_s)
		if absf(clip.anim.length - want) > TOL:
			bad_len += 1
	print("  tecnicas=%d  invalidas=%d  no-monotonas=%d  longitud_mal=%d"
			% [techs.size(), bad, bad_mono, bad_len])
	_check_true("todas validas", bad == 0)
	_check_true("claves monotonas", bad_mono == 0)
	_check_true("length == playback_s medido", bad_len == 0)


func test_clip_lands_on_measured_times() -> void:
	print("\n-- clip (Cut left): poses en los tiempos medidos --")
	var techs: Array = DATA.load_all()
	var tech := DATA.by_id(techs, "Cut left")
	if tech.is_empty():
		_fail("falta 'Cut left'")
		return
	var p: Dictionary = tech.phases
	var clip := SWING.build(tech)
	_check_true("valido", clip.valid)
	_check("duracion == impact", clip.duration, float(p.impact_s))
	var t0: Dictionary = SWING.sample(clip.anim, 0.0)
	_check("pose inicial = rest", t0.shoulder_x, SWING.REST_X, POSE_TOL)
	var th: Dictionary = SWING.sample(clip.anim, float(p.hesitate_s))
	_check("pose en hesitate = raised", th.shoulder_x, SWING.RAISED_X, POSE_TOL)
	var ti2: Dictionary = SWING.sample(clip.anim, float(p.impact_s))
	_check("pose en impact = struck", ti2.shoulder_x, SWING.STRUCK_X, POSE_TOL)
	var e0: Dictionary = SWING.sample(clip.anim, 0.0)
	_check("codo inicial = rest", e0.elbow_x, SWING.ELBOW_REST, POSE_TOL)
	var eh: Dictionary = SWING.sample(clip.anim, float(p.hesitate_s))
	_check("codo en hesitate = raised", eh.elbow_x, SWING.ELBOW_RAISED, POSE_TOL)
	var ei: Dictionary = SWING.sample(clip.anim, float(p.impact_s))
	_check("codo en impact = strike", ei.elbow_x, SWING.ELBOW_STRIKE, POSE_TOL)


func test_timeline_agrees_with_clip() -> void:
	print("\n-- AttackTimeline y clip coinciden en el impacto --")
	var techs: Array = DATA.load_all()
	var tech := DATA.by_id(techs, "Cut left")
	var clip := SWING.build(tech)
	var tl := TL.new(tech)
	var hits := []
	tl.impact.connect(func(_i): hits.append(tl.t))
	tl.start()
	var step := 1.0 / 240.0
	var guard := 0
	while tl.state != TL.State.DONE and tl.state != TL.State.CLASHED and guard < 100000:
		tl.advance(step)
		guard += 1
	_check_true("la timeline disparo el impacto", hits.size() > 0)
	var hit_t := float(hits[0]) if hits.size() > 0 else -1.0
	var pose: Dictionary = SWING.sample(clip.anim, hit_t)
	_check("pose del clip en ese instante = struck", pose.shoulder_x, SWING.STRUCK_X, POSE_TOL)
	_check("t del impacto vs impact_s", hit_t, float(tech.phases.impact_s), 0.01)
