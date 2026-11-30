extends SceneTree
## Suite de CALIDAD VISUAL de los clips densos (`game/scripts/test_clip_visual.gd`).
##
##   godot --headless --path game -s scripts/test_clip_visual.gd
##
## Los presupuestos angulares de `test_clip_fit` dicen que el gesto se parece a
## la medida; NO dicen si se ve bien. Esta suite mide, sobre el `Skeleton3D` real
## y a 60 Hz (lo que ve el jugador):
##
##   1. APOYO: al menos un pie con el tobillo a <= 0.11 m en >= 60 % del clip.
##   2. TOBILLO DE APOYO: 0.09 +/- 0.02 m (ni flotando ni dentro del suelo).
##   3. DERIVA: el pie de apoyo se mueve <= 3 cm en horizontal durante el apoyo.
##   4. PASO: ningun tobillo sube mas de 0.25 m (no es un salto).
##   5. HOJA: la hoja REAL (de la guarda a la punta) pasa a >= 2 cm del eje del
##      torso (radio 0.13) y de las piernas (0.09). Se mide la malla de la
##      katana, no la muneca: la auditoria de `visual_audit.gd` empieza en
##      `hand.R` y mide otra cosa (ver `docs/m0-calidad-visual.md`).
##   6. DURACION: el clip denso dura lo medido y, retimeado a una tecnica, su
##      `playback_s` exacto.
##   7. CLAVES: <= 30 por track y 20 tracks.
##
## No toca `visual_audit.gd` ni `test_visual_audit.gd` (carril BT); los usa de
## contraste. Sin volcado local imprime las bases saltadas y sale 0, igual que
## `test_clip_fit.gd`.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CF := preload("res://scripts/clip_fit.gd")
const DATA := preload("res://scripts/combat_data.gd")

const CONTACT_Y := 0.11       # metros: tobillo en contacto (igual que la auditoria)
const ANKLE_MIN := 0.07       # metros: 0.09 - 0.02, no hundir el pie
const ANKLE_STEP_MAX := 0.25  # metros: lo maximo que sube un paso
const DRIFT_MAX := 0.03       # metros por apoyo
const SUPPORT_MIN := 0.60     # fraccion del clip con al menos un pie en contacto
const BLADE_CLEAR := 0.02     # metros entre la hoja y el torso/piernas
const KEY_MAX := 30
const TRACKS := 20
const DUR_TOL := 0.002
const RATE_HZ := 60.0
const TORSO_RADIUS := 0.13    # capsula cadera -> cuello
const LEG_RADIUS := 0.09      # capsula cadera -> tobillo

var failures := 0
var checks := 0
var model: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var katana: MeshInstance3D
var skel_path := ""
var summary := []


func _initialize() -> void:
	print("== calidad visual de los clips densos ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model = packed.instantiate()
	get_root().add_child(model)
	sk = _find_skel(model)
	if sk == null:
		_fail("falta el Skeleton3D")
		quit(1)
		return
	katana = model.find_child("M0_Katana", true, false)
	skel_path = String(model.get_path_to(sk))
	ap = AnimationPlayer.new()
	model.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	_run()


func _run() -> void:
	await process_frame
	var missing: Array[String] = []
	for name_v in CF.clips():
		if not CF.available(String(name_v)):
			missing.append(String(name_v))
	if missing.size() > 0:
		print("  [--] sin volcado para: %s" % ", ".join(missing))
	var techs: Array = DATA.load_all()
	var measured := 0
	for name_v in CF.clips():
		var name := String(name_v)
		if not CF.available(name):
			continue
		await _test_clip(name, techs)
		measured += 1
	if measured == 0:
		print("\n== VISUAL: sin volcado, nada que medir ==")
		quit(0)
		return
	print("\n-- resumen --")
	print("  %-18s %6s %6s %6s %6s %6s %6s %5s" % [
		"clip", "apoyo", "tobL", "tobR", "deriva", "hoja", "paso", "claves"])
	for row in summary:
		print("  %-18s %5.0f%% %6.3f %6.3f %6.1f %6.1f %6.3f %5d" % [
			row.clip, 100.0 * row.support, row.hmin_l, row.hmin_r,
			100.0 * row.drift, 100.0 * row.blade, row.step, row.keys])
	print("\n%d checks" % checks)
	if failures == 0:
		print("\n== VISUAL OK ==")
	else:
		print("\n== FALLOS VISUAL: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_clip(name: String, techs: Array) -> void:
	print("\n-- %s --" % name)
	var fit: Dictionary = CF.fitted(sk, skel_path, name)
	var anim: Animation = fit["anim"]
	var ref_dur := CF.reference_duration(name)
	_check(absf(float(fit["duration"]) - ref_dur) < 1e-6,
			"dura lo medido (%.3f s)" % ref_dur)
	_check(anim.get_track_count() == TRACKS,
			"%d tracks (%d)" % [TRACKS, anim.get_track_count()])
	var max_keys := 0
	for ti in anim.get_track_count():
		max_keys = maxi(max_keys, anim.track_get_key_count(ti))
	_check(max_keys <= KEY_MAX, "tope de claves %d <= %d" % [max_keys, KEY_MAX])

	# retiming a una tecnica que use esta animacion
	var tech := _tech_for(techs, name)
	if not tech.is_empty():
		var rt = CF.retimer_for(fit, tech)
		var retimed: Animation = rt.retime_animation(anim)
		_check(retimed != null and absf(retimed.length - float(tech["playback_s"])) < DUR_TOL,
				"retimeado dura el playback medido (%.3f s)"
				% float(tech.get("playback_s", 0.0)))

	# muestreo a 60 Hz sobre el esqueleto real
	var dur := float(anim.length)
	var samples := maxi(61, int(ceil(dur * RATE_HZ)) + 1)
	var heights := {"L": [], "R": []}
	var flat := {"L": [], "R": []}
	var blade_min := INF
	var blade_at := 0.0
	_install(anim)
	ap.play("calidad")
	ap.pause()
	ap.seek(dur * 0.5, true)
	await process_frame
	ap.seek(0.0, true)
	await process_frame
	for i in samples:
		var t := dur * float(i) / float(samples - 1)
		ap.seek(t, true)
		await process_frame
		for side in ["L", "R"]:
			var p := sk.get_bone_global_pose(sk.find_bone("foot." + side)).origin
			(heights[side] as Array).append(p.y)
			(flat[side] as Array).append(Vector2(p.x, p.z))
		var gap := _blade_gap()
		if gap < blade_min:
			blade_min = gap
			blade_at = t

	var support_hits := 0
	for i in samples:
		if float((heights["L"] as Array)[i]) <= CONTACT_Y \
				or float((heights["R"] as Array)[i]) <= CONTACT_Y:
			support_hits += 1
	var support := float(support_hits) / float(samples)
	_check(support >= SUPPORT_MIN,
			"apoyo %.0f %% >= %.0f %%" % [100.0 * support, 100.0 * SUPPORT_MIN])

	var row := {"clip": name, "support": support, "blade": blade_min,
			"keys": max_keys, "drift": 0.0, "hmin_l": 0.0, "hmin_r": 0.0, "step": 0.0}
	var drift_max := 0.0
	var hmin := {"L": INF, "R": INF}
	var step := 0.0
	for side in ["L", "R"]:
		var hs: Array = heights[side]
		var ps: Array = flat[side]
		var runs := _contact_runs(hs)
		var worst := 0.0
		for run in runs:
			var a: Vector2 = ps[int(run[0])]
			var b: Vector2 = ps[int(run[1])]
			worst = maxf(worst, a.distance_to(b))
		for i in hs.size():
			var h := float(hs[i])
			step = maxf(step, h)
			if h <= CONTACT_Y:
				hmin[side] = minf(float(hmin[side]), h)
		drift_max = maxf(drift_max, worst)
		_check(worst <= DRIFT_MAX,
				"deriva %s %.1f cm <= %.0f cm por apoyo"
				% [side, 100.0 * worst, 100.0 * DRIFT_MAX])
		var low := float(hmin[side])
		_check(low >= ANKLE_MIN,
				"tobillo %s de apoyo a %.3f m >= %.2f (sin hundirse)"
				% [side, low, ANKLE_MIN])
	_check(step <= ANKLE_STEP_MAX,
			"el paso sube hasta %.3f m <= %.2f" % [step, ANKLE_STEP_MAX])
	_check(blade_min >= BLADE_CLEAR,
			"la hoja real pasa a %.1f cm del torso/piernas (>= %.0f cm) en %.2f s"
			% [100.0 * blade_min, 100.0 * BLADE_CLEAR, blade_at])

	row["drift"] = drift_max
	row["hmin_l"] = float(hmin["L"])
	row["hmin_r"] = float(hmin["R"])
	row["step"] = step
	summary.append(row)
	ap.stop()


func _tech_for(techs: Array, name: String) -> Dictionary:
	for t in techs:
		var tech: Dictionary = t
		if String(tech.get("animation", "")).to_lower() == name:
			return tech
	return {}


## Distancia minima de la hoja REAL (guarda -> punta) a las capsulas del torso
## (cadera -> cuello) y de las piernas (cadera -> tobillo), MENOS el radio.
func _blade_gap() -> float:
	if katana == null:
		return 999.0
	var xf := katana.global_transform
	var aabb := katana.get_aabb()
	var cx := (aabb.position.x + aabb.end.x) * 0.5
	var cy := (aabb.position.y + aabb.end.y) * 0.5
	var best := INF
	for s in 17:
		var p: Vector3 = xf * Vector3(cx, cy, lerpf(0.19, 1.16, float(s) / 16.0))
		var a := sk.get_bone_global_pose(sk.find_bone("spine")).origin
		var b := sk.get_bone_global_pose(sk.find_bone("neck")).origin
		best = minf(best, _seg_dist(p, a, b) - TORSO_RADIUS)
		for side in ["L", "R"]:
			var ka := sk.get_bone_global_pose(sk.find_bone("thigh." + side)).origin
			var kb := sk.get_bone_global_pose(sk.find_bone("foot." + side)).origin
			best = minf(best, _seg_dist(p, ka, kb) - LEG_RADIUS)
	return best


func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _contact_runs(heights: Array) -> Array:
	var runs := []
	var start := -1
	for i in heights.size():
		var down := float(heights[i]) <= CONTACT_Y
		if down and start < 0:
			start = i
		elif not down and start >= 0:
			runs.append([start, i - 1])
			start = -1
	if start >= 0:
		runs.append([start, heights.size() - 1])
	return runs


func _install(anim: Animation) -> void:
	ap.clear_caches()
	var lib := ap.get_animation_library("")
	if lib.has_animation("calidad"):
		lib.remove_animation("calidad")
	lib.add_animation("calidad", anim)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skel(c)
		if s != null:
			return s
	return null


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if ok:
		print("  [ok] " + msg)
	else:
		failures += 1
		print("  [XX] " + msg)


func _fail(msg: String) -> void:
	checks += 1
	failures += 1
	print("  [XX] " + msg)
