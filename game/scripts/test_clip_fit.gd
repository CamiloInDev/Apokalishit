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
## `heavy downcut`, `downward combo`, `chop down static`, `heavy swing`,
## `desperate attack` y los seis bloqueos):
##   1. DURACION: la del volcado, no la del clip de 5 poses.
##   2. CLAVES: 12 hasta el tope del clip (20 o 26), monotonas, cuaterniones
##      unitarios, 20 tracks (19 de rotacion + la posicion de la cadera), sin
##      tracks de metodo ni de valor (nada de callbacks por frame), y todos los
##      paths apuntan a huesos reales.
##   3. MARCAS: en CADA clave, el mundo que sale del clip (reproduciendolo en el
##      Skeleton3D) contra la referencia en el instante que se muestreo para ese
##      hueso: < 5 grados. La cadera, a < 0.05 m. En los bloqueos el pico y el
##      golpe pueden coincidir con el final de la guardia (marca degenerada).
##   4. CURVA: a 41 tiempos uniformes, el delta de orientacion de cada hueso
##      contra la referencia (p95 < 12 grados, max < 25) y la direccion de los
##      segmentos de un solo hueso (p95 < 10, max < 20). Esto mide lo que se
##      pierde entre claves, no solo en ellas.
##   5. CADENCIA: cada track empieza en 0, acaba en la duracion y su hueco
##      mediano es <= 0.25 s (ninguna base queda con un tramo muerto).
##   6. BONEPOSE: aplicar a mano las claves (`rest * R` sobre el Skeleton3D)
##      da la misma pose que reproducir el clip, en la mano, el pecho y la
##      cadera, a < 1 mm.
##   7. DIFERENCIAS DELIBERADAS: la muneca lleva ~2 grados de twist (orientacion
##      distinta, direccion intacta), el femur va al 97 % (paso mas corto), las
##      claves interiores se desplazan +-0.2 % (<= 1 %) y la cadera al 98 %.
##   8. DISTINTO DEL CLIP DE 5 POSES: la mano se separa > 0.15 m y el torso
##      > 5 grados en algun instante (son clips de verdad distintos).
##   9. CACHE: la segunda llamada devuelve el MISMO `Animation` (no reconstruye).
##  10. RESPALDO: sin carpeta de referencia, `fitted` devuelve el clip de 5 poses
##      con `fitted = false` y no revienta.
##  11. RETIMING: las tecnicas de `combat.json` que usan estas bases se retimean
##      a su `playback_s` sin perder tracks ni monotonias.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CF := preload("res://scripts/clip_fit.gd")
const CM := preload("res://scripts/clip_measure.gd")
const DATA := preload("res://scripts/combat_data.gd")

## Umbrales. Los dos primeros son el encargo; los demas son la vara que se midio
## en esta rama con margen (ver `docs/m0-clip-fit.md` §4).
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
const KEY_MAX := 30          # tope absoluto; el de cada clip esta en `CLIPS`
const CADENCE_MAX := 0.25    # segundos, hueco mediano maximo entre claves
const DUR_TOL := 0.002
const TWIST_MIN := 0.8       # grados de diferencia deliberada en la muneca
const TWIST_MAX := 5.0
const STEP_RATIO_MIN := 0.90 # femur: 0.97 +/- margen
const STEP_RATIO_MAX := 0.995

## Bases de bloqueo: su "gesto" es una guardia, no un golpe; el pico de la mano
## y el golpe pueden caer al final (marca degenerada) y el test lo admite.
const BLOCK_BASES := [
	"blk front hi", "blk rear hi", "blk rear left", "blk right", "blk thrust",
	"block left upper",
]

## Las piernas ya NO siguen la medida: `clip_fit._plant_feet` las resuelve con IK
## para dejar el pie de apoyo plantado (carril BS). Su fidelidad angular se mide
## aparte (`ik_worst`, informativa) y los presupuestos de contacto/deriva los
## comprueba `test_clip_visual.gd` y `test_visual_audit.gd`.
const IK_BONES := ["thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R"]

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
	print("  %-19s %6s %6s %5s %7s %6s %6s %6s %6s"
			% ["clip", "dur", "claves", "tope", "fuente", "marcas", "p95", "max", "vs5p"])
	for row in summary:
		print("  %-19s %6.3f %6d %5d %7d %6.2f %6.2f %6.2f %6.2f"
				% [row.clip, row.dur, row.keys, row.cap, row.source, row.marks,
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
		var entry: Dictionary = CF.CLIPS[String(name)]
		_check(CF.available(String(name)), "%s tiene volcado (%s)"
				% [name, path.get_file()])
		_check(CF.FALLBACKS.has(String(entry.get("fallback", ""))),
				"%s tiene un respaldo de 5 poses (%s)"
				% [name, String(entry.get("fallback", ""))])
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
		var peak := float(marks.get("peak_frac", -1.0))
		var impact := float(marks.get("impact_frac", -1.0))
		_check(peak > 0.0 and peak <= 1.0,
				"%s marca el pico (%.0f %%)" % [name, 100.0 * peak])
		# en una guardia el pico puede ser el ultimo fotograma; en un golpe no
		var marks_ok := impact >= peak - 1e-6
		if not BLOCK_BASES.has(String(name)):
			marks_ok = marks_ok and impact > peak
		_check(marks_ok, "%s marca el golpe despues del pico (%.0f %%)"
				% [name, 100.0 * impact])
	# las 14 bases tienen al menos una tecnica en los JSON
	var used := {}
	for t in DATA.load_all():
		var animation := String((t as Dictionary).get("animation", "")).to_lower()
		if CF.CLIPS.has(animation):
			used[animation] = true
	_check(used.size() == CF.clips().size(),
			"las %d bases tienen tecnica en combat.json (%d)"
			% [CF.clips().size(), used.size()])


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
	var cap := int((CF.CLIPS[name] as Dictionary).get("max_keys", KEY_MAX))
	var min_keys: int = counts.min()
	var max_keys: int = counts.max()
	_check(min_keys >= KEY_MIN and max_keys <= cap,
			"12-%d claves por track, tope del clip (medido %d..%d)"
			% [cap, min_keys, max_keys])
	_check(int(fit.keys_total) == keys_total,
			"el resumen cuenta las mismas claves (%d)" % keys_total)
	_check(keys_total <= 20 * cap,
			"presupuesto de claves <= 20 tracks x %d (%d)" % [cap, keys_total])
	_check(keys_total < int(fit.source_keys),
			"menos claves que el volcado: %d vs %d (%.0f %% menos)"
			% [keys_total, int(fit.source_keys),
			100.0 * (1.0 - float(keys_total) / float(fit.source_keys))])

	# cadencia: cada track cubre el clip entero y no deja un tramo muerto
	var cadence_bad := 0
	var worst_gap := 0.0
	for bone in fit.tracks:
		var kt: Array = (fit.tracks[bone] as Dictionary).key_times
		if kt.is_empty() or absf(float(kt[0])) > 1e-5 \
				or absf(float(kt[kt.size() - 1]) - float(anim.length)) > DUR_TOL:
			cadence_bad += 1
			continue
		var gaps := []
		for k in range(1, kt.size()):
			gaps.append(float(kt[k]) - float(kt[k - 1]))
		gaps.sort()
		var median := float(gaps[gaps.size() / 2])
		worst_gap = maxf(worst_gap, median)
		if median > CADENCE_MAX:
			cadence_bad += 1
	_check(cadence_bad == 0,
			"cadencia: tracks de 0 a %.3f s, hueco mediano max %.0f ms (<= %.0f)"
			% [float(anim.length), 1000.0 * worst_gap, 1000.0 * CADENCE_MAX])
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
	var marks_ok := peak > 0.05 and peak <= 1.0 and impact >= peak
	if not BLOCK_BASES.has(name):
		marks_ok = marks_ok and impact > peak
	_check(marks_ok, "marcas del gesto dentro del clip (pico %.0f %%, golpe %.0f %%)"
			% [100.0 * peak, 100.0 * impact])

	# --- marcado en el Skeleton3D ---
	_install(anim, "fit")
	ap.play("fit")
	ap.pause()
	var marks_worst := 0.0
	var marks_bone := ""
	var ik_worst := 0.0
	var ik_bone := ""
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
			var smooth: Array = info.get("smooth_times", [])
			for k in key_times.size():
				if absf(float(key_times[k]) - float(t_v)) > 1e-5:
					continue
				# claves que NO son una medida: el calentamiento (t=0 = guardia) y
				# las interpoladas para suavizar un pop (decision de continuidad)
				if bool(info.get("warmup", false)) and k == 0:
					continue
				if _has_time(smooth, float(key_times[k])):
					continue
				var want: Quaternion = (CF.reference_pose(ref, float(ref_times[k]))["bones"]
						as Dictionary)[bone]
				var d := CF.angle_deg(ours[bone], want)
				if IK_BONES.has(String(bone)):
					if d > ik_worst:
						ik_worst = d
						ik_bone = "%s@%.3f" % [bone, float(ref_times[k])]
				elif d > marks_worst:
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
	print("  marcas: peor %.2f grados (%s) | piernas IK %.2f (%s) | cadera %.3f m"
			% [marks_worst, marks_bone, ik_worst, ik_bone, hips_worst])
	_check(marks_worst < MARK_TOL,
			"en las marcas la orientacion esta a < %.0f grados (peor %.2f en %s)"
			% [MARK_TOL, marks_worst, marks_bone])
	_check(ik_worst < 179.0,
			"las piernas con IK se mantienen finitas (< 179 grados; peor %.1f en %s)"
			% [ik_worst, ik_bone])
	_check(hips_worst < HIPS_TOL,
			"la cadera esta a < %.0f cm de la medida (peor %.1f cm)"
			% [HIPS_TOL * 100.0, hips_worst * 100.0])

	# --- curva: 41 tiempos uniformes ---
	var curve := await _curve_errors(anim, ref,
			(fit.get("pops", {}) as Dictionary).get("warmup", []))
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

	# El paso ya no es "97 % del femur": el IK lo sustituye para plantar el pie.
	# Se comprueba que el resumen del IK existe y que la cadera no se mueve.
	var ik: Dictionary = fit.get("ik", {})
	_check(bool(ik.get("planted", false)),
			"las piernas se resolvieron con IK de dos huesos (%d claves de apoyo, %d pasos)"
			% [int(ik.get("support", 0)), int(ik.get("swing", 0))])
	var pops: Dictionary = fit.get("pops", {})
	print("  continuidad: calentamiento %s | claves interpoladas %s"
			% [str(pops.get("warmup", [])), str(pops.get("smooth", {}))])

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
		"cap": cap, "source": int(fit.source_keys), "marks": marks_worst,
		"p95": p95, "max": worst, "diff": diff_hand,
	})


func _curve_errors(anim: Animation, ref: Dictionary,
		warmup: Array = []) -> Dictionary:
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
			if IK_BONES.has(String(bone)):
				continue
			# el primer fotograma de los clips con pop arranca en la guardia (no
			# en el bind): esa ventana es una decision de continuidad, no medida
			if i <= 1 and warmup.has(String(bone)):
				continue
			var want: Quaternion = (CF.reference_pose(ref, t)["bones"] as Dictionary)[bone]
			orients.append(CF.angle_deg(ours[bone], want))
		var w := _ref_world(ref, t)
		for seg in SEGMENTS:
			if IK_BONES.has(String(seg[0])) or IK_BONES.has(String(seg[1])):
				continue
			if i == 0 and (warmup.has(String(seg[0])) or warmup.has(String(seg[1]))):
				continue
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
	var names := ["chop down", "blk front hi", "desperate attack"]
	var fives := {}
	for name in names:
		fives[name] = _fallback_animation(name)
	OS.set_environment(CF.REFERENCE_DIR_ENV, "res://no-existe-clip-fit")
	CF.clear_cache()
	for name in names:
		_check(not CF.available(name), "sin la carpeta, `available(%s)` dice que no" % name)
		var fit: Dictionary = CF.fitted(sk, skel_path, name)
		_check(not bool(fit.fitted), "%s: `fitted` avisa de que es el respaldo" % name)
		_check(fit.anim != null
				and fit.anim.get_track_count() == (fives[name] as Animation).get_track_count(),
				"%s: devuelve el clip de 5 poses (%d tracks)"
				% [name, fit.anim.get_track_count()])
		_check(absf(float(fit.duration) - float((fives[name] as Animation).length)) < 1e-6,
				"%s: con la duracion del clip de 5 poses (%.3f s)"
				% [name, float(fit.duration)])
	OS.set_environment(CF.REFERENCE_DIR_ENV, "")
	CF.clear_cache()
	for name in names:
		var again: Dictionary = CF.fitted(sk, skel_path, name)
		_check(bool(again.fitted), "%s: al volver la referencia, se reconstruye" % name)
		_check(CF.available(name), "%s: `available` vuelve a decir que si" % name)


# --- utilidades -------------------------------------------------------------

func _fallback_animation(name: String) -> Animation:
	var entry: Dictionary = CF.CLIPS.get(name, {})
	var fb := String(entry.get("fallback", "sagital"))
	return CF.FALLBACKS[fb].source_animation(sk, skel_path)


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


func _has_time(times: Array, t: float) -> bool:
	for v in times:
		if absf(float(v) - t) <= 1e-5:
			return true
	return false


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
