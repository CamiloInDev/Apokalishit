extends SceneTree
## ACEPTACION del PRESUPUESTO DE RENDIMIENTO de los clips (no de FPS).
##
##   godot --headless --path game -s scripts/test_budget_perf.gd
##
## Headless no es representativo de un frame: no hay vsync ni GPU. Lo que SI se
## puede presupuestar es el coste de CPU con `Time.get_ticks_usec()`:
##
##   fase                                  presupuesto   por que
##   construir las 82 con cache FRIA       <= 1200 ms    una vez al arrancar:
##                                                       14 JSON (0.1-0.4 MB) +
##                                                       muestreo adaptativo;
##                                                       medido 972 ms con las 14
##                                                       bases densas. TEMPORAL:
##                                                       el objetivo es 400 ms y
##                                                       hay una optimizacion en
##                                                       curso (ver
##                                                       docs/testing-aceptacion.md)
##   construir las 82 con cache CALIENTE   <= 40 ms      por golpe/cambio de clip:
##                                                       82 retimings sobre 5 fits;
##                                                       medido 13.4 ms
##   claves por track en modo denso        <= 30         el encargo pide 12-20
##   un `retime_animation` sobre `bigchopv2` <= 10 ms    el clip mas denso
##                                                       (400 claves); medido 0.25 ms
##
## Si no esta el volcado local (`re/kenshi/reference/`, IGNORADO por git), el
## modo denso no existe: la suite se SALTA con un mensaje y sale 0.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CF := preload("res://scripts/clip_fit.gd")
const CS := preload("res://scripts/clip_selector.gd")
const DATA := preload("res://scripts/combat_data.gd")

const BUDGET_COLD_MS := 1200.0
const BUDGET_WARM_MS := 40.0
const BUDGET_KEYS_TRACK := 30
const BUDGET_RETIME_MS := 10.0
const RETIME_ITERS := 20
const DENSEST_CLIP := "bigchopv2"

var failures := 0
var checks := 0
var rows: Array = []


func _initialize() -> void:
	print("== aceptacion: presupuesto de rendimiento de clips ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	var model_root: Node3D = packed.instantiate()
	get_root().add_child(model_root)
	var sk := _find_skel(model_root)
	if sk == null:
		_fail("falta el Skeleton3D en " + MODEL)
		quit(1)
		return
	_run(sk, String(model_root.get_path_to(sk)))


func _run(sk: Skeleton3D, skel_path: String) -> void:
	await process_frame
	var missing := []
	for name in CF.clips():
		if not CF.available(String(name)):
			missing.append(String(name))
	if missing.size() == CF.clips().size():
		print("\n  [--] sin volcado local en %s" % CF.reference_dir())
		print("       no hay modo denso que presupuestar (faltan las 5 bases)")
		print("\n== PRESUPUESTO PERF: SALTADO (sin volcado local) ==")
		quit(0)
		return
	if not missing.is_empty():
		print("\n  [--] bases sin volcado (no entran): %s" % ", ".join(missing))

	var techs: Array = DATA.load_all() + DATA.load_all("res://data/combat_mods.json")
	print("\n  tecnicas: %d (combat.json + combat_mods.json)" % techs.size())

	# --- (a) construir las 82: cache fria y caliente ------------------------
	CF.clear_cache()
	var t0 := Time.get_ticks_usec()
	var built := 0
	for t in techs:
		var clip: Dictionary = CS.build(sk, skel_path, t)
		if not clip.is_empty():
			built += 1
	var cold_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	t0 = Time.get_ticks_usec()
	var rebuilt := 0
	for t in techs:
		var clip2: Dictionary = CS.build(sk, skel_path, t)
		if not clip2.is_empty():
			rebuilt += 1
	var warm_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	_check(built == techs.size() and rebuilt == techs.size(),
			"las %d tecnicas construyen clip (fria %d / caliente %d)" % [
				techs.size(), built, rebuilt])
	_check(cold_ms <= BUDGET_COLD_MS,
			"82 builds con cache FRIA %.1f ms <= %.0f ms" % [cold_ms, BUDGET_COLD_MS])
	_check(warm_ms <= BUDGET_WARM_MS,
			"82 builds con cache CALIENTE %.1f ms <= %.0f ms" % [warm_ms, BUDGET_WARM_MS])
	_check(warm_ms <= cold_ms,
			"la cache caliente no es mas lenta que la fria (%.1f <= %.1f ms)" % [
				warm_ms, cold_ms])
	rows.append({"fase": "82 builds, cache fria", "budget": "%.0f ms" % BUDGET_COLD_MS,
			"measured": "%.1f ms" % cold_ms, "ok": cold_ms <= BUDGET_COLD_MS})
	rows.append({"fase": "82 builds, cache caliente", "budget": "%.0f ms" % BUDGET_WARM_MS,
			"measured": "%.1f ms" % warm_ms, "ok": warm_ms <= BUDGET_WARM_MS})

	# --- (b) claves: tope por track y totales -------------------------------
	var worst_track := 0
	var worst_clip := ""
	var keys_total := 0
	var clips_ok := 0
	print("\n  claves por animacion base (modo denso):")
	for name in CF.clips():
		if not CF.available(String(name)):
			continue
		var fit: Dictionary = CF.fitted(sk, skel_path, String(name))
		if not bool(fit.get("fitted", false)):
			continue
		clips_ok += 1
		var anim: Animation = fit["anim"]
		var local_max := 0
		for ti in anim.get_track_count():
			local_max = maxi(local_max, anim.track_get_key_count(ti))
		if local_max > worst_track:
			worst_track = local_max
			worst_clip = String(name)
		keys_total += int(fit.get("keys_total", 0))
		print("    %-15s %5d claves totales  %2d claves/track maximo  (volcado %d)"
				% [name, int(fit.get("keys_total", 0)), local_max,
				int(fit.get("source_keys", 0))])
	_check(clips_ok > 0, "hay clips densos que medir (%d)" % clips_ok)
	_check(worst_track <= BUDGET_KEYS_TRACK,
			"claves por track maximo %d <= %d (%s)" % [
				worst_track, BUDGET_KEYS_TRACK, worst_clip])
	rows.append({"fase": "claves por track (max)", "budget": str(BUDGET_KEYS_TRACK),
			"measured": str(worst_track), "ok": worst_track <= BUDGET_KEYS_TRACK})
	rows.append({"fase": "claves totales (5 bases)", "budget": "-",
			"measured": str(keys_total), "ok": true})

	# --- (c) coste de un retime sobre el clip mas denso ---------------------
	if CF.available(DENSEST_CLIP):
		var fit_dense: Dictionary = CF.fitted(sk, skel_path, DENSEST_CLIP)
		var tech: Dictionary = {}
		for t in techs:
			var cand: Dictionary = t
			if String(cand.get("animation", "")).to_lower() == DENSEST_CLIP:
				tech = cand
				break
		if tech.is_empty() or not bool(fit_dense.get("fitted", false)):
			_fail("no hay tecnica/fit para medir el retime de " + DENSEST_CLIP)
		else:
			# una pasada de calentamiento (no entra en la medida)
			CF.retimer_for(fit_dense, tech).retime_animation(fit_dense["anim"])
			var total_us := 0
			for i in RETIME_ITERS:
				var rt: Retimer = CF.retimer_for(fit_dense, tech)
				var start := Time.get_ticks_usec()
				var retimed: Animation = rt.retime_animation(fit_dense["anim"])
				total_us += Time.get_ticks_usec() - start
				if retimed == null or retimed.get_track_count() == 0:
					_fail("retime de %s devuelve un clip vacio" % DENSEST_CLIP)
					break
			var per_ms := float(total_us) / 1000.0 / float(RETIME_ITERS)
			print("\n  retime de %s (%d tecnicas/iteracion): %.3f ms por llamada" % [
				DENSEST_CLIP, RETIME_ITERS, per_ms])
			_check(per_ms <= BUDGET_RETIME_MS,
					"retime del clip denso %.3f ms <= %.1f ms" % [
						per_ms, BUDGET_RETIME_MS])
			rows.append({"fase": "retime %s" % DENSEST_CLIP,
					"budget": "%.1f ms" % BUDGET_RETIME_MS,
					"measured": "%.3f ms" % per_ms, "ok": per_ms <= BUDGET_RETIME_MS})

	# --- tabla --------------------------------------------------------------
	print("\n== resumen (presupuesto | medido) ==")
	print("  %-30s %10s %12s" % ["fase", "presupuesto", "medido"])
	for row in rows:
		print("  [%s] %-26s %10s %12s" % ["OK" if bool(row.ok) else "XX",
				row.fase, row.budget, row.measured])

	print("\n%d checks" % checks)
	if failures == 0:
		print("\n== PRESUPUESTO PERF OK ==")
	else:
		print("\n== FALLOS PRESUPUESTO PERF: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- utilidades -------------------------------------------------------------

func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var h := _find_skel(c)
		if h != null:
			return h
	return null


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
	print("  [XX] " + label)
	failures += 1
