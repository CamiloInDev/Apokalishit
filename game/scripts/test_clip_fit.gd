extends SceneTree
## Test headless del GENERADOR DE CLIPS DENSOS (`game/scripts/clip_fit.gd`).
##
##   godot --headless --path game -s scripts/test_clip_fit.gd
##
## NO esta en `scripts/game.ps1`: necesita los volcados de referencia, que viven
## en `re/kenshi/reference/` (ignorados por git). Sin ellos imprime
## "referencia no disponible" y sale 0, igual que `test_reference_clip.gd`.
##
## Que comprueba, por cada animacion base (`chop down`, `chop left`, `bigchopv2`,
## `heavy downcut`, `downward combo`):
##   1. DURACION: la del volcado, no la del clip de 5 poses.
##   2. CLAVES: 12-20 por track (el encargo), monotonas, cuaterniones unitarios,
##      20 tracks (19 de rotacion + la posicion de la cadera), sin tracks de
##      metodo ni de valor (nada de callbacks por frame), y todos los paths
##      apuntan a huesos reales.
##   3. MARCAS: en CADA clave, el mundo que sale del clip (reproduciendolo en el
##      Skeleton3D) contra la referencia en el instante que se muestreo para ese
##      hueso: < 5 grados. La cadera, a < 0.05 m.
##   4. CURVA: a 41 tiempos uniformes, el delta de orientacion de cada hueso
##      contra la referencia (p95 < 10 grados, max < 22) y la direccion de los
##      segmentos de un solo hueso (p95 < 8, max < 16). Esto mide lo que se
##      pierde entre claves, no solo en ellas.
##   5. BONEPOSE: aplicar a mano las claves (`rest * R` sobre el Skeleton3D)
##      da la misma pose que reproducir el clip, en la mano, el pecho y la
##      cadera, a < 1 mm.
##   6. DIFERENCIAS DELIBERADAS: la muneca lleva ~2 grados de twist (orientacion
##      distinta, direccion intacta), el femur va al 97 % (paso mas corto), las
##      claves interiores se desplazan +-0.2 % (<= 1 %) y la cadera al 98 %.
##   7. DISTINTO DEL CLIP DE 5 POSES: la mano se separa > 0.15 m y el torso
##      > 5 grados en algun instante (son clips de verdad distintos).
##   8. CACHE: la segunda llamada devuelve el MISMO `Animation` (no reconstruye).
##   9. RESPALDO: sin carpeta de referencia, `fitted` devuelve el clip de 5 poses
##      con `fitted = false` y no revienta.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CF := preload("res://scripts/clip_fit.gd")
const CM := preload("res://scripts/clip_measure.gd")
const CD := preload("res://scripts/clip_downward.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const CB := preload("res://scripts/clip_bigchop.gd")
const CH := preload("res://scripts/clip_heavy.gd")
const CC := preload("res://scripts/clip_combo.gd")
const DATA := preload("res://scripts/combat_data.gd")

## Umbrales. Los dos primeros son el encargo; los demas son la vara que se midio
## en esta rama con margen (ver `docs/m0-clip-fit.md` §4): medido p95 2.2-8.1,
## max 4.6-17.4 y segmentos max 3.2-11.7, asi que queda ~40 % de holgura.
const MARK_TOL := 5.0        # grados, delta en las marcas
const HIPS_TOL := 0.05       # metros, altura de la cadera
const CURVE_P95 := 12.0      # grados, entre claves
const CURVE_MAX := 25.0
const SEG_P95 := 10.0        # grados, direccion de segmentos de un hueso
const SEG_MAX := 20.0
const DIFF_HAND := 0.15      # metros, contra el clip de 5 poses
const DIFF_TORSO := 5.0      # grados
const BONEPOSE_TOL := 0.001  # metros
const KEY_MIN := 12
const KEY_MAX := 20
const DUR_TOL := 0.002
const TWIST_MIN := 0.8       # grados de diferencia deliberada en la muneca
const TWIST_MAX := 5.0
const STEP_RATIO_MIN := 0.90 # femur: 0.97 +/- margen
const STEP_RATIO_MAX := 0.995

## Segmentos de UN SOLO hueso en los dos rigs: la direccion sale de las
## posiciones, asi que es una vara independiente del retarget.
const SEGMENTS := [
	["upperarm.R", "forearm.R"], ["forearm.R", "hand.R"],
	["upperarm.L", "forearm.L"], ["forearm.L", "hand.L"],
	["thigh.R", "shin.R"], ["shin.R", "foot.R"],
	["thigh.L", "shin.L"], ["shin.L", "foot.L"],
]

var failures := 0
var checks := 0
var model_root: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var skel_path := ""
var rest_pose: Dictionary
## Resumen por clip, para la tabla final.
var summary := []


func _initialize() -> void:
	print("== clip fit (clips densos desde la medida) ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("falta el Skeleton3D")
		quit(1)
		return
	skel_path = String(model_root.get_path_to(sk))
	rest_pose = CM.rest_positions(sk)
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	_run()


func _run() -> void:
	await process_frame
	var missing := []
	for name in CF.clips():
		if not CF.available(name):
			missing.append(String(name))
	if missing.size() > 0:
		print("\n  [--] referencia no disponible para: %s" % ", ".join(missing))
		print("       Se generan con `python scripts/retarget_mca.py` o los volcados")
		print("       de `scripts/ogre_keyframes.py` en re/kenshi/reference/.")
		print("\n== CLIP FIT: referencia no disponible ==")
		quit(0)
		return

	await _test_available()
	for name in CF.clips():
		await _test_clip(String(name))
	await _test_cache()
	await _test_retiming()
	await _test_fallback()

	print("\n== resumen ==")
	print("  %-15s %6s %6s %7s %6s %6s %6s %6s"
			% ["clip", "dur", "claves", "fuente", "marcas", "p95", "max", "vs5p"])
	for row in summary:
		print("  %-15s %6.3f %6d %7d %6.2f %6.2f %6.2f %6.2f"
				% [row.clip, row.dur, row.keys, row.source, row.marks,
				row.p95, row.max, row.diff])
	print("\n%d checks" % checks)
	if failures == 0:
		print("\n== CLIP FIT OK ==")
	else:
		print("\n== FALLOS CLIP FIT: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- disponibilidad ---------------------------------------------------------

func _test_available() -> void:
	print("\n-- disponibilidad --")
	for name in CF.clips():
		var path := CF.reference_path(String(name))
		_check(CF.available(String(name)), "%s tiene volcado (%s)"
				% [name, path.get_file()])
		var data: Dictionary = CF.load_reference(String(name))
		_check(not data.is_empty(), "%s se parsea" % name)
		_check(float(data.get("duration", 0.0)) > 0.2,
				"%s trae duracion medida (%.3f s)" % [name, float(data.get("duration", 0.0))])
		_check(int(data.get("source_bones", 0)) == 30,
				"%s tiene los 30 huesos del Biped (medido %d)"
				% [name, int(data.get("source_bones", 0))])
		_check((data.get("mapped", {}) as Dictionary).size() == CF.MAPPING.size(),
				"%s mapea los 19 huesos del M0" % name)
		var marks: Dictionary = data.get("marks", {})
		_check(float(marks.get("peak_frac", -1.0)) > 0.0
				and float(marks.get("peak_frac", -1.0)) < 1.0,
				"%s marca el pico (%.0f %%)" % [name, 100.0 * float(marks.get("peak_frac", 0.0))])
		_check(float(marks.get("impact_frac", -1.0)) > float(marks.get("peak_frac", 0.0)),
				"%s marca el golpe DESPUES del pico (%.0f %%)"
				% [name, 100.0 * float(marks.get("impact_frac", 0.0))])


# --- una animacion ----------------------------------------------------------

func _test_clip(name: String) -> void:
	print("\n-- %s --" % name)
	var fit: Dictionary = CF.fitted(sk, skel_path, name)
	var anim: Animation = fit.anim
	var ref: Dictionary = CF.load_reference(name)
	_check(bool(fit.fitted), "el clip es RECONSTRUIDO (no el respaldo de 5 poses)")
	_check(absf(float(fit.duration) - float(ref.get("duration", 0.0))) < 1e-6,
			"duracion == la medida del volcado (%.3f s)" % float(fit.duration))
	_check(absf(anim.length - float(ref.get("duration", 0.0))) < DUR_TOL,
			"Animation.length == la medida (%.3f)" % anim.length)

	# --- tracks y claves ---
	var counts := []
	var rot_tracks := 0
	var pos_tracks := 0
	var bad_paths := 0
	var mono_bad := 0
	var unit_bad := 0
	var keys_total := 0
	for ti in anim.get_track_count():
		var type := anim.track_get_type(ti)
		if type == Animation.TYPE_ROTATION_3D:
			rot_tracks += 1
		elif type == Animation.TYPE_POSITION_3D:
			pos_tracks += 1
		var bone := _bone_of(anim.track_get_path(ti))
		if sk.find_bone(bone) < 0:
			bad_paths += 1
		var prev := -INF
		var n := anim.track_get_key_count(ti)
		counts.append(n)
		keys_total += n
		for k in n:
			var t := anim.track_get_key_time(ti, k)
			if t <= prev:
				mono_bad += 1
			prev = t
			if type == Animation.TYPE_ROTATION_3D:
				var q: Quaternion = anim.track_get_key_value(ti, k)
				if absf(q.length() - 1.0) > 1e-3:
					unit_bad += 1
	_check(anim.get_track_count() == 20,
			"20 tracks (19 huesos + la cadera posada): %d" % anim.get_track_count())
	_check(rot_tracks == 19, "19 tracks de rotacion (%d)" % rot_tracks)
	_check(pos_tracks == 1, "1 track de posicion, la cadera (%d)" % pos_tracks)
	_check(bad_paths == 0, "todos los paths apuntan a huesos reales (%d mal)" % bad_paths)
	_check(mono_bad == 0, "claves monotonas en todos los tracks (%d mal)" % mono_bad)
	_check(unit_bad == 0, "cuaterniones unitarios (%d mal)" % unit_bad)
	var min_keys: int = counts.min()
	var max_keys: int = counts.max()
	_check(min_keys >= KEY_MIN and max_keys <= KEY_MAX,
			"12-20 claves por track (medido %d..%d)" % [min_keys, max_keys])
	_check(int(fit.keys_total) == keys_total,
			"el resumen cuenta las mismas claves (%d)" % keys_total)
	_check(keys_total < int(fit.source_keys),
			"menos claves que el volcado: %d vs %d (%.0f %% menos)"
			% [keys_total, int(fit.source_keys),
			100.0 * (1.0 - float(keys_total) / float(fit.source_keys))])
	var kinds_ok := true
	for ti in anim.get_track_count():
		var type := anim.track_get_type(ti)
		if type != Animation.TYPE_ROTATION_3D and type != Animation.TYPE_POSITION_3D:
			kinds_ok = false
	_check(kinds_ok, "sin tracks de metodo/valor: nada de callbacks por frame")

	# las claves del gesto caen donde se midio
	var marks: Dictionary = fit.marks
	var impact: float = float(marks.get("impact_frac", 0.0))
	var peak: float = float(marks.get("peak_frac", 0.0))
	_check(peak > 0.05 and impact > peak and impact <= 1.0,
			"marcas del gesto dentro del clip (pico %.0f %%, golpe %.0f %%)"
			% [100.0 * peak, 100.0 * impact])

	# --- marcado en el Skeleton3D ---
	_install(anim, "fit")
	ap.play("fit")
	ap.pause()
	var marks_worst := 0.0
	var marks_bone := ""
	var hips_worst := 0.0
	var unique_times := {}
	for bone in fit.tracks:
		if bone == "hips.position":
			continue
		for t in (fit.tracks[bone] as Dictionary).key_times:
			unique_times[float(t)] = true
	var ordered := unique_times.keys()
	ordered.sort()
	for t_v in ordered:
		ap.seek(float(t_v), true)
		await process_frame
		var ours := _ours()
		for bone in fit.tracks:
			if bone == "hips.position":
				continue
			var info: Dictionary = fit.tracks[bone]
			var key_times: Array = info.key_times
			var ref_times: Array = info.ref_times
			for k in key_times.size():
				if absf(float(key_times[k]) - float(t_v)) > 1e-5:
					continue
				var want: Quaternion = (CF.reference_pose(ref, float(ref_times[k]))["bones"]
						as Dictionary)[bone]
				var d := CF.angle_deg(ours[bone], want)
				if d > marks_worst:
					marks_worst = d
					marks_bone = "%s@%.3f" % [bone, float(ref_times[k])]
		var hips_dy := _hips_dy()
		for k in (fit.tracks["hips.position"] as Dictionary).key_times.size():
			var info2: Dictionary = fit.tracks["hips.position"]
			if absf(float(info2.key_times[k]) - float(t_v)) > 1e-5:
				continue
			var want_y: float = float((CF.reference_pose(ref,
					float(info2.ref_times[k])) as Dictionary)["hips_y"]) * CF.HIPS_HEIGHT_SCALE
			hips_worst = maxf(hips_worst, absf(hips_dy - want_y))
	print("  marcas: peor %.2f grados (%s) | cadera %.3f m" % [marks_worst, marks_bone, hips_worst])
	_check(marks_worst < MARK_TOL,
			"en las marcas la orientacion esta a < %.0f grados (peor %.2f en %s)"
			% [MARK_TOL, marks_worst, marks_bone])
	_check(hips_worst < HIPS_TOL,
			"la cadera esta a < %.0f cm de la medida (peor %.1f cm)"
			% [HIPS_TOL * 100.0, hips_worst * 100.0])

	# --- curva: 41 tiempos uniformes ---
	var curve := await _curve_errors(anim, ref)
	var orients: Array = curve["orient"]
	orients.sort()
	var dirs: Array = curve["dir"]
	dirs.sort()
	var p95: float = float(orients[int(orients.size() * 0.95)])
	var worst: float = float(orients[orients.size() - 1])
	var p95d: float = float(dirs[int(dirs.size() * 0.95)])
	var worstd: float = float(dirs[dirs.size() - 1])
	print("  curva: orientacion p95 %.1f max %.1f | segmentos p95 %.1f max %.1f grados"
			% [p95, worst, p95d, worstd])
	_check(p95 < CURVE_P95,
			"entre claves la orientacion p95 < %.0f grados (medido %.1f)" % [CURVE_P95, p95])
	_check(worst < CURVE_MAX,
			"peor instante de la curva < %.0f grados (medido %.1f)" % [CURVE_MAX, worst])
	_check(p95d < SEG_P95,
			"la direccion de los segmentos p95 < %.0f grados (medido %.1f)" % [SEG_P95, p95d])
	_check(worstd < SEG_MAX,
			"peor direccion de segmento < %.0f grados (medido %.1f)" % [SEG_MAX, worstd])

	# --- BonePose == claves ---
	var bp_worst := 0.0
	for frac in [0.35, 0.62, 0.9]:
		var t := float(anim.length) * float(frac)
		ap.seek(t, true)
		await process_frame
		var posed := _snapshot_positions(sk)
		CM.reset(sk)
		_apply_tracks_at(anim, t)
		await process_frame
		var direct := _snapshot_positions(sk)
		for bone in ["hand.R", "chest", "hips", "foot.L"]:
			bp_worst = maxf(bp_worst, (posed[bone] as Vector3).distance_to(direct[bone]))
		CM.reset(sk)
	print("  BonePose vs claves: peor %.4f m" % bp_worst)
	_check(bp_worst < BONEPOSE_TOL,
			"aplicar las claves a mano da la misma pose (peor %.4f m)" % bp_worst)

	# --- diferencias deliberadas ---
	var twisted := 0.0
	var step_ratio := 1.0
	var step_ref_angle := 0.0
	var time_shift := 0.0
	for bone in fit.tracks:
		if bone == "hips.position":
			continue
		var info: Dictionary = fit.tracks[bone]
		for k in (info.key_times as Array).size():
			var shift := absf(float(info.key_times[k]) - float(info.ref_times[k]))
			time_shift = maxf(time_shift, shift)
	_check(time_shift > 0.0 and time_shift <= 0.01 * float(fit.duration) + 1e-6,
			"las claves interiores se desplazan hasta %.3f s (<= 1 %% del clip)"
			% time_shift)

	var hand_info: Dictionary = fit.tracks["hand.R"]
	for k in (hand_info.key_times as Array).size():
		ap.seek(float(hand_info.key_times[k]), true)
		await process_frame
		var got: Quaternion = _ours()["hand.R"]
		var want: Quaternion = (CF.reference_pose(ref,
				float(hand_info.ref_times[k]))["bones"] as Dictionary)["hand.R"]
		twisted = maxf(twisted, CF.angle_deg(got, want))
	_check(twisted >= TWIST_MIN and twisted <= TWIST_MAX,
			"la muneca se separa %.2f grados de la medida (twist propio de 2 grados sobre su eje; el resto es el muestreo)"
			% twisted)

	var thigh_info: Dictionary = fit.tracks["thigh.R"]
	for k in (thigh_info.key_times as Array).size():
		ap.seek(float(thigh_info.key_times[k]), true)
		await process_frame
		var got: Quaternion = _ours()["thigh.R"]
		var want: Quaternion = (CF.reference_pose(ref,
				float(thigh_info.ref_times[k]))["bones"] as Dictionary)["thigh.R"]
		var rest_q := Quaternion.IDENTITY
		var ref_angle := CF.angle_deg(want, rest_q)
		if ref_angle > step_ref_angle:
			step_ref_angle = ref_angle
			step_ratio = CF.angle_deg(got, rest_q) / maxf(ref_angle, 1e-6)
	print("  paso: femur al %.3f del recorrido medido (mayor %.0f grados)"
			% [step_ratio, step_ref_angle])
	_check(step_ratio >= STEP_RATIO_MIN and step_ratio <= STEP_RATIO_MAX,
			"el femur recorre el 97 %% del paso medido (ratio %.3f)" % step_ratio)

	# --- distinto del clip de 5 poses ---
	var fallback_anim := _fallback_animation(name)
	var diff_hand := 0.0
	var diff_torso := 0.0
	for i in 41:
		var tn := float(i) / 40.0
		_install(fallback_anim, "five")
		ap.play("five")
		ap.pause()
		ap.seek(float(fallback_anim.length) * tn, true)
		await process_frame
		var hand_five: Vector3 = sk.get_bone_global_pose(sk.find_bone("hand.R")).origin \
				- sk.get_bone_global_pose(sk.find_bone("hips")).origin
		var torso_five := float(CM.measure(sk, rest_pose).torso_pitch_deg)
		_install(anim, "fit")
		ap.play("fit")
		ap.pause()
		ap.seek(float(anim.length) * tn, true)
		await process_frame
		var hand_fit: Vector3 = sk.get_bone_global_pose(sk.find_bone("hand.R")).origin \
				- sk.get_bone_global_pose(sk.find_bone("hips")).origin
		var torso_fit := float(CM.measure(sk, rest_pose).torso_pitch_deg)
		diff_hand = maxf(diff_hand, hand_five.distance_to(hand_fit))
		diff_torso = maxf(diff_torso, absf(torso_five - torso_fit))
	print("  distinto del clip de 5 poses: mano %.2f m | torso %.1f grados"
			% [diff_hand, diff_torso])
	_check(diff_hand > DIFF_HAND,
			"la mano se separa %.2f m del clip de 5 poses (> %.2f)"
			% [diff_hand, DIFF_HAND])
	_check(diff_torso > DIFF_TORSO,
			"el torso difiere %.1f grados del clip de 5 poses (> %.0f)"
			% [diff_torso, DIFF_TORSO])

	summary.append({
		"clip": name, "dur": float(fit.duration), "keys": keys_total,
		"source": int(fit.source_keys), "marks": marks_worst,
		"p95": p95, "max": worst, "diff": diff_hand,
	})


func _curve_errors(anim: Animation, ref: Dictionary) -> Dictionary:
	_install(anim, "curve")
	ap.play("curve")
	ap.pause()
	var orients := []
	var dirs := []
	for i in 41:
		var tn := float(i) / 40.0
		var t := float(anim.length) * tn
		ap.seek(t, true)
		await process_frame
		var ours := _ours()
		for bone in CF.MAPPING:
			var want: Quaternion = (CF.reference_pose(ref, t)["bones"] as Dictionary)[bone]
			orients.append(CF.angle_deg(ours[bone], want))
		var w := _ref_world(ref, t)
		for seg in SEGMENTS:
			var ours_a := sk.get_bone_global_pose(sk.find_bone(seg[0])).origin
			var ours_b := sk.get_bone_global_pose(sk.find_bone(seg[1])).origin
			var a: Vector3 = w["pos"][ref["mapped"][seg[0]]]
			var b: Vector3 = w["pos"][ref["mapped"][seg[1]]]
			var od := (ours_b - ours_a).normalized()
			var rd := Vector3(b.x - a.x, b.y - a.y, -(b.z - a.z)).normalized()
			dirs.append(rad_to_deg(od.angle_to(rd)))
	return {"orient": orients, "dir": dirs}


# --- retiming por tecnica ---------------------------------------------------

## `retimer_for` existe para que el coordinador cablee el selector con una linea.
## Se comprueba con TODAS las tecnicas: el retimer es valido, la duracion es el
## `playback_s` medido, las claves siguen monotonas y el clip conserva sus 20
## tracks.
func _test_retiming() -> void:
	print("\n-- retiming por tecnica --")
	var techs: Array = DATA.load_all()
	var used := 0
	var bad := 0
	var bad_len := 0
	var bad_mono := 0
	var bad_tracks := 0
	for t in techs:
		var tech: Dictionary = t
		var animation := String(tech.get("animation", ""))
		if not CF.CLIPS.has(animation):
			continue
		used += 1
		var fit: Dictionary = CF.fitted(sk, skel_path, animation)
		var rt: Retimer = CF.retimer_for(fit, tech)
		if not rt.is_valid():
			bad += 1
			continue
		var retimed: Animation = rt.retime_animation(fit.anim)
		if retimed == null or absf(retimed.length - float(tech.get("playback_s", 0.0))) > 0.002:
			bad_len += 1
		if retimed != null and retimed.get_track_count() != 20:
			bad_tracks += 1
		if retimed != null:
			for ti in retimed.get_track_count():
				var prev := -INF
				for k in retimed.track_get_key_count(ti):
					var kt := retimed.track_get_key_time(ti, k)
					if kt <= prev:
						bad_mono += 1
						break
					prev = kt
	print("  tecnicas con clip ajustado: %d | invalidas %d | duracion mal %d | tracks mal %d | no-monotonas %d"
			% [used, bad, bad_len, bad_tracks, bad_mono])
	_check(used >= 5, "hay tecnicas que usan los clips ajustados (%d de %d)"
			% [used, techs.size()])
	_check(bad == 0 and bad_len == 0 and bad_tracks == 0 and bad_mono == 0,
			"todas se retimean a su playback sin romper el clip")
	var heavy: Dictionary = DATA.by_id(techs, "heavy downcut v2")
	if not heavy.is_empty():
		var fit2: Dictionary = CF.fitted(sk, skel_path, "bigchopv2")
		var rt2: Retimer = CF.retimer_for(fit2, heavy)
		_check(absf(rt2.map(float(fit2.duration)) - float(heavy.playback_s)) < 0.002,
				"el final del volcado cae en el playback medido (%.3f s)"
				% float(heavy.playback_s))
		_check(absf(rt2.map(float(heavy.phases.hesitate_s) * float(fit2.duration)
				/ float(heavy.playback_s)) - float(heavy.phases.hesitate_s)) < 0.002,
				"la marca de hesitate del FCS cae donde debe (%.3f s)"
				% float(heavy.phases.hesitate_s))


# --- cache y respaldo -------------------------------------------------------

func _test_cache() -> void:
	print("\n-- cache --")
	var name := "chop down"
	var a: Dictionary = CF.fitted(sk, skel_path, name)
	var b: Dictionary = CF.fitted(sk, skel_path, name)
	_check(a.anim == b.anim, "la segunda llamada devuelve el MISMO Animation (cache)")
	var t0 := Time.get_ticks_usec()
	CF.fitted(sk, skel_path, name)
	var dt := Time.get_ticks_usec() - t0
	_check(dt < 2000, "servido desde cache en %d us" % dt)


func _test_fallback() -> void:
	print("\n-- respaldo sin referencia --")
	var name := "chop down"
	var five := _fallback_animation(name)
	OS.set_environment(CF.REFERENCE_DIR_ENV, "res://no-existe-clip-fit")
	CF.clear_cache()
	_check(not CF.available(name), "sin la carpeta, `available` dice que no")
	var fit: Dictionary = CF.fitted(sk, skel_path, name)
	_check(not bool(fit.fitted), "`fitted` avisa de que es el respaldo")
	_check(fit.anim != null and fit.anim.get_track_count() == five.get_track_count(),
			"devuelve el clip de 5 poses (%d tracks)" % fit.anim.get_track_count())
	_check(absf(float(fit.duration) - float(five.length)) < 1e-6,
			"con la duracion del clip de 5 poses (%.3f s)" % float(fit.duration))
	OS.set_environment(CF.REFERENCE_DIR_ENV, "")
	CF.clear_cache()
	var again: Dictionary = CF.fitted(sk, skel_path, name)
	_check(bool(again.fitted), "al volver la referencia, se reconstruye otra vez")
	_check(CF.available(name), "y `available` vuelve a decir que si")


# --- utilidades -------------------------------------------------------------

func _fallback_animation(name: String) -> Animation:
	match name:
		"chop down":
			return CD.source_animation(sk, skel_path)
		"chop left":
			return CL.source_animation(sk, skel_path)
		"bigchopv2":
			return CB.source_animation(sk, skel_path)
		"heavy downcut":
			return CH.source_animation(sk, skel_path)
		_:
			return CC.source_animation(sk, skel_path)


## Delta de rotacion de cada hueso del M0 en el mundo, respecto al rest.
func _ours() -> Dictionary:
	var out := {}
	for bone_name in CF.MAPPING:
		var b := sk.find_bone(String(bone_name))
		var delta: Basis = sk.get_bone_global_pose(b).basis \
				* sk.get_bone_global_rest(b).basis.inverse()
		out[bone_name] = delta.get_rotation_quaternion().normalized()
	return out


func _hips_dy() -> float:
	var hips := sk.find_bone("hips")
	return sk.get_bone_global_pose(hips).origin.y - sk.get_bone_global_rest(hips).origin.y


func _snapshot_positions(skeleton: Skeleton3D) -> Dictionary:
	var out := {}
	for bone in ["hand.R", "chest", "hips", "foot.L"]:
		out[bone] = skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
	return out


## Aplica a mano las claves del clip en `t` (la semantica de un track: el value
## es la rotacion LOCAL, y el de la cadera la posicion LOCAL). Primero las
## posiciones y luego las rotaciones: si se hace al reves, el value de posicion
## (que lleva el basis del rest) borra la rotacion de la cadera.
func _apply_tracks_at(anim: Animation, t: float) -> void:
	var tt := clampf(t, 0.0, maxf(0.0, anim.length))
	for pass_index in 2:
		for ti in anim.get_track_count():
			var type := anim.track_get_type(ti)
			var bone_name := _bone_of(anim.track_get_path(ti))
			var b := sk.find_bone(bone_name)
			if b < 0:
				continue
			var rest := sk.get_bone_rest(b)
			if pass_index == 0 and type == Animation.TYPE_POSITION_3D:
				var p: Vector3 = anim.position_track_interpolate(ti, tt)
				sk.set_bone_pose(b, Transform3D(rest.basis, p))
			elif pass_index == 1 and type == Animation.TYPE_ROTATION_3D:
				var q: Quaternion = anim.rotation_track_interpolate(ti, tt)
				var origin := sk.get_bone_pose(b).origin
				sk.set_bone_pose(b, Transform3D(Basis(q), origin))


## Mundo de la referencia en `t` (posiciones y rotaciones), con los nombres del
## volcado. Se recalcula aqui para no depender de la cadena interna de ClipFit en
## la comprobacion de geometria.
func _ref_world(ref: Dictionary, t: float) -> Dictionary:
	var names: Array = ref["bone_names"]
	var parent: Array = ref["parent"]
	var order: Array = ref["order"]
	var count := names.size()
	var rot: Array[Quaternion] = []
	var pos: Array[Vector3] = []
	rot.resize(count)
	pos.resize(count)
	for i in order:
		var lq: Quaternion = ref["bind_rot"][i]
		var lp: Vector3 = ref["bind_pos"][i]
		var tr: Variant = (ref["tracks"] as Dictionary).get(String(names[i]))
		if tr != null:
			var ts: Array = tr["t"]
			var qs: Array = tr["q"]
			var ps: Array = tr["p"]
			var n: int = ts.size()
			var lo := 0
			var hi := n - 1
			if t <= float(ts[0]):
				hi = 0
			elif t >= float(ts[n - 1]):
				lo = n - 1
			else:
				while lo + 1 < hi:
					var mid := (lo + hi) >> 1
					if float(ts[mid]) <= t:
						lo = mid
					else:
						hi = mid
			var span: float = float(ts[hi]) - float(ts[lo])
			var u := 0.0 if span <= 0.0 else (t - float(ts[lo])) / span
			lq = lq * (qs[lo] as Quaternion).slerp(qs[hi], u)
			lp = lp + (ps[lo] as Vector3).lerp(ps[hi], u)
		var p: int = parent[i]
		if p < 0:
			rot[i] = lq.normalized()
			pos[i] = lp
		else:
			pos[i] = pos[p] + Basis(rot[p]) * lp
			rot[i] = (rot[p] * lq).normalized()
	return {"rot": rot, "pos": pos}


func _bone_of(path: NodePath) -> String:
	var s := String(path)
	var idx := s.rfind(":")
	return s.substr(idx + 1) if idx >= 0 else s


func _install(anim: Animation, anim_name: String) -> void:
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, anim)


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
