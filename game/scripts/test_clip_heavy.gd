extends SceneTree
## Test headless del CUARTO clip propio: el GOLPE PESADO (`clip_heavy.gd`).
##
##   godot --headless --path game -s scripts/test_clip_heavy.gd
##
## NO esta en `scripts/game.ps1` (lo posee otro carril y el clip se prueba
## standalone, igual que `test_clip_downward.gd`). El selector TODAVIA no elige
## este clip (`clip_selector.gd` no se toca en este carril): lo que se comprueba
## aqui es que el clip existe, es distinto del descendente y se retimea sin
## romperse, no que la arena lo use.
##
## Que comprueba:
##   1. TRACKS: 13 (12 de rotacion + la posicion de la cadera), con la clavicula
##      y el yaw de la muneca; cada path apunta a un hueso real; el value es
##      `rest * R` con yaw donde toca.
##   2. POSES: la guardia; el amago MAS ALTO y MAS ATRAS que el del descendente,
##      con el torso ARQUEADO atras y coilado; el impacto con la mano cruzada y
##      adelante y la hoja barriendo adelante-abajo; el SOBREPASO en el que la
##      hoja sigue de largo y la cadera sigue bajando; y el paso corto del pie
##      derecho con los dos tobillos a su altura.
##   3. ARCO: arco vertical, lateral y de PROFUNDIDAD (atras-adelante) de la mano,
##      recorrido, pico de altura, velocidad maxima despues del pico y punta de
##      la hoja por encima de la cabeza sin hundirse en el suelo.
##   4. SUELO: los tobillos a su altura en las seis poses, el pie plantado sin
##      deslizar, el pie del paso de vuelta al final y la cadera solo vertical.
##   5. RETIMING: 6 marcas propias (hesitate, pico al 52 % del playback, impacto
##      en `impact_s`, sobrepaso y playback), duracion, monotonía, el control
##      uniforme del A/B, una tecnica que acaba en el impacto y las 44 tecnicas.
##   6. CONTRA EL DESCENDENTE: con la MISMA tecnica (`heavy downcut`) el amago
##      del pesado llega antes en fraccion pero MUCHO mas tarde en segundos, mas
##      atras, con mas coilado, con paso y con sobrepaso; el descendente no
##      tiene nada de eso.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CH := preload("res://scripts/clip_heavy.gd")
const CD := preload("res://scripts/clip_downward.gd")
const BP := preload("res://scripts/bone_pose.gd")
const CM := preload("res://scripts/clip_measure.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.02
const GUARD := 0
const RISE := 1
const AMAGO := 2
const STRUCK := 3
const PAST := 4
const BACK := 5

const ARC_DOWN_MIN := 0.75     # arco vertical de la mano (m); medido 0.82
const ARC_LAT_MIN := 0.70      # arco lateral (m); medido 0.94
const ARC_DEPTH_MIN := 0.70    # arco atras-adelante (m); medido 0.88
const PATH_MIN := 3.70         # recorrido de la mano (m); medido 4.18
const BLADE_UP := 2.30        # punta de la hoja en el amago (m); medido 2.63
const DROP_MIN := 0.60        # caida de la mano amago -> impacto (m); 0.72
const STEP_MIN := 0.20        # paso corto del pie derecho (m); medido 0.32
const ANKLE_TOL := 0.02       # tobillos a 2 cm de su altura de reposo
const FOOT_SLIDE := 0.02      # deriva del pie plantado (m)
const TOE_MAX := 0.10         # punta del pie sobre el suelo
const BLADE_FLOOR := -0.10    # la punta de la hoja no se hunde mas de 10 cm

## La tecnica de referencia de este clip: `heavy downcut` (combat.json).
const TECH := {"id": "HEAVY", "phases": {"hesitate_s": 0.233, "impact_s": 0.881},
	"playback_s": 1.167}

var failures := 0
var model_root: Node3D
var sk: Skeleton3D
var katana: MeshInstance3D
var ap: AnimationPlayer
var skel_path := ""
var rest: Dictionary
var upper := -1
var fore := -1
var hand := -1
var hips := -1
var chest := -1
var wrist := -1

## Indice de pose -> snapshot.
var poses := {}


func _initialize() -> void:
	print("== clip GOLPE PESADO M0 ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	katana = _find_katana(model_root)
	if sk == null or katana == null:
		_fail("faltan Skeleton3D o katana")
		quit(1)
		return
	upper = sk.find_bone(CH.BONE_SHOULDER)
	fore = sk.find_bone(CH.BONE_ELBOW)
	hand = sk.find_bone(CH.BONE_WRIST)
	wrist = hand
	hips = sk.find_bone(CH.BONE_HIPS)
	chest = sk.find_bone("chest")
	skel_path = String(model_root.get_path_to(sk))
	rest = CM.rest_positions(sk)
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	_run()


func _run() -> void:
	await process_frame
	await _test_tracks()
	await _test_poses()
	await _test_arc()
	await _test_ground()
	await _test_retime()
	await _test_vs_downward()
	await process_frame
	if failures == 0:
		print("\n== CLIP GOLPE PESADO OK ==")
	else:
		print("\n== FALLOS CLIP GOLPE PESADO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tracks() -> void:
	print("\n-- tracks --")
	var src := CH.source_animation(sk, skel_path)
	_check(src.get_track_count() == 13,
			"13 tracks (12 de rotacion + la cadera): %d" % src.get_track_count())
	var paths: Array[String] = []
	for ti in src.get_track_count():
		paths.append(String(src.track_get_path(ti)))
	for pair in [[CH.BONE_CLAVICLE, "clavicula"], [CH.BONE_SHOULDER, "hombro"],
			[CH.BONE_ELBOW, "antebrazo"], [CH.BONE_WRIST, "muneca"],
			["spine", "spine"], ["chest", "pecho"], ["thigh.R", "muslo derecho"],
			["shin.L", "pantorrilla izquierda"], ["foot.R", "pie derecho"],
			["foot.L", "pie izquierdo"], [CH.BONE_HIPS, "cadera"]]:
		_check(paths.has("%s:%s" % [skel_path, pair[0]]),
				"track de %s apunta al hueso real" % pair[1])
	_check(src.length > 0.99 and src.length < 1.01,
			"clip de origen de 1 s (%.3f)" % src.length)

	# el value de la clave incluye el rest: `rest * R` y no `R` suelto
	var ti2 := _track_of(src, CH.BONE_SHOULDER)
	var q: Quaternion = src.track_get_key_value(ti2, AMAGO)
	var rest_q := sk.get_bone_rest(upper).basis.get_rotation_quaternion()
	var expected := BP.local_basis(sk, upper, float(CH.SHOULDER[AMAGO]),
			float(CH.SHOULDER_YAW[AMAGO])).get_rotation_quaternion()
	_check(q.is_equal_approx(expected), "clave del hombro == BonePose.local_basis (rest * R)")
	_check(absf(q.angle_to(rest_q) - expected.angle_to(rest_q)) < 1e-4,
			"la clave no es el angulo suelto: desvio contra el rest %.3f rad"
			% q.angle_to(rest_q))
	var sin_yaw := BP.local_basis(sk, upper, float(CH.SHOULDER[AMAGO]), 0.0) \
			.get_rotation_quaternion()
	_check(q.angle_to(sin_yaw) > 0.20,
			"el yaw del hombro cambia la clave %.0f grados" % rad_to_deg(q.angle_to(sin_yaw)))

	var tc := _track_of(src, "chest")
	var qc: Quaternion = src.track_get_key_value(tc, AMAGO)
	var expected_c := BP.local_basis(sk, chest, float(CH.CHEST[AMAGO]),
			float(CH.CHEST_YAW[AMAGO])).get_rotation_quaternion()
	_check(qc.is_equal_approx(expected_c), "clave del pecho incluye el yaw (coilado)")

	# el yaw de la muneca orienta la hoja: la clave no es solo pitch
	var tw := _track_of(src, CH.BONE_WRIST)
	var qw: Quaternion = src.track_get_key_value(tw, STRUCK)
	var expected_w := BP.local_basis(sk, wrist, float(CH.WRIST[STRUCK]),
			float(CH.WRIST_YAW[STRUCK])).get_rotation_quaternion()
	_check(qw.is_equal_approx(expected_w), "clave de la muneca incluye el yaw de la hoja")
	var w_only := BP.local_basis(sk, wrist, float(CH.WRIST[STRUCK]), 0.0) \
			.get_rotation_quaternion()
	_check(qw.angle_to(w_only) > 0.20,
			"el yaw de la muneca cambia la clave %.0f grados"
			% rad_to_deg(qw.angle_to(w_only)))

	# track de cadera: POSICION LOCAL (rest + desplazamiento), no el desplazamiento
	var ht := _hips_track(src)
	_check(ht >= 0, "el track de la cadera es de tipo POSITION_3D")
	if ht >= 0:
		var p0: Vector3 = src.track_get_key_value(ht, 0)
		var p3: Vector3 = src.track_get_key_value(ht, STRUCK)
		var p4: Vector3 = src.track_get_key_value(ht, PAST)
		var rest0 := BP.local_position(sk, hips, CH.source_hips_drop(0))
		_check(p0.distance_to(rest0) < 1e-5,
				"clave de cadera en la guardia = rest local + pose 0 (%s)" % p0)
		_check(absf((p3.y - p0.y)
				- (float(CH.HIPS_DROP[STRUCK]) - float(CH.HIPS_DROP[GUARD]))) < 1e-4,
				"en el impacto la cadera baja %.3f m" % (p3.y - p0.y))
		_check(p4.y < p3.y - 0.02,
				"en el sobrepaso la cadera sigue bajando (%.3f -> %.3f)" % [p3.y, p4.y])

	var idle := CH.rest_animation(sk, skel_path)
	_check(idle.get_track_count() == 13,
			"el clip de reposo lleva los mismos 13 tracks (%d)" % idle.get_track_count())
	_check(_hips_track(idle) >= 0, "el reposo tambien lleva el track de cadera")
	var same_paths := true
	for ti3 in src.get_track_count():
		if not _has_path(idle, String(src.track_get_path(ti3))):
			same_paths = false
	_check(same_paths, "reposo y clip animan exactamente los mismos huesos")


func _test_poses() -> void:
	print("\n-- poses (choreografia del golpe pesado) --")
	var src := CH.source_animation(sk, skel_path)
	_install("src", src)
	ap.play("src")
	ap.pause()

	for i in CH.SRC_MARKS.size():
		await _seek(float(CH.SRC_MARKS[i]))
		poses[i] = _snapshot()

	var guard: Dictionary = poses[GUARD]
	var rise: Dictionary = poses[RISE]
	var amago: Dictionary = poses[AMAGO]
	var hit: Dictionary = poses[STRUCK]
	var past: Dictionary = poses[PAST]
	print("  mano rel cadera: subida %s | amago %s | impacto %s | sobrepaso %s"
			% [rise.hand_rel_hips, amago.hand_rel_hips, hit.hand_rel_hips,
				past.hand_rel_hips])
	print("  punta hoja: amago (%+.2f, %.2f, %+.2f) | impacto (%+.2f, %.2f, %+.2f) | sobrepaso (%+.2f, %.2f, %+.2f)"
			% [amago.tip.x, amago.tip.y, amago.tip.z, hit.tip.x, hit.tip.y, hit.tip.z,
				past.tip.x, past.tip.y, past.tip.z])
	print("  torsion del torso (linea de hombros): subida %.0f | amago %.0f | impacto %.0f | sobrepaso %.0f"
			% [rise.chest_yaw, amago.chest_yaw, hit.chest_yaw, past.chest_yaw])
	print("  inclinacion del torso: amago %+.0f | impacto %+.0f | codo amago %.0f / impacto %.0f"
			% [amago.torso_pitch, hit.torso_pitch, amago.elbow, hit.elbow])
	print("  paso (m): amago %.3f | impacto %.3f | sobrepaso %.3f"
			% [amago.step, hit.step, past.step])

	# ---- guardia ----
	_check(guard.hand.y < guard.shoulder.y - 0.2,
			"guardia: la mano cuelga (dy=%+.2f)" % (guard.hand.y - guard.shoulder.y))
	_check(guard.hand.x < 0.0, "guardia: la mano en el lado derecho (x=%+.2f)" % guard.hand.x)
	_check(absf(guard.chest_yaw) < 3.0, "guardia: torso de frente (yaw=%+.1f)" % guard.chest_yaw)
	_check(absf(guard.torso_pitch) < 15.0,
			"guardia: el torso apenas se inclina (%.1f grados, la referencia -6.5)"
			% guard.torso_pitch)

	# ---- subida (la marca del hesitate): el arma ya arranca ----
	_check(rise.hand_rel_hips.y > guard.hand_rel_hips.y + 0.15,
			"subida: la mano ya sube (dy=%+.2f sobre la cadera)"
			% (rise.hand_rel_hips.y - guard.hand_rel_hips.y))
	_check(rise.chest_yaw < -25.0,
			"subida: el torso ya empieza a enrollarse (%.0f grados de cara)" % rise.chest_yaw)

	# ---- amago: el punto mas alto y MAS ATRAS ----
	_check(amago.hand_rel_hips.y > 0.70,
			"amago: la mano %.2f m sobre la cadera" % amago.hand_rel_hips.y)
	_check(amago.hand_rel_hips.y > rise.hand_rel_hips.y + 0.25,
			"amago: sigue subiendo despues de la subida (%.2f -> %.2f)"
			% [rise.hand_rel_hips.y, amago.hand_rel_hips.y])
	_check(amago.hand_rel_hips.z > 0.35,
			"amago: la mano queda ATRAS de la cadera (z=%+.2f m; el descendente 0.12 por delante)"
			% amago.hand_rel_hips.z)
	_check(amago.tip.y > BLADE_UP,
			"amago: la hoja por encima de la cabeza (punta y=%.2f)" % amago.tip.y)
	_check(amago.tip.z > 0.60,
			"amago: la hoja apunta ATRAS (punta z=%+.2f)" % amago.tip.z)
	_check(amago.torso_pitch > 0.0,
			"amago: el torso se ARQUEA atras (%+.1f grados; la referencia +6.3)"
			% amago.torso_pitch)
	_check(amago.chest_yaw < -60.0,
			"amago: torso COILADO %.0f grados (cara; linea de hombros %.0f)"
			% [amago.chest_yaw, amago.torso_yaw])
	_check(amago.elbow > 55.0 and amago.elbow < 115.0,
			"amago: el codo a %.0f grados (flexion %.0f)" % [amago.elbow, 180.0 - amago.elbow])
	var amago_highest := true
	for i in [RISE, STRUCK, PAST]:
		if (poses[i] as Dictionary).hand_rel_hips.y > amago.hand_rel_hips.y + 1e-4:
			amago_highest = false
	_check(amago_highest, "amago: es el punto mas alto de la mano del clip")

	# ---- impacto ----
	_check(amago.hand_rel_hips.y - hit.hand_rel_hips.y > DROP_MIN,
			"impacto: la mano CAE %.2f m desde el amago"
			% (amago.hand_rel_hips.y - hit.hand_rel_hips.y))
	_check(hit.hand_rel_hips.y < 0.12,
			"impacto: la mano a la altura de la cadera (y=%+.2f)" % hit.hand_rel_hips.y)
	_check(hit.hand_rel_hips.x > 0.20,
			"impacto: la mano CRUZA a la izquierda (x=%+.2f rel cadera)" % hit.hand_rel_hips.x)
	_check(hit.hand_rel_hips.z < -0.15,
			"impacto: la mano adelante (z=%+.2f)" % hit.hand_rel_hips.z)
	_check(hit.tip.z < -1.00,
			"impacto: la hoja barre ADELANTE (punta z=%+.2f)" % hit.tip.z)
	_check(hit.tip.y < 0.60,
			"impacto: la hoja baja (punta y=%.2f)" % hit.tip.y)
	_check(hit.tip.y < amago.tip.y - 1.80,
			"impacto: la hoja baja %.2f m desde el amago" % (amago.tip.y - hit.tip.y))
	_check(hit.elbow > 150.0,
			"impacto: el codo se abre a %.0f grados (casi recto)" % hit.elbow)
	_check(hit.torso_pitch < -25.0,
			"impacto: el torso cae adelante (%.0f grados; la referencia -20.9)"
			% hit.torso_pitch)
	_check(hit.chest_yaw > 35.0,
			"impacto: el torso cruza a la izquierda (%.0f grados de cara; linea %.0f)"
			% [hit.chest_yaw, hit.torso_yaw])
	_check(hit.chest_yaw - amago.chest_yaw > 100.0,
			"el torso gira %.0f grados entre el amago y el impacto"
			% (hit.chest_yaw - amago.chest_yaw))

	# ---- paso corto ----
	_check(absf(hit.step) > STEP_MIN,
			"impacto: el pie derecho da un paso de %.2f m" % absf(hit.step))
	_check(hit.step < -STEP_MIN,
			"impacto: el pie derecho va ADELANTE (step=%+.2f)" % hit.step)
	_check(absf(amago.step) < 0.02,
			"amago: los pies siguen plantados antes del paso (%.3f)" % amago.step)

	# ---- sobrepaso ----
	_check(past.tip.x > hit.tip.x + 0.25,
			"sobrepaso: la hoja sigue de largo %.2f m a la izquierda"
			% (past.tip.x - hit.tip.x))
	_check(past.chest_yaw > hit.chest_yaw + 8.0,
			"sobrepaso: el torso sobrepasa (%.0f -> %.0f grados)"
			% [hit.chest_yaw, past.chest_yaw])
	_check(past.hips.y < hit.hips.y - 0.02,
			"sobrepaso: la cadera sigue bajando (%.3f -> %.3f m)" % [hit.hips.y, past.hips.y])
	_check(absf(past.step) > absf(hit.step) - 0.01,
			"sobrepaso: el paso no retrocede (%.2f -> %.2f m)" % [hit.step, past.step])
	_check(past.hand_rel_hips.x > hit.hand_rel_hips.x,
			"sobrepaso: la mano sigue cruzando (x %+.2f -> %+.2f)"
			% [hit.hand_rel_hips.x, past.hand_rel_hips.x])

	# ---- coherencia con el setter de referencia (BonePose) ----
	ap.stop()
	_pose_with_bonepose(STRUCK)
	await process_frame
	var ref := _snapshot()
	_check(ref.hand.distance_to(hit.hand) < TOL,
			"BonePose y las claves coinciden en la mano (d=%.3f)"
			% ref.hand.distance_to(hit.hand))
	_check(ref.chest.distance_to(hit.chest) < TOL,
			"BonePose y las claves coinciden en el pecho (d=%.3f)"
			% ref.chest.distance_to(hit.chest))
	_check(ref.hips.distance_to(hit.hips) < TOL,
			"BonePose y las claves coinciden en la cadera (d=%.3f)"
			% ref.hips.distance_to(hit.hips))
	_check(ref.tip.distance_to(hit.tip) < TOL,
			"BonePose y las claves coinciden en la punta de la hoja (d=%.3f)"
			% ref.tip.distance_to(hit.tip))
	_reset_all()

	# ---- rigidez del brazo ----
	var r_guard: float = (guard.hand as Vector3).distance_to(guard.shoulder)
	var r_hit: float = (hit.hand as Vector3).distance_to(hit.shoulder)
	var amago_reach: float = (amago.hand as Vector3).distance_to(amago.shoulder)
	_check(absf(float(hit.seg_upper) - float(guard.seg_upper)) < 0.005,
			"el humero conserva su longitud (%.3f m)" % float(hit.seg_upper))
	_check(absf(float(hit.seg_fore) - float(guard.seg_fore)) < 0.005,
			"el antebrazo conserva su longitud (%.3f m)" % float(hit.seg_fore))
	_check(r_hit <= r_guard + 0.02,
			"la mano no se sale del brazo (%.3f <= %.3f m)" % [r_hit, r_guard])
	_check(amago_reach < r_guard - 0.08,
			"en el amago el codo acerca la mano (%.3f vs %.3f m)" % [amago_reach, r_guard])


func _test_arc() -> void:
	print("\n-- arco de la mano --")
	var src := CH.source_animation(sk, skel_path)
	_install("arc", src)
	ap.play("arc")
	ap.pause()
	var n := 40
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var min_z := INF
	var max_z := -INF
	var path := 0.0
	var prev := Vector3.ZERO
	var peak_y := -INF
	var peak_frac := 0.0
	var max_speed := 0.0
	var speed_frac := 0.0
	var tip_max := -INF
	var tip_min := INF
	var dt := src.length / float(n)
	for i in n + 1:
		await _seek(src.length * float(i) / float(n))
		var rel: Vector3 = _hand_rel_hips()
		if i > 0:
			var d := rel.distance_to(prev)
			path += d
			if d / dt > max_speed:
				max_speed = d / dt
				speed_frac = float(i) / float(n)
		prev = rel
		if rel.y > peak_y:
			peak_y = rel.y
			peak_frac = float(i) / float(n)
		var tip := _tip()
		tip_max = maxf(tip_max, tip.y)
		tip_min = minf(tip_min, tip.y)
		min_x = minf(min_x, rel.x)
		max_x = maxf(max_x, rel.x)
		min_y = minf(min_y, rel.y)
		max_y = maxf(max_y, rel.y)
		min_z = minf(min_z, rel.z)
		max_z = maxf(max_z, rel.z)
	var down := max_y - min_y
	var lateral := max_x - min_x
	var depth := max_z - min_z
	print("  y %+.2f..%+.2f (arco %.2f) | x %+.2f..%+.2f (arco %.2f) | z %+.2f..%+.2f (arco %.2f)"
			% [min_y, max_y, down, min_x, max_x, lateral, min_z, max_z, depth])
	print("  recorrido %.2f m | pico y %+.2f al %.0f %% | vel max %.1f m/s al %.0f %%"
			% [path, peak_y, peak_frac * 100.0, max_speed, speed_frac * 100.0])
	print("  punta de la hoja: max %.2f m | min %+.2f m" % [tip_max, tip_min])
	_check(min_y < 0.10, "la mano baja hasta la cadera (y min=%+.2f)" % min_y)
	_check(max_y > 0.70, "la mano sube a la altura de la cabeza (y max=%+.2f)" % max_y)
	_check(down > ARC_DOWN_MIN,
			"arco vertical %.2f m (> %.2f; el descendente 0.82)" % [down, ARC_DOWN_MIN])
	_check(lateral > ARC_LAT_MIN,
			"arco lateral %.2f m (> %.2f; el descendente 0.66)" % [lateral, ARC_LAT_MIN])
	_check(depth > ARC_DEPTH_MIN,
			"arco de profundidad %.2f m (> %.2f; el descendente 0.56)"
			% [depth, ARC_DEPTH_MIN])
	_check(path > PATH_MIN,
			"recorrido de la mano %.2f m (> %.2f; el descendente 3.27)" % [path, PATH_MIN])
	_check(peak_frac > 0.45 and peak_frac < 0.60,
			"el pico de altura cae al %.0f %% (la referencia 52 %%)" % (peak_frac * 100.0))
	_check(speed_frac > peak_frac,
			"la velocidad maxima (%.0f %%) llega DESPUES del pico (%.0f %%)"
			% [speed_frac * 100.0, peak_frac * 100.0])
	_check(max_z > 0.40 and min_z < -0.15,
			"la mano va de atras (%+.2f) a adelante (%+.2f)" % [max_z, min_z])
	_check(tip_max > BLADE_UP, "la hoja pasa por encima de la cabeza (y max=%.2f)" % tip_max)
	_check(tip_min > BLADE_FLOOR,
			"la punta de la hoja no se hunde (peor y=%+.2f, limite %.2f)"
			% [tip_min, BLADE_FLOOR])


func _test_ground() -> void:
	print("\n-- cadera y pies --")
	var src := CH.source_animation(sk, skel_path)
	_install("ground", src)
	ap.play("ground")
	ap.pause()

	# las seis poses: los dos tobillos a su altura y las dos plantas planas
	var ankle_rest := float(rest["pos"]["foot.R"].y)
	var worst_pose := 0.0
	var worst_toe := 0.0
	for i in CH.SRC_MARKS.size():
		await _seek(float(CH.SRC_MARKS[i]))
		var hr := _bone_pos("foot.R").y
		var hl := _bone_pos("foot.L").y
		worst_pose = maxf(worst_pose, maxf(absf(hr - ankle_rest), absf(hl - ankle_rest)))
		worst_toe = maxf(worst_toe, maxf(_toe_y("foot.R"), _toe_y("foot.L")))
	print("  en las 6 poses: tobillos a %.3f m de su altura | punta peor %.3f"
			% [worst_pose, worst_toe])
	_check(worst_pose < ANKLE_TOL,
			"los dos tobillos a < %.0f cm de su altura en las 6 poses (peor %.3f m)"
			% [ANKLE_TOL * 100.0, worst_pose])
	_check(worst_toe < TOE_MAX,
			"ninguna punta se hunde ni se despega (peor y=%.3f)" % worst_toe)

	# barrido: el pie plantado no desliza y el del paso vuelve a su sitio
	await _seek(0.0)
	var left0 := _bone_pos("foot.L")
	var right0 := _bone_pos("foot.R")
	var hips0 := _bone_pos("hips")
	var slide_left := 0.0
	var slide_right := 0.0
	var hips_h := 0.0
	var worst_ankle := 0.0
	for i in 25:
		await _seek(src.length * float(i) / 24.0)
		var fl := _bone_pos("foot.L")
		var fr := _bone_pos("foot.R")
		slide_left = maxf(slide_left, Vector2(fl.x - left0.x, fl.z - left0.z).length())
		slide_right = maxf(slide_right, Vector2(fr.x - right0.x, fr.z - right0.z).length())
		var hp := _bone_pos("hips")
		hips_h = maxf(hips_h, Vector2(hp.x - hips0.x, hp.z - hips0.z).length())
		worst_ankle = maxf(worst_ankle, absf(fl.y - left0.y))
		worst_ankle = maxf(worst_ankle, absf(fr.y - right0.y))
	print("  deriva pie plantado %.4f m | pie del paso %.3f m | cadera horiz %.5f | tobillo %.3f"
			% [slide_left, slide_right, hips_h, worst_ankle])
	_check(slide_left < FOOT_SLIDE,
			"el pie plantado no desliza (deriva %.4f m)" % slide_left)
	_check(slide_right > 0.20,
			"el pie del paso SI se mueve (%.3f m)" % slide_right)
	_check(worst_ankle < ANKLE_TOL,
			"los tobillos no suben ni bajan durante el paso (%.3f m)" % worst_ankle)
	_check(hips_h < 1e-4,
			"la cadera solo se mueve en vertical (horizontal %.5f m)" % hips_h)
	await _seek(float(CH.SRC_MARKS[BACK]))
	var end_r := _bone_pos("foot.R")
	_check(end_r.distance_to(right0) < 0.01,
			"al final el pie del paso vuelve a su sitio (d=%.4f m)"
			% end_r.distance_to(right0))

	# el punto mas bajo de la cadera es el sobrepaso, no el impacto
	var drops := []
	for i in CH.SRC_MARKS.size():
		await _seek(float(CH.SRC_MARKS[i]))
		drops.append(_bone_pos("hips").y)
	_check(float(drops[PAST]) < float(drops[STRUCK]) - 0.02,
			"la cadera llega a su punto mas bajo en el sobrepaso (%.3f < %.3f)"
			% [drops[PAST], drops[STRUCK]])
	_check(float(drops[STRUCK]) < float(drops[AMAGO]) - 0.02,
			"y baja del amago al impacto (%.3f < %.3f)" % [drops[STRUCK], drops[AMAGO]])


func _test_retime() -> void:
	print("\n-- retiming propio (6 marcas) --")
	var clip := CH.build(sk, skel_path, TECH)
	_check(bool(clip.valid), "el retimer de la tecnica es valido")
	var anim: Animation = clip.anim
	var rtm = clip.retimer
	_check(rtm.src_marks.size() == 6, "6 marcas de origen: %d" % rtm.src_marks.size())
	_check(anim.get_track_count() == 13, "el retimeado conserva los 13 tracks")
	_check(absf(anim.length - float(clip.duration)) < 0.002,
			"duracion == playback medido (%.3f vs %.3f)" % [anim.length, clip.duration])
	_check(absf(float(rtm.dst_marks[1]) - 0.233) < 0.002,
			"la subida cae en el hesitate medido (%.3f s)" % float(rtm.dst_marks[1]))
	_check(absf(float(rtm.dst_marks[2]) - 0.52 * 1.167) < 0.002,
			"el amago cae en el 52 %% del playback = 0.607 s (%.3f)"
			% float(rtm.dst_marks[2]))
	_check(absf(float(rtm.dst_marks[3]) - 0.881) < 0.002,
			"el impacto cae en impact_s (%.3f s)" % float(rtm.dst_marks[3]))
	_check(float(rtm.dst_marks[4]) > float(rtm.dst_marks[3]) + 0.05,
			"el sobrepaso cae despues del impacto (%.3f s)" % float(rtm.dst_marks[4]))
	_check(absf(float(rtm.dst_marks[5]) - 1.167) < 0.002,
			"la recuperacion cierra en el playback (%.3f s)" % float(rtm.dst_marks[5]))

	_install("ret", anim)
	ap.play("ret")
	ap.pause()
	await _seek(0.881)
	var hit_hand := _hand_rel_hips()
	var hit_tip := _tip()
	print("  impacto retimeado: mano (%.2f, %+.2f, %+.2f) | punta (%.2f, %.2f, %+.2f)"
			% [hit_hand.x, hit_hand.y, hit_hand.z, hit_tip.x, hit_tip.y, hit_tip.z])
	_check(hit_hand.x > 0.20, "pose de impacto conservada: la mano cruza (x=%+.2f)" % hit_hand.x)
	_check(hit_hand.y < 0.12, "pose de impacto conservada: la mano baja (y=%+.2f)" % hit_hand.y)
	_check(hit_tip.z < -1.00, "pose de impacto conservada: la hoja va adelante (z=%+.2f)"
			% hit_tip.z)
	await _seek(0.52 * 1.167)
	_check(_tip().y > BLADE_UP, "amago conservado tras retimear: hoja arriba (y=%.2f)"
			% _tip().y)
	_check(_hand_rel_hips().y > 0.70,
			"amago conservado: la mano %.2f m sobre la cadera" % _hand_rel_hips().y)

	var mono := true
	for ti in anim.get_track_count():
		var prev_t := -INF
		for k in anim.track_get_key_count(ti):
			var t := anim.track_get_key_time(ti, k)
			if t < prev_t - 1e-9:
				mono = false
			prev_t = t
	_check(mono, "claves monotonas en todos los tracks")

	# el tramo del golpe es mas lento que en el descendente: 0.274 s de caida
	var fall := float(rtm.dst_marks[3]) - float(rtm.dst_marks[2])
	_check(absf(fall - 0.274) < 0.003,
			"la caida del amago al impacto dura %.3f s (la referencia 0.274)" % fall)

	var uni := CH.uniform_variant(clip)
	var utimes := _key_times(uni, 0)
	_check(utimes.size() == 6, "control uniforme: 6 claves (%d)" % utimes.size())
	if utimes.size() == 6:
		var ok := true
		for i in 6:
			if absf(float(utimes[i]) - 1.167 * float(i) / 5.0) > 0.002:
				ok = false
		_check(ok, "control uniforme: 0 / 20 / 40 / 60 / 80 / 100 %% de 1.167 s")
	var same := true
	for ti in clip.source.get_track_count():
		var nk := mini(clip.source.track_get_key_count(ti), uni.track_get_key_count(ti))
		for k in nk:
			var qa: Variant = clip.source.track_get_key_value(ti, k)
			var qb: Variant = uni.track_get_key_value(ti, k)
			if qa is Quaternion and qb is Quaternion:
				if not (qa as Quaternion).is_equal_approx(qb as Quaternion):
					same = false
			elif qa is Vector3 and qb is Vector3:
				if not (qa as Vector3).is_equal_approx(qb as Vector3):
					same = false
	_check(same, "el control A/B usa las MISMAS poses (solo cambia el tiempo)")

	# tecnica que termina en el impacto: 4 marcas y el tajo no se pierde
	var cut := {"id": "CUT", "phases": {"hesitate_s": 0.30, "impact_s": 0.60},
		"playback_s": 0.60}
	var cut_clip := CH.build(sk, skel_path, cut)
	_check(cut_clip.retimer.src_marks.size() == 4,
			"clip que termina en el impacto: 4 marcas (%d)"
			% cut_clip.retimer.src_marks.size())
	_check(bool(cut_clip.valid) and cut_clip.anim.get_track_count() == 13,
			"ese clip sigue teniendo 13 tracks")

	# las 44 tecnicas del CSV: clip valido, monotono, duracion y pico
	var techs: Array = DATA.load_all()
	var bad := 0
	var bad_mono := 0
	var bad_len := 0
	var bad_peak := 0
	var bad_dst := 0
	for t in techs:
		var c := CH.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		var h := maxf(float((t as Dictionary).phases.get("hesitate_s", 0.0)), 0.001)
		var P := float(t.playback_s)
		var dst: PackedFloat64Array = c.retimer.dst_marks
		if float(dst[2]) <= float(dst[1]) or float(dst[2]) >= float(dst[3]):
			bad_peak += 1
		elif absf(float(dst[2]) - 0.52 * P) > 0.003 and float(h) < 0.52 * P and 0.52 * P < float(dst[3]):
			bad_peak += 1
		for i in range(1, dst.size()):
			if float(dst[i]) <= float(dst[i - 1]):
				bad_dst += 1
				break
		for ti in c.anim.get_track_count():
			var prev_t := -INF
			for k in c.anim.track_get_key_count(ti):
				var kt: float = c.anim.track_get_key_time(ti, k)
				if kt <= prev_t:
					bad_mono += 1
					break
				prev_t = kt
		if absf(c.anim.length - P) > 0.002:
			bad_len += 1
	print("  tecnicas=%d  invalidas=%d  no-monotonas=%d  longitud_mal=%d  pico_mal=%d  dst_mal=%d"
			% [techs.size(), bad, bad_mono, bad_len, bad_peak, bad_dst])
	_check(techs.size() >= 40, "se cargaron las tecnicas del CSV (%d)" % techs.size())
	_check(bad == 0 and bad_mono == 0 and bad_len == 0 and bad_peak == 0 and bad_dst == 0,
			"las 44 tecnicas se retimean sin romper el clip pesado")


func _test_vs_downward() -> void:
	print("\n-- diferencia medida contra el clip DESCENDENTE --")
	var heavy := CH.build(sk, skel_path, TECH)
	var down := CD.build(sk, skel_path, TECH)
	var h: Dictionary = await _sample_clip(heavy, 41)
	var d: Dictionary = await _sample_clip(down, 41)
	print("  pesado:   pico de la mano y %.2f al %.0f %% (%.3f s) | mano z %+.2f en el pico"
			% [h.peak_y, h.peak_frac * 100.0, h.peak_t, h.peak_z])
	print("  descendente: pico de la mano y %.2f al %.0f %% (%.3f s) | mano z %+.2f en el pico"
			% [d.peak_y, d.peak_frac * 100.0, d.peak_t, d.peak_z])
	print("  pesado:   torso %+.0f grados y coilado %.0f en el pico | paso %.2f m | recorrido %.2f m"
			% [h.peak_torso, h.peak_yaw, h.max_step, h.path])
	print("  descendente: torso %+.0f grados y coilado %.0f en el pico | paso %.2f m | recorrido %.2f m"
			% [d.peak_torso, d.peak_yaw, d.max_step, d.path])
	_check(h.peak_t > d.peak_t + 0.25,
			"el amago del pesado llega %.2f s mas tarde (%.3f vs %.3f s)"
			% [h.peak_t - d.peak_t, h.peak_t, d.peak_t])
	_check(h.peak_frac > 0.45 and d.peak_frac < 0.30,
			"el pico del pesado esta al %.0f %% del clip y el del descendente al %.0f %%"
			% [h.peak_frac * 100.0, d.peak_frac * 100.0])
	_check(h.peak_y > d.peak_y - 0.05,
			"la mano sube igual de alto (%.2f vs %.2f m sobre la cadera)"
			% [h.peak_y, d.peak_y])
	_check(h.peak_z > d.peak_z + 0.30,
			"el amago del pesado va %.2f m mas ATRAS (z %+.2f vs %+.2f)"
			% [h.peak_z - d.peak_z, h.peak_z, d.peak_z])
	_check(h.peak_yaw > d.peak_yaw + 40.0,
			"el torso del pesado va %.0f grados mas coilado (%.0f vs %.0f)"
			% [h.peak_yaw - d.peak_yaw, h.peak_yaw, d.peak_yaw])
	_check(h.peak_torso > d.peak_torso + 20.0,
			"el torso del pesado se arquea atras y el del descendente va adelante (%.0f vs %.0f)"
			% [h.peak_torso, d.peak_torso])
	_check(h.max_step > 0.20 and d.max_step < 0.05,
			"el pesado da un paso de %.2f m y el descendente %.2f m"
			% [h.max_step, d.max_step])
	_check(h.path > d.path + 0.50,
			"el pesado recorre %.2f m con la mano y el descendente %.2f m" % [h.path, d.path])
	_check(h.tip_forward < d.tip_forward - 0.30,
			"la hoja del pesado llega %.2f m mas adelante (z %.2f vs %.2f)"
			% [d.tip_forward - h.tip_forward, h.tip_forward, d.tip_forward])
	_check(h.peak_tip > d.peak_tip - 0.10,
			"la hoja sube igual de alto en el amago (%.2f vs %.2f m)"
			% [h.peak_tip, d.peak_tip])
	# sobrepaso: en el pesado la cadera sigue bajando despues del impacto
	_check(h.hips_after < h.hips_at - 0.02,
			"el pesado hunde la cadera despues del impacto (%.3f -> %.3f)"
			% [h.hips_at, h.hips_after])
	_check(d.hips_after > d.hips_at - 0.005,
			"el descendente no tiene sobrepaso: la cadera no sigue bajando (%.3f -> %.3f)"
			% [d.hips_at, d.hips_after])


# --- utilidades -------------------------------------------------------------

## Recorre un clip retimeado y devuelve los numeros que distinguen los dos
## gestos: donde y cuando esta el pico de la mano, el torso en ese punto, el
## paso maximo, el recorrido, la punta de la hoja y la cadera antes/despues del
## impacto. Se mide sobre la MISMA tecnica (`heavy downcut`) para los dos clips.
func _sample_clip(clip: Dictionary, n: int) -> Dictionary:
	var anim: Animation = clip.anim
	var dur := float(anim.length)
	var impact := float(clip.retimer.dst_marks[3])
	_install("cmp", anim)
	ap.play("cmp")
	ap.pause()
	var out := {
		"peak_y": -INF, "peak_frac": 0.0, "peak_t": 0.0, "peak_z": 0.0,
		"peak_yaw": 0.0, "peak_torso": 0.0, "peak_tip": -INF,
		"max_step": 0.0, "path": 0.0, "tip_forward": 0.0,
		"hips_at": 0.0, "hips_after": 0.0,
	}
	var prev := Vector3.ZERO
	for i in n:
		var t := dur * float(i) / float(n - 1)
		await _seek(t)
		var m := CM.measure(sk, rest)
		var rel: Vector3 = m["_hand_rel"]
		if i > 0:
			out.path = float(out.path) + rel.distance_to(prev)
		prev = rel
		if rel.y > float(out.peak_y) + 1e-4:
			out.peak_y = rel.y
			out.peak_frac = t / dur
			out.peak_t = t
			out.peak_z = rel.z
			out.peak_yaw = m["torso_yaw_deg"]
			out.peak_torso = m["torso_pitch_deg"]
			out.peak_tip = _tip().y
		out.max_step = maxf(float(out.max_step), absf(float(m["step_m"])))
	await _seek(impact)
	out.hips_at = _bone_pos("hips").y
	out.tip_forward = _tip().z
	await _seek(impact + 0.55 * (dur - impact))
	out.hips_after = _bone_pos("hips").y
	return out


func _snapshot() -> Dictionary:
	var h := sk.get_bone_global_pose(hand).origin
	var hp := sk.get_bone_global_pose(hips).origin
	var m := CM.measure(sk, rest)
	return {
		"hand": h,
		"hips": hp,
		"shoulder": sk.get_bone_global_pose(upper).origin,
		"chest": sk.get_bone_global_pose(chest).origin,
		"hand_rel_hips": h - hp,
		"tip": _tip(),
		"elbow": rad_to_deg((sk.get_bone_global_pose(upper).origin
				- sk.get_bone_global_pose(fore).origin).angle_to(h
				- sk.get_bone_global_pose(fore).origin)),
		"chest_yaw": _yaw_deg("chest"),
		"torso_yaw": float(m["torso_yaw_deg"]),
		"torso_pitch": float(m["torso_pitch_deg"]),
		"knee": float(m["knee_R_deg"]),
		"step": float(m["step_m"]),
		"seg_upper": _seg("upperarm.R", "forearm.R"),
		"seg_fore": _seg("forearm.R", "hand.R"),
	}


func _pose_with_bonepose(index: int) -> void:
	var p := CH.source_pose(index)
	var y := CH.source_yaw(index)
	for bone_name in p:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.set_angles(sk, b, float(p[bone_name]), float(y.get(bone_name, 0.0)))
	BP.translate_bone(sk, hips, CH.source_hips_drop(index))


func _reset_all() -> void:
	for bone_name in CH.ANGLES:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.reset_bone(sk, b)
	if hips >= 0:
		BP.reset_bone(sk, hips)


func _seek(t: float) -> void:
	ap.seek(t, true)
	await process_frame


func _install(anim_name: String, anim: Animation) -> void:
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, anim)


func _hand_rel_hips() -> Vector3:
	return sk.get_bone_global_pose(hand).origin - sk.get_bone_global_pose(hips).origin


func _bone_pos(bone_name: String) -> Vector3:
	var b := sk.find_bone(bone_name)
	return sk.get_bone_global_pose(b).origin if b >= 0 else Vector3.ZERO


func _toe_y(bone_name: String) -> float:
	var b := sk.find_bone(bone_name)
	if b < 0:
		return 99.0
	var g := sk.get_bone_global_pose(b)
	return (g.origin + g.basis.y.normalized() * 0.15).y


func _seg(a: String, b: String) -> float:
	return _bone_pos(a).distance_to(_bone_pos(b))


func _yaw_deg(bone_name: String) -> float:
	var b := sk.get_bone_global_pose(sk.find_bone(bone_name)).basis
	var fwd := -b.z.normalized()
	return rad_to_deg(atan2(fwd.x, -fwd.z))


func _tip() -> Vector3:
	return _punta(_katana_box(), sk.get_bone_global_pose(hand).origin)


func _katana_box() -> AABB:
	return katana.global_transform * katana.mesh.get_aabb()


func _punta(box: AABB, ref: Vector3) -> Vector3:
	var best := box.position
	for i in 8:
		var p := Vector3(
			box.position.x if (i & 1) == 0 else box.end.x,
			box.position.y if (i & 2) == 0 else box.end.y,
			box.position.z if (i & 4) == 0 else box.end.z)
		if p.distance_to(ref) > best.distance_to(ref):
			best = p
	return best


func _track_of(a: Animation, bone_name: String) -> int:
	for ti in a.get_track_count():
		if String(a.track_get_path(ti)).ends_with(bone_name):
			return ti
	return -1


func _has_path(a: Animation, path: String) -> bool:
	for ti in a.get_track_count():
		if String(a.track_get_path(ti)) == path:
			return true
	return false


func _hips_track(a: Animation) -> int:
	for ti in a.get_track_count():
		if a.track_get_type(ti) == Animation.TYPE_POSITION_3D \
				and String(a.track_get_path(ti)).ends_with(CH.BONE_HIPS):
			return ti
	return -1


func _key_times(a: Animation, track: int) -> Array:
	var out := []
	for k in a.track_get_key_count(track):
		out.append(a.track_get_key_time(track, k))
	return out


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var h := _find_skel(c)
		if h != null:
			return h
	return null


func _find_katana(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and String(n.name).to_lower().contains("katana"):
		return n
	for c in n.get_children():
		var h := _find_katana(c)
		if h != null:
			return h
	return null
